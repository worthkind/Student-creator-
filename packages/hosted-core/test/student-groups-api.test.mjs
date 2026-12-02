import test from 'node:test';
import assert from 'node:assert/strict';
import {createStudentGroupsHandler,createStudentGroupsCommand,normalizeGroupCommand,studentGroupsEnabled} from '../src/student-groups-api.mjs';
const actor='11111111-1111-4111-8111-111111111111',other='22222222-2222-4222-8222-222222222222',groupId='33333333-3333-4333-8333-333333333333',campus='44444444-4444-4444-8444-444444444444',postId='55555555-5555-4555-8555-555555555555',inviteId='66666666-6666-4666-8666-666666666666';
const origin='https://student.example',now=Date.parse('2026-12-01T20:00:00Z'),stamp='2026-12-01T19:00:00Z',future='2026-12-02T20:00:00Z';
const req=(body,headers={},url=origin+'/api/student-groups')=>new Request(url,{method:'POST',headers:{origin,authorization:'Bearer a.b.c','content-type':'application/json',...headers},body:JSON.stringify(body)});
const env=(action,data,actorId=actor)=>({actorId,action,data});
const group=(overrides={})=>({id:groupId,ownerId:other,campusId:campus,title:'Research society',description:'Synthetic private discussion',visibility:'private',createdAt:stamp,membership:'active',invitationId:null,inviteUntil:null,...overrides});
const post=(overrides={})=>({id:postId,groupId,authorId:other,handle:'student_friend',parentId:null,body:'Synthetic discussion',createdAt:stamp,...overrides});
function fixture(command,{auth={getUser:async()=>({id:actor})},clock=()=>now}={}){return createStudentGroupsHandler({origin,auth,command,clock});}
test('activation requires independent application and schema approvals',()=>{
 assert.equal(studentGroupsEnabled({}),false);assert.equal(studentGroupsEnabled({APP_DATA_MODE:'hosted',STUDENT_CREATORS_GROUPS_ENABLED:'true'}),false);
 assert.equal(studentGroupsEnabled({APP_DATA_MODE:'hosted',STUDENT_CREATORS_GROUPS_ENABLED:'true',STUDENT_CREATORS_GROUPS_SCHEMA_READY:'true'}),true);
});
test('command validation rejects coercion, foreign actor selectors, unexpected keys and partial cursors',()=>{
 for(const input of [{action:'mine',userId:actor},{action:'posts',groupId:[groupId]},{action:'posts',groupId,beforeId:postId},{action:'invite',groupId,handle:['student_friend']},{action:'accept',groupId,invitationId:null},{action:'post',groupId,body:'hello',creationKey:'short'},{action:'post',groupId,body:'hello',creationKey:'group-post-test-001',parentId:[postId]},{action:'create',title:'bad\nname',description:'hello',visibility:'private',creationKey:'group-create-test-001'},{action:'__proto__'}, {action:'reviewReport',reportId:postId,decision:'approve',reason:'invalid'}])assert.throws(()=>normalizeGroupCommand(input),{code:'INVALID_INPUT'});
 assert.deepEqual(normalizeGroupCommand({action:'posts',groupId:groupId.toUpperCase(),beforeId:postId,beforeAt:stamp}),{action:'posts',groupId,beforeId:postId,beforeAt:stamp});
 assert.equal(normalizeGroupCommand({action:'post',groupId,body:'  hello  ',creationKey:'group-post-test-001'}).body,'hello');
});
test('rejects invalid origin, bearer, JSON, query and oversized payload before command',async()=>{
 let calls=0;const run=fixture(async()=>{calls++;throw Error();});
 for(const [request,status] of [[req({action:'mine'},{origin:'https://foreign.example'}),403],[req({action:'mine'},{'sec-fetch-site':'cross-site'}),403],[req({action:'mine'},{authorization:'Bearer invalid'}),401],[req({action:'mine'},{'content-type':'text/plain'}),415],[req({action:'mine'}, {},origin+'/api/student-groups?actorId='+other),403],[req({action:'mine',padding:'x'.repeat(17000)}),422],[req({action:'mine',actorId:other}),422]])assert.equal((await run(request)).status,status);
 assert.equal(calls,0);
});
test('private discovery denied, current memberships returned and extra fields stripped',async()=>{
 const invalid=fixture(async()=>env('discover',[group()]));assert.equal((await invalid(req({action:'discover'}))).status,503);
 const calls=[];const run=fixture(async(token,input)=>{calls.push([token,input]);return env('mine',[group({privateEvidence:'never return'})]);});
 const r=await run(req({action:'mine'}));assert.equal(r.status,200);assert.match(r.headers.get('cache-control'),/no-store/);assert.deepEqual(await r.json(),[group()]);assert.equal(calls.length,2);assert.deepEqual(calls[0],['a.b.c',{action:'mine'}]);
});
test('cross-account envelope, foreign group posts and duplicate rows fail closed',async()=>{
 const input={action:'posts',groupId};
 for(const result of [env('posts',[post()],other),env('posts',[post({groupId:other})]),env('posts',[post(),post()]),env('mine',[post()]),env('posts',[post({body:['coerced']})])])assert.equal((await fixture(async()=>result)(req(input))).status,503);
});
test('removed member or changed posts between snapshots never receives old content',async()=>{
 let calls=0;const run=fixture(async()=>env('posts',++calls===1?[post()]:[]));const r=await run(req({action:'posts',groupId}));assert.equal(r.status,409);assert.deepEqual(await r.json(),{error:'GROUPS_CHANGED'});
 calls=0;const denied=fixture(async()=>{if(++calls===1)return env('posts',[post()]);throw Object.assign(Error('FORBIDDEN'),{status:403,code:'GROUP_FORBIDDEN'});});const d=await denied(req({action:'posts',groupId}));assert.equal(d.status,403);assert.equal((await d.text()).includes('Synthetic discussion'),false);
});
test('revoked session after read and after mutation never returns content or success',async()=>{
 let n=0,calls=0;const auth={getUser:async()=>++n===1?{id:actor}:null};const run=fixture(async()=>{calls++;return env('posts',[post()]);},{auth});assert.equal((await run(req({action:'posts',groupId}))).status,401);assert.equal(calls,1);
 n=0;calls=0;const write=fixture(async()=>{calls++;return env('post',{groupId,id:postId,status:'posted'});},{auth});assert.equal((await write(req({action:'post',groupId,body:'hello',creationKey:'group-post-test-001'}))).status,401);assert.equal(calls,1);
});
test('invitations belong to the current actor and must remain unexpired through final auth',async()=>{
 const invitation=group({membership:'invited',invitationId:inviteId,inviteUntil:future});let clock=now,n=0;
 const run=fixture(async()=>env('invitations',[invitation]),{clock:()=>clock,auth:{getUser:async()=>{if(++n===3)clock=Date.parse(future);return {id:actor};}}});assert.equal((await run(req({action:'invitations'}))).status,409);
 for(const item of [group(),group({ownerId:actor,membership:'invited',invitationId:inviteId,inviteUntil:future}),group({membership:'invited',invitationId:inviteId,inviteUntil:stamp})])assert.equal((await fixture(async()=>env('invitations',[item]))(req({action:'invitations'}))).status,503);
});
test('mutations validate exact group, target and expected terminal status without replaying provider command',async()=>{
 let calls=0;const input={action:'remove',groupId,memberId:other};const run=fixture(async()=>{calls++;return env('remove',{groupId,memberId:other,status:'removed',privateToken:'not exposed'});});const r=await run(req(input));assert.deepEqual(await r.json(),{groupId,memberId:other,status:'removed'});assert.equal(calls,1);
 for(const data of [{groupId:actor,memberId:other,status:'removed'},{groupId,memberId:actor,status:'removed'},{groupId,memberId:other,status:'active'}])assert.equal((await fixture(async()=>env('remove',data))(req(input))).status,503);
});
test('group creation uses exact caller input and owner; report queue projection excludes unneeded identity data',async()=>{
 const input={action:'create',title:'Research society',description:'Synthetic private discussion',visibility:'private',creationKey:'group-create-test-001'};
 assert.equal((await fixture(async()=>env('create',group()))(req(input))).status,503);
 const created=await fixture(async()=>env('create',group({ownerId:actor})))(req(input));assert.equal(created.status,200);
 const row={id:postId,groupId,postId:null,reason:'Synthetic abuse report',title:'Research society',body:'Synthetic description',createdAt:stamp};
 const reviewed=await fixture(async()=>env('reports',[{...row,reporterId:other,email:'private@example.invalid'}]))(req({action:'reports'}));assert.deepEqual(await reviewed.json(),[row]);
});
test('RPC is fixed-path bearer-only and bounds errors and successful responses',async()=>{
 const calls=[];const command=createStudentGroupsCommand({url:'https://example.supabase.co',publicKey:'fixture-public-key',fetcher:async(url,opts)=>{calls.push({url,opts});return Response.json(env('mine',[]));}});
 assert.deepEqual(await command('a.b.c',{action:'mine'}),env('mine',[]));const {url,opts}=calls[0];assert.equal(url.pathname,'/rest/v1/rpc/student_group_command');assert.equal(opts.headers.authorization,'Bearer a.b.c');assert.equal(opts.headers.apikey,'fixture-public-key');assert.equal(opts.cache,'no-store');assert.equal(opts.redirect,'error');assert.deepEqual(JSON.parse(opts.body),{_input:{action:'mine'}});
 for(const [response,status] of [[Response.json({code:'P0001',message:'GROUP_RATE_LIMIT'},{status:400}),429],[Response.json({code:'22023'},{status:400}),422],[Response.json({}, {status:403}),403],[Response.json({}, {status:409}),409],[new Response('x'.repeat(262145)),503]]){
  const bad=createStudentGroupsCommand({url:'https://example.supabase.co',publicKey:'fixture-public-key',fetcher:async()=>response});await assert.rejects(bad('a.b.c',{action:'mine'}),{status});
 }
});
