\set ON_ERROR_STOP on
BEGIN;
-- All IDs and content below are synthetic. Roll back the whole contract.
INSERT INTO auth.users(id,email_confirmed_at,is_anonymous) VALUES
 ('f3510000-0000-4000-8000-000000000001',now(),false),('f3510000-0000-4000-8000-000000000002',now(),false),
 ('f3510000-0000-4000-8000-000000000003',now(),false),('f3510000-0000-4000-8000-000000000004',now(),false);
UPDATE auth.users SET email=CASE id WHEN 'f3510000-0000-4000-8000-000000000001' THEN 'paid-text-creator@example.invalid' WHEN 'f3510000-0000-4000-8000-000000000002' THEN 'paid-text-buyer@example.invalid' WHEN 'f3510000-0000-4000-8000-000000000003' THEN 'paid-text-pending@example.invalid' ELSE 'paid-text-reviewer@example.invalid' END WHERE id::text LIKE 'f3510000-0000-4000-8000-00000000000%';
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE 'f3510000-0000-4000-8000-00000000000%';
INSERT INTO public.institutions(id,slug,name) VALUES('f3520000-0000-4000-8000-000000000001','paid-text-fixture','Synthetic campus');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) VALUES
 ('f3510000-0000-4000-8000-000000000001','f3520000-0000-4000-8000-000000000001','Creator fixture',now()),
 ('f3510000-0000-4000-8000-000000000002','f3520000-0000-4000-8000-000000000001','Viewer fixture',now()),
 ('f3510000-0000-4000-8000-000000000003','f3520000-0000-4000-8000-000000000001','Unverified fixture',NULL);
INSERT INTO public.creator_public_profiles(user_id,handle,display_name) VALUES
 ('f3510000-0000-4000-8000-000000000001','paid_text_creator','Creator fixture'),
 ('f3510000-0000-4000-8000-000000000002','paid_text_viewer','Viewer fixture'),
 ('f3510000-0000-4000-8000-000000000003','paid_text_pending','Pending fixture');
-- Deliberate dual-role fixture to prove that a staff creator cannot self-approve.
INSERT INTO public.platform_staff(user_id,role,active) VALUES
 ('f3510000-0000-4000-8000-000000000001','moderator',true),('f3510000-0000-4000-8000-000000000004','moderator',true);
INSERT INTO public.governance_staff_role_grants(user_id,role) VALUES
 ('f3510000-0000-4000-8000-000000000001','content_moderator'),('f3510000-0000-4000-8000-000000000004','content_moderator');
