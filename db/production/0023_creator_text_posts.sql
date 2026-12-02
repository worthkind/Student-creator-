-- Additive Q1 text content. No changes to video, course, payment or identity tables.
-- Apply only after separate founder approval. Activation remains OFF in this migration.
CREATE SCHEMA student_text_private;
REVOKE ALL ON SCHEMA student_text_private FROM PUBLIC,anon,authenticated,service_role;
GRANT USAGE ON SCHEMA student_text_private TO anon,authenticated;
CREATE TABLE student_text_private.activation (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton), enabled boolean NOT NULL DEFAULT false
);
INSERT INTO student_text_private.activation(singleton) VALUES(true);
CREATE TABLE student_text_private.posts (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), creator_id uuid NOT NULL REFERENCES public.student_profiles(user_id),
 title text NOT NULL CHECK(length(btrim(title)) BETWEEN 3 AND 160),
 body text NOT NULL CHECK(length(btrim(body)) BETWEEN 3 AND 4000),
 category text NOT NULL CHECK(category IN ('stories','entertainment','campus','events','projects','skills','technology','education','other')),
 visibility text NOT NULL CHECK(visibility IN ('public','students','private')),
 status text NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','in_review','rejected','published','taken_down')),
 version integer NOT NULL DEFAULT 1 CHECK(version>0), rights_attested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 reviewer_id uuid REFERENCES auth.users(id), reviewed_at timestamptz, published_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(), updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(reviewer_id IS NULL OR reviewer_id<>creator_id),
 CHECK(status<>'published' OR (reviewer_id IS NOT NULL AND reviewed_at IS NOT NULL AND published_at IS NOT NULL))
);
CREATE INDEX creator_text_posts_owner ON student_text_private.posts(creator_id,updated_at DESC,id DESC);
CREATE INDEX creator_text_posts_published ON student_text_private.posts(published_at DESC,id DESC) WHERE status='published';
CREATE INDEX creator_text_posts_queue ON student_text_private.posts(updated_at,id) WHERE status='in_review';
CREATE TABLE student_text_private.mutations (
 actor_id uuid NOT NULL REFERENCES auth.users(id), key text NOT NULL CHECK(key ~ '^[A-Za-z0-9_-]{16,128}$'),
 input_hash text NOT NULL CHECK(input_hash ~ '^[a-f0-9]{64}$'), post_id uuid NOT NULL REFERENCES student_text_private.posts(id),
 result jsonb NOT NULL, created_at timestamptz NOT NULL DEFAULT clock_timestamp(), PRIMARY KEY(actor_id,key)
);
ALTER TABLE student_text_private.activation ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_text_private.posts ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_text_private.mutations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA student_text_private FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION student_social_private.preview_allowed(_creator uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT student_social_private.active_session() AND public.affiliation_eligible(_creator)
 AND NOT EXISTS(SELECT 1 FROM public.creator_restrictions WHERE creator_id=_creator AND viewer_id=auth.uid() AND deny_view)
 AND NOT EXISTS(SELECT 1 FROM public.social_contact_blocks WHERE (blocker_id=auth.uid() AND blocked_id=_creator) OR (blocker_id=_creator AND blocked_id=auth.uid()));
$$;
REVOKE ALL ON FUNCTION student_social_private.preview_allowed(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.preview_allowed(uuid) TO authenticated;

CREATE FUNCTION student_text_private.command(_input jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); action text; actor_staff boolean:=false; actor_student boolean:=false;
 target uuid; expected integer; mutation_key text; fingerprint text; previous student_text_private.mutations%ROWTYPE;
 post student_text_private.posts%ROWTYPE; payload jsonb; allowed text[]; term text; creator_filter uuid; row_limit integer;
 title_value text; body_value text; category_value text; visibility_value text; reason_value text;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM student_text_private.activation WHERE singleton AND enabled) THEN
  RAISE EXCEPTION 'TEXT_POSTS_DISABLED' USING ERRCODE='55000'; END IF;
 IF _input IS NULL OR jsonb_typeof(_input)<>'object' OR octet_length(_input::text)>32768 THEN
  RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 action:=_input->>'action';
 IF actor IS NOT NULL OR auth.jwt()->>'role'='authenticated' THEN
  IF NOT coalesce(student_creators_private.current_session_active(),false) THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
  actor_student:=public.affiliation_eligible(actor);
  actor_staff:=public.week7_staff_has_capability(actor,'content.moderate');
 END IF;
 IF action='discover' THEN
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(_input) k WHERE k NOT IN ('action','q','creatorId','limit'))
   OR (_input ? 'q' AND jsonb_typeof(_input->'q')<>'string')
   OR (_input ? 'creatorId' AND jsonb_typeof(_input->'creatorId')<>'string')
   OR (_input ? 'limit' AND (jsonb_typeof(_input->'limit')<>'number' OR (_input->>'limit') !~ '^[0-9]{1,2}$')) THEN
   RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  term:=lower(btrim(coalesce(_input->>'q',''))); row_limit:=coalesce((_input->>'limit')::integer,24);
  IF length(term)>80 OR length(term)=1 OR row_limit NOT BETWEEN 1 AND 24 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  IF _input ? 'creatorId' THEN creator_filter:=(_input->>'creatorId')::uuid; END IF;
  IF actor IS NOT NULL AND NOT actor_student THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
  SELECT coalesce(jsonb_agg(x.payload ORDER BY x.published_at DESC,x.id DESC),'[]'::jsonb) INTO payload FROM (
   SELECT p.id,p.published_at,jsonb_build_object('id',p.id,'creatorId',p.creator_id,'title',p.title,'category',p.category,
    'visibility',p.visibility,'status',p.status,'version',p.version,'publishedAt',p.published_at,'displayName',a.display_name,'handle',a.handle)
    || CASE WHEN actor IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('body',p.body) END AS payload
   FROM student_text_private.posts p JOIN public.creator_public_profiles a ON a.user_id=p.creator_id
   WHERE p.status='published' AND public.affiliation_eligible(p.creator_id)
    AND (creator_filter IS NULL OR p.creator_id=creator_filter)
    AND ((actor IS NULL AND p.visibility='public') OR (actor IS NOT NULL AND p.visibility IN ('public','students')
      AND student_social_private.preview_allowed(p.creator_id)))
    AND (term='' OR strpos(lower(concat_ws(' ',p.title,p.category,a.handle,a.display_name,
       CASE WHEN actor IS NULL THEN '' ELSE p.body END)),term)>0)
   ORDER BY p.published_at DESC,p.id DESC LIMIT row_limit
  ) x;
  RETURN payload;
 END IF;
 IF actor IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
 IF action='queue_access' THEN
  IF _input<>jsonb_build_object('action','queue_access') THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  RETURN to_jsonb(actor_staff);
 END IF;
 IF action IN ('own','queue') THEN
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(_input) k WHERE k<>'action') THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  IF action='queue' AND NOT actor_staff THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  SELECT coalesce(jsonb_agg(x.payload ORDER BY x.updated_at DESC,x.id DESC),'[]'::jsonb) INTO payload FROM (
   SELECT p.id,p.updated_at,jsonb_build_object('id',p.id,'creatorId',p.creator_id,'title',p.title,'body',p.body,'category',p.category,
    'visibility',p.visibility,'status',p.status,'version',p.version,'publishedAt',p.published_at,'displayName',a.display_name,'handle',a.handle) AS payload
   FROM student_text_private.posts p JOIN public.creator_public_profiles a ON a.user_id=p.creator_id
   WHERE (action='own' AND p.creator_id=actor) OR (action='queue' AND p.status='in_review' AND p.creator_id<>actor)
   ORDER BY p.updated_at DESC,p.id DESC LIMIT 50
  ) x;
  RETURN payload;
 END IF;
 IF action IS NULL OR action NOT IN ('create','edit','submit','approve','reject','remove') THEN RAISE EXCEPTION 'INVALID_ACTION' USING ERRCODE='22023'; END IF;
 -- Serialize actor-scoped retries, including simultaneous first requests.
 PERFORM pg_advisory_xact_lock(hashtextextended('student-text-post:'||actor::text,0));
 IF NOT coalesce(student_creators_private.current_session_active(),false) THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
 IF action IN ('create','edit','submit') THEN
  PERFORM 1 FROM public.student_profiles WHERE user_id=actor FOR SHARE;
  IF NOT public.affiliation_eligible(actor) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
 ELSIF action IN ('approve','reject') THEN
  PERFORM 1 FROM public.platform_staff WHERE user_id=actor AND active FOR SHARE;
  PERFORM 1 FROM public.governance_staff_role_grants WHERE user_id=actor FOR SHARE;
  IF NOT public.week7_staff_has_capability(actor,'content.moderate') THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 END IF;
 allowed:=ARRAY['action','key'];
 IF action<>'create' THEN
  allowed:=allowed||ARRAY['id','version'];
  IF jsonb_typeof(_input->'id') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'version') IS DISTINCT FROM 'number'
   OR coalesce(_input->>'version','') !~ '^[1-9][0-9]{0,9}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  target:=(_input->>'id')::uuid; expected:=(_input->>'version')::integer;
  IF expected>=2147483647 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  SELECT * INTO post FROM student_text_private.posts WHERE id=target FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND' USING ERRCODE='P0002'; END IF;
  IF action IN ('edit','submit','remove') AND post.creator_id<>actor THEN
   IF action<>'remove' THEN RAISE EXCEPTION 'NOT_FOUND' USING ERRCODE='P0002'; END IF;
   PERFORM 1 FROM public.platform_staff WHERE user_id=actor AND active FOR SHARE;
   PERFORM 1 FROM public.governance_staff_role_grants WHERE user_id=actor FOR SHARE;
   IF NOT public.week7_staff_has_capability(actor,'content.moderate') THEN RAISE EXCEPTION 'NOT_FOUND' USING ERRCODE='P0002'; END IF;
  END IF;
  IF action IN ('approve','reject') AND post.creator_id=actor THEN RAISE EXCEPTION 'SELF_REVIEW' USING ERRCODE='42501'; END IF;
 END IF;
 IF action IN ('create','edit') THEN
  allowed:=allowed||ARRAY['title','body','category','visibility','rightsAttested'];
  IF jsonb_typeof(_input->'title') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'body') IS DISTINCT FROM 'string'
   OR jsonb_typeof(_input->'category') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'visibility') IS DISTINCT FROM 'string'
   OR _input->'rightsAttested' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  title_value:=btrim(_input->>'title',E' \t\r\n');body_value:=btrim(_input->>'body',E' \t\r\n');category_value:=_input->>'category';visibility_value:=_input->>'visibility';
  IF length(title_value) NOT BETWEEN 3 AND 160 OR length(body_value) NOT BETWEEN 3 AND 4000
   OR title_value ~ '[[:cntrl:]]' OR replace(replace(replace(body_value,chr(9),''),chr(10),''),chr(13),'') ~ '[[:cntrl:]]'
   OR category_value NOT IN ('stories','entertainment','campus','events','projects','skills','technology','education','other')
   OR visibility_value NOT IN ('public','students','private') THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 ELSIF action IN ('approve','reject','remove') THEN
  allowed:=allowed||ARRAY['reason'];reason_value:=btrim(_input->>'reason');
  IF jsonb_typeof(_input->'reason') IS DISTINCT FROM 'string' OR length(reason_value) NOT BETWEEN 5 AND 1000 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 END IF;
 mutation_key:=_input->>'key';
 IF jsonb_typeof(_input->'key') IS DISTINCT FROM 'string' OR coalesce(mutation_key,'') !~ '^[A-Za-z0-9_-]{16,128}$'
  OR EXISTS(SELECT 1 FROM jsonb_object_keys(_input) k WHERE NOT(k=ANY(allowed))) THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 IF NOT coalesce(student_creators_private.current_session_active(),false) THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
 fingerprint:=encode(sha256(convert_to(_input::text,'UTF8')),'hex');
 SELECT * INTO previous FROM student_text_private.mutations WHERE actor_id=actor AND key=mutation_key;
 IF FOUND THEN
  IF previous.input_hash<>fingerprint THEN RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT' USING ERRCODE='23505'; END IF;
  RETURN previous.result;
 END IF;
 IF (SELECT count(*) FROM student_text_private.mutations WHERE actor_id=actor AND created_at>clock_timestamp()-interval '1 hour')>=120 THEN
  RAISE EXCEPTION 'RATE_LIMIT' USING ERRCODE='P0001'; END IF;
 IF action='create' THEN
  IF NOT EXISTS(SELECT 1 FROM public.creator_public_profiles WHERE user_id=actor) THEN RAISE EXCEPTION 'PROFILE_REQUIRED' USING ERRCODE='42501'; END IF;
  INSERT INTO student_text_private.posts(creator_id,title,body,category,visibility) VALUES(actor,title_value,body_value,category_value,visibility_value) RETURNING * INTO post;
 ELSE
  IF post.version<>expected THEN RAISE EXCEPTION 'STALE_VERSION' USING ERRCODE='23505'; END IF;
  IF action='edit' AND post.status IN ('draft','rejected') THEN
   UPDATE student_text_private.posts SET title=title_value,body=body_value,category=category_value,visibility=visibility_value,
    status='draft',reviewer_id=NULL,reviewed_at=NULL,rights_attested_at=clock_timestamp(),version=version+1,updated_at=clock_timestamp() WHERE id=target RETURNING * INTO post;
  ELSIF action='submit' AND post.status='draft' THEN
   UPDATE student_text_private.posts SET status='in_review',version=version+1,updated_at=clock_timestamp() WHERE id=target RETURNING * INTO post;
  ELSIF action IN ('approve','reject') AND post.status='in_review' THEN
   IF action='approve' AND NOT public.affiliation_eligible(post.creator_id) THEN RAISE EXCEPTION 'CREATOR_UNAVAILABLE' USING ERRCODE='42501'; END IF;
   UPDATE student_text_private.posts SET status=CASE WHEN action='approve' THEN 'published' ELSE 'rejected' END,
    reviewer_id=actor,reviewed_at=clock_timestamp(),published_at=CASE WHEN action='approve' THEN clock_timestamp() ELSE NULL END,
    version=version+1,updated_at=clock_timestamp() WHERE id=target RETURNING * INTO post;
  ELSIF action='remove' AND post.status<>'taken_down' THEN
   UPDATE student_text_private.posts SET status='taken_down',version=version+1,updated_at=clock_timestamp() WHERE id=target RETURNING * INTO post;
  ELSE RAISE EXCEPTION 'INVALID_STATE' USING ERRCODE='23505'; END IF;
 END IF;
 payload:=jsonb_build_object('id',post.id,'status',post.status,'version',post.version);
 INSERT INTO student_text_private.mutations(actor_id,key,input_hash,post_id,result) VALUES(actor,mutation_key,fingerprint,post.id,payload);
 INSERT INTO public.audit_events(actor_id,action,target_kind,target_id,reason) VALUES(actor,'creator.text_post.'||action,'creator_text_post',post.id,reason_value);
 RETURN payload;
