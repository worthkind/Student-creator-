import test from 'node:test';
import assert from 'node:assert/strict';
import {createHostedBrowserAuth} from './hosted-browser-auth.mjs';
const actor='11111111-1111-4111-8111-111111111111',other='22222222-2222-4222-8222-222222222222';
const command={action:'mine'};
function fixture(){let current=actor;const calls=[];const client=createHostedBrowserAuth({now:()=>1000,fetcher:async(path,options)=>{calls.push({path,options});if(path==='/api/hosted-auth/sign-in'||path==='/api/hosted-auth/refresh')return Response.json({userId:current,accessToken:current===actor?'actor.access.token':'other.access.token',expiresIn:3600});return Response.json([]);}});return {client,calls,switchActor:()=>{current=other;}};}
test('student groups fixed-route bearer transport keeps expected actor out of the RPC payload',async()=>{
 const {client,calls}=fixture();await assert.rejects(client.authorized('studentGroups',{expectedActorId:actor,command}),{status:401});assert.equal(calls.length,0);
 await client.signIn('fixture@example.invalid','synthetic password');assert.deepEqual(await client.authorized('studentGroups',{expectedActorId:actor,command}),[]);
 const sent=calls[1];assert.equal(sent.path,'/api/student-groups');assert.equal(sent.options.method,'POST');assert.equal(sent.options.headers.authorization,'Bearer actor.access.token');assert.equal(sent.options.cache,'no-store');assert.equal(sent.options.redirect,'error');assert.deepEqual(JSON.parse(sent.options.body),command);
});
test('stale account group intent cannot execute with the newly signed-in bearer',async()=>{
 const {client,calls,switchActor}=fixture();await client.signIn('fixture@example.invalid','synthetic password');switchActor();const signIn=client.signIn('other@example.invalid','synthetic password');const stale=client.authorized('studentGroups',{expectedActorId:actor,command:{action:'close',groupId:actor}});await signIn;await assert.rejects(stale,{status:409});assert.equal(calls.length,2);assert.equal(client.hasFreshSession(),true);
 await client.authorized('studentGroups',{expectedActorId:other,command});assert.equal(calls[2].options.headers.authorization,'Bearer other.access.token');
});
test('group mutations with arbitrary actor selectors and malformed commands do not reach the endpoint',async()=>{
 const {client,calls}=fixture();await client.signIn('fixture@example.invalid','synthetic password');for(const bad of [{expectedActorId:[actor],command},{expectedActorId:actor,command:[]},{expectedActorId:actor,command,token:'injected'},null])await assert.rejects(client.authorized('studentGroups',bad),/INVALID_GROUP_COMMAND/);assert.equal(calls.length,1);
});
