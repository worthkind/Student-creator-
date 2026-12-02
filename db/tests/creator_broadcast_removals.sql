\set ON_ERROR_STOP on
BEGIN;
-- Fixtures only; never run against a hosted database.
INSERT INTO auth.users(id,email,email_confirmed_at) VALUES
 ('bc000000-0000-4000-8000-000000000001','broadcast-host@example.invalid',now()),
 ('bc000000-0000-4000-8000-000000000002','broadcast-viewer@example.invalid',now()),
 ('bc000000-0000-4000-8000-000000000003','broadcast-unverified@example.invalid',now());
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE 'bc000000-%';
INSERT INTO public.institutions(id,slug,name) VALUES('bc000000-0000-4000-8000-000000000010','fixture-broadcast-campus','Synthetic campus');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) VALUES
 ('bc000000-0000-4000-8000-000000000001','bc000000-0000-4000-8000-000000000010','Host',now()),
 ('bc000000-0000-4000-8000-000000000002','bc000000-0000-4000-8000-000000000010','Viewer',now()),
 ('bc000000-0000-4000-8000-000000000003','bc000000-0000-4000-8000-000000000010','Unverified',NULL);
INSERT INTO public.creator_public_profiles(user_id,handle,display_name) VALUES('bc000000-0000-4000-8000-000000000001','fixture_broadcaster','Broadcast host');
DO $$ BEGIN
 IF has_function_privilege('anon','public.creator_broadcast_command(jsonb)','EXECUTE') OR has_function_privilege('authenticated','public.claim_creator_broadcast_cleanup()','EXECUTE') OR has_table_privilege('authenticated','student_broadcast_private.broadcasts','INSERT') THEN RAISE EXCEPTION 'unsafe privilege'; END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','bc000000-0000-4000-8000-000000000001',true),set_config('request.jwt.claims','{"role":"authenticated","session_id":"bc000000-0000-4000-8000-000000000001"}',true);
DO $$ BEGIN
 BEGIN PERFORM public.creator_broadcast_command('{"action":"list"}'); RAISE EXCEPTION 'default-off gate bypass'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
UPDATE student_broadcast_private.activation SET enabled=true WHERE singleton;
SET LOCAL ROLE authenticated;
DO $$ DECLARE r jsonb; v jsonb; BEGIN
 r:=public.creator_broadcast_command('{"action":"start","title":"Campus stories","creationKey":"fixture-broadcast-key-1","rightsAttested":true}');
 v:=public.creator_broadcast_command('{"action":"start","title":"Campus stories","creationKey":"fixture-broadcast-key-1","rightsAttested":true}');
 IF r IS NULL OR r IS DISTINCT FROM v THEN RAISE EXCEPTION 'replay failure'; END IF;
 PERFORM set_config('fixture.broadcast_id',r->>'id',true);
 BEGIN PERFORM public.creator_broadcast_command('{"action":"start","title":"Different","creationKey":"fixture-broadcast-key-1","rightsAttested":true}'); RAISE EXCEPTION 'changed key accepted'; EXCEPTION WHEN unique_violation THEN NULL; END;
 IF jsonb_array_length(public.creator_broadcast_command('{"action":"own"}'))<>1 THEN RAISE EXCEPTION 'owner list failure'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','bc000000-0000-4000-8000-000000000002',true),set_config('request.jwt.claims','{"role":"authenticated","session_id":"bc000000-0000-4000-8000-000000000002"}',true);
DO $$ DECLARE v jsonb; BEGIN
 v:=public.creator_broadcast_command('{"action":"list"}');
 IF jsonb_array_length(v)<>1 OR v->0 ? 'live' OR v->0 ? 'creation_key' OR v->0 ? 'email' THEN RAISE EXCEPTION 'candidate metadata violation'; END IF;
 IF public.creator_broadcast_command(jsonb_build_object('action','grant','id',current_setting('fixture.broadcast_id'))) IS NULL THEN RAISE EXCEPTION 'eligible viewer denied'; END IF;
 IF public.creator_broadcast_command(jsonb_build_object('action','remove','id',current_setting('fixture.broadcast_id'),'userId','bc000000-0000-4000-8000-000000000001')) IS NOT NULL THEN RAISE EXCEPTION 'foreign removal allowed'; END IF;
END $$;
RESET ROLE;
INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES
 ('bc000000-0000-4000-8000-000000000002','bc000000-0000-4000-8000-000000000001');
