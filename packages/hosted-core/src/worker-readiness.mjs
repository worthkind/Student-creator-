import {readWorkerHealth,WORKER_HEARTBEAT_PATH} from './worker-heartbeat.mjs';
import {createClamdIdentityScanner} from './private-identity-scanner.mjs';
import {readScannerReadiness} from './scanner-readiness.mjs';
export async function probeWorkerReadiness({env=process.env,now=Date.now(),readHeartbeat=readWorkerHealth,scannerFactory=createClamdIdentityScanner}={}) {
 const health=readHeartbeat(env.STUDENT_CREATORS_WORKER_HEARTBEAT_PATH||WORKER_HEARTBEAT_PATH,{now});
 if(!health.live||env.STUDENT_CREATORS_IDENTITY_SCANNER_ENABLED!=='true'&&env.STUDENT_CREATORS_MEDIA_SOURCE_WORKER_ENABLED!=='true')return health;
 let scanner={ready:false,state:'configuration'};
 if(env.TZ==='UTC'&&env.LC_ALL==='C'){
  try{
   const adapter=scannerFactory({socketPath:env.CLAMD_SOCKET,timeoutMs:1500});
   scanner=readScannerReadiness(await adapter.version(),{now});
  }catch{scanner={ready:false,state:'unavailable'};}
 }
 return {...health,ready:health.ready&&scanner.ready,scanner};
}
