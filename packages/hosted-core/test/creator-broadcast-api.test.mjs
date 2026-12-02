import test from 'node:test';
import assert from 'node:assert/strict';
import {createBroadcastHandler} from '../src/creator-broadcast-api.mjs';
const host='11111111-1111-4111-8111-111111111111', viewer='22222222-2222-4222-8222-222222222222', id='33333333-3333-4333-8333-333333333333';
const origin='https://fixture.invalid', token='a.b.c', room='wk-broadcast-'+id, now=1000000;
const row={id,creatorId:host,title:'Campus stories',displayName:'Creator',handle:'creator',expiresAt:new Date(now+3600000).toISOString()};
const session='44444444-4444-4444-8444-444444444444';
const participant={identity:'student-'+host+'-session-'+session,state:'ACTIVE',tracks:[{type:'VIDEO',muted:false}]};
function fixture({actor=viewer,live=true,revoked=false,blocked=false,providerFails=false,changed=false,endFails=false,emptyTracks=false,hostRevoked=false,sessionChanged=false}={}){
 let authCount=0,created=0,issued=0,deleted=0,read=0,commands=[];
 const handler=createBroadcastHandler({origin,clock:()=>now,auth:{getUser:async()=>++authCount>1&&revoked?null:{id:actor}},
  command:async(_token,input)=>{commands.push(input.action);if(input.action==='list'||input.action==='own')return [row];if(input.action==='start')return row;if(input.action==='end')return {...row,ended:true};if(input.action==='grant')return blocked||changed&&commands.filter(x=>x==='grant').length>1?null:{...row,sessionId:sessionChanged&&commands.filter(x=>x==='grant').length>1?viewer:session};throw Error('unexpected');},
  rooms:{getRoom:async()=>created?{name:room,maxParticipants:50}:null,createRoom:async()=>{created++;return {name:room,maxParticipants:50};},listParticipants:async()=>{read++;if(providerFails)throw Error('offline');return live?[{...participant,tracks:emptyTracks?[]:participant.tracks}]:[];},deleteRoom:async()=>{deleted++;if(endFails)throw Error('offline');return {}; }},
  allowedParticipants:async(_id,identities)=>hostRevoked?[]:identities,issuer:{issue:({role,room:roomName,identity})=>{issued++;assert.equal(roomName,room);assert.equal(identity,'student-'+actor+'-session-'+session);return {url:'wss://fixture.invalid',token:'fixture.jwt.signature',expiresAt:new Date(now+60000).toISOString(),role};}}
 });
 return {run:(input,headers={})=>handler(new Request(origin+'/api/broadcasts',{method:'POST',headers:{origin,authorization:'Bearer '+token,'content-type':'application/json',...headers},body:JSON.stringify(input)})),stats:()=>({created,issued,deleted,read,commands})};
}
test('discovery requires active host and actual published media, never just a DB row',async()=>{for(const opts of [{live:false},{emptyTracks:true},{providerFails:true},{hostRevoked:true}]){const f=fixture(opts);const res=await f.run({action:'list'});if(opts.providerFails)assert.equal(res.status,503);else assert.deepEqual(await res.json(),[]);}const f=fixture();assert.deepEqual(await (await f.run({action:'list'})).json(),[row]);});
test('host opens provider room; viewers cannot create or join an inactive room',async()=>{const h=fixture({actor:host,live:false});assert.equal((await h.run({action:'start',title:row.title,creationKey:'fixture-key-123456',rightsAttested:true})).status,200);assert.equal((await h.run({action:'join',id})).status,200);assert.equal(h.stats().created,1);const v=fixture({live:false});assert.equal((await v.run({action:'join',id})).status,409);assert.equal(v.stats().created,0);assert.equal(v.stats().issued,0);});
test('blocked, revoked and changed grants do not issue a token',async()=>{for(const opt of [{blocked:true},{revoked:true},{changed:true},{sessionChanged:true},{hostRevoked:true}]){const f=fixture(opt);assert.notEqual((await f.run({action:'join',id})).status,200);assert.equal(f.stats().issued,0);}});
test('viewer token is subscribe only; no actor, room or role can be supplied by client',async()=>{const f=fixture();const r=await f.run({action:'join',id});assert.equal(r.status,200);assert.equal((await r.json()).role,'participant');for(const input of [{action:'join',id,role:'host'},{action:'join',id,actor:host},{action:'join',id,room}])assert.equal((await f.run(input)).status,400);assert.equal(f.stats().issued,1);});
test('end is durably recorded before provider deletion; provider failure is not reported as success',async()=>{const f=fixture({actor:host,endFails:true});const r=await f.run({action:'end',id});assert.equal(r.status,202);assert.deepEqual(await r.json(),{id,state:'cleanup_pending'});assert.deepEqual(f.stats().commands,['end']);assert.equal(f.stats().deleted,1);});
test('cross origin, malformed inputs and wrong media type fail before provider I/O',async()=>{const f=fixture();assert.equal((await f.run({action:'list'},{origin:'https://other.invalid'})).status,403);assert.equal((await f.run({action:'join',id:'invalid'})).status,400);assert.equal((await f.run({action:'list'},{'content-type':'text/plain'})).status,415);assert.deepEqual(f.stats().commands,[]);});
test('discovery cannot release rows when session is revoked during the final allowlist query',async()=>{
 let active=true,reads=0;
 const handler=createBroadcastHandler({origin,clock:()=>now,auth:{getUser:async()=>active?{id:viewer}:null},command:async()=>{if(++reads===2)active=false;return [row];},rooms:{listParticipants:async()=>[participant]},allowedParticipants:async(_id,ids)=>ids});
 const r=await handler(new Request(origin+'/api/broadcasts',{method:'POST',headers:{origin,authorization:'Bearer '+token,'content-type':'application/json'},body:JSON.stringify({action:'list'})}));
 assert.equal(r.status,401);assert.deepEqual(await r.json(),{error:'AUTH_REQUIRED'});
});
test('discovery drops rooms that expired while provider reads were in flight',async()=>{
 let t=now;const handler=createBroadcastHandler({origin,clock:()=>t,auth:{getUser:async()=>({id:viewer})},command:async()=>[row],rooms:{listParticipants:async()=>{t=Date.parse(row.expiresAt);return [participant];}},allowedParticipants:async(_id,ids)=>ids});
 const r=await handler(new Request(origin+'/api/broadcasts',{method:'POST',headers:{origin,authorization:'Bearer '+token,'content-type':'application/json'},body:JSON.stringify({action:'list'})}));
 assert.equal(r.status,200);assert.deepEqual(await r.json(),[]);
});
test('join does not release a token when session changes during final grant or issuance',async()=>{
 for(const during of ['grant','issue']){
  let active=true,reads=0;
  const handler=createBroadcastHandler({origin,clock:()=>now,auth:{getUser:async()=>active?{id:viewer}:null},command:async()=>{if(++reads===2&&during==='grant')active=false;return {...row,sessionId:session};},rooms:{listParticipants:async()=>[participant]},allowedParticipants:async(_id,ids)=>ids,issuer:{issue:async()=>{if(during==='issue')active=false;return {url:'wss://fixture.invalid',token:'fixture.jwt.signature',expiresAt:new Date(now+60000).toISOString()};}}});
  const r=await handler(new Request(origin+'/api/broadcasts',{method:'POST',headers:{origin,authorization:'Bearer '+token,'content-type':'application/json'},body:JSON.stringify({action:'join',id})}));assert.equal(r.status,401);assert.deepEqual(await r.json(),{error:'AUTH_REQUIRED'});
 }
});
const viewerIdentity='student-'+viewer+'-session-'+session;
function moderationFixture({actor=host,providerFails=false,deny=false,revoked=false}={}){
 const calls=[];let active=true;const handler=createBroadcastHandler({origin,clock:()=>now,auth:{getUser:async()=>active?{id:actor}:null},command:async(_t,input)=>{calls.push(input);if(input.action==='grant')return {...row,sessionId:session};if(input.action==='remove'){if(deny||actor!==host)return null;return {id,creatorId:host,userId:input.userId,removed:true};}throw Error('unexpected');},rooms:{listParticipants:async()=>{if(revoked)active=false;return [participant,{...participant,identity:viewerIdentity}];},removeParticipant:async(...args)=>{calls.push(args);if(providerFails)throw Error('offline');}},allowedParticipants:async(_id,ids)=>ids});
 return {calls,run:input=>handler(new Request(origin+'/api/broadcasts',{method:'POST',headers:{origin,authorization:'Bearer '+token,'content-type':'application/json'},body:JSON.stringify(input)}))};
}
test('host-only participant listing exposes user IDs, never Auth session IDs',async()=>{
 const h=moderationFixture();let r=await h.run({action:'participants',id});assert.equal(r.status,200);assert.deepEqual(await r.json(),[{userId:viewer,mode:'unconfirmed'}]);
 for(const opts of [{actor:viewer},{revoked:true}]){const f=moderationFixture(opts);r=await f.run({action:'participants',id});assert.notEqual(r.status,200);assert.equal((await r.text()).includes(session),false);}
});
test('host removal is recorded before provider disconnection, failures remain pending',async()=>{
 for(const providerFails of [false,true]){const h=moderationFixture({providerFails});const r=await h.run({action:'remove',id,userId:viewer});assert.equal(r.status,providerFails?202:200);assert.deepEqual(await r.json(),{id,userId:viewer,state:providerFails?'removal_pending':'removal_recorded'});assert.deepEqual(h.calls[0],{action:'remove',id,userId:viewer});assert.deepEqual(h.calls[1],[room,viewerIdentity,{revokeTokenTs:1000}]);}
 for(const opts of [{actor:viewer},{deny:true}]){const f=moderationFixture(opts);assert.equal((await f.run({action:'remove',id,userId:opts.actor===viewer?host:viewer})).status,403);assert.equal(f.calls.length,1);}
});

