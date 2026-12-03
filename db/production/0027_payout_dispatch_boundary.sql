-- Requires the existing W07 payout transfer contract. No gate activation.
-- Older claimed transfers are treated as already guarded: no new POST permission.
ALTER TABLE live_finance.payout_transfers ADD COLUMN dispatch_guarded_at timestamptz;
UPDATE live_finance.payout_transfers SET dispatch_guarded_at=dispatch_attempted_at WHERE dispatch_attempted_at IS NOT NULL;
ALTER TABLE live_finance.payout_transfers ADD CONSTRAINT payout_guard_requires_claim CHECK(dispatch_guarded_at IS NULL OR dispatch_attempted_at IS NOT NULL);
CREATE FUNCTION public.authorize_payout_transfer_dispatch(_id uuid,_lease uuid,_reference text,_recipient text,_amount bigint) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE creator uuid;r live_finance.payout_requests%ROWTYPE;t live_finance.payout_transfers%ROWTYPE;g live_finance.payout_transfer_gate%ROWTYPE;b jsonb;
BEGIN
 IF _id IS NULL OR _lease IS NULL OR _reference IS NULL OR _recipient IS NULL OR _amount IS NULL THEN RETURN false; END IF;
 SELECT creator_id INTO creator FROM live_finance.payout_requests WHERE id=_id;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(creator::text||':payout',0));
 SELECT * INTO r FROM live_finance.payout_requests WHERE id=_id FOR UPDATE;
 SELECT * INTO t FROM live_finance.payout_transfers WHERE payout_id=_id FOR UPDATE;
 IF NOT FOUND OR t.stage<>'verifying' OR t.lease_id IS DISTINCT FROM _lease OR t.lease_until<=clock_timestamp()+interval '10 seconds'
 OR t.dispatch_attempted_at IS NULL OR t.dispatch_guarded_at IS NOT NULL OR t.verification_attempts<>1 OR t.provider_status<>'unknown'
 OR t.reference IS DISTINCT FROM _reference OR t.recipient_code IS DISTINCT FROM _recipient OR t.amount_kobo IS DISTINCT FROM _amount
 OR r.amount_kobo IS DISTINCT FROM _amount OR r.state<>'reserved' OR r.recipient_reference IS DISTINCT FROM _recipient OR t.bank_state<>'unconfirmed' THEN RETURN false; END IF;
 SELECT * INTO g FROM live_finance.payout_transfer_gate WHERE singleton FOR SHARE;
 IF NOT FOUND OR g.enabled IS NOT TRUE OR g.version IS DISTINCT FROM t.transfer_policy_version OR g.approved_at>clock_timestamp() THEN RETURN false; END IF;
 PERFORM 1 FROM live_finance.payout_recipient_evidence e WHERE e.creator_id=creator FOR SHARE;
 PERFORM 1 FROM live_finance.payout_gate WHERE singleton FOR SHARE;
 PERFORM 1 FROM public.orders o WHERE o.creator_id=creator AND o.environment='live' ORDER BY o.id FOR UPDATE;
 PERFORM 1 FROM live_finance.learning_orders o WHERE o.creator_id=creator ORDER BY o.id FOR UPDATE;
 b:=live_finance.payout_balance(creator);
 IF public.week7_staff_has_capability(t.authorized_by,'finance.review') IS NOT TRUE OR public.week7_staff_has_capability(r.reviewer_id,'finance.review') IS NOT TRUE
 OR t.authorized_by=r.reviewer_id OR t.authorized_by=creator OR r.reviewer_id=creator OR public.affiliation_eligible(creator) IS NOT TRUE
 OR (b->>'clearedKobo')::numeric IS NULL OR (b->>'reservedKobo')::numeric IS NULL OR (b->>'clearedKobo')::numeric<(b->>'reservedKobo')::numeric
 OR NOT EXISTS(SELECT 1 FROM live_finance.payout_gate p WHERE p.singleton AND p.enabled AND p.version=r.policy_version AND r.amount_kobo BETWEEN p.minimum_kobo AND p.maximum_kobo)
 OR NOT EXISTS(SELECT 1 FROM live_finance.payout_recipient_evidence e WHERE e.creator_id=creator AND e.recipient_reference=t.recipient_code AND e.revoked_at IS NULL AND e.verified_at<=clock_timestamp() AND e.valid_until>clock_timestamp()) THEN RETURN false; END IF;
 UPDATE live_finance.payout_transfers SET dispatch_guarded_at=clock_timestamp() WHERE payout_id=_id AND lease_id=_lease AND lease_until>clock_timestamp()+interval '10 seconds' AND dispatch_guarded_at IS NULL;
 RETURN FOUND;
END $$;
REVOKE ALL ON FUNCTION public.authorize_payout_transfer_dispatch(uuid,uuid,text,text,bigint) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.authorize_payout_transfer_dispatch(uuid,uuid,text,text,bigint) TO service_role;
