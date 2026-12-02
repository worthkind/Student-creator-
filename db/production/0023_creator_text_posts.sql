-- Production migration 0023; based on the disposable contracts in tasks/W04-social.
-- Additive only: creates creator text posts, engagement, moderation and profile paging.
-- Not applied to the hosted project; social feature flags remain disabled until approved deployment.
BEGIN;
-- General creator text posts: separate from course-scoped community discussions.
CREATE TABLE public.social_creator_posts (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 author_id uuid NOT NULL REFERENCES public.student_profiles(user_id) ON DELETE CASCADE,
 institution_id uuid NOT NULL REFERENCES public.institutions(id),
 body text NOT NULL CHECK(length(btrim(body)) BETWEEN 3 AND 2000),
 visibility text NOT NULL CHECK(visibility IN ('public','campus')),
 creation_key text NOT NULL CHECK(creation_key ~ '^[A-Za-z0-9_-]{16,128}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 hidden_at timestamptz,
 UNIQUE(author_id,creation_key)
);
CREATE INDEX social_creator_posts_public_feed ON public.social_creator_posts(created_at DESC,id DESC) WHERE visibility='public' AND hidden_at IS NULL;
CREATE INDEX social_creator_posts_campus_feed ON public.social_creator_posts(institution_id,created_at DESC,id DESC) WHERE visibility='campus' AND hidden_at IS NULL;
CREATE INDEX social_creator_posts_author_quota ON public.social_creator_posts(author_id,created_at DESC);
CREATE TABLE public.social_creator_post_reports (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 post_id uuid NOT NULL REFERENCES public.social_creator_posts(id),
 reporter_id uuid NOT NULL REFERENCES public.student_profiles(user_id),
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
 status text NOT NULL DEFAULT 'open' CHECK(status IN ('open','hidden','dismissed')),
 reviewer_id uuid REFERENCES auth.users(id),
 review_note text,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(post_id,reporter_id)
);
CREATE INDEX social_creator_post_report_quota ON public.social_creator_post_reports(reporter_id,created_at DESC);
ALTER TABLE public.social_creator_posts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.social_creator_post_reports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.social_creator_posts,public.social_creator_post_reports FROM PUBLIC,anon,authenticated;
GRANT SELECT(id,author_id,body,visibility,created_at) ON public.social_creator_posts TO authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.social_creator_posts,public.social_creator_post_reports TO service_role;

CREATE FUNCTION student_social_private.creator_post_visible(_id uuid,_author uuid,_institution uuid,_visibility text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT student_social_private.active_session() AND public.affiliation_eligible(auth.uid())
 AND public.affiliation_eligible(_author)
 AND EXISTS(SELECT 1 FROM public.creator_public_profiles p WHERE p.user_id=_author)
 AND (_visibility='public' OR (_visibility='campus' AND EXISTS(
   SELECT 1 FROM public.student_profiles viewer WHERE viewer.user_id=auth.uid() AND viewer.institution_id=_institution)))
 AND NOT EXISTS(SELECT 1 FROM public.creator_restrictions r WHERE r.creator_id=_author AND r.viewer_id=auth.uid() AND r.deny_view)
 AND NOT EXISTS(SELECT 1 FROM public.social_contact_blocks b WHERE (b.blocker_id=auth.uid() AND b.blocked_id=_author) OR (b.blocker_id=_author AND b.blocked_id=auth.uid()))
 AND EXISTS(SELECT 1 FROM public.social_creator_posts post WHERE post.id=_id AND post.hidden_at IS NULL);
$$;
REVOKE ALL ON FUNCTION student_social_private.creator_post_visible(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.creator_post_visible(uuid,uuid,uuid,text) TO authenticated;
CREATE POLICY visible_creator_posts ON public.social_creator_posts FOR SELECT TO authenticated
 USING(student_social_private.creator_post_visible(id,author_id,institution_id,visibility));
CREATE POLICY active_social_session ON public.social_creator_posts AS RESTRICTIVE FOR ALL TO authenticated
 USING((SELECT student_social_private.active_session())) WITH CHECK((SELECT student_social_private.active_session()));

CREATE FUNCTION student_social_private.creator_post_action(_action text,_input jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); school uuid; item uuid; existing public.social_creator_posts%ROWTYPE; body text; key text; visibility text; reason text; target uuid; changed integer;
BEGIN
 IF NOT student_social_private.active_session() OR NOT public.affiliation_eligible(actor) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _input IS NULL OR jsonb_typeof(_input)<>'object' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 IF _action='create' THEN
   IF _input-ARRAY['text','visibility','creationKey']<>'{}'::jsonb OR jsonb_typeof(_input->'text') IS DISTINCT FROM 'string'
     OR jsonb_typeof(_input->'visibility') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'creationKey') IS DISTINCT FROM 'string'
     THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
   body:=btrim(_input->>'text'); visibility:=_input->>'visibility'; key:=_input->>'creationKey';
   IF length(body) NOT BETWEEN 3 AND 2000 OR visibility NOT IN ('public','campus') OR key !~ '^[A-Za-z0-9_-]{16,128}$'
     THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
   IF NOT EXISTS(SELECT 1 FROM public.creator_public_profiles WHERE user_id=actor) THEN RAISE EXCEPTION 'CREATOR_PROFILE_REQUIRED' USING ERRCODE='P0001'; END IF;
   SELECT institution_id INTO school FROM public.student_profiles WHERE user_id=actor;
   PERFORM pg_advisory_xact_lock(hashtextextended('student-social-creator-post:'||actor::text,0));
   SELECT * INTO existing FROM public.social_creator_posts WHERE author_id=actor AND creation_key=key;
   IF FOUND THEN
     IF existing.body<>body OR existing.visibility<>visibility THEN RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT' USING ERRCODE='23505'; END IF;
     IF existing.hidden_at IS NOT NULL THEN RAISE EXCEPTION 'POST_UNAVAILABLE' USING ERRCODE='P0002'; END IF;
     RETURN jsonb_build_object('id',existing.id,'replayed',true);
   END IF;
   IF (SELECT count(*) FROM public.social_creator_posts WHERE author_id=actor AND created_at>clock_timestamp()-interval '1 hour')>=15
     THEN RAISE EXCEPTION 'POST_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
   INSERT INTO public.social_creator_posts(author_id,institution_id,body,visibility,creation_key)
   VALUES(actor,school,body,visibility,key) RETURNING id INTO item;
   INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'social.creator_post.created','creator_post',item);
   RETURN jsonb_build_object('id',item,'replayed',false);
 ELSIF _action='report' THEN
   IF _input-ARRAY['postId','reason']<>'{}'::jsonb OR jsonb_typeof(_input->'postId') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'reason') IS DISTINCT FROM 'string'
     THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
   target:=(_input->>'postId')::uuid; reason:=btrim(_input->>'reason');
   IF target IS NULL OR length(reason) NOT BETWEEN 10 AND 1000 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
   IF NOT EXISTS(SELECT 1 FROM public.social_creator_posts p WHERE p.id=target AND p.author_id<>actor AND student_social_private.creator_post_visible(p.id,p.author_id,p.institution_id,p.visibility))
     THEN RAISE EXCEPTION 'POST_UNAVAILABLE' USING ERRCODE='P0002'; END IF;
   PERFORM pg_advisory_xact_lock(hashtextextended('student-social-creator-post-report:'||actor::text,0));
   IF (SELECT count(*) FROM public.social_creator_post_reports WHERE reporter_id=actor AND created_at>clock_timestamp()-interval '1 hour')>=10
     THEN RAISE EXCEPTION 'CREATOR_POST_REPORT_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
   INSERT INTO public.social_creator_post_reports(post_id,reporter_id,reason) VALUES(target,actor,reason) RETURNING id INTO item;
   INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'social.creator_post.reported','creator_post_report',item);
   RETURN jsonb_build_object('id',item);
 END IF;
 RAISE EXCEPTION 'INVALID_ACTION' USING ERRCODE='22023';
