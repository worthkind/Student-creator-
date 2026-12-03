import test from 'node:test';
import assert from 'node:assert/strict';
import {createTextPostHandler,createTextPostRpc} from '../src/creator-text-post-api.mjs';
const actor='11111111-1111-4111-8111-111111111111',id='22222222-2222-4222-8222-222222222222';
const token='one.two.three',key='synthetic-key-00001';
const fields={title:'Campus art',body:'Original work about campus art.',category:'stories',visibility:'students',rightsAttested:true};
const row={id,creatorId:actor,title:fields.title,body:fields.body,category:'stories',visibility:'students',status:'draft',version:1,publishedAt:null,displayName:'Creator',handle:'creator_alias',priceKobo:0};
const req=(input,options={})=>new Request('https://app.invalid/api/creator-posts',{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token,...options.headers},body:JSON.stringify(input)});
function fixture({active=true,output={id,status:'draft',version:1},rpcError,revoked=false}={}){const calls=[];let checks=0;const handler=createTextPostHandler({auth:{getUser:async()=>active&&!(revoked&&++checks>1)?{id:actor}:null},studentAuth:{getUser:async()=>({id:actor})},rpc:async(t,command)=>{calls.push([t,command]);if(rpcError)throw rpcError;return output;}});return {handler,calls};}
test('create accepts course-free original content and forwards only the exact bearer and normalized command',async()=>{const {handler,calls}=fixture();const res=await handler(req({action:'create',key,...fields}));assert.equal(res.status,200);assert.deepEqual(await res.json(),{id,status:'draft',version:1});assert.deepEqual(calls,[[token,{action:'create',key,...fields}]]);});
test('actor, course, role, unknown keys, missing rights and malformed revisions are rejected before RPC',async()=>{for(const input of [{action:'create',key,...fields,actorId:actor},{action:'create',key,...fields,courseId:id},{action:'create',key,...fields,role:'admin'},{action:'create',key,...fields,rightsAttested:false},{action:'edit',key,id,version:0,...fields},{action:'approve',key,id,version:1,reason:'valid reason',reviewerId:actor}]){const {handler,calls}=fixture();assert.equal((await handler(req(input))).status,422);assert.equal(calls.length,0);}});
test('revoked session before dispatch is denied without mutation',async()=>{const {handler,calls}=fixture({revoked:true});assert.equal((await handler(req({action:'create',key,...fields}))).status,401);assert.equal(calls.length,0);});
test('private read is withheld if session is revoked before response',async()=>{let checks=0;const handler=createTextPostHandler({auth:{getUser:async()=>++checks===3?null:{id:actor}},rpc:async()=>[row]});const res=await handler(req({action:'own'}));assert.equal(res.status,401);assert.deepEqual(await res.json(),{error:'AUTH_REQUIRED'});});
test('public discovery strips metadata and rejects private or unpublished rows',async()=>{const good={...row,status:'published',accessAvailable:true,publishedAt:'2026-11-30T00:00:00Z',reviewerId:actor,email:'secret',objectKey:'secret'};let f=fixture({output:[good]});let r=await f.handler(req({action:'discover',q:'art'}));assert.equal(r.status,200);assert.equal(JSON.stringify(await r.json()).includes('secret'),false);for(const bad of [row,{...good,visibility:'private'}]){f=fixture({output:[bad]});assert.equal((await f.handler(req({action:'discover'}))).status,503);}});
test('guest public preview excludes full text and requires public visibility',async()=>{const published={...row,visibility:'public',status:'published',accessAvailable:false,publishedAt:'2026-11-30T00:00:00Z'};delete published.body;let f=fixture({output:[published]});let res=await f.handler(req({action:'discover'},{headers:{authorization:''}}));assert.equal(res.status,200);assert.equal('body' in (await res.json())[0],false);assert.equal(f.calls[0][0],null);f=fixture({output:[{...published,visibility:'students'}]});assert.equal((await f.handler(req({action:'discover'},{headers:{authorization:''}}))).status,503);});
test('provider failures are redacted and conflict/permission codes map to expected status',async()=>{for(const [code,status] of [['42501',403],['23505',409],['22023',422],['P0002',404],['other',503]]){const {handler}=fixture({rpcError:Object.assign(Error('secret details'),{code})});const r=await handler(req({action:'create',key,...fields}));assert.equal(r.status,status);assert.equal((await r.text()).includes('secret'),false);}});
test('adapter sends only caller JWT to authenticated RPC and anonymous public key to guest RPC',async()=>{const calls=[];const rpc=createTextPostRpc({url:'https://test.supabase.co',publicKey:'fixture-public',fetcher:async(u,o)=>{calls.push([String(u),o]);return Response.json([]);}});await rpc(token,{action:'own'});await rpc(null,{action:'discover',q:''});assert.equal(calls[0][1].headers.authorization,'Bearer '+token);assert.equal(calls[1][1].headers.authorization,undefined);assert.equal(calls[0][1].headers.apikey,'fixture-public');assert.match(calls[0][0],/rpc\/creator_text_post_command$/);assert.equal(calls[0][1].redirect,'error');});
test('private projections reject non-string timestamp payloads rather than returning provider fields',async()=>{const {handler}=fixture({output:[{...row,publishedAt:{secret:'private'}}]});const r=await handler(req({action:'own'}));assert.equal(r.status,503);assert.equal((await r.text()).includes('secret'),false);});
test('staff queue is withheld if current moderation capability cannot be reconfirmed',async()=>{const calls=[];const handler=createTextPostHandler({auth:{getUser:async()=>({id:actor})},rpc:async(t,c)=>{calls.push(c.action);if(c.action==='queue')return [{...row,creatorId:id,status:'in_review'}];return false;}});const r=await handler(req({action:'queue'}));assert.equal(r.status,403);assert.deepEqual(calls,['queue','queue_access']);assert.deepEqual(await r.json(),{error:'FORBIDDEN'});});
test('signed-in staff can query their own moderation capability without admin-role inference',async()=>{for(const permitted of [true,false]){const {handler,calls}=fixture({output:permitted});const response=await handler(req({action:'queue_access'}));assert.equal(response.status,200);assert.deepEqual(await response.json(),{allowed:permitted});assert.deepEqual(calls,[[token,{action:'queue_access'}]]);}const {handler,calls}=fixture();assert.equal((await handler(req({action:'queue_access',actorId:id}))).status,422);assert.equal((await handler(req({action:'queue_access'},{headers:{authorization:''}}))).status,401);assert.equal(calls.length,0);});
test('session revoked during the final staff capability check cannot release moderation rows',async()=>{let checks=0;const handler=createTextPostHandler({auth:{getUser:async()=>++checks>=4?null:{id:actor}},rpc:async(t,c)=>c.action==='queue'?[{...row,creatorId:id,status:'in_review'}]:true});const response=await handler(req({action:'queue'}));assert.equal(response.status,401);assert.deepEqual(await response.json(),{error:'AUTH_REQUIRED'});});
test('signed discovery must not release full text if student eligibility is revoked during the read',async()=>{
 const published={...row,status:'published',accessAvailable:true,publishedAt:'2026-11-30T00:00:00Z'};
 const handler=createTextPostHandler({auth:{getUser:async()=>({id:actor})},studentAuth:{getUser:async()=>null},rpc:async()=>[published]});
 const response=await handler(req({action:'discover'}));assert.equal(response.status,403);assert.deepEqual(await response.json(),{error:'STUDENT_REQUIRED'});
});
test('signed discovery rejects a foreign final student identity or a failed eligibility lookup',async()=>{
 const published={...row,status:'published',accessAvailable:true,publishedAt:'2026-11-30T00:00:00Z'};
 for(const [getUser,status] of [[async()=>({id}),403],[async()=>{throw Error('private provider error');},503]]){
  const handler=createTextPostHandler({auth:{getUser:async()=>({id:actor})},studentAuth:{getUser},rpc:async()=>[published]});
  const response=await handler(req({action:'discover'}));assert.equal(response.status,status);assert.equal((await response.text()).includes(fields.body),false);
 }
});
test('discovery drops content removed or changed while viewer eligibility was checked',async()=>{
 const published={...row,status:'published',accessAvailable:true,publishedAt:'2026-11-30T00:00:00Z'};
 for(const second of [[],[{...published,version:2,title:'Changed title',body:'Changed body'}]]){
  let reads=0;const handler=createTextPostHandler({auth:{getUser:async()=>({id:actor})},studentAuth:{getUser:async()=>({id:actor})},rpc:async()=>++reads===1?[published]:second});
  const r=await handler(req({action:'discover'}));assert.equal(r.status,200);assert.deepEqual(await r.json(),[]);assert.equal(reads,2);
 }
});
test('discovery fails closed if the session is revoked during the eligibility lookup',async()=>{
 const published={...row,status:'published',accessAvailable:true,publishedAt:'2026-11-30T00:00:00Z'};
 let active=true;const handler=createTextPostHandler({auth:{getUser:async()=>active?{id:actor}:null},studentAuth:{getUser:async()=>{active=false;return {id:actor};}},rpc:async()=>[published]});
 const r=await handler(req({action:'discover'}));assert.equal(r.status,401);assert.deepEqual(await r.json(),{error:'AUTH_REQUIRED'});
});

test('text command and private projections reject coercible UUID arrays',async()=>{
 const f=fixture();assert.equal((await f.handler(req({action:'discover',creatorId:[actor]}))).status,422);assert.equal(f.calls.length,0);
 const pub={...row,status:'published',accessAvailable:true,publishedAt:'2026-11-30T00:00:00Z',creatorId:[actor]};assert.equal((await fixture({output:[pub]}).handler(req({action:'discover'}))).status,503);
 const wrongActor=createTextPostHandler({auth:{getUser:async()=>({id:[actor]})},rpc:async()=>{throw Error('must not dispatch');}});assert.equal((await wrongActor(req({action:'own'}))).status,401);
});
test('moderation queue drops records decided or changed during reviewer authorization',async()=>{
 const queued={...row,creatorId:id,status:'in_review'};let reads=0;
 const handler=createTextPostHandler({auth:{getUser:async()=>({id:actor})},rpc:async(_t,c)=>c.action==='queue_access'?true:++reads===1?[queued]:[]});
 const r=await handler(req({action:'queue'}));assert.equal(r.status,200);assert.deepEqual(await r.json(),[]);assert.equal(reads,2);
});
