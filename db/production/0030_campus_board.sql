-- Separate campus announcements and physical goods listings. No orders, charges,
-- digital entitlements, escrow or ticket sales. Default off pending acceptance.
BEGIN;
CREATE SCHEMA student_campus_private;
REVOKE ALL ON SCHEMA student_campus_private FROM PUBLIC,anon,authenticated,service_role;
GRANT USAGE ON SCHEMA student_campus_private TO authenticated;
CREATE TABLE student_campus_private.activation(singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),enabled boolean NOT NULL DEFAULT false);
INSERT INTO student_campus_private.activation(singleton) VALUES(true);
CREATE TABLE student_campus_private.entries(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),owner_id uuid NOT NULL REFERENCES public.student_profiles(user_id),
 campus_id uuid NOT NULL REFERENCES public.institutions(id),kind text NOT NULL CHECK(kind IN('listing','event')),
 title text NOT NULL CHECK(length(title) BETWEEN 3 AND 120),description text NOT NULL CHECK(length(description) BETWEEN 10 AND 2000),
 price_kobo bigint CHECK(price_kobo BETWEEN 0 AND 1000000000),starts_at timestamptz,venue text CHECK(length(venue) BETWEEN 3 AND 120),
 creation_key text NOT NULL CHECK(creation_key ~ '^[A-Za-z0-9_-]{16,128}$'),created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 expires_at timestamptz NOT NULL,status text NOT NULL DEFAULT 'pending' CHECK(status IN('pending','approved','rejected','removed')),
 UNIQUE(owner_id,creation_key),CHECK(expires_at>created_at),
 CHECK((kind='listing' AND price_kobo IS NOT NULL AND starts_at IS NULL AND venue IS NULL) OR (kind='event' AND price_kobo IS NULL AND starts_at IS NOT NULL AND venue IS NOT NULL AND starts_at>created_at AND expires_at>starts_at))
);
CREATE INDEX campus_board_discovery ON student_campus_private.entries(campus_id,kind,created_at DESC,id DESC) WHERE status='approved';
CREATE INDEX campus_board_owner ON student_campus_private.entries(owner_id,created_at DESC,id DESC);
CREATE INDEX campus_board_moderation ON student_campus_private.entries(kind,created_at DESC,id DESC) WHERE status='pending';
CREATE TABLE student_campus_private.reports(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),entry_id uuid NOT NULL REFERENCES student_campus_private.entries(id),
 reporter_id uuid NOT NULL REFERENCES public.student_profiles(user_id),reason text NOT NULL CHECK(length(reason) BETWEEN 10 AND 1000),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),status text NOT NULL DEFAULT 'open' CHECK(status IN('open','hidden','dismissed')),
 reviewer_id uuid REFERENCES auth.users(id),review_note text,UNIQUE(entry_id,reporter_id)
);
CREATE INDEX campus_board_report_queue ON student_campus_private.reports(created_at DESC,id DESC) WHERE status='open';
CREATE INDEX campus_board_reporter ON student_campus_private.reports(reporter_id,created_at DESC);
ALTER TABLE student_campus_private.activation ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_campus_private.entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_campus_private.reports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA student_campus_private FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION student_campus_private.visible(e student_campus_private.entries,_actor uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT _actor=auth.uid() AND e.status='approved' AND e.expires_at>statement_timestamp()
 AND public.affiliation_eligible(_actor) AND student_social_private.preview_allowed(e.owner_id)
 AND EXISTS(SELECT 1 FROM public.student_profiles p JOIN public.institutions i ON i.id=p.institution_id AND i.active WHERE p.user_id=_actor AND p.institution_id=e.campus_id)
 AND EXISTS(SELECT 1 FROM public.student_profiles p WHERE p.user_id=e.owner_id AND p.institution_id=e.campus_id)
 AND NOT EXISTS(SELECT 1 FROM public.social_contact_blocks b WHERE (b.blocker_id=_actor AND b.blocked_id=e.owner_id) OR (b.blocker_id=e.owner_id AND b.blocked_id=_actor))
 AND NOT EXISTS(SELECT 1 FROM public.creator_restrictions r WHERE r.creator_id=_actor AND r.viewer_id=e.owner_id AND r.deny_view);
$$;
-- A first DM to a seller is allowed only while a same-campus approved listing
-- is visible, the board is enabled and the existing message opt-in is true.
CREATE FUNCTION student_campus_private.seller_visible(_seller uuid,_actor uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM student_campus_private.activation WHERE singleton AND enabled)
 AND _seller<>_actor AND EXISTS(SELECT 1 FROM student_campus_private.entries e WHERE e.owner_id=_seller AND e.kind='listing' AND student_campus_private.visible(e,_actor));
$$;
REVOKE ALL ON FUNCTION student_campus_private.seller_visible(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
-- Fail closed on an unexpected installed message implementation instead of
-- silently overwriting later security changes. Body is from the exact reviewed
-- task W04 hosted-messaging.sql at the base commit. Resolve drift explicitly.
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_catalog.pg_proc p WHERE p.oid='student_social_private.message_action(text,uuid,text,boolean,uuid[])'::regprocedure AND md5(p.prosrc)='3fc008d80edbf563680ac4beb20d76fd') THEN
  RAISE EXCEPTION 'CAMPUS_BOARD_MESSAGE_BASE_MISMATCH';
 END IF;
END $$;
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
     IF NOT contact AND NOT public.creator_has_approved_public_work(_peer) AND NOT student_campus_private.seller_visible(_peer,actor) THEN RAISE EXCEPTION 'CONTACT_UNAVAILABLE' USING ERRCODE='42501'; END IF;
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
     OR ((public.creator_has_approved_public_work(_peer) OR student_campus_private.seller_visible(_peer,actor)) AND EXISTS(SELECT 1 FROM public.social_message_preferences p WHERE p.user_id=_peer AND p.allow_messages)))
   THEN RAISE EXCEPTION 'RECIPIENT_UNAVAILABLE' USING ERRCODE='42501'; END IF;
 -- Separate sender lock prevents concurrent sends to different peers bypassing quota.
 PERFORM pg_advisory_xact_lock(hashtextextended('student-social-sender:'||actor::text,0));
 IF (SELECT count(*) FROM public.social_messages m WHERE m.sender_id=actor AND m.created_at>clock_timestamp()-interval '1 hour')>=30
   THEN RAISE EXCEPTION 'MESSAGE_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
 INSERT INTO public.social_messages(sender_id,recipient_id,body) VALUES(actor,_peer,btrim(_body)) RETURNING id,created_at INTO mid,at_time;
 RETURN jsonb_build_object('id',mid,'senderId',actor,'recipientId',_peer,'body',btrim(_body),'createdAt',at_time);
