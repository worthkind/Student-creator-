import {readBoundedGatewayResponse} from '../../platform-core/src/bounded-response.mjs';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const id=x=>typeof x==='string'&&UUID.test(x);
const key=x=>typeof x==='string'&&/^[A-Za-z0-9_-]{16,128}$/.test(x);
const handle=x=>typeof x==='string'&&/^[a-z][a-z0-9_]{2,23}$/.test(x);
const time=x=>typeof x==='string'&&x.length<=40&&/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,6})?(?:Z|[+-]\d\d:\d\d)$/.test(x)&&Number.isFinite(Date.parse(x));
const error=(status,code)=>Object.assign(Error(code),{status,code});
const invalid=()=>error(422,'INVALID_INPUT'),unavailable=()=>error(503,'GROUPS_UNAVAILABLE');
const shape=(x,allowed)=>x&&typeof x==='object'&&!Array.isArray(x)&&Object.keys(x).every(k=>allowed.includes(k));
const validText=(x,min,max)=>typeof x==='string'&&x.length<=max&&x.trim().length>=min&&!/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/.test(x);
const text=(x,min,max)=>{if(!validText(x,min,max))throw invalid();return x.trim();};
const pickId=x=>{if(!id(x))throw invalid();return x.toLowerCase();};
const actions={discover:[],mine:[],invitations:[],posts:['groupId'],members:['groupId'],reports:[]};
const isRead=op=>Object.hasOwn(actions,op);
export function studentGroupsEnabled(env=process.env){return env.APP_DATA_MODE==='hosted'&&env.STUDENT_CREATORS_GROUPS_ENABLED==='true'&&env.STUDENT_CREATORS_GROUPS_SCHEMA_READY==='true';}
export function normalizeGroupCommand(input){
 if(!input||typeof input!=='object'||Array.isArray(input)||typeof input.action!=='string')throw invalid();
 const action=input.action;
 if(isRead(action)){
  if(!shape(input,['action',...actions[action],'beforeId','beforeAt']))throw invalid();
  const cursor=Object.hasOwn(input,'beforeId')||Object.hasOwn(input,'beforeAt');
  if(cursor&&(!id(input.beforeId)||!time(input.beforeAt)))throw invalid();
  return {action,...(actions[action].length?{groupId:pickId(input.groupId)}:{}),...(cursor?{beforeId:pickId(input.beforeId),beforeAt:input.beforeAt}:{})};
 }
 if(action==='create'){
  if(!shape(input,['action','title','description','visibility','creationKey'])||!['public','private'].includes(input.visibility)||!key(input.creationKey))throw invalid();
  const title=text(input.title,3,100);if(/[\r\n\t]/.test(title))throw invalid();
  return {action,title,description:text(input.description,3,500),visibility:input.visibility,creationKey:input.creationKey};
 }
 if(action==='reviewReport'){
  if(!shape(input,['action','reportId','decision','reason'])||!['hide','dismiss'].includes(input.decision))throw invalid();
  return {action,reportId:pickId(input.reportId),decision:input.decision,reason:text(input.reason,5,1000)};
 }
 const groupId=pickId(input.groupId),base=['action','groupId'];
 if(['join','leave','close'].includes(action)){if(!shape(input,base))throw invalid();return {action,groupId};}
 if(['accept','decline'].includes(action)){if(!shape(input,[...base,'invitationId']))throw invalid();return {action,groupId,invitationId:pickId(input.invitationId)};}
 if(action==='invite'){if(!shape(input,[...base,'handle'])||!handle(input.handle))throw invalid();return {action,groupId,handle:input.handle};}
 if(action==='remove'){if(!shape(input,[...base,'memberId']))throw invalid();return {action,groupId,memberId:pickId(input.memberId)};}
 if(action==='post'){
  if(!shape(input,[...base,'body','creationKey','parentId'])||!key(input.creationKey))throw invalid();
  return {action,groupId,body:text(input.body,3,2000),creationKey:input.creationKey,...(Object.hasOwn(input,'parentId')?{parentId:pickId(input.parentId)}:{})};
 }
 if(action==='hide'){if(!shape(input,[...base,'postId']))throw invalid();return {action,groupId,postId:pickId(input.postId)};}
 if(action==='report'){if(!shape(input,[...base,'postId','reason']))throw invalid();return {action,groupId,reason:text(input.reason,10,1000),...(Object.hasOwn(input,'postId')?{postId:pickId(input.postId)}:{})};}
 throw invalid();
}
function group(r,now){
 if(!id(r?.id)||!id(r.ownerId)||!id(r.campusId)||!validText(r.title,3,100)||!validText(r.description,3,500)||!['public','private'].includes(r.visibility)||!time(r.createdAt)||!['none','invited','active','left','removed','declined'].includes(r.membership))throw unavailable();
 if(r.membership==='invited'?!id(r.invitationId)||!time(r.inviteUntil)||Date.parse(r.inviteUntil)<=now:r.invitationId!==null||r.inviteUntil!==null)throw unavailable();
 return {id:r.id,ownerId:r.ownerId,campusId:r.campusId,title:r.title,description:r.description,visibility:r.visibility,createdAt:r.createdAt,membership:r.membership,invitationId:r.invitationId,inviteUntil:r.inviteUntil};
}
function readRows(data,input,actor,now){
 if(!Array.isArray(data)||data.length>20)throw unavailable();
 const rows=data.map(r=>{
  if(['discover','mine','invitations'].includes(input.action)){
   const g=group(r,now);
   if(input.action==='discover'&&(g.visibility!=='public'||g.membership==='removed')||input.action==='mine'&&g.membership!=='active'||input.action==='invitations'&&(g.membership!=='invited'||g.ownerId===actor))throw unavailable();
   return g;
  }
  if(!id(r?.id)||!id(r.groupId)||!time(r.createdAt))throw unavailable();
  if(input.action==='reports'){
   if(r.postId!==null&&!id(r.postId)||!validText(r.reason,10,1000)||!validText(r.title,3,100)||!validText(r.body,3,2000))throw unavailable();
   return {id:r.id,groupId:r.groupId,postId:r.postId,reason:r.reason,title:r.title,body:r.body,createdAt:r.createdAt};
  }
  if(r.groupId!==input.groupId||!(r.handle===''||handle(r.handle)))throw unavailable();
  if(input.action==='members'){
   if(r.id===actor||!['active','invited'].includes(r.state))throw unavailable();
   return {id:r.id,groupId:r.groupId,handle:r.handle,state:r.state,createdAt:r.createdAt};
  }
  if(!id(r.authorId)||r.parentId!==null&&(!id(r.parentId)||r.parentId===r.id)||!validText(r.body,3,2000))throw unavailable();
  return {id:r.id,groupId:r.groupId,authorId:r.authorId,handle:r.handle,parentId:r.parentId,body:r.body,createdAt:r.createdAt};
 });
 if(new Set(rows.map(r=>r.id)).size!==rows.length)throw unavailable();return rows;
}
function checkedResult(result,input,actor,now){
 if(result?.actorId!==actor||result.action!==input.action)throw unavailable();
 const data=result.data;
 if(isRead(input.action))return readRows(data,input,actor,now);
 if(input.action==='create'){
  const r=group(data,now);if(r.ownerId!==actor||r.membership!=='active'||r.title!==input.title||r.description!==input.description||r.visibility!==input.visibility)throw unavailable();return r;
 }
 if(input.action==='reviewReport'){
  const status=input.decision==='hide'?'hidden':'dismissed';if(data?.id!==input.reportId||data.status!==status)throw unavailable();return {id:data.id,status};
 }
 const status={join:'active',accept:'active',decline:'declined',leave:'left',close:'closed',invite:'invited',remove:'removed',post:'posted',hide:'hidden',report:'reported'}[input.action];
 if(data?.groupId!==input.groupId||data.status!==status)throw unavailable();
 if(input.action==='remove'){if(data.memberId!==input.memberId)throw unavailable();return {groupId:data.groupId,memberId:data.memberId,status};}
 if(['post','hide','report'].includes(input.action)){
  if(!id(data.id)||input.action==='hide'&&data.id!==input.postId)throw unavailable();return {groupId:data.groupId,id:data.id,status};
 }
 return {groupId:data.groupId,status};
}
const reply=(status,data)=>Response.json(data,{status,headers:{'cache-control':'private, no-store','referrer-policy':'no-referrer','x-content-type-options':'nosniff'}});
export function createStudentGroupsHandler({origin,auth,command,clock=Date.now}){
 return async request=>{
  try{
   if(request.method!=='POST')return reply(405,{error:'METHOD_NOT_ALLOWED'});
   if(new URL(request.url).search||request.headers.get('origin')!==origin||request.headers.get('sec-fetch-site')&&!['same-origin','none'].includes(request.headers.get('sec-fetch-site')))return reply(403,{error:'ORIGIN_FORBIDDEN'});
   if(!/^application\/json(?:\s*;|\s*$)/i.test(request.headers.get('content-type')??''))return reply(415,{error:'JSON_REQUIRED'});
   const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
   if(!token||token.length>8192)return reply(401,{error:'AUTH_REQUIRED'});
   let input;try{input=normalizeGroupCommand(JSON.parse(await readBoundedGatewayResponse(request,16384,invalid)));}catch{return reply(422,{error:'INVALID_INPUT'});}
   const actor=(await auth.getUser(token))?.id;if(!id(actor))throw error(401,'AUTH_REQUIRED');
   const fresh=async()=>{if((await auth.getUser(token))?.id!==actor)throw error(401,'AUTH_REQUIRED');};
   const result=checkedResult(await command(token,input),input,actor,clock());
   await fresh();
   if(isRead(input.action)){
    // A second authoritative membership/visibility observation before disclosure.
    const current=checkedResult(await command(token,input),input,actor,clock());await fresh();
    if(JSON.stringify(result)!==JSON.stringify(current))throw error(409,'GROUPS_CHANGED');
    // Invitations may expire during the second network hop.
    if(['discover','invitations'].includes(input.action)&&current.some(x=>x.membership==='invited'&&Date.parse(x.inviteUntil)<=clock()))throw error(409,'GROUPS_CHANGED');
    return reply(200,current);
   }
   return reply(200,result);
  }catch(e){const status=[401,403,409,422,429].includes(e?.status)?e.status:503;return reply(status,{error:status===503?'GROUPS_UNAVAILABLE':e.code||'GROUP_FORBIDDEN'});}
 };
}
export function createStudentGroupsCommand({url,publicKey,fetcher=fetch}){
 return async(token,input)=>{
  const r=await fetcher(new URL('/rest/v1/rpc/student_group_command',url),{method:'POST',headers:{apikey:publicKey,authorization:'Bearer '+token,'content-type':'application/json',accept:'application/json'},body:JSON.stringify({_input:input}),cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000)});
  if(!r.ok){if([401,403].includes(r.status))throw error(r.status,'GROUP_FORBIDDEN');if(r.status===409)throw error(409,'GROUP_CONFLICT');if(r.status===400){let e;try{e=JSON.parse(await readBoundedGatewayResponse(r,4096,unavailable));}catch{throw unavailable();}if(e?.code==='22023')throw invalid();if(e?.code==='P0001'&&e.message==='GROUP_RATE_LIMIT')throw error(429,'GROUP_RATE_LIMIT');}throw unavailable();}
  return JSON.parse(await readBoundedGatewayResponse(r,262144,unavailable));
 };
}
