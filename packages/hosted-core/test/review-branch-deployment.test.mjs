import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';

test('review branch suppresses automatic Vercel deployment at either project root without changing other branches',async()=>{
 const expected={$schema:'https://openapi.vercel.sh/vercel.json',git:{deploymentEnabled:{'codex/week1-identity-foundations':false,'codex/q1-creator-journey':false}}};
 for(const path of ['../../../vercel.json','../../../apps/web/vercel.json']){
  const config=JSON.parse(await readFile(new URL(path,import.meta.url),'utf8'));
  assert.deepEqual(config,expected);
 }
});
