import {createHmac} from 'node:crypto';
import {readDedicatedSupabaseRuntimeConfig} from '../../../packages/content-core/src/supabase-runtime-config.mjs';
import {createCurrentSupabaseAuth} from '../../../packages/hosted-core/src/supabase-current-auth.mjs';
import {readBoundedGatewayResponse} from '../../../packages/payment-core/src/bounded-response.mjs';

const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const reply=(status,body)=>Response.json(body,{status,headers:{'cache-control':'private, no-store','referrer-policy':'no-referrer','x-content-type-options':'nosniff'}});

export function createAccountOnboardingHandler({env=process.env,fetcher=fetch,getConfig=()=>readDedicatedSupabaseRuntimeConfig(env,{server:true}),getAuth=cfg=>createCurrentSupabaseAuth({url:cfg.url,publicKey:cfg.publishableKey,serverKey:cfg.serverKey,fetcher})}={}){
 return async function POST(request){
  try{
   if(request.method!=='POST')return reply(405,{error:'METHOD_NOT_ALLOWED'});
   if(env.STUDENT_CREATORS_INVITED_ONBOARDING_ENABLED!=='true'||env.APP_DATA_MODE!=='hosted'||env.STUDENT_CREATORS_PROJECT_REF!=='jnkqmlbkkvccnxrgkpno'||env.STUDENT_CREATORS_PUBLIC_REGISTRATION!=='false'||env.STUDENT_CREATORS_PILOT_SEATS!=='1'||env.STUDENT_CREATORS_HOSTED_AUTH_ENABLED!=='true'||env.STUDENT_CREATORS_SUPABASE_SIGNUPS_DISABLED_CONFIRMED!=='true')return reply(503,{error:'ONBOARDING_UNAVAILABLE'});
   const origin=env.STUDENT_CREATORS_AUTH_ORIGIN;
   const target=new URL(request.url);
   if(!origin||new URL(origin).origin!==origin||new URL(origin).protocol!=='https:'||target.origin!==origin||request.headers.get('origin')!==origin)return reply(403,{error:'ORIGIN_FORBIDDEN'});
   if(target.search)return reply(400,{error:'UNEXPECTED_QUERY'});
   if(request.headers.get('content-type')!=='application/json')return reply(415,{error:'JSON_REQUIRED'});
   let body;try{body=await readBoundedGatewayResponse(request,128,()=>Error('INVALID_BODY'));}catch{return reply(400,{error:'INVALID_BODY'});}
   let input;try{input=JSON.parse(body);}catch{return reply(400,{error:'INVALID_BODY'});}
   if(!input||Array.isArray(input)||typeof input!=='object'||Object.keys(input).length)return reply(400,{error:'INVALID_BODY'});
   const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')||'')?.[1];
   if(!token||token.length>8192)return reply(401,{error:'AUTH_REQUIRED'});
   const email=env.STUDENT_CREATORS_PILOT_EMAIL?.trim().toLowerCase();
   const pepper=env.STUDENT_CREATORS_HOSTED_AUTH_PEPPER;
   if(!email||!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)||!/^[A-Za-z0-9_-]{32,128}$/.test(pepper??''))return reply(503,{error:'ONBOARDING_UNAVAILABLE'});
   const cfg=getConfig();if(!cfg||cfg.url!=='https://jnkqmlbkkvccnxrgkpno.supabase.co')return reply(503,{error:'ONBOARDING_UNAVAILABLE'});
   const actor=await getAuth(cfg).getUser(token);
   if(!UUID.test(actor?.id??''))return reply(401,{error:'AUTH_REQUIRED'});
   const recipient=createHmac('sha256',pepper).update('pilot\0'+email).digest('hex');
   const response=await fetcher(new URL('/rest/v1/rpc/initialize_invited_identity',cfg.url),{method:'POST',headers:{apikey:cfg.serverKey,authorization:'Bearer '+cfg.serverKey,'content-type':'application/json',accept:'application/json'},body:JSON.stringify({_user_id:actor.id,_recipient_digest:recipient}),redirect:'error',cache:'no-store',signal:AbortSignal.timeout(8000)});
   if(!response.ok)return reply(503,{error:'ONBOARDING_UNAVAILABLE'});
   const result=JSON.parse(await readBoundedGatewayResponse(response,4096,()=>Error('INVALID_RESULT')));
   if(!result||!UUID.test(result.requestId??'')||!['pending','approved','rejected','revoked'].includes(result.status)||typeof result.expiresAt!=='string'||!Number.isFinite(Date.parse(result.expiresAt)))return reply(503,{error:'ONBOARDING_UNAVAILABLE'});
   return reply(200,{requestId:result.requestId,status:result.status,expiresAt:result.expiresAt});
  }catch{return reply(503,{error:'ONBOARDING_UNAVAILABLE'});}
 };
}
