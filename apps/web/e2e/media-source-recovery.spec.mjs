import {test,expect} from '@playwright/test';

const baseURL=process.env.PLAYWRIGHT_BASE_URL||'http://localhost:3000';
const actor='11111111-1111-4111-8111-111111111111';
const lessonId='22222222-2222-4222-8222-222222222222';
const sourceId='33333333-3333-4333-8333-333333333333';
const replacementId='44444444-4444-4444-8444-444444444444';

test('creator replaces an interrupted private upload only after acknowledgement and deliberately selects new bytes',async({browser})=>{
 const context=await browser.newContext({baseURL,viewport:{width:390,height:844}}),page=await context.newPage();
 let restartAttempts=0,statusReads=0,reservations=0,uploads=0,completions=0;
 try{
  await page.route('https://jnkqmlbkkvccnxrgkpno.supabase.co/storage/**',async route=>{
   expect(route.request().method()).toBe('PUT');
   expect(route.request().headers().authorization).toBeUndefined();
   expect(route.request().headers()['x-upsert']).toBe('false');
   expect(route.request().url()).toContain(replacementId+'.mp4');
   uploads++;await route.fulfill({status:200,body:''});
  });
  await page.route('**/api/**',async route=>{
   const request=route.request(),path=new URL(request.url()).pathname;
   if(path==='/api/hosted-auth/refresh')return route.fulfill({json:{accessToken:'one.two.three',userId:actor,expiresIn:3600}});
   if(path==='/api/account/state')return route.fulfill({json:{userId:actor,student:true,admin:false,requests:[],drafts:[{id:lessonId,title:'My original story',status:'draft',courseId:null}],profile:null}});
   if(path===`/api/lessons/${lessonId}/media-source`){
    expect(request.headers().authorization).toBe('Bearer one.two.three');
    if(request.method()==='GET'){statusReads++;return route.fulfill({json:{id:sourceId,state:'reserved',videoState:null}});}
    const input=request.postDataJSON();
    if(input.action==='restart'){
     expect(input).toEqual({action:'restart',id:sourceId});restartAttempts++;
     if(restartAttempts===1)return route.fulfill({status:503,json:{error:'MEDIA_SOURCE_UNAVAILABLE'}});
     return route.fulfill({json:{restarted:true}});
    }
    if(input.action==='reserve'){
     reservations++;expect(input.bytes).toBe(16);expect(input.mime).toBe('video/mp4');expect(input.digest).toMatch(/^[a-f0-9]{64}$/);
     return route.fulfill({status:201,json:{id:replacementId,state:'reserved',uploadUrl:`https://jnkqmlbkkvccnxrgkpno.supabase.co/storage/v1/object/upload/sign/student-creators-private-media/private/media/${actor}/${lessonId}/${replacementId}.mp4?token=abcdefghijklmnop`}});
    }
    if(input.action==='complete'){completions++;expect(input.id).toBe(replacementId);return route.fulfill({status:202,json:{queued:true}});}
    throw Error('Unexpected media command');
   }
   return route.fulfill({json:[]});
  });
  await page.goto('/studio');
  await page.getByRole('button',{name:'Select content',exact:true}).click();
  await page.getByRole('button',{name:'Refresh upload status',exact:true}).click();
  const replacement=page.getByRole('button',{name:'Replace this upload',exact:true});
  await expect(replacement).toBeVisible();
  const file=page.getByLabel('MP4 or WebM (up to 100 MiB)',{exact:true});
  await file.setInputFiles({name:'original.mp4',mimeType:'video/mp4',buffer:Buffer.from('1234567890123456')});
  await replacement.click();
  const uploadPanel=page.locator('section.panel').filter({has:page.getByRole('heading',{name:'Upload original video',exact:true})});
  await expect(uploadPanel.locator('.form-error')).toContainText(/could not be confirmed/);
  expect(await file.evaluate(element=>element.files.length)).toBe(1);
  expect(reservations).toBe(0);expect(uploads).toBe(0);
  await replacement.click();
  await expect(page.getByRole('status').filter({hasText:'Previous upload retained. Choose a file to start a new private upload.'})).toBeVisible();
  expect(await file.evaluate(element=>element.files.length)).toBe(0);
  expect(reservations).toBe(0);expect(statusReads).toBe(3);
  await expect(replacement).toHaveCount(0);
  await file.setInputFiles({name:'replacement.mp4',mimeType:'video/mp4',buffer:Buffer.from('1234567890123456')});
  await page.getByRole('button',{name:'Upload video',exact:true}).click();
  await expect(page.getByRole('status').filter({hasText:'Video submitted for scanning.'})).toBeVisible();
  expect(reservations).toBe(1);expect(uploads).toBe(1);expect(completions).toBe(1);
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
 }finally{await context.close();}
});