test('host audience permission requests are durable intent, not provider success or arbitrary grants',async()=>{
 const calls=[];const handler=createBroadcastHandler({origin,clock:()=>now,auth:{getUser:async()=>({id:host})},command:async(_t,input)=>{calls.push(input);return {id,creatorId:host,userId:viewer,mode:input.mode};}});
 const run=input=>handler(new Request(origin+'/api/broadcasts',{method:'POST',headers:{origin,authorization:'Bearer '+token,'content-type':'application/json'},body:JSON.stringify(input)}));
 let r=await run({action:'permissions',id,userId:viewer,mode:'speak_share'});assert.equal(r.status,202);assert.deepEqual(await r.json(),{id,userId:viewer,mode:'speak_share',state:'permission_pending'});
 for(const input of [{action:'permissions',id,userId:host,mode:'listen'},{action:'permissions',id,userId:viewer,mode:'camera'},{action:'permissions',id,userId:[viewer],mode:'listen'},{action:'permissions',id,userId:viewer,mode:'listen',role:'host'}])assert.equal((await run(input)).status,400);
 assert.equal(calls.length,1);
});
test('foreign host or changed permission result does not confirm audience request',async()=>{
 for(const out of [null,{id,creatorId:viewer,userId:viewer,mode:'speak'},{id,creatorId:host,userId:viewer,mode:'share'}]){
  const handler=createBroadcastHandler({origin,auth:{getUser:async()=>({id:host})},command:async()=>out});const r=await handler(new Request(origin+'/api/broadcasts',{method:'POST',headers:{origin,authorization:'Bearer '+token,'content-type':'application/json'},body:JSON.stringify({action:'permissions',id,userId:viewer,mode:'speak'})}));assert.notEqual(r.status,202);
 }
});

