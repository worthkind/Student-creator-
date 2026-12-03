import {test,expect} from '@playwright/test';
const baseURL=process.env.PLAYWRIGHT_BASE_URL||'http://localhost:3000';
const expected=process.env.EXPECTED_MEDIA_MODE||'private';
test('creator studio follows the selected media mode without a provider request',async({browser})=>{
 const context=await browser.newContext({baseURL}),page=await context.newPage();
 try{
  await page.route('**/api/**',async route=>{
   const path=new URL(route.request().url()).pathname;
   if(path==='/api/hosted-auth/refresh')return route.fulfill({json:{accessToken:'one.two.three',userId:'11111111-1111-4111-8111-111111111111',expiresIn:3600}});
   if(path==='/api/account/state')return route.fulfill({json:{userId:'11111111-1111-4111-8111-111111111111',student:true,admin:false,requests:[],drafts:[],profile:null}});
   return route.fulfill({json:[]});
  });
  await page.goto('/studio');
  const privateUpload=page.getByRole('heading',{name:'Upload original video',exact:true}),testUpload=page.getByRole('heading',{name:'Video upload',exact:true});
  if(expected==='private'){await expect(privateUpload).toBeVisible();await expect(testUpload).toHaveCount(0);}
  else if(expected==='test'){await expect(testUpload).toBeVisible();await expect(privateUpload).toHaveCount(0);}
  else{expect(expected).toBe('disabled');await expect(page.getByRole('status').filter({hasText:'Video uploads and playback are disabled for this runtime.'})).toBeVisible();await expect(privateUpload).toHaveCount(0);await expect(testUpload).toHaveCount(0);}
 }finally{await context.close();}
});
