#!/usr/bin/env bash
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
container_name="identity-owner-status-$$"
cleanup() { docker rm -f "$container_name" >/dev/null 2>&1 || true; }
trap cleanup EXIT
docker run --rm -d --name "$container_name" --network none \
 --tmpfs /var/lib/postgresql/data:rw,size=512m \
 -e POSTGRES_PASSWORD=synthetic_only postgres:17-alpine >/dev/null
for attempt in $(seq 1 60); do
 if docker exec "$container_name" pg_isready -U postgres >/dev/null 2>&1; then
  sleep 1
  if docker exec "$container_name" pg_isready -U postgres >/dev/null 2>&1; then break; fi
 fi
 sleep 1
done
docker exec "$container_name" pg_isready -U postgres >/dev/null
for sql_file in \
 db/tests/bootstrap.sql \
 db/migrations/0001_proposed_core.sql \
 db/migrations/0002_creator_comments.sql \
 db/migrations/0003_creator_public_profiles.sql \
 db/migrations/0004_creator_restrictions.sql \
 db/migrations/0005_paid_access_security.sql \
 db/migrations/0006_institution_identity_contract.sql \
 db/migrations/0010_week01_current_session_guard.sql \
 db/migrations/0013_week01_private_identity_api.sql \
 db/migrations/0018_week01_session_aware_rls.sql \
 db/production/0022_private_identity_owner_status.sql \
 db/tests/private_identity_owner_status.sql; do
 docker exec -i "$container_name" psql -q -v ON_ERROR_STOP=1 -U postgres -d postgres < "$repo_root/$sql_file"
done
printf 'Owner identity status SQL passed: current session, cross-account isolation, private projection and bounded results.\n'
