\set ON_ERROR_STOP on
BEGIN;
-- All IDs and content below are synthetic. Roll back the whole contract.
INSERT INTO auth.users(id,email_confirmed_at,is_anonymous) VALUES
 ('f2510000-0000-4000-8000-000000000001',now(),false),('f2510000-0000-4000-8000-000000000002',now(),false),
 ('f2510000-0000-4000-8000-000000000003',now(),false),('f2510000-0000-4000-8000-000000000004',now(),false);
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE 'f2510000-0000-4000-8000-00000000000%';
INSERT INTO public.institutions(id,slug,name) VALUES('f2520000-0000-4000-8000-000000000001','text-post-fixture','Synthetic campus');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) VALUES
 ('f2510000-0000-4000-8000-000000000001','f2520000-0000-4000-8000-000000000001','Creator fixture',now()),
 ('f2510000-0000-4000-8000-000000000002','f2520000-0000-4000-8000-000000000001','Viewer fixture',now()),
 ('f2510000-0000-4000-8000-000000000003','f2520000-0000-4000-8000-000000000001','Unverified fixture',NULL);
INSERT INTO public.creator_public_profiles(user_id,handle,display_name) VALUES
 ('f2510000-0000-4000-8000-000000000001','text_creator_fixture','Creator fixture'),
 ('f2510000-0000-4000-8000-000000000002','text_viewer_fixture','Viewer fixture'),
 ('f2510000-0000-4000-8000-000000000003','text_pending_fixture','Pending fixture');
-- Deliberate dual-role fixture to prove that a staff creator cannot self-approve.
INSERT INTO public.platform_staff(user_id,role,active) VALUES
 ('f2510000-0000-4000-8000-000000000001','moderator',true),('f2510000-0000-4000-8000-000000000004','moderator',true);
INSERT INTO public.governance_staff_role_grants(user_id,role) VALUES
 ('f2510000-0000-4000-8000-000000000001','content_moderator'),('f2510000-0000-4000-8000-000000000004','content_moderator');
