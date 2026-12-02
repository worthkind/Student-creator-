#!/usr/bin/env bash
# Owned, network-isolated disposable PostgreSQL container only. Never use a hosted URL.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
container_name="creator-text-posts-$$"
out="$(mktemp -d)"
cleanup() { docker rm -f "$container_name" >/dev/null 2>&1 || true; rm -rf "$out"; }
trap cleanup EXIT
# Do not pull an image implicitly or use a remote Docker daemon.
if [[ -n "${DOCKER_HOST:-}" ]] || [[ "$(docker context show)" != default ]]; then
 echo 'Use the local default Docker context for disposable tests.' >&2; exit 1
fi
docker image inspect postgres:17-alpine >/dev/null
docker run --pull=never --rm -d --name "$container_name" --network none \
 --tmpfs /var/lib/postgresql/data:rw,size=512m \
 -e POSTGRES_PASSWORD=synthetic_only -e POSTGRES_DB=creator_text postgres:17-alpine >/dev/null
psql_local() { docker exec -i "$container_name" psql -q -v ON_ERROR_STOP=1 -U postgres -d creator_text "$@"; }
for attempt in $(seq 1 60); do
 if docker exec "$container_name" pg_isready -U postgres -d creator_text >/dev/null 2>&1; then
  sleep 1
  if docker exec "$container_name" pg_isready -U postgres -d creator_text >/dev/null 2>&1; then break; fi
 fi
 sleep 1
done
docker exec "$container_name" pg_isready -U postgres -d creator_text >/dev/null
# Minimal real dependency chain. Full production-order migration tests remain separate.
for sql in db/tests/bootstrap.sql db/migrations/0001_proposed_core.sql \
 db/migrations/0002_creator_comments.sql db/migrations/0003_creator_public_profiles.sql \
 db/migrations/0004_creator_restrictions.sql db/migrations/0005_paid_access_security.sql \
 db/migrations/0006_institution_identity_contract.sql db/migrations/0010_week01_current_session_guard.sql \
 db/migrations/0013_week01_private_identity_api.sql \
 db/migrations/0018_week01_session_aware_rls.sql tasks/W04-social/hosted-messaging.sql \
 tasks/W04-social/hosted-discovery.sql tasks/W07-governance/hosted-governance.sql; do
 psql_local < "$repo_root/$sql"
done
psql_local -1 < "$repo_root/db/production/0022_private_identity_owner_status.sql"
psql_local -1 < "$repo_root/db/production/0023_creator_text_posts.sql"
psql_local < "$repo_root/db/tests/creator_text_posts.sql"
# Versioned evidence and sender-scoped receipts use the same disposable DB.
for sql in tasks/W07-governance/hosted-identity-review.sql tasks/W07-governance/hosted-manual-identity.sql; do
 psql_local < "$repo_root/$sql"
done
psql_local -1 < "$repo_root/db/production/0024_identity_request_resubmission.sql"
psql_local < "$repo_root/db/tests/identity_request_resubmission.sql"
psql_local -1 < "$repo_root/db/production/0025_message_send_idempotency.sql"
psql_local < "$repo_root/db/tests/message_send_idempotency.sql"
psql_local -1 < "$repo_root/db/production/0026_creator_broadcasts.sql"
psql_local < "$repo_root/db/tests/creator_broadcasts.sql"
psql_local <<'SQL'
UPDATE student_text_private.activation SET enabled=true WHERE singleton;
INSERT INTO auth.users(id,email_confirmed_at,is_anonymous) VALUES ('f2610000-0000-4000-8000-000000000001',now(),false);
INSERT INTO auth.sessions(id,user_id) VALUES ('f2610000-0000-4000-8000-000000000001','f2610000-0000-4000-8000-000000000001');
INSERT INTO public.institutions(id,slug,name) VALUES ('f2620000-0000-4000-8000-000000000001','text-concurrent-fixture','Synthetic campus');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) VALUES ('f2610000-0000-4000-8000-000000000001','f2620000-0000-4000-8000-000000000001','Synthetic creator',now());
INSERT INTO public.creator_public_profiles(user_id,handle,display_name) VALUES ('f2610000-0000-4000-8000-000000000001','concurrent_fixture','Synthetic creator');
CREATE FUNCTION student_text_private.delay_test_insert() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_sleep(3); RETURN NEW; END $$;
CREATE TRIGGER delay_test_insert AFTER INSERT ON student_text_private.posts FOR EACH ROW EXECUTE FUNCTION student_text_private.delay_test_insert();
SQL
cat > "$out/request.sql" <<'SQL'
SET ROLE authenticated;
SET request.jwt.claim.sub='f2610000-0000-4000-8000-000000000001';
SET request.jwt.claims='{"sub":"f2610000-0000-4000-8000-000000000001","role":"authenticated","session_id":"f2610000-0000-4000-8000-000000000001"}';
SELECT public.creator_text_post_command('{"action":"create","key":"text-concurrent-001","title":"Synthetic art","body":"Synthetic text","category":"projects","visibility":"students","rightsAttested":true}');
SQL
docker exec -i -e PGAPPNAME=text-first "$container_name" psql -qAt -v ON_ERROR_STOP=1 -U postgres -d creator_text < "$out/request.sql" > "$out/first" &
first=$!
active=0
for attempt in $(seq 1 60); do
 active="$(psql_local -At -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='text-first' AND state='active'")"
 [[ "$active" == 1 ]] && break
 sleep 0.05
done
[[ "$active" == 1 ]]
docker exec -i -e PGAPPNAME=text-second "$container_name" psql -qAt -v ON_ERROR_STOP=1 -U postgres -d creator_text < "$out/request.sql" > "$out/second" &
second=$!
observed=0
for attempt in $(seq 1 60); do
 wait_type="$(psql_local -At -c "SELECT coalesce(wait_event_type,'') FROM pg_stat_activity WHERE application_name='text-second' AND state='active'")"
 if [[ "$wait_type" == Lock ]]; then observed=1; break; fi
 sleep 0.05
done
wait "$first"; wait "$second"
[[ "$observed" == 1 ]]
cmp "$out/first" "$out/second"
[[ "$(psql_local -At -c "SELECT count(*) FROM student_text_private.posts")" == 1 ]]
[[ "$(psql_local -At -c "SELECT count(*) FROM student_text_private.mutations")" == 1 ]]
printf 'PASS: two concurrent creator requests returned the same draft and one mutation; lock wait observed.\n'
