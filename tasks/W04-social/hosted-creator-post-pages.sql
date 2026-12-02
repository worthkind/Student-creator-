-- Disposable CI contract: expose text-only work on a public creator profile to eligible students.
BEGIN;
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
COMMIT;
