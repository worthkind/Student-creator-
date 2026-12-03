#!/usr/bin/env bash
set -euo pipefail
test "${PGDATABASE:-}" = campus_ci_live
case "${PGHOST:-}" in localhost|127.0.0.1|/tmp/student-creators-q1-pg.*) ;; *) echo 'Disposable local PostgreSQL required' >&2; exit 1;; esac
unset PGHOSTADDR PGSERVICE PGSERVICEFILE PGOPTIONS
umask 077
workspace=$(mktemp -d)
database="campus_q1_comment_test_${BASHPID}"
first_pid=''
second_pid=''
cleanup(){
 exec 3>&- 2>/dev/null || true
 if [ -n "$first_pid" ]; then kill "$first_pid" 2>/dev/null || true; fi
 if [ -n "$second_pid" ]; then kill "$second_pid" 2>/dev/null || true; fi
 dropdb --if-exists --force "$database" >/dev/null 2>&1 || true
 rm -rf "$workspace"
}
trap cleanup EXIT
createdb "$database"
pg_dump --format=custom -f "$workspace/schema.dump"
pg_restore --exit-on-error --dbname="$database" "$workspace/schema.dump" >/dev/null
export PGDATABASE="$database"
psql -X -v ON_ERROR_STOP=1 > "$workspace/seed.log" <<'SQL'
INSERT INTO public.institutions(id,slug,name) VALUES('64000000-0000-4000-8000-000000000100','creator-quota-test','Synthetic quota institution');
INSERT INTO auth.users(id,email_confirmed_at) VALUES('64000000-0000-4000-8000-000000000001',now()),('64000000-0000-4000-8000-000000000002',now());
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE '64000000-%';
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) SELECT id,'64000000-0000-4000-8000-000000000100','Synthetic quota student',now() FROM auth.users WHERE id::text LIKE '64000000-%';
INSERT INTO public.creator_public_profiles(user_id,handle,display_name) VALUES('64000000-0000-4000-8000-000000000001','quota_creator','Synthetic quota creator');
UPDATE student_text_private.activation SET enabled=true WHERE singleton;
INSERT INTO student_text_private.posts(id,creator_id,title,body,category,visibility,status,reviewer_id,reviewed_at,published_at) VALUES
 ('64000000-0000-4000-8000-000000000011','64000000-0000-4000-8000-000000000001','First synthetic post','First synthetic story','stories','students','published','64000000-0000-4000-8000-000000000002',now(),now()),
 ('64000000-0000-4000-8000-000000000012','64000000-0000-4000-8000-000000000001','Second synthetic post','Second synthetic story','stories','students','published','64000000-0000-4000-8000-000000000002',now(),now());
INSERT INTO public.social_creator_post_comments(post_id,author_id,body,creation_key)
 SELECT '64000000-0000-4000-8000-000000000011','64000000-0000-4000-8000-000000000002','Synthetic seeded comment '||n,'quota-comment-seed-'||n FROM generate_series(1,19) n;
SQL
actor_sql="SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claim.sub','64000000-0000-4000-8000-000000000002',true); SELECT set_config('request.jwt.claims','{\"sub\":\"64000000-0000-4000-8000-000000000002\",\"role\":\"authenticated\",\"session_id\":\"64000000-0000-4000-8000-000000000002\"}',true);"
first_name="creator_quota_first_${BASHPID}"
second_name="creator_quota_second_${BASHPID}"
mkfifo "$workspace/first.sql"
PGAPPNAME="$first_name" psql -X -v ON_ERROR_STOP=1 < "$workspace/first.sql" > "$workspace/first.log" 2>&1 &
first_pid=$!
exec 3> "$workspace/first.sql"
printf '%s\n' "BEGIN; $actor_sql SELECT public.social_creator_post_comment_action('create','64000000-0000-4000-8000-000000000011','{\"text\":\"Twentieth synthetic comment\",\"creationKey\":\"quota-comment-concurrent-one\"}');" >&3
ready=false
for attempt in $(seq 1 100); do
 if [ "$(psql -XAtqc "SELECT count(*) FROM pg_stat_activity WHERE application_name='$first_name' AND state='idle in transaction' AND query LIKE '%social_creator_post_comment_action%'")" = 1 ]; then ready=true; break; fi
 kill -0 "$first_pid" 2>/dev/null || break
 sleep 0.05
done
if [ "$ready" != true ]; then cat "$workspace/first.log"; exit 1; fi
PGAPPNAME="$second_name" psql -X -v ON_ERROR_STOP=1 > "$workspace/second.log" 2>&1 <<SQL &
BEGIN;
$actor_sql
DO \$\$ BEGIN
 BEGIN
  PERFORM public.social_creator_post_comment_action('create','64000000-0000-4000-8000-000000000012','{"text":"Twenty-first attempted comment","creationKey":"quota-comment-concurrent-two"}');
  RAISE EXCEPTION 'Quota bypassed across posts';
 EXCEPTION WHEN SQLSTATE 'P0001' THEN
  IF SQLERRM <> 'COMMENT_RATE_LIMIT' THEN RAISE; END IF;
 END;
END \$\$;
COMMIT;
SQL
second_pid=$!
waited=false
for attempt in $(seq 1 100); do
 if [ "$(psql -XAtqc "SELECT count(*) FROM pg_stat_activity WHERE application_name='$second_name' AND wait_event_type='Lock' AND wait_event='advisory'")" = 1 ]; then waited=true; break; fi
 kill -0 "$second_pid" 2>/dev/null || break
 sleep 0.05
done
printf 'COMMIT;\n\\q\n' >&3
exec 3>&-
wait "$first_pid" || { cat "$workspace/first.log"; exit 1; }
first_pid=''
wait "$second_pid" || { cat "$workspace/second.log"; exit 1; }
second_pid=''
test "$waited" = true
test "$(psql -XAtqc "SELECT count(*) FROM public.social_creator_post_comments WHERE author_id='64000000-0000-4000-8000-000000000002'")" = 20
echo 'PASS: actor-wide comment quota serialized different posts; PostgreSQL showed an advisory lock wait; exactly 20 comments remain'
