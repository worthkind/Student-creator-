// Real engine smoke test; no provider credentials, no identity bytes, no malware.
// The test database contains a synthetic signature for a harmless ASCII marker.
import assert from 'node:assert/strict';
import {createClamdIdentityScanner,processNextIdentityScan} from '../packages/hosted-core/src/private-identity-scanner.mjs';
import {processLiveMediaSource} from '../packages/hosted-core/src/live-media-source.mjs';
import {readScannerReadiness} from '../packages/hosted-core/src/scanner-readiness.mjs';
const socketPath=process.env.CLAMD_SOCKET;
const scanner=createClamdIdentityScanner({socketPath,timeoutMs:10000});
let ready=false;
for(let i=0;i<40;i++){
 try{await scanner.version();ready=true;break;}catch{await new Promise(r=>setTimeout(r,250));}
}
assert.ok(ready,'Real clamd engine did not become ready');
const clean=Buffer.from('Worthkind harmless document fixture 2026');
const matched=Buffer.from('Worthkind fixture: WK_CLAMD_SYNTHETIC_SIGNATURE_20261125');
assert.equal(await scanner.scan(clean),'clean');
assert.equal(await scanner.scan(matched),'malicious');
assert.equal(readScannerReadiness(await scanner.version()).ready,false);
let claims=0;
await assert.rejects(processNextIdentityScan({scanner,store:{claimScan:async()=>{claims++;return null;}}}),/SCANNER_SIGNATURES_UNAVAILABLE/);
await assert.rejects(processLiveMediaSource({scanner,store:{claim:async()=>{claims++;return null;}}}),/SCANNER_SIGNATURES_UNAVAILABLE/);
assert.equal(claims,0);
console.log('PASS: real clamd Unix socket clean/signature matching; unversioned synthetic-only database cannot claim either production scan queue.');
