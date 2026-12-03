import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync, mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {spawnSync} from 'node:child_process';

test('emulator cleanup waits for the writer to exit before removing its directory', context => {
 const directory = mkdtempSync(join(tmpdir(), 'android-cleanup-test-'));
 context.after(() => rmSync(directory, {recursive:true, force:true}));
 const source = readFileSync(new URL('../../../scripts/test-android-emulator.sh', import.meta.url), 'utf8');
 const cleanup = source.match(/^cleanup\(\)\{\n[\s\S]*?^\}/m)?.[0];
 assert.ok(cleanup);
 const result = spawnSync('bash', ['-c', `
set -euo pipefail
tmp="$1/avd"
mkdir -p "$tmp"
export tmp
bash <<'WRITER' &
trap 'sleep 0.2; mkdir -p "$tmp"; touch "$tmp/final-write"; exit 0' TERM
touch "$tmp/started"
while true; do sleep 0.02; done
WRITER
pid=$!
trap 'kill -KILL "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true' EXIT
for attempt in {1..100}; do
 if [[ -f "$tmp/started" ]]; then break; fi
 sleep 0.01
done
test -f "$tmp/started"
adb=true
serial=isolated-test
${cleanup}
cleanup
wait "$pid" 2>/dev/null || true
test ! -e "$tmp"
`, 'android-cleanup-test', directory], {encoding:'utf8', timeout:15000});
 assert.equal(result.status, 0, result.stderr || result.error?.message);
});
