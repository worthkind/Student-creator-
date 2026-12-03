-- Host-controlled audience microphone and screen permissions. No publish
-- grants in viewer join tokens; the existing room reconcile lease applies
-- durable intent through the LiveKit RoomService. Existing gates stay off.
CREATE TABLE student_broadcast_private.audience_permissions (
 broadcast_id uuid NOT NULL REFERENCES student_broadcast_private.broadcasts(id),
 user_id uuid NOT NULL REFERENCES public.student_profiles(user_id),
 mode text NOT NULL CHECK(mode IN ('listen','speak','share','speak_share')),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(broadcast_id,user_id)
);
ALTER TABLE student_broadcast_private.audience_permissions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON student_broadcast_private.audience_permissions FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION student_broadcast_private.set_audience_permissions(_input jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); target uuid; member_id uuid; requested_mode text; b student_broadcast_private.broadcasts%ROWTYPE; prior_mode text;
BEGIN
 IF NOT coalesce(student_creators_private.current_session_active(),false) OR actor IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _input IS NULL OR jsonb_typeof(_input)<>'object' OR octet_length(_input::text)>4096 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 IF _input->>'action' IS DISTINCT FROM 'permissions' OR EXISTS(SELECT 1 FROM jsonb_object_keys(_input) k WHERE k NOT IN ('action','id','userId','mode'))
  OR jsonb_typeof(_input->'id') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'userId') IS DISTINCT FROM 'string'
  OR jsonb_typeof(_input->'mode') IS DISTINCT FROM 'string' OR _input->>'mode' NOT IN ('listen','speak','share','speak_share') THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 target:=(_input->>'id')::uuid; member_id:=(_input->>'userId')::uuid; requested_mode:=_input->>'mode';
 SELECT * INTO b FROM student_broadcast_private.broadcasts WHERE id=target FOR UPDATE;
 IF NOT FOUND OR b.creator_id<>actor OR member_id=actor OR b.ended_at IS NOT NULL OR b.expires_at<=clock_timestamp() THEN RETURN NULL; END IF;
 IF NOT coalesce(student_creators_private.current_session_active(),false) OR NOT coalesce(public.affiliation_eligible(actor),false)
  OR NOT EXISTS(SELECT 1 FROM student_broadcast_private.activation WHERE singleton AND enabled) THEN RAISE EXCEPTION 'BROADCAST_FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.student_profiles WHERE user_id=member_id) OR EXISTS(SELECT 1 FROM student_broadcast_private.removals WHERE broadcast_id=target AND user_id=member_id) THEN RETURN NULL; END IF;
 IF requested_mode<>'listen' AND (NOT coalesce(public.affiliation_eligible(member_id),false) OR EXISTS(SELECT 1 FROM public.creator_restrictions WHERE creator_id=actor AND viewer_id=member_id AND deny_view)) THEN RETURN NULL; END IF;
 SELECT mode INTO prior_mode FROM student_broadcast_private.audience_permissions WHERE broadcast_id=target AND user_id=member_id;
 IF coalesce(prior_mode,'listen') IS DISTINCT FROM requested_mode THEN
  IF prior_mode IS NULL AND (SELECT count(*) FROM student_broadcast_private.audience_permissions WHERE broadcast_id=target)>=500 THEN RAISE EXCEPTION 'BROADCAST_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
  INSERT INTO student_broadcast_private.audience_permissions(broadcast_id,user_id,mode) VALUES(target,member_id,requested_mode)
   ON CONFLICT(broadcast_id,user_id) DO UPDATE SET mode=excluded.mode,updated_at=clock_timestamp();
  UPDATE student_broadcast_private.broadcasts SET reconcile_after=least(reconcile_after,clock_timestamp()) WHERE id=target;
  INSERT INTO public.audit_events(actor_id,action,target_kind,target_id,correlation_id) VALUES(actor,'broadcast.audience_permission.'||requested_mode,'creator_broadcast',target,member_id::text);
 END IF;
 RETURN jsonb_build_object('id',target,'creatorId',actor,'userId',member_id,'mode',requested_mode);
END $$;
REVOKE ALL ON FUNCTION student_broadcast_private.set_audience_permissions(jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_broadcast_private.set_audience_permissions(jsonb) TO authenticated;
-- Keep the existing public command and user authorization boundary.
CREATE OR REPLACE FUNCTION public.creator_broadcast_command(_input jsonb) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT CASE WHEN _input->>'action'='permissions' THEN student_broadcast_private.set_audience_permissions(_input) ELSE student_broadcast_private.command(_input) END
$$;
-- Worker-only, exact current reconciliation lease. Uses the existing session,
-- removal, block, eligibility and activation authorizer for every identity.
CREATE FUNCTION public.read_creator_broadcast_audience_permissions(_id uuid,_lease uuid,_identities text[]) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE b student_broadcast_private.broadcasts%ROWTYPE; allowed jsonb; ident text; member_id uuid; requested_mode text; result jsonb:='[]'::jsonb;
BEGIN
 SELECT * INTO b FROM student_broadcast_private.broadcasts WHERE id=_id AND reconcile_lease=_lease AND reconcile_until>clock_timestamp()+interval '10 seconds';
 IF NOT FOUND THEN RAISE EXCEPTION 'BROADCAST_LEASE_INVALID' USING ERRCODE='42501'; END IF;
 allowed:=public.authorize_creator_broadcast_participants(_id,_identities);
 FOR ident IN SELECT value FROM jsonb_array_elements_text(allowed) LOOP
  member_id:=substring(ident from 9 for 36)::uuid;
  IF member_id=b.creator_id THEN
   result:=result||jsonb_build_array(jsonb_build_object('identity',ident,'role','host','mode','listen'));
  ELSE
   SELECT mode INTO requested_mode FROM student_broadcast_private.audience_permissions WHERE broadcast_id=_id AND user_id=member_id;
   result:=result||jsonb_build_array(jsonb_build_object('identity',ident,'role','participant','mode',coalesce(requested_mode,'listen')));
  END IF;
 END LOOP;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.read_creator_broadcast_audience_permissions(uuid,uuid,text[]) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_creator_broadcast_audience_permissions(uuid,uuid,text[]) TO service_role;
