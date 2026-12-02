-- Paid text bridge. Apply only after 0030, on the reviewed production schema.
-- Both existing text activation and new commerce activation stay OFF.
-- No provider calls, no second orders/entitlements/journal, no fabricated course.
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_catalog.pg_proc WHERE oid='student_text_private.command(jsonb)'::regprocedure AND md5(prosrc)='a9da64f1108ed13c778d39727b45a6e5') THEN
  RAISE EXCEPTION 'TEXT_COMMAND_BASE_MISMATCH';
 END IF;
END $$;
ALTER TABLE student_text_private.activation ADD COLUMN commerce_enabled boolean NOT NULL DEFAULT false;
ALTER TABLE student_text_private.posts ADD COLUMN price_kobo bigint NOT NULL DEFAULT 0
 CHECK(price_kobo=0 OR (price_kobo BETWEEN 20000 AND 1000000000 AND visibility IN ('public','students')));
ALTER TABLE student_text_private.posts ADD CONSTRAINT text_post_creator_key UNIQUE(id,creator_id);
-- Canonical commerce targets: a text row is a private body in the existing
-- text table plus a metadata-only catalog identity with the same UUID.
ALTER TABLE public.content_items ALTER COLUMN course_id DROP NOT NULL;
ALTER TABLE public.content_items DROP CONSTRAINT content_items_content_format_check;
ALTER TABLE public.content_items ADD COLUMN text_post_id uuid;
ALTER TABLE public.content_items ADD CONSTRAINT content_format_target CHECK(
 (content_format IN ('video','short') AND course_id IS NOT NULL AND text_post_id IS NULL)
 OR (content_format='text' AND course_id IS NULL AND topic_id IS NULL AND text_post_id IS NOT NULL AND text_post_id=id));
ALTER TABLE public.content_items ADD CONSTRAINT text_catalog_post_fk FOREIGN KEY(text_post_id,creator_id)
 REFERENCES student_text_private.posts(id,creator_id);
-- Legacy catalog/asset APIs must not expose or edit the paid text shadow.
-- Existing service-only commerce functions retain the same FK identities.
CREATE POLICY exclude_text_from_legacy_catalog ON public.content_items AS RESTRICTIVE FOR ALL TO anon,authenticated
 USING(content_format<>'text') WITH CHECK(content_format<>'text');
