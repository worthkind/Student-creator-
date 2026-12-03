import test from 'node:test';
import assert from 'node:assert/strict';
import {hostedCreatorRequest,validateIdentityFile,validateVideoFile,validateUploadDestination,putMuxVideo,readMuxStatus} from './hosted-creator-client.mjs';
const id='11111111-1111-4111-8111-111111111111';
test('general draft browser payload uses null course, not a placeholder identifier',()=>{
 const body={title:'Original story',description:'',previewText:'A preview',rightsAttested:true,creationKey:'unique-key-123456'};
 for(const courseId of [undefined,null,''])assert.equal(JSON.parse(hostedCreatorRequest('draft',{...body,courseId}).body).courseId,null);
 assert.throws(()=>hostedCreatorRequest('draft',{...body,courseId:'fake-course'}));
});
test('creator post browser operations reach their fixed API routes without caller identity fields',()=>{
 const cursor='2026-11-30T10:00:00.123456+00:00';
 const cases=[
  ['creatorPost',{text:'  Original campus story  ',visibility:'campus',creationKey:'creator-key-00001'},{text:'Original campus story',visibility:'campus',creationKey:'creator-key-00001'}],
  ['creatorPosts',{limit:30,beforeCreatedAt:cursor,beforeId:id},{limit:30,beforeCreatedAt:cursor,beforeId:id}],
  ['creatorPostsByCreator',{creatorId:id,limit:30},{creatorId:id,limit:30}],
  ['creatorPostEngagement',{postId:id},{postId:id}],
  ['creatorPostLike',{postId:id},{postId:id}],['creatorPostUnlike',{postId:id},{postId:id}],
  ['reportCreatorPost',{postId:id,reason:'A valid report reason'},{postId:id,reason:'A valid report reason'}],
  ['creatorPostComments',{postId:id,limit:30,beforeCreatedAt:cursor,beforeId:id},{postId:id,limit:30,beforeCreatedAt:cursor,beforeId:id}],
  ['creatorPostComment',{postId:id,text:'  Original reply  ',creationKey:'comment-key-00001'},{postId:id,text:'Original reply',creationKey:'comment-key-00001'}],
  ['removeCreatorPostComment',{postId:id,commentId:id},{postId:id,commentId:id}],
  ['reportCreatorPostComment',{postId:id,commentId:id,reason:'A valid report reason'},{postId:id,commentId:id,reason:'A valid report reason'}],
  ['creatorPostReportQueue',{limit:100},{limit:100}],['creatorPostCommentReportQueue',{limit:100},{limit:100}],
  ['reviewCreatorPostReport',{id,decision:'hide',reason:'Review notes'},{id,decision:'hide',reason:'Review notes'}],
  ['reviewCreatorPostCommentReport',{id,decision:'dismiss',reason:'Review notes'},{id,decision:'dismiss',reason:'Review notes'}]
 ];
 for(const [operation,input,body] of cases){
  const result=hostedCreatorRequest(operation,{...input,authorId:id,institutionId:id,reviewerId:id});
  assert.equal(result.path,'/api/social/'+operation);assert.equal(result.method,'POST');
  assert.deepEqual(JSON.parse(result.body),body);
 }
 assert.throws(()=>hostedCreatorRequest('creatorPosts',{beforeCreatedAt:cursor}));
 assert.throws(()=>hostedCreatorRequest('creatorPost',{text:'Valid body',visibility:'private',creationKey:'creator-key-00001'}));
});
test('invited onboarding supplies no browser-controlled identity, role or institution',()=>{
 const request=hostedCreatorRequest('initializeIdentity',{userId:id,institutionId:id,role:'admin'});
 assert.equal(request.path,'/api/account/onboarding');assert.equal(request.method,'POST');assert.equal(request.body,'{}');
});
test('message retry key is preserved and invalid keys cannot silently fall back',()=>{
 const out=hostedCreatorRequest('send',{peerId:id,text:'hello',creationKey:'fixture-send-1234'});
 assert.deepEqual(JSON.parse(out.body),{peerId:id,text:'hello',creationKey:'fixture-send-1234'});
 assert.throws(()=>hostedCreatorRequest('send',{peerId:id,text:'hello',creationKey:'bad'}));
});
test('draft request allowlists metadata and uses idempotency header',()=>{
 const r=hostedCreatorRequest('draft',{courseId:id,title:'Title',description:'',previewText:'Excerpt',rightsAttested:true,creationKey:'unique-key-123456',creatorId:id,lessonText:'private'});
 assert.equal(r.path,'/api/lessons/drafts');assert.equal(r.headers['idempotency-key'],'unique-key-123456');
 assert.deepEqual(Object.keys(JSON.parse(r.body)),['courseId','title','description','previewText','rightsAttested']);
 assert.throws(()=>hostedCreatorRequest('draft',{courseId:'../../bad'}));
});
test('identity sends only raw approved file with bounded size and validated request id',()=>{
 const file=new Blob(['%PDF-1234'],{type:'application/pdf'});
 const r=hostedCreatorRequest('identity',{requestId:id,file});
 assert.equal(r.path,'/api/identity/evidence/'+id);assert.equal(r.body,file);
 assert.throws(()=>validateIdentityFile(new Blob(['x'],{type:'text/plain'})));
 assert.throws(()=>hostedCreatorRequest('identity',{requestId:'../bad',file}));
});
test('privacy writes send explicit independent boolean choices',()=>{
 const r=hostedCreatorRequest('setRestrictions',{viewerId:id,view:true,comment:false,message:true});
 assert.deepEqual(JSON.parse(r.body),{viewerId:id,view:true,comment:false,message:true});
 assert.throws(()=>hostedCreatorRequest('setRestrictions',{viewerId:id,view:1,comment:false,message:true}));
});
test('Mux reservation is bodyless; unsafe upload destinations rejected',()=>{
 assert.equal(hostedCreatorRequest('muxReserve',{lessonId:id}).body,undefined);
 assert.equal(hostedCreatorRequest('muxStatus',{lessonId:id}).method,'GET');
 for(const url of ['http://storage.googleapis.com/a?x=1','https://storage.googleapis.com.evil.test/a?x=1','https://u@storage.googleapis.com/a?x=1','https://storage.googleapis.com/a'])assert.throws(()=>validateUploadDestination(url));
 assert.throws(()=>readMuxStatus({upload:{id,state:'published'}}));
 assert.equal(readMuxStatus({upload:{id,state:'ready',uploadUrl:'https://evil.test'}}).uploadUrl,undefined);
});
test('direct Mux transfer never attaches browser session or bearer',async()=>{
 const file=new Blob(['video'],{type:'video/mp4'});let called;
 await putMuxVideo({url:'https://storage.googleapis.com/path?sig=123',file,fetcher:async(u,o)=>{called=o;return new Response(null,{status:200});}});
 assert.equal(called.credentials,'omit');assert.equal(called.redirect,'error');assert.equal(called.headers.authorization,undefined);assert.equal(called.body,file);
 assert.throws(()=>validateVideoFile(new Blob([],{type:'video/mp4'})));
 await assert.rejects(putMuxVideo({url:'https://storage.googleapis.com/path?sig=123',file,fetcher:async()=>new Response('',{status:500})}),/VIDEO_TRANSFER_UNCONFIRMED/);
});

