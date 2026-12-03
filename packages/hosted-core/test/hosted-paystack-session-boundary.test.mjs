import test from 'node:test';
import assert from 'node:assert/strict';
import {createHostedCheckoutHandler,processHostedPaystackCharge} from '../src/hosted-paystack-bridge.mjs';
const actor='11111111-1111-4111-8111-111111111111',other='22222222-2222-4222-8222-222222222222',lessonId='33333333-3333-4333-8333-333333333333',orderId='44444444-4444-4444-8444-444444444444';
const origin='https://app.invalid',reference='sc_'+'a'.repeat(32),authorizationUrl='https://checkout.paystack.com/fixture';
const order={orderId,reference,domain:'test',amountKobo:20000,status:'claimed',create:true};
const request=()=>new Request(origin+'/checkout',{method:'POST',headers:{origin,authorization:'Bearer synthetic','idempotency-key':'synthetic_checkout_001'}});
function fixture({changeAt=null,changedActor=null,status='claimed',domain='test'}={}){
 let current=actor,initializations=0;const finishes=[];
 const revoke=when=>{if(changeAt===when)current=changedActor;};
 const o={...order,domain,reference:domain==='live'?'lc_'+'a'.repeat(32):reference,status,create:status==='claimed',authorizationUrl};
 const handler=createHostedCheckoutHandler({domain,checkoutEnabled:true,origin,auth:{getUser:async()=>current?{id:current}:null},store:{reserve:async()=>{revoke('reserve');return o;},finish:async(id,url)=>{finishes.push([id,url]);revoke('finish');return true;},canReturn:async()=>true},gateway:{initialize:async()=>{initializations++;revoke('initialize');return {reference:o.reference,authorizationUrl};}}});
 return {run:()=>handler(domain==='live'?new Request(origin+'/checkout',{method:'POST',headers:{origin,authorization:'Bearer synthetic','idempotency-key':'synthetic_checkout_001','x-student-creators-terms-version':'terms-v1'}}):request(),{lessonId}),stats:()=>({initializations,finishes})};
}
test('test checkout with revoked session during reservation does not initialize a provider charge',async()=>{
 const f=fixture({changeAt:'reserve'});const r=await f.run();assert.equal(r.status,401);assert.equal(f.stats().initializations,0);assert.deepEqual(await r.json(),{error:'AUTH_REQUIRED'});
});
test('a different session actor cannot receive a replayed checkout URL or pending order status',async()=>{
 for(const status of ['ready','paid','uncertain']){const f=fixture({changeAt:'reserve',changedActor:other,status});const r=await f.run();assert.equal(r.status,401);assert.deepEqual(await r.json(),{error:'AUTH_REQUIRED'});assert.equal(f.stats().initializations,0);}
});
test('lost session after provider initialization preserves the ready reconciliation record but withholds URL',async()=>{
 for(const changeAt of ['initialize','finish']){const f=fixture({changeAt});const r=await f.run();assert.equal(r.status,401);assert.deepEqual(await r.json(),{error:'AUTH_REQUIRED'});assert.deepEqual(f.stats(),{initializations:1,finishes:[[orderId,authorizationUrl]]});}
});
test('valid test checkout and replay retain their original response semantics',async()=>{
 for(const [status,expected] of [['claimed',201],['ready',200],['uncertain',202]]){const f=fixture({status});const r=await f.run();assert.equal(r.status,expected);assert.equal(f.stats().initializations,status==='claimed'?1:0);}
});
test('test settlement rejects wrong reference or malformed provider fee at the independent worker boundary',async()=>{
 const event={key:'charge:synthetic',leaseId:actor,reference,providerTx:'tx_synthetic'};
 const valid={reference,providerTransactionId:event.providerTx,domain:'test',currency:'NGN',amountKobo:20000,providerFeeKobo:100};
 for(const charge of [{...valid,reference:'sc_'+'b'.repeat(32)},{...valid,providerFeeKobo:-1},{...valid,providerFeeKobo:20001},{...valid,providerFeeKobo:1.5}]){
  let settled=0,retried=0;const store={claim:async()=>event,snapshot:async()=>order,settle:async()=>{settled++;return true;},retry:async()=>{retried++;return true;}};
  assert.deepEqual(await processHostedPaystackCharge({store,gateway:{verify:async()=>charge}}),{state:'retry'});assert.equal(settled,0);assert.equal(retried,1);
 }
});
test('verified test settlement remains accepted',async()=>{
 const event={key:'charge:synthetic',leaseId:actor,reference,providerTx:'tx_synthetic'};let count=0;
 const store={claim:async()=>event,snapshot:async()=>order,settle:async()=>{count++;return true;},retry:async()=>{throw Error('unexpected retry');}};
 const charge={reference,providerTransactionId:event.providerTx,domain:'test',currency:'NGN',amountKobo:20000,providerFeeKobo:0};
 assert.deepEqual(await processHostedPaystackCharge({store,gateway:{verify:async()=>charge}}),{state:'processed'});assert.equal(count,1);
});
