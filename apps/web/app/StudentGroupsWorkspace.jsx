'use client';
import {useEffect,useRef,useState} from 'react';
import Link from 'next/link';
import HostedGate from './HostedGate.jsx';
import {useHostedAccount} from './HostedAccountProvider.jsx';
import {makeDraftKey} from '../lib/studio-workflow.mjs';
const emptyDraft=()=>({title:'',description:'',visibility:'private'});
const cursorOf=rows=>rows.length===20?{beforeId:rows.at(-1).id,beforeAt:rows.at(-1).createdAt}:null;
const date=x=>new Date(x).toLocaleString('en-NG');
// No local/session storage. Invalidate in-flight results on hide, account switch,
// or expiry. A request that already reached the server may still have committed.
function usePrivateJob(clear){
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const life=useRef({active:false,generation:0,busy:false}),clearRef=useRef(clear);clearRef.current=clear;
 function invalidate(){const l=life.current;l.generation++;l.busy=false;if(l.active){clearRef.current();setBusy(false);setError('');setNotice('');}}
 useEffect(()=>{
  const l=life.current;l.active=true;
  function hidden(){if(document.visibilityState==='hidden')invalidate();}
  document.addEventListener('visibilitychange',hidden);
  return()=>{l.active=false;l.generation++;l.busy=false;document.removeEventListener('visibilitychange',hidden);};
 },[]);
 async function run(fn){
  const l=life.current;if(!l.active||l.busy||document.visibilityState==='hidden')return;
  const generation=++l.generation;l.busy=true;setBusy(true);setError('');setNotice('');
  const current=()=>l.active&&l.generation===generation&&document.visibilityState!=='hidden';
  try{await fn(current,msg=>{if(current())setNotice(msg);});}
  catch(e){if(current()){clearRef.current();setError(e?.status===403?'Access is no longer available. Refresh your memberships.':'Operation not confirmed. Refresh the current state before retrying.');}}
  finally{if(l.generation===generation){l.busy=false;if(l.active)setBusy(false);}}
 }
 return {busy,error,notice,run,invalidate};
}
function Feedback({job}){return <>{job.error&&<p role="alert">{job.error}</p>}{job.notice&&<p role="status">{job.notice}</p>}</>;}
export default function StudentGroupsWorkspace(){
 const a=useHostedAccount();
 return <HostedGate title="Student groups">{a?.accountState?.student===true||a?.accountState?.admin===true?<GroupBoard key={a.session.userId+':'+a.accountState.student+':'+a.accountState.admin}/>:<p role="status">Verified student membership is required. Staff may review reported content.</p>}</HostedGate>;
}
function GroupBoard(){
 const account=useHostedAccount(),actor=account.session.userId,student=account.accountState.student===true,staff=account.accountState.admin===true;
 const [view,setView]=useState(student?'mine':'reports'),[rows,setRows]=useState(null),[cursor,setCursor]=useState(null),[selected,setSelected]=useState(null),[draft,setDraft]=useState(emptyDraft),[reasons,setReasons]=useState({});
 const key=useRef(''),job=usePrivateJob(()=>{setRows(null);setCursor(null);setSelected(null);setReasons({});});
 const call=(action,input={})=>account.creatorRequest('studentGroups',{expectedActorId:actor,command:{action,...input}});
 async function load(current,which=view,before=null){
  if(!current())return;setRows(null);setCursor(null);
  const r=await call(which,before||{});
  if(!Array.isArray(r)||r.length>20||which!=='reports'&&(!account.accountState.profile?.institutionId||r.some(x=>x.campusId!==account.accountState.profile.institutionId)))throw Error('INVALID_GROUPS');
  if(current()){setRows(r);setCursor(cursorOf(r));}
 }
 useEffect(()=>{void job.run(current=>load(current));},[]);
 // Private metadata is not kept indefinitely, including when an invitation expires.
 useEffect(()=>{if(!rows||selected)return;const ttl=Math.min(30000,...rows.filter(x=>x.membership==='invited').map(x=>Math.max(1,Date.parse(x.inviteUntil)-Date.now())));const timer=setTimeout(()=>{setRows(null);setCursor(null);setReasons({});},ttl);return()=>clearTimeout(timer);},[rows,selected]);
 function select(which){if(job.busy)return;setSelected(null);setView(which);setReasons({});void job.run(current=>load(current,which));}
 async function create(current,notice){
  key.current||=makeDraftKey();const r=await call('create',{...draft,creationKey:key.current});
  if(!r?.id||r.ownerId!==actor||r.membership!=='active')throw Error('UNCONFIRMED');
  if(current()){key.current='';setDraft(emptyDraft());notice('Group created.');setView('mine');await load(current,'mine');}
 }
 function update(k,v){key.current='';setDraft(d=>({...d,[k]:v}));}
 async function mutate(current,notice,action,input,expect){
  const r=await call(action,input);if(!expect(r))throw Error('UNCONFIRMED');if(!current())return;
  setReasons({});notice('Server confirmed the operation.');await load(current);
 }
 const reason=id=>reasons[id]||'';
 const reasonBox=(id,min)=> <><label htmlFor={'group-reason-'+id}>Reason</label><textarea id={'group-reason-'+id} minLength={min} maxLength={1000} value={reason(id)} disabled={job.busy} onChange={e=>setReasons(r=>({...r,[id]:e.target.value}))}/></>;
 if(selected)return <GroupDetail key={selected.id} group={selected} actor={actor} call={call} onBack={()=>{setSelected(null);setView('mine');setRows(null);setCursor(null);void job.run(current=>load(current,'mine'));}}/>;
 return <>
  <p className="hint">Student-led communities at your institution. Public groups can be discovered by verified students. Private groups require an invitation you accept; discussions are only visible to current members.</p>
  <nav className="button-row" aria-label="Group sections">{[...(student?[['mine','My groups'],['discover','Discover'],['invitations','Invitations']]:[]),...(staff?[['reports','Review reports']]:[])].map(([v,label])=><button type="button" key={v} aria-pressed={view===v} disabled={job.busy} onClick={()=>select(v)}>{label}</button>)}</nav>
  {student&&view==='mine'&&<section className="panel"><h2>Create a group</h2><form className="form-stack" onSubmit={e=>{e.preventDefault();void job.run(create);}}>
   <label htmlFor="group-title">Name</label><input id="group-title" required minLength={3} maxLength={100} value={draft.title} disabled={job.busy} onChange={e=>update('title',e.target.value)}/>
   <label htmlFor="group-description">Description</label><textarea id="group-description" required minLength={3} maxLength={500} value={draft.description} disabled={job.busy} onChange={e=>update('description',e.target.value)}/>
   <label htmlFor="group-visibility">Visibility</label><select id="group-visibility" value={draft.visibility} disabled={job.busy} onChange={e=>update('visibility',e.target.value)}><option value="private">Private · invite only</option><option value="public">Public · verified students at this campus</option></select>
   <button className="primary-link" disabled={job.busy}>Create group</button>
  </form></section>}
  <section className="panel"><h2>{({mine:'Your groups',discover:'Public student groups',invitations:'Group invitations',reports:'Open reports'})[view]}</h2>
   <button type="button" disabled={job.busy} onClick={()=>job.run(current=>load(current))}>Refresh newest</button>
   {rows===null?<p role="status">{job.busy?'Checking…':'Refresh to check current availability.'}</p>:rows.length===0?<p role="status">No matching entries.</p>:<ul className="lesson-list">{rows.map(r=><li key={r.id}><h3>{r.title}</h3>
    {view==='reports'?<><p style={{whiteSpace:'pre-wrap'}}>{r.body}</p><p>Reported reason: {r.reason}</p>{reasonBox(r.id,5)}{['hide','dismiss'].map(decision=><button type="button" key={decision} disabled={job.busy||reason(r.id).trim().length<5} onClick={()=>job.run((current,notice)=>mutate(current,notice,'reviewReport',{reportId:r.id,decision,reason:reason(r.id)},x=>x.id===r.id&&x.status===(decision==='hide'?'hidden':'dismissed')))}>{decision==='hide'?'Hide reported content':'Dismiss report'}</button>)}</>:<>
     <p style={{whiteSpace:'pre-wrap'}}>{r.description}</p><p className="hint">{r.visibility==='private'?'Private':'Public'}</p>
     {r.membership==='active'?<button type="button" disabled={job.busy} onClick={()=>{setSelected(r);setRows(null);setCursor(null);setReasons({});}}>Open group</button>:r.membership==='invited'?<><p>Invitation expires {date(r.inviteUntil)}</p>{['accept','decline'].map(action=><button type="button" key={action} disabled={job.busy} onClick={()=>job.run((current,notice)=>mutate(current,notice,action,{groupId:r.id,invitationId:r.invitationId},x=>x.groupId===r.id&&x.status===(action==='accept'?'active':'declined')))}>{action==='accept'?'Accept invitation':'Decline'}</button>)}</>:r.visibility==='public'&&<button type="button" disabled={job.busy} onClick={()=>job.run((current,notice)=>mutate(current,notice,'join',{groupId:r.id},x=>x.groupId===r.id&&x.status==='active'))}>Join group</button>}
     {r.ownerId!==actor&&r.visibility==='public'&&<details><summary>Report group</summary>{reasonBox(r.id,10)}<button type="button" disabled={job.busy||reason(r.id).trim().length<10} onClick={()=>job.run((current,notice)=>mutate(current,notice,'report',{groupId:r.id,reason:reason(r.id)},x=>x.groupId===r.id&&x.status==='reported'))}>Submit report</button></details>}
    </>}
   </li>)}</ul>}
   {cursor&&<button type="button" disabled={job.busy} onClick={()=>job.run(current=>load(current,view,cursor))}>Older entries</button>}<Feedback job={job}/>
  </section><Link href="/communities">Back to communities</Link>
 </>;
}
function GroupDetail({group,actor,call,onBack}){
 const own=group.ownerId===actor,groupId=group.id;
 const [rows,setRows]=useState(null),[members,setMembers]=useState(null),[postCursor,setPostCursor]=useState(null),[memberCursor,setMemberCursor]=useState(null),[body,setBody]=useState(''),[replyTo,setReplyTo]=useState(null),[handle,setHandle]=useState(''),[reasons,setReasons]=useState({});
 const postKey=useRef('');const job=usePrivateJob(()=>{setRows(null);setMembers(null);setPostCursor(null);setMemberCursor(null);setReplyTo(null);setReasons({});});
 async function posts(current,before=null){
  if(!current())return;setRows(null);setPostCursor(null);
  const r=await call('posts',{groupId,...(before||{})});if(!Array.isArray(r)||r.length>20||r.some(x=>x.groupId!==groupId))throw Error('INVALID_POSTS');
  if(current()){setRows(r);setPostCursor(cursorOf(r));}
 }
 async function roster(current,before=null){
  if(!current()||!own)return;setMembers(null);setMemberCursor(null);
  const r=await call('members',{groupId,...(before||{})});if(!Array.isArray(r)||r.length>20||r.some(x=>x.groupId!==groupId))throw Error('INVALID_MEMBERS');
  if(current()){setMembers(r);setMemberCursor(cursorOf(r));}
 }
 async function reload(current){await posts(current);if(current()&&own)await roster(current);}
 useEffect(()=>{void job.run(reload);},[]);
 useEffect(()=>{if(!rows&&!members)return;const timer=setTimeout(()=>{setRows(null);setMembers(null);setPostCursor(null);setMemberCursor(null);setReplyTo(null);setReasons({});},30000);return()=>clearTimeout(timer);},[rows,members]);
 const confirmed=rows!==null;
 async function mutate(current,notice,action,input,expect,after){
  const r=await call(action,{groupId,...input});if(r?.groupId!==groupId||!expect(r))throw Error('UNCONFIRMED');if(!current())return;
  if(after)after();setReasons({});notice('Server confirmed the operation.');await reload(current);
 }
 async function createPost(current,notice){
  postKey.current||=makeDraftKey();await mutate(current,notice,'post',{body,creationKey:postKey.current,...(replyTo?{parentId:replyTo}: {})},r=>r.status==='posted'&&typeof r.id==='string',()=>{setBody('');setReplyTo(null);postKey.current='';});
 }
 async function leaveOrClose(current){const action=own?'close':'leave';const r=await call(action,{groupId});if(r.groupId!==groupId||r.status!==(own?'closed':'left'))throw Error('UNCONFIRMED');if(current())onBack();}
 const reason=id=>reasons[id]||'';
 function reportBox(postId){const id=postId||groupId;return <details><summary>{postId?'Report post':'Report group'}</summary><label htmlFor={'report-'+id}>Reason</label><textarea id={'report-'+id} value={reason(id)} minLength={10} maxLength={1000} disabled={job.busy} onChange={e=>setReasons(r=>({...r,[id]:e.target.value}))}/><button type="button" disabled={job.busy||reason(id).trim().length<10} onClick={()=>job.run((current,notice)=>mutate(current,notice,'report',{...(postId?{postId}:{}),reason:reason(id)},r=>r.status==='reported'))}>Submit report</button></details>;}
 return <>
  <button type="button" disabled={job.busy} onClick={onBack}>Back to my groups</button>
  <section className="panel"><h2>{confirmed?group.title:'Student group'}</h2>{confirmed&&<p>{group.description}</p>}
   <button type="button" disabled={job.busy} onClick={()=>job.run(reload)}>Refresh group</button>
   {confirmed&&<>
    <button type="button" disabled={job.busy} onClick={()=>{if(window.confirm(own?'Close this group for every member?':'Leave this group?'))void job.run(leaveOrClose);}}>{own?'Close group':'Leave group'}</button>
    {!own&&reportBox(null)}
    <form className="form-stack" onSubmit={e=>{e.preventDefault();void job.run(createPost);}}><label htmlFor="group-body">{replyTo?'Write reply':'Start a discussion'}</label>{replyTo&&<button type="button" onClick={()=>{setReplyTo(null);postKey.current='';}}>Cancel reply</button>}<textarea id="group-body" minLength={3} maxLength={2000} required value={body} disabled={job.busy} onChange={e=>{setBody(e.target.value);postKey.current='';}}/><button className="primary-link" disabled={job.busy}>Post</button></form>
   </>}
   {rows===null?<p role="status">{job.busy?'Checking membership…':'Refresh to check your membership and read posts.'}</p>:rows.length===0?<p role="status">No visible discussions.</p>:<ul className="lesson-list">{rows.map(p=><li key={p.id}><p className="hint">{p.handle?'@'+p.handle:'Student'} · {date(p.createdAt)}{p.parentId?' · Reply':''}</p><p style={{whiteSpace:'pre-wrap'}}>{p.body}</p>
    {!p.parentId&&<button type="button" disabled={job.busy} onClick={()=>{setReplyTo(p.id);postKey.current='';}}>Reply</button>}
    {(own||p.authorId===actor)&&<button type="button" disabled={job.busy} onClick={()=>{if(window.confirm('Hide this post and its replies?'))void job.run((current,notice)=>mutate(current,notice,'hide',{postId:p.id},r=>r.status==='hidden'&&r.id===p.id));}}>Hide post</button>}
    {p.authorId!==actor&&reportBox(p.id)}
   </li>)}</ul>}
   {postCursor&&<button type="button" disabled={job.busy} onClick={()=>job.run(current=>posts(current,postCursor))}>Older discussions</button>}
  </section>
  {own&&confirmed&&<section className="panel"><h2>Members and invitations</h2><form className="form-stack" onSubmit={e=>{e.preventDefault();void job.run((current,notice)=>mutate(current,notice,'invite',{handle:handle.trim().toLowerCase()},r=>r.status==='invited',()=>setHandle('')));}}><label htmlFor="invite-handle">Verified student username (without @)</label><input id="invite-handle" value={handle} required minLength={3} maxLength={24} disabled={job.busy} onChange={e=>setHandle(e.target.value)}/><button disabled={job.busy}>Invite student</button></form><p className="hint">Invitations expire in seven days. Students must accept before joining.</p>
   {members===null?<button type="button" disabled={job.busy} onClick={()=>job.run(current=>roster(current))}>Refresh members</button>:members.length===0?<p>No other current members or pending invitations.</p>:<ul>{members.map(m=><li key={m.id}>{m.handle?'@'+m.handle:'Student'} · {m.state}<button type="button" disabled={job.busy} onClick={()=>{if(window.confirm('Remove access or cancel this invitation?'))void job.run((current,notice)=>mutate(current,notice,'remove',{memberId:m.id},r=>r.status==='removed'&&r.memberId===m.id));}}>{m.state==='invited'?'Cancel invitation':'Remove member'}</button></li>)}</ul>}
   {memberCursor&&<button type="button" disabled={job.busy} onClick={()=>job.run(current=>roster(current,memberCursor))}>Older members</button>}
  </section>}<Feedback job={job}/>
 </>;
}
