import test from 'node:test';
import assert from 'node:assert/strict';
import {createClassTokenIssuer} from '../src/livekit-class-tokens.mjs';
import {createLiveKitRoomService} from '../src/livekit-room-service.mjs';
const id='11111111-1111-4111-8111-111111111111', identity='student-'+id+'-session-'+id;
const room='wk-broadcast-'+id, klass='wk-class-'+id;
const options={url:'wss://fixture.example.invalid',apiKey:'fixture-key',apiSecret:'fixture-secret-not-real',clock:()=>1000000};
const payload=token=>JSON.parse(Buffer.from(token.split('.')[1],'base64url').toString());
test('broadcast tokens are separate from class tokens; viewer has no publish privileges',()=>{
 const issuer=createClassTokenIssuer({...options,roomKind:'broadcast',ttlSeconds:120});
 const viewer=payload(issuer.issue({room,identity,role:'participant'}).token);
 assert.equal(viewer.video.room,room);assert.equal(viewer.video.canPublish,false);assert.equal(viewer.video.canPublishData,false);assert.equal(viewer.exp-viewer.iat,120);
 const host=payload(issuer.issue({room,identity,role:'host'}).token);
 assert.deepEqual(host.video.canPublishSources,['camera','microphone','screen_share']);
 assert.throws(()=>issuer.issue({room:klass,identity,role:'host'}));
 assert.throws(()=>createClassTokenIssuer(options).issue({room,identity,role:'host'}));
 assert.throws(()=>issuer.issue({room,identity:'student-'+id,role:'host'}));
 assert.throws(()=>createClassTokenIssuer({...options,roomKind:'other'}));
});
test('broadcast room service scopes participant read to the exact namespace and identity',async()=>{
 let calls=0;
 const service=createLiveKitRoomService({...options,roomKind:'broadcast',fetchImpl:async(url,o)=>{calls++;assert.equal(url,'https://fixture.example.invalid/twirp/livekit.RoomService/GetParticipant');assert.deepEqual(JSON.parse(o.body),{room,identity});assert.deepEqual(payload(o.headers.authorization.slice(7)).video,{roomAdmin:true,room});return Response.json({identity,state:'ACTIVE',tracks:[{type:'VIDEO',muted:false}]});}});
 assert.equal((await service.getParticipant(room,identity)).state,'ACTIVE');
 await assert.rejects(()=>service.getParticipant(klass,identity));await assert.rejects(()=>service.getParticipant(room,'foreign'));
 assert.equal(calls,1);
});
test('missing participant is distinct from malformed or foreign provider identity',async()=>{
 const make=(response)=>createLiveKitRoomService({...options,roomKind:'broadcast',fetchImpl:async()=>response});
 assert.equal(await make(new Response(null,{status:404})).getParticipant(room,identity),null);
 await assert.rejects(()=>make(Response.json({identity:'foreign'})).getParticipant(room,identity));
 await assert.rejects(()=>make(new Response(null,{status:503})).getParticipant(room,identity));
});

test('participant list is bounded, rejects foreign and duplicate provider identities',async()=>{
 const create=rows=>createLiveKitRoomService({...options,roomKind:'broadcast',fetchImpl:async(url,o)=>{assert.equal(url.split('/').at(-1),'ListParticipants');assert.deepEqual(JSON.parse(o.body),{room});return Response.json({participants:rows});}});
 assert.equal((await create([{identity}]).listParticipants(room)).length,1);
 for(const rows of [[{identity:'student-'+id}],[{identity},{identity}],Array(51).fill({identity})])await assert.rejects(()=>create(rows).listParticipants(room));
});

test('audience permission update is room-admin scoped, source-restricted and confirms provider state',async()=>{
 const calls=[];const service=createLiveKitRoomService({...options,roomKind:'broadcast',fetchImpl:async(url,o)=>{calls.push(JSON.parse(o.body));assert.equal(url.split('/').at(-1),'UpdateParticipant');assert.deepEqual(payload(o.headers.authorization.slice(7)).video,{roomAdmin:true,room});return Response.json({identity,permission:{canSubscribe:true,canPublish:true,canPublishSources:['MICROPHONE']}});}});
 assert.equal(await service.updateBroadcastAudiencePermission(room,identity,'speak'),true);
 assert.deepEqual(calls,[{room,identity,permission:{canSubscribe:true,canPublish:true,canPublishData:false,canUpdateMetadata:false,canPublishSources:['MICROPHONE']}}]);
 await assert.rejects(service.updateBroadcastAudiencePermission(klass,identity,'speak'));
 await assert.rejects(service.updateBroadcastAudiencePermission(room,[identity],'speak'));
 await assert.rejects(service.updateBroadcastAudiencePermission(room,identity,'camera'));
 assert.equal(calls.length,1);
});
test('audience permission response cannot confirm excessive or foreign permission',async()=>{
 for(const data of [{identity:'foreign',permission:{canSubscribe:true,canPublish:true,canPublishSources:[2]}},{identity,permission:{canSubscribe:true,canPublish:true,canPublishSources:[]}},{identity,permission:{canSubscribe:true,canPublish:true,canPublishSources:[2],canPublishData:true}},{identity,permission:{canSubscribe:true,canPublish:true,canPublishSources:[2,1]}}]){
  const s=createLiveKitRoomService({...options,roomKind:'broadcast',fetchImpl:async()=>Response.json(data)});await assert.rejects(s.updateBroadcastAudiencePermission(room,identity,'speak'));
 }
 const s=createLiveKitRoomService({...options,roomKind:'broadcast',fetchImpl:async()=>Response.json({identity,permission:{canSubscribe:true}})});assert.equal(await s.updateBroadcastAudiencePermission(room,identity,'listen'),true);
});

import {audienceCaptureControls} from '../src/broadcast-audience-permissions.mjs';
test('browser capture controls require a restricted provider-confirmed source set',()=>{
 for(const permission of [null,{}, {canSubscribe:true,canPublish:true,canPublishSources:[]},{canSubscribe:true,canPublish:true,canPublishSources:[1,2]},{canSubscribe:true,canPublish:true,canPublishSources:[2],canPublishData:true}])assert.deepEqual(audienceCaptureControls(permission),{microphone:false,screen:false});
 assert.deepEqual(audienceCaptureControls({canSubscribe:true,canPublish:true,canPublishSources:[2,3]}),{microphone:true,screen:true});
 assert.deepEqual(audienceCaptureControls({canSubscribe:true,canPublish:true,canPublishSources:['SCREEN_SHARE']}),{microphone:false,screen:true});
});