CREATE FUNCTION pg_temp.actor(_id uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM set_config('request.jwt.claim.sub',coalesce(_id::text,''),true);
 PERFORM set_config('request.jwt.claims',CASE WHEN _id IS NULL THEN '{"role":"anon"}' ELSE jsonb_build_object('sub',_id,'role','authenticated','session_id',_id)::text END,true);
END $$;
CREATE FUNCTION pg_temp.expect_denied(_input jsonb,_code text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM public.creator_text_post_command(_input);
 RAISE EXCEPTION 'unexpected success for action %',_input->>'action';
EXCEPTION WHEN OTHERS THEN IF SQLSTATE<>_code THEN RAISE; END IF;
END $$;
CREATE FUNCTION pg_temp.creation(_key text,_visibility text) RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('action','create','key',_key,'title','Synthetic campus art','body','Synthetic hidden manuscript','category','projects','visibility',_visibility,'rightsAttested',true);
$$;
CREATE FUNCTION pg_temp.target(_action text,_key text,_version integer,_id text DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('action',_action,'key',_key,'id',coalesce(_id,current_setting('test.text_post_id')),'version',_version)
  || CASE WHEN _action IN ('approve','reject','remove') THEN jsonb_build_object('reason','Synthetic decision reason') ELSE '{}'::jsonb END;
$$;
-- Exercise only in a disposable database. The entire fixture rolls back.
DO $$ BEGIN
 IF (SELECT commerce_enabled FROM student_text_private.activation WHERE singleton) THEN RAISE EXCEPTION 'Paid text enabled by default'; END IF;
 IF has_function_privilege('authenticated','student_text_private.body_allowed(uuid,uuid)','EXECUTE') OR has_function_privilege('authenticated','public.live_create_order(uuid,text,uuid,text)','EXECUTE') THEN RAISE EXCEPTION 'Unsafe direct commerce privilege'; END IF;
END $$;
UPDATE student_text_private.activation SET enabled=true WHERE singleton;
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f3510000-0000-4000-8000-000000000001');
SELECT pg_temp.expect_denied(pg_temp.creation('paid-disabled-key01','public')||'{"priceKobo":20000}','55000');
RESET ROLE;
UPDATE student_text_private.activation SET commerce_enabled=true WHERE singleton;
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f3510000-0000-4000-8000-000000000001');
SELECT pg_temp.expect_denied(pg_temp.creation('paid-private-key001','private')||'{"priceKobo":20000}','22023');
SELECT pg_temp.expect_denied(pg_temp.creation('paid-invalid-key001','public')||'{"priceKobo":19999}','22023');
SELECT set_config('test.text_post_id',public.creator_text_post_command(pg_temp.creation('paid-create-key001','public')||'{"priceKobo":20000}')->>'id',true);
SELECT public.creator_text_post_command(pg_temp.target('submit','paid-submit-key001',1));
SELECT pg_temp.expect_denied(pg_temp.target('approve','paid-self-approve01',2),'42501');
SELECT pg_temp.actor('f3510000-0000-4000-8000-000000000004');
DO $$ DECLARE q jsonb; BEGIN
 q:=public.creator_text_post_command('{"action":"queue"}');
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(q) x WHERE x->>'id'=current_setting('test.text_post_id') AND x->>'priceKobo'='20000' AND x->>'body'='Synthetic hidden manuscript') THEN RAISE EXCEPTION 'Reviewer cannot see exact body and price'; END IF;
END $$;
SELECT public.creator_text_post_command(pg_temp.target('approve','paid-approve-key01',2));
RESET ROLE;
DO $$ DECLARE c uuid:=current_setting('test.text_post_id')::uuid; BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.content_items WHERE id=c AND text_post_id=c AND course_id IS NULL AND topic_id IS NULL AND content_format='text' AND status='published' AND description='' AND preview_text='') THEN RAISE EXCEPTION 'Canonical text commerce target missing or body leaked'; END IF;
 IF (SELECT count(*) FROM public.listings WHERE content_id=c AND state='active' AND price_kobo=20000)<>1 THEN RAISE EXCEPTION 'Canonical listing missing'; END IF;
 BEGIN UPDATE public.listings SET price_kobo=30000 WHERE content_id=c; RAISE EXCEPTION 'Published price was mutable'; EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN UPDATE public.content_items SET title='Changed title' WHERE id=c; RAISE EXCEPTION 'Catalog metadata was mutable'; EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
CREATE FUNCTION pg_temp.paid_read() RETURNS jsonb LANGUAGE sql AS $$ SELECT public.creator_text_post_command(jsonb_build_object('action','discover','postId',current_setting('test.text_post_id'),'limit',1)) $$;
SET LOCAL ROLE anon;
SELECT pg_temp.actor(NULL);
DO $$ DECLARE r jsonb:=pg_temp.paid_read(); BEGIN
 IF jsonb_array_length(r)<>1 OR r->0->>'priceKobo'<>'20000' OR r->0->>'accessAvailable'<>'false' OR r->0 ? 'body' THEN RAISE EXCEPTION 'Guest preview leaked body'; END IF;
END $$;
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f3510000-0000-4000-8000-000000000002');
DO $$ DECLARE r jsonb:=pg_temp.paid_read(); BEGIN
 IF jsonb_array_length(r)<>1 OR r->0->>'accessAvailable'<>'false' OR r->0 ? 'body' THEN RAISE EXCEPTION 'Unpaid viewer sees paid body'; END IF;
 IF jsonb_array_length(public.creator_text_post_command('{"action":"discover","q":"hidden manuscript"}'))<>0 THEN RAISE EXCEPTION 'Unpaid search leaks body'; END IF;
 IF EXISTS(SELECT 1 FROM public.content_items WHERE id=current_setting('test.text_post_id')::uuid) THEN RAISE EXCEPTION 'Legacy catalog exposes text shadow'; END IF;
END $$;
RESET ROLE;
-- Synthetic CI-only terms; no real provider or founder policy is configured.
UPDATE live_finance.runtime_gate SET allow_checkout=true,terms_version='fixture-paid-text-v1',refund_policy_version='fixture-refund-v1',platform_fee_bps=1000,fee_bearer='platform',license_seconds=3600,approved_at=now() WHERE singleton;
DO $$ DECLARE b uuid:='f3510000-0000-4000-8000-000000000002'; c uuid:=current_setting('test.text_post_id')::uuid; o jsonb; ref text; oid uuid; e jsonb;
BEGIN
 IF public.reserve_live_paystack_checkout(b,c,'paid-text-order-key01','wrong-terms') IS NOT NULL THEN RAISE EXCEPTION 'Unaccepted terms'; END IF;
 o:=public.reserve_live_paystack_checkout(b,c,'paid-text-order-key01','fixture-paid-text-v1');ref:=o->>'reference';oid:=(o->>'orderId')::uuid;
 IF o->>'create' IS DISTINCT FROM 'true' OR o->>'domain' IS DISTINCT FROM 'live' OR ref !~ '^lc_[0-9a-f]{32}$' OR (o->>'amountKobo')::bigint<>20000 THEN RAISE EXCEPTION 'Canonical order invalid'; END IF;
 IF public.reserve_live_paystack_checkout(b,c,'paid-text-order-key01','fixture-paid-text-v1')->>'create' IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'Duplicate checkout initialization'; END IF;
 IF NOT public.finish_live_paystack_checkout(oid,'https://checkout.paystack.com/fixture-paid-text') THEN RAISE EXCEPTION 'Canonical checkout not initialized'; END IF;
 IF NOT public.live_paystack_can_return(b,ref,'fixture-paid-text-v1') THEN RAISE EXCEPTION 'Canonical checkout not ready'; END IF;
 IF public.record_live_paystack_charge(ref,'paid_text_tx_fixture',repeat('a',64))<>'accepted' OR public.record_live_paystack_charge(ref,'paid_text_tx_fixture',repeat('a',64))<>'duplicate' THEN RAISE EXCEPTION 'Inbox replay mismatch'; END IF;
 e:=public.claim_live_paystack_charge();
 IF EXISTS(SELECT 1 FROM public.entitlements WHERE order_id=oid) THEN RAISE EXCEPTION 'Unverified webhook granted access'; END IF;
 IF public.settle_live_paystack_charge(e->>'key',gen_random_uuid(),'paid_text_tx_fixture',20000,100) THEN RAISE EXCEPTION 'Wrong lease accepted'; END IF;
 BEGIN PERFORM public.live_apply_charge(ref,'paid_text_tx_fixture',20001,'NGN','live','paid-text-buyer@example.invalid',100); RAISE EXCEPTION 'Wrong amount accepted'; EXCEPTION WHEN check_violation THEN NULL; END;
 UPDATE student_text_private.activation SET commerce_enabled=false WHERE singleton;
 IF public.live_paystack_can_return(b,ref,'fixture-paid-text-v1') THEN RAISE EXCEPTION 'Paid-text gate failed to close'; END IF;
 IF NOT public.settle_live_paystack_charge(e->>'key',(e->>'leaseId')::uuid,'paid_text_tx_fixture',20000,100) THEN RAISE EXCEPTION 'Canonical settlement failed after gate closure'; END IF;
 IF (SELECT count(*) FROM live_finance.journal WHERE order_id=oid)<>4 OR NOT EXISTS(SELECT 1 FROM public.entitlements x JOIN public.orders y ON y.id=x.order_id WHERE x.order_id=oid AND x.state='active' AND x.expires_at=y.paid_at+interval '1 hour') THEN RAISE EXCEPTION 'Canonical journal/entitlement absent'; END IF;
 PERFORM set_config('test.paid_text_order',oid::text,true);PERFORM set_config('test.paid_text_ref',ref,true);
END $$;
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f3510000-0000-4000-8000-000000000002');
DO $$ DECLARE r jsonb:=pg_temp.paid_read(); BEGIN
 IF jsonb_array_length(r)<>1 OR r->0->>'accessAvailable'<>'true' OR r->0->>'body'<>'Synthetic hidden manuscript' THEN RAISE EXCEPTION 'Paid viewer missing verified access'; END IF;
END $$;
RESET ROLE;
-- Closing new sales does not revoke existing purchases. Blocks and reversals do.
INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES('f3510000-0000-4000-8000-000000000002','f3510000-0000-4000-8000-000000000001');
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f3510000-0000-4000-8000-000000000002');
DO $$ BEGIN IF jsonb_array_length(pg_temp.paid_read())<>0 THEN RAISE EXCEPTION 'Contact-blocked paid text body exposed'; END IF; END $$;
RESET ROLE;
DELETE FROM public.social_contact_blocks WHERE blocker_id='f3510000-0000-4000-8000-000000000002' AND blocked_id='f3510000-0000-4000-8000-000000000001';
INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES('f3510000-0000-4000-8000-000000000001','f3510000-0000-4000-8000-000000000002');
SET LOCAL ROLE authenticated;
DO $$ BEGIN IF jsonb_array_length(pg_temp.paid_read())<>0 THEN RAISE EXCEPTION 'Creator contact block failed to hide paid body'; END IF; END $$;
RESET ROLE;
DELETE FROM public.social_contact_blocks WHERE blocker_id='f3510000-0000-4000-8000-000000000001' AND blocked_id='f3510000-0000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
DO $$ DECLARE result jsonb:=pg_temp.paid_read(); BEGIN IF result->0->>'body'<>'Synthetic hidden manuscript' THEN RAISE EXCEPTION 'Unblocking lost valid paid access'; END IF; END $$;
RESET ROLE;
INSERT INTO public.creator_restrictions(creator_id,viewer_id,deny_view) VALUES('f3510000-0000-4000-8000-000000000001','f3510000-0000-4000-8000-000000000002',true);
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f3510000-0000-4000-8000-000000000002');
DO $$ BEGIN IF jsonb_array_length(pg_temp.paid_read())<>0 THEN RAISE EXCEPTION 'Blocked buyer sees body'; END IF; END $$;
RESET ROLE;
DELETE FROM public.creator_restrictions WHERE creator_id='f3510000-0000-4000-8000-000000000001' AND viewer_id='f3510000-0000-4000-8000-000000000002';
DO $$ DECLARE e jsonb; oid uuid:=current_setting('test.paid_text_order')::uuid; BEGIN
 IF public.enqueue_live_reversal_event('refund.processed','7351',repeat('c',64))<>'accepted' THEN RAISE EXCEPTION 'Refund intake failed'; END IF;
 e:=public.claim_live_reversal_event();
 IF NOT public.apply_live_refund_event('7351',(e->>'lease')::uuid,'paid_text_tx_fixture',20000) THEN RAISE EXCEPTION 'Canonical reversal failed'; END IF;
 IF (SELECT state FROM public.entitlements WHERE order_id=oid)<>'revoked' OR (SELECT count(*) FROM live_finance.journal WHERE order_id=oid)<>7 THEN RAISE EXCEPTION 'Reversal journal or entitlement mismatch'; END IF;
 IF (public.live_apply_charge(current_setting('test.paid_text_ref'),'paid_text_tx_fixture',20000,'NGN','live','paid-text-buyer@example.invalid',100)->>'replayed') IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Receipt replay failed'; END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT pg_temp.actor('f3510000-0000-4000-8000-000000000002');
DO $$ DECLARE r jsonb:=pg_temp.paid_read(); BEGIN IF r->0->>'accessAvailable'<>'false' OR r->0 ? 'body' THEN RAISE EXCEPTION 'Reversed order regained access'; END IF; END $$;
SELECT pg_temp.actor('f3510000-0000-4000-8000-000000000001');
SELECT public.creator_text_post_command(pg_temp.target('remove','paid-remove-key001',3));
SELECT pg_temp.actor('f3510000-0000-4000-8000-000000000002');
DO $$ BEGIN IF jsonb_array_length(pg_temp.paid_read())<>0 THEN RAISE EXCEPTION 'Removed content visible'; END IF; END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.content_items c JOIN public.listings l ON l.content_id=c.id WHERE c.id=current_setting('test.text_post_id')::uuid AND c.status='taken_down' AND l.state='closed') OR NOT EXISTS(SELECT 1 FROM public.orders WHERE id=current_setting('test.paid_text_order')::uuid) THEN RAISE EXCEPTION 'Takedown lost commerce history'; END IF;
END $$;
ROLLBACK;
\echo 'PASS: isolated paid-text target, price, authorization, checkout, journal, reversal and takedown contract'
