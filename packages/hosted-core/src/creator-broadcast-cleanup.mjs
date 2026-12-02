import {audienceModes,audienceSources,audiencePermissionMatches} from '../../livekit-provider/src/broadcast-audience-permissions.mjs';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const unavailable=()=>Error('BROADCAST_UNAVAILABLE');
const validId=value=>typeof value==='string'&&UUID.test(value);
export async function processBroadcastCleanup({rooms,claim,finish}){
 const job=await claim();if(job===null)return {state:'empty'};
 if(!validId(job?.id)||!validId(job?.lease)||typeof job.final!=='boolean')throw unavailable();
 let ok=false;try{await rooms.deleteRoom('wk-broadcast-'+job.id);ok=true;}catch{}
 if(await finish(job,ok)!==true)throw unavailable();
 return {state:ok?'processed':'retry'};
}

export async function processBroadcastReconcile({rooms,claim,allowedParticipants,participantPermissions,finish,clock=()=>Date.now()}){
 const job=await claim();if(job===null)return {state:'empty'};
 if(!validId(job?.id)||!validId(job?.lease))throw unavailable();
 let ok=false;
 try{
  const room='wk-broadcast-'+job.id,participants=await rooms.listParticipants(room);
  if(!Array.isArray(participants)||participants.length>50)throw unavailable();
  const identities=participants.map(p=>p.identity);
  const identityPattern=/^student-([0-9a-f-]{36})-session-([0-9a-f-]{36})$/i;
  if(new Set(identities).size!==identities.length||identities.some(id=>{const m=typeof id==='string'&&identityPattern.exec(id);return !m||!UUID.test(m[1])||!UUID.test(m[2]);}))throw unavailable();
  const allowed=await allowedParticipants(job.id,identities);
  if(!Array.isArray(allowed)||allowed.some(id=>!identities.includes(id))||new Set(allowed).size!==allowed.length)throw unavailable();
  // Bound the provider fanout to the room's fixed participant capacity. Parallel
  // batches avoid exceeding the database lease when several users lose access.
  const denied=identities.filter(id=>!allowed.includes(id));
  const cutoff=Math.floor(clock()/1000);
  for(let i=0;i<denied.length;i+=10){const settled=await Promise.allSettled(denied.slice(i,i+10).map(identity=>rooms.removeParticipant(room,identity,{revokeTokenTs:cutoff})));if(settled.some(x=>x.status!=='fulfilled'))throw unavailable();}
  if(participantPermissions)await reconcileAudience({rooms,room,job,participants:participants.filter(p=>allowed.includes(p.identity)),participantPermissions,clock});
  ok=true;
 }catch{}
 if(await finish(job,ok)!==true)throw unavailable();
 return {state:ok?'processed':'retry'};
}

// Reuse the room's single durable reconciliation lease. Never give a viewer
// permission directly from a browser request or put publish grants in join tokens.
async function reconcileAudience({rooms,room,job,participants,participantPermissions,clock}){
 const ids=participants.map(p=>p.identity);
 async function read(){
  const rows=await participantPermissions(job,ids);
  if(!Array.isArray(rows)||rows.length>ids.length||rows.some(r=>!r||!ids.includes(r.identity)||!['host','participant'].includes(r.role)||!audienceModes.includes(r.mode)||r.role==='host'&&r.mode!=='listen')||new Set(rows.map(r=>r.identity)).size!==rows.length)throw unavailable();
  return new Map(rows.map(r=>[r.identity,r]));
 }
 const desired=await read();
 const activeHost=participants.some(p=>desired.get(p.identity)?.role==='host'&&['ACTIVE',2].includes(p.state)&&Array.isArray(p.tracks)&&p.tracks.some(t=>t&&['AUDIO','VIDEO',0,1].includes(t.type)&&(t.muted===false||t.muted===undefined)));
 const remove=identity=>rooms.removeParticipant(room,identity,{revokeTokenTs:Math.floor(clock()/1000)});
 const changes=[];
 for(const p of participants){
  const policy=desired.get(p.identity);
  if(policy?.role==='host')continue;
  if(!policy){changes.push({identity:p.identity,mode:null});continue;}
  const mode=activeHost?policy.mode:'listen';
  if(audiencePermissionMatches(p.permission,mode))continue;
  // Disconnect on downgrades, malformed state or unexpected sources. This
  // avoids retaining an already published track when only one source is revoked.
  // A new join token is always subscribe-only. The next reconcile may promote it.
  const current=audienceModes.find(m=>audiencePermissionMatches(p.permission,m));
  if(!current||!audienceSources(current).every(s=>audienceSources(mode).includes(s)))changes.push({identity:p.identity,mode:null});
  else changes.push({identity:p.identity,mode});
 }
 // Denials first; at most ten provider mutations (plus compensations) per lease.
 changes.sort((a,b)=>Number(a.mode!==null)-Number(b.mode!==null));
 const batch=changes.slice(0,10),attempted=[];
 const results=await Promise.allSettled(batch.map(async c=>{
  if(c.mode===null)return remove(c.identity);
  attempted.push(c);
  if(await rooms.updateBroadcastAudiencePermission(room,c.identity,c.mode)!==true)throw unavailable();
 }));
 let confirm;
 try{confirm=attempted.length?await read():desired;}catch{confirm=null;}
 const stale=attempted.filter(c=>!confirm||confirm.get(c.identity)?.role!=='participant'||confirm.get(c.identity)?.mode!==c.mode||!participants.some(p=>confirm.get(p.identity)?.role==='host'&&['ACTIVE',2].includes(p.state)&&Array.isArray(p.tracks)&&p.tracks.some(t=>t&&['AUDIO','VIDEO',0,1].includes(t.type)&&(t.muted===false||t.muted===undefined))));
 const failed=results.some(r=>r.status!=='fulfilled');
 // A timed-out update might have reached LiveKit. Compensate conservatively;
 // do not tell the host a grant was confirmed. Periodic reconciliation continues.
 if(failed||stale.length){const rollback=failed?attempted:stale;await Promise.allSettled(rollback.map(c=>remove(c.identity)));throw unavailable();}
 if(changes.length>batch.length)throw unavailable();
}
