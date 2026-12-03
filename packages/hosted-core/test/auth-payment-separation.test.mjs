import test from 'node:test';
import assert from 'node:assert/strict';
import {readDedicatedSupabaseRuntimeConfig} from '../../platform-core/src/supabase-runtime-config.mjs';
import {buildHostedAuthRoute} from '../src/hosted-auth-lifecycle.mjs';
import {checkoutSettings} from '../../../apps/web/lib/checkout-ui-settings.mjs';

const project='jnkqmlbkkvccnxrgkpno';
const userId='11111111-1111-4111-8111-111111111111';
const sessionId='22222222-2222-4222-8222-222222222222';
const origin='https://creator.example.invalid';
const email='pilot@example.invalid';
const environment={
 APP_DATA_MODE:'hosted',STUDENT_CREATORS_ENVIRONMENT:'production',STUDENT_CREATORS_PROJECT_REF:project,
 STUDENT_CREATORS_PUBLIC_REGISTRATION:'false',STUDENT_CREATORS_HOSTED_AUTH_ENABLED:'true',
 STUDENT_CREATORS_SUPABASE_SIGNUPS_DISABLED_CONFIRMED:'true',STUDENT_CREATORS_AUTH_EMAIL_ENABLED:'true',
 STUDENT_CREATORS_PILOT_SEATS:'1',STUDENT_CREATORS_PILOT_EMAIL:email,STUDENT_CREATORS_AUTH_ORIGIN:origin,
 STUDENT_CREATORS_PILOT_INVITE_SECRET:'synthetic_invite_secret_1234567890',
 STUDENT_CREATORS_HOSTED_AUTH_PEPPER:'synthetic_private_pepper_1234567890',
 SUPABASE_URL:`https://${project}.supabase.co`,SUPABASE_PUBLISHABLE_KEY:'sb_publishable_synthetic_fixture',
 SUPABASE_SECRET_KEY:'sb_secret_synthetic_fixture',
};

function fixture({active=true,safeSettings=true}={}){
 const accessToken='e30.'+Buffer.from(JSON.stringify({sub:userId,session_id:sessionId,role:'authenticated',exp:Math.floor(Date.now()/1000)+3600})).toString('base64url')+'.signature';
 const calls=[];
 const fetcher=async(input,options)=>{
  const url=new URL(input);assert.equal(url.origin,environment.SUPABASE_URL);calls.push(url.pathname);
  if(url.pathname==='/rest/v1/rpc/admit_hosted_auth_attempt')return Response.json(true);
  if(url.pathname==='/auth/v1/settings')return Response.json({disable_signup:safeSettings,mailer_autoconfirm:false,external:{anonymous_users:false,email:true}});
  if(url.pathname==='/auth/v1/token')return Response.json({access_token:accessToken,refresh_token:'synthetic_refresh_token_1234',expires_in:3600,user:{id:userId,email}});
  if(url.pathname==='/auth/v1/user')return Response.json({id:userId,email,email_confirmed_at:'2026-12-01T00:00:00Z',is_anonymous:false});
  if(url.pathname==='/rest/v1/rpc/student_creators_session_active'){
   assert.deepEqual(JSON.parse(options.body),{_user_id:userId,_session_id:sessionId});return Response.json(active);
  }
  assert.fail('Unexpected provider operation');
 };
 return {calls,fetcher,accessToken};
}
const request=()=>new Request(origin+'/api/hosted-auth/sign-in',{method:'POST',headers:{origin,'content-type':'application/json'},body:JSON.stringify({email,password:'synthetic-password-1234'})});

test('dedicated database configuration has no dependency on test or real payment flags',()=>{
 for(const deployment of [{STUDENT_CREATORS_ENVIRONMENT:'production'},{STUDENT_CREATORS_ENVIRONMENT:'staging',STUDENT_CREATORS_STAGING_APPROVED:'true'}]){
  for(const testPayments of [undefined,'false','true'])for(const realPayments of [undefined,'false','true']){
   const config=readDedicatedSupabaseRuntimeConfig({...environment,...deployment,STUDENT_CREATORS_PAYSTACK_TEST_ENABLED:testPayments,STUDENT_CREATORS_REAL_PAYMENT_ENABLED:realPayments},{server:true});
   assert.equal(config?.url,environment.SUPABASE_URL);assert.equal(config.serverKey,environment.SUPABASE_SECRET_KEY);
  }
 }
 for(const overrides of [{APP_DATA_MODE:'local'},{STUDENT_CREATORS_PROJECT_REF:'aaaaaaaaaaaaaaaaaaaa'},{STUDENT_CREATORS_PUBLIC_REGISTRATION:'true'},{STUDENT_CREATORS_ENVIRONMENT:'staging',STUDENT_CREATORS_STAGING_APPROVED:'false'}])assert.equal(readDedicatedSupabaseRuntimeConfig({...environment,...overrides}),null);
});

test('actual auth route signs in with current session validation while payments remain disabled',async()=>{
 for(const testPayments of ['true','false']){
  const dependency=fixture(),env={...environment,STUDENT_CREATORS_PAYSTACK_TEST_ENABLED:testPayments,STUDENT_CREATORS_REAL_PAYMENT_ENABLED:'false'};
  const response=await buildHostedAuthRoute({getEnv:()=>env,fetcher:dependency.fetcher})(request(),{action:'sign-in'});
  assert.equal(response.status,200);assert.deepEqual(await response.json(),{accessToken:dependency.accessToken,userId,expiresIn:3600});
  assert.match(response.headers.get('set-cookie'),/HttpOnly; Secure; SameSite=Strict/);
  assert.deepEqual(dependency.calls,['/rest/v1/rpc/admit_hosted_auth_attempt','/auth/v1/settings','/auth/v1/token','/auth/v1/user','/rest/v1/rpc/student_creators_session_active']);
  assert.deepEqual(checkoutSettings({...env,STUDENT_CREATORS_DISTRIBUTION_CHANNEL:'independent_web'}),{mode:'disabled'});
 }
});

test('payment-independent auth still denies revoked sessions, unsafe signups and missing invitation gates',async()=>{
 const env={...environment,STUDENT_CREATORS_PAYSTACK_TEST_ENABLED:'true',STUDENT_CREATORS_REAL_PAYMENT_ENABLED:'false'};
 for(const [options,status] of [[{active:false},401],[{safeSettings:false},503]]){
  const dependency=fixture(options),response=await buildHostedAuthRoute({getEnv:()=>env,fetcher:dependency.fetcher})(request(),{action:'sign-in'});
  assert.equal(response.status,status);assert.equal(response.headers.has('set-cookie'),false);
  if(options.safeSettings===false)assert.equal(dependency.calls.includes('/auth/v1/token'),false);
 }
 for(const overrides of [{STUDENT_CREATORS_PILOT_SEATS:'2'},{STUDENT_CREATORS_HOSTED_AUTH_ENABLED:'false'},{STUDENT_CREATORS_SUPABASE_SIGNUPS_DISABLED_CONFIRMED:'false'},{STUDENT_CREATORS_PUBLIC_REGISTRATION:'true'},{SUPABASE_PUBLISHABLE_KEY:environment.SUPABASE_SECRET_KEY}]){
  const dependency=fixture(),response=await buildHostedAuthRoute({getEnv:()=>({...env,...overrides}),fetcher:dependency.fetcher})(request(),{action:'sign-in'});
  assert.equal(response.status,503);assert.deepEqual(dependency.calls,[]);
 }
});
