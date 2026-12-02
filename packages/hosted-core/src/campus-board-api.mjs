import {readBoundedGatewayResponse} from '../../platform-core/src/bounded-response.mjs';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const id=x=>typeof x==='string'&&UUID.test(x);
const key=x=>typeof x==='string'&&/^[A-Za-z0-9_-]{16,128}$/.test(x);
const fault=(status,code)=>Object.assign(Error(code),{status,code});
const invalid=()=>fault(422,'INVALID_INPUT'),unavailable=()=>fault(503,'CAMPUS_BOARD_UNAVAILABLE');
const kinds=['listing','event'],states=['pending','approved','rejected','removed'];
const shape=(x,keys)=>x&&typeof x==='object'&&!Array.isArray(x)&&Object.keys(x).every(k=>keys.includes(k));
const time=x=>typeof x==='string'&&x.length<=40&&/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,6})?(?:Z|[+-]\d\d:\d\d)$/.test(x)&&Number.isFinite(Date.parse(x));
const price=x=>Number.isSafeInteger(x)&&x>=0&&x<=1000000000;
const text=(x,min,max)=>{if(typeof x!=='string'||x.length>max||x.trim().length<min||/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/.test(x))throw invalid();return x.trim();};
const pickId=x=>{if(!id(x))throw invalid();return x;};
export function campusBoardEnabled(env=process.env){return env.APP_DATA_MODE==='hosted'&&env.STUDENT_CREATORS_CAMPUS_BOARD_ENABLED==='true'&&env.STUDENT_CREATORS_CAMPUS_BOARD_SCHEMA_READY==='true';}
export function normalizeCampusCommand(input){
 if(!shape(input,['action','kind','id','q','beforeId','beforeCreatedAt','title','description','priceKobo','startsAt','expiresAt','venue','creationKey','decision','reason','reportId']))throw invalid();
 const action=input.action;
 if(['list','own','queue','reports'].includes(action)){
  if(!shape(input,['action','kind','q','beforeId','beforeCreatedAt'])||!kinds.includes(input.kind)||action!=='list'&&input.q!==undefined)throw invalid();
  const cursor=input.beforeId!==undefined||input.beforeCreatedAt!==undefined;
  if(cursor&&(!id(input.beforeId)||!time(input.beforeCreatedAt)))throw invalid();
  return {action,kind:input.kind,...(input.q!==undefined?{q:text(input.q,0,80)}:{}),...(cursor?{beforeId:input.beforeId,beforeCreatedAt:input.beforeCreatedAt}:{})};
 }
 if(action==='create'){
  if(!kinds.includes(input.kind)||!key(input.creationKey))throw invalid();
  const common=['action','kind','title','description','creationKey'];
  const result={action,kind:input.kind,title:text(input.title,3,120),description:text(input.description,10,2000),creationKey:input.creationKey};
  if(input.kind==='listing'){
   if(!shape(input,[...common,'priceKobo'])||!price(input.priceKobo))throw invalid();return {...result,priceKobo:input.priceKobo};
  }
  if(!shape(input,[...common,'startsAt','expiresAt','venue'])||!time(input.startsAt)||!time(input.expiresAt)||Date.parse(input.expiresAt)<=Date.parse(input.startsAt))throw invalid();
  return {...result,startsAt:input.startsAt,expiresAt:input.expiresAt,venue:text(input.venue,3,120)};
 }
 if(action==='remove'){if(!shape(input,['action','id']))throw invalid();return {action,id:pickId(input.id)};}
 if(action==='report'){if(!shape(input,['action','id','reason']))throw invalid();return {action,id:pickId(input.id),reason:text(input.reason,10,1000)};}
 if(action==='moderate'){if(!shape(input,['action','id','decision','reason'])||!['approve','reject','hide'].includes(input.decision))throw invalid();return {action,id:pickId(input.id),decision:input.decision,reason:text(input.reason,5,1000)};}
 if(action==='reviewReport'){if(!shape(input,['action','reportId','decision','reason'])||!['dismiss','hide'].includes(input.decision))throw invalid();return {action,reportId:pickId(input.reportId),decision:input.decision,reason:text(input.reason,5,1000)};}
 throw invalid();
}
function projection(r,kind){
 if(!r||!id(r.id)||!id(r.ownerId)||!id(r.campusId)||r.kind!==kind||typeof r.title!=='string'||r.title.length>120||typeof r.description!=='string'||r.description.length>2000||!states.includes(r.status)||!time(r.createdAt)||!time(r.expiresAt)||typeof r.displayName!=='string'||r.displayName.length>60||typeof r.handle!=='string'||r.handle.length>24||typeof r.canContact!=='boolean')throw unavailable();
 if(kind==='listing'&&(!price(r.priceKobo)||r.startsAt!==null||r.venue!==null)||kind==='event'&&(r.priceKobo!==null||!time(r.startsAt)||typeof r.venue!=='string'||r.venue.length>120||r.canContact))throw unavailable();
 return {id:r.id,ownerId:r.ownerId,campusId:r.campusId,kind,title:r.title,description:r.description,priceKobo:r.priceKobo,startsAt:r.startsAt,venue:r.venue,status:r.status,createdAt:r.createdAt,expiresAt:r.expiresAt,displayName:r.displayName,handle:r.handle,canContact:r.canContact};
}
function rows(value,input,actor){
 if(!Array.isArray(value)||value.length>20)throw unavailable();
 const mapped=value.map(r=>{
  if(input.action==='reports'){
   if(!id(r?.reportId)||typeof r.reason!=='string'||r.reason.length>1000||!time(r.reportedAt))throw unavailable();
   const entry=projection(r.entry,input.kind);if(entry.ownerId===actor)throw unavailable();
   return {reportId:r.reportId,reason:r.reason,reportedAt:r.reportedAt,entry};
  }
  const x=projection(r,input.kind);
  if(input.action==='list'&&x.status!=='approved'||input.action==='own'&&x.ownerId!==actor||input.action==='queue'&&(x.ownerId===actor||x.status!=='pending'))throw unavailable();
  return x;
 });
 if(new Set(mapped.map(x=>x.reportId??x.id)).size!==mapped.length)throw unavailable();return mapped;
}
const reply=(status,body)=>Response.json(body,{status,headers:{'cache-control':'private, no-store','referrer-policy':'no-referrer','x-content-type-options':'nosniff'}});
export function createCampusBoardHandler({origin,auth,command,clock=Date.now}){
 return async request=>{
  try{
   if(request.method!=='POST')return reply(405,{error:'METHOD_NOT_ALLOWED'});
   if(request.headers.get('origin')!==origin||request.headers.get('sec-fetch-site')&&!['same-origin','none'].includes(request.headers.get('sec-fetch-site')))return reply(403,{error:'ORIGIN_FORBIDDEN'});
   if(!/^application\/json(?:\s*;|\s*$)/i.test(request.headers.get('content-type')??''))return reply(415,{error:'JSON_REQUIRED'});
   const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
   if(!token||token.length>8192)return reply(401,{error:'AUTH_REQUIRED'});
   let input;try{input=normalizeCampusCommand(JSON.parse(await readBoundedGatewayResponse(request,16384,invalid)));}catch{return reply(422,{error:'INVALID_INPUT'});}
   const actor=(await auth.getUser(token))?.id;if(!id(actor))throw fault(401,'AUTH_REQUIRED');
   const fresh=async()=>{if((await auth.getUser(token))?.id!==actor)throw fault(401,'AUTH_REQUIRED');};
   const result=await command(token,input);await fresh();
   if(['list','own','queue','reports'].includes(input.action)){
    const initial=rows(result,input,actor),current=rows(await command(token,input),input,actor);await fresh();
    const allowed=new Map(current.map(x=>[x.reportId??x.id,JSON.stringify(x)]));
    return reply(200,initial.filter(x=>allowed.get(x.reportId??x.id)===JSON.stringify(x)&&(input.action!=='list'||Date.parse(x.expiresAt)>clock())));
   }
   if(input.action==='create'){
    const item=projection(result,input.kind);
    if(item.ownerId!==actor||!['pending','approved','rejected','removed'].includes(item.status)||item.title!==input.title||item.description!==input.description||input.kind==='listing'&&item.priceKobo!==input.priceKobo||input.kind==='event'&&(Date.parse(item.startsAt)!==Date.parse(input.startsAt)||Date.parse(item.expiresAt)!==Date.parse(input.expiresAt)||item.venue!==input.venue))throw unavailable();
    return reply(200,item);
   }
   if(input.action==='remove'){
    if(result?.id!==input.id||result.ownerId!==actor||result.status!=='removed')throw unavailable();return reply(200,{id:input.id,status:'removed'});
   }
   if(input.action==='moderate'){
    const status={approve:'approved',reject:'rejected',hide:'removed'}[input.decision];
    if(result?.id!==input.id||!id(result.ownerId)||result.ownerId===actor||result.status!==status)throw unavailable();return reply(200,{id:input.id,status});
   }
   if(input.action==='report'){
    if(result?.id!==input.id||!id(result.reportId)||result.reporterId!==actor)throw unavailable();return reply(200,{id:input.id,reportId:result.reportId});
   }
   if(input.action==='reviewReport'){
    const status=input.decision==='hide'?'hidden':'dismissed';if(result?.reportId!==input.reportId||result.status!==status)throw unavailable();return reply(200,{reportId:input.reportId,status});
   }
   throw unavailable();
  }catch(e){const status=[401,403,409,422,429].includes(e?.status)?e.status:503;return reply(status,{error:status===503?'CAMPUS_BOARD_UNAVAILABLE':e.code||'CAMPUS_BOARD_FORBIDDEN'});}
 };
}
export function createCampusBoardCommand({url,publicKey,fetcher=fetch}){
 return async(token,input)=>{
  const r=await fetcher(new URL('/rest/v1/rpc/campus_board_command',url),{method:'POST',headers:{apikey:publicKey,authorization:'Bearer '+token,'content-type':'application/json',accept:'application/json'},body:JSON.stringify({_input:input}),cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000)});
  if(!r.ok){if([401,403].includes(r.status))throw fault(r.status,'CAMPUS_BOARD_FORBIDDEN');if(r.status===409)throw fault(409,'CAMPUS_BOARD_CONFLICT');if(r.status===400){let err;try{err=JSON.parse(await readBoundedGatewayResponse(r,4096,unavailable));}catch{throw unavailable();}if(err?.code==='22023')throw invalid();if(err?.code==='P0001'&&err.message==='CAMPUS_BOARD_RATE_LIMIT')throw fault(429,'CAMPUS_BOARD_RATE_LIMIT');}throw unavailable();}
  return JSON.parse(await readBoundedGatewayResponse(r,262144,unavailable));
 };
}
