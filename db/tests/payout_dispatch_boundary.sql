\set ON_ERROR_STOP on
-- Run only on a disposable database after the full W07 finance chain and 0027.
BEGIN;
DO $$ BEGIN
 IF has_function_privilege('anon','public.authorize_payout_transfer_dispatch(uuid,uuid,text,text,bigint)','EXECUTE') OR has_function_privilege('authenticated','public.authorize_payout_transfer_dispatch(uuid,uuid,text,text,bigint)','EXECUTE') OR NOT has_function_privilege('service_role','public.authorize_payout_transfer_dispatch(uuid,uuid,text,text,bigint)','EXECUTE') THEN RAISE EXCEPTION 'dispatch privilege violation'; END IF;
 IF public.authorize_payout_transfer_dispatch(NULL,NULL,NULL,NULL,NULL) THEN RAISE EXCEPTION 'null request accepted'; END IF;
END $$;
INSERT INTO auth.users(id,email,email_confirmed_at) VALUES
 ('dd000000-0000-4000-8000-000000000001','dispatch-owner@example.invalid',now()),
 ('dd000000-0000-4000-8000-000000000002','dispatch-review@example.invalid',now()),
 ('dd000000-0000-4000-8000-000000000003','dispatch-authorize@example.invalid',now());
INSERT INTO live_finance.payout_requests(id,creator_id,request_key,amount_kobo,policy_version,recipient_reference,state,reviewed_at,reviewer_id,review_note)
VALUES('dd000000-0000-4000-8000-000000000010','dd000000-0000-4000-8000-000000000001','synthetic-dispatch-key',500000,'fixture','RCP_fixture1234','reserved',now(),'dd000000-0000-4000-8000-000000000002','Synthetic fixture');
INSERT INTO live_finance.payout_transfers(payout_id,reference,recipient_code,amount_kobo,transfer_policy_version,authorized_by,stage,dispatch_attempted_at,lease_id,lease_until,verification_attempts)
VALUES('dd000000-0000-4000-8000-000000000010','pt_'||repeat('a',32),'RCP_fixture1234',500000,'fixture','dd000000-0000-4000-8000-000000000003','verifying',now(),'dd000000-0000-4000-8000-000000000011',now()+interval '2 minutes',1);
DO $$ BEGIN
 IF public.authorize_payout_transfer_dispatch('dd000000-0000-4000-8000-000000000010','dd000000-0000-4000-8000-000000000011','pt_'||repeat('a',32),'RCP_fixture1234',500000) THEN RAISE EXCEPTION 'disabled policy permitted dispatch'; END IF;
END $$;
UPDATE live_finance.payout_transfer_gate SET enabled=true,version='fixture',fee_bearer='platform',approved_at=now() WHERE singleton;
DO $$ BEGIN
 IF public.authorize_payout_transfer_dispatch('dd000000-0000-4000-8000-000000000010',gen_random_uuid(),'pt_'||repeat('a',32),'RCP_fixture1234',500000) THEN RAISE EXCEPTION 'foreign lease permitted'; END IF;
 IF public.authorize_payout_transfer_dispatch('dd000000-0000-4000-8000-000000000010','dd000000-0000-4000-8000-000000000011','pt_'||repeat('a',32),'RCP_fixture1234',499999) THEN RAISE EXCEPTION 'amount mismatch permitted'; END IF;
 IF public.authorize_payout_transfer_dispatch('dd000000-0000-4000-8000-000000000010','dd000000-0000-4000-8000-000000000011','pt_'||repeat('a',32),'RCP_fixture1234',500000) THEN RAISE EXCEPTION 'unbacked unauthorized payout permitted'; END IF;
 IF EXISTS(SELECT 1 FROM live_finance.payout_transfers WHERE payout_id='dd000000-0000-4000-8000-000000000010' AND dispatch_guarded_at IS NOT NULL) THEN RAISE EXCEPTION 'denial consumed permit'; END IF;
END $$;
ROLLBACK;
