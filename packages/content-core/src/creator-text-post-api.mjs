import {readBoundedGatewayResponse} from '../../platform-core/src/bounded-response.mjs';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const validId=v=>typeof v==='string'&&UUID.test(v);
const JWT=/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/;
const KEY=/^[A-Za-z0-9_-]{16,128}$/;
const categories=['stories','entertainment','campus','events','projects','skills','technology','education','other'];
const visibility=['public','students','private'];
const statuses=['draft','in_review','rejected','published','taken_down'];
const validPrice=v=>Number.isSafeInteger(v)&&(v===0||v>=20000&&v<=1000000000);
const reads=['discover','own','queue','queue_access'];
const fail=(code='INVALID_INPUT')=>Object.assign(Error(code),{code});
const invalid=()=>fail('INVALID_INPUT');
const unavailable=()=>fail('UNAVAILABLE');
const reply=(status,body)=>Response.json(body,{status,headers:{'cache-control':'private, no-store','referrer-policy':'no-referrer','x-content-type-options':'nosniff'}});
const str=(v,min,max)=>{if(typeof v!=='string'||v.length>max||v.trim().length<min||/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/u.test(v))throw invalid();return v.trim();};
const only=(input,allowed)=>{if(Object.keys(input).some(k=>!allowed.includes(k)))throw invalid();};
export function normalizeTextPostCommand(input){
 if(!input||typeof input!=='object'||Array.isArray(input))throw invalid();
 const {action}=input;
 if(reads.includes(action)){
  if(action==='discover'){
   only(input,['action','q','creatorId','postId','limit']);const q=str(input.q??'',0,80);if(q.length===1)throw invalid();
   if(input.creatorId!==undefined&&!validId(input.creatorId)||input.postId!==undefined&&!validId(input.postId))throw invalid();
   const limit=input.limit??24;if(!Number.isInteger(limit)||limit<1||limit>24)throw invalid();
   return {action,q,...(input.creatorId?{creatorId:input.creatorId}:{}),...(input.postId?{postId:input.postId}:{}),...(input.limit!==undefined?{limit}:{})};
  }
  only(input,['action']);return {action};
 }
 if(!['create','edit','submit','approve','reject','remove'].includes(action)||typeof input.key!=='string'||!KEY.test(input.key))throw invalid();
 const result={action,key:input.key};
 const target=action==='create'?[]:['id','version'];
 if(target.length){if(typeof input.id!=='string'||!UUID.test(input.id)||!Number.isInteger(input.version)||input.version<1||input.version>2147483646)throw invalid();Object.assign(result,{id:input.id,version:input.version});}
 if(['create','edit'].includes(action)){
  only(input,['action','key',...target,'title','body','category','visibility','rightsAttested','priceKobo']);
  if(!categories.includes(input.category)||!visibility.includes(input.visibility)||input.rightsAttested!==true)throw invalid();
  if(input.priceKobo!==undefined&&(!validPrice(input.priceKobo)||input.priceKobo>0&&input.visibility==='private'))throw invalid();
  return {...result,...(input.priceKobo!==undefined?{priceKobo:input.priceKobo}:{}),title:str(input.title,3,160),body:str(input.body,3,4000),category:input.category,visibility:input.visibility,rightsAttested:true};
 }
 if(action==='submit'){only(input,['action','key',...target]);return result;}
 only(input,['action','key',...target,'reason']);return {...result,reason:str(input.reason,5,1000)};
}
function projectRows(rows,command,actor){
 if(!Array.isArray(rows)||rows.length>(command.action==='discover'?(command.limit??24):50))throw unavailable();
 const seen=new Set();return rows.map(r=>{
  if(!r||typeof r.id!=='string'||!UUID.test(r.id)||!validId(r.creatorId)||seen.has(r.id)||!statuses.includes(r.status)||!visibility.includes(r.visibility)||!categories.includes(r.category)||!Number.isInteger(r.version)||r.version<1||!(r.publishedAt===null||(typeof r.publishedAt==='string'&&Number.isFinite(Date.parse(r.publishedAt))))||typeof r.title!=='string'||r.title.length>160||typeof r.displayName!=='string'||r.displayName.length>60||typeof r.handle!=='string'||! /^[a-z][a-z0-9_]{2,23}$/.test(r.handle))throw unavailable();
  seen.add(r.id);
  if(command.action==='own'&&r.creatorId!==actor)throw unavailable();
  if(command.action==='queue'&&(r.status!=='in_review'||r.creatorId===actor))throw unavailable();
  if(command.action==='discover'&&(r.status!=='published'||r.visibility==='private'||(!actor&&r.visibility!=='public')||(command.creatorId&&r.creatorId!==command.creatorId)||(command.postId&&r.id!==command.postId)||!Number.isFinite(Date.parse(r.publishedAt))))throw unavailable();
  if(!validPrice(r.priceKobo)||r.priceKobo>0&&r.visibility==='private')throw unavailable();
  const discovery=command.action==='discover';
  if(discovery&&(typeof r.accessAvailable!=='boolean'||!actor&&r.accessAvailable||actor&&r.priceKobo===0&&!r.accessAvailable||!r.accessAvailable&&Object.hasOwn(r,'body')))throw unavailable();
  const full=!discovery||r.accessAvailable;
  if(full&&(typeof r.body!=='string'||r.body.length>4000))throw unavailable();
  return {id:r.id,creatorId:r.creatorId,title:r.title,category:r.category,visibility:r.visibility,status:r.status,version:r.version,publishedAt:r.publishedAt??null,displayName:r.displayName,handle:r.handle,priceKobo:r.priceKobo,...(discovery?{accessAvailable:r.accessAvailable}:{}),...(full?{body:r.body}:{})};
 });
}
export function createTextPostHandler({auth,studentAuth,rpc}){
 return async request=>{
  if(request.method!=='POST')return reply(405,{error:'METHOD_NOT_ALLOWED'});
  const site=request.headers.get('sec-fetch-site'),origin=request.headers.get('origin');
  if((site&&!['same-origin','none'].includes(site))||(origin&&origin!==new URL(request.url).origin))return reply(403,{error:'ORIGIN_FORBIDDEN'});
  if(!/^application\/json(?:\s*;|\s*$)/i.test(request.headers.get('content-type')??''))return reply(415,{error:'JSON_REQUIRED'});
  const header=request.headers.get('authorization'),token=header?/^Bearer ([^\s]+)$/i.exec(header)?.[1]:null;
  if(header&&(!token||token.length>8192||!JWT.test(token)))return reply(401,{error:'AUTH_REQUIRED'});
  try{
   const actor=token?(await auth.getUser(token))?.id:null;
   if(token&&!validId(actor))return reply(401,{error:'AUTH_REQUIRED'});
   let command;try{command=normalizeTextPostCommand(JSON.parse(await readBoundedGatewayResponse(request,32768,invalid)));}catch{return reply(422,{error:'INVALID_INPUT'});}
   if(!actor&&command.action!=='discover')return reply(401,{error:'AUTH_REQUIRED'});
   if(actor&&(await auth.getUser(token))?.id!==actor)return reply(401,{error:'AUTH_REQUIRED'});
   const result=await rpc(token,command);
   if(actor&&(await auth.getUser(token))?.id!==actor)return reply(401,{error:'AUTH_REQUIRED'});
   // Discovery returns full student-only bodies to signed-in viewers. A
   // still-current session alone is insufficient after eligibility changes.
   if(actor&&command.action==='discover'){
    if((await studentAuth.getUser(token))?.id!==actor)return reply(403,{error:'STUDENT_REQUIRED'});
    // Re-read the existing authorization-filtered projection after the external
    // eligibility lookup. Never release a row whose projected version changed.
    if((await auth.getUser(token))?.id!==actor)return reply(401,{error:'AUTH_REQUIRED'});
    const initial=projectRows(result,command,actor);
    const current=projectRows(await rpc(token,command),command,actor);
    if((await auth.getUser(token))?.id!==actor)return reply(401,{error:'AUTH_REQUIRED'});
    const allowed=new Map(current.map(r=>[r.id,JSON.stringify(r)]));
    return reply(200,initial.filter(r=>allowed.get(r.id)===JSON.stringify(r)));
   }
   if(command.action==='queue_access'){
    if(typeof result!=='boolean')throw unavailable();
    return reply(200,{allowed:result});
   }
   if(command.action==='queue'){
    if(await rpc(token,{action:'queue_access'})!==true)return reply(403,{error:'FORBIDDEN'});
    if((await auth.getUser(token))?.id!==actor)return reply(401,{error:'AUTH_REQUIRED'});
    const initial=projectRows(result,command,actor);
    const current=projectRows(await rpc(token,command),command,actor);
    if(await rpc(token,{action:'queue_access'})!==true)return reply(403,{error:'FORBIDDEN'});
    if((await auth.getUser(token))?.id!==actor)return reply(401,{error:'AUTH_REQUIRED'});
    const allowed=new Map(current.map(r=>[r.id,JSON.stringify(r)]));
    return reply(200,initial.filter(r=>allowed.get(r.id)===JSON.stringify(r)));
   }
   if(reads.includes(command.action))return reply(200,projectRows(result,command,actor));
   const expected={create:'draft',edit:'draft',submit:'in_review',approve:'published',reject:'rejected',remove:'taken_down'}[command.action];
   if(!result||!validId(result.id)||(command.id&&result.id!==command.id)||result.status!==expected||!Number.isInteger(result.version)||result.version!==(command.version===undefined?1:command.version+1))throw unavailable();
   return reply(200,{id:result.id,status:result.status,version:result.version});
  }catch(e){const codes={'42501':[403,'FORBIDDEN'],'23505':[409,'CONFLICT'],'22023':[422,'INVALID_INPUT'],'P0002':[404,'NOT_FOUND'],'P0001':[429,'RATE_LIMIT']};const [status,error]=codes[e?.code]??[503,'TEXT_POSTS_UNAVAILABLE'];return reply(status,{error});}
 };
}
export function createTextPostRpc({url,publicKey,fetcher=fetch}){
 const base=new URL(url);if(base.protocol!=='https:'||base.username||base.password||base.port||base.pathname!=='/'||base.search||base.hash||!base.hostname.endsWith('.supabase.co')||!publicKey)throw unavailable();
 return async(token,command)=>{
  const response=await fetcher(new URL('/rest/v1/rpc/creator_text_post_command',base),{method:'POST',headers:{apikey:publicKey,...(token?{authorization:'Bearer '+token}:{}),'content-type':'application/json',accept:'application/json'},body:JSON.stringify({_input:command}),cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000)});
  const result=JSON.parse(await readBoundedGatewayResponse(response,1048576,unavailable));if(!response.ok)throw fail(result?.code);return result;
 };
}
