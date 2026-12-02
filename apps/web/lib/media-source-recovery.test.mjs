import test from 'node:test';
import assert from 'node:assert/strict';
import * as media from './hosted-media-source.mjs';
import {hostedCreatorRequest} from './hosted-creator-client.mjs';

const lessonId='11111111-1111-4111-8111-111111111111';
const sourceId='22222222-2222-4222-8222-222222222222';
const current={id:sourceId,state:'reserved',videoState:null};

test('upload replacement uses the existing actor-authorized restart route and validates both IDs',()=>{
 const route=hostedCreatorRequest('mediaSourceRestart',{lessonId,sourceId});
 assert.equal(route.path,`/api/lessons/${lessonId}/media-source`);
 assert.equal(route.method,'POST');
 assert.deepEqual(JSON.parse(route.body),{action:'restart',id:sourceId});
 for(const input of [{lessonId:'invalid',sourceId},{lessonId,sourceId:'invalid'}])assert.throws(()=>hostedCreatorRequest('mediaSourceRestart',input));
});

test('only explicit pre-dispatch upload status offers replacement; provider uncertainty never does',()=>{
 assert.equal(typeof media.readMediaSourceStatus,'function');
 for(const state of ['reserved','rejected','review'])assert.equal(media.readMediaSourceStatus({...current,state}).canReplace,true);
 for(const state of ['queued','leased','dispatching','dispatched'])assert.equal(media.readMediaSourceStatus({...current,state}).canReplace,false);
 for(const videoState of ['initializing','waiting','processing','ready','errored','cancelled','timed_out','deleted','unsafe'])assert.equal(media.readMediaSourceStatus({...current,state:'review',videoState,canReplace:true}).canReplace,false);
 for(const input of [null,[],{...current,id:'invalid'},{id:sourceId,state:'reserved'},{...current,state:'published'},{...current,videoState:'published'}])assert.throws(()=>media.readMediaSourceStatus(input));
 assert.deepEqual(media.readMediaSourceStatus({...current,uploadUrl:'private',digest:'private'}),{...current,canReplace:true});
});

test('replacement rereads the active source and waits for an explicit restart acknowledgement',async()=>{
 assert.equal(typeof media.replaceMediaSource,'function');
 const calls=[];
 const result=await media.replaceMediaSource({lessonId,sourceId,request:async(operation,input)=>{calls.push({operation,input});return operation==='mediaSourceStatus'?current:{restarted:true};}});
 assert.deepEqual(result,{restarted:true});
 assert.deepEqual(calls,[{operation:'mediaSourceStatus',input:{lessonId}},{operation:'mediaSourceRestart',input:{lessonId,sourceId}}]);
 for(const row of [{...current,id:lessonId},{...current,state:'leased'},{...current,state:'review',videoState:'initializing'}]){
  let restarts=0;
  await assert.rejects(media.replaceMediaSource({lessonId,sourceId,request:async operation=>{if(operation==='mediaSourceRestart')restarts++;return row;}}),/MEDIA_RESTART_NOT_AVAILABLE/);
  assert.equal(restarts,0);
 }
 for(const reply of [null,{}, {restarted:false},{restarted:'true'}])await assert.rejects(media.replaceMediaSource({lessonId,sourceId,request:async operation=>operation==='mediaSourceStatus'?current:reply}),/MEDIA_RESTART_UNCONFIRMED/);
 let attempts=0;
 await assert.rejects(media.replaceMediaSource({lessonId,sourceId,request:async operation=>{if(operation==='mediaSourceStatus')return current;attempts++;throw Error('UNCONFIRMED');}}),/UNCONFIRMED/);
 assert.equal(attempts,1);
});
