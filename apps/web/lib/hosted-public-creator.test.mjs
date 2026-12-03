import test from 'node:test';
import assert from 'node:assert/strict';
import {getHostedPublicCreator} from './hosted-public-creator.mjs';
const creator='11111111-1111-4111-8111-111111111111',post='22222222-2222-4222-8222-222222222222',campus='33333333-3333-4333-8333-333333333333';
const env={APP_DATA_MODE:'hosted',STUDENT_CREATORS_STAGING_APPROVED:'true',STUDENT_CREATORS_PROJECT_REF:'jnkqmlbkkvccnxrgkpno',STUDENT_CREATORS_PUBLIC_REGISTRATION:'false',STUDENT_CREATORS_REAL_PAYMENT_ENABLED:'false',supabase_url:'https://jnkqmlbkkvccnxrgkpno.supabase.co',supabase_publishable_key:'sb_publishable_fixture_only_123',STUDENT_CREATORS_GENERAL_MEDIA_ENABLED:'true',STUDENT_CREATORS_GENERAL_MEDIA_SCHEMA_READY:'true'};
test('public creator portfolio includes approved general videos but never text shadows, foreign authors or drafts',async()=>{
 const row={id:post,creator_id:creator,course_id:null,institution_id:campus,course:null,institution:{id:campus,active:true},content_format:'video',status:'published',title:'Original story',preview_text:'Public excerpt',private_object_key:'must-not-expose'};
 const fetcher=async(url,options)=>{
  assert.equal(options.headers.authorization,undefined);
  if(url.pathname.endsWith('creator_public_profiles'))return Response.json([{user_id:creator,handle:'original_creator',display_name:'Creator',bio:'Stories'}]);
  assert.equal(url.searchParams.get('select').includes('fkey!inner(code'),false);
  return Response.json([row,{...row,creator_id:campus},{...row,status:'draft'},{...row,content_format:'text'}]);
 };
 const result=await getHostedPublicCreator({creatorId:creator,env,fetcher});
 assert.deepEqual(result.posts,[{id:post,title:'Original story',previewText:'Public excerpt',courseCode:''}]);
 assert.equal(JSON.stringify(result).includes('must-not-expose'),false);
 const disabled=await getHostedPublicCreator({creatorId:creator,env:{...env,STUDENT_CREATORS_GENERAL_MEDIA_SCHEMA_READY:'false'},fetcher});
 assert.deepEqual(disabled.posts,[]);
});
