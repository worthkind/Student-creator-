import test from 'node:test';
import assert from 'node:assert/strict';
import {buildMuxVideoRoute} from '../src/mux-video-api.mjs';
import {createMuxWorker} from '../src/mux-event-worker.mjs';
import {buildMediaSourceRoute,buildMediaSourceWorker} from '../src/live-media-source.mjs';

const modes=await import('../../platform-core/src/media-mode.mjs').catch(()=>null);
const project='jnkqmlbkkvccnxrgkpno',lessonId='11111111-1111-4111-8111-111111111111';
const base={APP_DATA_MODE:'hosted',STUDENT_CREATORS_ENVIRONMENT:'staging',STUDENT_CREATORS_STAGING_APPROVED:'true',
 STUDENT_CREATORS_PROJECT_REF:project,STUDENT_CREATORS_PUBLIC_REGISTRATION:'false',
 SUPABASE_URL:`https://${project}.supabase.co`,SUPABASE_PUBLISHABLE_KEY:'sb_publishable_synthetic_fixture',SUPABASE_SECRET_KEY:'sb_secret_synthetic_fixture',
 STUDENT_CREATORS_MUX_UPLOAD_ORIGIN:'https://creator.example.invalid',MUX_TOKEN_ID:'synthetic_token',MUX_TOKEN_SECRET:'synthetic_secret',
 STUDENT_CREATORS_MEDIA_SOURCE_POLICY_APPROVED:'true',STUDENT_CREATORS_MEDIA_SOURCE_WORKER_ENABLED:'true',STUDENT_CREATORS_MEDIA_SOURCE_UPLOAD_ENABLED:'true',
 STUDENT_CREATORS_MUX_WEBHOOK_ENABLED:'true',STUDENT_CREATORS_MUX_WORKER_ENABLED:'true',
 TZ:'UTC',LC_ALL:'C',CLAMD_SOCKET:'/tmp/synthetic-clamd.sock'};
const configured=(mediaMode,deployment='staging')=>({...base,STUDENT_CREATORS_ENVIRONMENT:deployment,STUDENT_CREATORS_MEDIA_MODE:mediaMode,
 STUDENT_CREATORS_MUX_LIVE_VIDEO_ENABLED:mediaMode==='private'?'true':'false',STUDENT_CREATORS_MUX_TEST_VIDEO_ENABLED:mediaMode==='test'?'true':'false'});
const request=()=>new Request('https://creator.example.invalid/api/media',{method:'GET'});

test('media mode is explicit, strict and independent of deployment or payment switches; absent mode preserves legacy defaults',()=>{
 assert.equal(typeof modes?.readMediaMode,'function');
 assert.equal(modes.readMediaMode({}),'test');assert.equal(modes.readMediaMode({STUDENT_CREATORS_ENVIRONMENT:'production'}),'private');
 for(const mode of ['test','private','disabled'])for(const deployment of ['staging','production'])for(const payment of ['true','false'])assert.equal(modes.readMediaMode({STUDENT_CREATORS_MEDIA_MODE:mode,STUDENT_CREATORS_ENVIRONMENT:deployment,STUDENT_CREATORS_REAL_PAYMENT_ENABLED:payment,STUDENT_CREATORS_PAYSTACK_TEST_ENABLED:payment}),mode);
 for(const value of ['',null,'PRIVATE','live',true,' private'])assert.throws(()=>modes.readMediaMode({STUDENT_CREATORS_MEDIA_MODE:value}),/INVALID_MEDIA_MODE/);
});

test('private media in approved staging still requires quarantine and never returns a direct Mux upload URL',async()=>{
 const env={...configured('private'),STUDENT_CREATORS_PAYSTACK_TEST_ENABLED:'true',STUDENT_CREATORS_REAL_PAYMENT_ENABLED:'false'};
 let calls=0;const fetcher=async()=>{calls++;throw Error('Unexpected network');};
 const mux=await buildMuxVideoRoute({getEnv:()=>env,fetcher})(request(),{lessonId});
 assert.equal(mux.status,409);assert.deepEqual(await mux.json(),{error:'MEDIA_SOURCE_UPLOAD_REQUIRED'});
 const source=await buildMediaSourceRoute({getEnv:()=>env,fetcher})(request(),{lessonId});
 assert.equal(source.status,401);assert.deepEqual(await source.json(),{error:'AUTH_REQUIRED'});
 assert.equal(typeof buildMediaSourceWorker({env,fetcher}),'function');assert.equal(calls,0);
});

test('Mux event workers use the selected provider domain, not the deployment label',async()=>{
 for(const [mode,deployment,expected] of [['private','staging','live'],['test','production','test']]){
  const calls=[],worker=createMuxWorker({env:configured(mode,deployment),fetcher:async(input,options)=>{calls.push({input,options});return Response.json(null);}});
  assert.deepEqual(await worker(),{state:'empty'});assert.equal(calls.length,1);
  assert.equal(calls[0].input.href,base.SUPABASE_URL+'/rest/v1/rpc/claim_mux_'+expected+'_event');
  assert.equal(calls[0].options.headers.apikey,base.SUPABASE_SECRET_KEY);
 }
});

test('disabled or malformed media mode denies routes and worker composition without a provider request',async()=>{
 for(const mode of ['disabled','',null,'unknown']){
  const env={...configured('private','production'),STUDENT_CREATORS_MEDIA_MODE:mode};let calls=0;const fetcher=async()=>{calls++;throw Error('Unexpected network');};
  for(const options of [{},{playback:true},{thumbnail:true}])assert.equal((await buildMuxVideoRoute({getEnv:()=>env,fetcher,...options})(request(),{lessonId})).status,503);
  assert.equal((await buildMediaSourceRoute({getEnv:()=>env,fetcher})(request(),{lessonId})).status,503);
  assert.throws(()=>createMuxWorker({env,fetcher}));assert.throws(()=>buildMediaSourceWorker({env,fetcher}));assert.equal(calls,0);
 }
});

test('selecting private mode does not approve scanning policy, provider gates or an unapproved runtime',async()=>{
 for(const overrides of [{STUDENT_CREATORS_MEDIA_SOURCE_POLICY_APPROVED:'false'},{STUDENT_CREATORS_MUX_LIVE_VIDEO_ENABLED:'false'},
  {STUDENT_CREATORS_MUX_TEST_VIDEO_ENABLED:'true'},{STUDENT_CREATORS_STAGING_APPROVED:'false'},{STUDENT_CREATORS_PUBLIC_REGISTRATION:'true'}]){
  const env={...configured('private'),...overrides};let calls=0;const fetcher=async()=>{calls++;throw Error('Unexpected network');};
  assert.equal((await buildMediaSourceRoute({getEnv:()=>env,fetcher})(request(),{lessonId})).status,503);
  assert.throws(()=>buildMediaSourceWorker({env,fetcher}));assert.equal(calls,0);
 }
});