test('payout browser requests target fixed authenticated routes and exclude injected identity or recipient fields',()=>{
 const input={bankCode:'058',accountNumber:'0123456789',consent:true,creatorId:'fake',recipientCode:'fake'};
 const lookup=hostedCreatorRequest('payoutBankResolve',input);
 assert.equal(lookup.path,'/api/account/payout-bank/resolve');
 assert.deepEqual(JSON.parse(lookup.body),{bankCode:'058',accountNumber:'0123456789',consent:true});
 assert.equal(hostedCreatorRequest('payoutBankSubmit',input).path,'/api/account/payout-bank-workflow/submit');
 assert.equal(hostedCreatorRequest('payoutBankStatus').path,'/api/account/payout-bank-workflow/status');
 assert.throws(()=>hostedCreatorRequest('payoutBankSubmit',{...input,consent:false}));
 assert.throws(()=>hostedCreatorRequest('payoutBankResolve',{...input,accountNumber:123}));
 const id='da130000-0000-4000-8000-000000000001';
 assert.deepEqual(JSON.parse(hostedCreatorRequest('payoutBankRegister',{id,recipientCode:'fake'}).body),{id});
 assert.throws(()=>hostedCreatorRequest('payoutBankReview',{id,decision:'approve',evidence:'invalid reference'}));
 assert.deepEqual(JSON.parse(hostedCreatorRequest('payoutBankReview',{id,decision:'approve',evidence:'verified-ref',reviewer:'fake'}).body),{id,decision:'approve',evidence:'verified-ref'});
});

test('finance withdrawal transport exposes only fixed authorized commands and evidence',()=>{
 const id='da130000-0000-4000-8000-000000000001';
 assert.equal(hostedCreatorRequest('financeWithdrawalQueue',{}).path,'/api/governance/finance/payouts');
 assert.deepEqual(JSON.parse(hostedCreatorRequest('financeWithdrawalReview',{id,decision:'reserve',note:'Reviewed independent records',actor:'fake'}).body),{decision:'reserve',note:'Reviewed independent records'});
 assert.deepEqual(JSON.parse(hostedCreatorRequest('financeTransferAction',{id,action:'confirm_paid',evidence:'bank-evidence'}).body),{action:'confirm_paid',evidence:'bank-evidence'});
 assert.throws(()=>hostedCreatorRequest('financeTransferAction',{id,action:'confirm_paid'}));
 assert.throws(()=>hostedCreatorRequest('financeTransferAction',{id,action:'authorize',evidence:'invalid'}));
 assert.throws(()=>hostedCreatorRequest('financeTransferAction',{id,action:'send-money'}));
});
