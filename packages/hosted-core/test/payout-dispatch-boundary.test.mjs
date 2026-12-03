import test from 'node:test';import assert from 'node:assert/strict';
import {processPayoutTransfer} from '../src/payout-transfer-worker.mjs';
const job={id:'11111111-1111-4111-8111-111111111111',lease:'22222222-2222-4222-8222-222222222222',reference:'pt_'+'a'.repeat(32),recipientCode:'RCP_fixture1234',amountKobo:10000,dispatch:true};
const success={status:'success',code:'TRF_fixture1234',fee:100};
test('a revoked, missing, malformed or unavailable dispatch permit never initiates transfer',async()=>{
 for(const permit of [false,undefined,'true',null,Error('unavailable')]){
  let posts=0,verifies=0,observed;const store={claim:async()=>job,record:async(j,o)=>{observed=o;return true;}};
  if(permit!==undefined)store.authorizeDispatch=async()=>{if(permit instanceof Error)throw permit;return permit;};
  const provider={initiate:async()=>posts++,verify:async()=>{verifies++;throw Error('unconfirmed');}};
  assert.deepEqual(await processPayoutTransfer({store,provider,allowDispatch:true}),{state:'retry'});
  assert.equal(posts,0);assert.equal(verifies,1);assert.equal(observed.status,'unknown');
 }
});
test('a valid permit is consumed before the one possible POST, later leases verify only',async()=>{
 const calls=[];let claimed=job;const store={claim:async()=>claimed,authorizeDispatch:async j=>{assert.equal(j.lease,job.lease);calls.push('permit');return true;},record:async()=>{calls.push('record');return true;}};
 const provider={initiate:async()=>{calls.push('POST');throw Error('ambiguous');},verify:async()=>{calls.push('GET');return success;}};
 assert.equal((await processPayoutTransfer({store,provider,allowDispatch:true})).state,'processed');
 claimed={...job,dispatch:false};assert.equal((await processPayoutTransfer({store,provider,allowDispatch:false})).state,'processed');
 assert.deepEqual(calls,['permit','POST','GET','record','GET','record']);
});
test('malformed claim fields must not be coerced into a provider request or recorded lease',async()=>{
 for(const field of ['id','lease','reference','recipientCode']){
  let calls=0;const malformed={...job,[field]:[job[field]]};const store={claim:async()=>malformed,authorizeDispatch:async()=>{calls++;return true;},record:async()=>{calls++;return true;}};const provider={initiate:async()=>calls++,verify:async()=>{calls++;return success;}};
  await assert.rejects(processPayoutTransfer({store,provider,allowDispatch:true}));assert.equal(calls,0);
 }
});
test('malformed provider observations preserve unknown state and reservation',async()=>{
 for(const value of [null,{}, {...success,code:[success.code]},{...success,fee:null},{...success,status:'made_up'},{...success,fee:-1}]){
  let observed;const store={claim:async()=>({...job,dispatch:false}),record:async(_j,o)=>{observed=o;return true;}};
  assert.deepEqual(await processPayoutTransfer({store,provider:{verify:async()=>value}}),{state:'retry'});assert.deepEqual(observed,{status:'unknown',code:null,fee:null});
 }
});
