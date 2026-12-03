\set ON_ERROR_STOP on
BEGIN;
-- Synthetic users and messages only. Run in a fully migrated disposable database.
INSERT INTO auth.users(id,email,email_confirmed_at,is_anonymous) VALUES
 ('cb100000-0000-4000-8000-000000000001','campus-seller@example.invalid',now(),false),
 ('cb100000-0000-4000-8000-000000000002','campus-buyer@example.invalid',now(),false),
 ('cb100000-0000-4000-8000-000000000003','campus-outsider@example.invalid',now(),false),
 ('cb100000-0000-4000-8000-000000000004','campus-reviewer@example.invalid',now(),false),
 ('cb100000-0000-4000-8000-000000000005','campus-pending@example.invalid',now(),false);
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE 'cb100000-%';
INSERT INTO public.institutions(id,slug,name) VALUES
 ('cb200000-0000-4000-8000-000000000001','campus-board-one','Synthetic campus one'),
 ('cb200000-0000-4000-8000-000000000002','campus-board-two','Synthetic campus two');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) VALUES
 ('cb100000-0000-4000-8000-000000000001','cb200000-0000-4000-8000-000000000001','Seller',now()),
 ('cb100000-0000-4000-8000-000000000002','cb200000-0000-4000-8000-000000000001','Buyer',now()),
 ('cb100000-0000-4000-8000-000000000003','cb200000-0000-4000-8000-000000000002','Outsider',now()),
 ('cb100000-0000-4000-8000-000000000005','cb200000-0000-4000-8000-000000000001','Unverified',NULL);
INSERT INTO public.creator_public_profiles(user_id,handle,display_name) VALUES
 ('cb100000-0000-4000-8000-000000000001','campus_seller_fixture','Seller'),
 ('cb100000-0000-4000-8000-000000000002','campus_buyer_fixture','Buyer'),
 ('cb100000-0000-4000-8000-000000000005','campus_pending_fixture','Pending');
INSERT INTO public.platform_staff(user_id,role,active) VALUES
 ('cb100000-0000-4000-8000-000000000001','admin',true),('cb100000-0000-4000-8000-000000000004','admin',true);
