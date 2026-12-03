import test from 'node:test';
import assert from 'node:assert/strict';
import {generalMediaEnabled} from '../src/general-media-runtime.mjs';
import {createSupabaseDraftDependencies} from '../src/supabase-draft-store.mjs';
test('general media needs two explicit true flags; readiness alone never activates it',()=>{
 assert.equal(generalMediaEnabled(),false);
 for(const enabled of [undefined,'false','yes',true,'true'])for(const ready of [undefined,'false','yes',true,'true']){
  assert.equal(generalMediaEnabled({STUDENT_CREATORS_GENERAL_MEDIA_ENABLED:enabled,STUDENT_CREATORS_GENERAL_MEDIA_SCHEMA_READY:ready}),enabled==='true'&&ready==='true');
 }
});
test('database readiness is a server-only fixed RPC and only the boolean true enables general drafts',async()=>{
 for(const body of [true,false,[],{enabled:true},null]){
  const {store}=createSupabaseDraftDependencies({url:'https://synthetic.example.invalid',publicKey:'public-fixture',serverKey:'server-fixture',authFactory:()=>({}),fetcher:async(url,options)=>{
   assert.equal(url.pathname,'/rest/v1/rpc/general_media_available');assert.equal(options.method,'POST');assert.equal(options.body,'{}');assert.equal(options.redirect,'error');
   return Response.json(body);
  }});
  assert.equal(await store.getGeneralMediaAvailability(),body===true);
 }
});
