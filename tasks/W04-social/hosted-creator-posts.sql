-- General creator text posts: separate from course-scoped community discussions.
-- Disposable CI contract only until a production migration is reviewed and approved.
BEGIN;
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
COMMIT;
