import { createHash } from 'node:crypto';
import { readdir, readFile } from 'node:fs/promises';
import { resolve, relative, sep } from 'node:path';
import { pathToFileURL } from 'node:url';

const SQL_ROOTS = ['db/migrations', 'db/production', 'tasks'];

function comparePaths(left, right) {
  if (left < right) return -1;
  if (left > right) return 1;
  return 0;
}

async function walkSqlFiles(directory, repositoryRoot, files) {
  const entries = await readdir(directory, { withFileTypes: true });
  entries.sort((left, right) => comparePaths(left.name, right.name));

  for (const entry of entries) {
    const absolutePath = resolve(directory, entry.name);
    if (entry.isDirectory()) {
      await walkSqlFiles(absolutePath, repositoryRoot, files);
    } else if (entry.isFile() && entry.name.endsWith('.sql')) {
      const contents = await readFile(absolutePath);
      files.push({
        path: relative(repositoryRoot, absolutePath).split(sep).join('/'),
        sha256: createHash('sha256').update(contents).digest('hex'),
      });
    }
  }
}

export async function collectSqlInventory(repositoryRoot = process.cwd()) {
  const root = resolve(repositoryRoot);
  const files = [];

  for (const sqlRoot of SQL_ROOTS) {
    await walkSqlFiles(resolve(root, sqlRoot), root, files);
  }

  files.sort((left, right) => comparePaths(left.path, right.path));
  const productionVersions = new Map();
  for (const { path } of files) {
    const match = path.match(/^db\/production\/(\d{4,})_[^/]+\.sql$/);
    if (!match) continue;
    const paths = productionVersions.get(match[1]) ?? [];
    paths.push(path);
    productionVersions.set(match[1], paths);
  }

  const duplicateProductionVersions = [...productionVersions]
    .filter(([, paths]) => paths.length > 1)
    .map(([version, paths]) => ({ version, paths }));
  return { files, duplicateProductionVersions };
}

async function main() {
  const repositoryRoot = process.argv[2] ? resolve(process.argv[2]) : process.cwd();
  const inventory = await collectSqlInventory(repositoryRoot);
  process.stdout.write(`${JSON.stringify(inventory, null, 2)}\n`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  main().catch((error) => {
    process.stderr.write(`${error.message}\n`);
    process.exitCode = 1;
  });
}
