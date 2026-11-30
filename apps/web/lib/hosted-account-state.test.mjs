import test from 'node:test';
import assert from 'node:assert/strict';
import {createAccountStateHandler} from './hosted-account-state.mjs';

const actor='11111111-1111-4111-8111-111111111111';
const draft='22222222-2222-4222-8222-222222222222';
const evidence='33333333-3333-4333-8333-333333333333';
const cfg={url:'https://test.supabase.co',publishableKey:'fixture-public',serverKey:'fixture-server'};
const token='one.two.three';
const state={userId:actor,active:true,student:true,admin:false};
function fixture({finalState=state,finalStatus=200,identityStatus='true',initialState=state}={}){
 const paths=[];let checks=0;
 const handler=createAccountStateHandler({
  env:{STUDENT_CREATORS_IDENTITY_STATUS_ENABLED:identityStatus},getConfig:()=>cfg,
  getAuth:()=>({getUser:async bearer=>{assert.equal(bearer,token);return {id:actor};}}),
  fetcher:async(url,options)=>{
   const path=url.pathname.split('/').at(-1);paths.push(path);
   assert.equal(options.headers.authorization,'Bearer '+token);
   assert.equal(options.headers.apikey,cfg.publishableKey);
   assert.equal(options.cache,'no-store');
   if(path==='social_session_state'){
    assert.equal(options.method,'POST');assert.equal(options.body,'{}');
    return ++checks===1?Response.json(initialState):Response.json(finalState,{status:finalStatus});
   }
   if(path==='student_profiles')return Response.json([{user_id:actor,display_name:'Private profile'}]);
   if(path==='verification_requests')return Response.json([{id:evidence,user_id:actor,method:'manual_id',status:'pending'}]);
   if(path==='content_items')return Response.json([{id:draft,creator_id:actor,title:'Private draft'}]);
   if(path==='creator_public_profiles')return Response.json([]);
   if(path==='my_private_identity_status')return Response.json([{request_id:evidence,evidence_state:'clean'}]);
   throw Error('Unexpected request');
  }
 });
 return {paths,run:()=>handler(new Request('https://app.invalid/api/account/state',{headers:{authorization:'Bearer '+token}}))};
}

test('account response is returned only after the final owner session and role check',async()=>{
 for(const identityStatus of ['true','false']){
  const {run,paths}=fixture({identityStatus});const response=await run();
  assert.equal(response.status,200);const data=await response.json();
  assert.equal(data.drafts[0].title,'Private draft');
  assert.equal('evidenceState' in data.requests[0],identityStatus==='true');
  assert.equal(paths.filter(x=>x==='social_session_state').length,2);
  assert.equal(paths.at(-1),'social_session_state');
  assert.equal(paths.includes('my_private_identity_status'),identityStatus==='true');
  assert.match(response.headers.get('cache-control'),/no-store/);
 }
});

test('session revoked while owner data is loading cannot receive an assembled account response',async()=>{
 for(const identityStatus of ['true','false']){
  const {run,paths}=fixture({identityStatus,finalState:{...state,active:false,student:false}});
  const response=await run();assert.equal(response.status,401);
  assert.deepEqual(await response.json(),{error:'AUTH_REQUIRED'});
  assert.ok(paths.includes('content_items'));
  assert.equal(paths.at(-1),'social_session_state');
 }
});

test('changed eligibility or staff privileges discard the inconsistent account snapshot',async()=>{
 for(const [initialState,finalState] of [[state,{...state,student:false}],[{...state,admin:true},state],[state,{...state,admin:true}]]){
  const response=await fixture({initialState,finalState}).run();
  assert.equal(response.status,503);assert.deepEqual(await response.json(),{error:'ACCOUNT_UNAVAILABLE'});
 }
});

test('foreign, malformed or unavailable final state cannot return private data',async()=>{
 for(const options of [{finalState:{...state,userId:draft}},{finalState:{...state,active:'true'}},{finalState:null},{finalStatus:503}]){
  const response=await fixture(options).run();
  assert.equal(response.status,503);assert.deepEqual(await response.json(),{error:'ACCOUNT_UNAVAILABLE'});
 }
});
