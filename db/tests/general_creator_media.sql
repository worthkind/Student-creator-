\set ON_ERROR_STOP on
BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at,is_anonymous) VALUES
 ('f3610000-0000-4000-8000-000000000001','general-creator@example.invalid',now(),false),
 ('f3610000-0000-4000-8000-000000000002','general-viewer@example.invalid',now(),false),
 ('f3610000-0000-4000-8000-000000000003','general-pending@example.invalid',now(),false),
 ('f3610000-0000-4000-8000-000000000004','general-reviewer@example.invalid',now(),false);
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE 'f3610000-%';
INSERT INTO public.institutions(id,slug,name) VALUES('f3620000-0000-4000-8000-000000000001','general-media-fixture','Synthetic campus');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) SELECT id,'f3620000-0000-4000-8000-000000000001','Synthetic student',
 CASE WHEN id='f3610000-0000-4000-8000-000000000003' THEN NULL ELSE now() END FROM auth.users WHERE id::text LIKE 'f3610000-%';
INSERT INTO public.creator_public_profiles(user_id,handle,display_name) VALUES('f3610000-0000-4000-8000-000000000001','general_media_creator','Original creator');
DO $$ BEGIN
 IF public.general_media_available() THEN RAISE EXCEPTION 'General media enabled by migration'; END IF;
 IF has_table_privilege('service_role','student_catalog_private.general_media_activation','UPDATE')
 OR has_function_privilege('authenticated','public.general_media_available()','EXECUTE')
 OR has_function_privilege('authenticated','public.authorized_mux_live_playback(uuid,uuid)','EXECUTE') THEN RAISE EXCEPTION 'Activation or signing privilege leak'; END IF;
 BEGIN
 INSERT INTO public.content_items(creator_id,institution_id,title,rights_attested_at,creation_key,creation_hash)
 VALUES('f3610000-0000-4000-8000-000000000001','f3620000-0000-4000-8000-000000000001','General disabled',now(),'general-disabled-01',repeat('a',64));
 RAISE EXCEPTION 'Disabled general draft accepted';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
END $$;
UPDATE student_catalog_private.general_media_activation SET enabled=true;
INSERT INTO public.content_items(id,creator_id,institution_id,title,rights_attested_at,creation_key,creation_hash,content_format,status,reviewer_id,review_reason,reviewed_at,published_at)
 SELECT ('f3630000-0000-4000-8000-'||lpad(number::text,12,'0'))::uuid,'f3610000-0000-4000-8000-000000000001',
 'f3620000-0000-4000-8000-000000000001','Original general story '||number,now(),'general-fixture-'||number,repeat('a',64),
 CASE WHEN number=2 THEN 'short' ELSE 'video' END,CASE WHEN number=3 THEN 'draft' ELSE 'published' END,
 CASE WHEN number<>3 THEN 'f3610000-0000-4000-8000-000000000004'::uuid END,
 CASE WHEN number<>3 THEN 'Independent synthetic review' END,CASE WHEN number<>3 THEN now() END,CASE WHEN number<>3 THEN now() END
 FROM generate_series(1,4) number;
INSERT INTO public.mux_video_uploads(content_id,creator_id,state,upload_id,asset_id,playback_id)
 SELECT id,creator_id,'ready','general_upload_'||right(id::text,1),'general_asset_'||right(id::text,1),'general_playback_'||right(id::text,1)
 FROM public.content_items WHERE id::text LIKE 'f3630000-%';
INSERT INTO public.content_assets(content_id,private_object_key,mime_type,bytes,processing_status,scan_verdict)
 SELECT id,'private/mux/general_asset_'||right(id::text,1),'video/mp4',100,'ready','clean'
 FROM public.content_items WHERE id::text LIKE 'f3630000-%' AND id<>'f3630000-0000-4000-8000-000000000004';
INSERT INTO public.listings(content_id,creator_id,price_kobo) VALUES('f3630000-0000-4000-8000-000000000002','f3610000-0000-4000-8000-000000000001',20000);
CREATE FUNCTION pg_temp.general_actor(_id uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM set_config('request.jwt.claim.sub',coalesce(_id::text,''),true);
 PERFORM set_config('request.jwt.claims',CASE WHEN _id IS NULL THEN '{"role":"anon"}' ELSE jsonb_build_object('sub',_id,'role','authenticated','session_id',_id)::text END,true);
END $$;
SET LOCAL ROLE anon;
SELECT pg_temp.general_actor(NULL);
DO $$ BEGIN
 IF (SELECT count(*) FROM public.content_items WHERE id::text LIKE 'f3630000-%')<>3 THEN RAISE EXCEPTION 'Public general metadata or private draft boundary wrong'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.creator_public_profiles WHERE handle='general_media_creator') THEN RAISE EXCEPTION 'General creator profile absent'; END IF;
