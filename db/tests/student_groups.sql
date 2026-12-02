\set ON_ERROR_STOP on
BEGIN;
-- Synthetic fixture only. Run on isolated fully migrated PostgreSQL; never hosted production.
INSERT INTO auth.users(id,email,email_confirmed_at,is_anonymous) VALUES
 ('da100000-0000-4000-8000-000000000001','group-owner@example.invalid',now(),false),
 ('da100000-0000-4000-8000-000000000002','group-member@example.invalid',now(),false),
 ('da100000-0000-4000-8000-000000000003','group-bystander@example.invalid',now(),false),
 ('da100000-0000-4000-8000-000000000004','group-foreign@example.invalid',now(),false),
 ('da100000-0000-4000-8000-000000000005','group-staff@example.invalid',now(),false),
 ('da100000-0000-4000-8000-000000000006','group-unverified@example.invalid',now(),false);
INSERT INTO auth.sessions(id,user_id) SELECT id,id FROM auth.users WHERE id::text LIKE 'da100000-%';
INSERT INTO public.institutions(id,slug,name) VALUES('da200000-0000-4000-8000-000000000001','group-fixture-one','Synthetic campus one'),('da200000-0000-4000-8000-000000000002','group-fixture-two','Synthetic campus two');
INSERT INTO public.student_profiles(user_id,institution_id,display_name,verified_at) VALUES
 ('da100000-0000-4000-8000-000000000001','da200000-0000-4000-8000-000000000001','Owner',now()),
 ('da100000-0000-4000-8000-000000000002','da200000-0000-4000-8000-000000000001','Member',now()),
 ('da100000-0000-4000-8000-000000000003','da200000-0000-4000-8000-000000000001','Bystander',now()),
 ('da100000-0000-4000-8000-000000000004','da200000-0000-4000-8000-000000000002','Foreign',now()),
 ('da100000-0000-4000-8000-000000000006','da200000-0000-4000-8000-000000000001','Unverified',NULL);
INSERT INTO public.creator_public_profiles(user_id,handle,display_name) VALUES
 ('da100000-0000-4000-8000-000000000001','group_owner_fixture','Owner'),('da100000-0000-4000-8000-000000000002','group_member_fixture','Member'),
 ('da100000-0000-4000-8000-000000000003','group_other_fixture','Bystander'),('da100000-0000-4000-8000-000000000004','group_foreign_fixture','Foreign'),('da100000-0000-4000-8000-000000000006','group_pending_fixture','Unverified');
