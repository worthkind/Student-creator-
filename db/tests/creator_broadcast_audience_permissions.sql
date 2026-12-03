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
DO $$ DECLARE r jsonb; v jsonb; BEGIN
 r:=public.creator_broadcast_command(jsonb_build_object('action','permissions','id',current_setting('fixture.broadcast_id'),'userId','bc000000-0000-4000-8000-000000000002','mode','speak_share'));
 v:=public.creator_broadcast_command(jsonb_build_object('action','permissions','id',current_setting('fixture.broadcast_id'),'userId','bc000000-0000-4000-8000-000000000002','mode','speak_share'));
 IF r->>'mode' IS DISTINCT FROM 'speak_share' OR r IS DISTINCT FROM v THEN RAISE EXCEPTION 'permission replay failed'; END IF;
 IF public.creator_broadcast_command(jsonb_build_object('action','permissions','id',current_setting('fixture.broadcast_id'),'userId','bc000000-0000-4000-8000-000000000001','mode','speak')) IS NOT NULL THEN RAISE EXCEPTION 'host self permission allowed'; END IF;
 IF public.creator_broadcast_command(jsonb_build_object('action','permissions','id',current_setting('fixture.broadcast_id'),'userId','bc000000-0000-4000-8000-000000000003','mode','speak')) IS NOT NULL THEN RAISE EXCEPTION 'unverified speaker allowed'; END IF;
 BEGIN PERFORM public.creator_broadcast_command(jsonb_build_object('action','permissions','id',current_setting('fixture.broadcast_id'),'userId','bc000000-0000-4000-8000-000000000002','mode','camera')); RAISE EXCEPTION 'camera allowed'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub','bc000000-0000-4000-8000-000000000002',true),set_config('request.jwt.claims','{"role":"authenticated","session_id":"bc000000-0000-4000-8000-000000000002"}',true);
DO $$ BEGIN
 IF public.creator_broadcast_command(jsonb_build_object('action','permissions','id',current_setting('fixture.broadcast_id'),'userId','bc000000-0000-4000-8000-000000000002','mode','share')) IS NOT NULL THEN RAISE EXCEPTION 'viewer changed permission'; END IF;
 IF has_function_privilege('authenticated','public.read_creator_broadcast_audience_permissions(uuid,uuid,text[])','EXECUTE') OR has_table_privilege('authenticated','student_broadcast_private.audience_permissions','SELECT') OR has_table_privilege('authenticated','student_broadcast_private.audience_permissions','UPDATE') THEN RAISE EXCEPTION 'unsafe permission access'; END IF;
END $$;
RESET ROLE;
DO $$ DECLARE room_id uuid:=current_setting('fixture.broadcast_id')::uuid; l uuid:='bc000000-0000-4000-8000-000000000009'; h text:='student-bc000000-0000-4000-8000-000000000001-session-bc000000-0000-4000-8000-000000000001'; v text:='student-bc000000-0000-4000-8000-000000000002-session-bc000000-0000-4000-8000-000000000002'; BEGIN
 IF (SELECT count(*) FROM student_broadcast_private.audience_permissions WHERE broadcast_id=room_id)<>1 THEN RAISE EXCEPTION 'duplicate permission'; END IF;
 IF (SELECT count(*) FROM public.audit_events WHERE target_id=room_id AND action='broadcast.audience_permission.speak_share')<>1 THEN RAISE EXCEPTION 'duplicate permission audit'; END IF;
 UPDATE student_broadcast_private.broadcasts SET reconcile_lease=l,reconcile_until=clock_timestamp()+interval '90 seconds' WHERE id=room_id;
 IF public.read_creator_broadcast_audience_permissions(room_id,l,ARRAY[h,v]) IS DISTINCT FROM jsonb_build_array(jsonb_build_object('identity',h,'role','host','mode','listen'),jsonb_build_object('identity',v,'role','participant','mode','speak_share')) THEN RAISE EXCEPTION 'worker permission mismatch'; END IF;
 INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES('bc000000-0000-4000-8000-000000000002','bc000000-0000-4000-8000-000000000001');
 IF public.read_creator_broadcast_audience_permissions(room_id,l,ARRAY[h,v]) IS DISTINCT FROM jsonb_build_array(jsonb_build_object('identity',h,'role','host','mode','listen')) THEN RAISE EXCEPTION 'Contact-blocked viewer retained speak/share permission'; END IF;
 DELETE FROM public.social_contact_blocks WHERE blocker_id='bc000000-0000-4000-8000-000000000002' AND blocked_id='bc000000-0000-4000-8000-000000000001';
 INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES('bc000000-0000-4000-8000-000000000001','bc000000-0000-4000-8000-000000000002');
 IF public.read_creator_broadcast_audience_permissions(room_id,l,ARRAY[h,v]) IS DISTINCT FROM jsonb_build_array(jsonb_build_object('identity',h,'role','host','mode','listen')) THEN RAISE EXCEPTION 'Creator-blocked viewer retained speak/share permission'; END IF;
 DELETE FROM public.social_contact_blocks WHERE blocker_id='bc000000-0000-4000-8000-000000000001' AND blocked_id='bc000000-0000-4000-8000-000000000002';
 BEGIN PERFORM public.read_creator_broadcast_audience_permissions(room_id,gen_random_uuid(),ARRAY[h,v]); RAISE EXCEPTION 'invalid lease accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','bc000000-0000-4000-8000-000000000001',true),set_config('request.jwt.claims','{"role":"authenticated","session_id":"bc000000-0000-4000-8000-000000000001"}',true);
DO $$ BEGIN
 IF (public.creator_broadcast_command(jsonb_build_object('action','permissions','id',current_setting('fixture.broadcast_id'),'userId','bc000000-0000-4000-8000-000000000002','mode','listen'))->>'mode') IS DISTINCT FROM 'listen' THEN RAISE EXCEPTION 'revocation failed'; END IF;
END $$;
RESET ROLE;
DO $$ DECLARE room_id uuid:=current_setting('fixture.broadcast_id')::uuid; l uuid:='bc000000-0000-4000-8000-000000000009'; v text:='student-bc000000-0000-4000-8000-000000000002-session-bc000000-0000-4000-8000-000000000002'; BEGIN
 IF public.read_creator_broadcast_audience_permissions(room_id,l,ARRAY[v])->0->>'mode' IS DISTINCT FROM 'listen' THEN RAISE EXCEPTION 'stale worker permission'; END IF;
 UPDATE student_broadcast_private.broadcasts SET reconcile_until=clock_timestamp() WHERE id=room_id;
 BEGIN PERFORM public.read_creator_broadcast_audience_permissions(room_id,l,ARRAY[v]); RAISE EXCEPTION 'expired lease accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
ROLLBACK;
\echo 'PASS host-only broadcast permissions, replay, and worker lease checks'