END $$;
REVOKE ALL ON FUNCTION student_social_private.creator_post_action(text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.creator_post_action(text,jsonb) TO authenticated;
CREATE FUNCTION public.social_creator_post_action(_action text,_input jsonb DEFAULT '{}'::jsonb)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT student_social_private.creator_post_action(_action,_input); $$;
REVOKE ALL ON FUNCTION public.social_creator_post_action(text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.social_creator_post_action(text,jsonb) TO authenticated;

CREATE FUNCTION public.social_creator_post_page(_before_created timestamptz DEFAULT NULL,_before_id uuid DEFAULT NULL,_limit integer DEFAULT 30)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE result jsonb;
BEGIN
 IF NOT student_social_private.active_session() OR NOT public.affiliation_eligible(auth.uid()) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _limit IS NULL OR _limit NOT BETWEEN 1 AND 50 OR ((_before_created IS NULL)<>(_before_id IS NULL)) THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.created_at DESC,q.id DESC),'[]'::jsonb) INTO result FROM (
   SELECT p.id,p.author_id AS "authorId",cp.handle,cp.display_name AS "displayName",p.body,p.visibility,p.created_at
   FROM public.social_creator_posts p JOIN public.creator_public_profiles cp ON cp.user_id=p.author_id
   WHERE student_social_private.creator_post_visible(p.id,p.author_id,p.institution_id,p.visibility)
     AND (_before_created IS NULL OR (p.created_at,p.id)<(_before_created,_before_id))
   ORDER BY p.created_at DESC,p.id DESC LIMIT _limit
 ) q;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.social_creator_post_page(timestamptz,uuid,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.social_creator_post_page(timestamptz,uuid,integer) TO authenticated;

CREATE FUNCTION public.social_creator_post_report_queue(_limit integer DEFAULT 100)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); result jsonb;
BEGIN
 IF NOT student_social_private.active_session() OR NOT EXISTS(SELECT 1 FROM public.platform_staff WHERE user_id=actor AND role='admin' AND active)
   THEN RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _limit IS NULL OR _limit NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.created_at,q.id),'[]'::jsonb) INTO result FROM (
   SELECT r.id,r.post_id AS "postId",r.reporter_id AS "reporterId",p.author_id AS "authorId",r.reason,p.body,r.created_at
   FROM public.social_creator_post_reports r JOIN public.social_creator_posts p ON p.id=r.post_id
   WHERE r.status='open' ORDER BY r.created_at,r.id LIMIT _limit
 ) q;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.social_creator_post_report_queue(integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.social_creator_post_report_queue(integer) TO authenticated;

CREATE FUNCTION student_social_private.review_creator_post_report(_id uuid,_decision text,_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); post uuid; new_status text; changed integer;
BEGIN
 IF NOT student_social_private.active_session() OR NOT EXISTS(SELECT 1 FROM public.platform_staff WHERE user_id=actor AND role='admin' AND active)
   THEN RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _id IS NULL OR _decision IS NULL OR _decision NOT IN('hide','dismiss') OR _reason IS NULL OR length(btrim(_reason)) NOT BETWEEN 5 AND 1000
   THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 SELECT post_id INTO post FROM public.social_creator_post_reports WHERE id=_id AND status='open' FOR UPDATE;
 IF post IS NULL THEN RAISE EXCEPTION 'REPORT_CONFLICT' USING ERRCODE='P0002'; END IF;
 new_status:=CASE WHEN _decision='hide' THEN 'hidden' ELSE 'dismissed' END;
 IF _decision='hide' THEN
   UPDATE public.social_creator_posts SET hidden_at=coalesce(hidden_at,clock_timestamp()) WHERE id=post;
   UPDATE public.social_creator_post_reports SET status='hidden',reviewer_id=actor,review_note=btrim(_reason)
    WHERE post_id=post AND status='open';
   GET DIAGNOSTICS changed=ROW_COUNT;
 ELSE
   UPDATE public.social_creator_post_reports SET status='dismissed',reviewer_id=actor,review_note=btrim(_reason)
    WHERE id=_id AND status='open';
   GET DIAGNOSTICS changed=ROW_COUNT;
 END IF;
 IF changed=0 THEN RAISE EXCEPTION 'REPORT_CONFLICT' USING ERRCODE='P0002'; END IF;
 INSERT INTO public.audit_events(actor_id,action,target_kind,target_id,reason)
 VALUES(actor,'social.creator_post.'||new_status,'creator_post_report',_id,btrim(_reason));
 RETURN jsonb_build_object('id',_id,'postId',post,'status',new_status);
END $$;
REVOKE ALL ON FUNCTION student_social_private.review_creator_post_report(uuid,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.review_creator_post_report(uuid,text,text) TO authenticated;
CREATE FUNCTION public.social_review_creator_post_report(_id uuid,_decision text,_reason text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT student_social_private.review_creator_post_report(_id,_decision,_reason); $$;
REVOKE ALL ON FUNCTION public.social_review_creator_post_report(uuid,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.social_review_creator_post_report(uuid,text,text) TO authenticated;
CREATE TABLE public.social_creator_post_likes (
 post_id uuid NOT NULL REFERENCES public.social_creator_posts(id) ON DELETE CASCADE,
 user_id uuid NOT NULL REFERENCES public.student_profiles(user_id) ON DELETE CASCADE,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(post_id,user_id)
);
CREATE INDEX social_creator_post_likes_user ON public.social_creator_post_likes(user_id,created_at DESC);
ALTER TABLE public.social_creator_post_likes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.social_creator_post_likes FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.social_creator_post_likes TO service_role;

CREATE FUNCTION student_social_private.creator_post_like_action(_post uuid,_enabled boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); changed integer; current_likes bigint; already_liked boolean;
BEGIN
 IF NOT student_social_private.active_session() OR NOT public.affiliation_eligible(actor) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _post IS NULL OR _enabled IS NULL THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.social_creator_posts p WHERE p.id=_post AND student_social_private.creator_post_visible(p.id,p.author_id,p.institution_id,p.visibility))
   THEN RAISE EXCEPTION 'POST_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('student-social-post-like:'||actor::text,0));
 IF _enabled THEN
   IF EXISTS(SELECT 1 FROM public.social_creator_post_likes WHERE post_id=_post AND user_id=actor) THEN
     already_liked:=true;
   ELSE
     IF (SELECT count(*) FROM public.audit_events WHERE actor_id=actor AND action='social.creator_post.liked' AND created_at>clock_timestamp()-interval '1 hour')>=60
       THEN RAISE EXCEPTION 'LIKE_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
     INSERT INTO public.social_creator_post_likes(post_id,user_id) VALUES(_post,actor) ON CONFLICT DO NOTHING;
     GET DIAGNOSTICS changed=ROW_COUNT;
     IF changed>0 THEN INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'social.creator_post.liked','creator_post',_post); END IF;
     already_liked:=true;
   END IF;
 ELSE
   DELETE FROM public.social_creator_post_likes WHERE post_id=_post AND user_id=actor;
   GET DIAGNOSTICS changed=ROW_COUNT;
   IF changed>0 THEN INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'social.creator_post.unliked','creator_post',_post); END IF;
   already_liked:=false;
 END IF;
 SELECT count(*) INTO current_likes FROM public.social_creator_post_likes l
 WHERE l.post_id=_post AND public.affiliation_eligible(l.user_id);
 RETURN jsonb_build_object('liked',already_liked,'likesCount',current_likes,'replayed',_enabled AND already_liked AND changed IS DISTINCT FROM 1);
END $$;
REVOKE ALL ON FUNCTION student_social_private.creator_post_like_action(uuid,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.creator_post_like_action(uuid,boolean) TO authenticated;
CREATE FUNCTION public.social_creator_post_like_action(_post uuid,_enabled boolean)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT student_social_private.creator_post_like_action(_post,_enabled); $$;
REVOKE ALL ON FUNCTION public.social_creator_post_like_action(uuid,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.social_creator_post_like_action(uuid,boolean) TO authenticated;
CREATE TABLE public.social_creator_post_comments (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 post_id uuid NOT NULL REFERENCES public.social_creator_posts(id) ON DELETE CASCADE,
 author_id uuid NOT NULL REFERENCES public.student_profiles(user_id) ON DELETE CASCADE,
 body text NOT NULL CHECK(length(btrim(body)) BETWEEN 3 AND 800),
 creation_key text NOT NULL CHECK(creation_key ~ '^[A-Za-z0-9_-]{16,128}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 hidden_at timestamptz,
 UNIQUE(author_id,creation_key),
 UNIQUE(id,post_id)
);
CREATE INDEX social_creator_post_comments_page ON public.social_creator_post_comments(post_id,created_at DESC,id DESC) WHERE hidden_at IS NULL;
CREATE INDEX social_creator_post_comments_author_quota ON public.social_creator_post_comments(author_id,created_at DESC);
CREATE TABLE public.social_creator_post_comment_reports (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 comment_id uuid NOT NULL REFERENCES public.social_creator_post_comments(id) ON DELETE CASCADE,
 reporter_id uuid NOT NULL REFERENCES public.student_profiles(user_id) ON DELETE CASCADE,
 reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 10 AND 1000),
 status text NOT NULL DEFAULT 'open' CHECK(status IN ('open','hidden','dismissed')),
 reviewer_id uuid REFERENCES auth.users(id),
 review_note text,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(comment_id,reporter_id)
);
CREATE INDEX social_creator_post_comment_reports_queue ON public.social_creator_post_comment_reports(created_at,id) WHERE status='open';
CREATE INDEX social_creator_post_comment_reports_quota ON public.social_creator_post_comment_reports(reporter_id,created_at DESC);
ALTER TABLE public.social_creator_post_comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.social_creator_post_comment_reports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.social_creator_post_comments,public.social_creator_post_comment_reports FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.social_creator_post_comments,public.social_creator_post_comment_reports TO service_role;

CREATE FUNCTION student_social_private.creator_post_comment_visible(_id uuid,_post uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT student_social_private.active_session() AND public.affiliation_eligible(auth.uid())
 AND EXISTS(SELECT 1 FROM public.social_creator_post_comments c WHERE c.id=_id AND c.post_id=_post AND c.hidden_at IS NULL AND public.affiliation_eligible(c.author_id)
 AND NOT EXISTS(SELECT 1 FROM public.social_contact_blocks b WHERE (b.blocker_id=auth.uid() AND b.blocked_id=c.author_id) OR (b.blocker_id=c.author_id AND b.blocked_id=auth.uid())))
 AND EXISTS(SELECT 1 FROM public.social_creator_posts p WHERE p.id=_post AND student_social_private.creator_post_visible(p.id,p.author_id,p.institution_id,p.visibility));
$$;
REVOKE ALL ON FUNCTION student_social_private.creator_post_comment_visible(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.creator_post_comment_visible(uuid,uuid) TO authenticated;

CREATE FUNCTION public.social_creator_post_comments_page(_post uuid,_before_created timestamptz DEFAULT NULL,_before_id uuid DEFAULT NULL,_limit integer DEFAULT 30)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE result jsonb;
BEGIN
 IF NOT student_social_private.active_session() OR NOT public.affiliation_eligible(auth.uid()) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _post IS NULL OR _limit IS NULL OR _limit NOT BETWEEN 1 AND 50 OR ((_before_created IS NULL)<> (_before_id IS NULL)) THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.social_creator_posts p WHERE p.id=_post AND student_social_private.creator_post_visible(p.id,p.author_id,p.institution_id,p.visibility)) THEN RAISE EXCEPTION 'POST_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(jsonb_agg(to_jsonb(q) ORDER BY q."createdAt" DESC,q.id DESC),'[]'::jsonb) INTO result FROM (
  SELECT c.id,c.post_id AS "postId",c.author_id AS "authorId",COALESCE(cp.handle,'student') AS handle,COALESCE(cp.display_name,'Student') AS "displayName",c.body,c.created_at AS "createdAt"
  FROM public.social_creator_post_comments c LEFT JOIN public.creator_public_profiles cp ON cp.user_id=c.author_id
  WHERE c.post_id=_post AND student_social_private.creator_post_comment_visible(c.id,c.post_id)
    AND (_before_created IS NULL OR (c.created_at,c.id)<(_before_created,_before_id))
  ORDER BY c.created_at DESC,c.id DESC LIMIT _limit
 ) q;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.social_creator_post_comments_page(uuid,timestamptz,uuid,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.social_creator_post_comments_page(uuid,timestamptz,uuid,integer) TO authenticated;

CREATE FUNCTION student_social_private.creator_post_comment_action(_action text,_post uuid,_input jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); creator uuid; item uuid; message text; key text; reason text; previous public.social_creator_post_comments%ROWTYPE; changed integer;
BEGIN
 IF NOT student_social_private.active_session() OR NOT public.affiliation_eligible(actor) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _post IS NULL OR _input IS NULL OR jsonb_typeof(_input)<>'object' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('student-social-post-comment-actor:'||actor::text,0));
 PERFORM pg_advisory_xact_lock(hashtextextended('student-social-post-comment:'||_post::text,0));
 IF _action='remove' THEN
  IF _input-ARRAY['commentId']<>'{}'::jsonb THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  item:=(_input->>'commentId')::uuid;
  SELECT c.* INTO previous FROM public.social_creator_post_comments c JOIN public.social_creator_posts p ON p.id=c.post_id
   WHERE c.id=item AND c.post_id=_post AND (c.author_id=actor OR p.author_id=actor);
  IF NOT FOUND THEN RAISE EXCEPTION 'COMMENT_NOT_FOUND' USING ERRCODE='P0002'; END IF;
  UPDATE public.social_creator_post_comments SET hidden_at=clock_timestamp() WHERE id=item AND hidden_at IS NULL;
  GET DIAGNOSTICS changed=ROW_COUNT;
  IF changed>0 THEN
   UPDATE public.social_creator_post_comment_reports SET status='dismissed',review_note='Comment removed by author or creator'
    WHERE comment_id=item AND status='open';
   INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'social.creator_post_comment.removed','creator_post_comment',item);
  END IF;
  RETURN jsonb_build_object('removed',true,'replayed',changed=0);
 END IF;
 IF NOT EXISTS(SELECT 1 FROM public.social_creator_posts p WHERE p.id=_post AND student_social_private.creator_post_visible(p.id,p.author_id,p.institution_id,p.visibility)) THEN RAISE EXCEPTION 'POST_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 IF _action='create' THEN
  IF _input-ARRAY['text','creationKey']<>'{}'::jsonb OR jsonb_typeof(_input->'text') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'creationKey') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  message:=btrim(_input->>'text');key:=_input->>'creationKey';
  IF length(message) NOT BETWEEN 3 AND 800 OR key !~ '^[A-Za-z0-9_-]{16,128}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  SELECT author_id INTO creator FROM public.social_creator_posts WHERE id=_post;
  IF EXISTS(SELECT 1 FROM public.creator_restrictions r WHERE r.creator_id=creator AND r.viewer_id=actor AND r.deny_comment) THEN RAISE EXCEPTION 'COMMENT_RESTRICTED' USING ERRCODE='42501'; END IF;
  SELECT * INTO previous FROM public.social_creator_post_comments WHERE author_id=actor AND creation_key=key;
  IF FOUND THEN
   IF previous.post_id<>_post OR previous.body<>message THEN RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT' USING ERRCODE='23505'; END IF;
   IF previous.hidden_at IS NOT NULL THEN RAISE EXCEPTION 'COMMENT_UNAVAILABLE' USING ERRCODE='P0002'; END IF;
   RETURN jsonb_build_object('id',previous.id,'replayed',true);
  END IF;
  IF (SELECT count(*) FROM public.social_creator_post_comments WHERE author_id=actor AND created_at>clock_timestamp()-interval '1 hour')>=20 THEN RAISE EXCEPTION 'COMMENT_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
  INSERT INTO public.social_creator_post_comments(post_id,author_id,body,creation_key) VALUES(_post,actor,message,key) RETURNING id INTO item;
  INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'social.creator_post_comment.created','creator_post_comment',item);
  RETURN jsonb_build_object('id',item,'replayed',false);
 ELSIF _action='report' THEN
  IF _input-ARRAY['commentId','reason']<>'{}'::jsonb OR jsonb_typeof(_input->'reason') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  item:=(_input->>'commentId')::uuid;reason:=btrim(_input->>'reason');
  IF item IS NULL OR length(reason) NOT BETWEEN 10 AND 1000 OR NOT student_social_private.creator_post_comment_visible(item,_post) THEN RAISE EXCEPTION 'COMMENT_UNAVAILABLE' USING ERRCODE='P0002'; END IF;
  IF EXISTS(SELECT 1 FROM public.social_creator_post_comments WHERE id=item AND author_id=actor) THEN RAISE EXCEPTION 'CANNOT_REPORT_SELF' USING ERRCODE='42501'; END IF;
  IF (SELECT count(*) FROM public.social_creator_post_comment_reports WHERE reporter_id=actor AND created_at>clock_timestamp()-interval '1 hour')>=10 THEN RAISE EXCEPTION 'REPORT_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
  INSERT INTO public.social_creator_post_comment_reports(comment_id,reporter_id,reason) VALUES(item,actor,reason) RETURNING id INTO item;
  INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'social.creator_post_comment.reported','creator_post_comment_report',item);
  RETURN jsonb_build_object('id',item);
 END IF;
 RAISE EXCEPTION 'INVALID_ACTION' USING ERRCODE='22023';
