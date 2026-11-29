import test from 'node:test';
import assert from 'node:assert/strict';
import {createHmac} from 'node:crypto';
import {createAccountOnboardingHandler} from './hosted-account-onboarding.mjs';

const actorId='11111111-1111-4111-8111-111111111111';
const requestId='22222222-2222-4222-8222-222222222222';
const origin='https://student.example';
const env={APP_DATA_MODE:'hosted',STUDENT_CREATORS_PROJECT_REF:'jnkqmlbkkvccnxrgkpno',STUDENT_CREATORS_PUBLIC_REGISTRATION:'false',STUDENT_CREATORS_PILOT_SEATS:'1',STUDENT_CREATORS_HOSTED_AUTH_ENABLED:'true',STUDENT_CREATORS_SUPABASE_SIGNUPS_DISABLED_CONFIRMED:'true',STUDENT_CREATORS_INVITED_ONBOARDING_ENABLED:'true',STUDENT_CREATORS_AUTH_ORIGIN:origin,STUDENT_CREATORS_PILOT_EMAIL:'Pilot@example.test',STUDENT_CREATORS_HOSTED_AUTH_PEPPER:'a'.repeat(40)};
const cfg={url:'https://jnkqmlbkkvccnxrgkpno.supabase.co',publishableKey:'public-test',serverKey:'server-test'};
function fixture(options={}){
 const calls=[];
 const handler=createAccountOnboardingHandler({env:{...env,...options.env},getConfig:()=>options.cfg??cfg,getAuth:()=>({getUser:async token=>{calls.push({token});return options.actor??{id:actorId};}}),fetcher:async(url,init)=>{calls.push({url:String(url),...init});return Response.json(options.result??{requestId,status:'pending',expiresAt:'2027-01-01T00:00:00Z'},{status:options.status??200});}});
 return {calls,handler};
}
function request({body='{}',headers={},url=origin+'/api/account/onboarding',method='POST'}={}){return new Request(url,{method,headers:{origin,authorization:'Bearer aaa.bbb.ccc','content-type':'application/json',...headers},...(method==='POST'?{body}:{})});}

test('initialization uses current actor and server invitation digest, projects no provider secrets',async()=>{
 const {handler,calls}=fixture({result:{requestId,status:'pending',expiresAt:'2027-01-01T00:00:00Z',private_evidence_path:'secret'}});
 const response=await handler(request());assert.equal(response.status,200);
 assert.deepEqual(await response.json(),{requestId,status:'pending',expiresAt:'2027-01-01T00:00:00Z'});
 assert.equal(response.headers.get('cache-control'),'private, no-store');
 assert.equal(calls.length,2);assert.equal(calls[1].url,cfg.url+'/rest/v1/rpc/initialize_invited_identity');
 assert.deepEqual(JSON.parse(calls[1].body),{_user_id:actorId,_recipient_digest:createHmac('sha256',env.STUDENT_CREATORS_HOSTED_AUTH_PEPPER).update('pilot\0pilot@example.test').digest('hex')});
 assert.equal(calls[1].headers.authorization,'Bearer server-test');assert.equal(calls[1].redirect,'error');
});
test('disabled, wrong project, registration and seat guards make zero calls',async()=>{
 for(const override of [{STUDENT_CREATORS_INVITED_ONBOARDING_ENABLED:'false'},{APP_DATA_MODE:'local'},{STUDENT_CREATORS_PROJECT_REF:'other'},{STUDENT_CREATORS_PUBLIC_REGISTRATION:'true'},{STUDENT_CREATORS_PILOT_SEATS:'2'},{STUDENT_CREATORS_SUPABASE_SIGNUPS_DISABLED_CONFIRMED:'false'}]){
  const {handler,calls}=fixture({env:override});assert.equal((await handler(request())).status,503);assert.equal(calls.length,0);
 }
});
test('cross-origin, actor injection, unexpected queries and missing auth denied before network',async()=>{
 for(const [input,status] of [[{headers:{origin:'https://evil.example'}},403],[{body:JSON.stringify({userId:actorId})},400],[{body:'[]'},400],[{body:'null'},400],[{body:'invalid'},400],[{url:origin+'/api/account/onboarding?institution=other'},400],[{headers:{authorization:''}},401],[{headers:{'content-type':'text/plain'}},415],[{method:'GET'},405]]){
  const {handler,calls}=fixture();assert.equal((await handler(request(input))).status,status);assert.equal(calls.length,0);
 }
});
test('revoked or malformed current identity cannot initialize',async()=>{
 const {handler,calls}=fixture({actor:{id:'invalid'}});assert.equal((await handler(request())).status,401);assert.equal(calls.length,1);
});
test('provider denial and malformed response fail closed without exposing details',async()=>{
 for(const options of [{status:403},{result:{requestId,status:'approved',expiresAt:'bad'}},{result:{requestId,status:'verified',expiresAt:'2027-01-01'}}]){
  const {handler}=fixture(options);const response=await handler(request());assert.equal(response.status,503);assert.deepEqual(await response.json(),{error:'ONBOARDING_UNAVAILABLE'});
 }
});
test('terminal and expired records are returned without client-side approval or new request',async()=>{
 const {handler}=fixture({result:{requestId,status:'rejected',expiresAt:'2020-01-01T00:00:00Z'}});const response=await handler(request());assert.equal(response.status,200);assert.equal((await response.json()).status,'rejected');
});
test('oversized requests are rejected before authentication or database dispatch',async()=>{
 const {handler,calls}=fixture();assert.equal((await handler(request({body:' '.repeat(129)}))).status,400);assert.equal(calls.length,0);
});