CREATE FUNCTION pg_temp.actor(_id uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM set_config('request.jwt.claim.sub',coalesce(_id::text,''),true);
 PERFORM set_config('request.jwt.claims',CASE WHEN _id IS NULL THEN '{"role":"anon"}' ELSE jsonb_build_object('sub',_id,'role','authenticated','session_id',_id)::text END,true);
END $$;
CREATE FUNCTION pg_temp.expect_denied(_input jsonb,_code text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM public.creator_text_post_command(_input);
 RAISE EXCEPTION 'unexpected success for action %',_input->>'action';
EXCEPTION WHEN OTHERS THEN IF SQLSTATE<>_code THEN RAISE; END IF;
END $$;
CREATE FUNCTION pg_temp.creation(_key text,_visibility text) RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('action','create','key',_key,'title','Synthetic campus art','body','Synthetic original text','category','projects','visibility',_visibility,'rightsAttested',true);
$$;
CREATE FUNCTION pg_temp.target(_action text,_key text,_version integer,_id text DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('action',_action,'key',_key,'id',coalesce(_id,current_setting('test.text_post_id')),'version',_version)
  || CASE WHEN _action IN ('approve','reject','remove') THEN jsonb_build_object('reason','Synthetic decision reason') ELSE '{}'::jsonb END;
$$;
SET LOCAL ROLE anon;
SELECT pg_temp.actor(NULL);
SELECT pg_temp.expect_denied('{"action":"discover"}','55000');
RESET ROLE;
UPDATE student_text_private.activation SET enabled=true WHERE singleton;
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000003');
SELECT pg_temp.expect_denied(pg_temp.creation('text-create-key-001','students'),'42501');
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000001');
DO $$ DECLARE created jsonb; again jsonb; BEGIN
 created:=public.creator_text_post_command(pg_temp.creation('text-create-key-001','public'));
 again:=public.creator_text_post_command(pg_temp.creation('text-create-key-001','public'));
 IF created IS DISTINCT FROM again OR created->>'status'<>'draft' THEN RAISE EXCEPTION 'creation replay mismatch'; END IF;
 PERFORM set_config('test.text_post_id',created->>'id',true);
 IF jsonb_array_length(public.creator_text_post_command('{"action":"own"}'))<>1 THEN RAISE EXCEPTION 'own draft missing or duplicated'; END IF;
 IF has_table_privilege(current_user,'student_text_private.posts','SELECT,INSERT,UPDATE,DELETE') OR has_table_privilege(current_user,'student_text_private.activation','UPDATE') THEN RAISE EXCEPTION 'private table privileges leaked'; END IF;
END $$;
SELECT pg_temp.expect_denied(pg_temp.creation('text-create-key-001','students'),'23505');
SELECT pg_temp.expect_denied(pg_temp.creation('text-create-key-002','students')||'{"creatorId":"f2510000-0000-4000-8000-000000000002"}','22023');
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000002');
DO $$ BEGIN
 IF jsonb_array_length(public.creator_text_post_command('{"action":"own"}'))<>0 OR jsonb_array_length(public.creator_text_post_command('{"action":"discover","q":"Synthetic campus art"}'))<>0 THEN RAISE EXCEPTION 'foreign draft exposed'; END IF;
END $$;
SELECT pg_temp.expect_denied(pg_temp.target('submit','text-foreign-sub-01',1),'P0002');
SELECT pg_temp.expect_denied(pg_temp.target('approve','text-foreign-app-01',1),'42501');
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000001');
DO $$ DECLARE edit jsonb; submitted jsonb; BEGIN
 edit:=public.creator_text_post_command(pg_temp.target('edit','text-edit-key-0001',1)||jsonb_build_object('title','Synthetic campus art','body','Edited synthetic text','category','projects','visibility','public','rightsAttested',true));
 IF edit->>'version'<>'2' THEN RAISE EXCEPTION 'edit version mismatch'; END IF;
 submitted:=public.creator_text_post_command(pg_temp.target('submit','text-submit-key-001',2));
 IF submitted->>'status'<>'in_review' OR submitted->>'version'<>'3' THEN RAISE EXCEPTION 'submission failed'; END IF;
 IF submitted IS DISTINCT FROM public.creator_text_post_command(pg_temp.target('submit','text-submit-key-001',2)) THEN RAISE EXCEPTION 'submission replay mismatch'; END IF;
END $$;
SELECT pg_temp.expect_denied(pg_temp.target('approve','text-self-approve01',3),'42501');
SELECT pg_temp.expect_denied(pg_temp.target('edit','text-stale-edit-001',2)||jsonb_build_object('title','Synthetic campus art','body','Stale synthetic text','category','projects','visibility','public','rightsAttested',true),'23505');
RESET ROLE;
DELETE FROM public.governance_staff_role_grants WHERE user_id='f2510000-0000-4000-8000-000000000004';
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000004');
SELECT pg_temp.expect_denied('{"action":"queue"}','42501');
SELECT pg_temp.expect_denied(pg_temp.target('approve','text-no-grant-app01',3),'42501');
RESET ROLE;
INSERT INTO public.governance_staff_role_grants(user_id,role) VALUES('f2510000-0000-4000-8000-000000000004','content_moderator');
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000004');
DO $$ DECLARE queue jsonb; result jsonb; BEGIN
 queue:=public.creator_text_post_command('{"action":"queue"}');
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(queue) x WHERE x->>'id'=current_setting('test.text_post_id')) THEN RAISE EXCEPTION 'review queue missing submission'; END IF;
 result:=public.creator_text_post_command(pg_temp.target('approve','text-approve-key01',3));
 IF result->>'status'<>'published' OR result->>'version'<>'4' THEN RAISE EXCEPTION 'approval failed'; END IF;
 IF result IS DISTINCT FROM public.creator_text_post_command(pg_temp.target('approve','text-approve-key01',3)) THEN RAISE EXCEPTION 'approval replay mismatch'; END IF;
END $$;
SELECT pg_temp.expect_denied(pg_temp.target('reject','text-stale-review01',3),'23505');
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000002');
DO $$ DECLARE found jsonb; BEGIN
 found:=public.creator_text_post_command('{"action":"discover","q":"Edited synthetic text","creatorId":"f2510000-0000-4000-8000-000000000001"}');
 IF jsonb_array_length(found)<>1 OR found->0->>'body'<>'Edited synthetic text' OR found->0 ? 'reviewerId' OR found->0 ? 'email' THEN RAISE EXCEPTION 'published text visibility or field boundary failed'; END IF;
END $$;
RESET ROLE;
SET LOCAL ROLE anon;
SELECT pg_temp.actor(NULL);
DO $$ DECLARE found jsonb; BEGIN
 found:=public.creator_text_post_command('{"action":"discover","q":"Synthetic campus art"}');
 IF jsonb_array_length(found)<>1 OR found->0 ? 'body' THEN RAISE EXCEPTION 'public preview leaked full text'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.creator_public_profiles WHERE user_id='f2510000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Text-only public creator alias missing'; END IF;
 IF jsonb_array_length(public.creator_text_post_command('{"action":"discover","q":"Edited synthetic text"}'))<>0 THEN RAISE EXCEPTION 'guest search leaked private body'; END IF;
END $$;
SELECT pg_temp.expect_denied('{"action":"own"}','42501');
RESET ROLE;
INSERT INTO public.creator_restrictions(creator_id,viewer_id,deny_view) VALUES('f2510000-0000-4000-8000-000000000001','f2510000-0000-4000-8000-000000000002',true);
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000002');
DO $$ BEGIN IF jsonb_array_length(public.creator_text_post_command('{"action":"discover","q":"Synthetic campus art"}'))<>0 THEN RAISE EXCEPTION 'blocked viewer discovered post'; END IF; END $$;
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000001');
SELECT public.creator_text_post_command(pg_temp.target('remove','text-remove-key-001',4));
DO $$ BEGIN IF jsonb_array_length(public.creator_text_post_command('{"action":"discover","q":"Synthetic campus art"}'))<>0 THEN RAISE EXCEPTION 'removed content visible'; END IF; END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT count(*) FROM student_text_private.posts WHERE id=current_setting('test.text_post_id')::uuid AND status='taken_down')<>1 OR (SELECT count(*) FROM student_text_private.mutations WHERE post_id=current_setting('test.text_post_id')::uuid)<>5 THEN RAISE EXCEPTION 'history lost or duplicate mutation'; END IF;
END $$;
DELETE FROM public.creator_restrictions WHERE creator_id='f2510000-0000-4000-8000-000000000001' AND viewer_id='f2510000-0000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000001');
SELECT set_config('test.private_text_post_id',public.creator_text_post_command(pg_temp.creation('text-private-key01','private'))->>'id',true);
SELECT public.creator_text_post_command(pg_temp.target('submit','text-private-sub01',1,current_setting('test.private_text_post_id')));
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000004');
SELECT public.creator_text_post_command(pg_temp.target('approve','text-private-app01',2,current_setting('test.private_text_post_id')));
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000002');
DO $$ BEGIN IF jsonb_array_length(public.creator_text_post_command('{"action":"discover","q":"Synthetic campus art"}'))<>0 THEN RAISE EXCEPTION 'private content visible'; END IF; END $$;
RESET ROLE;
SET LOCAL ROLE anon;
SELECT pg_temp.actor(NULL);
DO $$ BEGIN IF EXISTS(SELECT 1 FROM public.creator_public_profiles WHERE user_id='f2510000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Private or taken-down work exposed public alias'; END IF; END $$;
RESET ROLE;
DELETE FROM auth.sessions WHERE user_id='f2510000-0000-4000-8000-000000000001';
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f2510000-0000-4000-8000-000000000001');
SELECT pg_temp.expect_denied('{"action":"own"}','42501');
SELECT pg_temp.expect_denied(pg_temp.creation('text-revoked-key001','students'),'42501');
RESET ROLE;
ROLLBACK;
\echo 'PASS: creator text posts, owner isolation, replay, independent moderation, published discovery, block, takedown and session revocation'
