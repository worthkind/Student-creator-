\set ON_ERROR_STOP on
BEGIN;
-- Synthetic isolated production-schema regression. Never run against hosted data.
DO $$ BEGIN
 IF has_function_privilege('anon','public.my_purchase_snapshot()','EXECUTE') OR has_function_privilege('service_role','public.my_purchase_snapshot()','EXECUTE') OR has_function_privilege('anon','public.my_checkout_quote_snapshot(uuid)','EXECUTE') OR has_function_privilege('service_role','public.my_checkout_quote_snapshot(uuid)','EXECUTE') THEN RAISE EXCEPTION 'Finance snapshot privilege leak'; END IF;
 IF NOT has_function_privilege('authenticated','public.my_purchase_snapshot()','EXECUTE') OR NOT has_function_privilege('authenticated','public.my_checkout_quote_snapshot(uuid)','EXECUTE') THEN RAISE EXCEPTION 'Missing authenticated execution'; END IF;
 IF EXISTS(SELECT 1 FROM pg_catalog.pg_proc WHERE oid IN ('public.my_purchase_snapshot()'::regprocedure,'public.my_checkout_quote_snapshot(uuid)'::regprocedure) AND (prosecdef OR provolatile<>'s')) THEN RAISE EXCEPTION 'Finance snapshots must be stable invoker RPCs'; END IF;
END $$;
INSERT INTO auth.users(id,email,email_confirmed_at,is_anonymous) VALUES
 ('f3210000-0000-4000-8000-000000000001','snapshot-creator@example.invalid',now(),false),
 ('f3210000-0000-4000-8000-000000000002','snapshot-buyer@example.invalid',now(),false),
 ('f3210000-0000-4000-8000-000000000003','snapshot-reviewer@example.invalid',now(),false),
 ('f3210000-0000-4000-8000-000000000004','snapshot-other@example.invalid',now(),false);
INSERT INTO auth.sessions(id,user_id,not_after) SELECT id,id,now()+interval '1 hour' FROM auth.users WHERE id::text LIKE 'f3210000-0000-4000-8000-00000000000%';
INSERT INTO public.institutions(id,slug,name) VALUES('f3220000-0000-4000-8000-000000000001','fixture-snapshot-32','Synthetic');
INSERT INTO public.departments(id,institution_id,slug,name) VALUES('f3230000-0000-4000-8000-000000000001','f3220000-0000-4000-8000-000000000001','fixture','Synthetic');
INSERT INTO public.courses(id,institution_id,department_id,code,title) VALUES('f3240000-0000-4000-8000-000000000001','f3220000-0000-4000-8000-000000000001','f3230000-0000-4000-8000-000000000001','SNAP32','Synthetic');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) VALUES
 ('f3210000-0000-4000-8000-000000000001','f3220000-0000-4000-8000-000000000001','Synthetic creator',now()),
 ('f3210000-0000-4000-8000-000000000002','f3220000-0000-4000-8000-000000000001','Synthetic buyer',now()),
 ('f3210000-0000-4000-8000-000000000004','f3220000-0000-4000-8000-000000000001','Synthetic other buyer',now());
