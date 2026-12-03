\set ON_ERROR_STOP on
BEGIN;
UPDATE auth.users SET email_confirmed_at=coalesce(email_confirmed_at,now()) WHERE id IN ('11111111-1111-4111-8111-111111111111','22222222-2222-4222-8222-222222222222');
INSERT INTO auth.sessions(id,user_id) VALUES
 ('11111111-1111-4111-8111-111111111111','11111111-1111-4111-8111-111111111111'),
 ('22222222-2222-4222-8222-222222222222','22222222-2222-4222-8222-222222222222') ON CONFLICT(id) DO NOTHING;
INSERT INTO public.social_creator_posts(id,author_id,institution_id,body,visibility,creation_key)
VALUES('dddddddd-dddd-4ddd-8ddd-dddddddddddd','22222222-2222-4222-8222-222222222222','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','A public post for reaction contract tests','public','creator_post_like_fixture_1');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true),set_config('request.jwt.claims',jsonb_build_object('sub','11111111-1111-4111-8111-111111111111','role','authenticated','session_id','11111111-1111-4111-8111-111111111111')::text,true);
DO $$ DECLARE liked jsonb; replay jsonb; removed jsonb; BEGIN
 IF has_table_privilege(current_user,'public.social_creator_post_likes','SELECT') OR has_table_privilege(current_user,'public.social_creator_post_likes','INSERT') THEN RAISE EXCEPTION 'raw reaction table exposed'; END IF;
 liked:=public.social_creator_post_like_action('dddddddd-dddd-4ddd-8ddd-dddddddddddd',true);
 IF liked->>'liked'<>'true' OR liked->>'likesCount'<>'1' OR liked->>'replayed'<>'false' THEN RAISE EXCEPTION 'like did not return confirmed state'; END IF;
 replay:=public.social_creator_post_like_action('dddddddd-dddd-4ddd-8ddd-dddddddddddd',true);
 IF replay->>'liked'<>'true' OR replay->>'likesCount'<>'1' OR replay->>'replayed'<>'true' THEN RAISE EXCEPTION 'like retry was not idempotent'; END IF;
 removed:=public.social_creator_post_like_action('dddddddd-dddd-4ddd-8ddd-dddddddddddd',false);
 IF removed->>'liked'<>'false' OR removed->>'likesCount'<>'0' THEN RAISE EXCEPTION 'unlike did not confirm zero count'; END IF;
 PERFORM public.social_creator_post_like_action('dddddddd-dddd-4ddd-8ddd-dddddddddddd',true);
END $$;
RESET ROLE;
INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES('11111111-1111-4111-8111-111111111111','22222222-2222-4222-8222-222222222222');
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 BEGIN PERFORM public.social_creator_post_like_action('dddddddd-dddd-4ddd-8ddd-dddddddddddd',false); RAISE EXCEPTION 'blocked viewer could react'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
ROLLBACK;
\echo 'PASS: creator-post likes are idempotent, counted, actor-bound and visibility/block protected'
