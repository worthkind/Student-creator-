import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash,createHmac} from 'node:crypto';
import {buildHostedClassTokenRoute,buildHostedLearningWebhook} from '../src/hosted-livekit-class.mjs';
import {broadcastUiEnabled,buildBroadcastRoute} from '../src/creator-broadcast-runtime.mjs';

const project='jnkqmlbkkvccnxrgkpno',origin='https://app.example.invalid';
const userId='11111111-1111-4111-8111-111111111111',sessionId='22222222-2222-4222-8222-222222222222';
const classId='33333333-3333-4333-8333-333333333333',room='wk-class-'+classId;
const environment={APP_DATA_MODE:'hosted',STUDENT_CREATORS_ENVIRONMENT:'production',STUDENT_CREATORS_PROJECT_REF:project,
 STUDENT_CREATORS_PUBLIC_REGISTRATION:'false',SUPABASE_URL:'https://'+project+'.supabase.co',
 SUPABASE_PUBLISHABLE_KEY:'sb_publishable_synthetic_fixture',SUPABASE_SECRET_KEY:'sb_secret_synthetic_fixture',
 STUDENT_CREATORS_LIVEKIT_ENABLED:'true',STUDENT_CREATORS_LIVEKIT_ORIGIN:origin,
 LIVEKIT_URL:'wss://livekit.example.invalid',LIVEKIT_API_KEY:'synthetic_livekit_key',LIVEKIT_API_SECRET:'synthetic_livekit_secret_for_tests',
 STUDENT_CREATORS_BROADCASTS_ENABLED:'true',STUDENT_CREATORS_BROADCAST_SCHEMA_READY:'true',STUDENT_CREATORS_BROADCAST_WORKER_READY:'true'};
const profiles=[{STUDENT_CREATORS_PAYSTACK_TEST_ENABLED:'true',STUDENT_CREATORS_REAL_PAYMENT_ENABLED:'false'},
 {STUDENT_CREATORS_ENVIRONMENT:'staging',STUDENT_CREATORS_STAGING_APPROVED:'true',STUDENT_CREATORS_PAYSTACK_TEST_ENABLED:'true',STUDENT_CREATORS_REAL_PAYMENT_ENABLED:'true'}];
const encode=value=>Buffer.from(JSON.stringify(value)).toString('base64url');
function fixture({active=true,eligible=true}={}){
 const calls=[],accessToken=encode({alg:'HS256'})+'.'+encode({sub:userId,session_id:sessionId,role:'authenticated',exp:Math.floor(Date.now()/1000)+3600})+'.signature';
 const grant={room,identity:'student-'+userId,role:'participant',capacity:12,ready:true,endsAt:new Date(Date.now()+3600000).toISOString()};
 const fetcher=async(input,options)=>{
  const url=new URL(input);calls.push({host:url.hostname,path:url.pathname});
  if(url.origin===environment.SUPABASE_URL){
   if(url.pathname==='/auth/v1/user')return Response.json({id:userId,email:'synthetic@example.invalid',email_confirmed_at:'2026-12-01T00:00:00Z',is_anonymous:false});
   if(url.pathname==='/rest/v1/rpc/student_creators_session_active'){
    assert.deepEqual(JSON.parse(options.body),{_user_id:userId,_session_id:sessionId});return Response.json(active);
   }
   if(url.pathname==='/rest/v1/rpc/affiliation_eligible')return Response.json(eligible);
   if(url.pathname==='/rest/v1/rpc/authorized_hosted_class_room'){
    assert.deepEqual(JSON.parse(options.body),{_actor:userId,_class:classId});return Response.json(grant);
   }
   if(url.pathname==='/rest/v1/rpc/record_hosted_class_presence'){
    assert.deepEqual(JSON.parse(options.body),{_event:'synthetic-event-0001',_class:classId,_actor:userId,_kind:'joined'});return Response.json(true);
   }
   if(url.pathname==='/rest/v1/rpc/creator_broadcast_command'){
    assert.deepEqual(JSON.parse(options.body),{_input:{action:'list'}});return Response.json([]);
   }
  }
  if(url.origin==='https://livekit.example.invalid'&&url.pathname==='/twirp/livekit.RoomService/ListRooms'){
   assert.deepEqual(JSON.parse(options.body),{names:[room]});return Response.json({rooms:[{name:room,maxParticipants:12}]});
  }
  assert.fail('Unexpected provider operation: '+url.origin+url.pathname);
 };
 return {calls,accessToken,fetcher};
}
const classRequest=accessToken=>new Request(origin+'/api/classes/'+classId+'/hosted-room-token',{method:'POST',headers:{origin,authorization:'Bearer '+accessToken}});

