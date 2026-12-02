-- Course-independent, student-only creator broadcasts. No provider I/O in SQL.
-- The app must verify actual provider presence before describing a room as live.
CREATE SCHEMA student_broadcast_private;
REVOKE ALL ON SCHEMA student_broadcast_private FROM PUBLIC,anon,authenticated,service_role;
GRANT USAGE ON SCHEMA student_broadcast_private TO authenticated,service_role;
CREATE TABLE student_broadcast_private.activation(singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),enabled boolean NOT NULL DEFAULT false);
INSERT INTO student_broadcast_private.activation(singleton) VALUES(true);
CREATE TABLE student_broadcast_private.broadcasts(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),creator_id uuid NOT NULL REFERENCES public.student_profiles(user_id),
 creation_key text NOT NULL CHECK(creation_key ~ '^[A-Za-z0-9_-]{16,128}$'),title text NOT NULL CHECK(length(title) BETWEEN 3 AND 120),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),expires_at timestamptz NOT NULL,
 ended_at timestamptz,cleanup_after timestamptz,cleanup_at timestamptz,lease_id uuid,lease_until timestamptz,
 reconcile_after timestamptz NOT NULL DEFAULT clock_timestamp(),reconcile_lease uuid,reconcile_until timestamptz,
 CHECK((reconcile_lease IS NULL)=(reconcile_until IS NULL)),
 UNIQUE(creator_id,creation_key),CHECK(expires_at>created_at),CHECK((lease_id IS NULL)=(lease_until IS NULL)),
 CHECK((ended_at IS NULL)=(cleanup_after IS NULL)),CHECK(cleanup_at IS NULL OR ended_at IS NOT NULL)
);
CREATE UNIQUE INDEX creator_broadcast_one_open ON student_broadcast_private.broadcasts(creator_id) WHERE ended_at IS NULL;
CREATE INDEX creator_broadcast_cleanup ON student_broadcast_private.broadcasts(cleanup_after,expires_at) WHERE cleanup_at IS NULL;
ALTER TABLE student_broadcast_private.activation ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_broadcast_private.broadcasts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA student_broadcast_private FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION student_broadcast_private.payload(b student_broadcast_private.broadcasts)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT jsonb_build_object('id',b.id,'creatorId',b.creator_id,'title',b.title,'expiresAt',b.expires_at,'displayName',p.display_name,'handle',p.handle)
 FROM public.creator_public_profiles p WHERE p.user_id=b.creator_id;
