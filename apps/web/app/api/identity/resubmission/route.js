import {createIdentityResubmissionHandler,createIdentityResubmissionRpc} from '../../../../../../packages/hosted-core/src/identity-resubmission-api.mjs';
import {readDedicatedSupabaseRuntimeConfig} from '../../../../../../packages/platform-core/src/supabase-runtime-config.mjs';
import {createCurrentSupabaseAuth} from '../../../../../../packages/hosted-core/src/supabase-current-auth.mjs';
export const runtime='nodejs';
export const dynamic='force-dynamic';
export async function POST(request){
 try{
  if(process.env.STUDENT_CREATORS_IDENTITY_RESUBMISSION_ENABLED!=='true'||process.env.STUDENT_CREATORS_IDENTITY_STATUS_ENABLED!=='true'||process.env.STUDENT_CREATORS_IDENTITY_DATA_POLICY_APPROVED!=='true')throw Error('DISABLED');
  const cfg=readDedicatedSupabaseRuntimeConfig(process.env,{server:true});if(!cfg)throw Error('DISABLED');
  return createIdentityResubmissionHandler({auth:createCurrentSupabaseAuth({url:cfg.url,publicKey:cfg.publishableKey,serverKey:cfg.serverKey}),rpc:createIdentityResubmissionRpc({url:cfg.url,publicKey:cfg.publishableKey})})(request);
 }catch{return Response.json({error:'IDENTITY_RESUBMISSION_UNAVAILABLE'},{status:503,headers:{'cache-control':'private, no-store','x-content-type-options':'nosniff'}});}
}
