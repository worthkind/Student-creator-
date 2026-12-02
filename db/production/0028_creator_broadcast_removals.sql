-- Requires 0026. Durable room-local removal; does not activate broadcasts.
CREATE TABLE student_broadcast_private.removals (
 broadcast_id uuid NOT NULL REFERENCES student_broadcast_private.broadcasts(id),
 user_id uuid NOT NULL REFERENCES public.student_profiles(user_id),
 removed_by uuid NOT NULL REFERENCES public.student_profiles(user_id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(broadcast_id,user_id), CHECK(user_id<>removed_by)
);
ALTER TABLE student_broadcast_private.removals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON student_broadcast_private.removals FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION student_broadcast_private.command(_input jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); op text; target uuid; removed_user uuid; b student_broadcast_private.broadcasts%ROWTYPE; result jsonb; title_value text; key_value text;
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
   AND (op='own' AND s.creator_id=actor OR op='list' AND student_social_private.preview_allowed(s.creator_id)
     AND NOT EXISTS(SELECT 1 FROM student_broadcast_private.removals m WHERE m.broadcast_id=s.id AND m.user_id=actor))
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
 ELSIF op='remove' THEN
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(_input) k WHERE k NOT IN ('action','id','userId'))
   OR jsonb_typeof(_input->'id') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'userId') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  target:=(_input->>'id')::uuid; removed_user:=(_input->>'userId')::uuid;
  SELECT * INTO b FROM student_broadcast_private.broadcasts WHERE id=target FOR UPDATE;
  IF NOT FOUND OR b.creator_id<>actor OR removed_user=actor OR b.ended_at IS NOT NULL OR b.expires_at<=clock_timestamp() THEN RETURN NULL; END IF;
  IF NOT coalesce(student_creators_private.current_session_active(),false) OR NOT coalesce(public.affiliation_eligible(actor),false)
   OR NOT EXISTS(SELECT 1 FROM student_broadcast_private.activation WHERE singleton AND enabled) THEN RAISE EXCEPTION 'BROADCAST_FORBIDDEN' USING ERRCODE='42501'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.student_profiles WHERE user_id=removed_user) THEN RETURN NULL; END IF;
  IF EXISTS(SELECT 1 FROM student_broadcast_private.removals WHERE broadcast_id=b.id AND user_id=removed_user) THEN
   RETURN jsonb_build_object('id',b.id,'creatorId',actor,'userId',removed_user,'removed',true);
  END IF;
  IF (SELECT count(*) FROM student_broadcast_private.removals WHERE broadcast_id=b.id)>=500 THEN RAISE EXCEPTION 'BROADCAST_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
  INSERT INTO student_broadcast_private.removals(broadcast_id,user_id,removed_by) VALUES(b.id,removed_user,actor);
  UPDATE student_broadcast_private.broadcasts SET reconcile_after=least(reconcile_after,clock_timestamp()) WHERE id=b.id;
  INSERT INTO public.audit_events(actor_id,action,target_kind,target_id,correlation_id) VALUES(actor,'broadcast.viewer_removed','creator_broadcast',b.id,removed_user::text);
  RETURN jsonb_build_object('id',b.id,'creatorId',actor,'userId',removed_user,'removed',true);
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
   OR NOT public.affiliation_eligible(b.creator_id) OR NOT student_social_private.preview_allowed(b.creator_id)
   OR EXISTS(SELECT 1 FROM student_broadcast_private.removals m WHERE m.broadcast_id=b.id AND m.user_id=actor) THEN RETURN NULL; END IF;
  RETURN student_broadcast_private.payload(b)||jsonb_build_object('sessionId',auth.jwt()->>'session_id');
 END IF;
 RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023';
END $$;
CREATE OR REPLACE FUNCTION public.authorize_creator_broadcast_participants(_id uuid,_identities text[]) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE b student_broadcast_private.broadcasts%ROWTYPE; ident text; member_id uuid; sid uuid; result jsonb:='[]'::jsonb;
BEGIN
 IF _identities IS NULL OR cardinality(_identities)>50 OR (SELECT count(DISTINCT x) FROM unnest(_identities) x)<>cardinality(_identities) THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 SELECT * INTO b FROM student_broadcast_private.broadcasts WHERE id=_id AND ended_at IS NULL AND expires_at>clock_timestamp();
 IF NOT FOUND OR NOT public.affiliation_eligible(b.creator_id) OR NOT EXISTS(SELECT 1 FROM student_broadcast_private.activation WHERE singleton AND enabled) THEN RETURN result; END IF;
 FOREACH ident IN ARRAY _identities LOOP
  IF ident !~ '^student-[0-9a-fA-F-]{36}-session-[0-9a-fA-F-]{36}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  member_id:=substring(ident from 9 for 36)::uuid; sid:=substring(ident from 54 for 36)::uuid;
  IF public.student_creators_session_active(member_id,sid) AND public.affiliation_eligible(member_id)
   AND NOT EXISTS(SELECT 1 FROM public.creator_restrictions WHERE creator_id=b.creator_id AND viewer_id=member_id AND deny_view)
   AND NOT EXISTS(SELECT 1 FROM public.social_contact_blocks WHERE (blocker_id=b.creator_id AND blocked_id=member_id) OR (blocker_id=member_id AND blocked_id=b.creator_id))
   AND NOT EXISTS(SELECT 1 FROM student_broadcast_private.removals WHERE broadcast_id=b.id AND user_id=member_id) THEN
   result:=result||jsonb_build_array(ident);
  END IF;
 END LOOP;
 RETURN result;
END $$;