$$;
REVOKE ALL ON FUNCTION student_broadcast_private.payload(student_broadcast_private.broadcasts) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION student_broadcast_private.command(_input jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); op text; target uuid; b student_broadcast_private.broadcasts%ROWTYPE; result jsonb; title_value text; key_value text;
BEGIN
 IF NOT coalesce(student_creators_private.current_session_active(),false) OR actor IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _input IS NULL OR jsonb_typeof(_input)<>'object' OR octet_length(_input::text)>4096 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 op:=_input->>'action';
 -- Ending remains available to the owner after eligibility or activation changes.
 IF op IS DISTINCT FROM 'end' AND (NOT EXISTS(SELECT 1 FROM student_broadcast_private.activation WHERE singleton AND enabled) OR NOT public.affiliation_eligible(actor)) THEN RAISE EXCEPTION 'BROADCAST_FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF op IN ('list','own') THEN
  IF _input<>jsonb_build_object('action',op) THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  SELECT coalesce(jsonb_agg(x.payload ORDER BY x.created_at DESC,x.id),'[]'::jsonb) INTO result FROM (
   SELECT s.id,s.created_at,student_broadcast_private.payload(s) AS payload FROM student_broadcast_private.broadcasts s
   JOIN public.creator_public_profiles p ON p.user_id=s.creator_id
   WHERE s.ended_at IS NULL AND s.expires_at>clock_timestamp() AND public.affiliation_eligible(s.creator_id)
   AND (op='own' AND s.creator_id=actor OR op='list' AND student_social_private.preview_allowed(s.creator_id))
   ORDER BY s.created_at DESC,s.id LIMIT 12
  ) x; RETURN result;
 ELSIF op='start' THEN
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(_input) k WHERE k NOT IN ('action','title','creationKey','rightsAttested'))
   OR jsonb_typeof(_input->'title') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'creationKey') IS DISTINCT FROM 'string'
   OR _input->'rightsAttested' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  title_value:=btrim(_input->>'title');key_value:=_input->>'creationKey';
  IF length(title_value) NOT BETWEEN 3 AND 120 OR title_value ~ '[[:cntrl:]]' OR key_value !~ '^[A-Za-z0-9_-]{16,128}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('creator-broadcast:'||actor::text,0));
  IF NOT coalesce(student_creators_private.current_session_active(),false) OR NOT public.affiliation_eligible(actor) OR NOT EXISTS(SELECT 1 FROM public.creator_public_profiles WHERE user_id=actor) THEN RAISE EXCEPTION 'BROADCAST_FORBIDDEN' USING ERRCODE='42501'; END IF;
  SELECT * INTO b FROM student_broadcast_private.broadcasts WHERE creator_id=actor AND creation_key=key_value;
  IF FOUND THEN
   IF b.title<>title_value OR b.ended_at IS NOT NULL OR b.expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'BROADCAST_CONFLICT' USING ERRCODE='23505'; END IF;
   RETURN student_broadcast_private.payload(b);
  END IF;
  UPDATE student_broadcast_private.broadcasts SET ended_at=clock_timestamp(),cleanup_after=clock_timestamp()+interval '3 minutes'
   WHERE creator_id=actor AND ended_at IS NULL AND expires_at<=clock_timestamp();
  IF EXISTS(SELECT 1 FROM student_broadcast_private.broadcasts WHERE creator_id=actor AND ended_at IS NULL) THEN RAISE EXCEPTION 'BROADCAST_ALREADY_OPEN' USING ERRCODE='23505'; END IF;
  IF (SELECT count(*) FROM student_broadcast_private.broadcasts WHERE creator_id=actor AND created_at>clock_timestamp()-interval '1 hour')>=6 THEN RAISE EXCEPTION 'BROADCAST_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
  INSERT INTO student_broadcast_private.broadcasts(creator_id,title,creation_key,expires_at) VALUES(actor,title_value,key_value,clock_timestamp()+interval '2 hours') RETURNING * INTO b;
  INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'broadcast.created','creator_broadcast',b.id);
  RETURN student_broadcast_private.payload(b);
 ELSIF op IN ('grant','end') THEN
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(_input) k WHERE k NOT IN ('action','id')) OR jsonb_typeof(_input->'id') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  target:=(_input->>'id')::uuid;
  SELECT * INTO b FROM student_broadcast_private.broadcasts WHERE id=target FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF NOT coalesce(student_creators_private.current_session_active(),false) THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
  IF op='end' THEN
   IF b.creator_id<>actor THEN RETURN NULL; END IF;
   IF b.ended_at IS NULL THEN
    UPDATE student_broadcast_private.broadcasts SET ended_at=clock_timestamp(),cleanup_after=clock_timestamp()+interval '3 minutes' WHERE id=b.id RETURNING * INTO b;
    INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'broadcast.ended','creator_broadcast',b.id);
   END IF;
   -- Minimal owner data remains available if their public alias was removed.
   RETURN coalesce(student_broadcast_private.payload(b),jsonb_build_object('id',b.id,'creatorId',actor,'title',b.title,'displayName','','handle','','expiresAt',b.expires_at))||jsonb_build_object('ended',true);
  END IF;
  IF b.ended_at IS NOT NULL OR b.expires_at<=clock_timestamp()+interval '2 minutes' OR NOT public.affiliation_eligible(actor)
   OR NOT public.affiliation_eligible(b.creator_id) OR NOT student_social_private.preview_allowed(b.creator_id) THEN RETURN NULL; END IF;
  RETURN student_broadcast_private.payload(b)||jsonb_build_object('sessionId',auth.jwt()->>'session_id');
 END IF;
 RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023';