-- Seller has no published creator work: marketplace contact must not depend on it.
UPDATE student_social_private.message_idempotency_policy SET enabled=true WHERE singleton;
CREATE FUNCTION pg_temp.campus_actor(_id uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM set_config('request.jwt.claim.sub',coalesce(_id::text,''),true);
 PERFORM set_config('request.jwt.claims',CASE WHEN _id IS NULL THEN '{"role":"anon"}' ELSE jsonb_build_object('sub',_id,'role','authenticated','session_id',_id)::text END,true);
END $$;
CREATE FUNCTION pg_temp.campus_denied(_input jsonb,_code text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM public.campus_board_command(_input);RAISE EXCEPTION 'Unexpected success: %',_input->>'action';
EXCEPTION WHEN OTHERS THEN IF SQLSTATE<>_code THEN RAISE;END IF;END $$;
CREATE FUNCTION pg_temp.campus_listing(_key text) RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('action','create','kind','listing','title','Used textbook','description','Synthetic physical item','creationKey',_key,'priceKobo',250000);
$$;
CREATE FUNCTION pg_temp.campus_target(_action text) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_build_object('action',_action,'id',current_setting('test.campus_listing_id')); $$;
DO $$ BEGIN
 IF has_function_privilege('anon','public.campus_board_command(jsonb)','EXECUTE') OR has_table_privilege('authenticated','student_campus_private.entries','SELECT') OR has_table_privilege('authenticated','student_campus_private.entries','INSERT') OR has_table_privilege('authenticated','student_campus_private.entries','UPDATE') OR has_table_privilege('authenticated','student_campus_private.reports','SELECT') OR has_function_privilege('authenticated','student_campus_private.seller_visible(uuid,uuid)','EXECUTE') THEN RAISE EXCEPTION 'Campus board privileges leaked';END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT pg_temp.campus_actor('cb100000-0000-4000-8000-000000000001');
SELECT pg_temp.campus_denied(pg_temp.campus_listing('campus-create-0001'),'42501');
RESET ROLE;
UPDATE student_campus_private.activation SET enabled=true WHERE singleton;
SET LOCAL ROLE authenticated;
SELECT pg_temp.campus_actor('cb100000-0000-4000-8000-000000000005');
SELECT pg_temp.campus_denied(pg_temp.campus_listing('campus-create-0001'),'42501');
SELECT pg_temp.campus_denied('{"action":"list","kind":"listing"}','42501');
SELECT pg_temp.campus_actor('cb100000-0000-4000-8000-000000000001');
DO $$ DECLARE x jsonb; y jsonb; BEGIN
 x:=public.campus_board_command(pg_temp.campus_listing('campus-create-0001'));y:=public.campus_board_command(pg_temp.campus_listing('campus-create-0001'));
 IF x IS DISTINCT FROM y OR x->>'status' IS DISTINCT FROM 'pending' OR x->>'campusId' IS DISTINCT FROM 'cb200000-0000-4000-8000-000000000001' THEN RAISE EXCEPTION 'Creation/replay mismatch';END IF;
 PERFORM set_config('test.campus_listing_id',x->>'id',true);
 x:=public.campus_board_command(jsonb_build_object('action','create','kind','event','title','Campus seminar','description','Synthetic public event','creationKey','campus-event-00001','startsAt',to_jsonb(now()+interval '2 days'),'expiresAt',to_jsonb(now()+interval '2 days 2 hours'),'venue','Public hall'));
 IF x->>'kind'<>'event' OR x->'priceKobo'<>'null'::jsonb THEN RAISE EXCEPTION 'Event has invalid price';END IF;
 PERFORM set_config('test.campus_event_id',x->>'id',true);
END $$;
SELECT pg_temp.campus_denied(pg_temp.campus_listing('campus-create-0001')||'{"title":"Changed item"}','23505');
SELECT pg_temp.campus_denied(pg_temp.campus_listing('campus-create-0002')||'{"ownerId":"cb100000-0000-4000-8000-000000000002"}','22023');
SELECT pg_temp.campus_denied(pg_temp.campus_listing('campus-create-0002')||'{"priceKobo":"250000"}','22023');
SELECT pg_temp.campus_denied(pg_temp.campus_target('moderate')||'{"decision":"approve","reason":"Self approval"}','42501');
SELECT public.social_message_action('preference',NULL,NULL,true,NULL);
SELECT pg_temp.campus_actor('cb100000-0000-4000-8000-000000000002');
DO $$ BEGIN
 IF jsonb_array_length(public.campus_board_command('{"action":"list","kind":"listing"}'))<>0 THEN RAISE EXCEPTION 'Pending item exposed';END IF;
 IF jsonb_array_length(public.campus_board_command('{"action":"own","kind":"listing"}'))<>0 THEN RAISE EXCEPTION 'Cross-account own list';END IF;
 BEGIN PERFORM public.social_send_message_once('cb100000-0000-4000-8000-000000000001','Inquiry before approval','campus-message-0001');RAISE EXCEPTION 'Pending seller contact allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
SELECT pg_temp.campus_denied(pg_temp.campus_target('remove'),'42501');
SELECT pg_temp.campus_denied('{"action":"queue","kind":"listing"}','42501');
SELECT pg_temp.campus_actor('cb100000-0000-4000-8000-000000000004');
DO $$ BEGIN
 IF jsonb_array_length(public.campus_board_command('{"action":"queue","kind":"listing"}'))<>1 THEN RAISE EXCEPTION 'Review queue mismatch';END IF;
 IF public.campus_board_command(pg_temp.campus_target('moderate')||'{"decision":"approve","reason":"Independent review"}')->>'status'<>'approved' THEN RAISE EXCEPTION 'Approval failed';END IF;
 IF public.campus_board_command(jsonb_build_object('action','moderate','id',current_setting('test.campus_event_id'),'decision','approve','reason','Independent event review'))->>'status'<>'approved' THEN RAISE EXCEPTION 'Event approval failed';END IF;
END $$;
SELECT pg_temp.campus_actor('cb100000-0000-4000-8000-000000000003');
DO $$ BEGIN
 IF jsonb_array_length(public.campus_board_command('{"action":"list","kind":"listing"}'))<>0 THEN RAISE EXCEPTION 'Cross-campus listing leak';END IF;
 BEGIN PERFORM public.social_send_message_once('cb100000-0000-4000-8000-000000000001','Cross-campus inquiry','campus-message-0002');RAISE EXCEPTION 'Cross-campus contact allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
SELECT pg_temp.campus_actor('cb100000-0000-4000-8000-000000000002');
DO $$ DECLARE x jsonb; m jsonb; r jsonb; BEGIN
 x:=public.campus_board_command('{"action":"list","kind":"listing","q":"textbook"}');
 IF jsonb_array_length(x)<>1 OR x->0->>'id'<>current_setting('test.campus_listing_id') OR x->0->>'canContact'<>'true' THEN RAISE EXCEPTION 'Discovery/contact mismatch';END IF;
 IF jsonb_array_length(public.campus_board_command('{"action":"list","kind":"event"}'))<>1 THEN RAISE EXCEPTION 'Event discovery failed';END IF;
 IF jsonb_array_length(public.campus_board_command(jsonb_build_object('action','list','kind','listing','beforeId',x->0->>'id','beforeCreatedAt',x->0->>'createdAt')))<>0 THEN RAISE EXCEPTION 'Cursor repeated row';END IF;
 m:=public.social_send_message_once('cb100000-0000-4000-8000-000000000001','Is the item available?','campus-message-0003');
 IF m IS DISTINCT FROM public.social_send_message_once('cb100000-0000-4000-8000-000000000001','Is the item available?','campus-message-0003') OR m->>'senderId'<>'cb100000-0000-4000-8000-000000000002' THEN RAISE EXCEPTION 'Existing DM idempotency failed';END IF;
 r:=public.campus_board_command(pg_temp.campus_target('report')||'{"reason":"Synthetic report for moderation"}');
 IF r IS DISTINCT FROM public.campus_board_command(pg_temp.campus_target('report')||'{"reason":"Synthetic report for moderation"}') THEN RAISE EXCEPTION 'Report replay duplicated';END IF;
 PERFORM set_config('test.campus_report_id',r->>'reportId',true);
END $$;
-- Existing contact blocking must also suppress campus discovery and DMs.
SELECT public.social_message_action('block','cb100000-0000-4000-8000-000000000001',NULL,NULL,NULL);
DO $$ BEGIN
 IF jsonb_array_length(public.campus_board_command('{"action":"list","kind":"listing"}'))<>0 THEN RAISE EXCEPTION 'Blocked listing leaked';END IF;
 BEGIN PERFORM public.social_send_message_once('cb100000-0000-4000-8000-000000000001','Blocked inquiry','campus-message-0004');RAISE EXCEPTION 'Blocked message allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
SELECT public.social_message_action('unblock','cb100000-0000-4000-8000-000000000001',NULL,NULL,NULL);
SELECT pg_temp.campus_actor('cb100000-0000-4000-8000-000000000004');
DO $$ BEGIN
 IF jsonb_array_length(public.campus_board_command('{"action":"reports","kind":"listing"}'))<>1 THEN RAISE EXCEPTION 'Report queue mismatch';END IF;
 IF public.campus_board_command(jsonb_build_object('action','reviewReport','reportId',current_setting('test.campus_report_id'),'decision','hide','reason','Independent report review'))->>'status'<>'hidden' THEN RAISE EXCEPTION 'Report hide failed';END IF;
END $$;
SELECT pg_temp.campus_actor('cb100000-0000-4000-8000-000000000002');
DO $$ BEGIN
 IF jsonb_array_length(public.campus_board_command('{"action":"list","kind":"listing"}'))<>0 THEN RAISE EXCEPTION 'Hidden listing leaked';END IF;
 BEGIN PERFORM public.social_send_message_once('cb100000-0000-4000-8000-000000000001','After hiding','campus-message-0005');RAISE EXCEPTION 'Removed seller contact allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
RESET ROLE;
-- Make the otherwise-approved event genuinely expired without violating row checks.
UPDATE student_campus_private.entries SET created_at=now()-interval '3 days',starts_at=now()-interval '2 days',expires_at=now()-interval '1 day' WHERE id=current_setting('test.campus_event_id')::uuid;
SET LOCAL ROLE authenticated;
SELECT pg_temp.campus_actor('cb100000-0000-4000-8000-000000000002');
DO $$ BEGIN IF jsonb_array_length(public.campus_board_command('{"action":"list","kind":"event"}'))<>0 THEN RAISE EXCEPTION 'Expired event exposed';END IF;END $$;
SELECT pg_temp.campus_actor('cb100000-0000-4000-8000-000000000001');
DO $$ BEGIN IF public.campus_board_command(jsonb_build_object('action','remove','id',current_setting('test.campus_event_id')))->>'status'<>'removed' THEN RAISE EXCEPTION 'Owner removal failed';END IF;END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT count(*) FROM student_campus_private.entries WHERE owner_id='cb100000-0000-4000-8000-000000000001')<>2 OR (SELECT count(*) FROM student_campus_private.reports WHERE entry_id=current_setting('test.campus_listing_id')::uuid)<>1 OR (SELECT count(*) FROM public.social_messages WHERE sender_id='cb100000-0000-4000-8000-000000000002' AND recipient_id='cb100000-0000-4000-8000-000000000001')<>1 THEN RAISE EXCEPTION 'Duplicate durable writes';END IF;
END $$;
ROLLBACK;
