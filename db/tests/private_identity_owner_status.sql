BEGIN;
INSERT INTO auth.users(id,email_confirmed_at,is_anonymous) VALUES
 ('f2410000-0000-4000-8000-000000000001',now(),false),
 ('f2410000-0000-4000-8000-000000000002',now(),false);
INSERT INTO auth.sessions(id,user_id) VALUES
 ('f2420000-0000-4000-8000-000000000001','f2410000-0000-4000-8000-000000000001'),
 ('f2420000-0000-4000-8000-000000000002','f2410000-0000-4000-8000-000000000002');
INSERT INTO public.institutions(id,slug,name) VALUES ('f2430000-0000-4000-8000-000000000001','owner-status-test','Synthetic campus');
INSERT INTO public.verification_requests(id,user_id,institution_id,method,expires_at) VALUES
 ('f2440000-0000-4000-8000-000000000001','f2410000-0000-4000-8000-000000000001','f2430000-0000-4000-8000-000000000001','manual_id',now()+interval '1 day'),
 ('f2440000-0000-4000-8000-000000000002','f2410000-0000-4000-8000-000000000002','f2430000-0000-4000-8000-000000000001','manual_id',now()+interval '1 day');
INSERT INTO public.private_identity_uploads(id,request_id,owner_id,object_key,mime_type,bytes,digest,state) VALUES
 ('f2450000-0000-4000-8000-000000000001','f2440000-0000-4000-8000-000000000001','f2410000-0000-4000-8000-000000000001','private/f2410000-0000-4000-8000-000000000001/f2440000-0000-4000-8000-000000000001/f2450000-0000-4000-8000-000000000001.pdf','application/pdf',8,repeat('a',64),'quarantined');
DO $$ BEGIN
 IF has_function_privilege('anon','public.my_private_identity_status()','EXECUTE')
 OR has_function_privilege('service_role','public.my_private_identity_status()','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.my_private_identity_status()','EXECUTE')
 OR has_table_privilege('authenticated','public.private_identity_uploads','SELECT,INSERT,UPDATE,DELETE')
 OR to_regprocedure('public.my_private_identity_status(uuid)') IS NOT NULL THEN
  RAISE EXCEPTION 'Owner status privilege boundary changed';
 END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','f2410000-0000-4000-8000-000000000001',true);
SELECT set_config('request.jwt.claims','{"role":"authenticated","session_id":"f2420000-0000-4000-8000-000000000001"}',true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE result jsonb; BEGIN
 SELECT jsonb_agg(to_jsonb(status)) INTO result FROM public.my_private_identity_status() status;
 IF result<>jsonb_build_array(jsonb_build_object('request_id','f2440000-0000-4000-8000-000000000001','evidence_state','quarantined')) THEN
  RAISE EXCEPTION 'Owner status exposed foreign rows or private metadata: %',result;
 END IF;
END $$;
RESET ROLE;
DO $$ DECLARE verdict text; result text; BEGIN
 FOREACH verdict IN ARRAY ARRAY['reserved','clean','malicious','inconclusive'] LOOP
  UPDATE public.private_identity_uploads SET state=verdict WHERE id='f2450000-0000-4000-8000-000000000001';
  SELECT evidence_state INTO result FROM public.my_private_identity_status();
  IF result IS DISTINCT FROM verdict THEN RAISE EXCEPTION 'Persisted scan status mismatch'; END IF;
 END LOOP;
END $$;
SELECT set_config('request.jwt.claim.sub','f2410000-0000-4000-8000-000000000002',true);
SELECT set_config('request.jwt.claims','{"role":"authenticated","session_id":"f2420000-0000-4000-8000-000000000002"}',true);
INSERT INTO public.private_identity_uploads(id,request_id,owner_id,object_key,mime_type,bytes,digest,state) VALUES
 ('f2450000-0000-4000-8000-000000000002','f2440000-0000-4000-8000-000000000002','f2410000-0000-4000-8000-000000000001','private/f2410000-0000-4000-8000-000000000001/f2440000-0000-4000-8000-000000000002/f2450000-0000-4000-8000-000000000002.pdf','application/pdf',8,repeat('b',64),'clean');
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 IF (SELECT count(*) FROM public.my_private_identity_status())<>1
 OR NOT EXISTS(SELECT 1 FROM public.my_private_identity_status() WHERE request_id='f2440000-0000-4000-8000-000000000002' AND evidence_state IS NULL) THEN
  RAISE EXCEPTION 'Second account inherited first account evidence';
 END IF;
END $$;
RESET ROLE;
CREATE FUNCTION pg_temp.expect_owner_status_denied() RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 PERFORM public.my_private_identity_status();
 RAISE EXCEPTION 'Stale or foreign session read private identity status';
EXCEPTION WHEN insufficient_privilege THEN NULL;
END $$;
SELECT set_config('request.jwt.claims','{"role":"authenticated","session_id":"f2420000-0000-4000-8000-000000000001"}',true);
SET LOCAL ROLE authenticated;
SELECT pg_temp.expect_owner_status_denied();
RESET ROLE;
SELECT set_config('request.jwt.claims','{"role":"authenticated","session_id":"invalid"}',true);
SET LOCAL ROLE authenticated;
SELECT pg_temp.expect_owner_status_denied();
RESET ROLE;
SELECT set_config('request.jwt.claims','{"role":"anon","session_id":"f2420000-0000-4000-8000-000000000002"}',true);
SET LOCAL ROLE authenticated;
SELECT pg_temp.expect_owner_status_denied();
RESET ROLE;
SELECT set_config('request.jwt.claims','{"role":"authenticated","session_id":"f2420000-0000-4000-8000-000000000002"}',true);
DELETE FROM auth.sessions WHERE id='f2420000-0000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
SELECT pg_temp.expect_owner_status_denied();
RESET ROLE;
SELECT set_config('request.jwt.claim.sub','f2410000-0000-4000-8000-000000000001',true);
SELECT set_config('request.jwt.claims','{"role":"authenticated","session_id":"f2420000-0000-4000-8000-000000000001"}',true);
INSERT INTO public.verification_requests(id,user_id,institution_id,method,expires_at)
SELECT ('f2460000-0000-4000-8000-'||lpad(series::text,12,'0'))::uuid,'f2410000-0000-4000-8000-000000000001','f2430000-0000-4000-8000-000000000001','manual_id',now()+interval '1 day'
FROM generate_series(1,25) series;
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 IF (SELECT count(*) FROM public.my_private_identity_status())<>20 THEN RAISE EXCEPTION 'Owner status is not bounded'; END IF;
 IF EXISTS(SELECT 1 FROM public.my_private_identity_status() WHERE request_id='f2440000-0000-4000-8000-000000000001') THEN
  RAISE EXCEPTION 'Stable newest-first limit was not enforced';
 END IF;
END $$;
RESET ROLE;
ROLLBACK;
