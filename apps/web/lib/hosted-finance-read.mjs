import {readSupabaseRuntimeConfig} from '../../../packages/content-core/src/supabase-runtime-config.mjs';
import {readBoundedGatewayResponse} from '../../../packages/platform-core/src/bounded-response.mjs';
const REF='jnkqmlbkkvccnxrgkpno';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const id=v=>typeof v==='string'&&UUID.test(v);
function timestamp(v){
 if(typeof v!=='string'||v.length>40)return false;
 const m=/^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.\d{1,6})?(?:Z|[+-]\d\d:\d\d)$/.exec(v);
 if(!m||!Number.isFinite(Date.parse(v)))return false;
 const [year,month,day,hour,minute,second]=m.slice(1).map(Number);
 const leap=year%4===0&&(year%100!==0||year%400===0),days=[31,leap?29:28,31,30,31,30,31,31,30,31,30,31];
 return month>=1&&month<=12&&day>=1&&day<=days[month-1]&&hour<24&&minute<60&&second<60;
}
const statuses=new Set(['created','pending','verification_pending','paid','failed','cancelled','expired','disputed','refund_pending','refunded','chargeback']);
const fail=(status,code)=>Object.assign(Error(code),{status});
const response=(status,body)=>Response.json(body,{status,headers:{'cache-control':'private, no-store','referrer-policy':'no-referrer','x-content-type-options':'nosniff'}});
export function financeReadConfig(env){
 if(env.APP_DATA_MODE!=='hosted'||(env.STUDENT_CREATORS_STAGING_APPROVED!=='true'&&env.STUDENT_CREATORS_ENVIRONMENT!=='production')||env.STUDENT_CREATORS_PROJECT_REF!==REF||env.STUDENT_CREATORS_PUBLIC_REGISTRATION!=='false')throw fail(503,'FINANCE_UNAVAILABLE');
 const c=readSupabaseRuntimeConfig(env);
 if(!c||c.url!=='https://'+REF+'.supabase.co')throw fail(503,'FINANCE_UNAVAILABLE');
 const key=c.publishableKey;
 if(/^sb_publishable_[A-Za-z0-9_-]{12,}$/.test(key))return c;
 try{if(!/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(key)||key.length>4096)throw Error();const p=JSON.parse(Buffer.from(key.split('.')[1],'base64url').toString('utf8'));if(p.role==='anon'&&p.ref===REF)return c;}catch{}
 throw fail(503,'FINANCE_UNAVAILABLE');
}
export function createFinanceReadHandler({env=process.env,fetcher=fetch,config=()=>financeReadConfig(env),lessonId=null}={}){
 return async function GET(request){
  try{
   if(request.method!=='GET')return response(405,{error:'METHOD_NOT_ALLOWED'});
   if(new URL(request.url).search)return response(400,{error:'UNEXPECTED_QUERY'});
   const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')||'')?.[1];
   if(!token||token.length>8192)return response(401,{error:'AUTH_REQUIRED'});
   const c=config();const headers={apikey:c.publishableKey,authorization:'Bearer '+token,accept:'application/json'};
   async function read(path,params={},body=null){
    const url=new URL(path,c.url);for(const [k,v] of Object.entries(params))url.searchParams.set(k,v);
    const r=await fetcher(url,{headers:{...headers,...(body?{'content-type':'application/json'}:{})},method:body?'POST':'GET',...(body?{body:JSON.stringify(body)}:{}),redirect:'error',cache:'no-store',signal:AbortSignal.timeout(8000)});
    if(r.status===401||r.status===403)throw fail(401,'AUTH_REQUIRED');
    if(!r.ok)throw fail(503,'FINANCE_UNAVAILABLE');
    return JSON.parse(await readBoundedGatewayResponse(r,262144,()=>fail(503,'FINANCE_UNAVAILABLE')));
   }
   const validUser=u=>id(u?.id)&&u.is_anonymous!==true&&typeof u.email_confirmed_at==='string'&&u.email_confirmed_at.length>0;
   const user=await read('/auth/v1/user');
   if(!validUser(user))return response(401,{error:'AUTH_REQUIRED'});
   async function currentProfile(){
    const rows=await read('/rest/v1/student_profiles',{select:'user_id,suspended',user_id:'eq.'+user.id,limit:'1'});
    if(!Array.isArray(rows)||rows.length!==1||rows[0]?.user_id!==user.id||rows[0].suspended!==false)throw fail(403,'ACCOUNT_UNAVAILABLE');
   }
   async function confirmSession(){
    const latest=await read('/auth/v1/user');
    if(!validUser(latest)||latest.id!==user.id)throw fail(401,'AUTH_REQUIRED');
    // Restrictive profile RLS denies revoked sessions. Re-read after provider
    // calls so a session invalidated during a financial read cannot return data.
    await currentProfile();
   }
   // The invoker RPC checks the profile and its restrictive session RLS in
   // the same database snapshot as the financial rows. No raw-table fallback.
   const quote=lessonId!==null;
   if(quote&&!id(lessonId))return response(404,{error:'CONTENT_UNAVAILABLE'});
   const snapshot=await read(quote?'/rest/v1/rpc/my_checkout_quote_snapshot':'/rest/v1/rpc/my_purchase_snapshot',quote?{_content_id:lessonId}:{});
   if(snapshot===null)return response(403,{error:'ACCOUNT_UNAVAILABLE'});
   if(!snapshot||typeof snapshot!=='object'||Array.isArray(snapshot)||snapshot.buyerId!==user.id||!timestamp(snapshot.asOf))throw fail(503,'FINANCE_UNAVAILABLE');
   if(quote){
    if(snapshot.contentId!==lessonId||typeof snapshot.accessAvailable!=='boolean')throw fail(503,'FINANCE_UNAVAILABLE');
    const rows=snapshot.listings,access=snapshot.accessAvailable;
    if(!Array.isArray(rows)||rows.length>1)throw fail(503,'FINANCE_UNAVAILABLE');
    if(rows.length===1&&(rows[0]?.content_id!==lessonId||rows[0].state!=='active'||rows[0].currency!=='NGN'||!Number.isSafeInteger(rows[0].price_kobo)||rows[0].price_kobo<20000))return response(404,{error:'CONTENT_UNAVAILABLE'});
    await confirmSession();
    if(!rows.length&&!access)return response(404,{error:'CONTENT_UNAVAILABLE'});
    // Quote only. The checkout transaction owns price and access authority.
    return response(200,{priceKobo:access?null:rows[0].price_kobo,currency:'NGN',accessAvailable:access});
   }
   const orders=snapshot.orders;
   if(!Array.isArray(orders)||orders.length>101||orders.some(o=>o?.buyer_id!==user.id||!id(o.id)||!id(o.content_id)||o.currency!=='NGN'||!Number.isSafeInteger(o.amount_kobo)||o.amount_kobo<20000||!['test','live'].includes(o.environment)||!timestamp(o.created_at)||!statuses.has(o.status))||new Set(orders.map(o=>o.id)).size!==orders.length)throw fail(503,'FINANCE_UNAVAILABLE');
   for(const o of orders){
    const e=o.entitlement;
    if(e!==null&&(!e||typeof e!=='object'||Array.isArray(e)||e.buyer_id!==user.id||e.order_id!==o.id||e.content_id!==o.content_id||!['active','revoked','suspended'].includes(e.state)||(e.expires_at===null?o.environment==='live':!timestamp(e.expires_at))))throw fail(503,'FINANCE_UNAVAILABLE');
   }
   await confirmSession();
   const now=Math.max(Date.now(),Date.parse(snapshot.asOf));
   const own=orders.slice(0,100).map(o=>{const e=o.entitlement;return {id:o.id,contentId:o.content_id,amountKobo:o.amount_kobo,currency:o.currency,environment:o.environment,status:o.status,createdAt:o.created_at,accessRecorded:o.status==='paid'&&e?.state==='active'&&(e.expires_at===null||Date.parse(e.expires_at)>now)};});
   // A consistent historical observation, never a media or text access grant.
   return response(200,{orders:own,truncated:orders.length>100});
  }catch(e){const status=[401,403].includes(e.status)?e.status:503;return response(status,{error:status===401?'AUTH_REQUIRED':status===403?'ACCOUNT_UNAVAILABLE':'FINANCE_UNAVAILABLE'});}
 };
}
