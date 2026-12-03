import test from 'node:test';
import assert from 'node:assert/strict';
import {readScannerReadiness,requireFreshScannerVersion,SCANNER_MAX_SIGNATURE_AGE_MS} from '../src/scanner-readiness.mjs';
const now=Date.parse('2026-12-02T12:00:00Z');
const fresh='ClamAV 1.4.3/28000/Wed Dec  2 10:00:00 2026';
test('loaded signature metadata, not a successful engine ping, determines readiness',()=>{
 assert.deepEqual(readScannerReadiness(fresh,{now}),{ready:true,state:'current',signatureAgeMs:7200000});
 assert.equal(requireFreshScannerVersion(fresh,{now}),fresh);
 for(const version of ['ClamAV 1.4.3','ClamAV fixture','ClamAV 1.4.3/synthetic','ClamAV 1.4.3/0/Wed Dec  2 10:00:00 2026','ClamAV 1.4.3/28000/Tue Dec  2 10:00:00 2026','ClamAV 1.4.3/28000/Wed Feb 31 10:00:00 2026',fresh+'\n',null,'x'.repeat(121)]){
  assert.equal(readScannerReadiness(version,{now}).ready,false);assert.throws(()=>requireFreshScannerVersion(version,{now}),/SCANNER_SIGNATURES_UNAVAILABLE/);
 }
});
test('signature age bounds, future clocks and invalid policy inputs fail closed',()=>{
 const loadedAt=now-7200000;
 assert.equal(readScannerReadiness(fresh,{now:loadedAt+SCANNER_MAX_SIGNATURE_AGE_MS}).ready,true);
 assert.equal(readScannerReadiness(fresh,{now:loadedAt+SCANNER_MAX_SIGNATURE_AGE_MS+1}).state,'stale');
 assert.equal(readScannerReadiness(fresh,{now:loadedAt-1}).state,'future');
 for(const options of [{now:NaN},{now:-1},{now:1.5},{now,maxAgeMs:0},{now,maxAgeMs:Infinity},{now,maxAgeMs:604800001}])assert.equal(readScannerReadiness(fresh,options).ready,false);
});
