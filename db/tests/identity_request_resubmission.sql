\set ON_ERROR_STOP on
BEGIN;
INSERT INTO auth.users(id,email_confirmed_at,is_anonymous) VALUES
 ('f2710000-0000-4000-8000-000000000001',now(),false),('f2710000-0000-4000-8000-000000000002',now(),false),('f2710000-0000-4000-8000-000000000003',now(),false);
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE 'f2710000%';
INSERT INTO public.institutions(id,slug,name) VALUES('f2720000-0000-4000-8000-000000000001','resubmission-fixture','Synthetic campus');
INSERT INTO public.student_profiles(user_id,institution_id,display_name) VALUES
 ('f2710000-0000-4000-8000-000000000001','f2720000-0000-4000-8000-000000000001','Synthetic owner'),('f2710000-0000-4000-8000-000000000003','f2720000-0000-4000-8000-000000000001','Other synthetic owner');
INSERT INTO public.platform_staff(user_id,role) VALUES('f2710000-0000-4000-8000-000000000002','moderator');
INSERT INTO public.governance_staff_role_grants(user_id,role) VALUES('f2710000-0000-4000-8000-000000000002','verification_reviewer');
INSERT INTO public.verification_requests(id,user_id,institution_id,method,expires_at) VALUES
 ('f2730000-0000-4000-8000-000000000001','f2710000-0000-4000-8000-000000000001','f2720000-0000-4000-8000-000000000001','manual_id',now()+interval '1 day'),
 ('f2730000-0000-4000-8000-000000000002','f2710000-0000-4000-8000-000000000003','f2720000-0000-4000-8000-000000000001','manual_id',now()+interval '1 day');
INSERT INTO public.private_identity_uploads(id,request_id,owner_id,object_key,mime_type,bytes,digest,state) VALUES
 ('f2740000-0000-4000-8000-000000000001','f2730000-0000-4000-8000-000000000001','f2710000-0000-4000-8000-000000000001','private/f2710000-0000-4000-8000-000000000001/f2730000-0000-4000-8000-000000000001/f2740000-0000-4000-8000-000000000001.pdf','application/pdf',20,repeat('a',64),'malicious');
CREATE FUNCTION pg_temp.as_actor(who uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM set_config('request.jwt.claim.sub',who::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',who,'role','authenticated','session_id',who)::text,true);
END $$;
SELECT pg_temp.as_actor('f2710000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 BEGIN PERFORM public.replace_identity_request('f2730000-0000-4000-8000-000000000001'); RAISE EXCEPTION 'Default activation bypass'; EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
END $$;
RESET ROLE;
UPDATE student_creators_private.identity_resubmission_policy SET enabled=true,valid_days=7 WHERE singleton;
SET LOCAL ROLE authenticated;
DO $$ DECLARE result jsonb; again jsonb; BEGIN
 BEGIN PERFORM public.replace_identity_request('f2730000-0000-4000-8000-000000000002'); RAISE EXCEPTION 'Foreign replacement accepted'; EXCEPTION WHEN no_data_found THEN NULL; END;
 result:=public.replace_identity_request('f2730000-0000-4000-8000-000000000001');
 again:=public.replace_identity_request('f2730000-0000-4000-8000-000000000001');
 IF result->>'status'<>'pending' OR result->>'requestId' IS DISTINCT FROM again->>'requestId' OR again->>'replayed'<>'true' THEN RAISE EXCEPTION 'Replacement replay failed'; END IF;
 PERFORM set_config('test.replacement',result->>'requestId',true);
 IF public.identity_version_access() THEN RAISE EXCEPTION 'Owner gained reviewer role'; END IF;
 BEGIN PERFORM public.identity_version_queue(); RAISE EXCEPTION 'Owner reviewed queue'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT status FROM public.verification_requests WHERE id='f2730000-0000-4000-8000-000000000001')<>'revoked' OR (SELECT state FROM public.private_identity_uploads WHERE id='f2740000-0000-4000-8000-000000000001')<>'malicious' OR public.affiliation_eligible('f2710000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Replacement mutated history or granted eligibility'; END IF;
 IF (SELECT count(*) FROM student_creators_private.identity_request_replacements)<>1 THEN RAISE EXCEPTION 'Duplicate replacement'; END IF;
 IF has_table_privilege('authenticated','student_creators_private.identity_request_replacements','SELECT,INSERT,UPDATE,DELETE') OR has_function_privilege('anon','public.replace_identity_request(uuid)','EXECUTE') THEN RAISE EXCEPTION 'Replacement exposed raw storage'; END IF;
END $$;
INSERT INTO public.private_identity_uploads(id,request_id,owner_id,object_key,mime_type,bytes,digest,state)
 VALUES('f2740000-0000-4000-8000-000000000002',current_setting('test.replacement')::uuid,'f2710000-0000-4000-8000-000000000001','private/f2710000-0000-4000-8000-000000000001/'||current_setting('test.replacement')||'/f2740000-0000-4000-8000-000000000002.pdf','application/pdf',20,repeat('b',64),'clean');
UPDATE public.verification_requests SET private_evidence_path='private/f2710000-0000-4000-8000-000000000001/'||current_setting('test.replacement')||'/f2740000-0000-4000-8000-000000000002.pdf' WHERE id=current_setting('test.replacement')::uuid;
SELECT pg_temp.as_actor('f2710000-0000-4000-8000-000000000002');
SET LOCAL ROLE authenticated;
DO $$ DECLARE v uuid:=current_setting('test.replacement')::uuid; BEGIN
 IF NOT public.identity_version_access() OR jsonb_array_length(public.identity_version_queue())<>1 THEN RAISE EXCEPTION 'Scoped queue unavailable'; END IF;
 IF public.identity_version_queue()->0->>'requestId'<>v::text OR public.identity_version_queue()->0 ? 'objectKey' THEN RAISE EXCEPTION 'Wrong version or private object metadata'; END IF;
 BEGIN PERFORM public.review_identity_version('f2730000-0000-4000-8000-000000000001','f2740000-0000-4000-8000-000000000001','reject','Synthetic stale reviewer attempt',NULL); RAISE EXCEPTION 'Stale reviewer action accepted'; EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN PERFORM public.review_identity_version(v,'f2740000-0000-4000-8000-000000000001','approve','Synthetic wrong evidence version',7); RAISE EXCEPTION 'Wrong upload accepted'; EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN PERFORM public.review_identity_version(v,'f2740000-0000-4000-8000-000000000002','approve','Synthetic policy remains disabled',7); RAISE EXCEPTION 'Approval policy bypass'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
UPDATE public.manual_verification_policy SET enabled=true,policy_version='fixture-v1',max_valid_days=30,approved_at=now() WHERE singleton;
SET LOCAL ROLE authenticated;
DO $$ DECLARE r jsonb; BEGIN
 r:=public.review_identity_version(current_setting('test.replacement')::uuid,'f2740000-0000-4000-8000-000000000002','approve','Synthetic independent evidence decision',7);
 IF r->>'status'<>'approved' THEN RAISE EXCEPTION 'Independent approval failed'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT public.affiliation_eligible('f2710000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Approved current version did not grant eligibility'; END IF;
END $$;
DELETE FROM public.governance_staff_role_grants WHERE user_id='f2710000-0000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 IF public.identity_version_access() THEN RAISE EXCEPTION 'Revoked capability accepted'; END IF;
 BEGIN PERFORM public.identity_version_queue(); RAISE EXCEPTION 'Revoked reviewer read queue'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
ROLLBACK;
\echo 'PASS: immutable replacement, owner isolation, replay, current evidence binding and independent approval'
