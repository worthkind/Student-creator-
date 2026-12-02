import {test,expect} from '@playwright/test';
const BASE=process.env.PLAYWRIGHT_BASE_URL||'http://localhost:3000';
const alice='11111111-1111-4111-8111-111111111111',bob='22222222-2222-4222-8222-222222222222',postId='33333333-3333-4333-8333-333333333333';
const timestamp='2026-11-30T10:00:00.123456+00:00';
async function accountRoutes(page,currentActor=()=>alice,{student=true,admin=false}={}){
 await page.route('**/api/hosted-auth/refresh',route=>route.fulfill({json:{accessToken:'one.two.three',userId:currentActor(),expiresIn:3600}}));
 await page.route('**/api/account/state',route=>route.fulfill({json:{userId:currentActor(),student,admin,profile:{displayName:'Synthetic creator',institutionId:bob},requests:[],drafts:[]}}));
}
const draft=(owner=alice,body='Original synthetic story')=>({id:postId,creatorId:owner,title:'Synthetic story',body,category:'stories',visibility:'students',status:'draft',version:1,publishedAt:null,displayName:'Synthetic creator',handle:'synthetic_creator',priceKobo:0});
async function fillDraft(page,body){
 await page.getByLabel('Title',{exact:true}).fill('Synthetic story');
 await page.getByLabel('Post',{exact:true}).fill(body);
 await page.getByRole('checkbox').check();
}
test('text post prerequisites and provider errors preserve drafts and guidance',async({browser})=>{
 const context=await browser.newContext({baseURL:BASE}),page=await context.newPage();let status=403;
 try{
  await accountRoutes(page);await page.route('**/api/social/**',route=>route.fulfill({json:[]}));
  await page.route('**/api/creator-posts',route=>{
   const command=route.request().postDataJSON();
   if(command.action==='queue_access')return route.fulfill({json:{allowed:false}});
   return command.action==='create'?route.fulfill({status,json:{error:status===403?'FORBIDDEN':'TEXT_POSTS_UNAVAILABLE'}}):route.fulfill({json:[]});
  });
  await page.goto('/create/post');await expect(page).toHaveURL(/\/posts$/);
  await expect(page.getByText(/Set up your public creator alias/)).toBeVisible();
  await fillDraft(page,'My first original story');await page.getByRole('button',{name:'Save draft',exact:true}).click();
  await expect(page.locator('main').getByRole('alert')).toContainText('permission');
  status=503;await page.getByRole('button',{name:'Save draft',exact:true}).click();
  await expect(page.locator('main').getByRole('alert')).toContainText('could not be confirmed');
  await expect(page.getByLabel('Post',{exact:true})).toHaveValue('My first original story');
  await expect(page.getByRole('button',{name:'Retry the same request'})).toBeVisible();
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
test('canonical text creation retries the same sender key without publishing',async({browser})=>{
 const context=await browser.newContext({baseURL:BASE}),page=await context.newPage();const writes=[],posts=[];
 try{
  await accountRoutes(page);await page.route('**/api/social/**',route=>route.fulfill({json:[]}));
  await page.route('**/api/creator-posts',route=>{
   const command=route.request().postDataJSON();
   if(command.action==='queue_access')return route.fulfill({json:{allowed:false}});
   if(command.action==='own')return route.fulfill({json:posts});
   if(command.action!=='create')return route.fulfill({json:[]});
   writes.push(command);
   if(writes.length===1){posts.push(draft(alice,command.body));return route.fulfill({status:503,json:{error:'TEXT_POSTS_UNAVAILABLE'}});}
   expect(command.key).toBe(writes[0].key);return route.fulfill({json:{id:postId,status:'draft',version:1}});
  });
  await page.goto('/create/post');await fillDraft(page,'A story about building my first AI project');
  await page.getByRole('button',{name:'Save draft',exact:true}).click();
  await expect(page.locator('main').getByRole('alert')).toBeVisible();
  await expect(page.getByLabel('Post',{exact:true})).toHaveValue('A story about building my first AI project');
  await page.getByRole('button',{name:'Retry the same request',exact:true}).click();
  await expect(page.getByText('Confirmed: draft',{exact:true})).toBeVisible();
  await expect(page.getByLabel('Post',{exact:true})).toHaveValue('');
  await expect(page.getByText('A story about building my first AI project',{exact:true})).toHaveCount(1);
  expect(writes).toHaveLength(2);expect(posts).toHaveLength(1);
  expect(Object.keys(writes[0]).sort()).toEqual(['action','body','category','key','rightsAttested','title','visibility']);
 }finally{await context.close();}
});
test('account refresh clears previous drafts and posts before the next account read',async({browser})=>{
 const context=await browser.newContext({baseURL:BASE}),page=await context.newPage();let actor=alice,bobReads=0,releaseBob;
 const bobReady=new Promise(resolve=>{releaseBob=resolve;});
 try{
  await page.clock.install({time:new Date('2026-11-30T10:00:00Z')});await accountRoutes(page,()=>actor);
  await page.route('**/api/social/**',route=>route.fulfill({json:[]}));
  await page.route('**/api/creator-posts',async route=>{
   const command=route.request().postDataJSON();if(command.action==='queue_access')return route.fulfill({json:{allowed:false}});
   if(command.action!=='own')return route.fulfill({json:[]});
   const owner=actor;if(owner===bob){bobReads++;await bobReady;}
   return route.fulfill({json:[draft(owner,owner===alice?'Alice-only student post':'Bob-only student post')]});
  });
  await page.goto('/create/post');await expect(page.getByText('Alice-only student post',{exact:true})).toBeVisible();
  await page.getByLabel('Post',{exact:true}).fill('Alice unpublished draft');actor=bob;
  await page.clock.fastForward(3_700_000);await page.evaluate(()=>document.dispatchEvent(new Event('visibilitychange')));
  await expect.poll(()=>bobReads).toBe(1);await expect(page.getByLabel('Post',{exact:true})).toHaveValue('');
  await expect(page.getByText('Alice-only student post',{exact:true})).toHaveCount(0);
  releaseBob();await expect(page.getByText('Bob-only student post',{exact:true})).toBeVisible();
 }finally{releaseBob();await context.close();}
});
test('general creator stories use text engagement rather than video controls',async({browser})=>{
 const context=await browser.newContext({baseURL:BASE}),page=await context.newPage();let liked=false;const comments=[];
 try{
  await accountRoutes(page);await page.route('**/api/creator-posts',route=>route.fulfill({json:[{...draft(bob,'My first campus festival story'),status:'published',publishedAt:timestamp,accessAvailable:true}]}));
  await page.route('**/api/social/**',route=>{
   const operation=new URL(route.request().url()).pathname.split('/').pop(),body=route.request().postDataJSON();
   if(operation==='feed')return route.fulfill({json:[{id:postId,kind:'text',creatorId:bob,displayName:'Story creator',institutionName:'Synthetic campus',previewText:'My first campus festival story',publishedAt:timestamp,visibility:'students',likesCount:0,commentsCount:0,likedByMe:false}]});
   if(operation==='creatorPostEngagement')return route.fulfill({json:{likedByMe:liked,likesCount:liked?1:0,commentsCount:comments.length}});
   if(operation==='creatorPostLike'||operation==='creatorPostUnlike'){expect(body.postId).toBe(postId);liked=operation==='creatorPostLike';return route.fulfill({json:{liked,likesCount:liked?1:0}});}
   if(operation==='creatorPostComments')return route.fulfill({json:comments});
   if(operation==='creatorPostComment'){comments.push({id:alice,postId,authorId:alice,displayName:'Synthetic viewer',body:body.text,createdAt:timestamp});return route.fulfill({json:{id:alice,replayed:false}});}
   return route.fulfill({json:[]});
  });
  await page.goto('/');await expect(page.getByText('My first campus festival story',{exact:true})).toHaveCount(1);
  const card=page.getByRole('article').filter({hasText:'My first campus festival story'});
  await expect(card).toBeVisible();await expect(card.locator('video')).toHaveCount(0);
  await expect(card.locator('.creator-text-header')).toContainText('Verified students');
  await card.getByRole('button',{name:'Like · 0',exact:true}).click();await expect(card.getByRole('button',{name:'Liked · 1',exact:true})).toHaveAttribute('aria-pressed','true');
  await card.getByRole('button',{name:'Comments · 0',exact:true}).click();await card.getByLabel('Add a comment',{exact:true}).fill('Loved this original story');
  await card.getByRole('button',{name:'Comment',exact:true}).click();await expect(card.getByText('Loved this original story',{exact:true})).toBeVisible();
  await expect(card.getByRole('button',{name:'Comments · 1',exact:true})).toBeVisible();
 }finally{await context.close();}
});
test('canonical fallback survives feed failure without leaking unfiltered stories into Following',async({browser})=>{
 const context=await browser.newContext({baseURL:BASE}),page=await context.newPage();
 try{
  await accountRoutes(page);
  await page.route('**/api/creator-posts',route=>route.fulfill({json:[{...draft(bob,'A fallback story outside the selected feed'),status:'published',publishedAt:timestamp,accessAvailable:true}]}));
  await page.route('**/api/social/**',route=>new URL(route.request().url()).pathname.endsWith('/creatorPostEngagement')?route.fulfill({json:{likesCount:0,likedByMe:false,commentsCount:0}}):route.fulfill({status:503,json:{error:'HOSTED_SOCIAL_UNAVAILABLE'}}));
  await page.goto('/');await expect(page.getByText('A fallback story outside the selected feed',{exact:true})).toHaveCount(1);
  await page.getByRole('button',{name:'Following',exact:true}).click();
  await expect(page.getByText('A fallback story outside the selected feed',{exact:true})).toHaveCount(0);
  await page.getByRole('button',{name:'For you',exact:true}).click();
  await expect(page.getByText('A fallback story outside the selected feed',{exact:true})).toHaveCount(1);
 }finally{await context.close();}
});
