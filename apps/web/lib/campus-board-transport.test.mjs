import test from 'node:test';
import assert from 'node:assert/strict';
import {createHostedBrowserAuth} from './hosted-browser-auth.mjs';
const actor='11111111-1111-4111-8111-111111111111';
test('campus board uses existing bearer closure with the fixed authorized route',async()=>{
 const calls=[];const client=createHostedBrowserAuth({now:()=>1000,fetcher:async(path,options)=>{calls.push({path,options});return Response.json(path==='/api/hosted-auth/sign-in'?{userId:actor,accessToken:'fixture.access.token',expiresIn:3600}:[]);}});
 await assert.rejects(client.authorized('campusBoard',{action:'list',kind:'listing'}),{status:401});assert.equal(calls.length,0);
 assert.deepEqual(await client.signIn('fixture@example.invalid','synthetic password'),{userId:actor,expiresAt:3601000});
 assert.deepEqual(await client.authorized('campusBoard',{action:'list',kind:'event'}),[]);
 const sent=calls[1];assert.equal(sent.path,'/api/campus-board');assert.equal(sent.options.method,'POST');assert.equal(sent.options.headers.authorization,'Bearer fixture.access.token');assert.equal(sent.options.cache,'no-store');assert.equal(sent.options.redirect,'error');assert.equal(sent.options.credentials,'same-origin');assert.deepEqual(JSON.parse(sent.options.body),{action:'list',kind:'event'});
});
test('401 invalidates browser session and does not retry the mutation',async()=>{
 let requests=0;const client=createHostedBrowserAuth({now:()=>1000,fetcher:async(path)=>{if(path==='/api/hosted-auth/sign-in')return Response.json({userId:actor,accessToken:'fixture.access.token',expiresIn:3600});requests++;return Response.json({error:'AUTH_REQUIRED'},{status:401});}});
 await client.signIn('fixture@example.invalid','synthetic password');await assert.rejects(client.authorized('campusBoard',{action:'remove',id:actor}),{status:401});assert.equal(client.hasFreshSession(),false);await assert.rejects(client.authorized('campusBoard',{action:'list',kind:'event'}),{status:401});assert.equal(requests,1);
});
