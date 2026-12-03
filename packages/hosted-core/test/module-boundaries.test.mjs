import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile,readdir} from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const sourceRoot=fileURLToPath(new URL('../src/',import.meta.url));

async function sourceFiles(directory){
  const entries=await readdir(directory,{withFileTypes:true});
  const nested=await Promise.all(entries.map(entry=>{
    const absolute=path.join(directory,entry.name);
    return entry.isDirectory()?sourceFiles(absolute):entry.isFile()&&entry.name.endsWith('.mjs')?[absolute]:[];
  }));
  return nested.flat();
}

test('hosted runtime does not import content-domain or local-development internals',async()=>{
  const files=await sourceFiles(sourceRoot);
  const violations=[];
  for(const file of files){
    const content=await readFile(file,'utf8');
    if(/from\s+['"][^'"]*\/(?:content-core|local-core)\/src\//.test(content)||/payment-core\/src\/bounded-response/.test(content))violations.push(path.relative(sourceRoot,file));
  }
  assert.deepEqual(violations,[],'hosted infrastructure must depend on shared contracts, not runtime-specific internals');
});
