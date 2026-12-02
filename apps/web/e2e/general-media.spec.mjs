import {test,expect} from '@playwright/test';
const BASE=process.env.PLAYWRIGHT_BASE_URL||'http://localhost:3000';
const actor='11111111-1111-4111-8111-111111111111',draftId='22222222-2222-4222-8222-222222222222';
test('general short creator can save without a course catalog and retry an uncertain draft with the same key',async({browser})=>{
 const context=await browser.newContext({baseURL:BASE,viewport:{width:390,height:844}}),page=await context.newPage();
 let firstKey='',attempts=0,formatCalls=0,saved=false;
 try{
  await page.route('**/api/**',async route=>{
   const request=route.request(),path=new URL(request.url()).pathname;
   if(path==='/api/hosted-auth/refresh')return route.fulfill({json:{accessToken:'one.two.three',userId:actor,expiresIn:3600}});
   if(path==='/api/account/state')return route.fulfill({json:{userId:actor,student:true,admin:false,requests:[],drafts:saved?[{id:draftId,title:'My original travel story',status:'draft',courseId:null}]:[],profile:null}});
   if(path==='/api/courses')return route.fulfill({status:503,json:{error:'CATALOG_UNAVAILABLE'}});
   if(path==='/api/lessons/drafts'){
    const input=request.postDataJSON(),key=request.headers()['idempotency-key'];
    expect(input.courseId).toBeNull();expect(input.rightsAttested).toBe(true);expect(input.title).toBe('My original travel story');
    expect(input.creatorId).toBeUndefined();expect(request.headers().authorization).toBe('Bearer one.two.three');
    if(!firstKey)firstKey=key;expect(key).toBe(firstKey);attempts++;saved=true;
    if(attempts===1)return route.fulfill({status:503,json:{error:'SERVICE_UNAVAILABLE'}});
    return route.fulfill({json:{draft:{id:draftId,title:input.title,status:'draft',courseId:null,topicId:null}}});
   }
   if(path==='/api/social/setDraftFormat'){formatCalls++;expect(request.postDataJSON()).toEqual({contentId:draftId,format:'short'});return route.fulfill({json:{contentId:draftId,format:'short',editable:true}});}
   return route.fulfill({json:[]});
  });
  await page.goto('/studio?format=short');
  await expect(page.getByRole('heading',{name:'Create a short',exact:true})).toBeVisible();
  await expect(page.getByLabel('Course context (optional)')).toHaveValue('');
  await expect(page.getByText('Course context is unavailable. You can still create general content.')).toBeVisible();
  await page.getByLabel('Title',{exact:true}).fill('My original travel story');
  await page.getByLabel('Public preview',{exact:true}).fill('My first trip outside campus');
  await page.getByRole('checkbox',{name:'I own or have permission to publish this material.'}).check();
  await page.getByRole('button',{name:'Save private draft',exact:true}).click();
  await expect(page.locator('#studio-create .form-error')).toContainText(/could not confirm|could not be confirmed/);
  await page.getByRole('button',{name:'Save private draft',exact:true}).click();
  await expect(page.getByRole('status').filter({hasText:'Private draft saved.'})).toBeVisible();
  expect(attempts).toBe(2);expect(formatCalls).toBe(1);
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
 }finally{await context.close();}
});
