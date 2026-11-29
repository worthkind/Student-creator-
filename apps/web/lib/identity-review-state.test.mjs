import test from 'node:test';
import assert from 'node:assert/strict';
import {identityReviewState} from './identity-review-state.mjs';
const request={id:'request-one',method:'manual_id',status:'pending',expiresAt:'2030-01-01T00:00:00Z'};
test('persisted scanning and clean evidence cannot be offered as a new upload',()=>{
 for(const evidenceState of ['quarantined','clean','malicious','inconclusive']){
  const state=identityReviewState({...request,evidenceState},Date.parse('2026-01-01'));
  assert.equal(state.canUpload,false);assert.equal(state.received,true);assert.ok(state.label);
 }
 assert.equal(identityReviewState({...request,evidenceState:'clean'}).label,'Awaiting authorized review');
});
test('reserved bytes can be retried, while expired and terminal requests never reopen',()=>{
 assert.equal(identityReviewState({...request,evidenceState:'reserved'}).canUpload,true);
 assert.equal(identityReviewState({...request,evidenceState:null}).canUpload,true);
 for(const status of ['approved','rejected','revoked'])assert.equal(identityReviewState({...request,status,evidenceState:'clean'}).canUpload,false);
 assert.equal(identityReviewState({...request,expiresAt:'2000-01-01'}).canUpload,false);
 assert.equal(identityReviewState({...request,expiresAt:'2000-01-01',evidenceState:'quarantined'}).label,'Request expired — contact support');
 assert.equal(identityReviewState({...request,evidenceState:'unknown'}).canUpload,false);
});
test('legacy missing state is not misrepresented as a confirmed scan',()=>{
 const state=identityReviewState(request);assert.equal(state.received,false);assert.equal(state.canUpload,true);assert.equal(state.label,'Scan status unavailable');
});
