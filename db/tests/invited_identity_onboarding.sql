BEGIN;
INSERT INTO auth.users(id, email_confirmed_at, is_anonymous) VALUES
 ('f2210000-0000-4000-8000-000000000001', now(), false),
 ('f2210000-0000-4000-8000-000000000002', now(), false),
 ('f2210000-0000-4000-8000-000000000003', now(), false),
 ('f2210000-0000-4000-8000-000000000004', now(), false),
 ('f2210000-0000-4000-8000-000000000005', now(), false),
 ('f2210000-0000-4000-8000-000000000006', now(), false),
 ('f2210000-0000-4000-8000-000000000007', now(), false),
 ('f2210000-0000-4000-8000-000000000008', now(), false),
 ('f2210000-0000-4000-8000-000000000009', now(), false),
 ('f2210000-0000-4000-8000-00000000000a', now(), false),
 ('f2210000-0000-4000-8000-00000000000b', now(), false),
 ('f2210000-0000-4000-8000-00000000000c', now(), false),
 ('f2210000-0000-4000-8000-00000000000d', now(), false),
 ('f2210000-0000-4000-8000-00000000000e', now(), false),
 ('f2210000-0000-4000-8000-00000000000f', now(), false);
INSERT INTO public.institutions(id, slug, name) VALUES
 ('f2220000-0000-4000-8000-000000000001', 'invited-onboarding-test', 'Synthetic campus'),
 ('f2220000-0000-4000-8000-000000000002', 'invited-onboarding-inactive', 'Inactive campus');
UPDATE public.institutions SET active = false WHERE id = 'f2220000-0000-4000-8000-000000000002';
INSERT INTO public.hosted_pilot_invitation(singleton, recipient_digest, state)
VALUES (true, repeat('a', 64), 'requested');
INSERT INTO public.invited_identity_onboarding_policy(singleton, user_id, recipient_digest, institution_id, request_expires_at)
VALUES (true, 'f2210000-0000-4000-8000-000000000001', repeat('a', 64), 'f2220000-0000-4000-8000-000000000001', now() + interval '2 days');

