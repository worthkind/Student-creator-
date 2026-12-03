import test from 'node:test';
import assert from 'node:assert/strict';
import {probeWorkerReadiness} from '../src/worker-readiness.mjs';
import {createServer} from 'node:net';
import {mkdtemp,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {writeWorkerHeartbeat} from '../src/worker-heartbeat.mjs';
import {freshScannerVersion} from './scanner-fixture.mjs';
const now=Date.parse('2026-12-02T12:00:00Z');
const env={STUDENT_CREATORS_IDENTITY_SCANNER_ENABLED:'true',CLAMD_SOCKET:'/run/clamav/clamd.sock',TZ:'UTC',LC_ALL:'C'};
const pulse={live:true,ready:true,state:'tick_complete'};
const current='ClamAV 1.4.3/28000/Wed Dec  2 10:00:00 2026';
test('readiness probes actual loaded signatures while retaining independent worker liveness',async()=>{
 for(const flag of ['STUDENT_CREATORS_IDENTITY_SCANNER_ENABLED','STUDENT_CREATORS_MEDIA_SOURCE_WORKER_ENABLED']){
  let probes=0;
  const config={...env,STUDENT_CREATORS_IDENTITY_SCANNER_ENABLED:'false',[flag]:'true'};
  const result=await probeWorkerReadiness({env:config,now,readHeartbeat:()=>pulse,scannerFactory:options=>{probes++;assert.deepEqual(options,{socketPath:env.CLAMD_SOCKET,timeoutMs:1500});return {version:async()=>current};}});
  assert.equal(result.live,true);assert.equal(result.ready,true);assert.equal(result.scanner.state,'current');assert.equal(probes,1);
 }
 const stale=await probeWorkerReadiness({env,now,readHeartbeat:()=>pulse,scannerFactory:()=>({version:async()=> 'ClamAV 1.4.3/1/Sat Jan  1 00:00:00 2000'})});
 assert.equal(stale.live,true);assert.equal(stale.ready,false);assert.equal(stale.scanner.state,'stale');
});
test('missing scanner, malformed metadata and incorrect timezone/locale never become ready or leak provider errors',async()=>{
 const factory=()=>({version:async()=>{throw Error('PRIVATE_PROVIDER_SECRET');}});
 for(const config of [env,{...env,TZ:'Africa/Lagos'},{...env,LC_ALL:'en_US.UTF-8'}]){
  const result=await probeWorkerReadiness({env:config,now,readHeartbeat:()=>pulse,scannerFactory:factory});
  assert.equal(result.live,true);assert.equal(result.ready,false);assert.equal(JSON.stringify(result).includes('PRIVATE_PROVIDER_SECRET'),false);
 }
});
test('non-scanning queues keep compatible health; missing pulse avoids pointless socket probes',async()=>{
 const scannerFactory=()=>assert.fail('Scanner should not be contacted');
 assert.deepEqual(await probeWorkerReadiness({env:{},now,readHeartbeat:()=>pulse,scannerFactory}),pulse);
 const missing={live:false,ready:false,state:'unavailable'};
 assert.deepEqual(await probeWorkerReadiness({env,now,readHeartbeat:()=>missing,scannerFactory}),missing);
});
test('health CLI probes the Unix socket and exposes distinct liveness/readiness exit codes without raw scanner output',async()=>{
 const directory=await mkdtemp(join(tmpdir(),'worker-readiness-')),socketPath=join(directory,'clamd.sock'),heartbeat=join(directory,'heartbeat.json');
 let version='ClamAV 1.4.3/1/Sat Jan  1 00:00:00 2000';
 const server=createServer(socket=>socket.on('data',bytes=>{assert.equal(bytes.toString(),'zVERSION\0');socket.end(version+'\0');}));
 await new Promise((resolve,reject)=>{server.once('error',reject);server.listen(socketPath,resolve);});
 const execute=promisify(execFile);
 async function check(argumentsList=[]){
  const options={env:{PATH:process.env.PATH,HOME:process.env.HOME,...env,CLAMD_SOCKET:socketPath,STUDENT_CREATORS_WORKER_HEARTBEAT_PATH:heartbeat}};
  try{return {status:0,...await execute(process.execPath,['scripts/check-worker-health.mjs',...argumentsList],options)};}
  catch(error){return {status:error.code,stdout:error.stdout,stderr:error.stderr};}
 }
 try{
  writeWorkerHeartbeat(heartbeat,'tick_complete');
  const live=await check(),notReady=await check(['--ready']);
  assert.equal(live.status,0);assert.equal(notReady.status,1);assert.equal(JSON.parse(live.stdout).scanner.state,'stale');
  assert.equal(live.stdout.includes('ClamAV'),false);assert.equal(live.stderr,'');
  version=freshScannerVersion();
  const ready=await check(['--ready']);assert.equal(ready.status,0);assert.equal(JSON.parse(ready.stdout).ready,true);
  writeWorkerHeartbeat(heartbeat,'degraded');
  assert.equal((await check()).status,0);assert.equal((await check(['--ready'])).status,1);
 }finally{await new Promise(resolve=>server.close(resolve));await rm(directory,{recursive:true,force:true});}
});
