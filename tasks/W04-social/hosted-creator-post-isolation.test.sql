\set ON_ERROR_STOP on
BEGIN;
INSERT INTO public.institutions(id,slug,name) VALUES('63000000-0000-4000-8000-000000000100','creator-isolation','Synthetic creator isolation');
INSERT INTO auth.users(id,email_confirmed_at) SELECT ('63000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,now() FROM generate_series(1,4) n;
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE '63000000-%';
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at)
 SELECT id,'63000000-0000-4000-8000-000000000100','Synthetic student',now() FROM auth.users WHERE id::text LIKE '63000000-%';
INSERT INTO public.creator_public_profiles(user_id,handle,display_name) VALUES('63000000-0000-4000-8000-000000000001','isolation_creator','Synthetic text creator');
INSERT INTO public.platform_staff(user_id,role,active) VALUES('63000000-0000-4000-8000-000000000004','admin',true);
CREATE FUNCTION pg_temp.creator_actor(_actor uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM set_config('request.jwt.claim.sub',_actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',_actor,'role','authenticated','session_id',_actor)::text,true);
END $$;
GRANT EXECUTE ON FUNCTION pg_temp.creator_actor(uuid) TO authenticated;
SET LOCAL ROLE authenticated;
SELECT pg_temp.creator_actor('63000000-0000-4000-8000-000000000001');
SELECT set_config('test.isolation_post',public.social_creator_post_action('create','{"text":"An original festival story","visibility":"public","creationKey":"isolation-post-key-0001"}')->>'id',true);
SELECT public.social_message_action('preference',NULL,NULL,true,NULL);
SELECT pg_temp.creator_actor('63000000-0000-4000-8000-000000000002');
SELECT set_config('test.isolation_comment',public.social_creator_post_comment_action('create',current_setting('test.isolation_post')::uuid,'{"text":"An original reply","creationKey":"isolation-comment-key-0001"}')->>'id',true);
RESET ROLE;
INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES('63000000-0000-4000-8000-000000000001','63000000-0000-4000-8000-000000000002');
SET LOCAL ROLE authenticated;
SELECT pg_temp.creator_actor('63000000-0000-4000-8000-000000000001');
DO $$ BEGIN
 IF jsonb_array_length(public.social_creator_post_comments_page(current_setting('test.isolation_post')::uuid))<>0 THEN RAISE EXCEPTION 'Blocked commenter remains visible'; END IF;
 IF (public.social_creator_post_author_page('63000000-0000-4000-8000-000000000001')->0->>'commentsCount')::integer<>0 THEN RAISE EXCEPTION 'Blocked commenter contributes to visible counts'; END IF;
END $$;
RESET ROLE;
DELETE FROM public.social_contact_blocks WHERE blocker_id='63000000-0000-4000-8000-000000000001' AND blocked_id='63000000-0000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
SELECT pg_temp.creator_actor('63000000-0000-4000-8000-000000000003');
DO $$ BEGIN
 IF jsonb_array_length(public.social_discover('all','original festival story'))<>0 THEN RAISE EXCEPTION 'Legacy discovery exposes disabled text posts'; END IF;
 IF jsonb_array_length(public.social_discover_with_posts('all','original festival story'))<>1 THEN RAISE EXCEPTION 'Enabled discovery omits text-only work'; END IF;
 IF public.social_follow_action('63000000-0000-4000-8000-000000000001',true)->>'following'<>'true' THEN RAISE EXCEPTION 'Text-only creator cannot be followed'; END IF;
 IF public.social_message_action('send','63000000-0000-4000-8000-000000000001','First message about your story',NULL,NULL)->>'id' IS NULL THEN RAISE EXCEPTION 'Text-only creator cannot receive opted-in messages'; END IF;
 PERFORM set_config('test.isolation_report_one',public.social_creator_post_comment_action('report',current_setting('test.isolation_post')::uuid,jsonb_build_object('commentId',current_setting('test.isolation_comment'),'reason','Synthetic report by the first viewer'))->>'id',true);
END $$;
SELECT pg_temp.creator_actor('63000000-0000-4000-8000-000000000001');
SELECT set_config('test.isolation_report_two',public.social_creator_post_comment_action('report',current_setting('test.isolation_post')::uuid,jsonb_build_object('commentId',current_setting('test.isolation_comment'),'reason','Synthetic independent second report'))->>'id',true);
SELECT pg_temp.creator_actor('63000000-0000-4000-8000-000000000004');
DO $$ DECLARE queue jsonb; BEGIN
 PERFORM public.social_review_creator_post_comment_report(current_setting('test.isolation_report_one')::uuid,'dismiss','Insufficient evidence in the first report');
 queue:=public.social_creator_post_comment_report_queue();
 IF jsonb_array_length(queue)<>1 OR queue->0->>'id'<>current_setting('test.isolation_report_two') THEN RAISE EXCEPTION 'Dismissing one report closed an independent report'; END IF;
 IF jsonb_array_length(public.social_creator_post_comments_page(current_setting('test.isolation_post')::uuid))<>1 THEN RAISE EXCEPTION 'Dismissed report hid the comment'; END IF;
 PERFORM public.social_review_creator_post_comment_report(current_setting('test.isolation_report_two')::uuid,'hide','Confirmed second report requires hiding');
 IF jsonb_array_length(public.social_creator_post_comments_page(current_setting('test.isolation_post')::uuid))<>0 THEN RAISE EXCEPTION 'Hidden comment remains visible'; END IF;
END $$;
SELECT pg_temp.creator_actor('63000000-0000-4000-8000-000000000002');
DO $$ BEGIN
 IF public.social_message_action('block','63000000-0000-4000-8000-000000000001',NULL,NULL,NULL)->>'blocked'<>'true' THEN RAISE EXCEPTION 'Text-only creator cannot be blocked before messaging'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
\echo 'PASS: blocked comment authors, independent reports, opt-in discovery and text-only creator follow/contact safety'