test('actual class token and signed attendance routes work independently of payment selection',async()=>{
 for(const profile of profiles){
  const env={...environment,...profile},result=fixture();
  const response=await buildHostedClassTokenRoute({getEnv:()=>env,fetcher:result.fetcher})(classRequest(result.accessToken),{classId});
  assert.equal(response.status,200);
  const body=await response.json(),parts=body.token.split('.'),claims=JSON.parse(Buffer.from(parts[1],'base64url'));
  assert.equal(body.role,'participant');assert.equal(claims.sub,'student-'+userId);assert.equal(claims.video.room,room);
  assert.equal(claims.video.canSubscribe,true);assert.equal(claims.video.canPublish,false);assert.equal(claims.video.roomAdmin,false);
  assert.equal(parts[2],createHmac('sha256',env.LIVEKIT_API_SECRET).update(parts[0]+'.'+parts[1]).digest('base64url'));
  assert.equal(result.calls.filter(call=>call.path.endsWith('/authorized_hosted_class_room')).length,3);
  const raw=JSON.stringify({id:'synthetic-event-0001',event:'participant_joined',room:{name:room},participant:{identity:'student-'+userId}});
  const data=encode({alg:'HS256'})+'.'+encode({iss:env.LIVEKIT_API_KEY,exp:Math.floor(Date.now()/1000)+120,sha256:createHash('sha256').update(raw).digest('base64')});
  const authorization=data+'.'+createHmac('sha256',env.LIVEKIT_API_SECRET).update(data).digest('base64url');
  const webhook=buildHostedLearningWebhook({getEnv:()=>env,fetcher:result.fetcher});
  assert.equal((await webhook(new Request(origin+'/api/webhooks/livekit',{method:'POST',headers:{authorization},body:raw}))).status,200);
  const before=result.calls.length;
  assert.equal((await webhook(new Request(origin+'/api/webhooks/livekit',{method:'POST',headers:{authorization:data+'.invalid'},body:raw}))).status,401);
  assert.equal(result.calls.length,before);
 }
});

test('approved broadcast composition does not mistake payment selection for viewer authorization',async()=>{
 for(const profile of profiles){
  const env={...environment,...profile},result=fixture();
  assert.equal(broadcastUiEnabled(env),true);
  const response=await buildBroadcastRoute({env,fetcher:result.fetcher})(new Request(origin+'/api/broadcasts',{method:'POST',headers:{origin,authorization:'Bearer '+result.accessToken,'content-type':'application/json'},body:'{"action":"list"}'}));
  assert.equal(response.status,200);assert.deepEqual(await response.json(),[]);
  assert.ok(result.calls.some(call=>call.path.endsWith('/creator_broadcast_command')));
  assert.equal(result.calls.some(call=>call.host==='livekit.example.invalid'),false);
 }
});

test('payment-independent LiveKit retains configuration, session and student denials',async()=>{
 for(const changes of [{STUDENT_CREATORS_ENVIRONMENT:'staging',STUDENT_CREATORS_STAGING_APPROVED:'false'},
  {APP_DATA_MODE:'local'},{STUDENT_CREATORS_PROJECT_REF:'aaaaaaaaaaaaaaaaaaaa'},
  {STUDENT_CREATORS_PUBLIC_REGISTRATION:'true'},{STUDENT_CREATORS_LIVEKIT_ENABLED:'false'},
  {STUDENT_CREATORS_LIVEKIT_TEST_ENABLED:'true'},{LIVEKIT_API_SECRET:''}]){
  const result=fixture();
  assert.equal((await buildHostedClassTokenRoute({getEnv:()=>({...environment,...profiles[0],...changes}),fetcher:result.fetcher})(classRequest(result.accessToken),{classId})).status,503);
  assert.equal((await buildBroadcastRoute({env:{...environment,...profiles[0],...changes},fetcher:result.fetcher})(new Request(origin+'/api/broadcasts',{method:'POST',headers:{origin,authorization:'Bearer '+result.accessToken,'content-type':'application/json'},body:'{"action":"list"}'}))).status,503);
  assert.deepEqual(result.calls,[]);
 }
 for(const state of [{active:false},{eligible:false}]){
  const result=fixture(state);
  assert.equal((await buildHostedClassTokenRoute({getEnv:()=>({...environment,...profiles[0]}),fetcher:result.fetcher})(classRequest(result.accessToken),{classId})).status,401);
  assert.equal(result.calls.some(call=>call.path.endsWith('/authorized_hosted_class_room')||call.host==='livekit.example.invalid'),false);
 }
 for(const name of ['STUDENT_CREATORS_BROADCASTS_ENABLED','STUDENT_CREATORS_BROADCAST_SCHEMA_READY','STUDENT_CREATORS_BROADCAST_WORKER_READY','STUDENT_CREATORS_LIVEKIT_ENABLED']){
  assert.equal(broadcastUiEnabled({...environment,...profiles[0],[name]:'false'}),false);
 }
});
