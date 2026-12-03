-- Preserve one immutable object per request. A replacement is a new request ID,
-- not a mutation of previously scanned bytes. No real activation is performed.
CREATE TABLE student_creators_private.identity_resubmission_policy (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton), enabled boolean NOT NULL DEFAULT false,
 valid_days integer CHECK(valid_days BETWEEN 1 AND 30), CHECK(NOT enabled OR valid_days IS NOT NULL)
);
INSERT INTO student_creators_private.identity_resubmission_policy(singleton) VALUES(true);
CREATE TABLE student_creators_private.identity_request_replacements (
 previous_id uuid PRIMARY KEY REFERENCES public.verification_requests(id),
 successor_id uuid NOT NULL UNIQUE REFERENCES public.verification_requests(id),
 owner_id uuid NOT NULL REFERENCES public.student_profiles(user_id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(), CHECK(previous_id<>successor_id)
);
CREATE INDEX identity_replacements_owner ON student_creators_private.identity_request_replacements(owner_id,created_at DESC);
ALTER TABLE student_creators_private.identity_resubmission_policy ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_creators_private.identity_request_replacements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON student_creators_private.identity_resubmission_policy,student_creators_private.identity_request_replacements FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION student_creators_private.replace_identity_request(_previous uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); p public.student_profiles%ROWTYPE; v public.verification_requests%ROWTYPE;
 successor public.verification_requests%ROWTYPE; days integer; evidence_state text;
BEGIN
 IF _previous IS NULL OR NOT coalesce(student_creators_private.current_session_active(),false) THEN
  RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
 SELECT valid_days INTO days FROM student_creators_private.identity_resubmission_policy WHERE singleton AND enabled FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'RESUBMISSION_DISABLED' USING ERRCODE='55000'; END IF;
 -- Same lock order as manual identity review: profile, then request.
 SELECT * INTO p FROM public.student_profiles WHERE user_id=actor FOR UPDATE;
 IF NOT FOUND OR p.suspended OR p.verified_at IS NOT NULL OR p.institution_id IS NULL
 OR EXISTS(SELECT 1 FROM public.platform_staff WHERE user_id=actor)
 OR EXISTS(SELECT 1 FROM public.institution_affiliations WHERE user_id=actor)
 OR NOT EXISTS(SELECT 1 FROM public.institutions WHERE id=p.institution_id AND active) THEN
  RAISE EXCEPTION 'RESUBMISSION_FORBIDDEN' USING ERRCODE='42501'; END IF;
 SELECT * INTO v FROM public.verification_requests WHERE id=_previous AND user_id=actor FOR UPDATE;
 IF NOT FOUND OR v.method<>'manual_id' OR v.institution_id IS DISTINCT FROM p.institution_id THEN
  RAISE EXCEPTION 'REQUEST_NOT_FOUND' USING ERRCODE='P0002'; END IF;
 IF NOT coalesce(student_creators_private.current_session_active(),false) THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
 SELECT r.* INTO successor FROM student_creators_private.identity_request_replacements x
 JOIN public.verification_requests r ON r.id=x.successor_id AND r.user_id=x.owner_id
 WHERE x.previous_id=v.id AND x.owner_id=actor;
 IF FOUND THEN
  IF EXISTS(SELECT 1 FROM student_creators_private.identity_request_replacements WHERE previous_id=successor.id) THEN
   RAISE EXCEPTION 'STALE_REQUEST' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('requestId',successor.id,'status',successor.status,'expiresAt',successor.expires_at,'replayed',true);
 END IF;
 IF EXISTS(SELECT 1 FROM public.verification_requests r WHERE r.user_id=actor AND r.method='manual_id'
   AND (r.created_at,r.id)>(v.created_at,v.id))
 OR EXISTS(SELECT 1 FROM public.verification_requests r WHERE r.user_id=actor AND r.id<>v.id AND r.status='pending' AND r.expires_at>now()) THEN
  RAISE EXCEPTION 'STALE_REQUEST' USING ERRCODE='23505'; END IF;
 SELECT u.state INTO evidence_state FROM public.private_identity_uploads u WHERE u.request_id=v.id AND u.owner_id=actor;
 -- Clean or actively scanning evidence cannot be replaced merely to evade review.
 -- A reviewer can reject it first; expired, rejected, reserved or blocked evidence may restart.
 IF NOT (v.status='rejected' OR (v.status='pending' AND (v.expires_at<=clock_timestamp() OR coalesce(evidence_state IN ('reserved','malicious','inconclusive'),false)))) THEN
  RAISE EXCEPTION 'RESUBMISSION_CONFLICT' USING ERRCODE='23505'; END IF;
 IF (SELECT count(*) FROM student_creators_private.identity_request_replacements WHERE owner_id=actor AND created_at>clock_timestamp()-interval '1 day')>=3 THEN
  RAISE EXCEPTION 'RESUBMISSION_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
 -- Old pending requests are no longer actionable. Never alter/delete old uploads,
 -- previous reviewer decisions, scan records or approved verification grants.
 IF v.status='pending' THEN UPDATE public.verification_requests SET status='revoked' WHERE id=v.id; END IF;
 INSERT INTO public.verification_requests(user_id,institution_id,method,status,expires_at,created_at)
 VALUES(actor,p.institution_id,'manual_id','pending',clock_timestamp()+make_interval(days=>days),greatest(clock_timestamp(),v.created_at+interval '1 microsecond')) RETURNING * INTO successor;
 INSERT INTO student_creators_private.identity_request_replacements(previous_id,successor_id,owner_id) VALUES(v.id,successor.id,actor);
 INSERT INTO public.audit_events(actor_id,action,target_kind,target_id,correlation_id)
 VALUES(actor,'identity.evidence.resubmission','verification_request',successor.id,v.id::text);
 RETURN jsonb_build_object('requestId',successor.id,'status',successor.status,'expiresAt',successor.expires_at,'replayed',false);
END $$;
REVOKE ALL ON FUNCTION student_creators_private.replace_identity_request(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_creators_private.replace_identity_request(uuid) TO authenticated;
CREATE FUNCTION public.replace_identity_request(_previous uuid) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT student_creators_private.replace_identity_request(_previous);
$$;
REVOKE ALL ON FUNCTION public.replace_identity_request(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.replace_identity_request(uuid) TO authenticated;

-- Review commands use the authenticated reviewer, the immutable request ID AND
-- its exact upload ID. The existing manual verification policy remains mandatory.
CREATE FUNCTION student_creators_private.review_identity_version(_request uuid,_upload uuid,_decision text,_note text,_days integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); subject_id uuid; v public.verification_requests%ROWTYPE; u public.private_identity_uploads%ROWTYPE;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM student_creators_private.identity_resubmission_policy WHERE singleton AND enabled) THEN RAISE EXCEPTION 'RESUBMISSION_DISABLED' USING ERRCODE='55000'; END IF;
 IF NOT coalesce(student_creators_private.current_session_active(),false) OR NOT coalesce(public.week7_staff_has_capability(actor,'verification.review'),false) THEN
  RAISE EXCEPTION 'GOVERNANCE_FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF _request IS NULL OR _upload IS NULL OR _decision IS NULL OR _decision NOT IN ('approve','reject') OR _note IS NULL OR length(btrim(_note)) NOT BETWEEN 10 AND 500 OR _note ~ '[[:cntrl:]]'
 OR (_decision='approve' AND (_days IS NULL OR _days NOT BETWEEN 1 AND 730)) OR (_decision='reject' AND _days IS NOT NULL) THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 SELECT user_id INTO subject_id FROM public.verification_requests WHERE id=_request;
 IF NOT FOUND OR subject_id=actor THEN RAISE EXCEPTION 'GOVERNANCE_FORBIDDEN' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.student_profiles WHERE user_id=subject_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'STALE_EVIDENCE' USING ERRCODE='23505'; END IF;
 SELECT * INTO v FROM public.verification_requests WHERE id=_request AND user_id=subject_id FOR UPDATE;
 IF NOT FOUND OR v.status<>'pending' OR v.method<>'manual_id' OR v.expires_at<=clock_timestamp()
 OR EXISTS(SELECT 1 FROM student_creators_private.identity_request_replacements WHERE previous_id=v.id) THEN
  RAISE EXCEPTION 'STALE_EVIDENCE' USING ERRCODE='23505'; END IF;
 SELECT * INTO u FROM public.private_identity_uploads WHERE id=_upload AND request_id=v.id AND owner_id=v.user_id;
 IF NOT FOUND OR u.state NOT IN ('clean','malicious','inconclusive') OR (_decision='approve' AND (u.state<>'clean' OR v.private_evidence_path IS DISTINCT FROM u.object_key)) THEN
  RAISE EXCEPTION 'STALE_EVIDENCE' USING ERRCODE='23505'; END IF;
 -- Revalidate immediately after the row-lock wait and before mutation.
 IF NOT coalesce(student_creators_private.current_session_active(),false) OR NOT coalesce(public.week7_staff_has_capability(actor,'verification.review'),false) THEN
  RAISE EXCEPTION 'GOVERNANCE_FORBIDDEN' USING ERRCODE='42501'; END IF;
 RETURN public.week7_review_manual_identity(actor,v.id,_decision,_note,_days);
END $$;
REVOKE ALL ON FUNCTION student_creators_private.review_identity_version(uuid,uuid,text,text,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_creators_private.review_identity_version(uuid,uuid,text,text,integer) TO authenticated;
CREATE FUNCTION public.review_identity_version(_request uuid,_upload uuid,_decision text,_note text,_days integer) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT student_creators_private.review_identity_version(_request,_upload,_decision,_note,_days);
$$;
REVOKE ALL ON FUNCTION public.review_identity_version(uuid,uuid,text,text,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.review_identity_version(uuid,uuid,text,text,integer) TO authenticated;

CREATE FUNCTION student_creators_private.identity_version_queue() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); result jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM student_creators_private.identity_resubmission_policy WHERE singleton AND enabled) THEN RAISE EXCEPTION 'RESUBMISSION_DISABLED' USING ERRCODE='55000'; END IF;
 IF NOT coalesce(student_creators_private.current_session_active(),false) OR NOT coalesce(public.week7_staff_has_capability(actor,'verification.review'),false) THEN
  RAISE EXCEPTION 'GOVERNANCE_FORBIDDEN' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(q.payload ORDER BY q.created_at,q.id),'[]'::jsonb) INTO result FROM (
  SELECT v.id,v.created_at,jsonb_build_object('requestId',v.id,'uploadId',u.id,'state',u.state,'expiresAt',v.expires_at) AS payload
  FROM public.verification_requests v JOIN public.private_identity_uploads u ON u.request_id=v.id AND u.owner_id=v.user_id
  WHERE v.method='manual_id' AND v.status='pending' AND v.expires_at>now() AND v.user_id<>actor
  AND u.state IN ('clean','malicious','inconclusive') AND NOT EXISTS(SELECT 1 FROM student_creators_private.identity_request_replacements x WHERE x.previous_id=v.id)
  ORDER BY v.created_at,v.id LIMIT 50
 ) q;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION student_creators_private.identity_version_queue() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_creators_private.identity_version_queue() TO authenticated;
CREATE FUNCTION public.identity_version_queue() RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT student_creators_private.identity_version_queue() $$;
REVOKE ALL ON FUNCTION public.identity_version_queue() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.identity_version_queue() TO authenticated;

CREATE FUNCTION student_creators_private.identity_version_access() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT coalesce(student_creators_private.current_session_active(),false)
 AND EXISTS(SELECT 1 FROM student_creators_private.identity_resubmission_policy WHERE singleton AND enabled)
 AND coalesce(public.week7_staff_has_capability(auth.uid(),'verification.review'),false);
$$;
REVOKE ALL ON FUNCTION student_creators_private.identity_version_access() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_creators_private.identity_version_access() TO authenticated;
CREATE FUNCTION public.identity_version_access() RETURNS boolean LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT student_creators_private.identity_version_access() $$;
REVOKE ALL ON FUNCTION public.identity_version_access() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.identity_version_access() TO authenticated;
