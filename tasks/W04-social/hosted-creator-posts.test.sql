\set ON_ERROR_STOP on
BEGIN;
INSERT INTO auth.users(id,email_confirmed_at) VALUES
 ('41000000-0000-4000-8000-000000000101',now()),
 ('41000000-0000-4000-8000-000000000102',now()),
 ('41000000-0000-4000-8000-000000000103',now()),
 ('41000000-0000-4000-8000-000000000104',now());
INSERT INTO public.institutions(id,slug,name) VALUES
 ('41000000-0000-4000-8000-000000000110','creator-post-campus-a','Creator post campus A'),
 ('41000000-0000-4000-8000-000000000120','creator-post-campus-b','Creator post campus B');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) VALUES
 ('41000000-0000-4000-8000-000000000101','41000000-0000-4000-8000-000000000110','Synthetic author',now()),
 ('41000000-0000-4000-8000-000000000102','41000000-0000-4000-8000-000000000110','Synthetic campus viewer',now()),
 ('41000000-0000-4000-8000-000000000103','41000000-0000-4000-8000-000000000120','Synthetic other campus',now());
INSERT INTO public.creator_public_profiles(user_id,handle,display_name) VALUES
 ('41000000-0000-4000-8000-000000000101','synthetic_author','Synthetic Author');
INSERT INTO public.platform_staff(user_id,role) VALUES('41000000-0000-4000-8000-000000000104','admin');
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE '41000000-0000-4000-8000-00000000010%' ON CONFLICT(id) DO NOTHING;
INSERT INTO auth.sessions(id,user_id) VALUES('41000000-0000-4000-8000-000000000104','41000000-0000-4000-8000-000000000104') ON CONFLICT(id) DO NOTHING;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','41000000-0000-4000-8000-000000000101',true),set_config('request.jwt.claims',jsonb_build_object('sub','41000000-0000-4000-8000-000000000101','role','authenticated','session_id','41000000-0000-4000-8000-000000000101')::text,true);
SELECT public.social_creator_post_action('create','{"text":"A general student creator post","visibility":"campus","creationKey":"creator-post-create-0001"}');
 SELECT public.social_creator_post_action('create','{"text":"A public student creator post","visibility":"public","creationKey":"creator-post-create-0002"}');
DO $$ DECLARE created jsonb; BEGIN
 created:=public.social_creator_post_action('create','{"text":"A general student creator post","visibility":"campus","creationKey":"creator-post-create-0001"}');
 IF created->>'replayed'<>'true' OR has_table_privilege(current_user,'public.social_creator_posts','INSERT') OR has_column_privilege(current_user,'public.social_creator_posts','institution_id','SELECT') THEN RAISE EXCEPTION 'idempotency or grant boundary failed'; END IF;
 IF jsonb_array_length(public.social_creator_post_page())<>2 THEN RAISE EXCEPTION 'author cannot read own posts'; END IF;
 BEGIN PERFORM public.social_creator_post_action('create','{"text":"Different retry content","visibility":"campus","creationKey":"creator-post-create-0001"}'); RAISE EXCEPTION 'idempotency conflict accepted'; EXCEPTION WHEN unique_violation THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub','41000000-0000-4000-8000-000000000102',true),set_config('request.jwt.claims',jsonb_build_object('sub','41000000-0000-4000-8000-000000000102','role','authenticated','session_id','41000000-0000-4000-8000-000000000102')::text,true);
DO $$ DECLARE item uuid; BEGIN
 IF jsonb_array_length(public.social_creator_post_page())<>2 THEN RAISE EXCEPTION 'same-campus posts invisible'; END IF;
 SELECT (post->>'id')::uuid INTO STRICT item FROM jsonb_array_elements(public.social_creator_post_page()) post WHERE post->>'visibility'='campus';
 IF public.social_creator_post_action('report',jsonb_build_object('postId',item,'reason','Synthetic report for a policy test'))->>'id' IS NULL THEN RAISE EXCEPTION 'report unavailable'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','41000000-0000-4000-8000-000000000103',true),set_config('request.jwt.claims',jsonb_build_object('sub','41000000-0000-4000-8000-000000000103','role','authenticated','session_id','41000000-0000-4000-8000-000000000103')::text,true);
DO $$ BEGIN IF jsonb_array_length(public.social_creator_post_page())<>1 OR public.social_creator_post_page()->0->>'visibility'<>'public' THEN RAISE EXCEPTION 'campus-only post leaked or public post hidden across institutions'; END IF; END $$;
RESET ROLE;
INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES('41000000-0000-4000-8000-000000000102','41000000-0000-4000-8000-000000000101');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','41000000-0000-4000-8000-000000000102',true),set_config('request.jwt.claims',jsonb_build_object('sub','41000000-0000-4000-8000-000000000102','role','authenticated','session_id','41000000-0000-4000-8000-000000000102')::text,true);
DO $$ BEGIN IF jsonb_array_length(public.social_creator_post_page())<>0 THEN RAISE EXCEPTION 'block did not hide creator posts'; END IF; END $$;
RESET ROLE;
DELETE FROM public.social_contact_blocks WHERE blocker_id='41000000-0000-4000-8000-000000000102' AND blocked_id='41000000-0000-4000-8000-000000000101';
INSERT INTO public.creator_restrictions(creator_id,viewer_id,deny_view) VALUES('41000000-0000-4000-8000-000000000101','41000000-0000-4000-8000-000000000102',true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN IF jsonb_array_length(public.social_creator_post_page())<>0 THEN RAISE EXCEPTION 'creator view restriction did not hide posts'; END IF; END $$;
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','41000000-0000-4000-8000-000000000104',true),set_config('request.jwt.claims',jsonb_build_object('sub','41000000-0000-4000-8000-000000000104','role','authenticated','session_id','41000000-0000-4000-8000-000000000104')::text,true);
DO $$ DECLARE report_id uuid; queue jsonb; BEGIN
 queue:=public.social_creator_post_report_queue();
 IF jsonb_array_length(queue)<>1 THEN RAISE EXCEPTION 'admin report queue failed'; END IF;
 report_id:=(queue->0->>'id')::uuid;
 IF public.social_review_creator_post_report(report_id,'hide','Synthetic moderation decision')->>'status'<>'hidden' THEN RAISE EXCEPTION 'moderation action failed'; END IF;
 IF jsonb_array_length(public.social_creator_post_report_queue())<>0 THEN RAISE EXCEPTION 'hidden report remained open'; END IF;
 BEGIN PERFORM public.social_review_creator_post_report(report_id,'dismiss','Another synthetic decision'); RAISE EXCEPTION 'review replay accepted'; EXCEPTION WHEN no_data_found THEN NULL; END;
END $$;
RESET ROLE;
ROLLBACK;
\echo 'PASS: creator text-post idempotency, campus visibility, report and staff moderation, default-deny grants'