test('provider-uncertain review uploads are not offered replacement or automatically retried',async({browser})=>{
 const context=await browser.newContext({baseURL}),page=await context.newPage();
 let mutations=0;
 try{
  await page.route('**/api/**',async route=>{
   const request=route.request(),path=new URL(request.url()).pathname;
   if(path==='/api/hosted-auth/refresh')return route.fulfill({json:{accessToken:'one.two.three',userId:actor,expiresIn:3600}});
   if(path==='/api/account/state')return route.fulfill({json:{userId:actor,student:true,admin:false,requests:[],drafts:[{id:lessonId,title:'My original story',status:'draft',courseId:null}],profile:null}});
   if(path===`/api/lessons/${lessonId}/media-source`){if(request.method()!=='GET')mutations++;return route.fulfill({json:{id:sourceId,state:'review',videoState:'initializing'}});}
   return route.fulfill({json:[]});
  });
  await page.goto('/studio');
  await page.getByRole('button',{name:'Select content',exact:true}).click();
  await page.getByRole('button',{name:'Refresh upload status',exact:true}).click();
  await expect(page.getByRole('status').filter({hasText:'Upload status: review'})).toBeVisible();
  await expect(page.getByRole('button',{name:'Replace this upload',exact:true})).toHaveCount(0);
  await expect(page.getByText('Processing or provider review must finish before this upload can be replaced.')).toBeVisible();
  expect(mutations).toBe(0);
 }finally{await context.close();}
});

test('account refresh clears the previous private upload selection and replacement controls before account data arrives',async({browser})=>{
 const context=await browser.newContext({baseURL}),page=await context.newPage();
 const nextActor='55555555-5555-4555-8555-555555555555';
 let currentActor=actor,nextAccountReads=0,releaseNextAccount;
 const nextAccountReady=new Promise(resolve=>{releaseNextAccount=resolve;});
 try{
  await page.clock.install({time:new Date('2026-12-02T12:00:00Z')});
  await page.route('**/api/**',async route=>{
   const path=new URL(route.request().url()).pathname,owner=currentActor;
   if(path==='/api/hosted-auth/refresh')return route.fulfill({json:{accessToken:'one.two.three',userId:owner,expiresIn:3600}});
   if(path==='/api/account/state'){
    if(owner===nextActor){nextAccountReads++;await nextAccountReady;}
    return route.fulfill({json:{userId:owner,student:true,admin:false,requests:[],drafts:owner===actor?[{id:lessonId,title:'My private upload',status:'draft',courseId:null}]:[],profile:null}});
   }
   if(path===`/api/lessons/${lessonId}/media-source`)return route.fulfill({json:{id:sourceId,state:'reserved',videoState:null}});
   return route.fulfill({json:[]});
  });
  await page.goto('/studio');
  await page.getByRole('button',{name:'Select content',exact:true}).click();
  await page.getByRole('button',{name:'Refresh upload status',exact:true}).click();
  await expect(page.getByRole('button',{name:'Replace this upload',exact:true})).toBeVisible();
  const file=page.getByLabel('MP4 or WebM (up to 100 MiB)',{exact:true});
  await file.setInputFiles({name:'private-original.mp4',mimeType:'video/mp4',buffer:Buffer.from('1234567890123456')});
  currentActor=nextActor;
  await page.clock.fastForward(3_700_000);
  await page.evaluate(()=>document.dispatchEvent(new Event('visibilitychange')));
  await expect.poll(()=>nextAccountReads).toBe(1);
  await expect(page.getByRole('button',{name:'Replace this upload',exact:true})).toHaveCount(0);
  await expect(page.getByRole('status').filter({hasText:'Upload status: reserved'})).toHaveCount(0);
  await expect(file).toHaveCount(0);
  releaseNextAccount();
 }finally{releaseNextAccount();await context.close();}
});
