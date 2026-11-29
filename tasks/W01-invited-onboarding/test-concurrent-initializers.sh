#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
container_name="invited-identity-$$"
output_dir="$(mktemp -d)"
cleanup() {
  docker rm -f "$container_name" >/dev/null 2>&1 || true
  rm -rf "$output_dir"
}
trap cleanup EXIT

docker run --rm -d --name "$container_name" --network none \
  --tmpfs /var/lib/postgresql/data:rw,size=512m \
  -e POSTGRES_PASSWORD=synthetic_only -e POSTGRES_DB=invited_identity \
  postgres:17-alpine >/dev/null

for attempt in $(seq 1 60); do
  if docker exec "$container_name" pg_isready -U postgres -d invited_identity >/dev/null 2>&1; then
    sleep 1
    if docker exec "$container_name" pg_isready -U postgres -d invited_identity >/dev/null 2>&1; then
      break
    fi
  fi
  sleep 1
done
docker exec "$container_name" pg_isready -U postgres -d invited_identity >/dev/null

for sql_file in db/tests/bootstrap.sql db/migrations/0001_proposed_core.sql db/migrations/0016_week01_hosted_auth_lifecycle.sql db/production/0021_invited_identity_onboarding.sql db/tests/invited_identity_onboarding.sql; do
  docker exec -i "$container_name" psql -q -v ON_ERROR_STOP=1 -U postgres -d invited_identity < "$repo_root/$sql_file"
done

docker exec -i "$container_name" psql -q -v ON_ERROR_STOP=1 -U postgres -d invited_identity <<'SQL'
INSERT INTO auth.users(id, email_confirmed_at, is_anonymous)
VALUES ('f2310000-0000-4000-8000-000000000001', now(), false);
INSERT INTO public.institutions(id, slug, name)
VALUES ('f2320000-0000-4000-8000-000000000001', 'concurrent-onboarding', 'Synthetic campus');
INSERT INTO public.hosted_pilot_invitation(singleton, recipient_digest, state)
VALUES (true, repeat('d', 64), 'requested');
INSERT INTO public.invited_identity_onboarding_policy(singleton, user_id, recipient_digest, institution_id, request_expires_at, enabled)
VALUES (true, 'f2310000-0000-4000-8000-000000000001', repeat('d', 64),
 'f2320000-0000-4000-8000-000000000001', now() + interval '1 day', true);
CREATE FUNCTION public.delay_invited_profile_insert() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 PERFORM pg_sleep(3);
 RETURN NEW;
END
$$;
CREATE TRIGGER delay_invited_profile_insert AFTER INSERT ON public.student_profiles
FOR EACH ROW EXECUTE FUNCTION public.delay_invited_profile_insert();
SQL

docker exec -i -e PGAPPNAME=invited-first "$container_name" psql -qAt -v ON_ERROR_STOP=1 -U postgres -d invited_identity >"$output_dir/first" <<'SQL' &
SET ROLE service_role;
SELECT public.initialize_invited_identity('f2310000-0000-4000-8000-000000000001', repeat('d', 64));
SQL
first_pid=$!
for attempt in $(seq 1 60); do
  active_first="$(docker exec "$container_name" psql -qAt -U postgres -d invited_identity -c "SELECT count(*) FROM pg_stat_activity WHERE application_name='invited-first' AND state='active'")"
  [[ "$active_first" == 1 ]] && break
  sleep 0.05
done
[[ "${active_first:-0}" == 1 ]]
docker exec -i -e PGAPPNAME=invited-second "$container_name" psql -qAt -v ON_ERROR_STOP=1 -U postgres -d invited_identity >"$output_dir/second" <<'SQL' &
SET ROLE service_role;
SELECT public.initialize_invited_identity('f2310000-0000-4000-8000-000000000001', repeat('d', 64));
SQL
second_pid=$!
observed_lock_wait=0
for attempt in $(seq 1 60); do
  wait_type="$(docker exec "$container_name" psql -qAt -U postgres -d invited_identity -c "SELECT coalesce(wait_event_type,'') FROM pg_stat_activity WHERE application_name='invited-second' AND state='active'")"
  if [[ "$wait_type" == Lock ]]; then
    observed_lock_wait=1
    break
  fi
  sleep 0.05
done
[[ "$observed_lock_wait" == 1 ]]
wait "$first_pid"
wait "$second_pid"

first_result="$(cat "$output_dir/first")"
second_result="$(cat "$output_dir/second")"
if [[ "$first_result" != "$second_result" ]] || [[ "$first_result" != *'"status": "pending"'* ]]; then
  printf 'Concurrent calls returned inconsistent results:\n%s\n%s\n' "$first_result" "$second_result" >&2
  exit 1
fi

request_id="$(printf '%s' "$first_result" | sed -n 's/.*"requestId": "\([^"]*\)".*/\1/p')"
[[ "$request_id" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]
invariant="$(docker exec "$container_name" psql -qAt -v ON_ERROR_STOP=1 -U postgres -d invited_identity -c "SELECT CASE WHEN (SELECT count(*) FROM public.student_profiles WHERE user_id='f2310000-0000-4000-8000-000000000001')=1 AND (SELECT count(*) FROM public.verification_requests WHERE user_id='f2310000-0000-4000-8000-000000000001')=1 AND (SELECT request_id::text FROM public.invited_identity_onboarding_policy WHERE singleton)='${request_id}' THEN 1 ELSE 0 END")"
[[ "$invariant" == 1 ]]

printf 'Both initializers returned request %s; PostgreSQL showed a lock wait; exactly one profile and request exist.\n' "$request_id"
