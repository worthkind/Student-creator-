\set ON_ERROR_STOP on
BEGIN;
UPDATE auth.users SET email_confirmed_at=coalesce(email_confirmed_at,now()) WHERE id IN ('11111111-1111-4111-8111-111111111111','22222222-2222-4222-8222-222222222222','99999999-9999-4999-8999-999999999999');
INSERT INTO auth.sessions(id,user_id) VALUES
 ('11111111-1111-4111-8111-111111111111','11111111-1111-4111-8111-111111111111'),
 ('22222222-2222-4222-8222-222222222222','22222222-2222-4222-8222-222222222222'),
 ('99999999-9999-4999-8999-999999999999','99999999-9999-4999-8999-999999999999') ON CONFLICT(id) DO NOTHING;
UPDATE public.platform_staff SET role='admin',active=true WHERE user_id='99999999-9999-4999-8999-999999999999';
DELETE FROM public.creator_public_profiles WHERE user_id='11111111-1111-4111-8111-111111111111';
INSERT INTO public.social_creator_posts(id,author_id,institution_id,body,visibility,creation_key)
VALUES('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','22222222-2222-4222-8222-222222222222','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','A public post for comment contract tests','public','creator_post_comment_fixture_1');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true),set_config('request.jwt.claims',jsonb_build_object('sub','11111111-1111-4111-8111-111111111111','role','authenticated','session_id','11111111-1111-4111-8111-111111111111')::text,true);
DO $$ DECLARE created jsonb; replay jsonb; removed jsonb; begin_page jsonb; BEGIN
 IF has_table_privilege(current_user,'public.social_creator_post_comments','SELECT') OR has_table_privilege(current_user,'public.social_creator_post_comments','INSERT') THEN RAISE EXCEPTION 'raw comment table exposed'; END IF;
 created:=public.social_creator_post_comment_action('create','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','{"text":"A useful student comment","creationKey":"creator-comment-key-0001"}');
 replay:=public.social_creator_post_comment_action('create','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','{"text":"A useful student comment","creationKey":"creator-comment-key-0001"}');
 IF created->>'replayed'<>'false' OR replay->>'replayed'<>'true' OR replay->>'id'<>created->>'id' THEN RAISE EXCEPTION 'comment create retry not idempotent'; END IF;
 PERFORM set_config('test.creator_post_comment_id',created->>'id',true);
 removed:=public.social_creator_post_comment_action('create','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','{"text":"Another comment for removal","creationKey":"creator-comment-key-0002"}');
 PERFORM set_config('test.creator_post_comment_remove_id',removed->>'id',true);
 begin_page:=public.social_creator_post_comments_page('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee');
 IF jsonb_array_length(begin_page)<>2 OR begin_page->1->>'body'<>'A useful student comment' OR begin_page->1->>'displayName'<>'Student' THEN RAISE EXCEPTION 'visible comment page or private-identity fallback failed'; END IF;
 BEGIN PERFORM public.social_creator_post_comment_action('create','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','{"text":"Changed content","creationKey":"creator-comment-key-0001"}'); RAISE EXCEPTION 'idempotency conflict accepted'; EXCEPTION WHEN unique_violation THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true),set_config('request.jwt.claims',jsonb_build_object('sub','22222222-2222-4222-8222-222222222222','role','authenticated','session_id','22222222-2222-4222-8222-222222222222')::text,true);
DO $$ DECLARE reported jsonb; removed jsonb; BEGIN
 reported:=public.social_creator_post_comment_action('report','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',jsonb_build_object('commentId',current_setting('test.creator_post_comment_id'),'reason','Synthetic moderation report reason'));
 IF reported->>'id' IS NULL THEN RAISE EXCEPTION 'comment report was not recorded'; END IF;
 removed:=public.social_creator_post_comment_action('remove','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',jsonb_build_object('commentId',current_setting('test.creator_post_comment_remove_id')));
 IF removed->>'removed'<>'true' THEN RAISE EXCEPTION 'creator removal unavailable'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','99999999-9999-4999-8999-999999999999',true),set_config('request.jwt.claims',jsonb_build_object('sub','99999999-9999-4999-8999-999999999999','role','authenticated','session_id','99999999-9999-4999-8999-999999999999')::text,true);
DO $$ DECLARE queue jsonb; reviewed jsonb; BEGIN
 queue:=public.social_creator_post_comment_report_queue();
 IF jsonb_array_length(queue)<>1 OR queue->0->>'body'<>'A useful student comment' THEN RAISE EXCEPTION 'admin comment report queue missing'; END IF;
 reviewed:=public.social_review_creator_post_comment_report((queue->0->>'id')::uuid,'hide','Synthetic moderation decision');
 IF reviewed->>'status'<>'hidden' OR jsonb_array_length(public.social_creator_post_comment_report_queue())<>0 THEN RAISE EXCEPTION 'comment moderation failed'; END IF;
END $$;
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true),set_config('request.jwt.claims',jsonb_build_object('sub','11111111-1111-4111-8111-111111111111','role','authenticated','session_id','11111111-1111-4111-8111-111111111111')::text,true);
DO $$ BEGIN
 IF jsonb_array_length(public.social_creator_post_comments_page('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee'))<>0 THEN RAISE EXCEPTION 'hidden comment remains visible'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
\echo 'PASS: creator-post comment idempotency, visibility, reports, admin moderation and default-deny grants'