END $$;
REVOKE ALL ON FUNCTION student_text_private.command(jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_text_private.command(jsonb) TO anon,authenticated;
CREATE FUNCTION public.creator_text_post_command(_input jsonb) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT student_text_private.command(_input);
$$;
REVOKE ALL ON FUNCTION public.creator_text_post_command(jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.creator_text_post_command(jsonb) TO anon,authenticated;

-- Make eligible text-only creators discoverable through the existing public
-- alias table. Preserve existing course/video policies; never reveal evidence.
CREATE FUNCTION student_text_private.profile_visible(_creator uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM student_text_private.activation WHERE singleton AND enabled)
 AND public.affiliation_eligible(_creator)
 AND EXISTS(SELECT 1 FROM student_text_private.posts p WHERE p.creator_id=_creator AND p.status='published'
  AND ((auth.uid() IS NULL AND auth.jwt()->>'role'='anon' AND p.visibility='public')
   OR (auth.uid() IS NOT NULL AND student_creators_private.current_session_active()
     AND public.affiliation_eligible(auth.uid()) AND student_social_private.preview_allowed(_creator)
     AND p.visibility IN ('public','students'))));
$$;
REVOKE ALL ON FUNCTION student_text_private.profile_visible(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_text_private.profile_visible(uuid) TO anon,authenticated;
CREATE POLICY read_approved_creator_text_profile ON public.creator_public_profiles FOR SELECT TO anon,authenticated
 USING(student_text_private.profile_visible(user_id));
