import test from 'node:test';
import assert from 'node:assert/strict';
import {createHostedSocialHandler} from '../src/hosted-social-http.mjs';
const projectRef='jnkqmlbkkvccnxrgkpno',actor='80c0c4f0-847e-4779-a83c-2ff1993f1921',peer='11111111-1111-4111-8111-111111111111',token='e30.eyJzdWIiOiJ0ZXN0In0.SIGNATUREonly';
const env={APP_DATA_MODE:'hosted',STUDENT_CREATORS_STAGING_APPROVED:'true',STUDENT_CREATORS_SOCIAL_STAGING_ENABLED:'true',STUDENT_CREATORS_PUBLIC_REGISTRATION:'false',STUDENT_CREATORS_REAL_PAYMENT_ENABLED:'false',STUDENT_CREATORS_PROJECT_REF:projectRef,SUPABASE_URL:'https://'+projectRef+'.supabase.co',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_TESTONLY_EXAMPLE_123456789'};
function fixture({changes={},state={userId:actor,active:true,student:true,admin:false},reply={ok:true}}={}){
 const calls=[];
 const handle=createHostedSocialHandler({env:{...env,...changes},fetchImpl:async(url,opts)=>{
  calls.push([url,opts]);
  if(url.endsWith('/auth/v1/user'))return Response.json({id:actor,email:'synthetic@example.invalid',email_confirmed_at:'2026-11-24',is_anonymous:false});
  if(url.endsWith('/rpc/social_session_state'))return Response.json(state);
  if(url.endsWith('/rpc/creator_text_post_command'))return Response.json(true);
  return Response.json(reply);
 }});
 const run=(operation,input={},headers={},method='POST')=>handle(new Request('https://staging.example.invalid/api/social/'+operation,{method,headers:{authorization:'Bearer '+token,'content-type':'application/json',...headers},...(method==='POST'?{body:JSON.stringify(input)}:{})}),operation);
 return {calls,run};
}

test('follow and save remain current-session authorized independently of payment switches',async()=>{
 for(const changes of [{STUDENT_CREATORS_ENVIRONMENT:'production',STUDENT_CREATORS_SOCIAL_ENABLED:'true',STUDENT_CREATORS_PAYSTACK_TEST_ENABLED:'true'},
  {STUDENT_CREATORS_REAL_PAYMENT_ENABLED:'true'}]){
  for(const [operation,input,rpc] of [['follow',{creatorId:peer},'social_follow_action'],['bookmark',{contentId:peer},'social_bookmark_action']]){
   const result=fixture({changes});assert.equal((await result.run(operation,input)).status,200);
   assert.equal(result.calls.length,3);assert.ok(result.calls[2][0].endsWith('/rpc/'+rpc));
   for(const [url,options] of result.calls){assert.ok(url.startsWith('https://'+projectRef+'.supabase.co/'));assert.equal(options.headers.Authorization,'Bearer '+token);}
  }
  for(const [state,status] of [[{userId:actor,active:false,student:true,admin:false},401],[{userId:actor,active:true,student:false,admin:false},403],[{userId:peer,active:true,student:true,admin:true},503]]){
   for(const [operation,input] of [['follow',{creatorId:peer}],['bookmark',{contentId:peer}]]){
    const result=fixture({changes,state});assert.equal((await result.run(operation,input)).status,status);assert.equal(result.calls.length,2);
   }
  }
 }
});

test('social HTTP rejects a foreign project before any request in staging as well as production',async()=>{
 for(const deployment of ['staging','production']){
  const result=fixture({changes:{STUDENT_CREATORS_ENVIRONMENT:deployment,STUDENT_CREATORS_SOCIAL_ENABLED:'true',STUDENT_CREATORS_PROJECT_REF:'aaaaaaaaaaaaaaaaaaaa',SUPABASE_URL:'https://aaaaaaaaaaaaaaaaaaaa.supabase.co'}});
  assert.equal((await result.run('follow',{creatorId:peer})).status,503);assert.deepEqual(result.calls,[]);
 }
});

test('opening nonfinancial social operations does not open existing finance or learning operations',async()=>{
 for(const changes of [{STUDENT_CREATORS_ENVIRONMENT:'production',STUDENT_CREATORS_SOCIAL_ENABLED:'true',STUDENT_CREATORS_PAYSTACK_TEST_ENABLED:'true'},
  {STUDENT_CREATORS_REAL_PAYMENT_ENABLED:'true'}]){
  for(const [operation,input] of [['requestPayout',{amountKobo:20000,requestKey:'synthetic-request-123'}],['myPayouts',{}],['cancelPayout',{requestId:peer}],['myCreatorFinance',{}],['cancelClass',{classId:peer,reason:'Synthetic cancellation'}],['acceptHelp',{requestId:peer,quoteKobo:20000}],['unclassifiedFutureOperation',{}]]){
   const result=fixture({changes});assert.equal((await result.run(operation,input)).status,503);assert.deepEqual(result.calls,[]);
  }
 }
});
test('disabled creator posts do not leak through the ordinary discovery operation',async()=>{
 const lesson={id:peer,kind:'lesson'},post={id:actor,kind:'text',previewText:'Synthetic gated post'};
 for(const operation of ['feed','search','creators','myRecommendations']){
  const disabled=fixture({reply:[lesson,post]});
  assert.deepEqual(await (await disabled.run(operation)).json(),[lesson]);
  assert.equal(disabled.calls.at(-1)[0].includes('social_discover_with_posts'),false);
 }
 const enabled=fixture({reply:[lesson,post],changes:{STUDENT_CREATORS_CREATOR_POSTS_ENABLED:'true'}});
 assert.deepEqual(await (await enabled.run('feed')).json(),[lesson,post]);
 assert.ok(enabled.calls.at(-1)[0].endsWith('/rpc/social_discover_with_posts'));
});
test('actual HTTP handler verifies Auth, checks current session, then calls fixed RPC with same bearer',async()=>{
 const x=fixture(),res=await x.run('send',{peerId:peer,text:'question'});
 assert.equal(res.status,200);assert.equal(res.headers.get('cache-control'),'private, no-store');
 assert.equal(x.calls.length,3);assert.ok(x.calls[0][0].endsWith('/auth/v1/user'));assert.ok(x.calls[1][0].endsWith('/rpc/social_session_state'));assert.ok(x.calls[2][0].endsWith('/rpc/social_message_action'));
 for(const [url,o] of x.calls){assert.equal(o.headers.Authorization,'Bearer '+token);assert.equal(o.redirect,'error');}
});
test('revoked, mismatched or ineligible session fails closed before mutations',async()=>{
 for(const [state,expected] of [[{userId:actor,active:false,student:false,admin:false},401],[{userId:actor,active:true,student:false,admin:false},403],[{userId:peer,active:true,student:true,admin:true},503]]){
  const x=fixture({state});assert.equal((await x.run('send',{peerId:peer,text:'hello'})).status,expected);assert.equal(x.calls.length,2);
 }
});
test('separate admin role is required for report queues and course role assignment',async()=>{
 const ordinary=fixture();assert.equal((await ordinary.run('reportQueue',{kind:'message'})).status,403);assert.equal(ordinary.calls.length,2);
 const staff=fixture({state:{userId:actor,active:true,student:false,admin:true}});
 assert.equal((await staff.run('reportQueue',{kind:'message'})).status,200);
 assert.ok(staff.calls[2][0].endsWith('/rpc/social_report_queue'));
 assert.equal((await staff.run('setCommunityModerator',{courseId:peer,userId:actor,enabled:true,reason:'Approved role'})).status,200);
 assert.equal((await staff.run('send',{peerId:peer,text:'not enrolled'})).status,403);
});
test('general creator posts stay closed until explicitly enabled and then call only the fixed RPC',async()=>{
 const disabled=fixture();assert.equal((await disabled.run('creatorPost',{text:'A creator post',visibility:'public',creationKey:'http-creator-post-key-01'})).status,503);assert.equal(disabled.calls.length,0);
 assert.equal((await disabled.run('creatorPostLike',{postId:peer})).status,503);assert.equal(disabled.calls.length,0);
 assert.equal((await disabled.run('creatorPostComments',{postId:peer})).status,503);assert.equal(disabled.calls.length,0);
 assert.equal((await disabled.run('creatorPostsByCreator',{creatorId:peer})).status,503);assert.equal(disabled.calls.length,0);
 const enabled=fixture({changes:{STUDENT_CREATORS_CREATOR_POSTS_ENABLED:'true'}});
 assert.equal((await enabled.run('creatorPost',{text:'A creator post',visibility:'public',creationKey:'http-creator-post-key-01'})).status,200);
 assert.ok(enabled.calls[2][0].endsWith('/rpc/social_creator_post_action'));
 assert.equal((await enabled.run('creatorPostLike',{postId:peer})).status,200);assert.ok(enabled.calls[5][0].endsWith('/rpc/social_creator_post_like_action'));
 const comments=fixture({changes:{STUDENT_CREATORS_CREATOR_POSTS_ENABLED:'true'}});
 assert.equal((await comments.run('creatorPostComments',{postId:peer})).status,200);assert.ok(comments.calls[2][0].endsWith('/rpc/social_creator_post_comments_page'));
 const creatorPage=fixture({changes:{STUDENT_CREATORS_CREATOR_POSTS_ENABLED:'true'}});
 assert.equal((await creatorPage.run('creatorPostsByCreator',{creatorId:peer})).status,200);assert.ok(creatorPage.calls[2][0].endsWith('/rpc/social_creator_post_author_page'));
 const staff=fixture({changes:{STUDENT_CREATORS_CREATOR_POSTS_ENABLED:'true'},state:{userId:actor,active:true,student:false,admin:true},reply:[]});
 assert.equal((await staff.run('creatorPostReportQueue')).status,200);assert.ok(staff.calls[2][0].endsWith('/rpc/social_creator_post_report_queue'));
});
test('private text report reads recheck current session, scoped role and unchanged rows before release',async()=>{
 for(const operation of ['creatorPostReportQueue','creatorPostCommentReportQueue']){
  for(const scenario of ['revoked','scope-revoked','changed','unchanged']){
   let active=true,reads=0;const calls=[];
   const handle=createHostedSocialHandler({env:{...env,STUDENT_CREATORS_CREATOR_POSTS_ENABLED:'true'},fetchImpl:async(url,options)=>{
    calls.push(url);
    if(url.endsWith('/auth/v1/user'))return Response.json({id:actor,email:'synthetic@example.invalid',email_confirmed_at:'2026-11-24',is_anonymous:false});
    if(url.endsWith('/rpc/social_session_state'))return Response.json({userId:actor,active,student:false,admin:false});
    if(url.endsWith('/rpc/creator_text_post_command')){assert.deepEqual(JSON.parse(options.body),{_input:{action:'queue_access'}});return Response.json(scenario!=='scope-revoked');}
    reads++;if(scenario==='revoked')active=false;
    return Response.json([{id:peer,body:scenario==='changed'&&reads>1?'Changed private body':'Original private body'}]);
   }});
   const response=await handle(new Request('https://staging.example.invalid/api/social/'+operation,{method:'POST',headers:{authorization:'Bearer '+token,'content-type':'application/json'},body:'{}'}),operation);
   assert.equal(response.status,scenario==='revoked'?401:scenario==='scope-revoked'?403:200,scenario);
   const result=await response.json();
   if(scenario==='changed')assert.deepEqual(result,[]);
   if(scenario==='unchanged'){assert.deepEqual(result,[{id:peer,body:'Original private body'}]);assert.equal(reads,2);}
   if(scenario==='revoked'||scenario==='scope-revoked')assert.equal(JSON.stringify(result).includes('private body'),false);
  }
 }
});
test('disabled staging, origin, missing bearer and oversized bodies do not contact provider',async()=>{
 for(const changes of [{STUDENT_CREATORS_SOCIAL_STAGING_ENABLED:'false'},{STUDENT_CREATORS_STAGING_APPROVED:'false'},{STUDENT_CREATORS_PROJECT_REF:'otherproject12345678'}]){
  const x=fixture({changes});assert.equal((await x.run('inbox')).status,503);assert.equal(x.calls.length,0);
 }
 const x=fixture();assert.equal((await x.run('inbox',{}, {origin:'https://untrusted.example'})).status,403);
 assert.equal((await x.run('inbox',{}, {authorization:''})).status,401);
 assert.equal((await x.run('send',{text:'x'.repeat(33000)})).status,413);
 assert.equal((await x.run('inbox',{}, {},'GET')).status,405);assert.equal(x.calls.length,0);
});

test('production social runtime only accepts the existing Student Creators project',async()=>{const ref='jnkqmlbkkvccnxrgkpno';const changes={STUDENT_CREATORS_ENVIRONMENT:'production',STUDENT_CREATORS_SOCIAL_ENABLED:'true',STUDENT_CREATORS_PROJECT_REF:ref,SUPABASE_URL:'https://'+ref+'.supabase.co',STUDENT_CREATORS_REAL_PAYMENT_ENABLED:'true',STUDENT_CREATORS_STAGING_APPROVED:'false'};assert.equal((await fixture({changes}).run('inbox')).status,200);for(const patch of [{STUDENT_CREATORS_SOCIAL_ENABLED:'false'},{STUDENT_CREATORS_PROJECT_REF:'abcdefghij1234567890',SUPABASE_URL:'https://abcdefghij1234567890.supabase.co'}]){const f=fixture({changes:{...changes,...patch}});assert.equal((await f.run('inbox')).status,503);assert.equal(f.calls.length,0);}});
