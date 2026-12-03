CREATE FUNCTION public.my_private_identity_status()
RETURNS TABLE(request_id uuid,evidence_state text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
 IF NOT student_creators_private.current_session_active() THEN
  RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501';
 END IF;
 RETURN QUERY
 SELECT recent.id,upload.state
 FROM (
  SELECT request.id,request.user_id,request.created_at
  FROM public.verification_requests request
  WHERE request.user_id=(SELECT auth.uid())
  ORDER BY request.created_at DESC,request.id DESC LIMIT 20
 ) recent
 LEFT JOIN public.private_identity_uploads upload
 ON upload.request_id=recent.id AND upload.owner_id=recent.user_id
 ORDER BY recent.created_at DESC,recent.id DESC;
END
$$;
REVOKE ALL ON FUNCTION public.my_private_identity_status() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.my_private_identity_status() TO authenticated;
