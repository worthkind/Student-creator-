\set ON_ERROR_STOP on
BEGIN;
INSERT INTO auth.users(id,email_confirmed_at,is_anonymous) VALUES
 ('f2810000-0000-4000-8000-000000000001',now(),false),('f2810000-0000-4000-8000-000000000002',now(),false),('f2810000-0000-4000-8000-000000000003',now(),false);
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE 'f2810000%';
INSERT INTO public.institutions(id,slug,name) VALUES('f2820000-0000-4000-8000-000000000001','message-retry-fixture','Synthetic campus');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) SELECT id,'f2820000-0000-4000-8000-000000000001','Synthetic student',now() FROM auth.users WHERE id::text LIKE 'f2810000%';
-- Established private conversations avoid creating unrelated video fixtures.
INSERT INTO public.social_messages(sender_id,recipient_id,body) VALUES
 ('f2810000-0000-4000-8000-000000000002','f2810000-0000-4000-8000-000000000001','Initial synthetic message'),('f2810000-0000-4000-8000-000000000002','f2810000-0000-4000-8000-000000000003','Initial synthetic message');
CREATE FUNCTION pg_temp.message_actor(who uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM set_config('request.jwt.claim.sub',who::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',who,'role','authenticated','session_id',who)::text,true);
END $$;
SELECT pg_temp.message_actor('f2810000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 BEGIN PERFORM public.social_send_message_once('f2810000-0000-4000-8000-000000000002','Test send','fixture-send-0001'); RAISE EXCEPTION 'Default gate bypass'; EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
END $$;
RESET ROLE;
UPDATE student_social_private.message_idempotency_policy SET enabled=true WHERE singleton;
SET LOCAL ROLE authenticated;
DO $$ DECLARE a jsonb; b jsonb; BEGIN
 a:=public.social_send_message_once('f2810000-0000-4000-8000-000000000002','Test send','fixture-send-0001');
 b:=public.social_send_message_once('f2810000-0000-4000-8000-000000000002','  Test send  ','fixture-send-0001');
 IF a IS DISTINCT FROM b THEN RAISE EXCEPTION 'Retry returned different receipt'; END IF;
 BEGIN PERFORM public.social_send_message_once('f2810000-0000-4000-8000-000000000002','Different message','fixture-send-0001'); RAISE EXCEPTION 'Changed payload accepted'; EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN PERFORM public.social_send_message_once('f2810000-0000-4000-8000-000000000003','Test send','fixture-send-0001'); RAISE EXCEPTION 'Changed recipient accepted'; EXCEPTION WHEN unique_violation THEN NULL; END;
 IF has_table_privilege('authenticated','student_social_private.message_send_receipts','SELECT,INSERT,UPDATE,DELETE') OR has_function_privilege('anon','public.social_send_message_once(uuid,text,text)','EXECUTE') THEN RAISE EXCEPTION 'Receipt access widened'; END IF;
END $$;
SELECT pg_temp.message_actor('f2810000-0000-4000-8000-000000000003');
DO $$ BEGIN
 PERFORM public.social_send_message_once('f2810000-0000-4000-8000-000000000002','Independent send','fixture-send-0001');
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT count(*) FROM student_social_private.message_send_receipts)<>2 OR (SELECT count(*) FROM public.social_messages WHERE body='Test send')<>1 THEN RAISE EXCEPTION 'Duplicate send or global key collision'; END IF;
END $$;
INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES('f2810000-0000-4000-8000-000000000002','f2810000-0000-4000-8000-000000000001');
SELECT pg_temp.message_actor('f2810000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 BEGIN PERFORM public.social_send_message_once('f2810000-0000-4000-8000-000000000002','Blocked new send','fixture-send-0002'); RAISE EXCEPTION 'Block bypass'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DELETE FROM auth.sessions WHERE user_id='f2810000-0000-4000-8000-000000000001';
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 BEGIN PERFORM public.social_send_message_once('f2810000-0000-4000-8000-000000000002','Test send','fixture-send-0001'); RAISE EXCEPTION 'Revoked replay returned message'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
ROLLBACK;
\echo 'PASS: sender-scoped idempotency, payload conflicts, blocks, and revoked replay denial'
