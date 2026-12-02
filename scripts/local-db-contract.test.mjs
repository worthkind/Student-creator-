import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import test from 'node:test';

const runner=new URL('./test-local-db-contract.py',import.meta.url).pathname;
const root=new URL('../',import.meta.url).pathname;
test('local database runner lists the full current workflow without opening a connection',()=>{
 const result=JSON.parse(execFileSync('python3',[runner,'--list'],{cwd:root,encoding:'utf8',env:{HOME:process.env.HOME,PATH:process.env.PATH,PGHOST:'not-a-local-server.invalid',PGDATABASE:'never_touch_hosted'}}));
 assert.equal(result.executed,false);assert.equal(result.restores.length,2);
 assert.ok(result.steps.length>=17);assert.match(result.workflowSha256,/^[a-f0-9]{64}$/);
 const commands=result.steps.map(step=>step.command).join('\n');
 assert.match(commands,/0034_canonical_text_engagement\.sql/);
 assert.match(commands,/0009_private_storage_buckets\.sql/);
 assert.match(commands,/test-concurrent-creator-comment-quota\.sh/);
 assert.ok(result.steps.every(step=>!step.name.startsWith('Restore ')&&!step.name.startsWith('Install ')));
});
test('local database runner refuses caller-selected databases or hosts',()=>{
 for(const argumentsList of [['--host','example.invalid'],['--database','hosted'],['--execute','--list']]){
  assert.throws(()=>execFileSync('python3',[runner,...argumentsList],{cwd:root,stdio:'pipe'}));
 }
});
test('local database runner isolates startup and connection configuration',()=>{
 const source=readFileSync(runner,'utf8');
 assert.match(source,/listen_addresses=''/);
 assert.match(source,/--auth-host=reject/);
 assert.match(source,/--auth-local=trust/);
 assert.match(source,/PSQLRC='\/dev\/null'/);
 assert.match(source,/finally:/);
});
