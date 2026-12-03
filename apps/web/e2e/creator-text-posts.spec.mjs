import {test,expect} from '@playwright/test';
const BASE=process.env.PLAYWRIGHT_BASE_URL||'http://localhost:3000';
const creator='11111111-1111-4111-8111-111111111111',viewer='22222222-2222-4222-8222-222222222222',moderator='33333333-3333-4333-8333-333333333333',post='44444444-4444-4444-8444-444444444444';
// UI fixture only. Start an isolated hosted-mode build with the two text-post
// env flags enabled; intercepted APIs never contact a provider.
test('text post workspace retries the same creation key, review is separate and viewer sees published work',async({browser})=>{
 let row=null,firstKey=null,retried=false,liked=false,comment=null,commentKey=null;const contexts=[];
 async function session(actor,student){
  const context=await browser.newContext({baseURL:BASE,viewport:{width:390,height:844}});contexts.push(context);const page=await context.newPage();
  await page.route('**/api/hosted-auth/refresh',r=>r.fulfill({json:{accessToken:'one.two.three',userId:actor,expiresIn:3600}}));
  await page.route('**/api/account/state',r=>r.fulfill({json:{userId:actor,student,admin:false,requests:[],drafts:[],profile:null}}));
  await page.route('**/api/social/**',r=>{
   const operation=new URL(r.request().url()).pathname.split('/').at(-1),input=r.request().postDataJSON();
   if(operation==='creatorPostEngagement')return r.fulfill({json:{likesCount:liked?1:0,likedByMe:liked,commentsCount:comment?1:0}});
   if(operation==='creatorPostLike'){liked=true;return r.fulfill({json:{liked:true,likesCount:1}});}
   if(operation==='creatorPostComments')return r.fulfill({json:comment?[comment]:[]});
   if(operation==='creatorPostComment'){
    if(!commentKey){commentKey=input.creationKey;comment={id:'55555555-5555-4555-8555-555555555555',authorId:viewer,body:input.text,createdAt:'2026-12-02T00:00:00Z'};return r.fulfill({status:503,json:{error:'HOSTED_SOCIAL_UNAVAILABLE'}});}
    expect(input.creationKey).toBe(commentKey);return r.fulfill({json:{id:comment.id,replayed:true}});
   }
   return r.fulfill({json:[]});
  });
  await page.route('**/api/creator-posts',async r=>{
   const input=r.request().postDataJSON();expect(r.request().headers().authorization).toBe('Bearer one.two.three');
   if(input.action==='queue_access')return r.fulfill({json:{allowed:actor===moderator}});
   if(input.action==='own')return r.fulfill({json:row&&actor===creator?[row]:[]});
   if(input.action==='discover')return r.fulfill({json:row?.status==='published'?[{...row,accessAvailable:true}]:[]});
   if(input.action==='queue')return r.fulfill({json:actor===moderator&&row?.status==='in_review'?[row]:[]});
   if(input.action==='create'&&actor===creator){
    expect(input.courseId).toBeUndefined();expect(input.rightsAttested).toBe(true);
    if(!firstKey){firstKey=input.key;row={id:post,creatorId:creator,title:input.title,body:input.body,category:input.category,visibility:input.visibility,displayName:'Synthetic creator',handle:'synthetic_creator',status:'draft',version:1,publishedAt:null,priceKobo:input.priceKobo??0};return r.fulfill({status:503,json:{error:'TEXT_POSTS_UNAVAILABLE'}});}
    expect(input.key).toBe(firstKey);retried=true;
   }else if(input.action==='submit'&&actor===creator){expect(input.version).toBe(1);row={...row,status:'in_review',version:2};}
   else if(input.action==='approve'&&actor===moderator){expect(input.version).toBe(2);row={...row,status:'published',version:3,publishedAt:'2026-11-30T00:00:00Z'};}
   else return r.fulfill({status:403,json:{error:'FORBIDDEN'}});
   return r.fulfill({json:{id:row.id,status:row.status,version:row.version}});
  });
  return page;
 }
 try{
  const own=await session(creator,true);await own.goto('/create');const createLink=own.getByRole('link',{name:/Write a text post/});await expect(createLink).toHaveAttribute('href','/posts');await createLink.click();
  await own.getByLabel('Title',{exact:true}).fill('Original synthetic art');await own.getByLabel('Post',{exact:true}).fill('Written fixture, no course needed.');await own.getByRole('checkbox').check();await own.getByRole('button',{name:'Save draft'}).click();
  await own.getByRole('button',{name:'Retry the same request'}).click();await expect(own.getByText('Confirmed: draft')).toBeVisible();expect(retried).toBe(true);
  await own.getByRole('button',{name:'Submit for review'}).click();await expect(own.getByText('Confirmed: in_review')).toBeVisible();
  const review=await session(moderator,false);await review.goto('/posts');await review.getByRole('button',{name:'Staff review'}).click();await review.getByLabel('Decision or removal reason').fill('Synthetic approval reason');await review.getByRole('button',{name:'Approve',exact:true}).click();await expect(review.getByText('Confirmed: published')).toBeVisible();
  const other=await session(viewer,true);await other.goto('/posts?creatorId='+creator);await expect(other.getByRole('heading',{name:'Original synthetic art'})).toBeVisible();await expect(other.getByText('Written fixture, no course needed.')).toBeVisible();
  await other.getByRole('button',{name:'Like · 0',exact:true}).click();await expect(other.getByRole('button',{name:'Liked · 1',exact:true})).toHaveAttribute('aria-pressed','true');
  await other.getByRole('button',{name:'Comments · 0',exact:true}).click();await other.getByLabel('Add a comment',{exact:true}).fill('Retry-safe original reply');
  await other.getByRole('button',{name:'Comment',exact:true}).click();await expect(other.locator('main').getByRole('alert')).toContainText('Comment was not confirmed');
  await other.getByRole('button',{name:'Comment',exact:true}).click();await expect(other.getByText('Retry-safe original reply',{exact:true})).toBeVisible();
  await expect(other.getByRole('button',{name:'Comments · 1',exact:true})).toBeVisible();
  expect(await other.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth)).toBe(true);
 }finally{await Promise.all(contexts.map(c=>c.close()));}
});
