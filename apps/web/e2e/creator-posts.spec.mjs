import {test,expect} from '@playwright/test';

const BASE=process.env.PLAYWRIGHT_BASE_URL||'http://localhost:3000';
const alice='11111111-1111-4111-8111-111111111111',bob='22222222-2222-4222-8222-222222222222',postId='33333333-3333-4333-8333-333333333333';
const timestamp='2026-11-30T10:00:00.123456+00:00';
async function accountRoutes(page,currentActor=()=>alice,{student=true,admin=false}={}){
 await page.route('**/api/hosted-auth/refresh',route=>route.fulfill({json:{accessToken:'one.two.three',userId:currentActor(),expiresIn:3600}}));
 await page.route('**/api/account/state',route=>route.fulfill({json:{userId:currentActor(),student,admin,profile:{displayName:'Synthetic creator',institutionId:bob},requests:[],drafts:[]}}));
}

test('text post profile prerequisites and disabled-provider errors keep the draft and give actionable guidance',async({browser})=>{
 const context=await browser.newContext({baseURL:BASE}),page=await context.newPage();
 let code='CREATOR_PROFILE_REQUIRED';
 try{
  await accountRoutes(page);
  await page.route('**/api/social/**',route=>new URL(route.request().url()).pathname.endsWith('/creatorPost')?route.fulfill({status:code==='CREATOR_PROFILE_REQUIRED'?409:503,json:{error:code}}):route.fulfill({json:[]}));
  await page.goto('/create/post');
  await page.getByLabel('Your post',{exact:true}).fill('My first original story');
  await page.getByRole('button',{name:'Share post',exact:true}).click();
  await expect(page.locator('main').getByRole('alert')).toContainText('Set up your public creator profile');
  code='HOSTED_SOCIAL_DISABLED';
  await page.getByRole('button',{name:'Share post',exact:true}).click();
  await expect(page.locator('main').getByRole('alert')).toContainText('Text posts are not enabled');
  await expect(page.getByLabel('Your post',{exact:true})).toHaveValue('My first original story');
 }finally{await context.close();}
});

test('admin moderation initializes both report queues independently',async({browser})=>{
 const context=await browser.newContext({baseURL:BASE}),page=await context.newPage();
 const calls={creatorPostReportQueue:0,creatorPostCommentReportQueue:0};
 try{
  await accountRoutes(page,()=>alice,{student:false,admin:true});
  await page.route('**/api/social/**',route=>{const operation=new URL(route.request().url()).pathname.split('/').pop();if(operation in calls)calls[operation]++;return route.fulfill({json:[]});});
  await page.goto('/manage');
  await expect(page.getByText('No open creator-post reports.',{exact:true})).toBeVisible();
  await expect(page.getByText('No open comment reports.',{exact:true})).toBeVisible();
  expect(calls).toEqual({creatorPostReportQueue:1,creatorPostCommentReportQueue:1});
 }finally{await context.close();}
});

test('text post creation retries an uncertain response with the same sender key',async({browser})=>{
 const context=await browser.newContext({baseURL:BASE}),page=await context.newPage();
 const writes=[],posts=[];
 try{
  await accountRoutes(page);
  await page.route('**/api/social/**',async route=>{
   const operation=new URL(route.request().url()).pathname.split('/').pop(),body=route.request().postDataJSON();
   if(operation==='creatorPosts')return route.fulfill({json:posts});
   if(operation==='creatorPost'){
    writes.push(body);
    if(writes.length===1){posts.push({id:postId,authorId:alice,displayName:'Synthetic creator',handle:'synthetic',body:body.text,visibility:body.visibility,created_at:timestamp});return route.fulfill({status:503,json:{error:'HOSTED_SOCIAL_UNAVAILABLE'}});}
    expect(body.creationKey).toBe(writes[0].creationKey);
    return route.fulfill({json:{id:postId,replayed:true}});
   }
   return route.fulfill({json:[]});
  });
  await page.goto('/create/post');
  await page.getByLabel('Your post',{exact:true}).fill('A story about building my first AI project');
  await page.getByLabel('Who can see this?').selectOption('campus');
  await page.getByRole('button',{name:'Share post',exact:true}).click();
  await expect(page.locator('main').getByRole('alert')).toBeVisible();
  await expect(page.getByLabel('Your post',{exact:true})).toHaveValue('A story about building my first AI project');
  await page.getByRole('button',{name:'Share post',exact:true}).click();
  await expect(page.getByText('Your earlier post was already saved.',{exact:true})).toBeVisible();
  await expect(page.getByLabel('Your post',{exact:true})).toHaveValue('');
  await expect(page.getByText('A story about building my first AI project',{exact:true})).toHaveCount(1);
  expect(writes).toHaveLength(2);expect(posts).toHaveLength(1);
  expect(Object.keys(writes[0]).sort()).toEqual(['creationKey','text','visibility']);
 }finally{await context.close();}
});

