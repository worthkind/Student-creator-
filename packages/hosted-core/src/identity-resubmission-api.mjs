import {readBoundedGatewayResponse} from '../../platform-core/src/bounded-response.mjs';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const validId=v=>typeof v==='string'&&UUID.test(v);
const date=v=>typeof v==='string'&&Number.isFinite(Date.parse(v));
const invalid=()=>Object.assign(Error('INVALID_INPUT'),{code:'22023'});
const unavailable=()=>Error('IDENTITY_RESUBMISSION_UNAVAILABLE');
const respond=(status,data)=>Response.json(data,{status,headers:{'cache-control':'private, no-store','referrer-policy':'no-referrer','x-content-type-options':'nosniff'}});
function parse(input){
 if(!input||typeof input!=='object'||Array.isArray(input))throw invalid();
 const {action}=input;
 const keys=Object.keys(input);const only=allowed=>keys.every(k=>allowed.includes(k));
 if(action==='replace'&&only(['action','requestId'])&&validId(input.requestId))return {name:'replace_identity_request',body:{_previous:input.requestId}};
 if(action==='queue'&&keys.length===1)return {name:'identity_version_queue',body:{}};
 if(action==='access'&&keys.length===1)return {name:'identity_version_access',body:{}};
 if(action==='review'&&only(['action','requestId','uploadId','decision','note','days'])&&validId(input.requestId)&&validId(input.uploadId)&&['approve','reject'].includes(input.decision)&&typeof input.note==='string'&&input.note.trim().length>=10&&input.note.length<=500&&!/[\u0000-\u001f\u007f]/.test(input.note)&&(input.decision==='approve'?Number.isInteger(input.days)&&input.days>=1&&input.days<=730:input.days===undefined))return {name:'review_identity_version',body:{_request:input.requestId,_upload:input.uploadId,_decision:input.decision,_note:input.note.trim(),_days:input.days??null}};
 throw invalid();
}
function project(command,result){
 if(command.name==='identity_version_access'){if(typeof result!=='boolean')throw unavailable();return {allowed:result};}
 if(command.name==='replace_identity_request'){
  if(!validId(result?.requestId)||result.requestId===command.body._previous||!['pending','approved','rejected','revoked'].includes(result.status)||!date(result.expiresAt)||typeof result.replayed!=='boolean'||(!result.replayed&&result.status!=='pending'))throw unavailable();
  return {requestId:result.requestId,status:result.status,expiresAt:result.expiresAt,replayed:result.replayed};
 }
 if(command.name==='identity_version_queue'){
  if(!Array.isArray(result)||result.length>50)throw unavailable();const seen=new Set();
  return result.map(row=>{if(!validId(row?.requestId)||!validId(row.uploadId)||seen.has(row.requestId)||!['clean','malicious','inconclusive'].includes(row.state)||!date(row.expiresAt))throw unavailable();seen.add(row.requestId);return {requestId:row.requestId,uploadId:row.uploadId,state:row.state,expiresAt:row.expiresAt};});
 }
 if(result?.id!==command.body._request||result.status!==(command.body._decision==='approve'?'approved':'rejected')||(result.status==='approved'?!date(result.validUntil):result.validUntil!==null))throw unavailable();
 return {id:result.id,status:result.status,validUntil:result.validUntil};
}
export function createIdentityResubmissionHandler({auth,rpc}){
 return async request=>{
  if(request.method!=='POST')return respond(405,{error:'METHOD_NOT_ALLOWED'});
  const origin=request.headers.get('origin'),site=request.headers.get('sec-fetch-site');
  if(origin&&origin!==new URL(request.url).origin||site&&!['same-origin','none'].includes(site))return respond(403,{error:'ORIGIN_FORBIDDEN'});
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return respond(401,{error:'AUTH_REQUIRED'});
  if(!/^application\/json(?:\s*;|\s*$)/i.test(request.headers.get('content-type')??''))return respond(415,{error:'JSON_REQUIRED'});
  try{
   const actor=(await auth.getUser(token))?.id;if(!validId(actor))return respond(401,{error:'AUTH_REQUIRED'});
   let command;try{command=parse(JSON.parse(await readBoundedGatewayResponse(request,4096,invalid)));}catch{return respond(422,{error:'INVALID_INPUT'});}
   if((await auth.getUser(token))?.id!==actor)return respond(401,{error:'AUTH_REQUIRED'});
   let result=await rpc(token,command.name,command.body);
   if((await auth.getUser(token))?.id!==actor)return respond(401,{error:'AUTH_REQUIRED'});
   // Queue authorization may have been revoked after fetching the rows.
   if(command.name==='identity_version_queue'){
    if(await rpc(token,'identity_version_access',{})!==true)return respond(403,{error:'FORBIDDEN'});
    if((await auth.getUser(token))?.id!==actor)return respond(401,{error:'AUTH_REQUIRED'});
   }
   return respond(200,project(command,result));
  }catch(e){const map={'42501':[403,'FORBIDDEN'],'23505':[409,'CONFLICT'],'22023':[422,'INVALID_INPUT'],'P0002':[404,'NOT_FOUND'],'P0001':[429,'RATE_LIMIT']};const [status,error]=map[e?.code]??[503,'IDENTITY_RESUBMISSION_UNAVAILABLE'];return respond(status,{error});}
 };
}
export function createIdentityResubmissionRpc({url,publicKey,fetcher=fetch}){
 const base=new URL(url);if(base.protocol!=='https:'||base.username||base.password||base.port||base.pathname!=='/'||base.search||base.hash||!base.hostname.endsWith('.supabase.co')||!publicKey)throw unavailable();
 return async(token,name,body)=>{
  if(!['replace_identity_request','identity_version_queue','review_identity_version','identity_version_access'].includes(name))throw unavailable();
  const response=await fetcher(new URL('/rest/v1/rpc/'+name,base),{method:'POST',headers:{apikey:publicKey,authorization:'Bearer '+token,'content-type':'application/json',accept:'application/json'},body:JSON.stringify(body),cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000)});
  const value=JSON.parse(await readBoundedGatewayResponse(response,65536,unavailable));if(!response.ok)throw Object.assign(unavailable(),{code:value?.code});return value;
 };
}
