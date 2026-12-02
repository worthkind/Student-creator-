import {probeWorkerReadiness} from '../packages/hosted-core/src/worker-readiness.mjs';
const health=await probeWorkerReadiness();
console.log(JSON.stringify(health));
// A degraded but advancing queue worker is alive. Alert on ready=false rather
// than restart it into an outage. A missing/stale heartbeat fails liveness.
process.exitCode=(process.argv.includes('--ready')?health.ready:health.live)?0:1;
