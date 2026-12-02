import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { mkdtemp, mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';
import { collectSqlInventory } from './migration-inventory.mjs';

test('repository production migrations have unique numeric versions', async () => {
  const inventory = await collectSqlInventory(fileURLToPath(new URL('../', import.meta.url)));
  assert.deepEqual(inventory.duplicateProductionVersions, []);
});

test('database CI references every proposed core and production migration', async () => {
  const root = fileURLToPath(new URL('../', import.meta.url));
  const inventory = await collectSqlInventory(root);
  const workflow = await readFile(join(root, '.github/workflows/ci.yml'), 'utf8');
  const missing = inventory.files.filter(({path}) => /^(?:db\/migrations|db\/production)\//.test(path) && !workflow.includes(path)).map(({path}) => path);
  assert.deepEqual(missing, []);
});

async function createFixture() {
  const root = await mkdtemp(join(tmpdir(), 'sql-inventory-'));
  const fixtureFiles = [
    ['db/migrations/0007_second.sql', 'migration seven'],
    ['db/migrations/0007_first.sql', 'another migration seven'],
    ['db/production/0001_live.sql', 'production sql'],
    ['db/production/0001_other.sql', 'second production sql'],
    ['tasks/W01-sample/nested/check.sql', 'task sql'],
    ['tasks/W01-sample/notes.md', 'not sql'],
    ['db/tests/excluded.sql', 'outside inventory scope'],
  ];

  for (const [path, contents] of fixtureFiles) {
    const absolutePath = join(root, path);
    await mkdir(join(absolutePath, '..'), { recursive: true });
    await writeFile(absolutePath, contents);
  }

  return { root, fixtureFiles };
}

test('collects SQL under the requested roots in deterministic path order with content hashes', async (context) => {
  const { root, fixtureFiles } = await createFixture();
  context.after(() => rm(root, { recursive: true, force: true }));

  const inventory = await collectSqlInventory(root);
  const expected = fixtureFiles
    .filter(([path]) => path.endsWith('.sql') && !path.startsWith('db/tests/'))
    .map(([path, contents]) => ({
      path,
      sha256: createHash('sha256').update(contents).digest('hex'),
    }))
    .sort((left, right) => left.path < right.path ? -1 : left.path > right.path ? 1 : 0);

  assert.deepEqual(inventory, {
    files: expected,
    duplicateProductionVersions: [{
      version: '0001',
      paths: ['db/production/0001_live.sql', 'db/production/0001_other.sql'],
    }],
  });
  assert.deepEqual(inventory.files.map(({ path }) => path), [
    'db/migrations/0007_first.sql',
    'db/migrations/0007_second.sql',
    'db/production/0001_live.sql',
    'db/production/0001_other.sql',
    'tasks/W01-sample/nested/check.sql',
  ]);
});

test('produces byte-identical JSON on repeated runs and does not collapse duplicate numeric prefixes', async (context) => {
  const { root } = await createFixture();
  context.after(() => rm(root, { recursive: true, force: true }));

  const first = JSON.stringify(await collectSqlInventory(root));
  const second = JSON.stringify(await collectSqlInventory(root));

  assert.equal(second, first);
  const inventory = await collectSqlInventory(root);
  assert.equal(inventory.files.filter(({ path }) => path.startsWith('db/migrations/0007_')).length, 2);
  assert.deepEqual(inventory.duplicateProductionVersions, [{
    version: '0001',
    paths: ['db/production/0001_live.sql', 'db/production/0001_other.sql'],
  }]);
});


test('production migration versions are unique in this checkout', async () => {
  const inventory = await collectSqlInventory();
  assert.deepEqual(inventory.duplicateProductionVersions, []);
});

test('CLI emits the same inventory JSON and does not execute SQL', async (context) => {
  const { root, fixtureFiles } = await createFixture();
  context.after(() => rm(root, { recursive: true, force: true }));
  const expected = await collectSqlInventory(root);
  const { spawnSync } = await import('node:child_process');
  const result = spawnSync(process.execPath, [new URL('./migration-inventory.mjs', import.meta.url).pathname, root], {
    encoding: 'utf8',
  });

  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(JSON.parse(result.stdout), expected);
  assert.equal((await readFile(join(root, 'db/migrations/0007_first.sql'), 'utf8')), fixtureFiles[1][1]);
});
