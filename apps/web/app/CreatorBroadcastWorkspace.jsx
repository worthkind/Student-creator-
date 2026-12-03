'use client';
import {useEffect,useRef,useState} from 'react';
import Link from 'next/link';
import {useHostedAccount} from './HostedAccountProvider.jsx';
import HostedGate from './HostedGate.jsx';
import {makeDraftKey} from '../lib/studio-workflow.mjs';
import {audienceCaptureControls} from '../../../packages/livekit-provider/src/broadcast-audience-permissions.mjs';
import {loadVerifiedSdk} from './HostedLearningWorkspace.jsx';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
function validGrant(value,id){
 const u=new URL(value?.url);if(value.id!==id||!['host','participant'].includes(value.role)||u.protocol!=='wss:'||u.username||u.password||u.search||u.hash||u.pathname!=='/'||u.port&&u.port!=='443'||!/^[-.a-z0-9]+$/i.test(u.hostname)||!/^[-_a-z0-9]+\.[-_a-z0-9]+\.[-_a-z0-9]+$/i.test(value.token)||value.token.length>8192||!Number.isFinite(Date.parse(value.expiresAt))||Date.parse(value.expiresAt)<=Date.now()||Date.parse(value.expiresAt)>Date.now()+180000)throw Error('INVALID_GRANT');return value;
}
export default function CreatorBroadcastWorkspace({integrity}){const account=useHostedAccount();return <HostedGate title="Creator broadcasts">{account?.accountState?.student===true?<Broadcasts key={account.session.userId} integrity={integrity}/>:<p role="status">Verified student membership is required.</p>}</HostedGate>;}
function Broadcasts({integrity}){
 const account=useHostedAccount(),room=useRef(null),tracks=useRef(null),generation=useRef(0),lock=useRef(false),key=useRef('');
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState(''),[items,setItems]=useState(null),[own,setOwn]=useState(null),[title,setTitle]=useState(''),[rights,setRights]=useState(false),[connection,setConnection]=useState('idle'),[joined,setJoined]=useState(null),[role,setRole]=useState(null),[mic,setMic]=useState(false),[camera,setCamera]=useState(false),[share,setShare]=useState(false),[viewers,setViewers]=useState(null);
 const [audience,setAudience]=useState({microphone:false,screen:false});
 const command=(action,extra={})=>account.creatorRequest('broadcast',{action,...extra});
 async function run(fn){if(lock.current)return;lock.current=true;setBusy(true);setError('');setNotice('');try{await fn();}catch{setError('The service could not confirm the request. Refresh before retrying.');}finally{lock.current=false;setBusy(false);}}
 async function refresh(){setItems(null);const [publicRows,ownRows]=await Promise.all([command('list'),command('own')]);if(!Array.isArray(publicRows)||!Array.isArray(ownRows))throw Error('INVALID_LIST');setItems(publicRows);setOwn(ownRows);}
 useEffect(()=>{if(items===null)return;const timer=setTimeout(()=>setItems(null),30000);return()=>clearTimeout(timer);},[items]);
 useEffect(()=>{void run(refresh);return()=>{generation.current++;const active=room.current;room.current=null;void active?.disconnect();};},[]);
 function clear(){setAudience({microphone:false,screen:false});setViewers(null);tracks.current?.replaceChildren();setConnection('idle');setJoined(null);setRole(null);setMic(false);setCamera(false);setShare(false);}
 async function leave(){generation.current++;const active=room.current;room.current=null;try{await active?.disconnect();}finally{clear();}}
 async function connect(id){
  if(!UUID.test(id)||!integrity)throw Error('UNAVAILABLE');await leave();const current=++generation.current;setConnection('connecting');let active;
  try{
   const sdk=await loadVerifiedSdk(integrity);if(generation.current!==current)return;
   const grant=validGrant(await command('join',{id}),id);if(generation.current!==current)return;
   active=new sdk.Room({adaptiveStream:true,dynacast:true,videoCaptureDefaults:{resolution:{width:640,height:360},frameRate:15}});room.current=active;
   active.on(sdk.RoomEvent.TrackSubscribed,track=>{if(generation.current!==current||!tracks.current)return;const el=track.attach();el.autoplay=true;el.playsInline=true;tracks.current.appendChild(el);});
   active.on(sdk.RoomEvent.TrackUnsubscribed,track=>{for(const el of track.detach())el.remove();});
   function syncMedia(){
    if(generation.current!==current||room.current!==active)return;
    const p=active.localParticipant;
    const allowed=grant.role==='participant'?audienceCaptureControls(p?.permissions):{microphone:true,screen:true};
    setAudience(allowed);setMic(allowed.microphone&&p?.isMicrophoneEnabled===true);setCamera(grant.role==='host'&&p?.isCameraEnabled===true);setShare(allowed.screen&&p?.isScreenShareEnabled===true);
   }
   function permissionChanged(_previous,p){
    if(generation.current!==current||p!==active.localParticipant)return;
    syncMedia();
    if(grant.role==='participant'){
     const allowed=audienceCaptureControls(p.permissions);
     // A provider permission event is never consent to start recording. Stop
     // locally on revocation as well as relying on provider enforcement.
     const stop=[];if(!allowed.microphone&&p.isMicrophoneEnabled)stop.push(p.setMicrophoneEnabled(false));if(!allowed.screen&&p.isScreenShareEnabled)stop.push(p.setScreenShareEnabled(false));
     void Promise.all(stop).catch(()=>{if(generation.current===current)void leave();});
    }
   }
   active.on(sdk.RoomEvent.ParticipantPermissionsChanged,permissionChanged);
   for(const event of [sdk.RoomEvent.LocalTrackPublished,sdk.RoomEvent.LocalTrackUnpublished,sdk.RoomEvent.TrackMuted,sdk.RoomEvent.TrackUnmuted])active.on(event,syncMedia);
   active.on(sdk.RoomEvent.Reconnecting,()=>{if(generation.current===current){setAudience({microphone:false,screen:false});setConnection('reconnecting');}});
   active.on(sdk.RoomEvent.Reconnected,()=>{if(generation.current===current){syncMedia();setConnection('connected');}});
   active.on(sdk.RoomEvent.Disconnected,()=>{if(generation.current===current){room.current=null;clear();}});
   await active.connect(grant.url,grant.token,{autoSubscribe:true});if(generation.current!==current){await active.disconnect();return;}setJoined(id);setRole(grant.role);syncMedia();setConnection('connected');
  }catch(e){try{await active?.disconnect();}finally{if(generation.current===current){room.current=null;clear();}}throw e;}
 }
 async function toggle(kind){
  const active=room.current,p=active?.localParticipant,current=generation.current;if(!p||connection!=='connected')return;
  const allowed=role==='host'?{microphone:true,screen:true}:role==='participant'?audienceCaptureControls(p.permissions):{microphone:false,screen:false};
  if(kind==='mic'&&(allowed.microphone||p.isMicrophoneEnabled))await p.setMicrophoneEnabled(!p.isMicrophoneEnabled);
  else if(kind==='camera'&&role==='host')await p.setCameraEnabled(!p.isCameraEnabled);
  else if(kind==='share'&&(allowed.screen||p.isScreenShareEnabled))await p.setScreenShareEnabled(!p.isScreenShareEnabled,role==='participant'?{audio:false}:undefined);
  else throw Error('PERMISSION_REQUIRED');
  if(generation.current!==current||room.current!==active)return;
  const after=role==='participant'?audienceCaptureControls(p.permissions):allowed;
  if(!after.microphone&&p.isMicrophoneEnabled||!after.screen&&p.isScreenShareEnabled){await leave();throw Error('PERMISSION_CHANGED');}
  setMic(p.isMicrophoneEnabled===true);setCamera(role==='host'&&p.isCameraEnabled===true);setShare(p.isScreenShareEnabled===true);
 }
 async function changePermission(userId,mode){
  const id=joined,current=generation.current;if(role!=='host'||!id||!UUID.test(userId)||!['listen','speak','share','speak_share'].includes(mode))return;
  const result=await command('permissions',{id,userId,mode});if(result.id!==id||result.userId!==userId||result.mode!==mode||result.state!=='permission_pending')throw Error('UNCONFIRMED');
  if(generation.current!==current)return;
  setViewers(rows=>rows?.map(r=>r.userId===userId?{...r,mode:'unconfirmed'}:r)??null);setNotice('Permission request recorded. Refresh connected viewers to check the provider state. Reduced privileges may disconnect the viewer.');
 }
 async function refreshViewers(){const id=joined,current=generation.current;if(role!=='host'||!id)return;setViewers(null);const rows=await command('participants',{id});if(!Array.isArray(rows)||rows.length>50||rows.some(r=>!UUID.test(r?.userId??'')||!['listen','speak','share','speak_share','unconfirmed'].includes(r.mode)))throw Error('INVALID_PARTICIPANTS');if(generation.current===current)setViewers(rows);}
 async function removeViewer(userId){const id=joined,current=generation.current;if(role!=='host'||!id||!UUID.test(userId))return;const result=await command('remove',{id,userId});if(result.id!==id||result.userId!==userId||!['removal_recorded','removal_pending'].includes(result.state))throw Error('UNCONFIRMED');if(generation.current!==current)return;setViewers(rows=>rows?.filter(r=>r.userId!==userId)??null);setNotice(result.state==='removal_pending'?'New room access denied. Provider removal is pending.':'New room access denied. Existing sessions are being reconciled.');}
 async function end(id){const r=await command('end',{id});if(r.id!==id||!['ended','cleanup_pending'].includes(r.state))throw Error('UNCONFIRMED');if(joined===id)await leave();setNotice(r.state==='ended'?'Broadcast closed. Final room cleanup is queued.':'Broadcast closed to new viewers. Provider cleanup is pending.');await refresh();}
 return <>
 <section className="panel"><h2>Start a broadcast</h2><p className="hint">Share original content with verified students. Your broadcast is discoverable only when the media provider confirms that you are publishing.</p>{!integrity&&<p role="status">Verified media client configuration is unavailable.</p>}
 {own?.length===0&&<form className="form-stack" onSubmit={e=>{e.preventDefault();void run(async()=>{key.current||=makeDraftKey();const r=await command('start',{title,creationKey:key.current,rightsAttested:rights});if(!UUID.test(r.id))throw Error('UNCONFIRMED');key.current='';setTitle('');setRights(false);await refresh();await connect(r.id);});}}><label htmlFor="broadcast-title">Broadcast title</label><input id="broadcast-title" value={title} required minLength={3} maxLength={120} disabled={busy} onChange={e=>{setTitle(e.target.value);key.current='';}}/><label><input type="checkbox" checked={rights} disabled={busy} onChange={e=>{setRights(e.target.checked);key.current='';}}/> I have the rights to share this content.</label><button className="primary-link" disabled={busy||!integrity||!rights}>Open broadcast</button></form>}
 {own?.map(item=><div key={item.id}><h3>{item.title}</h3><button type="button" disabled={busy||!integrity||connection!=='idle'} onClick={()=>run(()=>connect(item.id))}>Enter your broadcast</button> <button type="button" disabled={busy} onClick={()=>run(()=>end(item.id))}>End broadcast</button></div>)}</section>
 <section className="panel"><h2>Live now</h2><button type="button" disabled={busy} onClick={()=>run(refresh)}>Refresh live broadcasts</button>{items===null?<p role="status">{busy?'Checking live broadcasts…':'Broadcast availability is unconfirmed.'}</p>:items.length===0?<p role="status">No confirmed live broadcasts.</p>:<ul className="lesson-list">{items.map(item=><li key={item.id}><h3>{item.title}</h3><p>{item.displayName} · @{item.handle}</p><button type="button" disabled={busy||!integrity||connection!=='idle'} onClick={()=>run(()=>connect(item.id))}>Watch live</button></li>)}</ul>}</section>
 <section className="panel"><h2>Broadcast room</h2><p role="status">{connection}</p>{connection!=='idle'&&<button type="button" onClick={()=>void leave()}>Leave room</button>}{connection==='connected'&&<button type="button" disabled={busy} onClick={()=>run(()=>room.current?.startAudio())}>Enable sound</button>}
 {connection==='connected'&&role==='host'&&<div className="button-row"><button type="button" disabled={busy} onClick={()=>run(()=>toggle('mic'))}>{mic?'Mute microphone':'Enable microphone'}</button><button type="button" disabled={busy} onClick={()=>run(()=>toggle('camera'))}>{camera?'Disable camera':'Enable camera'}</button><button type="button" disabled={busy} onClick={()=>run(()=>toggle('share'))}>{share?'Stop sharing':'Share screen'}</button><button type="button" disabled={busy} onClick={()=>run(()=>end(joined))}>End broadcast</button></div>}
 {connection==='connected'&&role==='participant'&&<section aria-label="Viewer media controls"><p className="hint">Your microphone and screen remain off until you choose to share. The host controls which sources you may publish.</p>{!audience.microphone&&!audience.screen&&<p role="status">Listening only, or permissions unconfirmed.</p>}{audience.microphone&&<button type="button" disabled={busy} onClick={()=>run(()=>toggle('mic'))}>{mic?'Mute microphone':'Enable microphone'}</button>}{audience.screen&&<button type="button" disabled={busy} onClick={()=>run(()=>toggle('share'))}>{share?'Stop sharing':'Share screen'}</button>}</section>}
 {connection==='connected'&&role==='host'&&<section aria-label="Viewer moderation"><h3>Viewers</h3><button type="button" disabled={busy} onClick={()=>run(refreshViewers)}>Refresh connected viewers</button>{viewers===null?<p role="status">Refresh to check current viewers.</p>:viewers.length===0?<p role="status">No eligible viewers confirmed.</p>:<ul>{viewers.map(({userId,mode})=><li key={userId}>Viewer {userId.slice(0,8)} <p>Provider permission: {({listen:'Listen only',speak:'Microphone',share:'Screen sharing',speak_share:'Microphone and screen',unconfirmed:'Unconfirmed'})[mode]}</p><div className="button-row">{[['listen','Listen only'],['speak','Allow speaking'],['share','Allow screen sharing'],['speak_share','Allow both']].map(([value,label])=><button key={value} type="button" disabled={busy} onClick={()=>run(()=>changePermission(userId,value))}>{label}</button>)}<button type="button" disabled={busy} onClick={()=>run(()=>removeViewer(userId))}>Remove from this broadcast</button></div></li>)}</ul>}</section>}
 <div className="livekit-remote-tracks" ref={tracks} aria-label="Broadcast media"/>{notice&&<p role="status">{notice}</p>}{error&&<p role="alert">{error}</p>}</section><Link href="/">Back to discovery</Link></>;
}