END $$;
REVOKE ALL ON FUNCTION student_social_private.creator_post_comment_action(text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.creator_post_comment_action(text,uuid,jsonb) TO authenticated;
CREATE FUNCTION public.social_creator_post_comment_action(_action text,_post uuid,_input jsonb)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT student_social_private.creator_post_comment_action(_action,_post,_input); $$;
REVOKE ALL ON FUNCTION public.social_creator_post_comment_action(text,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.social_creator_post_comment_action(text,uuid,jsonb) TO authenticated;

CREATE FUNCTION public.social_creator_post_comment_report_queue(_limit integer DEFAULT 100)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid();result jsonb;
BEGIN
 IF NOT student_social_private.active_session() OR NOT EXISTS(SELECT 1 FROM public.platform_staff WHERE user_id=actor AND role='admin' AND active) THEN RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _limit IS NULL OR _limit NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 SELECT COALESCE(jsonb_agg(to_jsonb(q) ORDER BY q."createdAt",q.id),'[]'::jsonb) INTO result FROM (
  SELECT r.id,r.comment_id AS "commentId",r.reason,r.created_at AS "createdAt",c.post_id AS "postId",c.body,c.author_id AS "authorId",p.handle,p.display_name AS "displayName"
  FROM public.social_creator_post_comment_reports r JOIN public.social_creator_post_comments c ON c.id=r.comment_id
  LEFT JOIN public.creator_public_profiles p ON p.user_id=c.author_id WHERE r.status='open' ORDER BY r.created_at,r.id LIMIT _limit
 ) q;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.social_creator_post_comment_report_queue(integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.social_creator_post_comment_report_queue(integer) TO authenticated;
CREATE FUNCTION public.social_review_creator_post_comment_report(_id uuid,_decision text,_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid();report public.social_creator_post_comment_reports%ROWTYPE;
BEGIN
 IF NOT student_social_private.active_session() OR NOT EXISTS(SELECT 1 FROM public.platform_staff WHERE user_id=actor AND role='admin' AND active) THEN RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _id IS NULL OR _decision NOT IN ('hide','dismiss') OR _reason IS NULL OR length(btrim(_reason)) NOT BETWEEN 5 AND 1000 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('student-social-post-comment-review:'||_id::text,0));
 SELECT * INTO report FROM public.social_creator_post_comment_reports WHERE id=_id AND status='open' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'REPORT_NOT_OPEN' USING ERRCODE='P0002'; END IF;
 UPDATE public.social_creator_post_comment_reports SET status=CASE WHEN _decision='hide' THEN 'hidden' ELSE 'dismissed' END,reviewer_id=actor,review_note=btrim(_reason) WHERE id=_id;
 IF _decision='hide' THEN UPDATE public.social_creator_post_comments SET hidden_at=COALESCE(hidden_at,clock_timestamp()) WHERE id=report.comment_id; END IF;
 IF _decision='hide' THEN
 UPDATE public.social_creator_post_comment_reports SET status='dismissed',reviewer_id=actor,review_note='Resolved with comment hide' WHERE comment_id=report.comment_id AND id<>_id AND status='open';
 END IF;
 INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'social.creator_post_comment.report_reviewed','creator_post_comment_report',_id);
 RETURN jsonb_build_object('id',_id,'commentId',report.comment_id,'status',CASE WHEN _decision='hide' THEN 'hidden' ELSE 'dismissed' END);
END $$;
REVOKE ALL ON FUNCTION public.social_review_creator_post_comment_report(uuid,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.social_review_creator_post_comment_report(uuid,text,text) TO authenticated;
CREATE FUNCTION student_social_private.creator_has_public_text_work(_creator uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT _creator IS NOT NULL AND public.affiliation_eligible(_creator)
 AND EXISTS(SELECT 1 FROM public.social_creator_posts p JOIN public.institutions i ON i.id=p.institution_id
   WHERE p.author_id=_creator AND p.visibility='public' AND p.hidden_at IS NULL AND i.active);
$$;
REVOKE ALL ON FUNCTION student_social_private.creator_has_public_text_work(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.creator_has_public_text_work(uuid) TO anon,authenticated;
DROP POLICY read_approved_creator_public_profile ON public.creator_public_profiles;
CREATE POLICY read_approved_creator_public_profile ON public.creator_public_profiles FOR SELECT TO anon,authenticated
 USING(public.creator_has_approved_public_work(user_id) OR student_social_private.creator_has_public_text_work(user_id));

CREATE FUNCTION public.social_creator_post_author_page(_creator uuid,_before_created timestamptz DEFAULT NULL,_before_id uuid DEFAULT NULL,_limit integer DEFAULT 30)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid();result jsonb;
BEGIN
 IF NOT student_social_private.active_session() OR NOT public.affiliation_eligible(actor) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _creator IS NULL OR _limit IS NULL OR _limit NOT BETWEEN 1 AND 50 OR ((_before_created IS NULL)<> (_before_id IS NULL)) THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 SELECT COALESCE(jsonb_agg(to_jsonb(q) ORDER BY q."publishedAt" DESC,q.id DESC),'[]'::jsonb) INTO result FROM (
  SELECT p.id,p.author_id AS "creatorId",p.institution_id AS "institutionId",i.name AS "institutionName",
   p.body AS title,p.body AS description,p.body AS "previewText",p.created_at AS "publishedAt",cp.handle,cp.display_name AS "displayName",p.visibility,
   false AS paid,0 AS "priceKobo",
   (SELECT count(*)::integer FROM public.social_creator_post_likes l WHERE l.post_id=p.id AND public.affiliation_eligible(l.user_id)) AS "likesCount",
   EXISTS(SELECT 1 FROM public.social_creator_post_likes l WHERE l.post_id=p.id AND l.user_id=actor) AS "likedByMe",
   (SELECT count(*)::integer FROM public.social_creator_post_comments c WHERE c.post_id=p.id AND student_social_private.creator_post_comment_visible(c.id,c.post_id)) AS "commentsCount",
   EXISTS(SELECT 1 FROM public.social_creator_follows f WHERE f.follower_id=actor AND f.creator_id=p.author_id) AS following
  FROM public.social_creator_posts p JOIN public.institutions i ON i.id=p.institution_id JOIN public.creator_public_profiles cp ON cp.user_id=p.author_id
  WHERE p.author_id=_creator AND i.active AND student_social_private.creator_post_visible(p.id,p.author_id,p.institution_id,p.visibility)
   AND (_before_created IS NULL OR (p.created_at,p.id)<(_before_created,_before_id))
  ORDER BY p.created_at DESC,p.id DESC LIMIT _limit
 ) q;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.social_creator_post_author_page(uuid,timestamptz,uuid,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.social_creator_post_author_page(uuid,timestamptz,uuid,integer) TO authenticated;
CREATE FUNCTION student_social_private.creator_has_visible_text_work(_creator uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM public.social_creator_posts p WHERE p.author_id=_creator
 AND student_social_private.creator_post_visible(p.id,p.author_id,p.institution_id,p.visibility));
$$;
REVOKE ALL ON FUNCTION student_social_private.creator_has_visible_text_work(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.creator_has_visible_text_work(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION student_social_private.message_action(_action text,_peer uuid,_body text,_enabled boolean,_ids uuid[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid := auth.uid(); mid uuid; changed integer; at_time timestamptz; contact boolean;
BEGIN
 IF NOT student_social_private.active_session() OR NOT public.affiliation_eligible(actor) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _action='preference' THEN
   IF _enabled IS NULL OR _peer IS NOT NULL OR _body IS NOT NULL OR _ids IS NOT NULL THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
   INSERT INTO public.social_message_preferences(user_id,allow_messages) VALUES(actor,_enabled)
   ON CONFLICT(user_id) DO UPDATE SET allow_messages=excluded.allow_messages;
   RETURN jsonb_build_object('allowMessages',_enabled);
 END IF;
 IF _peer IS NULL OR _peer=actor THEN RAISE EXCEPTION 'INVALID_PEER' USING ERRCODE='22023'; END IF;
 IF _action='read' THEN
   IF _ids IS NULL OR cardinality(_ids) NOT BETWEEN 1 AND 100 OR _body IS NOT NULL OR _enabled IS NOT NULL
     OR (SELECT count(DISTINCT x) FROM unnest(_ids) AS x)<>cardinality(_ids) THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
   IF (SELECT count(*) FROM public.social_messages m WHERE m.id=ANY(_ids) AND m.sender_id=_peer AND m.recipient_id=actor)<>cardinality(_ids)
     THEN RAISE EXCEPTION 'MESSAGE_NOT_FOUND' USING ERRCODE='P0002'; END IF;
   INSERT INTO public.social_message_reads(message_id,recipient_id) SELECT x,actor FROM unnest(_ids) AS x ON CONFLICT DO NOTHING;
   GET DIAGNOSTICS changed=ROW_COUNT;
   RETURN jsonb_build_object('marked',changed);
 END IF;
 -- The same pair lock serializes message send and contact block/unblock.
 PERFORM pg_advisory_xact_lock(hashtextextended('student-social-pair:'||least(actor,_peer)::text||':'||greatest(actor,_peer)::text,0));
 SELECT EXISTS(SELECT 1 FROM public.social_messages m WHERE (m.sender_id=actor AND m.recipient_id=_peer) OR (m.sender_id=_peer AND m.recipient_id=actor)) INTO contact;
 IF _action IN ('block','unblock') THEN
   IF _body IS NOT NULL OR _enabled IS NOT NULL OR _ids IS NOT NULL THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
   IF _action='block' THEN
     IF NOT contact AND NOT (public.creator_has_approved_public_work(_peer) OR student_social_private.creator_has_visible_text_work(_peer)) THEN RAISE EXCEPTION 'CONTACT_UNAVAILABLE' USING ERRCODE='42501'; END IF;
     INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES(actor,_peer) ON CONFLICT DO NOTHING;
   ELSE
     DELETE FROM public.social_contact_blocks WHERE blocker_id=actor AND blocked_id=_peer;
   END IF;
   RETURN jsonb_build_object('blocked',_action='block');
 END IF;
 IF _action IS DISTINCT FROM 'send' OR _body IS NULL OR length(btrim(_body)) NOT BETWEEN 1 AND 2000 OR _enabled IS NOT NULL OR _ids IS NOT NULL
   THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 IF NOT public.affiliation_eligible(_peer) OR EXISTS(SELECT 1 FROM public.creator_restrictions r WHERE r.creator_id=_peer AND r.viewer_id=actor AND r.deny_message)
   OR EXISTS(SELECT 1 FROM public.social_contact_blocks b WHERE (b.blocker_id=actor AND b.blocked_id=_peer) OR (b.blocker_id=_peer AND b.blocked_id=actor))
   OR NOT (EXISTS(SELECT 1 FROM public.social_messages m WHERE m.sender_id=_peer AND m.recipient_id=actor)
     OR ((public.creator_has_approved_public_work(_peer) OR student_social_private.creator_has_visible_text_work(_peer)) AND EXISTS(SELECT 1 FROM public.social_message_preferences p WHERE p.user_id=_peer AND p.allow_messages)))
   THEN RAISE EXCEPTION 'RECIPIENT_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 -- Separate sender lock prevents concurrent sends to different peers bypassing quota.
 PERFORM pg_advisory_xact_lock(hashtextextended('student-social-sender:'||actor::text,0));
 IF (SELECT count(*) FROM public.social_messages m WHERE m.sender_id=actor AND m.created_at>clock_timestamp()-interval '1 hour')>=30
   THEN RAISE EXCEPTION 'MESSAGE_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
 INSERT INTO public.social_messages(sender_id,recipient_id,body) VALUES(actor,_peer,btrim(_body)) RETURNING id,created_at INTO mid,at_time;
 RETURN jsonb_build_object('id',mid,'senderId',actor,'recipientId',_peer,'body',btrim(_body),'createdAt',at_time);
END $$;
REVOKE ALL ON FUNCTION student_social_private.message_action(text,uuid,text,boolean,uuid[]) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.message_action(text,uuid,text,boolean,uuid[]) TO authenticated;

CREATE OR REPLACE FUNCTION student_social_private.preview_allowed(_creator uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT student_social_private.active_session() AND public.affiliation_eligible(_creator)
 AND NOT EXISTS(SELECT 1 FROM public.creator_restrictions WHERE creator_id=_creator AND viewer_id=auth.uid() AND deny_view)
 AND NOT EXISTS(SELECT 1 FROM public.social_contact_blocks WHERE (blocker_id=auth.uid() AND blocked_id=_creator) OR (blocker_id=_creator AND blocked_id=auth.uid()));
$$;
REVOKE ALL ON FUNCTION student_social_private.preview_allowed(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.preview_allowed(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION student_social_private.follow_action(_creator uuid,_enabled boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); changed integer;
BEGIN
 IF NOT student_social_private.active_session() OR NOT public.affiliation_eligible(actor) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _creator IS NULL OR _creator=actor OR _enabled IS NULL THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('student-social-follow:'||actor::text,0));
 IF NOT _enabled THEN
   DELETE FROM public.social_creator_follows WHERE follower_id=actor AND creator_id=_creator;
 ELSE
   IF NOT student_social_private.preview_allowed(_creator) OR NOT (public.creator_has_approved_public_work(_creator) OR EXISTS(
     SELECT 1 FROM public.social_creator_posts p WHERE p.author_id=_creator AND p.visibility='public'
       AND student_social_private.creator_post_visible(p.id,p.author_id,p.institution_id,p.visibility)))
     THEN RAISE EXCEPTION 'CREATOR_UNAVAILABLE' USING ERRCODE='42501'; END IF;
   IF EXISTS(SELECT 1 FROM public.social_creator_follows WHERE follower_id=actor AND creator_id=_creator)
     THEN RETURN jsonb_build_object('following',true,'replayed',true); END IF;
   IF (SELECT count(*) FROM public.audit_events WHERE actor_id=actor AND action='social.creator.followed' AND created_at>clock_timestamp()-interval '1 hour')>=60
     THEN RAISE EXCEPTION 'FOLLOW_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
   INSERT INTO public.social_creator_follows(follower_id,creator_id) VALUES(actor,_creator) ON CONFLICT DO NOTHING;
 END IF;
 GET DIAGNOSTICS changed=ROW_COUNT;
 IF changed>0 THEN INSERT INTO public.audit_events(actor_id,action,target_kind,target_id)
 VALUES(actor,CASE WHEN _enabled THEN 'social.creator.followed' ELSE 'social.creator.unfollowed' END,'creator',_creator); END IF;
 RETURN jsonb_build_object('following',_enabled,'replayed',changed=0);
END $$;
REVOKE ALL ON FUNCTION student_social_private.follow_action(uuid,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.follow_action(uuid,boolean) TO authenticated;

CREATE FUNCTION student_social_private.discover_with_posts(_mode text,_q text,_institution uuid,_course uuid,_topic uuid,_limit integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); school uuid; result jsonb; term text;
BEGIN
 IF NOT student_social_private.active_session() OR NOT public.affiliation_eligible(actor) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _mode IS NULL OR _mode NOT IN ('all','following','creators') OR _limit IS NULL OR _limit NOT BETWEEN 1 AND 100 OR _q IS NULL
 OR length(btrim(_q))>80 OR length(btrim(_q))=1 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 SELECT institution_id INTO school FROM public.student_profiles WHERE user_id=actor;
 IF _course IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.courses c WHERE c.id=_course AND c.active AND (_institution IS NULL OR c.institution_id=_institution))
 THEN RAISE EXCEPTION 'INVALID_FILTER' USING ERRCODE='22023'; END IF;
 IF _topic IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.course_topics t JOIN public.courses c ON c.id=t.course_id WHERE t.id=_topic AND c.active
 AND (_course IS NULL OR c.id=_course) AND (_institution IS NULL OR c.institution_id=_institution))
 THEN RAISE EXCEPTION 'INVALID_FILTER' USING ERRCODE='22023'; END IF;
 term:=lower(btrim(_q));
 IF _mode='creators' AND left(term,1)='@' THEN term:=substr(term,2); END IF;
 WITH visible AS (
 SELECT ci.id,ci.creator_id,ci.institution_id,ci.course_id,ci.topic_id,ci.title,ci.description,ci.preview_text,ci.published_at,
 c.code AS course_code,c.title AS course_title,i.name AS institution_name,p.handle,p.display_name,p.bio,
 EXISTS(SELECT 1 FROM public.social_creator_follows f WHERE f.follower_id=actor AND f.creator_id=ci.creator_id) AS followed
 FROM public.content_items ci JOIN public.courses c ON c.id=ci.course_id JOIN public.institutions i ON i.id=ci.institution_id
 LEFT JOIN public.creator_public_profiles p ON p.user_id=ci.creator_id
 WHERE ci.status='published' AND c.active AND i.active AND student_social_private.preview_allowed(ci.creator_id)
 AND (_institution IS NULL OR ci.institution_id=_institution) AND (_course IS NULL OR ci.course_id=_course) AND (_topic IS NULL OR ci.topic_id=_topic)
 AND (term='' OR strpos(lower(concat_ws(' ',ci.title,ci.description,ci.preview_text,c.code,c.title,i.name,p.handle,p.display_name)),term)>0)
 ), ranked AS (
 SELECT v.* FROM visible v WHERE _mode<>'following' OR v.followed
 ), creator_entries AS (
 SELECT v.creator_id,v.institution_id,v.institution_name,v.handle,v.display_name,v.bio,v.published_at,v.followed FROM visible v
 UNION ALL
 SELECT sp.author_id,i.id,i.name,cp.handle,cp.display_name,cp.bio,sp.created_at,
   EXISTS(SELECT 1 FROM public.social_creator_follows f WHERE f.follower_id=actor AND f.creator_id=sp.author_id)
 FROM public.social_creator_posts sp JOIN public.institutions i ON i.id=sp.institution_id
 JOIN public.creator_public_profiles cp ON cp.user_id=sp.author_id
 WHERE i.active AND student_social_private.creator_post_visible(sp.id,sp.author_id,sp.institution_id,sp.visibility)
   AND _course IS NULL AND _topic IS NULL
   AND (_institution IS NULL OR sp.institution_id=_institution)
   AND (term='' OR strpos(lower(concat_ws(' ',sp.body,i.name,cp.handle,cp.display_name)),term)>0)
 ), creators AS (
 SELECT DISTINCT ON (v.creator_id) v.creator_id,v.institution_id,v.institution_name,v.handle,v.display_name,v.bio,v.published_at,v.followed
 FROM creator_entries v ORDER BY v.creator_id,v.published_at DESC
 ), feed_entries AS (
 SELECT 'lesson'::text AS kind,v.id,v.creator_id,v.institution_id,v.course_id,v.topic_id,v.title,v.description,v.preview_text,v.published_at,
   v.course_code,v.course_title,v.institution_name,v.handle,v.display_name,v.followed,NULL::text AS visibility,
   EXISTS(SELECT 1 FROM public.listings li WHERE li.content_id=v.id) AS paid,
   NULL::integer AS likes_count,false AS liked_by_me,NULL::integer AS comments_count,
   (SELECT li.price_kobo FROM public.listings li WHERE li.content_id=v.id AND li.state='active' LIMIT 1) AS price_kobo
 FROM ranked v
 UNION ALL
 SELECT 'text'::text,sp.id,sp.author_id,sp.institution_id,NULL::uuid,NULL::uuid,sp.body,sp.body,sp.body,sp.created_at,
   NULL::text,NULL::text,i.name,cp.handle,cp.display_name,
   EXISTS(SELECT 1 FROM public.social_creator_follows f WHERE f.follower_id=actor AND f.creator_id=sp.author_id),sp.visibility,false,
   (SELECT count(*)::integer FROM public.social_creator_post_likes l WHERE l.post_id=sp.id AND public.affiliation_eligible(l.user_id)),
   EXISTS(SELECT 1 FROM public.social_creator_post_likes l WHERE l.post_id=sp.id AND l.user_id=actor),
   (SELECT count(*)::integer FROM public.social_creator_post_comments c WHERE c.post_id=sp.id AND student_social_private.creator_post_comment_visible(c.id,c.post_id)),0
 FROM public.social_creator_posts sp JOIN public.institutions i ON i.id=sp.institution_id
 JOIN public.creator_public_profiles cp ON cp.user_id=sp.author_id
 WHERE i.active AND student_social_private.creator_post_visible(sp.id,sp.author_id,sp.institution_id,sp.visibility)
   AND (_institution IS NULL OR sp.institution_id=_institution) AND _course IS NULL AND _topic IS NULL
   AND (term='' OR strpos(lower(concat_ws(' ',sp.body,i.name,cp.handle,cp.display_name)),term)>0)
   AND (_mode<>'following' OR EXISTS(SELECT 1 FROM public.social_creator_follows f WHERE f.follower_id=actor AND f.creator_id=sp.author_id))
 )
 SELECT CASE WHEN _mode='creators' THEN
  (SELECT COALESCE(jsonb_agg(x.payload ORDER BY x.campus_rank,x.follow_rank,x.published_at DESC,x.id),'[]'::jsonb) FROM (
    SELECT jsonb_build_object('id',v.creator_id,'handle',v.handle,'displayName',v.display_name,'bio',coalesce(v.bio,''),'institutionName',v.institution_name,'following',v.followed) AS payload,
    CASE WHEN v.institution_id=school THEN 0 ELSE 1 END AS campus_rank,CASE WHEN v.followed THEN 0 ELSE 1 END AS follow_rank,v.published_at,v.creator_id AS id
    FROM creators v ORDER BY campus_rank,follow_rank,v.published_at DESC,v.creator_id LIMIT _limit
  ) x)
 ELSE
  (SELECT COALESCE(jsonb_agg(x.payload ORDER BY x.campus_rank,x.follow_rank,x.published_at DESC,x.id),'[]'::jsonb) FROM (
    SELECT jsonb_build_object('id',v.id,'kind',v.kind,'creatorId',v.creator_id,'institutionId',v.institution_id,'institutionName',v.institution_name,'courseId',v.course_id,'courseCode',v.course_code,'courseTitle',v.course_title,'topicId',v.topic_id,'title',v.title,'description',v.description,'previewText',v.preview_text,'publishedAt',v.published_at,'displayName',v.display_name,'handle',v.handle,'following',v.followed,'visibility',v.visibility,'paid',v.paid,'priceKobo',coalesce(v.price_kobo,0),'likesCount',coalesce(v.likes_count,0),'likedByMe',v.liked_by_me,'commentsCount',coalesce(v.comments_count,0)) AS payload,
    CASE WHEN v.institution_id=school THEN 0 ELSE 1 END AS campus_rank,CASE WHEN v.followed THEN 0 ELSE 1 END AS follow_rank,v.published_at,v.id
    FROM feed_entries v ORDER BY campus_rank,follow_rank,v.published_at DESC,v.id LIMIT _limit
  ) x) END INTO result;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION student_social_private.discover_with_posts(text,text,uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION student_social_private.discover_with_posts(text,text,uuid,uuid,uuid,integer) TO authenticated;
CREATE FUNCTION public.social_discover_with_posts(_mode text DEFAULT 'all',_q text DEFAULT '',_institution uuid DEFAULT NULL,_course uuid DEFAULT NULL,_topic uuid DEFAULT NULL,_limit integer DEFAULT 60)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$
 SELECT student_social_private.discover_with_posts(_mode,_q,_institution,_course,_topic,_limit);
$$;
REVOKE ALL ON FUNCTION public.social_discover_with_posts(text,text,uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.social_discover_with_posts(text,text,uuid,uuid,uuid,integer) TO authenticated;

COMMIT;
