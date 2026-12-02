-- Disposable CI contract for creator-post likes; production activation requires a reviewed migration.
BEGIN;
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
COMMIT;
