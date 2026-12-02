#!/usr/bin/env bash
# Dedicated disposable, migrated local PostgreSQL only. Never use hosted DB/tunnels.
set -euo pipefail
[[ ${ALLOW_DISPOSABLE_DATABASE_TESTS:-} == yes && ${PGDATABASE:-} =~ ^student_creators_test_[a-zA-Z0-9_]+$ && ${PGHOST:-127.0.0.1} == 127.0.0.1 && -z ${PGSERVICE:-} && -z ${PGHOSTADDR:-} ]] || { echo 'Requires explicit disposable loopback database.' >&2; exit 2; }
psql_cmd=(psql -X -qAt -v ON_ERROR_STOP=1 --host=127.0.0.1 --dbname="$PGDATABASE")
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
"${psql_cmd[@]}" <<'SQL'
BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at,is_anonymous) VALUES ('cb300000-0000-4000-8000-000000000001','concurrent-campus@example.invalid',now(),false);
INSERT INTO auth.sessions(id,user_id) VALUES ('cb300000-0000-4000-8000-000000000001','cb300000-0000-4000-8000-000000000001');
INSERT INTO public.institutions(id,slug,name) VALUES('cb300000-0000-4000-8000-000000000010','concurrent-campus-fixture','Synthetic campus');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) VALUES ('cb300000-0000-4000-8000-000000000001','cb300000-0000-4000-8000-000000000010','Seller',now());
INSERT INTO public.creator_public_profiles(user_id,handle,display_name) VALUES ('cb300000-0000-4000-8000-000000000001','concurrent_campus','Synthetic seller');
UPDATE student_campus_private.activation SET enabled=true WHERE singleton;
COMMIT;
SQL
cat > "$work/create.sql" <<'SQL'
BEGIN;
SET LOCAL statement_timeout='10s';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','cb300000-0000-4000-8000-000000000001',true),set_config('request.jwt.claims','{"role":"authenticated","session_id":"cb300000-0000-4000-8000-000000000001"}',true);
DO $$ DECLARE r jsonb; BEGIN
 r:=public.campus_board_command('{"action":"create","kind":"listing","title":"Synthetic textbook","description":"Used book for testing","creationKey":"campus-concurrency-001","priceKobo":250000}');
 IF r->>'status' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Creation failed';END IF;
END $$;
SELECT pg_sleep(1);
COMMIT;
SQL
"${psql_cmd[@]}" -f "$work/create.sql" > "$work/first.log" & first=$!
"${psql_cmd[@]}" -f "$work/create.sql" > "$work/second.log" & second=$!
status=0;wait "$first" || status=1;wait "$second" || status=1
[[ $status == 0 ]] || { cat "$work/first.log" "$work/second.log"; exit 1; }
"${psql_cmd[@]}" <<'SQL'
DO $$ BEGIN
 IF (SELECT count(*) FROM student_campus_private.entries WHERE owner_id='cb300000-0000-4000-8000-000000000001' AND creation_key='campus-concurrency-001')<>1 THEN RAISE EXCEPTION 'Creation not exactly once';END IF;
 IF (SELECT count(*) FROM public.audit_events WHERE actor_id='cb300000-0000-4000-8000-000000000001' AND action='campus_board.created')<>1 THEN RAISE EXCEPTION 'Duplicate audit';END IF;
END $$;
SQL
echo 'PASS: two concurrent requests, one listing and one audit event. Destroy the disposable database.'
