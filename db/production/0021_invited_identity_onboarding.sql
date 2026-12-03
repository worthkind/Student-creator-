CREATE TABLE public.invited_identity_onboarding_policy (
 singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
 user_id uuid NOT NULL REFERENCES auth.users(id),
 recipient_digest text NOT NULL CHECK (recipient_digest ~ '^[0-9a-f]{64}$'),
 institution_id uuid NOT NULL REFERENCES public.institutions(id),
 request_expires_at timestamptz NOT NULL,
 enabled boolean NOT NULL DEFAULT false,
 request_id uuid UNIQUE REFERENCES public.verification_requests(id),
 CHECK (isfinite(request_expires_at))
);
ALTER TABLE public.invited_identity_onboarding_policy ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invited_identity_onboarding_policy FORCE ROW LEVEL SECURITY;
CREATE POLICY invited_identity_operator_config ON public.invited_identity_onboarding_policy
 FOR ALL TO postgres USING (true) WITH CHECK (true);
REVOKE ALL ON public.invited_identity_onboarding_policy FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.initialize_invited_identity(_user_id uuid, _recipient_digest text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
 policy_row public.invited_identity_onboarding_policy%ROWTYPE;
 invitation public.hosted_pilot_invitation%ROWTYPE;
 profile public.student_profiles%ROWTYPE;
 request_row public.verification_requests%ROWTYPE;
 actor auth.users%ROWTYPE;
 result_id uuid;
BEGIN
 IF _user_id IS NULL OR _recipient_digest IS NULL OR _recipient_digest !~ '^[0-9a-f]{64}$' THEN
  RAISE EXCEPTION 'INVITED_IDENTITY_UNAVAILABLE' USING ERRCODE = '42501';
 END IF;

 SELECT * INTO policy_row
 FROM public.invited_identity_onboarding_policy
 WHERE singleton = true
 FOR UPDATE;
 IF NOT FOUND OR policy_row.enabled IS NOT TRUE
 OR policy_row.user_id IS DISTINCT FROM _user_id
 OR policy_row.recipient_digest IS DISTINCT FROM _recipient_digest THEN
  RAISE EXCEPTION 'INVITED_IDENTITY_UNAVAILABLE' USING ERRCODE = '42501';
 END IF;

 SELECT * INTO invitation
 FROM public.hosted_pilot_invitation
 WHERE singleton = true
 FOR SHARE;
 IF NOT FOUND OR invitation.recipient_digest IS DISTINCT FROM policy_row.recipient_digest
 OR invitation.state IS DISTINCT FROM 'requested' THEN
  RAISE EXCEPTION 'INVITED_IDENTITY_UNAVAILABLE' USING ERRCODE = '42501';
 END IF;

 IF NOT EXISTS (
  SELECT 1 FROM public.institutions i
  WHERE i.id = policy_row.institution_id AND i.active IS TRUE
  FOR SHARE
 ) THEN
  RAISE EXCEPTION 'INVITED_IDENTITY_UNAVAILABLE' USING ERRCODE = '42501';
 END IF;

 SELECT * INTO actor FROM auth.users WHERE id = _user_id FOR SHARE;
 IF NOT FOUND OR actor.email_confirmed_at IS NULL OR actor.is_anonymous IS DISTINCT FROM false
 OR actor.deleted_at IS NOT NULL OR (actor.banned_until IS NOT NULL AND actor.banned_until > clock_timestamp())
 OR EXISTS (SELECT 1 FROM public.platform_staff s WHERE s.user_id = _user_id) THEN
  RAISE EXCEPTION 'INVITED_IDENTITY_UNAVAILABLE' USING ERRCODE = '42501';
 END IF;

 IF policy_row.request_id IS NOT NULL THEN
  SELECT * INTO profile FROM public.student_profiles WHERE user_id = _user_id FOR UPDATE;
  SELECT * INTO request_row FROM public.verification_requests WHERE id = policy_row.request_id FOR UPDATE;
  IF NOT FOUND OR profile.user_id IS DISTINCT FROM _user_id
  OR profile.institution_id IS DISTINCT FROM policy_row.institution_id
  OR profile.suspended IS TRUE
  OR request_row.user_id IS DISTINCT FROM _user_id
  OR request_row.institution_id IS DISTINCT FROM policy_row.institution_id
  OR request_row.method IS DISTINCT FROM 'manual_id'
  OR request_row.expires_at IS DISTINCT FROM policy_row.request_expires_at
  OR request_row.status NOT IN ('pending', 'approved', 'rejected', 'revoked') THEN
   RAISE EXCEPTION 'INVITED_IDENTITY_CORRUPT' USING ERRCODE = '55000';
  END IF;
  RETURN jsonb_build_object(
   'requestId', request_row.id,
   'status', request_row.status,
   'expiresAt', request_row.expires_at
  );
 END IF;

 IF policy_row.request_expires_at <= clock_timestamp()
 OR EXISTS (SELECT 1 FROM public.student_profiles WHERE user_id = _user_id)
 OR EXISTS (SELECT 1 FROM public.verification_requests WHERE user_id = _user_id) THEN
  RAISE EXCEPTION 'INVITED_IDENTITY_UNAVAILABLE' USING ERRCODE = '42501';
 END IF;

 INSERT INTO public.student_profiles(user_id, institution_id, display_name, verified_at, suspended)
 VALUES (_user_id, policy_row.institution_id, 'Student', NULL, false);

 INSERT INTO public.verification_requests(user_id, institution_id, method, status, expires_at)
 VALUES (_user_id, policy_row.institution_id, 'manual_id', 'pending', policy_row.request_expires_at)
 RETURNING id INTO result_id;

 UPDATE public.invited_identity_onboarding_policy
 SET request_id = result_id
 WHERE singleton = true;

 RETURN jsonb_build_object(
  'requestId', result_id,
  'status', 'pending',
  'expiresAt', policy_row.request_expires_at
 );
END
$$;
REVOKE ALL ON FUNCTION public.initialize_invited_identity(uuid, text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.initialize_invited_identity(uuid, text) TO service_role;