END $$;
CREATE FUNCTION student_campus_private.payload(e student_campus_private.entries,_contact boolean) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT jsonb_build_object('id',e.id,'ownerId',e.owner_id,'campusId',e.campus_id,'kind',e.kind,'title',e.title,'description',e.description,
 'priceKobo',e.price_kobo,'startsAt',e.starts_at,'venue',e.venue,'status',e.status,'createdAt',e.created_at,'expiresAt',e.expires_at,
 'displayName',coalesce(p.display_name,'Student'),'handle',coalesce(p.handle,''),'canContact',coalesce(_contact AND e.kind='listing' AND e.owner_id<>auth.uid()
 AND student_campus_private.visible(e,auth.uid())
 AND NOT EXISTS(SELECT 1 FROM public.creator_restrictions r WHERE r.creator_id=e.owner_id AND r.viewer_id=auth.uid() AND r.deny_message)
 AND (EXISTS(SELECT 1 FROM public.social_messages m WHERE m.sender_id=e.owner_id AND m.recipient_id=auth.uid()) OR
 (student_campus_private.seller_visible(e.owner_id,auth.uid()) AND EXISTS(SELECT 1 FROM public.social_message_preferences m WHERE m.user_id=e.owner_id AND m.allow_messages))),false))
 FROM (SELECT 1) x LEFT JOIN public.creator_public_profiles p ON p.user_id=e.owner_id;
