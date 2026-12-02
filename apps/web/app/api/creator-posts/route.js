import {createTextPostHandler,createTextPostRpc} from '../../../../../packages/content-core/src/creator-text-post-api.mjs';
import {readDedicatedSupabaseRuntimeConfig} from '../../../../../packages/platform-core/src/supabase-runtime-config.mjs';
import {createCurrentSupabaseAuth} from '../../../../../packages/hosted-core/src/supabase-current-auth.mjs';
export const runtime='nodejs';
export const dynamic='force-dynamic';
export async function POST(request){
 try{
  if(process.env.STUDENT_CREATORS_TEXT_POSTS_ENABLED!=='true'||process.env.STUDENT_CREATORS_TEXT_POSTS_SCHEMA_READY!=='true')throw Error('DISABLED');
  const cfg=readDedicatedSupabaseRuntimeConfig(process.env,{server:true});if(!cfg)throw Error('DISABLED');
  const auth=createCurrentSupabaseAuth({url:cfg.url,publicKey:cfg.publishableKey,serverKey:cfg.serverKey});
  const studentAuth=createCurrentSupabaseAuth({url:cfg.url,publicKey:cfg.publishableKey,serverKey:cfg.serverKey,requireStudent:true});
  const rpc=createTextPostRpc({url:cfg.url,publicKey:cfg.publishableKey});
  return createTextPostHandler({auth,studentAuth,rpc})(request);
 }catch{return Response.json({error:'TEXT_POSTS_UNAVAILABLE'},{status:503,headers:{'cache-control':'private, no-store','x-content-type-options':'nosniff'}});}
}
