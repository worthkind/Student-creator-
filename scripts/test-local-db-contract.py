import argparse
import hashlib
import json
import os
import pathlib
import re
import shutil
import signal
import subprocess
import tempfile


def workflow_steps(root):
    workflow = root / '.github/workflows/ci.yml'
    content = workflow.read_text()
    lines = content.splitlines()
    start = lines.index('  database-contract:') + 1
    selected = []
    current = None
    collecting = False
    for line in lines[start:]:
        if re.match(r'^  [A-Za-z][A-Za-z0-9_-]*:', line):
            break
        if line.startswith('      - name: '):
            current = {'name': line.split('- name: ', 1)[1], 'command': ''}
            selected.append(current)
            collecting = False
        elif current is not None and line.startswith('        run: '):
            value = line.split('run: ', 1)[1]
            collecting = value == '|'
            if not collecting:
                if value.startswith(('>', '|')):
                    raise ValueError('Unsupported workflow command block')
                current['command'] = value + '\n'
        elif collecting:
            if line.startswith('          '):
                current['command'] += line[10:] + '\n'
            elif line.strip():
                collecting = False
    commands = [step for step in selected if not step['name'].startswith(('Install ', 'Restore '))]
    if not commands or any(not step['command'].strip() for step in commands):
        raise ValueError('Database workflow has missing commands')
    for step in commands:
        if '${{' in step['command']:
            raise ValueError('Workflow interpolation requires explicit local adaptation')
    return {'executed': False, 'workflowSha256': hashlib.sha256(content.encode()).hexdigest(),
            'steps': commands, 'restores': ['campus_ci', 'campus_ci_live']}


def execute(root, contract):
    if os.geteuid() == 0:
        raise SystemExit('Use an unprivileged local user; no hosted database is supported')
    for executable in ['initdb', 'pg_ctl', 'createdb', 'psql', 'pg_dump', 'pg_restore', 'bash']:
        if shutil.which(executable) is None:
            raise SystemExit('Missing local test executable: ' + executable)
    workspace = pathlib.Path(tempfile.mkdtemp(prefix='student-creators-q1-pg.', dir='/tmp'))
    data = workspace / 'data'
    environment = {name: os.environ[name] for name in ['HOME', 'PATH'] if name in os.environ}
    environment.update(PGHOST=str(workspace), PGPORT='55439', PGUSER='postgres', PGDATABASE='campus_ci',
                       PSQLRC='/dev/null', PGPASSFILE='/dev/null', PGSERVICEFILE='/dev/null', RUNNER_TEMP=str(workspace))
    started = False

    def run(arguments):
        return subprocess.run(arguments, cwd=root, env=environment, check=True)

    def interrupted(signum, frame):
        raise SystemExit('Local database tests interrupted')

    previous = signal.signal(signal.SIGTERM, interrupted)
    try:
        run(['initdb', '-D', str(data), '-U', 'postgres', '--auth-local=trust', '--auth-host=reject', '--no-locale', '--encoding=UTF8'])
        run(['pg_ctl', '-D', str(data), '-l', str(workspace / 'postgres.log'), '-o',
             "-k " + str(workspace) + " -p 55439 -c listen_addresses=''", '-w', 'start'])
        started = True
        run(['createdb', 'campus_ci'])
        for step in contract['steps']:
            print('EXECUTING: ' + step['name'], flush=True)
            run(['bash', '-euo', 'pipefail', '-c', step['command']])
        for source, fixture, assertion in [
            ('campus_ci', 'backup_restore_fixture.sql', 'backup_restore_assert.sql'),
            ('campus_ci_live', 'backup_restore_live_fixture.sql', 'backup_restore_live_assert.sql'),
        ]:
            target = source + '_restore'
            backup = workspace / (source + '.dump')
            print('RESTORING ISOLATED: ' + source, flush=True)
            run(['psql', '-X', '-d', source, '-v', 'ON_ERROR_STOP=1', '-f', 'db/tests/' + fixture])
            run(['pg_dump', '-d', source, '--format=custom', '-f', str(backup)])
            run(['createdb', target])
            run(['pg_restore', '--exit-on-error', '--dbname=' + target, str(backup)])
            run(['psql', '-X', '-d', target, '-v', 'ON_ERROR_STOP=1', '-f', 'db/tests/' + assertion])
        print('PASS: ' + str(len(contract['steps'])) + ' database workflow steps and both isolated restores; no hosted database accessed', flush=True)
    finally:
        if started:
            subprocess.run(['pg_ctl', '-D', str(data), '-m', 'immediate', '-w', 'stop'], cwd=root, env=environment, check=False)
        shutil.rmtree(workspace)
        signal.signal(signal.SIGTERM, previous)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='List or execute trusted database CI contracts on a fresh private-socket local PostgreSQL cluster only')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--list', action='store_true')
    mode.add_argument('--execute', action='store_true')
    options = parser.parse_args()
    repository = pathlib.Path(__file__).resolve().parent.parent
    contract = workflow_steps(repository)
    if options.execute:
        execute(repository, contract)
    else:
        print(json.dumps(contract, indent=2))