END $$;
REVOKE ALL ON FUNCTION student_broadcast_private.command(jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_broadcast_private.command(jsonb) TO authenticated;
CREATE FUNCTION public.creator_broadcast_command(_input jsonb) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT student_broadcast_private.command(_input) $$;
REVOKE ALL ON FUNCTION public.creator_broadcast_command(jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.creator_broadcast_command(jsonb) TO authenticated;
-- Service-only cleanup: close expired/ineligible hosts, delay final room deletion
-- until the 120-second grants issued before closure have expired. No ID reuse.
CREATE FUNCTION public.claim_creator_broadcast_cleanup() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE b student_broadcast_private.broadcasts%ROWTYPE;
BEGIN
 SELECT * INTO b FROM student_broadcast_private.broadcasts s
 WHERE s.cleanup_at IS NULL AND (s.lease_until IS NULL OR s.lease_until<=clock_timestamp())
 AND ((s.ended_at IS NULL AND (s.expires_at<=clock_timestamp() OR NOT public.affiliation_eligible(s.creator_id) OR NOT EXISTS(SELECT 1 FROM student_broadcast_private.activation WHERE singleton AND enabled)))
 OR (s.ended_at IS NOT NULL AND s.cleanup_after<=clock_timestamp()))
 ORDER BY coalesce(s.cleanup_after,s.expires_at),s.id LIMIT 1 FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF b.ended_at IS NULL THEN
  UPDATE student_broadcast_private.broadcasts SET ended_at=clock_timestamp(),cleanup_after=clock_timestamp()+interval '3 minutes' WHERE id=b.id RETURNING * INTO b;
 END IF;
 UPDATE student_broadcast_private.broadcasts SET lease_id=gen_random_uuid(),lease_until=clock_timestamp()+interval '60 seconds' WHERE id=b.id RETURNING * INTO b;
 RETURN jsonb_build_object('id',b.id,'lease',b.lease_id,'final',b.cleanup_after<=clock_timestamp());
END $$;
CREATE FUNCTION public.finish_creator_broadcast_cleanup(_id uuid,_lease uuid,_final boolean,_success boolean) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 UPDATE student_broadcast_private.broadcasts SET cleanup_at=CASE WHEN _success AND _final AND cleanup_after<=clock_timestamp() THEN clock_timestamp() ELSE NULL END,
 lease_id=NULL,lease_until=NULL,cleanup_after=CASE WHEN _success THEN cleanup_after ELSE greatest(cleanup_after,clock_timestamp()+interval '30 seconds') END
 WHERE id=_id AND lease_id=_lease AND lease_until>clock_timestamp() AND ended_at IS NOT NULL AND cleanup_at IS NULL;
 RETURN FOUND;
END $$;
REVOKE ALL ON FUNCTION public.claim_creator_broadcast_cleanup(),public.finish_creator_broadcast_cleanup(uuid,uuid,boolean,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.claim_creator_broadcast_cleanup(),public.finish_creator_broadcast_cleanup(uuid,uuid,boolean,boolean) TO service_role;
-- The provider identity contains both the student and the exact Auth session.
-- The service-only allowlist returns only identities supplied by the trusted
-- provider read. Browser callers cannot probe foreign session validity.
CREATE FUNCTION public.authorize_creator_broadcast_participants(_id uuid,_identities text[]) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE b student_broadcast_private.broadcasts%ROWTYPE; ident text; member_id uuid; sid uuid; result jsonb:='[]'::jsonb;
BEGIN
 IF _identities IS NULL OR cardinality(_identities)>50 OR (SELECT count(DISTINCT x) FROM unnest(_identities) x)<>cardinality(_identities) THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 SELECT * INTO b FROM student_broadcast_private.broadcasts WHERE id=_id AND ended_at IS NULL AND expires_at>clock_timestamp();
 IF NOT FOUND OR NOT public.affiliation_eligible(b.creator_id) OR NOT EXISTS(SELECT 1 FROM student_broadcast_private.activation WHERE singleton AND enabled) THEN RETURN result; END IF;
 FOREACH ident IN ARRAY _identities LOOP
  IF ident !~ '^student-[0-9a-fA-F-]{36}-session-[0-9a-fA-F-]{36}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  member_id:=substring(ident from 9 for 36)::uuid; sid:=substring(ident from 54 for 36)::uuid;
  IF public.student_creators_session_active(member_id,sid) AND public.affiliation_eligible(member_id)
   AND NOT EXISTS(SELECT 1 FROM public.creator_restrictions WHERE creator_id=b.creator_id AND viewer_id=member_id AND deny_view) THEN
   result:=result||jsonb_build_array(ident);
  END IF;
 END LOOP;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.authorize_creator_broadcast_participants(uuid,text[]) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.authorize_creator_broadcast_participants(uuid,text[]) TO service_role;
CREATE FUNCTION public.claim_creator_broadcast_reconcile() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE b student_broadcast_private.broadcasts%ROWTYPE;
BEGIN
 SELECT * INTO b FROM student_broadcast_private.broadcasts s WHERE s.ended_at IS NULL AND s.expires_at>clock_timestamp()
 AND s.reconcile_after<=clock_timestamp() AND (s.reconcile_until IS NULL OR s.reconcile_until<=clock_timestamp())
 ORDER BY s.reconcile_after,s.id LIMIT 1 FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RETURN NULL; END IF;
 UPDATE student_broadcast_private.broadcasts SET reconcile_lease=gen_random_uuid(),reconcile_until=clock_timestamp()+interval '90 seconds' WHERE id=b.id RETURNING * INTO b;
 RETURN jsonb_build_object('id',b.id,'lease',b.reconcile_lease);
END $$;
CREATE FUNCTION public.finish_creator_broadcast_reconcile(_id uuid,_lease uuid,_success boolean) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 UPDATE student_broadcast_private.broadcasts SET reconcile_lease=NULL,reconcile_until=NULL,reconcile_after=clock_timestamp()+interval '30 seconds'
 WHERE id=_id AND reconcile_lease=_lease AND reconcile_until>clock_timestamp();
 RETURN FOUND;
END $$;
REVOKE ALL ON FUNCTION public.claim_creator_broadcast_reconcile(),public.finish_creator_broadcast_reconcile(uuid,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.claim_creator_broadcast_reconcile(),public.finish_creator_broadcast_reconcile(uuid,uuid,boolean) TO service_role;