DO $$ BEGIN
 IF has_table_privilege('service_role', 'public.invited_identity_onboarding_policy', 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
 OR has_table_privilege('authenticated', 'public.invited_identity_onboarding_policy', 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
 OR has_table_privilege('anon', 'public.invited_identity_onboarding_policy', 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
 OR NOT has_table_privilege('postgres', 'public.invited_identity_onboarding_policy', 'UPDATE')
 OR EXISTS (
  SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
  WHERE p.oid = 'public.initialize_invited_identity(uuid,text)'::regprocedure AND a.grantee = 0 AND a.privilege_type = 'EXECUTE'
 )
 OR has_function_privilege('anon', 'public.initialize_invited_identity(uuid,text)', 'EXECUTE')
 OR has_function_privilege('authenticated', 'public.initialize_invited_identity(uuid,text)', 'EXECUTE')
 OR NOT has_function_privilege('service_role', 'public.initialize_invited_identity(uuid,text)', 'EXECUTE') THEN
  RAISE EXCEPTION 'Invited identity privileges are unsafe';
 END IF;
END $$;

DO $$ BEGIN
 BEGIN
  UPDATE public.invited_identity_onboarding_policy SET request_expires_at='infinity';
  RAISE EXCEPTION 'Infinite onboarding expiry accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 BEGIN
  UPDATE public.invited_identity_onboarding_policy SET request_expires_at='-infinity';
  RAISE EXCEPTION 'Negative infinite onboarding expiry accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
END $$;

CREATE FUNCTION pg_temp.expect_invited_identity_rejected(_actor uuid, _digest text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
 PERFORM public.initialize_invited_identity(_actor, _digest);
 RAISE EXCEPTION 'Expected invited identity rejection';
EXCEPTION WHEN insufficient_privilege THEN
 NULL;
END
$$;
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000001', repeat('a', 64));
RESET ROLE;
UPDATE public.invited_identity_onboarding_policy SET enabled = true;
INSERT INTO public.institutions(id, slug, name) VALUES ('f2220000-0000-4000-8000-000000000003', 'invited-onboarding-other', 'Other campus');
INSERT INTO public.student_profiles(user_id, institution_id, display_name) VALUES
 ('f2210000-0000-4000-8000-000000000002', 'f2220000-0000-4000-8000-000000000001', 'Existing');
INSERT INTO public.verification_requests(user_id, institution_id, method, expires_at) VALUES
 ('f2210000-0000-4000-8000-000000000003', 'f2220000-0000-4000-8000-000000000001', 'manual_id', now() + interval '1 day');
INSERT INTO public.platform_staff(user_id, role) VALUES ('f2210000-0000-4000-8000-000000000004', 'moderator');
UPDATE auth.users SET is_anonymous = true WHERE id = 'f2210000-0000-4000-8000-000000000005';
UPDATE auth.users SET email_confirmed_at = NULL WHERE id = 'f2210000-0000-4000-8000-000000000006';
UPDATE auth.users SET deleted_at = now() WHERE id = 'f2210000-0000-4000-8000-000000000007';
UPDATE auth.users SET banned_until = now() + interval '1 day' WHERE id = 'f2210000-0000-4000-8000-000000000008';
UPDATE public.hosted_pilot_invitation SET recipient_digest = repeat('c', 64);
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000001', repeat('a', 64));
RESET ROLE;
UPDATE public.hosted_pilot_invitation SET recipient_digest = repeat('a', 64);

SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000009', repeat('a', 64));
UPDATE public.invited_identity_onboarding_policy SET user_id='f2210000-0000-4000-8000-000000000002';
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000002', repeat('a', 64));
RESET ROLE;
UPDATE public.invited_identity_onboarding_policy SET user_id='f2210000-0000-4000-8000-000000000003';
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000003', repeat('a', 64));
RESET ROLE;
UPDATE public.invited_identity_onboarding_policy SET user_id='f2210000-0000-4000-8000-000000000004';
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000004', repeat('a', 64));
RESET ROLE;
UPDATE public.invited_identity_onboarding_policy SET user_id='f2210000-0000-4000-8000-000000000005';
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000005', repeat('a', 64));
RESET ROLE;
UPDATE public.invited_identity_onboarding_policy SET user_id='f2210000-0000-4000-8000-000000000006';
UPDATE auth.users SET is_anonymous=NULL WHERE id='f2210000-0000-4000-8000-000000000006';
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000006', repeat('a', 64));
RESET ROLE;
UPDATE auth.users SET email_confirmed_at=now() WHERE id='f2210000-0000-4000-8000-000000000006';
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000006', repeat('a', 64));
RESET ROLE;
UPDATE public.invited_identity_onboarding_policy SET user_id='f2210000-0000-4000-8000-000000000007';
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000007', repeat('a', 64));
RESET ROLE;
UPDATE public.invited_identity_onboarding_policy SET user_id='f2210000-0000-4000-8000-000000000008';
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000008', repeat('a', 64));
RESET ROLE;
UPDATE public.invited_identity_onboarding_policy SET user_id='f2210000-0000-4000-8000-000000000001';
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000001', repeat('b', 64));
RESET ROLE;

UPDATE public.hosted_pilot_invitation SET state = 'claimed';
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000001', repeat('a', 64));
RESET ROLE;
UPDATE public.hosted_pilot_invitation SET state = 'requested';
UPDATE public.invited_identity_onboarding_policy SET institution_id = 'f2220000-0000-4000-8000-000000000002';
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-000000000001', repeat('a', 64));
RESET ROLE;
UPDATE public.invited_identity_onboarding_policy SET institution_id = 'f2220000-0000-4000-8000-000000000001';

SELECT set_config('test.invited_identity_expiry', request_expires_at::text, true)
FROM public.invited_identity_onboarding_policy WHERE singleton = true;
SET LOCAL ROLE service_role;
SELECT set_config('test.invited_identity_result', public.initialize_invited_identity('f2210000-0000-4000-8000-000000000001', repeat('a', 64))::text, true);
RESET ROLE;
DO $$ DECLARE result jsonb; request_id uuid; configured_expiry timestamptz;
BEGIN
 result := current_setting('test.invited_identity_result')::jsonb;
 configured_expiry := current_setting('test.invited_identity_expiry')::timestamptz;
 request_id := (result->>'requestId')::uuid;
 IF result->>'status' <> 'pending' OR (result->>'expiresAt')::timestamptz <> configured_expiry
 OR NOT EXISTS (SELECT 1 FROM public.student_profiles WHERE user_id='f2210000-0000-4000-8000-000000000001'
  AND institution_id='f2220000-0000-4000-8000-000000000001' AND display_name='Student' AND verified_at IS NULL AND suspended=false)
 OR NOT EXISTS (SELECT 1 FROM public.verification_requests WHERE id=request_id AND method='manual_id' AND status='pending'
  AND expires_at=configured_expiry) THEN RAISE EXCEPTION 'Invited identity initialization mismatch'; END IF;
END $$;

UPDATE public.verification_requests SET expires_at=now()-interval '1 second'
WHERE user_id='f2210000-0000-4000-8000-000000000001';
UPDATE public.invited_identity_onboarding_policy SET request_expires_at=(SELECT expires_at FROM public.verification_requests
 WHERE user_id='f2210000-0000-4000-8000-000000000001') WHERE singleton=true;
SET LOCAL ROLE service_role;
SELECT set_config('test.invited_identity_result', public.initialize_invited_identity('f2210000-0000-4000-8000-000000000001', repeat('a', 64))::text, true);
RESET ROLE;
DO $$ BEGIN
 IF current_setting('test.invited_identity_result')::jsonb->>'status' <> 'pending' THEN
  RAISE EXCEPTION 'Expired request retry changed current status';
 END IF;
END $$;

UPDATE public.verification_requests SET expires_at=current_setting('test.invited_identity_expiry')::timestamptz
WHERE user_id='f2210000-0000-4000-8000-000000000001';
UPDATE public.invited_identity_onboarding_policy SET request_expires_at=current_setting('test.invited_identity_expiry')::timestamptz
WHERE singleton=true;
UPDATE public.verification_requests SET status='approved' WHERE user_id='f2210000-0000-4000-8000-000000000001';
SET LOCAL ROLE service_role;
SELECT set_config('test.invited_identity_result', public.initialize_invited_identity('f2210000-0000-4000-8000-000000000001', repeat('a', 64))::text, true);
RESET ROLE;
DO $$ BEGIN IF current_setting('test.invited_identity_result')::jsonb->>'status' <> 'approved' THEN RAISE EXCEPTION 'Approved status changed'; END IF; END $$;
DO $$ BEGIN
 IF (SELECT verified_at FROM public.student_profiles WHERE user_id='f2210000-0000-4000-8000-000000000001') IS NOT NULL THEN
  RAISE EXCEPTION 'Onboarding initializer granted verification';
 END IF;
END $$;
UPDATE public.verification_requests SET status='rejected' WHERE user_id='f2210000-0000-4000-8000-000000000001';
SET LOCAL ROLE service_role;
SELECT set_config('test.invited_identity_result', public.initialize_invited_identity('f2210000-0000-4000-8000-000000000001', repeat('a', 64))::text, true);
RESET ROLE;
DO $$ BEGIN IF current_setting('test.invited_identity_result')::jsonb->>'status' <> 'rejected' THEN RAISE EXCEPTION 'Rejected status changed'; END IF; END $$;
UPDATE public.verification_requests SET status='revoked' WHERE user_id='f2210000-0000-4000-8000-000000000001';
SET LOCAL ROLE service_role;
SELECT set_config('test.invited_identity_result', public.initialize_invited_identity('f2210000-0000-4000-8000-000000000001', repeat('a', 64))::text, true);
RESET ROLE;
DO $$ BEGIN IF current_setting('test.invited_identity_result')::jsonb->>'status' <> 'revoked' THEN RAISE EXCEPTION 'Revoked status changed'; END IF; END $$;

UPDATE public.invited_identity_onboarding_policy SET user_id='f2210000-0000-4000-8000-00000000000a', request_id=NULL,
 request_expires_at=now()-interval '1 second' WHERE singleton=true;
SET LOCAL ROLE service_role;
SELECT pg_temp.expect_invited_identity_rejected('f2210000-0000-4000-8000-00000000000a', repeat('a', 64));
RESET ROLE;

UPDATE public.invited_identity_onboarding_policy SET user_id='f2210000-0000-4000-8000-000000000001',
 request_id=(SELECT id FROM public.verification_requests WHERE user_id='f2210000-0000-4000-8000-000000000001'),
 request_expires_at=(SELECT expires_at FROM public.verification_requests WHERE user_id='f2210000-0000-4000-8000-000000000001');
UPDATE public.student_profiles SET institution_id='f2220000-0000-4000-8000-000000000003'
WHERE user_id='f2210000-0000-4000-8000-000000000001';
SET LOCAL ROLE service_role;
DO $$ BEGIN
 PERFORM public.initialize_invited_identity('f2210000-0000-4000-8000-000000000001', repeat('a', 64));
 RAISE EXCEPTION 'Expected profile institution corruption rejection';
EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL;
END $$;
RESET ROLE;
UPDATE public.student_profiles SET institution_id='f2220000-0000-4000-8000-000000000001', suspended=true
WHERE user_id='f2210000-0000-4000-8000-000000000001';
SET LOCAL ROLE service_role;
DO $$ BEGIN
 PERFORM public.initialize_invited_identity('f2210000-0000-4000-8000-000000000001', repeat('a', 64));
 RAISE EXCEPTION 'Expected suspended profile rejection';
EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL;
END $$;
RESET ROLE;
UPDATE public.student_profiles SET suspended=false WHERE user_id='f2210000-0000-4000-8000-000000000001';
UPDATE public.verification_requests SET institution_id='f2220000-0000-4000-8000-000000000003'
WHERE user_id='f2210000-0000-4000-8000-000000000001';
SET LOCAL ROLE service_role;
DO $$ BEGIN
 PERFORM public.initialize_invited_identity('f2210000-0000-4000-8000-000000000001', repeat('a', 64));
 RAISE EXCEPTION 'Expected corrupt pointer rejection';
EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL;
END $$;
RESET ROLE;
ROLLBACK;