DO $$ DECLARE host_identity text:='student-bc000000-0000-4000-8000-000000000001-session-bc000000-0000-4000-8000-000000000001'; viewer_identity text:='student-bc000000-0000-4000-8000-000000000002-session-bc000000-0000-4000-8000-000000000002'; BEGIN
 IF public.authorize_creator_broadcast_participants(current_setting('fixture.broadcast_id')::uuid,ARRAY[host_identity,viewer_identity]) IS DISTINCT FROM jsonb_build_array(host_identity) THEN RAISE EXCEPTION 'Contact-blocked broadcast viewer remains authorized'; END IF;
END $$;
DELETE FROM public.social_contact_blocks WHERE blocker_id='bc000000-0000-4000-8000-000000000002' AND blocked_id='bc000000-0000-4000-8000-000000000001';
INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES
 ('bc000000-0000-4000-8000-000000000001','bc000000-0000-4000-8000-000000000002');
DO $$ DECLARE host_identity text:='student-bc000000-0000-4000-8000-000000000001-session-bc000000-0000-4000-8000-000000000001'; viewer_identity text:='student-bc000000-0000-4000-8000-000000000002-session-bc000000-0000-4000-8000-000000000002'; BEGIN
 IF public.authorize_creator_broadcast_participants(current_setting('fixture.broadcast_id')::uuid,ARRAY[host_identity,viewer_identity]) IS DISTINCT FROM jsonb_build_array(host_identity) THEN RAISE EXCEPTION 'Creator-blocked broadcast viewer remains authorized'; END IF;
END $$;
DELETE FROM public.social_contact_blocks WHERE blocker_id='bc000000-0000-4000-8000-000000000001' AND blocked_id='bc000000-0000-4000-8000-000000000002';
DO $$ BEGIN
 IF has_table_privilege('authenticated','student_broadcast_private.removals','INSERT') OR has_table_privilege('authenticated','student_broadcast_private.removals','SELECT') THEN RAISE EXCEPTION 'removal table exposed'; END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','bc000000-0000-4000-8000-000000000001',true),set_config('request.jwt.claims','{"role":"authenticated","session_id":"bc000000-0000-4000-8000-000000000001"}',true);
DO $$ DECLARE r jsonb; v jsonb; BEGIN
 IF public.creator_broadcast_command(jsonb_build_object('action','remove','id',current_setting('fixture.broadcast_id'),'userId','bc000000-0000-4000-8000-000000000001')) IS NOT NULL THEN RAISE EXCEPTION 'host removed self'; END IF;
 r:=public.creator_broadcast_command(jsonb_build_object('action','remove','id',current_setting('fixture.broadcast_id'),'userId','bc000000-0000-4000-8000-000000000002'));
 v:=public.creator_broadcast_command(jsonb_build_object('action','remove','id',current_setting('fixture.broadcast_id'),'userId','bc000000-0000-4000-8000-000000000002'));
 IF r->>'removed' IS DISTINCT FROM 'true' OR r IS DISTINCT FROM v THEN RAISE EXCEPTION 'removal replay failed'; END IF;
END $$;
RESET ROLE;
INSERT INTO auth.sessions(id,user_id) VALUES('bc000000-0000-4000-8000-000000000004','bc000000-0000-4000-8000-000000000002');
DO $$ DECLARE h text:='student-bc000000-0000-4000-8000-000000000001-session-bc000000-0000-4000-8000-000000000001'; v text:='student-bc000000-0000-4000-8000-000000000002-session-bc000000-0000-4000-8000-000000000002'; v2 text:='student-bc000000-0000-4000-8000-000000000002-session-bc000000-0000-4000-8000-000000000004'; BEGIN
 IF (SELECT count(*) FROM student_broadcast_private.removals WHERE broadcast_id=current_setting('fixture.broadcast_id')::uuid)<>1 THEN RAISE EXCEPTION 'duplicate removal'; END IF;
 IF public.authorize_creator_broadcast_participants(current_setting('fixture.broadcast_id')::uuid,ARRAY[h,v,v2]) IS DISTINCT FROM jsonb_build_array(h) THEN RAISE EXCEPTION 'removed identity still authorized'; END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','bc000000-0000-4000-8000-000000000002',true),set_config('request.jwt.claims','{"role":"authenticated","session_id":"bc000000-0000-4000-8000-000000000004"}',true);
DO $$ BEGIN
 IF jsonb_array_length(public.creator_broadcast_command('{"action":"list"}'))<>0 OR public.creator_broadcast_command(jsonb_build_object('action','grant','id',current_setting('fixture.broadcast_id'))) IS NOT NULL THEN RAISE EXCEPTION 'removed viewer rejoined using new session'; END IF;
END $$;
ROLLBACK;
\echo 'PASS durable broadcast removal authorization and replay'