test('host roster projects actual provider audience permissions without exposing session IDs',async()=>{
 const handler=createBroadcastHandler({origin,clock:()=>now,auth:{getUser:async()=>({id:host})},command:async()=>({...row,sessionId:session}),rooms:{listParticipants:async()=>[participant,{...participant,identity:viewerIdentity,permission:{canSubscribe:true,canPublish:true,canPublishSources:[2]}}]},allowedParticipants:async(_id,ids)=>ids});
 const r=await handler(new Request(origin+'/api/broadcasts',{method:'POST',headers:{origin,authorization:'Bearer '+token,'content-type':'application/json'},body:JSON.stringify({action:'participants',id})}));assert.deepEqual(await r.json(),[{userId:viewer,mode:'speak'}]);
});

test('broadcast routes reject coercible identifiers and creation keys before RPC',async()=>{
 const f=fixture();for(const input of [{action:'join',id:[id]},{action:'participants',id:[id]},{action:'start',title:'Campus stories',creationKey:['fixture-key-123456'],rightsAttested:true}])assert.equal((await f.run(input)).status,400);assert.deepEqual(f.stats().commands,[]);
});

test('join withholds signed token if durable removal occurs during issuance',async()=>{
 let removed=false;
 const handler=createBroadcastHandler({origin,clock:()=>now,auth:{getUser:async()=>({id:viewer})},command:async()=>removed?null:{...row,sessionId:session},rooms:{listParticipants:async()=>[participant]},allowedParticipants:async(_id,ids)=>ids,issuer:{issue:async()=>{removed=true;return {url:'wss://fixture.invalid',token:'fixture.jwt.signature',expiresAt:new Date(now+60000).toISOString()};}}});
 const r=await handler(new Request(origin+'/api/broadcasts',{method:'POST',headers:{origin,authorization:'Bearer '+token,'content-type':'application/json'},body:JSON.stringify({action:'join',id})}));assert.equal(r.status,403);assert.deepEqual(await r.json(),{error:'BROADCAST_FORBIDDEN'});
});
