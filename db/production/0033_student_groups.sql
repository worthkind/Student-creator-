-- Course-independent public/private student groups. No direct client table grants.
-- Pilot scope: same active campus, owner-led moderation, explicit invitation consent.
-- Do not add this private schema to PostgREST exposed schemas. Default OFF.
BEGIN;
CREATE SCHEMA student_groups_private;
REVOKE ALL ON SCHEMA student_groups_private FROM PUBLIC,anon,authenticated,service_role;
GRANT USAGE ON SCHEMA student_groups_private TO authenticated;
CREATE TABLE student_groups_private.activation(singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),enabled boolean NOT NULL DEFAULT false);
INSERT INTO student_groups_private.activation(singleton) VALUES(true);
CREATE TABLE student_groups_private.groups(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), campus_id uuid NOT NULL REFERENCES public.institutions(id),
 owner_id uuid NOT NULL REFERENCES public.student_profiles(user_id), title text NOT NULL CHECK(length(title) BETWEEN 3 AND 100),
 description text NOT NULL CHECK(length(description) BETWEEN 3 AND 500), visibility text NOT NULL CHECK(visibility IN('public','private')),
 creation_key text NOT NULL CHECK(creation_key ~ '^[A-Za-z0-9_-]{16,128}$'), created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 closed_at timestamptz, UNIQUE(owner_id,creation_key)
);
CREATE INDEX student_groups_campus ON student_groups_private.groups(campus_id,created_at DESC,id DESC) WHERE closed_at IS NULL;
CREATE INDEX student_groups_owner ON student_groups_private.groups(owner_id,created_at DESC);
CREATE TABLE student_groups_private.memberships(
 group_id uuid NOT NULL REFERENCES student_groups_private.groups(id), user_id uuid NOT NULL REFERENCES public.student_profiles(user_id),
 state text NOT NULL CHECK(state IN('invited','active','left','removed','declined')), invitation_id uuid UNIQUE,
 invite_until timestamptz, changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(group_id,user_id), CHECK((state='invited')=(invitation_id IS NOT NULL AND invite_until IS NOT NULL)),
 CHECK((invitation_id IS NULL)=(invite_until IS NULL))
);
CREATE INDEX student_groups_membership_lookup ON student_groups_private.memberships(user_id,state,group_id);
CREATE TABLE student_groups_private.posts(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), group_id uuid NOT NULL REFERENCES student_groups_private.groups(id),
 author_id uuid NOT NULL REFERENCES public.student_profiles(user_id), parent_id uuid, body text NOT NULL CHECK(length(body) BETWEEN 3 AND 2000),
 creation_key text NOT NULL CHECK(creation_key ~ '^[A-Za-z0-9_-]{16,128}$'), created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 hidden_at timestamptz, UNIQUE(author_id,creation_key), UNIQUE(group_id,id),
 FOREIGN KEY(group_id,parent_id) REFERENCES student_groups_private.posts(group_id,id)
);
CREATE INDEX student_groups_post_feed ON student_groups_private.posts(group_id,created_at DESC,id DESC);
CREATE INDEX student_groups_post_quota ON student_groups_private.posts(author_id,created_at DESC);
CREATE TABLE student_groups_private.reports(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), group_id uuid NOT NULL REFERENCES student_groups_private.groups(id), post_id uuid,
 reporter_id uuid NOT NULL REFERENCES public.student_profiles(user_id), reason text NOT NULL CHECK(length(reason) BETWEEN 10 AND 1000),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(), status text NOT NULL DEFAULT 'open' CHECK(status IN('open','hidden','dismissed')),
 reviewer_id uuid REFERENCES auth.users(id), review_note text,
 FOREIGN KEY(group_id,post_id) REFERENCES student_groups_private.posts(group_id,id),
 CHECK(reviewer_id IS NULL OR reviewer_id<>reporter_id)
);
CREATE UNIQUE INDEX student_groups_one_group_report ON student_groups_private.reports(group_id,reporter_id) WHERE post_id IS NULL;
CREATE UNIQUE INDEX student_groups_one_post_report ON student_groups_private.reports(post_id,reporter_id) WHERE post_id IS NOT NULL;
CREATE INDEX student_groups_report_queue ON student_groups_private.reports(created_at DESC,id DESC) WHERE status='open';
CREATE INDEX student_groups_report_quota ON student_groups_private.reports(reporter_id,created_at DESC);
ALTER TABLE student_groups_private.activation ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_groups_private.groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_groups_private.memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_groups_private.posts ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_groups_private.reports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA student_groups_private FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION student_groups_private.eligible(_user uuid,_campus uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT coalesce(public.affiliation_eligible(_user),false) AND EXISTS(SELECT 1 FROM public.student_profiles p JOIN public.institutions i ON i.id=p.institution_id AND i.active WHERE p.user_id=_user AND p.institution_id=_campus);
$$;
CREATE FUNCTION student_groups_private.blocked(_a uuid,_b uuid,_interaction text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM public.social_contact_blocks b WHERE (b.blocker_id=_a AND b.blocked_id=_b) OR (b.blocker_id=_b AND b.blocked_id=_a)) OR EXISTS(
 SELECT 1 FROM public.creator_restrictions r WHERE ((r.creator_id=_a AND r.viewer_id=_b) OR (r.creator_id=_b AND r.viewer_id=_a)) AND
 (r.deny_view OR (_interaction='invite' AND r.deny_message) OR (_interaction='reply' AND r.deny_comment)));
$$;
CREATE FUNCTION student_groups_private.available(g student_groups_private.groups,_actor uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT g.closed_at IS NULL AND student_groups_private.eligible(_actor,g.campus_id) AND student_groups_private.eligible(g.owner_id,g.campus_id)
 AND NOT student_groups_private.blocked(_actor,g.owner_id,'view');
$$;
CREATE FUNCTION student_groups_private.member(_group uuid,_actor uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM student_groups_private.memberships m WHERE m.group_id=_group AND m.user_id=_actor AND m.state='active');
$$;
CREATE FUNCTION student_groups_private.visible_post(p student_groups_private.posts,g student_groups_private.groups,_actor uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT p.group_id=g.id AND p.hidden_at IS NULL AND student_groups_private.eligible(p.author_id,g.campus_id) AND NOT student_groups_private.blocked(_actor,p.author_id,'view')
 AND (p.parent_id IS NULL OR EXISTS(SELECT 1 FROM student_groups_private.posts parent WHERE parent.id=p.parent_id AND parent.group_id=g.id AND parent.parent_id IS NULL AND parent.hidden_at IS NULL
 AND student_groups_private.eligible(parent.author_id,g.campus_id) AND NOT student_groups_private.blocked(_actor,parent.author_id,'view')));
$$;
CREATE FUNCTION student_groups_private.group_payload(g student_groups_private.groups,_actor uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT jsonb_build_object('id',g.id,'title',g.title,'description',g.description,'ownerId',g.owner_id,'campusId',g.campus_id,'visibility',g.visibility,'createdAt',g.created_at,
 'membership',coalesce((SELECT CASE WHEN m.state='invited' AND m.invite_until<=statement_timestamp() THEN 'none' ELSE m.state END FROM student_groups_private.memberships m WHERE m.group_id=g.id AND m.user_id=_actor),'none'),
 'invitationId',(SELECT m.invitation_id FROM student_groups_private.memberships m WHERE m.group_id=g.id AND m.user_id=_actor AND m.state='invited' AND m.invite_until>statement_timestamp()),
 'inviteUntil',(SELECT m.invite_until FROM student_groups_private.memberships m WHERE m.group_id=g.id AND m.user_id=_actor AND m.state='invited' AND m.invite_until>statement_timestamp()));
$$;
CREATE FUNCTION student_groups_private.require_keys(_input jsonb,_allowed text[],_required text[]) RETURNS void LANGUAGE plpgsql IMMUTABLE SET search_path='' AS $$
BEGIN
 IF _input-(_allowed||ARRAY['action'])<>'{}'::jsonb OR NOT (_input ?& _required) THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
END $$;
CREATE FUNCTION student_groups_private.str(_input jsonb,_key text,_min integer,_max integer) RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path='' AS $$
DECLARE v text;
BEGIN
 IF jsonb_typeof(_input->_key) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 v:=btrim(_input->>_key);IF length(v) NOT BETWEEN _min AND _max OR translate(v,chr(9)||chr(10)||chr(13),'') ~ '[[:cntrl:]]' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;RETURN v;
END $$;
CREATE FUNCTION student_groups_private.uuid_input(_input jsonb,_key text) RETURNS uuid LANGUAGE plpgsql IMMUTABLE SET search_path='' AS $$
DECLARE v text;
BEGIN
 v:=student_groups_private.str(_input,_key,36,36);IF v !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;RETURN v::uuid;
END $$;
CREATE FUNCTION student_groups_private.command(_input jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); op text; campus uuid; g student_groups_private.groups%ROWTYPE; m student_groups_private.memberships%ROWTYPE; p student_groups_private.posts%ROWTYPE; r student_groups_private.reports%ROWTYPE;
 group_id_value uuid; target uuid; post_id_value uuid; parent_value uuid; invite_value uuid; report_id_value uuid; cursor_id uuid; cursor_at timestamptz; result jsonb; title_value text; description_value text; visibility_value text; key_value text; body_value text; reason_value text; decision text; is_staff boolean; own boolean; active_member boolean; state_value text;
BEGIN
 IF actor IS NULL OR NOT coalesce(student_creators_private.current_session_active(),false) THEN RAISE EXCEPTION 'AUTH_REQUIRED' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM student_groups_private.activation WHERE singleton AND enabled) THEN RAISE EXCEPTION 'GROUPS_DISABLED' USING ERRCODE='42501'; END IF;
 IF _input IS NULL OR jsonb_typeof(_input) IS DISTINCT FROM 'object' OR octet_length(_input::text)>16384 THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
 op:=student_groups_private.str(_input,'action',1,32);
 is_staff:=coalesce(public.week7_staff_has_capability(actor,'content.moderate'),false);
 SELECT institution_id INTO campus FROM public.student_profiles WHERE user_id=actor;
 IF op IN('discover','mine','invitations','posts','members','reports') THEN
  IF (_input?'beforeId')<>(_input?'beforeAt') THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  IF _input?'beforeId' THEN
   cursor_id:=student_groups_private.uuid_input(_input,'beforeId');
   body_value:=student_groups_private.str(_input,'beforeAt',20,40);
   IF body_value !~ '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{1,6})?(Z|[+-]\d\d:\d\d)$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
   cursor_at:=body_value::timestamptz;
  END IF;
 END IF;
 IF op='reports' THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['beforeId','beforeAt'],ARRAY[]::text[]);
  IF NOT is_staff THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  SELECT coalesce(jsonb_agg(q.payload ORDER BY q.created_at DESC,q.id DESC),'[]'::jsonb) INTO result FROM (
   SELECT x.id,x.created_at,jsonb_build_object('id',x.id,'groupId',x.group_id,'postId',x.post_id,'reason',x.reason,'createdAt',x.created_at,'title',grp.title,'body',CASE WHEN x.post_id IS NULL THEN grp.description ELSE post.body END) payload
   FROM student_groups_private.reports x JOIN student_groups_private.groups grp ON grp.id=x.group_id LEFT JOIN student_groups_private.posts post ON post.id=x.post_id AND post.group_id=grp.id
   WHERE x.status='open' AND x.reporter_id<>actor AND grp.owner_id<>actor AND (post.author_id IS NULL OR post.author_id<>actor) AND (cursor_id IS NULL OR (x.created_at,x.id)<(cursor_at,cursor_id)) ORDER BY x.created_at DESC,x.id DESC LIMIT 20
  ) q;RETURN jsonb_build_object('actorId',actor,'action',op,'data',result);
 END IF;
 IF op='reviewReport' THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['reportId','decision','reason'],ARRAY['reportId','decision','reason']);
  IF NOT is_staff THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  report_id_value:=student_groups_private.uuid_input(_input,'reportId');decision:=student_groups_private.str(_input,'decision',4,7);reason_value:=student_groups_private.str(_input,'reason',5,1000);
  IF decision NOT IN('hide','dismiss') THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  SELECT x.group_id INTO group_id_value FROM student_groups_private.reports x WHERE x.id=report_id_value;
  SELECT * INTO g FROM student_groups_private.groups WHERE id=group_id_value FOR UPDATE;
  SELECT * INTO r FROM student_groups_private.reports WHERE id=report_id_value AND group_id=g.id FOR UPDATE;
  IF NOT FOUND OR r.reporter_id=actor OR g.owner_id=actor OR EXISTS(SELECT 1 FROM student_groups_private.posts WHERE id=r.post_id AND author_id=actor) OR NOT coalesce(student_creators_private.current_session_active(),false) OR NOT coalesce(public.week7_staff_has_capability(actor,'content.moderate'),false) THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  state_value:=CASE WHEN decision='hide' THEN 'hidden' ELSE 'dismissed' END;
  IF r.status='open' THEN
   IF decision='hide' AND r.post_id IS NULL THEN UPDATE student_groups_private.groups SET closed_at=coalesce(closed_at,clock_timestamp()) WHERE id=g.id;
   ELSIF decision='hide' THEN UPDATE student_groups_private.posts SET hidden_at=coalesce(hidden_at,clock_timestamp()) WHERE id=r.post_id AND group_id=g.id;END IF;
   UPDATE student_groups_private.reports SET status=state_value,reviewer_id=actor,review_note=reason_value WHERE id=r.id;
   INSERT INTO public.audit_events(actor_id,action,target_kind,target_id,reason) VALUES(actor,'student_group.report.'||state_value,'student_group_report',r.id,reason_value);
  ELSIF r.status<>state_value OR r.reviewer_id<>actor OR r.review_note<>reason_value THEN RAISE EXCEPTION 'GROUP_CONFLICT' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('actorId',actor,'action',op,'data',jsonb_build_object('id',r.id,'status',state_value));
 END IF;
 IF NOT student_groups_private.eligible(actor,campus) THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF op IN('discover','mine','invitations') THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['beforeId','beforeAt'],ARRAY[]::text[]);
  SELECT coalesce(jsonb_agg(q.payload ORDER BY q.created_at DESC,q.id DESC),'[]'::jsonb) INTO result FROM (
   SELECT grp.id,grp.created_at,student_groups_private.group_payload(grp,actor) payload FROM student_groups_private.groups grp LEFT JOIN student_groups_private.memberships mem ON mem.group_id=grp.id AND mem.user_id=actor
   WHERE grp.campus_id=campus AND student_groups_private.available(grp,actor) AND (cursor_id IS NULL OR (grp.created_at,grp.id)<(cursor_at,cursor_id)) AND
   ((op='discover' AND grp.visibility='public' AND mem.state IS DISTINCT FROM 'removed') OR (op='mine' AND mem.state='active') OR (op='invitations' AND mem.state='invited' AND mem.invite_until>statement_timestamp() AND NOT student_groups_private.blocked(actor,grp.owner_id,'invite')))
   ORDER BY grp.created_at DESC,grp.id DESC LIMIT 20
  ) q;RETURN jsonb_build_object('actorId',actor,'action',op,'data',result);
 END IF;
 IF op='create' THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['title','description','visibility','creationKey'],ARRAY['title','description','visibility','creationKey']);
  title_value:=student_groups_private.str(_input,'title',3,100);description_value:=student_groups_private.str(_input,'description',3,500);visibility_value:=student_groups_private.str(_input,'visibility',6,7);key_value:=student_groups_private.str(_input,'creationKey',16,128);
  IF visibility_value NOT IN('public','private') OR key_value !~ '^[A-Za-z0-9_-]{16,128}$' OR title_value ~ '[[:cntrl:]]' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('student-group-owner:'||actor::text,0));
  IF NOT coalesce(student_creators_private.current_session_active(),false) OR NOT student_groups_private.eligible(actor,campus) OR NOT EXISTS(SELECT 1 FROM public.creator_public_profiles WHERE user_id=actor) THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  SELECT * INTO g FROM student_groups_private.groups WHERE owner_id=actor AND creation_key=key_value;
  IF FOUND THEN
   IF g.closed_at IS NOT NULL OR g.campus_id<>campus OR g.title<>title_value OR g.description<>description_value OR g.visibility<>visibility_value THEN RAISE EXCEPTION 'GROUP_CONFLICT' USING ERRCODE='23505'; END IF;
  ELSE
   IF (SELECT count(*) FROM student_groups_private.groups WHERE owner_id=actor AND created_at>clock_timestamp()-interval '1 day')>=5 OR (SELECT count(*) FROM student_groups_private.groups WHERE owner_id=actor AND closed_at IS NULL)>=20 THEN RAISE EXCEPTION 'GROUP_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
   INSERT INTO student_groups_private.groups(campus_id,owner_id,title,description,visibility,creation_key) VALUES(campus,actor,title_value,description_value,visibility_value,key_value) RETURNING * INTO g;
   INSERT INTO student_groups_private.memberships(group_id,user_id,state) VALUES(g.id,actor,'active');
   INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'student_group.created','student_group',g.id);
  END IF;
  RETURN jsonb_build_object('actorId',actor,'action',op,'data',student_groups_private.group_payload(g,actor));
 END IF;
 group_id_value:=student_groups_private.uuid_input(_input,'groupId');
 -- Serialize membership, post and moderation writes for a group. Read operations
 -- use the same short row lock so removal and close cannot interleave a write.
 SELECT * INTO g FROM student_groups_private.groups WHERE id=group_id_value FOR UPDATE;
 IF NOT FOUND OR NOT coalesce(student_creators_private.current_session_active(),false) THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
 own:=g.owner_id=actor;
 SELECT * INTO m FROM student_groups_private.memberships WHERE group_id=g.id AND user_id=actor;
 active_member:=coalesce(m.state='active',false);
 -- Owner close and member leave are permitted even if the owner is now blocked.
 IF op='close' THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['groupId'],ARRAY['groupId']);
  IF NOT own THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  IF g.closed_at IS NULL THEN UPDATE student_groups_private.groups SET closed_at=clock_timestamp() WHERE id=g.id; INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'student_group.closed','student_group',g.id);END IF;
  RETURN jsonb_build_object('actorId',actor,'action',op,'data',jsonb_build_object('groupId',g.id,'status','closed'));
 END IF;
 IF op='leave' THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['groupId'],ARRAY['groupId']);
  IF own OR NOT coalesce(m.state IN('active','left'),false) THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  IF m.state='active' THEN UPDATE student_groups_private.memberships SET state='left',invitation_id=NULL,invite_until=NULL,changed_at=clock_timestamp() WHERE group_id=g.id AND user_id=actor;END IF;
  RETURN jsonb_build_object('actorId',actor,'action',op,'data',jsonb_build_object('groupId',g.id,'status','left'));
 END IF;
 IF NOT student_groups_private.available(g,actor) THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF op IN('join','accept','decline') THEN
  IF op='join' THEN
   PERFORM student_groups_private.require_keys(_input,ARRAY['groupId'],ARRAY['groupId']);
   IF g.visibility<>'public' OR m.state='removed' OR m.state='invited' THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
   state_value:='active';
  ELSE
   PERFORM student_groups_private.require_keys(_input,ARRAY['groupId','invitationId'],ARRAY['groupId','invitationId']);
   invite_value:=student_groups_private.uuid_input(_input,'invitationId');
   IF m.state IS DISTINCT FROM 'invited' OR m.invitation_id IS DISTINCT FROM invite_value OR m.invite_until<=clock_timestamp() OR student_groups_private.blocked(actor,g.owner_id,'invite') THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
   state_value:=CASE WHEN op='accept' THEN 'active' ELSE 'declined' END;
  END IF;
  IF state_value='active' AND NOT active_member THEN
   IF (SELECT count(*) FROM student_groups_private.memberships WHERE group_id=g.id AND state='active')>=250 THEN RAISE EXCEPTION 'GROUP_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
   PERFORM pg_advisory_xact_lock(hashtextextended('student-group-join:'||actor::text,0));
   IF (SELECT count(*) FROM student_groups_private.memberships mem JOIN student_groups_private.groups grp ON grp.id=mem.group_id WHERE mem.user_id=actor AND mem.state='active' AND grp.closed_at IS NULL)>=100 THEN RAISE EXCEPTION 'GROUP_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
  END IF;
  IF NOT active_member THEN
   INSERT INTO student_groups_private.memberships(group_id,user_id,state) VALUES(g.id,actor,state_value) ON CONFLICT(group_id,user_id) DO UPDATE SET state=excluded.state,invitation_id=NULL,invite_until=NULL,changed_at=clock_timestamp();
  END IF;
  RETURN jsonb_build_object('actorId',actor,'action',op,'data',jsonb_build_object('groupId',g.id,'status',state_value));
 END IF;
 IF NOT active_member AND NOT (op='report' AND g.visibility='public' AND m.state IS DISTINCT FROM 'removed' AND NOT (_input?'postId')) THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF op='invite' THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['groupId','handle'],ARRAY['groupId','handle']);
  IF NOT own THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  body_value:=student_groups_private.str(_input,'handle',3,24);IF body_value !~ '^[a-z][a-z0-9_]{2,23}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  SELECT user_id INTO target FROM public.creator_public_profiles WHERE handle=body_value;
  IF target IS NULL OR target=actor OR NOT student_groups_private.eligible(target,g.campus_id) OR student_groups_private.blocked(actor,target,'invite') THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  SELECT * INTO m FROM student_groups_private.memberships WHERE group_id=g.id AND user_id=target;
  IF m.state='declined' AND m.changed_at>clock_timestamp()-interval '1 day' THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  IF m.state='active' THEN RAISE EXCEPTION 'GROUP_CONFLICT' USING ERRCODE='23505'; END IF;
  IF m.state='invited' AND m.invite_until>clock_timestamp() THEN
   RETURN jsonb_build_object('actorId',actor,'action',op,'data',jsonb_build_object('groupId',g.id,'status','invited'));
  END IF;
  IF (SELECT count(*) FROM student_groups_private.memberships WHERE group_id=g.id AND state='invited' AND invite_until>clock_timestamp())>=50 OR (SELECT count(*) FROM student_groups_private.memberships WHERE group_id=g.id AND changed_at>clock_timestamp()-interval '1 day')>=100 THEN RAISE EXCEPTION 'GROUP_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
  -- Separate durable audit quota from membership changes (reinvites cannot reset it).
  PERFORM pg_advisory_xact_lock(hashtextextended('student-group-invite:'||actor::text,0));
  IF (SELECT count(*) FROM public.audit_events WHERE actor_id=actor AND action='student_group.invited' AND created_at>clock_timestamp()-interval '1 day')>=50 THEN RAISE EXCEPTION 'GROUP_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
  INSERT INTO student_groups_private.memberships(group_id,user_id,state,invitation_id,invite_until) VALUES(g.id,target,'invited',gen_random_uuid(),clock_timestamp()+interval '7 days') ON CONFLICT(group_id,user_id) DO UPDATE SET state='invited',invitation_id=excluded.invitation_id,invite_until=excluded.invite_until,changed_at=clock_timestamp();
  INSERT INTO public.audit_events(actor_id,action,target_kind,target_id,correlation_id) VALUES(actor,'student_group.invited','student_group',g.id,target::text);
  RETURN jsonb_build_object('actorId',actor,'action',op,'data',jsonb_build_object('groupId',g.id,'status','invited'));
 END IF;
 IF op='members' THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['groupId','beforeId','beforeAt'],ARRAY['groupId']);
  IF NOT own THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  SELECT coalesce(jsonb_agg(q.payload ORDER BY q.changed_at DESC,q.user_id DESC),'[]'::jsonb) INTO result FROM (
   SELECT mem.user_id,mem.changed_at,jsonb_build_object('id',mem.user_id,'groupId',g.id,'handle',coalesce(profile.handle,''),'state',mem.state,'createdAt',mem.changed_at) payload
   FROM student_groups_private.memberships mem LEFT JOIN public.creator_public_profiles profile ON profile.user_id=mem.user_id
   WHERE mem.group_id=g.id AND mem.user_id<>actor AND (mem.state='active' OR (mem.state='invited' AND mem.invite_until>statement_timestamp())) AND (cursor_id IS NULL OR (mem.changed_at,mem.user_id)<(cursor_at,cursor_id)) ORDER BY mem.changed_at DESC,mem.user_id DESC LIMIT 20
  ) q;RETURN jsonb_build_object('actorId',actor,'action',op,'data',result);
 END IF;
 IF op='remove' THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['groupId','memberId'],ARRAY['groupId','memberId']);target:=student_groups_private.uuid_input(_input,'memberId');
  IF NOT own OR target=actor THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  SELECT * INTO m FROM student_groups_private.memberships WHERE group_id=g.id AND user_id=target;
  IF NOT FOUND OR m.state NOT IN('active','invited','removed') THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  IF m.state<>'removed' THEN
   UPDATE student_groups_private.memberships SET state='removed',invitation_id=NULL,invite_until=NULL,changed_at=clock_timestamp() WHERE group_id=g.id AND user_id=target;
   INSERT INTO public.audit_events(actor_id,action,target_kind,target_id,correlation_id) VALUES(actor,'student_group.member.removed','student_group',g.id,target::text);
  END IF;
  RETURN jsonb_build_object('actorId',actor,'action',op,'data',jsonb_build_object('groupId',g.id,'memberId',target,'status','removed'));
 END IF;
 IF op='posts' THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['groupId','beforeId','beforeAt'],ARRAY['groupId']);
  SELECT coalesce(jsonb_agg(q.payload ORDER BY q.created_at DESC,q.id DESC),'[]'::jsonb) INTO result FROM (
   SELECT post.id,post.created_at,jsonb_build_object('id',post.id,'groupId',g.id,'authorId',post.author_id,'handle',coalesce(profile.handle,''),'parentId',post.parent_id,'body',post.body,'createdAt',post.created_at) payload
   FROM student_groups_private.posts post LEFT JOIN public.creator_public_profiles profile ON profile.user_id=post.author_id
   WHERE post.group_id=g.id AND student_groups_private.visible_post(post,g,actor) AND (cursor_id IS NULL OR (post.created_at,post.id)<(cursor_at,cursor_id)) ORDER BY post.created_at DESC,post.id DESC LIMIT 20
  ) q;RETURN jsonb_build_object('actorId',actor,'action',op,'data',result);
 END IF;
 IF op='post' THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['groupId','body','creationKey','parentId'],ARRAY['groupId','body','creationKey']);
  body_value:=student_groups_private.str(_input,'body',3,2000);key_value:=student_groups_private.str(_input,'creationKey',16,128);
  IF key_value !~ '^[A-Za-z0-9_-]{16,128}$' THEN RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023'; END IF;
  IF _input?'parentId' THEN
   parent_value:=student_groups_private.uuid_input(_input,'parentId');
   IF NOT EXISTS(SELECT 1 FROM student_groups_private.posts parent WHERE parent.id=parent_value AND parent.group_id=g.id AND parent.parent_id IS NULL AND student_groups_private.visible_post(parent,g,actor) AND NOT student_groups_private.blocked(actor,parent.author_id,'reply')) THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('student-group-post:'||actor::text,0));
  SELECT * INTO p FROM student_groups_private.posts WHERE author_id=actor AND creation_key=key_value;
  IF FOUND THEN
   IF p.group_id<>g.id OR p.body<>body_value OR p.parent_id IS DISTINCT FROM parent_value OR p.hidden_at IS NOT NULL THEN RAISE EXCEPTION 'GROUP_CONFLICT' USING ERRCODE='23505'; END IF;
  ELSE
   IF (SELECT count(*) FROM student_groups_private.posts WHERE author_id=actor AND created_at>clock_timestamp()-interval '1 hour')>=30 THEN RAISE EXCEPTION 'GROUP_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
   INSERT INTO student_groups_private.posts(group_id,author_id,parent_id,body,creation_key) VALUES(g.id,actor,parent_value,body_value,key_value) RETURNING * INTO p;
  END IF;
  RETURN jsonb_build_object('actorId',actor,'action',op,'data',jsonb_build_object('groupId',g.id,'id',p.id,'status','posted'));
 END IF;
 IF op='hide' THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['groupId','postId'],ARRAY['groupId','postId']);post_id_value:=student_groups_private.uuid_input(_input,'postId');
  SELECT * INTO p FROM student_groups_private.posts WHERE group_id=g.id AND id=post_id_value;
  IF NOT FOUND OR NOT (own OR p.author_id=actor) THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  IF p.hidden_at IS NULL THEN UPDATE student_groups_private.posts SET hidden_at=clock_timestamp() WHERE id=p.id; INSERT INTO public.audit_events(actor_id,action,target_kind,target_id) VALUES(actor,'student_group.post.hidden','student_group_post',p.id);END IF;
  RETURN jsonb_build_object('actorId',actor,'action',op,'data',jsonb_build_object('groupId',g.id,'id',p.id,'status','hidden'));
 END IF;
 IF op='report' THEN
  PERFORM student_groups_private.require_keys(_input,ARRAY['groupId','postId','reason'],ARRAY['groupId','reason']);reason_value:=student_groups_private.str(_input,'reason',10,1000);
  IF _input?'postId' THEN
   post_id_value:=student_groups_private.uuid_input(_input,'postId');SELECT * INTO p FROM student_groups_private.posts WHERE group_id=g.id AND id=post_id_value;
   IF NOT FOUND OR p.author_id=actor OR NOT student_groups_private.visible_post(p,g,actor) THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  ELSIF own THEN RAISE EXCEPTION 'GROUP_FORBIDDEN' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('student-group-report:'||actor::text,0));
  SELECT * INTO r FROM student_groups_private.reports WHERE group_id=g.id AND post_id IS NOT DISTINCT FROM post_id_value AND reporter_id=actor;
  IF FOUND THEN IF r.reason<>reason_value THEN RAISE EXCEPTION 'GROUP_CONFLICT' USING ERRCODE='23505'; END IF;
  ELSE
   IF (SELECT count(*) FROM student_groups_private.reports WHERE reporter_id=actor AND created_at>clock_timestamp()-interval '1 day')>=20 THEN RAISE EXCEPTION 'GROUP_RATE_LIMIT' USING ERRCODE='P0001'; END IF;
   INSERT INTO student_groups_private.reports(group_id,post_id,reporter_id,reason) VALUES(g.id,post_id_value,actor,reason_value) RETURNING * INTO r;
  END IF;
  RETURN jsonb_build_object('actorId',actor,'action',op,'data',jsonb_build_object('groupId',g.id,'id',r.id,'status','reported'));
 END IF;
 RAISE EXCEPTION 'INVALID_INPUT' USING ERRCODE='22023';
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA student_groups_private FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION student_groups_private.command(jsonb) TO authenticated;
CREATE FUNCTION public.student_group_command(_input jsonb) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path='' AS $$ SELECT student_groups_private.command(_input) $$;
REVOKE ALL ON FUNCTION public.student_group_command(jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.student_group_command(jsonb) TO authenticated;
COMMIT;