$$;
REVOKE ALL ON FUNCTION student_campus_private.visible(student_campus_private.entries,uuid),student_campus_private.payload(student_campus_private.entries,boolean) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION student_campus_private.command(_input jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); op text; k text; e student_campus_private.entries%ROWTYPE; r student_campus_private.reports%ROWTYPE;
 campus uuid; staff boolean; eligible boolean; target uuid; cursor_id uuid; cursor_at timestamptz; result jsonb; term text; title_value text; description_value text; key_value text; price_value bigint; start_value timestamptz; end_value timestamptz; venue_value text; reason_value text; decision text;
BEGIN
 IF actor IS NULL OR NOT coalesce(student_social_private.active_session(),false) THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _input IS NULL OR jsonb_typeof(_input)<>'object' OR octet_length(_input::text)>16384 OR jsonb_typeof(_input->'action') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 op:=_input->>'action';k:=_input->>'kind';
 SELECT p.institution_id INTO campus FROM public.student_profiles p JOIN public.institutions i ON i.id=p.institution_id AND i.active WHERE p.user_id=actor;
 eligible:=coalesce(public.affiliation_eligible(actor),false) AND campus IS NOT NULL;
 staff:=EXISTS(SELECT 1 FROM public.platform_staff WHERE user_id=actor AND role='admin' AND active);
 -- An owner can remove their own listing and staff can hide harmful material
 -- even after new publication is disabled. Other operations remain gated.
 IF NOT EXISTS(SELECT 1 FROM student_campus_private.activation WHERE singleton AND enabled) AND op<>'remove' AND NOT (staff AND ((op='moderate' OR op='reviewReport') AND _input->>'decision'='hide')) THEN RAISE EXCEPTION 'CAMPUS_BOARD_DISABLED' USING ERRCODE='42501'; END IF;
 IF op IN('list','own','queue','reports') THEN
  IF k IS NULL OR k NOT IN('listing','event') OR _input-ARRAY['action','kind','q','beforeId','beforeCreatedAt']<>'{}'::jsonb OR (op<>'list' AND _input?'q') OR (_input?'beforeId')<>(_input?'beforeCreatedAt') THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  IF _input?'q' AND (jsonb_typeof(_input->'q') IS DISTINCT FROM 'string' OR length(_input->>'q')>80) THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  IF _input?'beforeId' THEN
   IF jsonb_typeof(_input->'beforeId') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'beforeCreatedAt') IS DISTINCT FROM 'string' OR (_input->>'beforeCreatedAt') !~ '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{1,6})?(Z|[+-]\d\d:\d\d)$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
   cursor_id:=(_input->>'beforeId')::uuid;cursor_at:=(_input->>'beforeCreatedAt')::timestamptz;
  END IF;
  IF (op IN('queue','reports') AND NOT staff) OR (op='list' AND NOT eligible) THEN RAISE EXCEPTION 'CAMPUS_BOARD_FORBIDDEN' USING ERRCODE='42501'; END IF;
  IF op='reports' THEN
   SELECT coalesce(jsonb_agg(q.payload ORDER BY q.created_at DESC,q.id DESC),'[]'::jsonb) INTO result FROM (
    SELECT x.id,x.created_at,jsonb_build_object('reportId',x.id,'reason',x.reason,'reportedAt',x.created_at,'entry',student_campus_private.payload(b,false)) payload
    FROM student_campus_private.reports x JOIN student_campus_private.entries b ON b.id=x.entry_id
    WHERE x.status='open' AND b.kind=k AND b.owner_id<>actor AND x.reporter_id<>actor AND (cursor_id IS NULL OR (x.created_at,x.id)<(cursor_at,cursor_id)) ORDER BY x.created_at DESC,x.id DESC LIMIT 20
   ) q; RETURN result;
  END IF;
  term:=lower(btrim(coalesce(_input->>'q','')));
  SELECT coalesce(jsonb_agg(q.payload ORDER BY q.created_at DESC,q.id DESC),'[]'::jsonb) INTO result FROM (
   SELECT b.id,b.created_at,student_campus_private.payload(b,op='list') payload FROM student_campus_private.entries b
   WHERE b.kind=k AND (cursor_id IS NULL OR (b.created_at,b.id)<(cursor_at,cursor_id)) AND
    ((op='own' AND b.owner_id=actor) OR (op='queue' AND b.owner_id<>actor AND b.status='pending' AND b.expires_at>statement_timestamp()) OR
     (op='list' AND b.campus_id=campus AND student_campus_private.visible(b,actor) AND (term='' OR strpos(lower(concat_ws(' ',b.title,b.description)),term)>0)))
   ORDER BY b.created_at DESC,b.id DESC LIMIT 20
  ) q;RETURN result;
 END IF;
 IF op='create' THEN
  IF NOT eligible OR NOT EXISTS(SELECT 1 FROM public.creator_public_profiles WHERE user_id=actor) THEN RAISE EXCEPTION 'STUDENT_PROFILE_REQUIRED' USING ERRCODE='42501'; END IF;
  IF k IS NULL OR k NOT IN('listing','event') OR jsonb_typeof(_input->'title') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'description') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'creationKey') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  title_value:=btrim(_input->>'title');description_value:=btrim(_input->>'description');key_value:=_input->>'creationKey';
  IF length(title_value) NOT BETWEEN 3 AND 120 OR length(description_value) NOT BETWEEN 10 AND 2000 OR key_value !~ '^[A-Za-z0-9_-]{16,128}$' OR title_value ~ '[[:cntrl:]]' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  IF k='listing' THEN
   IF _input-ARRAY['action','kind','title','description','creationKey','priceKobo']<>'{}'::jsonb OR jsonb_typeof(_input->'priceKobo') IS DISTINCT FROM 'number' OR (_input->>'priceKobo') !~ '^[0-9]{1,10}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
   price_value:=(_input->>'priceKobo')::bigint;IF price_value>1000000000 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  ELSE
   IF _input-ARRAY['action','kind','title','description','creationKey','startsAt','expiresAt','venue']<>'{}'::jsonb OR jsonb_typeof(_input->'startsAt') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'expiresAt') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'venue') IS DISTINCT FROM 'string' OR (_input->>'startsAt') !~ '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{1,6})?(Z|[+-]\d\d:\d\d)$' OR (_input->>'expiresAt') !~ '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{1,6})?(Z|[+-]\d\d:\d\d)$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
   start_value:=(_input->>'startsAt')::timestamptz;end_value:=(_input->>'expiresAt')::timestamptz;venue_value:=btrim(_input->>'venue');
   IF length(venue_value) NOT BETWEEN 3 AND 120 OR venue_value ~ '[[:cntrl:]]' OR end_value<=start_value OR end_value>start_value+interval '7 days' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('campus-board-owner:'||actor::text,0));
  IF NOT coalesce(student_social_private.active_session(),false) OR NOT coalesce(public.affiliation_eligible(actor),false) OR NOT EXISTS(SELECT 1 FROM public.student_profiles p JOIN public.institutions i ON i.id=p.institution_id AND i.active WHERE p.user_id=actor AND p.institution_id=campus) THEN RAISE EXCEPTION 'STUDENT_REQUIRED' USING ERRCODE='42501'; END IF;
  SELECT * INTO e FROM student_campus_private.entries WHERE owner_id=actor AND creation_key=key_value;
  IF FOUND THEN
   IF e.campus_id<>campus OR e.kind<>k OR e.title<>title_value OR e.description<>description_value OR e.price_kobo IS DISTINCT FROM price_value OR e.starts_at IS DISTINCT FROM start_value OR e.venue IS DISTINCT FROM venue_value OR (k='event' AND e.expires_at IS DISTINCT FROM end_value) THEN RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT' USING ERRCODE='23505'; END IF;
   RETURN student_campus_private.payload(e,false);
  END IF;
  IF (SELECT count(*) FROM student_campus_private.entries WHERE owner_id=actor AND created_at>clock_timestamp()-interval '1 day')>=10 OR (SELECT count(*) FROM student_campus_private.entries WHERE owner_id=actor AND status IN('pending','approved') AND expires_at>clock_timestamp())>=20 THEN RAISE EXCEPTION 'CAMPUS_BOARD_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
  IF k='event' AND (start_value<=clock_timestamp() OR start_value>clock_timestamp()+interval '90 days') THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  INSERT INTO student_campus_private.entries(owner_id,campus_id,kind,title,description,price_kobo,starts_at,venue,creation_key,expires_at) VALUES(actor,campus,k,title_value,description_value,price_value,start_value,venue_value,key_value,CASE WHEN k='listing' THEN clock_timestamp()+interval '30 days' ELSE end_value END) RETURNING * INTO e;
  INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'campus_board.created','campus_board_entry',e.id);
  RETURN student_campus_private.payload(e,false);
 END IF;
 IF op='reviewReport' THEN
  IF NOT staff THEN RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE='42501'; END IF;
  IF _input-ARRAY['action','reportId','decision','reason']<>'{}'::jsonb OR jsonb_typeof(_input->'reportId') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'reason') IS DISTINCT FROM 'string' OR jsonb_typeof(_input->'decision') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  decision:=_input->>'decision';reason_value:=btrim(_input->>'reason');IF decision NOT IN('dismiss','hide') OR length(reason_value) NOT BETWEEN 5 AND 1000 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  SELECT entry_id INTO target FROM student_campus_private.reports WHERE id=(_input->>'reportId')::uuid;
  SELECT * INTO e FROM student_campus_private.entries WHERE id=target FOR UPDATE;
  SELECT * INTO r FROM student_campus_private.reports WHERE id=(_input->>'reportId')::uuid AND entry_id=e.id FOR UPDATE;
  IF NOT FOUND OR e.owner_id=actor OR r.reporter_id=actor OR NOT coalesce(student_social_private.active_session(),false) OR NOT EXISTS(SELECT 1 FROM public.platform_staff WHERE user_id=actor AND role='admin' AND active) THEN RAISE EXCEPTION 'REPORT_FORBIDDEN' USING ERRCODE='42501'; END IF;
  IF r.status<>'open' THEN RAISE EXCEPTION 'REPORT_ALREADY_REVIEWED' USING ERRCODE='23505'; END IF;
  IF decision='hide' THEN UPDATE student_campus_private.entries SET status='removed' WHERE id=e.id;END IF;
  UPDATE student_campus_private.reports SET status=CASE WHEN decision='hide' THEN 'hidden' ELSE 'dismissed' END,reviewer_id=actor,review_note=reason_value WHERE id=r.id RETURNING * INTO r;
  INSERT INTO public.audit_events(actor_id,action,target_kind,target_id,reason) VALUES(actor,'campus_board.report.'||r.status,'campus_board_entry',e.id,reason_value);
  RETURN jsonb_build_object('reportId',r.id,'status',r.status);
 END IF;
 IF op NOT IN('remove','report','moderate') OR jsonb_typeof(_input->'id') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 target:=(_input->>'id')::uuid;
 SELECT * INTO e FROM student_campus_private.entries WHERE id=target FOR UPDATE;
 IF NOT FOUND OR NOT coalesce(student_social_private.active_session(),false) THEN RAISE EXCEPTION 'ENTRY_FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF op='remove' THEN
  IF _input-ARRAY['action','id']<>'{}'::jsonb OR e.owner_id<>actor THEN RAISE EXCEPTION 'ENTRY_FORBIDDEN' USING ERRCODE='42501'; END IF;
  IF e.status<>'removed' THEN UPDATE student_campus_private.entries SET status='removed' WHERE id=e.id;
   INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'campus_board.removed','campus_board_entry',e.id);END IF;
  RETURN jsonb_build_object('id',e.id,'ownerId',actor,'status','removed');
 END IF;
 IF jsonb_typeof(_input->'reason') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;reason_value:=btrim(_input->>'reason');
 IF op='report' THEN
  IF _input-ARRAY['action','id','reason']<>'{}'::jsonb OR length(reason_value) NOT BETWEEN 10 AND 1000 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  IF e.owner_id=actor OR NOT coalesce(student_campus_private.visible(e,actor),false) THEN RAISE EXCEPTION 'ENTRY_FORBIDDEN' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('campus-board-reporter:'||actor::text,0));
  SELECT * INTO r FROM student_campus_private.reports WHERE entry_id=e.id AND reporter_id=actor;
  IF FOUND THEN IF r.reason<>reason_value THEN RAISE EXCEPTION 'REPORT_CONFLICT' USING ERRCODE='23505'; END IF;
  ELSE
   IF (SELECT count(*) FROM student_campus_private.reports WHERE reporter_id=actor AND created_at>clock_timestamp()-interval '1 hour')>=10 THEN RAISE EXCEPTION 'CAMPUS_BOARD_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
   INSERT INTO student_campus_private.reports(entry_id,reporter_id,reason) VALUES(e.id,actor,reason_value) RETURNING * INTO r;
   INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'campus_board.reported','campus_board_entry',e.id);
  END IF;
  RETURN jsonb_build_object('id',e.id,'reportId',r.id,'reporterId',actor);
 END IF;
 IF NOT staff OR e.owner_id=actor OR NOT EXISTS(SELECT 1 FROM public.platform_staff WHERE user_id=actor AND role='admin' AND active) THEN RAISE EXCEPTION 'ADMIN_REQUIRED' USING ERRCODE='42501'; END IF;
 IF _input-ARRAY['action','id','decision','reason']<>'{}'::jsonb OR jsonb_typeof(_input->'decision') IS DISTINCT FROM 'string' OR length(reason_value) NOT BETWEEN 5 AND 1000 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 decision:=_input->>'decision';
 IF decision='approve' AND e.status='pending' AND e.expires_at>clock_timestamp() AND (e.kind='listing' OR e.starts_at>clock_timestamp()) AND public.affiliation_eligible(e.owner_id) AND EXISTS(SELECT 1 FROM public.student_profiles p JOIN public.institutions i ON i.id=p.institution_id AND i.active WHERE p.user_id=e.owner_id AND p.institution_id=e.campus_id) THEN result:=to_jsonb('approved'::text);
 ELSIF decision='reject' AND e.status='pending' THEN result:=to_jsonb('rejected'::text);
 ELSIF decision='hide' AND e.status IN('pending','approved') THEN result:=to_jsonb('removed'::text);
 ELSE RAISE EXCEPTION 'MODERATION_CONFLICT' USING ERRCODE='23505';END IF;
 UPDATE student_campus_private.entries SET status=result#>>'{}' WHERE id=e.id RETURNING * INTO e;
 INSERT INTO public.audit_events(actor_id,action,target_kind,target_id,reason) VALUES(actor,'campus_board.'||e.status,'campus_board_entry',e.id,reason_value);
 RETURN jsonb_build_object('id',e.id,'ownerId',e.owner_id,'status',e.status);
END $$;
REVOKE ALL ON FUNCTION student_campus_private.command(jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_campus_private.command(jsonb) TO authenticated;
CREATE FUNCTION public.campus_board_command(_input jsonb) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT student_campus_private.command(_input); $$;
REVOKE ALL ON FUNCTION public.campus_board_command(jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.campus_board_command(jsonb) TO authenticated;
COMMIT;
