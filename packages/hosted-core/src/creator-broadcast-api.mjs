import {readBoundedGatewayResponse} from '../../platform-core/src/bounded-response.mjs';
import {audienceModes,audienceModeOf} from '../../livekit-provider/src/broadcast-audience-permissions.mjs';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const validId=v=>typeof v==='string'&&UUID.test(v);
const KEY=/^[A-Za-z0-9_-]{16,128}$/;
const reply=(status,body)=>Response.json(body,{status,headers:{'cache-control':'private, no-store','referrer-policy':'no-referrer','x-content-type-options':'nosniff'}});
const fault=(status,code)=>Object.assign(Error(code),{status,code});
const unavailable=()=>fault(503,'BROADCAST_UNAVAILABLE');
function shape(input,keys){return input&&typeof input==='object'&&!Array.isArray(input)&&Object.keys(input).every(k=>keys.includes(k));}
function row(value,clock){
 if(!value||!validId(value.id)||!validId(value.creatorId)||typeof value.title!=='string'||value.title.length>120||typeof value.displayName!=='string'||value.displayName.length>60||typeof value.handle!=='string'||value.handle.length>24||typeof value.expiresAt!=='string'||!Number.isFinite(Date.parse(value.expiresAt)))throw unavailable();
 return {id:value.id,creatorId:value.creatorId,title:value.title,displayName:value.displayName,handle:value.handle,expiresAt:value.expiresAt};
}
function activeMedia(p,identity){
 return p?.identity===identity&&['ACTIVE',2].includes(p.state)&&Array.isArray(p.tracks)&&p.tracks.some(t=>t&&['AUDIO','VIDEO',0,1].includes(t.type)&&(t.muted===false||t.muted===undefined));
}
const roomFor=id=>'wk-broadcast-'+id;
const person=(id,session)=>'student-'+id+'-session-'+session;
const participantIdentity=/^student-([0-9a-f-]{36})-session-([0-9a-f-]{36})$/i;
export function parseBroadcastIdentity(identity){const m=typeof identity==='string'&&participantIdentity.exec(identity);return m&&UUID.test(m[1])&&UUID.test(m[2])?{userId:m[1],sessionId:m[2]}:null;}
export function createBroadcastHandler({origin,auth,command,rooms,issuer,allowedParticipants,clock=()=>Date.now()}){
 async function fresh(token,actor){if((await auth.getUser(token))?.id!==actor)throw fault(401,'AUTH_REQUIRED');}
 async function isLive(item){
  const participants=await rooms.listParticipants(roomFor(item.id));if(!Array.isArray(participants)||participants.length>50)throw unavailable();
  const hosts=participants.filter(p=>parseBroadcastIdentity(p?.identity)?.userId===item.creatorId&&activeMedia(p,p.identity)).map(p=>p.identity);
  if(!hosts.length)return false;const allowed=await allowedParticipants(item.id,hosts);
  if(!Array.isArray(allowed)||allowed.some(id=>!hosts.includes(id)))throw unavailable();return allowed.length>0;
 }
 return async request=>{
  try{
   if(request.method!=='POST')return reply(405,{error:'METHOD_NOT_ALLOWED'});
   if(request.headers.get('origin')!==origin)return reply(403,{error:'ORIGIN_FORBIDDEN'});
   if(!/^application\/json(?:\s*;|\s*$)/i.test(request.headers.get('content-type')??''))return reply(415,{error:'JSON_REQUIRED'});
   const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/i.exec(request.headers.get('authorization')??'')?.[1];
   if(!token||token.length>8192)return reply(401,{error:'AUTH_REQUIRED'});
   let input;try{input=JSON.parse(await readBoundedGatewayResponse(request,4096,()=>fault(413,'BODY_TOO_LARGE')));}catch(e){return reply(e.status===413?413:400,{error:e.status===413?'BODY_TOO_LARGE':'INVALID_INPUT'});}
   if(!shape(input,['action','id','title','creationKey','rightsAttested','userId','mode']))throw fault(400,'INVALID_INPUT');
   const a=input.action;
   if(a==='list'||a==='own'){if(!shape(input,['action']))throw fault(400,'INVALID_INPUT');}
   else if(a==='start'){if(!shape(input,['action','title','creationKey','rightsAttested'])||typeof input.title!=='string'||input.title.trim().length<3||input.title.length>120||(typeof input.creationKey!=='string'||!KEY.test(input.creationKey))||input.rightsAttested!==true)throw fault(400,'INVALID_INPUT');}
   else if(a==='join'||a==='end'||a==='participants'){if(!shape(input,['action','id'])||!validId(input.id))throw fault(400,'INVALID_INPUT');}
   else if(a==='permissions'){if(!shape(input,['action','id','userId','mode'])||typeof input.id!=='string'||!UUID.test(input.id)||typeof input.userId!=='string'||!UUID.test(input.userId)||!audienceModes.includes(input.mode))throw fault(400,'INVALID_INPUT');}
   else if(a==='remove'){if(!shape(input,['action','id','userId'])||typeof input.id!=='string'||!UUID.test(input.id)||typeof input.userId!=='string'||!UUID.test(input.userId))throw fault(400,'INVALID_INPUT');}
   else throw fault(400,'INVALID_INPUT');
   const user=await auth.getUser(token);if(!validId(user?.id))throw fault(401,'AUTH_REQUIRED');const actor=user.id;
   if(a==='list'||a==='own'){
    const candidates=await command(token,{action:a});if(!Array.isArray(candidates)||candidates.length>12)throw unavailable();
    const items=candidates.map(x=>row(x,clock));
    if(a==='own'&&items.some(x=>x.creatorId!==actor))throw unavailable();
    const visible=a==='own'?items:[];
    // Bound fanout; DB filters precede provider reads. Never use fake or stale live status.
    if(a==='list'){const confirmed=await Promise.all(items.map(async item=>Date.parse(item.expiresAt)>clock()&&await isLive(item)));visible.push(...items.filter((_,i)=>confirmed[i]));}
    await fresh(token,actor);
    // Re-read allowlist after provider network I/O to discard blocked/removed rows.
    const current=await command(token,{action:a});if(!Array.isArray(current)||current.length>12)throw unavailable();
    const allowed=new Map(current.map(x=>{const v=row(x,clock);return [v.id,v];}));
    await fresh(token,actor);
    return reply(200,visible.filter(x=>(a==='own'||Date.parse(x.expiresAt)>clock())&&allowed.has(x.id)&&JSON.stringify(allowed.get(x.id))===JSON.stringify(x)));
   }
   if(a==='participants'){
    const own=async()=>{const grant=await command(token,{action:'grant',id:input.id});if(!grant||grant.id!==input.id||grant.creatorId!==actor)throw fault(403,'BROADCAST_FORBIDDEN');};
    await own();await fresh(token,actor);
    const participants=await rooms.listParticipants(roomFor(input.id));if(!Array.isArray(participants)||participants.length>50)throw unavailable();
    const identities=participants.map(p=>p?.identity);if(identities.some(x=>!parseBroadcastIdentity(x))||new Set(identities).size!==identities.length)throw unavailable();
    const allowed=await allowedParticipants(input.id,identities);if(!Array.isArray(allowed)||allowed.some(x=>!identities.includes(x)))throw unavailable();
    await own();await fresh(token,actor);
    const viewers=new Map();
    for(const p of participants){if(!allowed.includes(p.identity))continue;const {userId}=parseBroadcastIdentity(p.identity);if(userId===actor)continue;const mode=audienceModeOf(p.permission);const previous=viewers.get(userId);viewers.set(userId,previous!==undefined&&previous!==mode?'unconfirmed':mode);}
    return reply(200,[...viewers].map(([userId,mode])=>({userId,mode})));
   }
   if(a==='permissions'){
    if(input.userId===actor)throw fault(400,'INVALID_INPUT');
    await fresh(token,actor);
    const result=await command(token,{action:a,id:input.id,userId:input.userId,mode:input.mode});
    if(!result)throw fault(403,'BROADCAST_FORBIDDEN');
    if(result.id!==input.id||result.creatorId!==actor||result.userId!==input.userId||result.mode!==input.mode)throw unavailable();
    await fresh(token,actor);
    return reply(202,{id:input.id,userId:input.userId,mode:input.mode,state:'permission_pending'});
   }
   if(a==='remove'){
    if(input.userId===actor)throw fault(400,'INVALID_INPUT');
    const result=await command(token,{action:'remove',id:input.id,userId:input.userId});
    if(!result)throw fault(403,'BROADCAST_FORBIDDEN');
    if(result.id!==input.id||result.creatorId!==actor||result.userId!==input.userId||result.removed!==true)throw unavailable();
    // The database has already denied future grants. Current provider sessions
    // are removed best effort; the existing reconcile worker retries denial.
    try{
     const participants=await rooms.listParticipants(roomFor(input.id));if(!Array.isArray(participants)||participants.length>50)throw unavailable();
     const ids=participants.map(p=>p?.identity);if(ids.some(x=>!parseBroadcastIdentity(x))||new Set(ids).size!==ids.length)throw unavailable();
     const targets=ids.filter(x=>parseBroadcastIdentity(x).userId===input.userId);
     const cutoff=Math.floor(clock()/1000);
     for(let i=0;i<targets.length;i+=10){const settled=await Promise.allSettled(targets.slice(i,i+10).map(identity=>rooms.removeParticipant(roomFor(input.id),identity,{revokeTokenTs:cutoff})));if(settled.some(x=>x.status!=='fulfilled'))throw unavailable();}
    }catch{return reply(202,{id:input.id,userId:input.userId,state:'removal_pending'});}
    await fresh(token,actor);return reply(200,{id:input.id,userId:input.userId,state:'removal_recorded'});
   }
   if(a==='start'){
    const item=row(await command(token,{action:'start',title:input.title.trim(),creationKey:input.creationKey,rightsAttested:true}),clock);
    if(item.creatorId!==actor||Date.parse(item.expiresAt)<=clock())throw fault(409,'BROADCAST_CLOSED');
    await fresh(token,actor);return reply(200,item);
   }
   if(a==='end'){
    const result=await command(token,{action:'end',id:input.id});if(!result)throw fault(403,'BROADCAST_FORBIDDEN');const item=row(result,clock);
    if(item.id!==input.id||item.creatorId!==actor||result.ended!==true)throw unavailable();
    // Durable end first. The worker also deletes after all previously issued tokens expire.
    try{await rooms.deleteRoom(roomFor(item.id));}catch{return reply(202,{id:item.id,state:'cleanup_pending'});}
    return reply(200,{id:item.id,state:'ended'});
   }
   const load=async()=>{const value=await command(token,{action:'grant',id:input.id});if(!value)throw fault(403,'BROADCAST_FORBIDDEN');if(!validId(value.sessionId))throw unavailable();const item={...row(value,clock),sessionId:value.sessionId};if(item.id!==input.id||Date.parse(item.expiresAt)<=clock()+120000)throw fault(409,'BROADCAST_CLOSED');return item;};
   const item=await load(),role=item.creatorId===actor?'host':'participant',name=roomFor(item.id);
   if(role==='host'){
    let r=await rooms.getRoom(name);if(!r){await fresh(token,actor);await load();r=await rooms.createRoom(name,{capacity:50});}
    if(r?.name!==name||(r.maxParticipants??r.max_participants)!==50)throw unavailable();
   }else if(!await isLive(item))throw fault(409,'BROADCAST_NOT_LIVE');
   await fresh(token,actor);const current=await load();if(current.creatorId!==item.creatorId||current.sessionId!==item.sessionId)throw fault(403,'BROADCAST_FORBIDDEN');
   await fresh(token,actor);
   const result=await issuer.issue({room:name,identity:person(actor,current.sessionId),role});
   await fresh(token,actor);
   const final=await load();if(final.creatorId!==current.creatorId||final.sessionId!==current.sessionId)throw fault(403,'BROADCAST_FORBIDDEN');
   await fresh(token,actor);
   if(Date.parse(item.expiresAt)<=clock())throw fault(409,'BROADCAST_CLOSED');
   return reply(200,{id:item.id,role,url:result.url,token:result.token,expiresAt:result.expiresAt});
  }catch(e){const status=[400,401,403,409,429].includes(e?.status)?e.status:503;return reply(status,{error:status===503?'BROADCAST_UNAVAILABLE':e.code||'BROADCAST_FORBIDDEN'});}
 };
}
export function createBroadcastCommand({url,publicKey,fetcher=fetch}){
 return async(token,input)=>{
  const r=await fetcher(new URL('/rest/v1/rpc/creator_broadcast_command',url),{method:'POST',headers:{apikey:publicKey,authorization:'Bearer '+token,'content-type':'application/json',accept:'application/json'},body:JSON.stringify({_input:input}),cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000)});
  if(!r.ok){if(r.status===401||r.status===403)throw fault(r.status,'BROADCAST_FORBIDDEN');if(r.status===409)throw fault(409,'BROADCAST_CONFLICT');throw unavailable();}
  return JSON.parse(await readBoundedGatewayResponse(r,32768,unavailable));
 };
}
