BEGIN;
DO $$ BEGIN
 IF to_regprocedure('public.social_creator_post_engagement(uuid)') IS NULL THEN RAISE EXCEPTION 'Canonical text engagement is not integrated'; END IF;
 IF to_regclass('public.social_creator_posts') IS NOT NULL THEN RAISE EXCEPTION 'Competing creator post store installed'; END IF;
END $$;
INSERT INTO auth.users(id,email,email_confirmed_at,is_anonymous)
 SELECT ('f4510000-0000-4000-8000-'||lpad(actor::text,12,'0'))::uuid,'canonical-'||actor||'@example.invalid',now(),false FROM generate_series(1,5) actor;
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE 'f4510000-%';
INSERT INTO public.institutions(id,slug,name) VALUES
 ('f4520000-0000-4000-8000-000000000001','canonical-engagement-one','Synthetic one'),
 ('f4520000-0000-4000-8000-000000000002','canonical-engagement-two','Synthetic two');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at)
 SELECT id,CASE WHEN right(id::text,1)='3' THEN 'f4520000-0000-4000-8000-000000000002'::uuid ELSE 'f4520000-0000-4000-8000-000000000001'::uuid END,'Synthetic student',now() FROM auth.users WHERE id::text LIKE 'f4510000-%';
INSERT INTO public.creator_public_profiles(user_id,handle,display_name)
 SELECT id,'canonical_'||right(id::text,1),'Synthetic creator' FROM auth.users WHERE id::text LIKE 'f4510000-%';
INSERT INTO public.platform_staff(user_id,role,active) VALUES
 ('f4510000-0000-4000-8000-000000000001','admin',true),
 ('f4510000-0000-4000-8000-000000000004','admin',true),
 ('f4510000-0000-4000-8000-000000000005','admin',true);
INSERT INTO public.governance_staff_role_grants(user_id,role) VALUES
 ('f4510000-0000-4000-8000-000000000001','content_moderator'),
 ('f4510000-0000-4000-8000-000000000004','content_moderator');
UPDATE student_text_private.activation SET enabled=true,commerce_enabled=true WHERE singleton;
CREATE FUNCTION pg_temp.canonical_actor(_number integer) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM set_config('request.jwt.claim.sub','f4510000-0000-4000-8000-'||lpad(_number::text,12,'0'),true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('request.jwt.claim.sub'),'role','authenticated','session_id',current_setting('request.jwt.claim.sub'))::text,true);
END $$;
INSERT INTO student_text_private.posts(id,creator_id,title,body,category,visibility,status,reviewer_id,reviewed_at,published_at,price_kobo) VALUES
 ('f4530000-0000-4000-8000-000000000001','f4510000-0000-4000-8000-000000000001','Canonical story','Original canonical free story','stories','students','published','f4510000-0000-4000-8000-000000000004',now(),now(),0),
 ('f4530000-0000-4000-8000-000000000002','f4510000-0000-4000-8000-000000000001','Private story','Private original story','stories','private','published','f4510000-0000-4000-8000-000000000004',now(),now(),0),
 ('f4530000-0000-4000-8000-000000000003','f4510000-0000-4000-8000-000000000001','Paid story','Secret paid manuscript','stories','students','published','f4510000-0000-4000-8000-000000000004',now(),now(),20000);
SET LOCAL ROLE authenticated;
SELECT pg_temp.canonical_actor(2);
DO $$ DECLARE reply jsonb; again jsonb; BEGIN
 IF has_table_privilege(current_user,'student_social_private.creator_post_projection','SELECT') OR has_table_privilege(current_user,'student_text_private.posts','SELECT') THEN RAISE EXCEPTION 'Raw body projection readable'; END IF;
 reply:=public.social_creator_post_like_action('f4530000-0000-4000-8000-000000000001',true);
 again:=public.social_creator_post_like_action('f4530000-0000-4000-8000-000000000001',true);
 IF reply->>'likesCount'<>'1' OR again->>'likesCount'<>'1' OR again->>'replayed'<>'true' THEN RAISE EXCEPTION 'Reaction replay failed'; END IF;
 reply:=public.social_creator_post_comment_action('create','f4530000-0000-4000-8000-000000000001','{"text":"Original synthetic reply","creationKey":"canonical-comment-0001"}');
 again:=public.social_creator_post_comment_action('create','f4530000-0000-4000-8000-000000000001','{"text":"Original synthetic reply","creationKey":"canonical-comment-0001"}');
 IF reply->>'id' IS DISTINCT FROM again->>'id' OR again->>'replayed'<>'true' THEN RAISE EXCEPTION 'Comment replay failed'; END IF;
 PERFORM set_config('test.canonical_comment',reply->>'id',true);
 IF public.social_creator_post_engagement('f4530000-0000-4000-8000-000000000001')->>'commentsCount'<>'1' THEN RAISE EXCEPTION 'Comment count absent'; END IF;
 BEGIN PERFORM public.social_creator_post_comment_action('create','f4530000-0000-4000-8000-000000000001','{"text":"Changed replay body","creationKey":"canonical-comment-0001"}');RAISE EXCEPTION 'Changed retry accepted';EXCEPTION WHEN unique_violation THEN NULL;END;
 BEGIN PERFORM public.social_creator_post_action('create','{"text":"Bypass rights and review","visibility":"public","creationKey":"canonical-bypass-0001"}');RAISE EXCEPTION 'Legacy writer bypassed moderation';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 BEGIN PERFORM public.social_creator_post_like_action('f4530000-0000-4000-8000-000000000003',true);RAISE EXCEPTION 'Unpaid engagement accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM public.social_creator_post_comments_page('f4530000-0000-4000-8000-000000000002');RAISE EXCEPTION 'Private comments exposed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM public.social_creator_post_engagement('f4530000-0000-4000-8000-000000000003');RAISE EXCEPTION 'Unpaid engagement exposed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