END $$;
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT pg_temp.general_actor('f3610000-0000-4000-8000-000000000002');
DO $$ DECLARE result jsonb; BEGIN
 IF NOT public.can_view_published_content('f3630000-0000-4000-8000-000000000001') OR public.can_view_published_content('f3630000-0000-4000-8000-000000000002') THEN RAISE EXCEPTION 'Free/paid general access boundary wrong'; END IF;
 IF public.my_checkout_quote_snapshot('f3630000-0000-4000-8000-000000000002')->'listings'->0->>'price_kobo' IS DISTINCT FROM '20000' THEN RAISE EXCEPTION 'General short quote missing'; END IF;
 result:=public.social_discover('all','Original general',NULL,NULL,NULL,60);
 IF jsonb_array_length(result)<>3 THEN RAISE EXCEPTION 'General discovery or draft boundary wrong: %',result; END IF;
 result:=public.social_discover_with_posts('all','Original general',NULL,NULL,NULL,60);
 IF jsonb_array_length(result)<>3 THEN RAISE EXCEPTION 'Mixed discovery dropped general media'; END IF;
 IF public.social_like_action('f3630000-0000-4000-8000-000000000001',true)->>'liked' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'General like failed'; END IF;
 IF public.social_bookmark_action('f3630000-0000-4000-8000-000000000001',true)->>'bookmarked' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'General bookmark failed'; END IF;
 IF public.social_follow_action('f3610000-0000-4000-8000-000000000001',true)->>'following' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'General follow failed'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF public.authorized_mux_live_playback('f3610000-0000-4000-8000-000000000002','f3630000-0000-4000-8000-000000000001')->>'playbackPolicy' IS DISTINCT FROM 'signed' THEN RAISE EXCEPTION 'General playback missing'; END IF;
 IF public.authorized_mux_live_playback('f3610000-0000-4000-8000-000000000002','f3630000-0000-4000-8000-000000000002') IS NOT NULL
 OR public.authorized_mux_live_playback('f3610000-0000-4000-8000-000000000002','f3630000-0000-4000-8000-000000000003') IS NOT NULL
 OR public.authorized_mux_live_playback('f3610000-0000-4000-8000-000000000002','f3630000-0000-4000-8000-000000000004') IS NOT NULL
 OR public.authorized_mux_live_playback('f3610000-0000-4000-8000-000000000003','f3630000-0000-4000-8000-000000000001') IS NOT NULL THEN RAISE EXCEPTION 'Unpaid/private/unscanned/unverified playback accepted'; END IF;
END $$;
INSERT INTO public.content_items(id,creator_id,institution_id,title,rights_attested_at,creation_key,creation_hash,status)
 VALUES('f3630000-0000-4000-8000-000000000005','f3610000-0000-4000-8000-000000000001','f3620000-0000-4000-8000-000000000001','General upload pipeline',now(),'general-upload-pipeline',repeat('b',64),'draft');
