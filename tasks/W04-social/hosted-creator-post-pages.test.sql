\set ON_ERROR_STOP on
BEGIN;
INSERT INTO auth.users(id,email_confirmed_at) VALUES('42000000-0000-4000-8000-000000000101',now());
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) VALUES('42000000-0000-4000-8000-000000000101','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Post-only creator',now());
INSERT INTO public.creator_public_profiles(user_id,handle,display_name,bio) VALUES('42000000-0000-4000-8000-000000000101','post_only_creator','Post-only creator','Text portfolio');
INSERT INTO auth.sessions(id,user_id) VALUES
 ('11111111-1111-4111-8111-111111111111','11111111-1111-4111-8111-111111111111'),
 ('22222222-2222-4222-8222-222222222222','22222222-2222-4222-8222-222222222222'),
 ('42000000-0000-4000-8000-000000000101','42000000-0000-4000-8000-000000000101') ON CONFLICT(id) DO NOTHING;
UPDATE auth.users SET email_confirmed_at=coalesce(email_confirmed_at,now()) WHERE id IN ('11111111-1111-4111-8111-111111111111','22222222-2222-4222-8222-222222222222');
INSERT INTO public.social_creator_posts(id,author_id,institution_id,body,visibility,creation_key,created_at) VALUES
 ('42000000-0000-4000-8000-000000000201','42000000-0000-4000-8000-000000000101','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Public portfolio entry','public','post_page_public_key_01',now()),
 ('42000000-0000-4000-8000-000000000202','42000000-0000-4000-8000-000000000101','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Campus portfolio entry','campus','post_page_campus_key_1',now()-interval '1 second');
SET LOCAL ROLE anon;
DO $$ BEGIN
 IF (SELECT count(*) FROM public.creator_public_profiles WHERE user_id='42000000-0000-4000-8000-000000000101')<>1 THEN RAISE EXCEPTION 'public alias missing for active public text creator'; END IF;
 IF has_table_privilege(current_user,'public.social_creator_posts','SELECT') THEN RAISE EXCEPTION 'anonymous raw post access granted'; END IF;
END $$;
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true),set_config('request.jwt.claims',jsonb_build_object('sub','11111111-1111-4111-8111-111111111111','role','authenticated','session_id','11111111-1111-4111-8111-111111111111')::text,true);
DO $$ DECLARE first_page jsonb; second_page jsonb; BEGIN
 first_page:=public.social_creator_post_author_page('42000000-0000-4000-8000-000000000101',NULL,NULL,1);
 IF jsonb_array_length(first_page)<>1 OR first_page->0->>'creatorId'<>'42000000-0000-4000-8000-000000000101' THEN RAISE EXCEPTION 'eligible student could not read creator profile posts'; END IF;
 second_page:=public.social_creator_post_author_page('42000000-0000-4000-8000-000000000101',(first_page->0->>'publishedAt')::timestamptz,(first_page->0->>'id')::uuid,1);
 IF jsonb_array_length(second_page)<>1 OR second_page->0->>'id'=first_page->0->>'id' THEN RAISE EXCEPTION 'stable creator-post pagination failed'; END IF;
END $$;
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true),set_config('request.jwt.claims',jsonb_build_object('sub','22222222-2222-4222-8222-222222222222','role','authenticated','session_id','22222222-2222-4222-8222-222222222222')::text,true);
DO $$ BEGIN IF jsonb_array_length(public.social_creator_post_author_page('42000000-0000-4000-8000-000000000101'))<>1 THEN RAISE EXCEPTION 'campus-only post leaked across institutions'; END IF; END $$;
RESET ROLE;
INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES('22222222-2222-4222-8222-222222222222','42000000-0000-4000-8000-000000000101');
SET LOCAL ROLE authenticated;
DO $$ BEGIN IF jsonb_array_length(public.social_creator_post_author_page('42000000-0000-4000-8000-000000000101'))<>0 THEN RAISE EXCEPTION 'blocked creator profile bypassed visibility'; END IF; END $$;
RESET ROLE;
ROLLBACK;
\echo 'PASS: post-only public profile, verified-reader page, stable cursor, campus privacy and blocks'