test('account refresh clears the previous account draft and posts while the next feed is pending',async({browser})=>{
 const context=await browser.newContext({baseURL:BASE}),page=await context.newPage();
 let actor=alice,bobReads=0,releaseBob;
 const bobReady=new Promise(resolve=>{releaseBob=resolve;});
 try{
  await page.clock.install({time:new Date('2026-11-30T10:00:00Z')});
  await accountRoutes(page,()=>actor);
  await page.route('**/api/social/**',async route=>{
   const operation=new URL(route.request().url()).pathname.split('/').pop();
   if(operation!=='creatorPosts')return route.fulfill({json:[]});
   const owner=actor;
   if(owner===bob){bobReads++;await bobReady;}
   return route.fulfill({json:[{id:postId,authorId:owner,displayName:'Synthetic creator',handle:'synthetic',body:owner===alice?'Alice-only campus post':'Bob-only campus post',visibility:'campus',created_at:timestamp}]});
  });
  await page.goto('/create/post');
  await expect(page.getByText('Alice-only campus post',{exact:true})).toBeVisible();
  await page.getByLabel('Your post',{exact:true}).fill('Alice unpublished draft');
  actor=bob;
  await page.clock.fastForward(3_700_000);
  await page.evaluate(()=>document.dispatchEvent(new Event('visibilitychange')));
  await expect.poll(()=>bobReads).toBe(1);
  await expect(page.getByLabel('Your post',{exact:true})).toHaveValue('');
  await expect(page.getByText('Alice-only campus post',{exact:true})).toHaveCount(0);
  releaseBob();
  await expect(page.getByText('Bob-only campus post',{exact:true})).toBeVisible();
 }finally{releaseBob();await context.close();}
});

test('general creator stories appear in the feed and use text-post engagement routes',async({browser})=>{
 const context=await browser.newContext({baseURL:BASE}),page=await context.newPage();
 let liked=false;const comments=[];
 try{
  await accountRoutes(page);
  await page.route('**/api/social/**',async route=>{
   const operation=new URL(route.request().url()).pathname.split('/').pop(),body=route.request().postDataJSON();
   if(operation==='feed')return route.fulfill({json:[{id:postId,kind:'text',creatorId:bob,displayName:'Story creator',institutionName:'Synthetic campus',previewText:'My first campus festival story',publishedAt:timestamp,visibility:'public',likesCount:0,commentsCount:0,likedByMe:false}]});
   if(operation==='creatorPostLike'||operation==='creatorPostUnlike'){expect(body.postId).toBe(postId);liked=operation==='creatorPostLike';return route.fulfill({json:{liked,likesCount:liked?1:0}});}
   if(operation==='creatorPostComments')return route.fulfill({json:comments});
   if(operation==='creatorPostComment'){comments.push({id:alice,postId,authorId:alice,displayName:'Synthetic viewer',body:body.text,createdAt:timestamp});return route.fulfill({json:{id:alice,replayed:false}});}
   return route.fulfill({json:[]});
  });
  await page.goto('/');
  const card=page.getByRole('article').filter({hasText:'My first campus festival story'});
  await expect(card).toBeVisible();await expect(card.locator('video')).toHaveCount(0);
  await card.getByRole('button',{name:'Like · 0',exact:true}).click();
  await expect(card.getByRole('button',{name:'Liked · 1',exact:true})).toHaveAttribute('aria-pressed','true');
  await card.getByRole('button',{name:'Comments · 0',exact:true}).click();
  await card.getByLabel('Add a comment',{exact:true}).fill('Loved this original story');
  await card.getByRole('button',{name:'Comment',exact:true}).click();
  await expect(card.getByText('Loved this original story',{exact:true})).toBeVisible();
  await expect(card.getByRole('button',{name:'Comments · 1',exact:true})).toBeVisible();
 }finally{await context.close();}
});
