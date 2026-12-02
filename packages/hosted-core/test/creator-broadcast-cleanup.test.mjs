import test from 'node:test';
import assert from 'node:assert/strict';
import {processBroadcastCleanup} from '../src/creator-broadcast-cleanup.mjs';
const id='11111111-1111-4111-8111-111111111111',lease='22222222-2222-4222-8222-222222222222';
test('cleanup only acts on leased room, and finalizes only when the database accepts its lease',async()=>{
 const calls=[];const job={id,lease,final:true};const deps={claim:async()=>job,rooms:{deleteRoom:async name=>calls.push(name)},finish:async(j,ok)=>{assert.deepEqual(j,job);assert.equal(ok,true);return true;}};
 assert.deepEqual(await processBroadcastCleanup(deps),{state:'processed'});assert.deepEqual(calls,['wk-broadcast-'+id]);
 await assert.rejects(processBroadcastCleanup({...deps,finish:async()=>false}));
});
test('provider failures are retriable, empty queues and malformed leases do not touch provider',async()=>{
 const job={id,lease,final:false};let n=0;const deps={claim:async()=>job,rooms:{deleteRoom:async()=>{n++;throw Error('offline');}},finish:async(j,ok)=>{assert.deepEqual(j,job);assert.equal(ok,false);return true;}};
 assert.deepEqual(await processBroadcastCleanup(deps),{state:'retry'});
 assert.deepEqual(await processBroadcastCleanup({...deps,claim:async()=>null}),{state:'empty'});
 await assert.rejects(processBroadcastCleanup({...deps,claim:async()=>({...job,lease:'bad'})}));assert.equal(n,1);
});

import {processBroadcastReconcile} from '../src/creator-broadcast-cleanup.mjs';
test('connected viewers with revoked or blocked session are removed using fresh provider cutoff',async()=>{
 const good='student-'+id+'-session-'+id,bad='student-'+id+'-session-'+lease,job={id,lease};const removed=[];
 const deps={claim:async()=>job,rooms:{listParticipants:async()=>[{identity:good},{identity:bad}],removeParticipant:async(...a)=>removed.push(a)},allowedParticipants:async(b,ids)=>{assert.equal(b,id);assert.deepEqual(ids,[good,bad]);return [good];},finish:async(j,ok)=>{assert.deepEqual(j,job);return ok;},clock:()=>1000000};
 assert.deepEqual(await processBroadcastReconcile(deps),{state:'processed'});assert.deepEqual(removed,[['wk-broadcast-'+id,bad,{revokeTokenTs:1000}]]);
 await assert.rejects(processBroadcastReconcile({...deps,finish:async()=>false}));
});
test('malformed provider identities or authorizer failure never report successful reconciliation',async()=>{
 const job={id,lease};let n=0;const deps={claim:async()=>job,rooms:{listParticipants:async()=>[{identity:'foreign'}],removeParticipant:async()=>n++},allowedParticipants:async()=>[],finish:async(j,ok)=>{assert.equal(ok,false);return true;}};
 assert.deepEqual(await processBroadcastReconcile(deps),{state:'retry'});assert.equal(n,0);
});
test('malformed UUID claim arrays cannot initiate cleanup or reconciliation',async()=>{
 for(const [field,worker] of [['id',processBroadcastCleanup],['lease',processBroadcastCleanup],['id',processBroadcastReconcile],['lease',processBroadcastReconcile]]){
  const valid={id,lease,final:true};let calls=0;const job={...valid,[field]:[valid[field]]};
  await assert.rejects(worker({claim:async()=>job,rooms:{deleteRoom:async()=>calls++,listParticipants:async()=>{calls++;return [];},removeParticipant:async()=>calls++},allowedParticipants:async()=>[],finish:async()=>{calls++;return true;}}));assert.equal(calls,0);
 }
});

const audience='33333333-3333-4333-8333-333333333333';
const hostIdent='student-'+id+'-session-'+id,viewerIdent='student-'+audience+'-session-'+lease;
const listenPermission={canSubscribe:true,canPublish:false,canPublishData:false};
function permissionFixture({mode='speak',current=listenPermission,change=false,providerFails=false,hostLive=true}={}){
 const calls=[];let reads=0;const job={id,lease};const participants=[{identity:hostIdent,state:'ACTIVE',tracks:hostLive?[{type:'VIDEO',muted:false}]:[]},{identity:viewerIdent,permission:current}];
 const deps={claim:async()=>job,rooms:{listParticipants:async()=>participants,removeParticipant:async(...args)=>calls.push(['remove',...args]),updateBroadcastAudiencePermission:async(...args)=>{calls.push(['permission',...args]);if(providerFails)throw Error('uncertain');return true;}},allowedParticipants:async(_id,ids)=>ids,participantPermissions:async(j,ids)=>{assert.deepEqual(j,job);assert.deepEqual(ids,[hostIdent,viewerIdent]);return [{identity:hostIdent,role:'host',mode:'listen'},{identity:viewerIdent,role:'participant',mode:change&&++reads>1?'listen':mode}];},finish:async(_j,ok)=>{calls.push(['finish',ok]);return true;},clock:()=>1000000};return {calls,deps};
}
test('audience permission reconciliation never grants host role or publishes before the host is live',async()=>{
 const f=permissionFixture();assert.deepEqual(await processBroadcastReconcile(f.deps),{state:'processed'});assert.deepEqual(f.calls,[['permission','wk-broadcast-'+id,viewerIdent,'speak'],['finish',true]]);
 const noHost=permissionFixture({hostLive:false});assert.deepEqual(await processBroadcastReconcile(noHost.deps),{state:'processed'});assert.deepEqual(noHost.calls,[['finish',true]]);
});
test('excessive existing audience privileges disconnect the affected session rather than leave tracks active',async()=>{
 const f=permissionFixture({mode:'share',current:{canSubscribe:true,canPublish:true,canPublishSources:[2,3]}});assert.deepEqual(await processBroadcastReconcile(f.deps),{state:'processed'});assert.deepEqual(f.calls,[['remove','wk-broadcast-'+id,viewerIdent,{revokeTokenTs:1000}],['finish',true]]);
});
test('provider uncertainty or a concurrently revoked permission does not confirm a stale grant',async()=>{
 for(const opts of [{change:true},{providerFails:true}]){const f=permissionFixture(opts);assert.deepEqual(await processBroadcastReconcile(f.deps),{state:'retry'});assert.deepEqual(f.calls,[['permission','wk-broadcast-'+id,viewerIdent,'speak'],['remove','wk-broadcast-'+id,viewerIdent,{revokeTokenTs:1000}],['finish',false]]);}
});
