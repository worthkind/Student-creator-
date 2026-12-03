import {test,expect} from '@playwright/test';
const baseURL=process.env.PLAYWRIGHT_BASE_URL||'http://localhost:3000';
const enabled=process.env.EXPECTED_BROADCASTS_ENABLED!=='false';
const actor='11111111-1111-4111-8111-111111111111';

test('approved runtime shows truthful broadcast availability without payment or media-provider requests',async({browser})=>{
 const context=await browser.newContext({baseURL,viewport:{width:390,height:844}}),page=await context.newPage();
 const actions=[];
 let externalRequests=0;
 try{
  await page.route('https://**',route=>{externalRequests++;return route.abort();});
  await page.route('**/api/**',async route=>{
   const request=route.request(),path=new URL(request.url()).pathname;
   if(path==='/api/hosted-auth/refresh')return route.fulfill({json:{accessToken:'one.two.three',userId:actor,expiresIn:3600}});
   if(path==='/api/account/state')return route.fulfill({json:{userId:actor,student:true,admin:false,requests:[],drafts:[],profile:null}});
   if(path==='/api/broadcasts'){
    const input=request.postDataJSON();expect(['list','own']).toContain(input.action);actions.push(input.action);
    expect(request.headers().authorization).toBe('Bearer one.two.three');return route.fulfill({json:[]});
   }
   return route.fulfill({json:[]});
  });
  await page.goto('/broadcasts');
  await expect(page.getByRole('heading',{name:'Creator broadcasts',exact:true})).toBeVisible();
  if(enabled){
   await expect(page.getByRole('heading',{name:'Live now',exact:true})).toBeVisible();
   await expect(page.getByText('No confirmed live broadcasts.',{exact:true})).toBeVisible();
   await expect(page.getByText('Verified media client configuration is unavailable.',{exact:true})).toBeVisible();
   await page.getByRole('button',{name:'Refresh live broadcasts',exact:true}).click();
   await expect.poll(()=>actions.filter(action=>action==='list').length).toBeGreaterThan(1);
   expect(actions).toContain('own');
  }else{
   await expect(page.getByRole('status').filter({hasText:'Creator broadcasting is not available yet.'})).toBeVisible();
   await expect(page.getByRole('heading',{name:'Live now',exact:true})).toHaveCount(0);
   expect(actions).toEqual([]);
  }
  expect(externalRequests).toBe(0);
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
 }finally{await context.close();}
});
