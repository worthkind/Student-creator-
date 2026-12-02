-- Additive Q3 retry contract. Preserve existing message, preference and block
-- rules; do not create a second messaging system. Disabled until reviewed.
CREATE TABLE student_social_private.message_idempotency_policy (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),enabled boolean NOT NULL DEFAULT false
);
INSERT INTO student_social_private.message_idempotency_policy(singleton) VALUES(true);
CREATE TABLE student_social_private.message_send_receipts (
 sender_id uuid NOT NULL REFERENCES public.student_profiles(user_id) ON DELETE CASCADE,
 creation_key text NOT NULL CHECK(creation_key ~ '^[A-Za-z0-9_-]{16,128}$'),
 message_id uuid UNIQUE REFERENCES public.social_messages(id) ON DELETE SET NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),PRIMARY KEY(sender_id,creation_key)
);
ALTER TABLE student_social_private.message_idempotency_policy ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_social_private.message_send_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON student_social_private.message_idempotency_policy,student_social_private.message_send_receipts FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION student_social_private.send_message_once(_peer uuid,_body text,_key text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); receipt student_social_private.message_send_receipts%ROWTYPE; m public.social_messages%ROWTYPE; result jsonb;
BEGIN
 IF NOT coalesce(student_social_private.active_session(),false) OR NOT coalesce(public.affiliation_eligible(actor),false) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM student_social_private.message_idempotency_policy WHERE singleton AND enabled) THEN RAISE EXCEPTION 'MESSAGE_IDEMPOTENCY_DISABLED' USING ERRCODE='55000'; END IF;
 IF _peer IS NULL OR _peer=actor OR _body IS NULL OR length(btrim(_body)) NOT BETWEEN 1 AND 2000 OR _key IS NULL OR _key !~ '^[A-Za-z0-9_-]{16,128}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 -- Serialize all keyed sends by this sender, then reuse the existing pair lock.
 -- The second lock prevents a block or a concurrent send changing the rules
 -- while we wait, and the existing message_action acquires it reentrantly.
 PERFORM pg_advisory_xact_lock(hashtextextended('student-social-message-sender:'||actor::text,0));
 PERFORM pg_advisory_xact_lock(hashtextextended('student-social-pair:'||least(actor,_peer)::text||':'||greatest(actor,_peer)::text,0));
 IF NOT coalesce(student_social_private.active_session(),false) OR NOT coalesce(public.affiliation_eligible(actor),false) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM student_social_private.message_idempotency_policy WHERE singleton AND enabled) THEN RAISE EXCEPTION 'MESSAGE_IDEMPOTENCY_DISABLED' USING ERRCODE='55000'; END IF;
 SELECT * INTO receipt FROM student_social_private.message_send_receipts WHERE sender_id=actor AND creation_key=_key;
 IF FOUND THEN
  -- A retry never creates a message, even if its original message was later
  -- deleted under an approved retention workflow. The tombstone holds no body.
  SELECT * INTO m FROM public.social_messages WHERE id=receipt.message_id AND sender_id=actor;
  IF NOT FOUND OR m.recipient_id IS DISTINCT FROM _peer OR m.body IS DISTINCT FROM btrim(_body) THEN RAISE EXCEPTION 'MESSAGE_IDEMPOTENCY_CONFLICT' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('id',m.id,'senderId',actor,'recipientId',m.recipient_id,'body',m.body,'createdAt',m.created_at);
 END IF;
 result:=student_social_private.message_action('send',_peer,btrim(_body),NULL,NULL);
 -- The existing action performs recipient eligibility, preference, block,
 -- rate limit and insert checks. Receipt and message share this transaction.
 SELECT * INTO m FROM public.social_messages WHERE id=(result->>'id')::uuid AND sender_id=actor AND recipient_id=_peer AND body=btrim(_body);
 IF NOT FOUND THEN RAISE EXCEPTION 'MESSAGE_NOT_FOUND' USING ERRCODE='P0002'; END IF;
 INSERT INTO student_social_private.message_send_receipts(sender_id,creation_key,message_id) VALUES(actor,_key,m.id);
 RETURN jsonb_build_object('id',m.id,'senderId',actor,'recipientId',m.recipient_id,'body',m.body,'createdAt',m.created_at);
END $$;
REVOKE ALL ON FUNCTION student_social_private.send_message_once(uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_social_private.send_message_once(uuid,text,text) TO authenticated;
CREATE FUNCTION public.social_send_message_once(_peer uuid,_body text,_key text) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT student_social_private.send_message_once(_peer,_body,_key);
$$;
REVOKE ALL ON FUNCTION public.social_send_message_once(uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.social_send_message_once(uuid,text,text) TO authenticated;