DO $$ DECLARE source jsonb; lease jsonb; dispatch jsonb; source_id uuid; reservation uuid; BEGIN
 source:=public.reserve_live_media_source('f3610000-0000-4000-8000-000000000001','f3630000-0000-4000-8000-000000000005','video/mp4',100,repeat('b',64));
 source_id:=(source->>'id')::uuid;
 IF source_id IS NULL OR source->>'state' IS DISTINCT FROM 'reserved' THEN RAISE EXCEPTION 'General quarantine reservation failed'; END IF;
 IF public.reserve_live_media_source('f3610000-0000-4000-8000-000000000002','f3630000-0000-4000-8000-000000000005','video/mp4',100,repeat('b',64)) IS NOT NULL THEN RAISE EXCEPTION 'Cross-owner general upload'; END IF;
 IF public.reserve_live_media_source('f3610000-0000-4000-8000-000000000001','f3630000-0000-4000-8000-000000000005','video/mp4',100,repeat('b',64))->>'id' IS DISTINCT FROM source_id::text THEN RAISE EXCEPTION 'General source replay changed identity'; END IF;
 IF NOT public.queue_live_media_source('f3610000-0000-4000-8000-000000000001','f3630000-0000-4000-8000-000000000005',source_id) THEN RAISE EXCEPTION 'General upload queue failed'; END IF;
 lease:=public.claim_live_media_source();
 IF lease->>'id' IS DISTINCT FROM source_id::text OR lease->>'leaseId' IS NULL THEN RAISE EXCEPTION 'General scanner lease missing'; END IF;
 IF public.begin_live_media_dispatch(source_id,(lease->>'leaseId')::uuid,repeat('a',64),'ClamAV fixture') IS NOT NULL THEN RAISE EXCEPTION 'General mismatched scan digest accepted'; END IF;
 dispatch:=public.begin_live_media_dispatch(source_id,(lease->>'leaseId')::uuid,repeat('b',64),'ClamAV fixture');
 reservation:=(dispatch->>'reservationId')::uuid;
 IF reservation IS NULL THEN RAISE EXCEPTION 'General exact-byte scan dispatch failed'; END IF;
 PERFORM public.apply_mux_live_snapshot(reservation,'general_upload_pipeline',NULL,NULL,'waiting');
 PERFORM public.apply_mux_live_snapshot(reservation,'general_upload_pipeline','general_asset_pipeline','general_playback_pipeline','ready');
 IF EXISTS(SELECT 1 FROM public.content_assets WHERE content_id='f3630000-0000-4000-8000-000000000005') THEN RAISE EXCEPTION 'General provider-ready bypassed scanner completion'; END IF;
 IF NOT public.finish_live_media_dispatch(source_id,(lease->>'leaseId')::uuid,'general_upload_pipeline') THEN RAISE EXCEPTION 'General scanner completion failed'; END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT pg_temp.general_actor('f3610000-0000-4000-8000-000000000001');
DO $$ BEGIN
 IF public.edit_creator_draft('f3630000-0000-4000-8000-000000000005','Edited original story','','Public preview',true)->>'title' IS DISTINCT FROM 'Edited original story' THEN RAISE EXCEPTION 'General metadata edit failed'; END IF;
 IF public.creator_draft_format('f3630000-0000-4000-8000-000000000005','short')->>'format' IS DISTINCT FROM 'short' THEN RAISE EXCEPTION 'General short format failed'; END IF;
END $$;
SELECT pg_temp.general_actor('f3610000-0000-4000-8000-000000000002');
DO $$ BEGIN
 BEGIN PERFORM public.edit_creator_draft('f3630000-0000-4000-8000-000000000005','Foreign edit','','',true);RAISE EXCEPTION 'Foreign draft edit accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
RESET ROLE;
UPDATE public.content_items SET status='in_review' WHERE id='f3630000-0000-4000-8000-000000000005';
UPDATE public.content_items SET status='published',reviewer_id='f3610000-0000-4000-8000-000000000004',review_reason='Independent synthetic review',reviewed_at=now(),published_at=now() WHERE id='f3630000-0000-4000-8000-000000000005';
DO $$ BEGIN
 IF public.authorized_mux_live_playback('f3610000-0000-4000-8000-000000000002','f3630000-0000-4000-8000-000000000005')->>'playbackPolicy' IS DISTINCT FROM 'signed' THEN RAISE EXCEPTION 'General scanned published playback failed'; END IF;
 BEGIN UPDATE public.content_items SET institution_id='f3620000-0000-4000-8000-000000000099' WHERE id='f3630000-0000-4000-8000-000000000005';RAISE EXCEPTION 'Published general context changed';EXCEPTION WHEN check_violation THEN NULL;END;
END $$;
UPDATE live_finance.runtime_gate SET allow_checkout=true,terms_version='general-fixture',refund_policy_version='general-fixture',platform_fee_bps=1000,fee_bearer='platform',license_seconds=3600,approved_at=now() WHERE singleton;
DO $$ DECLARE result jsonb; BEGIN
 result:=public.live_create_order('f3610000-0000-4000-8000-000000000002','general-viewer@example.invalid','f3630000-0000-4000-8000-000000000002','general-checkout-01');
 PERFORM set_config('test.general_reference',result->>'reference',true);
