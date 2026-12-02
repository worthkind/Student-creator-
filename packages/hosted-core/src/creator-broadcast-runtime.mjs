import {readDedicatedSupabaseRuntimeConfig,supabaseServerHeaders} from '../../platform-core/src/supabase-runtime-config.mjs';
import {readBoundedGatewayResponse} from '../../platform-core/src/bounded-response.mjs';
import {createCurrentSupabaseAuth} from './supabase-current-auth.mjs';
import {createClassTokenIssuer} from '../../livekit-provider/src/livekit-class-tokens.mjs';
import {createLiveKitRoomService} from '../../livekit-provider/src/livekit-room-service.mjs';
import {createBroadcastCommand,createBroadcastHandler} from './creator-broadcast-api.mjs';
import {processBroadcastCleanup,processBroadcastReconcile} from './creator-broadcast-cleanup.mjs';
const unavailable=()=>Error('BROADCAST_UNAVAILABLE');
function alias(env,names){const v=names.map(k=>env[k]).filter(x=>typeof x==='string'&&x.trim()).map(x=>x.trim());if(!v.length||v.some(x=>x!==v[0]))throw unavailable();return v[0];}
export function broadcastUiEnabled(env=process.env){return env.APP_DATA_MODE==='hosted'&&env.STUDENT_CREATORS_ENVIRONMENT==='production'&&env.STUDENT_CREATORS_PAYSTACK_TEST_ENABLED!=='true'&&env.STUDENT_CREATORS_BROADCASTS_ENABLED==='true'&&env.STUDENT_CREATORS_BROADCAST_SCHEMA_READY==='true'&&env.STUDENT_CREATORS_BROADCAST_WORKER_READY==='true'&&env.STUDENT_CREATORS_LIVEKIT_ENABLED==='true'&&env.STUDENT_CREATORS_LIVEKIT_TEST_ENABLED!=='true';}
function dependencies(env,fetcher){
 const cfg=readDedicatedSupabaseRuntimeConfig(env,{server:true});if(!cfg)throw unavailable();
 const raw=alias(env,['LIVEKIT_URL','livekit_project_url']),url=raw.startsWith('https://')?'wss://'+raw.slice(8):raw;
 const apiKey=alias(env,['LIVEKIT_API_KEY','livekit_apikey']),apiSecret=alias(env,['LIVEKIT_API_SECRET','livekit_api_secret']);
 const options={url,apiKey,apiSecret,roomKind:'broadcast'};
 const rooms=createLiveKitRoomService({...options,fetchImpl:fetcher});
 return {cfg,rooms,options};
}
function serviceRpc(cfg,fetcher){return async(name,body)=>{const r=await fetcher(new URL('/rest/v1/rpc/'+name,cfg.url),{method:'POST',headers:{...supabaseServerHeaders(cfg.serverKey),'content-type':'application/json'},body:JSON.stringify(body),cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8000)});if(!r.ok)throw unavailable();return JSON.parse(await readBoundedGatewayResponse(r,16384,unavailable));};}
function participantAuthorizer(rpc){return (id,identities)=>rpc('authorize_creator_broadcast_participants',{_id:id,_identities:identities});}
export function buildBroadcastRoute({env=process.env,fetcher=fetch}={}){
 return async request=>{
  try{
   if(!broadcastUiEnabled(env))throw unavailable();
   const origin=env.STUDENT_CREATORS_LIVEKIT_ORIGIN,parsed=new URL(origin);if(parsed.protocol!=='https:'||parsed.origin!==origin||parsed.username||parsed.password)throw unavailable();
   const {cfg,rooms,options}=dependencies(env,fetcher);
   const auth=createCurrentSupabaseAuth({url:cfg.url,publicKey:cfg.publishableKey,serverKey:cfg.serverKey,fetcher});
   const command=createBroadcastCommand({url:cfg.url,publicKey:cfg.publishableKey,fetcher});
   const issuer=createClassTokenIssuer({...options,ttlSeconds:120});
   return await createBroadcastHandler({origin,auth,command,rooms,issuer,allowedParticipants:participantAuthorizer(serviceRpc(cfg,fetcher))})(request);
  }catch{return Response.json({error:'BROADCAST_UNAVAILABLE'},{status:503,headers:{'cache-control':'private, no-store','referrer-policy':'no-referrer'}});}
 };
}
// Separate from creation activation: disabling broadcasts must not disable cleanup.
export function buildBroadcastCleanupWorker({env=process.env,fetcher=fetch}={}){
 if(env.STUDENT_CREATORS_BROADCAST_CLEANUP_ENABLED!=='true'||env.STUDENT_CREATORS_BROADCAST_SCHEMA_READY!=='true')throw unavailable();
 const {cfg,rooms}=dependencies(env,fetcher);
 const rpc=serviceRpc(cfg,fetcher);
 return async()=>{
  const cleanup=await processBroadcastCleanup({rooms,claim:()=>rpc('claim_creator_broadcast_cleanup',{}),finish:(job,success)=>rpc('finish_creator_broadcast_cleanup',{_id:job.id,_lease:job.lease,_final:job.final,_success:success})});
  if(cleanup.state!=='empty')return cleanup;
  return processBroadcastReconcile({rooms,claim:()=>rpc('claim_creator_broadcast_reconcile',{}),allowedParticipants:participantAuthorizer(rpc),participantPermissions:(job,ids)=>rpc('read_creator_broadcast_audience_permissions',{_id:job.id,_lease:job.lease,_identities:ids}),finish:(job,success)=>rpc('finish_creator_broadcast_reconcile',{_id:job.id,_lease:job.lease,_success:success})});
 };
}