INSERT INTO public.platform_staff(user_id,role,active) VALUES('da100000-0000-4000-8000-000000000005','admin',true),('da100000-0000-4000-8000-000000000001','admin',true);
CREATE FUNCTION pg_temp.group_actor(_id uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM set_config('request.jwt.claim.sub',_id::text,true);PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',_id,'role','authenticated','session_id',_id)::text,true);
END $$;
CREATE FUNCTION pg_temp.group_denied(_input jsonb,_code text DEFAULT '42501') RETURNS void LANGUAGE plpgsql AS $$ BEGIN
 PERFORM public.student_group_command(_input);RAISE EXCEPTION 'Unexpected success: %',_input->>'action';
EXCEPTION WHEN OTHERS THEN IF SQLSTATE<>_code THEN RAISE;END IF;END $$;
CREATE FUNCTION pg_temp.group_cmd(_action text,_private boolean DEFAULT true) RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('action',_action,'groupId',current_setting(CASE WHEN _private THEN 'test.group_private' ELSE 'test.group_public' END))
$$;
CREATE FUNCTION pg_temp.group_create(_visibility text,_key text) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_build_object('action','create','title','Synthetic student group','description','Synthetic fixture only','visibility',_visibility,'creationKey',_key) $$;
DO $$ BEGIN
 IF has_function_privilege('anon','public.student_group_command(jsonb)','EXECUTE') OR has_table_privilege('authenticated','student_groups_private.groups','SELECT') OR has_table_privilege('authenticated','student_groups_private.posts','SELECT') OR has_table_privilege('authenticated','student_groups_private.memberships','INSERT') OR has_table_privilege('service_role','student_groups_private.reports','SELECT') OR has_function_privilege('authenticated','student_groups_private.member(uuid,uuid)','EXECUTE') THEN RAISE EXCEPTION 'Unsafe group grants';END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000001');
SELECT pg_temp.group_denied(pg_temp.group_create('private','group-fixture-private-1'));
RESET ROLE;
UPDATE student_groups_private.activation SET enabled=true WHERE singleton;
SET LOCAL ROLE authenticated;
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000005');
SELECT pg_temp.group_denied('{"action":"reports"}');
RESET ROLE;
INSERT INTO public.governance_staff_role_grants(user_id,role) VALUES
 ('da100000-0000-4000-8000-000000000001','content_moderator'),
 ('da100000-0000-4000-8000-000000000005','content_moderator');
SET LOCAL ROLE authenticated;
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000006');
SELECT pg_temp.group_denied(pg_temp.group_create('private','group-fixture-pending-1'));
SELECT pg_temp.group_denied('{"action":"discover"}');
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000001');
DO $$ DECLARE a jsonb;b jsonb; BEGIN
 a:=public.student_group_command(pg_temp.group_create('private','group-fixture-private-1'))->'data';b:=public.student_group_command(pg_temp.group_create('private','group-fixture-private-1'))->'data';
 IF a->>'id' IS NULL OR a->>'membership'<>'active' OR a IS DISTINCT FROM b THEN RAISE EXCEPTION 'Group creation replay invalid';END IF;
 PERFORM set_config('test.group_private',a->>'id',true);
 a:=public.student_group_command(pg_temp.group_create('public','group-fixture-public-1'))->'data';PERFORM set_config('test.group_public',a->>'id',true);
END $$;
SELECT pg_temp.group_denied(pg_temp.group_create('public','group-fixture-private-1'),'23505');
SELECT pg_temp.group_denied(pg_temp.group_cmd('invite')||'{"handle":"group_foreign_fixture"}');
SELECT pg_temp.group_denied(pg_temp.group_cmd('invite')||'{"handle":"group_pending_fixture"}');
SELECT pg_temp.group_denied(pg_temp.group_cmd('invite')||'{"handle":["group_member_fixture"]}','22023');
DO $$ DECLARE a jsonb;b jsonb; BEGIN
 a:=public.student_group_command(pg_temp.group_cmd('post')||'{"body":"Owner original discussion","creationKey":"group-fixture-root-post-1"}')->'data';b:=public.student_group_command(pg_temp.group_cmd('post')||'{"body":"Owner original discussion","creationKey":"group-fixture-root-post-1"}')->'data';IF a IS DISTINCT FROM b THEN RAISE EXCEPTION 'Post replay duplicated';END IF;PERFORM set_config('test.group_root',a->>'id',true);
END $$;
SELECT pg_temp.group_denied(pg_temp.group_cmd('post',false)||'{"body":"Owner original discussion","creationKey":"group-fixture-root-post-1"}','23505');
SELECT public.student_group_command(pg_temp.group_cmd('invite')||'{"handle":"group_member_fixture"}');
SELECT public.student_group_command(pg_temp.group_cmd('invite')||'{"handle":"group_member_fixture"}');
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000003');
DO $$ BEGIN
 IF jsonb_array_length(public.student_group_command('{"action":"discover"}')->'data')<>1 OR jsonb_array_length(public.student_group_command('{"action":"invitations"}')->'data')<>0 THEN RAISE EXCEPTION 'Private group discovery leaked';END IF;
END $$;
SELECT pg_temp.group_denied(pg_temp.group_cmd('posts'));
SELECT pg_temp.group_denied(pg_temp.group_cmd('join'));
SELECT pg_temp.group_denied(pg_temp.group_cmd('members'));
SELECT pg_temp.group_denied(pg_temp.group_cmd('accept')||'{"invitationId":"da300000-0000-4000-8000-000000000001"}');
SELECT public.student_group_command(pg_temp.group_cmd('join',false));
SELECT public.student_group_command(pg_temp.group_cmd('leave',false));
SELECT public.student_group_command(pg_temp.group_cmd('join',false));
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000004');
DO $$ BEGIN IF jsonb_array_length(public.student_group_command('{"action":"discover"}')->'data')<>0 THEN RAISE EXCEPTION 'Foreign campus discovered group';END IF;END $$;
SELECT pg_temp.group_denied(pg_temp.group_cmd('join',false));
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000002');
DO $$ DECLARE a jsonb; BEGIN
 a:=public.student_group_command('{"action":"invitations"}')->'data';IF jsonb_array_length(a)<>1 OR a->0->>'membership'<>'invited' THEN RAISE EXCEPTION 'Invitation not scoped to recipient';END IF;
 PERFORM set_config('test.group_invite',a->0->>'invitationId',true);
END $$;
SELECT pg_temp.group_denied(pg_temp.group_cmd('posts'));
SELECT pg_temp.group_denied(pg_temp.group_cmd('join'));
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000003');
SELECT pg_temp.group_denied(pg_temp.group_cmd('accept')||jsonb_build_object('invitationId',current_setting('test.group_invite')));
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000002');
SELECT public.student_group_command(pg_temp.group_cmd('accept')||jsonb_build_object('invitationId',current_setting('test.group_invite')));
SELECT pg_temp.group_denied(pg_temp.group_cmd('accept')||jsonb_build_object('invitationId',current_setting('test.group_invite')));
SELECT pg_temp.group_denied(pg_temp.group_cmd('members'));
SELECT pg_temp.group_denied(pg_temp.group_cmd('invite')||'{"handle":"group_other_fixture"}');
SELECT pg_temp.group_denied(pg_temp.group_cmd('remove')||'{"memberId":"da100000-0000-4000-8000-000000000001"}');
SELECT pg_temp.group_denied(pg_temp.group_cmd('close'));
DO $$ DECLARE a jsonb; BEGIN
 IF jsonb_array_length(public.student_group_command(pg_temp.group_cmd('posts'))->'data')<>1 THEN RAISE EXCEPTION 'Accepted member missing posts';END IF;
 a:=public.student_group_command(pg_temp.group_cmd('post')||jsonb_build_object('body','Synthetic member reply','creationKey','group-fixture-reply-post-1','parentId',current_setting('test.group_root')))->'data';PERFORM set_config('test.group_reply',a->>'id',true);
END $$;
SELECT public.student_group_command(pg_temp.group_cmd('join',false));
SELECT pg_temp.group_denied(pg_temp.group_cmd('post',false)||jsonb_build_object('body','Foreign group reply','creationKey','group-fixture-other-reply-1','parentId',current_setting('test.group_root')));
SELECT pg_temp.group_denied(pg_temp.group_cmd('hide')||jsonb_build_object('postId',current_setting('test.group_root')));
DO $$ DECLARE a jsonb;b jsonb; BEGIN
 a:=public.student_group_command(pg_temp.group_cmd('report')||jsonb_build_object('postId',current_setting('test.group_root'),'reason','Synthetic member report'))->'data';b:=public.student_group_command(pg_temp.group_cmd('report')||jsonb_build_object('postId',current_setting('test.group_root'),'reason','Synthetic member report'))->'data';IF a IS DISTINCT FROM b THEN RAISE EXCEPTION 'Report replay duplicated';END IF;PERFORM set_config('test.group_report',a->>'id',true);
END $$;
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000001');
DO $$ BEGIN IF jsonb_array_length(public.student_group_command('{"action":"reports"}')->'data')<>0 THEN RAISE EXCEPTION 'Owner saw conflicted report';END IF;END $$;
SELECT pg_temp.group_denied(jsonb_build_object('action','reviewReport','reportId',current_setting('test.group_report'),'decision','hide','reason','Conflicted review'));
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000005');
DO $$ BEGIN
 IF jsonb_array_length(public.student_group_command('{"action":"reports"}')->'data')<>1 THEN RAISE EXCEPTION 'Independent report missing';END IF;
 IF public.student_group_command(jsonb_build_object('action','reviewReport','reportId',current_setting('test.group_report'),'decision','hide','reason','Independent review'))->'data'->>'status'<>'hidden' THEN RAISE EXCEPTION 'Report not hidden';END IF;
END $$;
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000002');
DO $$ BEGIN IF jsonb_array_length(public.student_group_command(pg_temp.group_cmd('posts'))->'data')<>0 THEN RAISE EXCEPTION 'Hidden root/reply leaked';END IF;END $$;
SELECT pg_temp.group_denied(pg_temp.group_cmd('post')||jsonb_build_object('body','Reply to hidden root','creationKey','group-fixture-hidden-reply','parentId',current_setting('test.group_root')));
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000001');
DO $$ BEGIN IF jsonb_array_length(public.student_group_command(pg_temp.group_cmd('members'))->'data')<>1 THEN RAISE EXCEPTION 'Owner roster missing';END IF;END $$;
SELECT public.student_group_command(pg_temp.group_cmd('remove')||'{"memberId":"da100000-0000-4000-8000-000000000002"}');
SELECT public.student_group_command(pg_temp.group_cmd('remove')||'{"memberId":"da100000-0000-4000-8000-000000000002"}');
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000002');
SELECT pg_temp.group_denied(pg_temp.group_cmd('posts'));
SELECT pg_temp.group_denied(pg_temp.group_cmd('post')||'{"body":"Removed member post","creationKey":"group-fixture-removed-post"}');
SELECT pg_temp.group_denied(pg_temp.group_cmd('accept')||jsonb_build_object('invitationId',current_setting('test.group_invite')));
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000001');
SELECT public.student_group_command(pg_temp.group_cmd('invite')||'{"handle":"group_member_fixture"}');
RESET ROLE;
UPDATE student_groups_private.memberships SET invite_until=now()-interval '1 second' WHERE group_id=current_setting('test.group_private')::uuid AND user_id='da100000-0000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000002');
DO $$ BEGIN IF jsonb_array_length(public.student_group_command('{"action":"invitations"}')->'data')<>0 THEN RAISE EXCEPTION 'Expired invite exposed';END IF;END $$;
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000001');
SELECT public.student_group_command(pg_temp.group_cmd('invite')||'{"handle":"group_member_fixture"}');
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000002');
DO $$ DECLARE a jsonb; BEGIN a:=public.student_group_command('{"action":"invitations"}')->'data';IF jsonb_array_length(a)<>1 OR a->0->>'invitationId'=current_setting('test.group_invite') THEN RAISE EXCEPTION 'Reinvite did not rotate';END IF;PERFORM public.student_group_command(pg_temp.group_cmd('accept')||jsonb_build_object('invitationId',a->0->>'invitationId'));END $$;
RESET ROLE;
INSERT INTO public.social_contact_blocks(blocker_id,blocked_id) VALUES('da100000-0000-4000-8000-000000000001','da100000-0000-4000-8000-000000000002');
SET LOCAL ROLE authenticated;
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000002');
SELECT pg_temp.group_denied(pg_temp.group_cmd('posts'));
SELECT public.student_group_command(pg_temp.group_cmd('leave'));
RESET ROLE;
DELETE FROM public.social_contact_blocks WHERE blocker_id='da100000-0000-4000-8000-000000000001' AND blocked_id='da100000-0000-4000-8000-000000000002';
SET LOCAL ROLE authenticated;
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000001');
SELECT public.student_group_command(pg_temp.group_cmd('close',false));
SELECT pg_temp.group_actor('da100000-0000-4000-8000-000000000003');
SELECT pg_temp.group_denied(pg_temp.group_cmd('posts',false));
RESET ROLE;
DELETE FROM auth.sessions WHERE id='da100000-0000-4000-8000-000000000003';
SET LOCAL ROLE authenticated;
SELECT pg_temp.group_denied('{"action":"discover"}');
RESET ROLE;
DO $$ BEGIN IF (SELECT count(*) FROM public.audit_events WHERE actor_id='da100000-0000-4000-8000-000000000001' AND action='student_group.member.removed')<>1 THEN RAISE EXCEPTION 'Membership removal audit duplicated';END IF;END $$;
ROLLBACK;
\echo 'PASS: student group eligibility, invitation isolation, membership, replies, moderation, report replay, blocks, closure and session boundary'