END $$;
DO $$ BEGIN
 PERFORM public.live_apply_charge(current_setting('test.general_reference'),'general_transaction_fixture',20000,'NGN','live','general-viewer@example.invalid',100);
END $$;
DO $$ BEGIN
 IF public.authorized_mux_live_playback('f3610000-0000-4000-8000-000000000002','f3630000-0000-4000-8000-000000000002')->>'entitlementExpiresAt' IS NULL THEN RAISE EXCEPTION 'Paid general access missing authoritative expiry'; END IF;
END $$;
DO $$ BEGIN
 BEGIN
 UPDATE public.entitlements SET expires_at=now()-interval '1 second' WHERE content_id='f3630000-0000-4000-8000-000000000002';
 RAISE EXCEPTION 'Paid license expiry was mutable';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
INSERT INTO public.orders(id,buyer_id,listing_id,content_id,creator_id,idempotency_key,amount_kobo,platform_fee_bps,platform_fee_kobo,creator_gross_share_kobo,environment,status,paid_at)
 SELECT 'f3640000-0000-4000-8000-000000000001','f3610000-0000-4000-8000-000000000004',id,content_id,creator_id,'general-expired-history',price_kobo,1000,2000,18000,'live','paid',now()-interval '2 hours'
 FROM public.listings WHERE content_id='f3630000-0000-4000-8000-000000000002';
INSERT INTO public.entitlements(buyer_id,content_id,order_id,expires_at)
 VALUES('f3610000-0000-4000-8000-000000000004','f3630000-0000-4000-8000-000000000002','f3640000-0000-4000-8000-000000000001',now()-interval '1 second');
DO $$ BEGIN
 IF public.authorized_mux_live_playback('f3610000-0000-4000-8000-000000000004','f3630000-0000-4000-8000-000000000002') IS NOT NULL THEN RAISE EXCEPTION 'Expired general entitlement accepted'; END IF;
END $$;
INSERT INTO public.creator_restrictions(creator_id,viewer_id,deny_view) VALUES('f3610000-0000-4000-8000-000000000001','f3610000-0000-4000-8000-000000000002',true);
DO $$ BEGIN
 IF public.authorized_mux_live_playback('f3610000-0000-4000-8000-000000000002','f3630000-0000-4000-8000-000000000001') IS NOT NULL THEN RAISE EXCEPTION 'Blocked general signed playback accepted'; END IF;
END $$;
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM public.content_items WHERE id::text LIKE 'f3630000-%') OR jsonb_array_length(public.social_discover('all','Original general',NULL,NULL,NULL,60))<>0 THEN RAISE EXCEPTION 'Blocked general metadata exposed'; END IF;
 IF public.can_view_published_content('f3630000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Blocked general access accepted'; END IF;
END $$;
RESET ROLE;
DELETE FROM public.creator_restrictions WHERE creator_id='f3610000-0000-4000-8000-000000000001';
DELETE FROM auth.sessions WHERE id='f3610000-0000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM public.content_items WHERE id::text LIKE 'f3630000-%') OR public.can_view_published_content('f3630000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Revoked session read general content'; END IF;
END $$;
RESET ROLE;
UPDATE public.institutions SET active=false WHERE id='f3620000-0000-4000-8000-000000000001';
DO $$ BEGIN
 IF public.authorized_mux_live_playback('f3610000-0000-4000-8000-000000000001','f3630000-0000-4000-8000-000000000001') IS NOT NULL THEN RAISE EXCEPTION 'Inactive institution signed playback'; END IF;
END $$;
UPDATE public.institutions SET active=true WHERE id='f3620000-0000-4000-8000-000000000001';
UPDATE student_catalog_private.general_media_activation SET enabled=false;
DO $$ BEGIN
 IF public.authorized_mux_live_playback('f3610000-0000-4000-8000-000000000001','f3630000-0000-4000-8000-000000000001') IS NOT NULL THEN RAISE EXCEPTION 'Disabled general signed playback'; END IF;
 IF public.reserve_live_media_source('f3610000-0000-4000-8000-000000000001','f3630000-0000-4000-8000-000000000003','video/mp4',100,repeat('c',64)) IS NOT NULL THEN RAISE EXCEPTION 'Disabled general source reserved'; END IF;
END $$;
UPDATE public.content_items SET status='taken_down' WHERE id='f3630000-0000-4000-8000-000000000001';
ROLLBACK;