SELECT pg_temp.canonical_actor(3);
DO $$ DECLARE report jsonb; BEGIN
 IF jsonb_array_length(public.social_creator_post_comments_page('f4530000-0000-4000-8000-000000000001'))<>1 THEN RAISE EXCEPTION 'Cross-campus student post unavailable'; END IF;
 report:=public.social_creator_post_comment_action('report','f4530000-0000-4000-8000-000000000001',jsonb_build_object('commentId',current_setting('test.canonical_comment'),'reason','Synthetic comment concern'));
 PERFORM set_config('test.canonical_comment_report',report->>'id',true);
 report:=public.social_creator_post_action('report','{"postId":"f4530000-0000-4000-8000-000000000001","reason":"Synthetic original post concern"}');
 PERFORM set_config('test.canonical_post_report',report->>'id',true);
END $$;
RESET ROLE;
INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES ('f4510000-0000-4000-8000-000000000003','f4510000-0000-4000-8000-000000000002');
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 IF jsonb_array_length(public.social_creator_post_comments_page('f4530000-0000-4000-8000-000000000001'))<>0 OR public.social_creator_post_engagement('f4530000-0000-4000-8000-000000000001')->>'commentsCount'<>'0' THEN RAISE EXCEPTION 'Blocked comment or count exposed'; END IF;
END $$;
SELECT pg_temp.canonical_actor(5);
DO $$ BEGIN
 BEGIN PERFORM public.social_creator_post_report_queue();RAISE EXCEPTION 'Unscoped staff read post reports';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM public.social_creator_post_comment_report_queue();RAISE EXCEPTION 'Unscoped staff read comment reports';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
SELECT pg_temp.canonical_actor(1);
DO $$ BEGIN
 IF jsonb_array_length(public.social_creator_post_report_queue())<>0 THEN RAISE EXCEPTION 'Creator reviewing own post report'; END IF;
 BEGIN PERFORM public.social_review_creator_post_report(current_setting('test.canonical_post_report')::uuid,'dismiss','Synthetic self review');RAISE EXCEPTION 'Self review accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
SELECT pg_temp.canonical_actor(4);
DO $$ DECLARE report jsonb; BEGIN
 IF jsonb_array_length(public.social_creator_post_report_queue())<>1 OR jsonb_array_length(public.social_creator_post_comment_report_queue())<>1 THEN RAISE EXCEPTION 'Independent report queues missing'; END IF;
 BEGIN PERFORM public.social_review_creator_post_comment_report(current_setting('test.canonical_comment_report')::uuid,NULL,'Synthetic invalid decision');RAISE EXCEPTION 'Null moderation decision accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 report:=public.social_review_creator_post_comment_report(current_setting('test.canonical_comment_report')::uuid,'hide','Synthetic independent decision');
 IF report->>'status'<>'hidden' THEN RAISE EXCEPTION 'Comment hide unconfirmed'; END IF;
 report:=public.social_review_creator_post_report(current_setting('test.canonical_post_report')::uuid,'hide','Synthetic independent takedown');
 IF report->>'status'<>'hidden' THEN RAISE EXCEPTION 'Post hide unconfirmed'; END IF;
END $$;
SELECT pg_temp.canonical_actor(2);
DO $$ BEGIN
 BEGIN PERFORM public.social_creator_post_engagement('f4530000-0000-4000-8000-000000000001');RAISE EXCEPTION 'Taken-down engagement exposed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT status FROM student_text_private.posts WHERE id='f4530000-0000-4000-8000-000000000001')<>'taken_down' THEN RAISE EXCEPTION 'Takedown did not reach canonical post'; END IF;
END $$;
ROLLBACK;
