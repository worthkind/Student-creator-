import {freshScannerVersion} from './scanner-fixture.mjs';
const scannerVersion=freshScannerVersion();
import test from 'node:test';
import assert from 'node:assert/strict';
import {createMediaSourceHandler,processLiveMediaSource,MEDIA_MAX_BYTES} from '../src/live-media-source.mjs';
const creatorId='11111111-1111-4111-8111-111111111111',contentId='22222222-2222-4222-8222-222222222222',id='33333333-3333-4333-8333-333333333333',leaseId='44444444-4444-4444-8444-444444444444';
const digest='a'.repeat(64),objectKey='private/media/'+creatorId+'/'+contentId+'/'+id+'.mp4';
const input={action:'reserve',mime:'video/mp4',bytes:12,digest};
const request=(body)=>new Request('https://app.invalid',{method:body?'POST':'GET',headers:{authorization:'Bearer fixture','content-type':'application/json'},...(body?{body:JSON.stringify(body)}:{})});
function fixture({revokedAt=Infinity,changed=false,state='reserved'}={}){
 let checks=0;const calls=[];
 const handler=createMediaSourceHandler({auth:{getUser:async()=>++checks>=revokedAt?(changed?{id:contentId}:null):{id:creatorId}},origin:'https://app.invalid',store:{
  get:async()=>{calls.push('get');return {id,state};},reserve:async()=>{calls.push('reserve');return {id,state,objectKey};},restart:async()=>{calls.push('restart');return true;},queue:async()=>{calls.push('queue');return true;}
 },storage:{signedUpload:async()=>{calls.push('sign');return {uploadUrl:'https://example.invalid/fixture'};}}});
 return {calls,send:body=>handler(request(body),{lessonId:contentId})};
}
test('revoked or changed creator session cannot release media status',async()=>{
 for(const changed of [false,true]){const f=fixture({revokedAt:2,changed});const r=await f.send();assert.equal(r.status,401);assert.deepEqual(await r.json(),{error:'AUTH_REQUIRED'});assert.deepEqual(f.calls,['get']);}
});
test('media writes recheck the current creator after request parsing',async()=>{
 for(const body of [input,{action:'complete',id},{action:'restart',id}]){const f=fixture({revokedAt:2});assert.equal((await f.send(body)).status,401);assert.deepEqual(f.calls,[]);}
});
test('revocation during reservation prevents signing or release of a previously queued state',async()=>{
 for(const state of ['reserved','queued']){const f=fixture({revokedAt:3,state});const r=await f.send(input);assert.equal(r.status,401);assert.deepEqual(await r.json(),{error:'AUTH_REQUIRED'});assert.deepEqual(f.calls,['reserve']);}
});
test('revocation during media completion or restart withholds the mutation response',async()=>{
 for(const [action,call] of [['complete','queue'],['restart','restart']]){const f=fixture({revokedAt:3});const r=await f.send({action,id});assert.equal(r.status,401);assert.deepEqual(f.calls,[call]);}
});
test('valid current creator retains existing status and mutation contracts',async()=>{
 for(const [body,status,calls] of [[undefined,200,['get']],[input,201,['reserve','sign']],[{action:'complete',id},202,['queue']],[{action:'restart',id},200,['restart']]]){const f=fixture();assert.equal((await f.send(body)).status,status);assert.deepEqual(f.calls,calls);}
});
test('worker scanner unavailability never consumes a lease; oversized jobs never reach storage',async()=>{
 let claims=0;await assert.rejects(processLiveMediaSource({scanner:{version:async()=>{throw Error('scanner offline');}},store:{claim:async()=>{claims++;}}}));assert.equal(claims,0);
 await assert.rejects(processLiveMediaSource({scanner:{version:async()=>scannerVersion},store:{claim:async()=>({id,creatorId,contentId,leaseId,objectKey,mime:'video/mp4',bytes:MEDIA_MAX_BYTES+1,digest})},storage:{read:async()=>{assert.fail('oversized job reached storage');}}}));
});
test('worker storage access failure stays quarantined and does not dispatch',async()=>{
 const events=[];const result=await processLiveMediaSource({scanner:{version:async()=>scannerVersion,scan:async()=>assert.fail('scanner reached')},store:{claim:async()=>({id,creatorId,contentId,leaseId,objectKey,mime:'video/mp4',bytes:12,digest}),fail:async x=>{events.push(x);return true;},begin:async()=>assert.fail('dispatch started')},storage:{read:async()=>{throw Error('storage inaccessible');}},mux:{create:async()=>assert.fail('provider reached')}});
 assert.deepEqual(result,{state:'retry'});assert.deepEqual(events,[{id,leaseId,verdict:'inconclusive'}]);
});