INSERT INTO public.content_items(id,creator_id,institution_id,course_id,title,rights_attested_at,creation_key,creation_hash,status,reviewer_id,review_reason,reviewed_at,published_at) VALUES('f3250000-0000-4000-8000-000000000001','f3210000-0000-4000-8000-000000000001','f3220000-0000-4000-8000-000000000001','f3240000-0000-4000-8000-000000000001','Synthetic snapshot content',now(),'fixture-snapshot-32',repeat('a',64),'published','f3210000-0000-4000-8000-000000000003','Synthetic approval',now(),now());
INSERT INTO public.listings(content_id,creator_id,price_kobo) VALUES('f3250000-0000-4000-8000-000000000001','f3210000-0000-4000-8000-000000000001',20000);
CREATE FUNCTION pg_temp.snapshot_actor(_id uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM set_config('request.jwt.claim.sub',_id::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',_id,'role','authenticated','session_id',_id)::text,true);
END $$;
SET LOCAL ROLE authenticated;
SELECT pg_temp.snapshot_actor('f3210000-0000-4000-8000-000000000002');
DO $$ DECLARE p jsonb:=public.my_purchase_snapshot(); q jsonb:=public.my_checkout_quote_snapshot('f3250000-0000-4000-8000-000000000001'); BEGIN
 IF p->>'buyerId' IS DISTINCT FROM 'f3210000-0000-4000-8000-000000000002' OR p->'orders' IS DISTINCT FROM '[]'::jsonb OR p->>'asOf' IS NULL THEN RAISE EXCEPTION 'Empty own history mismatch'; END IF;
 IF q->>'buyerId' IS DISTINCT FROM p->>'buyerId' OR q->>'accessAvailable' IS DISTINCT FROM 'false' OR q->'listings'->0->>'price_kobo' IS DISTINCT FROM '20000' THEN RAISE EXCEPTION 'Active listing quote mismatch'; END IF;
 q:=public.my_checkout_quote_snapshot('f3250000-0000-4000-8000-000000000099');
 IF q->'listings' IS DISTINCT FROM '[]'::jsonb OR q->>'accessAvailable' IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'Unknown content quoted'; END IF;
END $$;
RESET ROLE;
-- Synthetic CI policy only, rolled back. No Paystack traffic or real money.
UPDATE live_finance.runtime_gate SET allow_checkout=true,terms_version='snapshot-fixture-v1',refund_policy_version='fixture-refund-v1',platform_fee_bps=1000,fee_bearer='platform',license_seconds=3600,approved_at=now() WHERE singleton;
DO $$ DECLARE r jsonb; BEGIN
 r:=public.live_create_order('f3210000-0000-4000-8000-000000000002','snapshot-buyer@example.invalid','f3250000-0000-4000-8000-000000000001','snapshot-buyer-key01');
 PERFORM set_config('test.snapshot_order',r->>'order_id',true);PERFORM set_config('test.snapshot_reference',r->>'reference',true);
END $$;
SET LOCAL ROLE authenticated;
SELECT pg_temp.snapshot_actor('f3210000-0000-4000-8000-000000000002');
DO $$ DECLARE p jsonb:=public.my_purchase_snapshot(); BEGIN
 IF jsonb_array_length(p->'orders') IS DISTINCT FROM 1 OR p->'orders'->0->>'id' IS DISTINCT FROM current_setting('test.snapshot_order') OR p->'orders'->0->>'status' IS DISTINCT FROM 'pending' OR p->'orders'->0->'entitlement' IS DISTINCT FROM 'null'::jsonb THEN RAISE EXCEPTION 'Pending order mismatch'; END IF;
END $$;
SELECT pg_temp.snapshot_actor('f3210000-0000-4000-8000-000000000004');
DO $$ BEGIN IF public.my_purchase_snapshot()->'orders' IS DISTINCT FROM '[]'::jsonb THEN RAISE EXCEPTION 'Foreign buyer history leaked'; END IF; END $$;
RESET ROLE;
DO $$ BEGIN PERFORM public.live_apply_charge(current_setting('test.snapshot_reference'),'snapshot_tx_fixture',20000,'NGN','live','snapshot-buyer@example.invalid',100); END $$;
SET LOCAL ROLE authenticated;
SELECT pg_temp.snapshot_actor('f3210000-0000-4000-8000-000000000002');
DO $$ DECLARE p jsonb:=public.my_purchase_snapshot(); q jsonb:=public.my_checkout_quote_snapshot('f3250000-0000-4000-8000-000000000001'); e jsonb; BEGIN
 e:=p->'orders'->0->'entitlement';
 IF p->'orders'->0->>'status' IS DISTINCT FROM 'paid' OR e->>'state' IS DISTINCT FROM 'active' OR e->>'order_id' IS DISTINCT FROM current_setting('test.snapshot_order') OR e->>'buyer_id' IS DISTINCT FROM p->>'buyerId' OR (e->>'expires_at')::timestamptz<=now() THEN RAISE EXCEPTION 'Paid snapshot missing active entitlement'; END IF;
 IF q->>'accessAvailable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Paid quote denies access'; END IF;
END $$;
RESET ROLE;
INSERT INTO public.creator_restrictions(creator_id,viewer_id,deny_view) VALUES('f3210000-0000-4000-8000-000000000001','f3210000-0000-4000-8000-000000000002',true);
SET LOCAL ROLE authenticated;
SELECT pg_temp.snapshot_actor('f3210000-0000-4000-8000-000000000002');
DO $$ DECLARE q jsonb:=public.my_checkout_quote_snapshot('f3250000-0000-4000-8000-000000000001'); BEGIN
 IF q->'listings' IS DISTINCT FROM '[]'::jsonb OR q->>'accessAvailable' IS DISTINCT FROM 'false' OR jsonb_array_length(public.my_purchase_snapshot()->'orders') IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Block must deny quote without erasing history'; END IF;
END $$;
RESET ROLE;
DELETE FROM public.creator_restrictions WHERE creator_id='f3210000-0000-4000-8000-000000000001' AND viewer_id='f3210000-0000-4000-8000-000000000002';
DO $$ DECLARE e jsonb; BEGIN
 IF public.enqueue_live_reversal_event('refund.processed','8032',repeat('c',64))<>'accepted' THEN RAISE EXCEPTION 'Refund intake failed'; END IF;
 e:=public.claim_live_reversal_event();
 IF NOT public.apply_live_refund_event('8032',(e->>'lease')::uuid,'snapshot_tx_fixture',20000) THEN RAISE EXCEPTION 'Refund failed'; END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT pg_temp.snapshot_actor('f3210000-0000-4000-8000-000000000002');
DO $$ DECLARE p jsonb:=public.my_purchase_snapshot(); BEGIN
 IF p->'orders'->0->>'status' IS DISTINCT FROM 'refunded' OR p->'orders'->0->'entitlement'->>'state' IS DISTINCT FROM 'revoked' OR public.my_checkout_quote_snapshot('f3250000-0000-4000-8000-000000000001')->>'accessAvailable' IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'Refund snapshot mismatch'; END IF;
END $$;
RESET ROLE;
UPDATE public.student_profiles SET suspended=true WHERE user_id='f3210000-0000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
SELECT pg_temp.snapshot_actor('f3210000-0000-4000-8000-000000000002');
DO $$ BEGIN IF public.my_purchase_snapshot() IS NOT NULL OR public.my_checkout_quote_snapshot('f3250000-0000-4000-8000-000000000001') IS NOT NULL THEN RAISE EXCEPTION 'Suspended snapshot disclosed'; END IF; END $$;
RESET ROLE;
UPDATE public.student_profiles SET suspended=false WHERE user_id='f3210000-0000-4000-8000-000000000002';
DELETE FROM auth.sessions WHERE id='f3210000-0000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
SELECT pg_temp.snapshot_actor('f3210000-0000-4000-8000-000000000002');
DO $$ BEGIN IF public.my_purchase_snapshot() IS NOT NULL OR public.my_checkout_quote_snapshot('f3250000-0000-4000-8000-000000000001') IS NOT NULL THEN RAISE EXCEPTION 'Revoked session snapshot disclosed'; END IF; END $$;
RESET ROLE;
ROLLBACK;
\echo 'PASS: authenticated invoker finance snapshots, quotes, isolation, settlement, refund and revocation'