CREATE FUNCTION student_text_private.commerce_open() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM student_text_private.activation WHERE singleton AND enabled AND commerce_enabled)
$$;
CREATE FUNCTION student_text_private.checkout_eligible(_id uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT student_text_private.commerce_open() AND EXISTS(
 SELECT 1 FROM student_text_private.posts p JOIN public.content_items c ON c.id=p.id AND c.text_post_id=p.id AND c.content_format='text'
 JOIN public.listings l ON l.content_id=c.id AND l.creator_id=p.creator_id AND l.state='active' AND l.price_kobo=p.price_kobo AND l.currency='NGN'
 WHERE p.id=_id AND p.status='published' AND p.price_kobo>0 AND p.visibility IN ('public','students') AND c.status='published')
$$;
-- Gate on the actual current viewer, not a caller-supplied identity. Closing
-- checkout must NOT revoke existing valid paid access. Text activation can.
CREATE FUNCTION student_text_private.body_allowed(_id uuid,_actor uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT _actor IS NOT NULL AND _actor=auth.uid() AND student_creators_private.current_session_active()
 AND public.affiliation_eligible(_actor) AND EXISTS(SELECT 1 FROM student_text_private.activation WHERE singleton AND enabled)
 AND EXISTS(SELECT 1 FROM student_text_private.posts p WHERE p.id=_id AND p.status='published'
 AND p.visibility IN ('public','students') AND public.affiliation_eligible(p.creator_id)
 AND student_social_private.preview_allowed(p.creator_id)
 AND (p.price_kobo=0 OR p.creator_id=_actor OR EXISTS(
 SELECT 1 FROM public.content_items c JOIN public.institutions i ON i.id=c.institution_id AND i.active
 JOIN public.entitlements e ON e.content_id=c.id AND e.buyer_id=_actor AND e.state='active' AND e.expires_at>now()
 JOIN public.orders o ON o.id=e.order_id AND o.content_id=c.id AND o.buyer_id=_actor AND o.creator_id=p.creator_id
 WHERE c.id=p.id AND c.text_post_id=p.id AND c.content_format='text' AND c.status='published'
 AND o.status='paid' AND o.environment='live' AND o.currency='NGN' AND o.amount_kobo=p.price_kobo)))
$$;
-- Never allow ordinary video/catalog edits to change the metadata identity
-- independently of the source text or alter a sold price.
CREATE FUNCTION student_text_private.guard_catalog() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE p student_text_private.posts%ROWTYPE;
BEGIN
 IF TG_OP='DELETE' THEN
  IF OLD.content_format='text' THEN RAISE EXCEPTION 'TEXT_CATALOG_IMMUTABLE' USING ERRCODE='23514'; END IF;
  RETURN OLD;
 END IF;
 IF TG_OP='UPDATE' AND OLD.content_format='text' AND (NEW.id,NEW.creator_id,NEW.content_format,NEW.text_post_id,NEW.institution_id,NEW.creation_key,NEW.creation_hash) IS DISTINCT FROM
 (OLD.id,OLD.creator_id,OLD.content_format,OLD.text_post_id,OLD.institution_id,OLD.creation_key,OLD.creation_hash) THEN
  RAISE EXCEPTION 'TEXT_CATALOG_IMMUTABLE' USING ERRCODE='23514'; END IF;
 IF TG_OP='UPDATE' AND OLD.content_format<>'text' AND NEW.content_format='text' THEN RAISE EXCEPTION 'TEXT_CATALOG_IMMUTABLE' USING ERRCODE='23514'; END IF;
 IF NEW.content_format<>'text' THEN RETURN NEW; END IF;
 SELECT * INTO STRICT p FROM student_text_private.posts WHERE id=NEW.text_post_id;
 IF p.price_kobo=0 OR p.status NOT IN ('published','taken_down') OR NEW.status IS DISTINCT FROM p.status OR NEW.title IS DISTINCT FROM p.title
 OR NEW.creator_id IS DISTINCT FROM p.creator_id OR NEW.description<>'' OR NEW.preview_text<>'' OR NEW.reviewer_id IS DISTINCT FROM p.reviewer_id
 OR NEW.reviewed_at IS DISTINCT FROM p.reviewed_at OR NEW.published_at IS DISTINCT FROM p.published_at OR NEW.rights_attested_at IS DISTINCT FROM p.rights_attested_at
 THEN RAISE EXCEPTION 'TEXT_CATALOG_MISMATCH' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER text_catalog_guard BEFORE INSERT OR UPDATE OR DELETE ON public.content_items FOR EACH ROW EXECUTE FUNCTION student_text_private.guard_catalog();
CREATE FUNCTION student_text_private.guard_listing() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE p student_text_private.posts%ROWTYPE;
BEGIN
 IF TG_OP='DELETE' THEN
  IF EXISTS(SELECT 1 FROM public.content_items WHERE id=OLD.content_id AND content_format='text') THEN RAISE EXCEPTION 'TEXT_LISTING_IMMUTABLE' USING ERRCODE='23514'; END IF;
  RETURN OLD;
 END IF;
 IF TG_OP='UPDATE' AND EXISTS(SELECT 1 FROM public.content_items WHERE id=OLD.content_id AND content_format='text') AND
 (NEW.id,NEW.content_id,NEW.creator_id,NEW.price_kobo,NEW.currency) IS DISTINCT FROM (OLD.id,OLD.content_id,OLD.creator_id,OLD.price_kobo,OLD.currency) THEN
  RAISE EXCEPTION 'TEXT_LISTING_IMMUTABLE' USING ERRCODE='23514'; END IF;
 SELECT t.* INTO p FROM student_text_private.posts t JOIN public.content_items c ON c.text_post_id=t.id WHERE c.id=NEW.content_id;
 IF FOUND AND (NEW.creator_id<>p.creator_id OR NEW.price_kobo<>p.price_kobo OR NEW.currency<>'NGN' OR NEW.state IS DISTINCT FROM CASE WHEN p.status='published' THEN 'active' ELSE 'closed' END) THEN
  RAISE EXCEPTION 'TEXT_LISTING_MISMATCH' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER text_listing_guard BEFORE INSERT OR UPDATE OR DELETE ON public.listings FOR EACH ROW EXECUTE FUNCTION student_text_private.guard_listing();
CREATE FUNCTION student_text_private.sync_paid_post() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE campus uuid;
BEGIN
 IF TG_OP='UPDATE' AND OLD.published_at IS NOT NULL AND (NEW.price_kobo,NEW.title,NEW.body,NEW.visibility,NEW.category,NEW.creator_id,NEW.published_at,NEW.reviewer_id,NEW.reviewed_at,NEW.rights_attested_at) IS DISTINCT FROM
 (OLD.price_kobo,OLD.title,OLD.body,OLD.visibility,OLD.category,OLD.creator_id,OLD.published_at,OLD.reviewer_id,OLD.reviewed_at,OLD.rights_attested_at) THEN
  RAISE EXCEPTION 'PUBLISHED_TEXT_IMMUTABLE' USING ERRCODE='23514'; END IF;
 IF NEW.price_kobo=0 THEN RETURN NEW; END IF;
 IF NEW.status='published' THEN
  IF TG_OP='UPDATE' AND OLD.status='published' THEN RETURN NEW; END IF;
  IF NOT student_text_private.commerce_open() THEN RAISE EXCEPTION 'PAID_TEXT_DISABLED' USING ERRCODE='55000'; END IF;
  SELECT sp.institution_id INTO STRICT campus FROM public.student_profiles sp JOIN public.institutions i ON i.id=sp.institution_id AND i.active WHERE sp.user_id=NEW.creator_id;
  INSERT INTO public.content_items(id,creator_id,institution_id,course_id,topic_id,content_format,text_post_id,title,description,preview_text,rights_attested_at,creation_key,creation_hash,status,reviewer_id,review_reason,reviewed_at,published_at)
   VALUES(NEW.id,NEW.creator_id,campus,NULL,NULL,'text',NEW.id,NEW.title,'','',NEW.rights_attested_at,'text_'||NEW.id::text,
   encode(sha256(convert_to(NEW.id::text,'UTF8')),'hex'),'published',NEW.reviewer_id,'Independent text review; see source audit.',NEW.reviewed_at,NEW.published_at);
  INSERT INTO public.listings(content_id,creator_id,price_kobo,currency,state) VALUES(NEW.id,NEW.creator_id,NEW.price_kobo,'NGN','active');
 ELSIF NEW.status='taken_down' AND NEW.published_at IS NOT NULL THEN
  UPDATE public.content_items SET status='taken_down' WHERE id=NEW.id AND text_post_id=NEW.id;
  IF NOT FOUND THEN RAISE EXCEPTION 'TEXT_CATALOG_MISSING' USING ERRCODE='23514'; END IF;
  UPDATE public.listings SET state='closed' WHERE content_id=NEW.id AND state='active';
  IF NOT FOUND THEN RAISE EXCEPTION 'TEXT_LISTING_MISSING' USING ERRCODE='23514'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER sync_paid_post AFTER INSERT OR UPDATE ON student_text_private.posts FOR EACH ROW EXECUTE FUNCTION student_text_private.sync_paid_post();
REVOKE ALL ON FUNCTION student_text_private.commerce_open(),student_text_private.checkout_eligible(uuid),student_text_private.body_allowed(uuid,uuid),student_text_private.guard_catalog(),student_text_private.guard_listing(),student_text_private.sync_paid_post() FROM PUBLIC,anon,authenticated,service_role;
-- Narrowly extend the two existing service-only SQL checkout eligibility
-- predicates. Never change financial settlement or reversal functions.
-- Exact upstream function source fingerprints from PR #94. FNV-1a is a
-- drift guard, not a security credential or cryptographic integrity claim.
DO $$ DECLARE proc regprocedure; src text; definition text; h bigint; n integer; original text; replacement text; BEGIN
 FOREACH proc IN ARRAY ARRAY['public.live_create_order(uuid,text,uuid,text)'::regprocedure,'public.live_get_order(uuid,text)'::regprocedure] LOOP
  SELECT p.prosrc,pg_get_functiondef(p.oid) INTO STRICT src,definition FROM pg_catalog.pg_proc p WHERE p.oid=proc;
  h:=2166136261;
  FOR n IN 1..length(src) LOOP h:=((h # ascii(substr(src,n,1))::bigint)*16777619) & 4294967295; END LOOP;
  IF proc='public.live_create_order(uuid,text,uuid,text)'::regprocedure THEN
   IF length(src)<>3675 OR h<>3951839074 THEN RAISE EXCEPTION 'LIVE_CREATE_ORDER_BASE_MISMATCH'; END IF;
   original:='c.status=''published'' and co.active and i.active';
  ELSE
   IF length(src)<>1280 OR h<>1799364123 THEN RAISE EXCEPTION 'LIVE_GET_ORDER_BASE_MISMATCH'; END IF;
   original:='c.status=''published'' and co.active and i.active';
  END IF;
  replacement:='c.status=''published'' and i.active and ((c.content_format<>''text'' and co.active) or (c.content_format=''text'' and student_text_private.checkout_eligible(c.id)))';
  IF strpos(definition,original)=0 OR strpos(definition,'join public.courses co on co.id=c.course_id')=0 THEN RAISE EXCEPTION 'LIVE_CHECKOUT_BASE_MISMATCH'; END IF;
  definition:=replace(replace(definition,'join public.courses co on co.id=c.course_id','left join public.courses co on co.id=c.course_id'),original,replacement);
  IF proc='public.live_create_order(uuid,text,uuid,text)'::regprocedure THEN
   definition:=replace(definition,' select x.* into l from public.listings', E' if exists(select 1 from public.content_items where id=p_content and content_format=''text'') then\n  perform 1 from student_text_private.activation where singleton for share;\n end if;\n select x.* into l from public.listings');
   IF strpos(definition,'perform 1 from student_text_private.activation where singleton for share;')=0 THEN RAISE EXCEPTION 'LIVE_CHECKOUT_LOCK_BASE_MISMATCH'; END IF;
  END IF;
  EXECUTE definition;
 END LOOP;
END $$;

CREATE OR REPLACE FUNCTION student_text_private.command(_input jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); action text; actor_staff boolean:=false; actor_student boolean:=false;
 target uuid; expected integer; mutation_key text; fingerprint text; previous student_text_private.mutations%ROWTYPE;
 post student_text_private.posts%ROWTYPE; payload jsonb; allowed text[]; term text; creator_filter uuid; row_limit integer;
 title_value text; body_value text; category_value text; visibility_value text; reason_value text; price_value bigint; post_filter uuid;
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
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(_input) k WHERE k NOT IN ('action','q','creatorId','postId','limit'))
   OR (_input ? 'q' AND jsonb_typeof(_input->'q')<>'string')
   OR (_input ? 'creatorId' AND jsonb_typeof(_input->'creatorId')<>'string')
   OR (_input ? 'postId' AND jsonb_typeof(_input->'postId')<>'string')
   OR (_input ? 'limit' AND (jsonb_typeof(_input->'limit')<>'number' OR (_input->>'limit') !~ '^[0-9]{1,2}$')) THEN
   RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  term:=lower(btrim(coalesce(_input->>'q',''))); row_limit:=coalesce((_input->>'limit')::integer,24);
  IF length(term)>80 OR length(term)=1 OR row_limit NOT BETWEEN 1 AND 24 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  IF _input ? 'creatorId' THEN creator_filter:=(_input->>'creatorId')::uuid; END IF;
  IF _input ? 'postId' THEN post_filter:=(_input->>'postId')::uuid; END IF;
  IF actor IS NOT NULL AND NOT actor_student THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
  SELECT coalesce(jsonb_agg(x.payload ORDER BY x.published_at DESC,x.id DESC),'[]'::jsonb) INTO payload FROM (
   SELECT p.id,p.published_at,jsonb_build_object('id',p.id,'creatorId',p.creator_id,'title',p.title,'category',p.category,
    'visibility',p.visibility,'status',p.status,'version',p.version,'publishedAt',p.published_at,'displayName',a.display_name,'handle',a.handle)
    || jsonb_build_object('priceKobo',p.price_kobo,'accessAvailable',access.allowed)
    || CASE WHEN access.allowed THEN jsonb_build_object('body',p.body) ELSE '{}'::jsonb END AS payload
   FROM student_text_private.posts p JOIN public.creator_public_profiles a ON a.user_id=p.creator_id
   CROSS JOIN LATERAL (SELECT coalesce(student_text_private.body_allowed(p.id,actor),false) AS allowed) access
   WHERE p.status='published' AND public.affiliation_eligible(p.creator_id)
    AND (creator_filter IS NULL OR p.creator_id=creator_filter)
    AND (post_filter IS NULL OR p.id=post_filter)
    AND (actor IS NULL OR p.price_kobo>0 OR access.allowed)
    AND ((actor IS NULL AND p.visibility='public') OR (actor IS NOT NULL AND p.visibility IN ('public','students')
      AND student_social_private.preview_allowed(p.creator_id)))
    AND (term='' OR strpos(lower(concat_ws(' ',p.title,p.category,a.handle,a.display_name,
       CASE WHEN access.allowed THEN p.body ELSE '' END)),term)>0)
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
    'visibility',p.visibility,'status',p.status,'version',p.version,'publishedAt',p.published_at,'displayName',a.display_name,'handle',a.handle,'priceKobo',p.price_kobo) AS payload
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
  allowed:=allowed||ARRAY['title','body','category','visibility','rightsAttested','priceKobo'];
  IF _input ? 'priceKobo' THEN
   IF jsonb_typeof(_input->'priceKobo') IS DISTINCT FROM 'number' OR coalesce(_input->>'priceKobo','') !~ '^[0-9]{1,10}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
   price_value:=(_input->>'priceKobo')::bigint;
  ELSE price_value:=CASE WHEN action='edit' THEN post.price_kobo ELSE 0 END; END IF;
  IF price_value<0 OR price_value>1000000000 OR (price_value>0 AND price_value<20000) OR (price_value>0 AND _input->>'visibility'='private') THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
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
 IF (action IN ('create','edit') AND price_value>0) OR (action IN ('submit','approve') AND post.price_kobo>0) THEN
  PERFORM 1 FROM student_text_private.activation WHERE singleton FOR SHARE;
  IF NOT student_text_private.commerce_open() THEN RAISE EXCEPTION 'PAID_TEXT_DISABLED' USING ERRCODE='55000'; END IF;
 END IF;
 IF action='create' THEN
  IF NOT EXISTS(SELECT 1 FROM public.creator_public_profiles WHERE user_id=actor) THEN RAISE EXCEPTION 'PROFILE_REQUIRED' USING ERRCODE='42501'; END IF;
  INSERT INTO student_text_private.posts(creator_id,title,body,category,visibility,price_kobo) VALUES(actor,title_value,body_value,category_value,visibility_value,price_value) RETURNING * INTO post;
 ELSE
  IF post.version<>expected THEN RAISE EXCEPTION 'STALE_VERSION' USING ERRCODE='23505'; END IF;
  IF action='edit' AND post.status IN ('draft','rejected') THEN
   UPDATE student_text_private.posts SET title=title_value,body=body_value,category=category_value,visibility=visibility_value,price_kobo=price_value,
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
