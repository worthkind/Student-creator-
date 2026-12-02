CREATE TABLE student_catalog_private.general_media_activation (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
 enabled boolean NOT NULL DEFAULT false
);
INSERT INTO student_catalog_private.general_media_activation(singleton) VALUES(true);
ALTER TABLE student_catalog_private.general_media_activation ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON student_catalog_private.general_media_activation FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION student_catalog_private.general_media_open() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM student_catalog_private.general_media_activation WHERE singleton AND enabled)
$$;
REVOKE ALL ON FUNCTION student_catalog_private.general_media_open() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_catalog_private.general_media_open() TO anon,authenticated,service_role;
CREATE FUNCTION public.general_media_available() RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$
 SELECT student_catalog_private.general_media_open()
$$;
REVOKE ALL ON FUNCTION public.general_media_available() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.general_media_available() TO service_role;

CREATE FUNCTION student_catalog_private.media_context_available(_course uuid,_institution uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM public.institutions WHERE id=_institution AND active)
 AND CASE WHEN _course IS NULL THEN student_catalog_private.general_media_open()
 ELSE EXISTS(SELECT 1 FROM public.courses WHERE id=_course AND institution_id=_institution AND active) END
$$;
REVOKE ALL ON FUNCTION student_catalog_private.media_context_available(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_catalog_private.media_context_available(uuid,uuid) TO anon,authenticated,service_role;

ALTER TABLE public.content_items DROP CONSTRAINT content_format_target;
ALTER TABLE public.content_items ADD CONSTRAINT content_format_target CHECK(
 (content_format IN ('video','short') AND text_post_id IS NULL AND (course_id IS NOT NULL OR topic_id IS NULL))
 OR (content_format='text' AND course_id IS NULL AND topic_id IS NULL AND text_post_id IS NOT NULL AND text_post_id=id));

CREATE FUNCTION student_catalog_private.guard_general_media() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NEW.content_format NOT IN ('video','short') THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' AND OLD.published_at IS NOT NULL AND
 (NEW.creator_id,NEW.institution_id,NEW.course_id,NEW.topic_id) IS DISTINCT FROM
 (OLD.creator_id,OLD.institution_id,OLD.course_id,OLD.topic_id) THEN
  RAISE EXCEPTION 'PUBLISHED_MEDIA_CONTEXT_IMMUTABLE' USING ERRCODE='23514';
 END IF;
 IF NEW.course_id IS NULL THEN
  PERFORM 1 FROM student_catalog_private.general_media_activation WHERE singleton FOR SHARE;
  IF NOT student_catalog_private.general_media_open() AND NOT
   (TG_OP='UPDATE' AND NEW.status IN ('taken_down','archived') AND NEW.course_id IS NOT DISTINCT FROM OLD.course_id) THEN
   RAISE EXCEPTION 'GENERAL_MEDIA_DISABLED' USING ERRCODE='55000';
  END IF;
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION student_catalog_private.guard_general_media() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER general_media_guard BEFORE INSERT OR UPDATE ON public.content_items
 FOR EACH ROW EXECUTE FUNCTION student_catalog_private.guard_general_media();

DROP POLICY published_metadata_anon ON public.content_items;
CREATE POLICY published_metadata_anon ON public.content_items FOR SELECT TO anon
 USING(status='published' AND content_format IN ('video','short')
 AND student_catalog_private.media_context_available(course_id,institution_id) AND public.creator_has_approved_public_work(creator_id));
DROP POLICY published_or_own_metadata_authenticated ON public.content_items;
CREATE POLICY published_or_own_metadata_authenticated ON public.content_items FOR SELECT TO authenticated
 USING(creator_id=(SELECT auth.uid()) OR (status='published' AND content_format IN ('video','short')
 AND student_catalog_private.media_context_available(course_id,institution_id) AND student_social_private.preview_allowed(creator_id)));
CREATE POLICY general_media_activation_boundary ON public.content_items AS RESTRICTIVE FOR ALL TO anon,authenticated
 USING(content_format='text' OR course_id IS NOT NULL OR student_catalog_private.general_media_open())
 WITH CHECK(content_format='text' OR course_id IS NOT NULL OR student_catalog_private.general_media_open());

CREATE OR REPLACE FUNCTION student_catalog_private.creator_has_approved_public_work(_user_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT public.affiliation_eligible(_user_id) AND EXISTS(
 SELECT 1 FROM public.content_items item WHERE item.creator_id=_user_id AND item.status='published'
 AND item.content_format IN ('video','short') AND student_catalog_private.media_context_available(item.course_id,item.institution_id))
$$;

CREATE FUNCTION pg_temp.media_replace(_proc regprocedure,_old text,_new text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE definition text:=pg_get_functiondef(_proc);
BEGIN
 IF (length(definition)-length(replace(definition,_old,'')))/length(_old)<>1 THEN
  RAISE EXCEPTION 'GENERAL_MEDIA_BASE_MISMATCH: %',_proc;
 END IF;
 EXECUTE replace(definition,_old,_new);
END $$;

SELECT pg_temp.media_replace('student_catalog_private.can_view_published_content(uuid)',
 'JOIN public.courses co ON co.id=c.course_id','LEFT JOIN public.courses co ON co.id=c.course_id');
SELECT pg_temp.media_replace('student_catalog_private.can_view_published_content(uuid)',
 'co.active AND i.active','student_catalog_private.media_context_available(c.course_id,c.institution_id) AND c.content_format IN (''video'',''short'') AND i.active');
SELECT pg_temp.media_replace('public.authorized_mux_live_playback(uuid,uuid)',
 'JOIN public.courses course ON course.id=c.course_id','LEFT JOIN public.courses course ON course.id=c.course_id');
SELECT pg_temp.media_replace('public.authorized_mux_live_playback(uuid,uuid)',
 'course.active=true AND i.active','student_catalog_private.media_context_available(c.course_id,c.institution_id) AND c.content_format IN (''video'',''short'') AND i.active');
SELECT pg_temp.media_replace('public.my_checkout_quote_snapshot(uuid)',
 'JOIN public.courses co ON co.id=c.course_id AND co.active','LEFT JOIN public.courses co ON co.id=c.course_id');
SELECT pg_temp.media_replace('public.my_checkout_quote_snapshot(uuid)',
 'AND EXISTS(SELECT 1 FROM scope)','AND student_catalog_private.media_context_available(c.course_id,c.institution_id) AND EXISTS(SELECT 1 FROM scope)');
SELECT pg_temp.media_replace('public.live_create_order(uuid,text,uuid,text)',
 'c.content_format<>''text'' and co.active','c.content_format IN (''video'',''short'') and student_catalog_private.media_context_available(c.course_id,c.institution_id)');
SELECT pg_temp.media_replace('public.live_create_order(uuid,text,uuid,text)',
 ' select x.* into l from public.listings',
 E' if exists(select 1 from public.content_items where id=p_content and content_format IN (''video'',''short'') and course_id IS NULL) then\n  perform 1 from student_catalog_private.general_media_activation where singleton for share;\n end if;\n select x.* into l from public.listings');
SELECT pg_temp.media_replace('public.live_get_order(uuid,text)',
 'c.content_format<>''text'' and co.active','c.content_format IN (''video'',''short'') and student_catalog_private.media_context_available(c.course_id,c.institution_id)');

SELECT pg_temp.media_replace('student_social_private.discover(text,text,uuid,uuid,uuid,integer)',
 'JOIN public.courses c ON c.id=ci.course_id','LEFT JOIN public.courses c ON c.id=ci.course_id');
SELECT pg_temp.media_replace('student_social_private.discover(text,text,uuid,uuid,uuid,integer)',
 'ci.status=''published'' AND c.active AND i.active','ci.status=''published'' AND ci.content_format IN (''video'',''short'') AND student_catalog_private.media_context_available(ci.course_id,ci.institution_id) AND i.active');
SELECT pg_temp.media_replace('student_social_private.discover_with_posts(text,text,uuid,uuid,uuid,integer)',
 'JOIN public.courses c ON c.id=ci.course_id','LEFT JOIN public.courses c ON c.id=ci.course_id');
SELECT pg_temp.media_replace('student_social_private.discover_with_posts(text,text,uuid,uuid,uuid,integer)',
 'ci.status=''published'' AND c.active AND i.active','ci.status=''published'' AND ci.content_format IN (''video'',''short'') AND student_catalog_private.media_context_available(ci.course_id,ci.institution_id) AND i.active');
SELECT pg_temp.media_replace('student_social_private.like_action(uuid,boolean)',
 'JOIN public.courses cs ON cs.id=c.course_id','LEFT JOIN public.courses cs ON cs.id=c.course_id');
SELECT pg_temp.media_replace('student_social_private.like_action(uuid,boolean)',
 'AND cs.active;','AND c.content_format IN (''video'',''short'') AND student_catalog_private.media_context_available(c.course_id,c.institution_id);');
SELECT pg_temp.media_replace('student_social_private.bookmark_action(uuid,boolean)',
 'JOIN public.courses co ON co.id=c.course_id','LEFT JOIN public.courses co ON co.id=c.course_id');
SELECT pg_temp.media_replace('student_social_private.bookmark_action(uuid,boolean)',
 'AND co.active AND i.active','AND c.content_format IN (''video'',''short'') AND student_catalog_private.media_context_available(c.course_id,c.institution_id) AND i.active');
SELECT pg_temp.media_replace('public.reserve_mux_live_upload(uuid,uuid)',
 'AND status IN (''draft'',''rejected'') FOR UPDATE;',
 'AND status IN (''draft'',''rejected'') AND content_format IN (''video'',''short'') AND student_catalog_private.media_context_available(course_id,institution_id) FOR UPDATE;');
SELECT pg_temp.media_replace('public.reserve_live_media_source(uuid,uuid,text,bigint,text)',
 'AND status IN (''draft'',''rejected'') FOR UPDATE;',
 'AND status IN (''draft'',''rejected'') AND content_format IN (''video'',''short'') AND student_catalog_private.media_context_available(course_id,institution_id) FOR UPDATE;');
DROP FUNCTION pg_temp.media_replace(regprocedure,text,text);
