#!/usr/bin/env bash
# ONLY a fresh, migrated, disposable local database. Never connect to a tunnel or hosted DB.
set -euo pipefail
[[ ${ALLOW_DISPOSABLE_DATABASE_TESTS:-} == yes && ${PGDATABASE:-} =~ ^student_creators_test_[a-zA-Z0-9_]+$ ]] || { echo 'Requires a fresh disposable student_creators_test_* database and explicit opt-in.' >&2; exit 2; }
[[ ${PGHOST:-127.0.0.1} == 127.0.0.1 && -z ${PGSERVICE:-} && -z ${PGHOSTADDR:-} ]] || { echo 'Only direct loopback database allowed.' >&2; exit 2; }
psql_cmd=(psql -X -qAt -v ON_ERROR_STOP=1 --host=127.0.0.1 --dbname="$PGDATABASE")
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
# Committed synthetic fixtures are intentionally left in this disposable DB.
"${psql_cmd[@]}" > "$work/setup.log" <<'SQL'
BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at) VALUES
 ('bc100000-0000-4000-8000-000000000001','concurrent-broadcast-host@example.invalid',now()),
 ('bc100000-0000-4000-8000-000000000002','concurrent-broadcast-viewer@example.invalid',now());
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE 'bc100000-%';
INSERT INTO public.institutions(id,slug,name) VALUES('bc100000-0000-4000-8000-000000000010','fixture-concurrent-broadcast-campus','Synthetic campus');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) VALUES
 ('bc100000-0000-4000-8000-000000000001','bc100000-0000-4000-8000-000000000010','Host',now()),
 ('bc100000-0000-4000-8000-000000000002','bc100000-0000-4000-8000-000000000010','Viewer',now());
INSERT INTO public.creator_public_profiles(user_id,handle,display_name) VALUES('bc100000-0000-4000-8000-000000000001','concurrent_broadcast','Broadcast host');
UPDATE student_broadcast_private.activation SET enabled=true WHERE singleton;
INSERT INTO student_broadcast_private.broadcasts(id,creator_id,creation_key,title,expires_at) VALUES ('bc100000-0000-4000-8000-000000000011','bc100000-0000-4000-8000-000000000001','fixture-concurrent-removal','Concurrent removal',now()+interval '1 hour');
COMMIT;
SQL
cat > "$work/remove.sql" <<'SQL'
BEGIN;
SET LOCAL statement_timeout='10s';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','bc100000-0000-4000-8000-000000000001',true),set_config('request.jwt.claims','{"role":"authenticated","session_id":"bc100000-0000-4000-8000-000000000001"}',true);
DO $$ DECLARE r jsonb; BEGIN
 r:=public.creator_broadcast_command('{"action":"remove","id":"bc100000-0000-4000-8000-000000000011","userId":"bc100000-0000-4000-8000-000000000002"}');
 IF r->>'removed' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'removal failed'; END IF;
END $$;
-- Keep the broadcast row lock held while the competing request runs.
SELECT pg_sleep(1);
COMMIT;
SQL
"${psql_cmd[@]}" -f "$work/remove.sql" > "$work/first.log" & first=$!
"${psql_cmd[@]}" -f "$work/remove.sql" > "$work/second.log" & second=$!
status=0; wait "$first" || status=1; wait "$second" || status=1
[[ $status == 0 ]] || { echo 'Concurrent removal transaction failed' >&2; exit 1; }
"${psql_cmd[@]}" <<'SQL'
DO $$ BEGIN
 IF (SELECT count(*) FROM student_broadcast_private.removals WHERE broadcast_id='bc100000-0000-4000-8000-000000000011')<>1 THEN RAISE EXCEPTION 'removal is not exactly once'; END IF;
 IF (SELECT count(*) FROM public.audit_events WHERE action='broadcast.viewer_removed' AND target_id='bc100000-0000-4000-8000-000000000011')<>1 THEN RAISE EXCEPTION 'audit event is not exactly once'; END IF;
END $$;
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','bc100000-0000-4000-8000-000000000002',true),set_config('request.jwt.claims','{"role":"authenticated","session_id":"bc100000-0000-4000-8000-000000000002"}',true);
DO $$ BEGIN
 IF public.creator_broadcast_command('{"action":"grant","id":"bc100000-0000-4000-8000-000000000011"}') IS NOT NULL THEN RAISE EXCEPTION 'removed viewer can rejoin'; END IF;
END $$;
ROLLBACK;
SQL
echo 'PASS concurrent removal: one row, one audit event, viewer grant denied. Destroy disposable database.'
