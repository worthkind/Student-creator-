-- Disposable CI contract for moderated comments on general creator text posts.
BEGIN;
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
COMMIT;
