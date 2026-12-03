import {readDedicatedSupabaseRuntimeConfig} from '../../../../../packages/platform-core/src/supabase-runtime-config.mjs';
import {createCurrentSupabaseAuth} from '../../../../../packages/hosted-core/src/supabase-current-auth.mjs';
import {studentGroupsEnabled,createStudentGroupsCommand,createStudentGroupsHandler} from '../../../../../packages/hosted-core/src/student-groups-api.mjs';
export const runtime='nodejs';
export const dynamic='force-dynamic';
export async function POST(request){
 try{
  if(!studentGroupsEnabled(process.env))throw Error('DISABLED');
  const origin=process.env.STUDENT_CREATORS_GROUPS_ORIGIN,u=new URL(origin);
  if(u.protocol!=='https:'||u.origin!==origin||u.username||u.password)throw Error('INVALID_ORIGIN');
  const cfg=readDedicatedSupabaseRuntimeConfig(process.env,{server:true});if(!cfg)throw Error('CONFIG_UNAVAILABLE');
  const auth=createCurrentSupabaseAuth({url:cfg.url,publicKey:cfg.publishableKey,serverKey:cfg.serverKey});
  return await createStudentGroupsHandler({origin,auth,command:createStudentGroupsCommand({url:cfg.url,publicKey:cfg.publishableKey})})(request);
 }catch{return Response.json({error:'GROUPS_UNAVAILABLE'},{status:503,headers:{'cache-control':'private, no-store','referrer-policy':'no-referrer'}});}
}
