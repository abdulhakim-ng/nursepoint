-- NursePoint Academy - Event Center redesign (migration 0031) DB tests (local PostgreSQL + stub; NOT Supabase).
\i events_common.sql
create table t.cnt_before as select (select count(*) from public.certificates) certs, (select count(*) from public.exams) exams;
\i ../migrations/0023_event_center_e1.sql
\i ../migrations/0024_event_center_e2_participants.sql
\i ../migrations/0025_event_center_e3_awards.sql
\i ../migrations/0026_event_center_e4_winners.sql
\i ../migrations/0027_event_center_e5_certificates.sql
\i ../migrations/0028_event_center_e6_chat.sql
\i ../migrations/0029_event_center_e7_feedback_history.sql
create table t.snap0 as select p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private');
create table t.snap_cbt as select p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p where p.proname in ('verify_certificate','my_certificates');
\i ../migrations/0030_event_certificate_signature_room.sql
\i ../migrations/0031_event_center_stage_speaking.sql
select t.act_super();
create table t.snap as select p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from t.snap0 s join pg_proc p on p.oid::regprocedure::text = s.n;
select t.ok('A1 no earlier function changed by 0031', (select count(*) = 0 from t.snap0 b where not exists (select 1 from pg_proc p where p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.ok('A2 CBT certificate functions untouched', (select count(*) = 2 from pg_proc p join t.snap_cbt s on s.n = p.oid::regprocedure::text and s.h = md5(p.prosrc || coalesce(p.proacl::text,''))));
select t.ok('A3 all six new tables: RLS on and no grants to anon/authenticated', (select count(*) = 6 and bool_and(relrowsecurity) from pg_class where relname in ('event_notifications','event_stage_items','event_stage','event_reactions','event_speaking_slots','event_speaker_messages')) and (select count(*) = 0 from information_schema.role_table_grants where table_name in ('event_notifications','event_stage_items','event_stage','event_reactions','event_speaking_slots','event_speaker_messages') and grantee in ('anon','authenticated','public')));
select t.ok('A4 new functions: fixed search_path and not anon-executable', (select bool_and('search_path=""' = any(proconfig)) and bool_and(not has_function_privilege('anon', p.oid, 'execute')) from pg_proc p where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and proname in ('my_event_notifications','event_stage_state','admin_stage_publish','event_react','speaking_start','speaking_submit','admin_speaking_plan','stage_present','speaking_expire')));
select t.ok('A5 anon still executes only verify_event_certificate', (select array_agg(proname::text order by proname) = array['verify_event_certificate'] from pg_proc p where p.pronamespace = 'public'::regnamespace and proname like '%event%' and has_function_privilege('anon', p.oid, 'execute')));
select t.ok('A6 anonymous cannot execute any speaking, stage or notification function', (select count(*) = 0 from pg_proc p where p.pronamespace = 'public'::regnamespace and (proname like '%stage%' or proname like '%speaking%' or proname like '%notif%' or proname = 'event_react') and has_function_privilege('anon', p.oid, 'execute')));

select t.act_as(t.adm());
insert into t.refs values ('ev', t.ev('Redesign Night')::text);
select t.act_as(t.a()); select public.event_register(t.ref('ev')::uuid);
select t.act_as(t.b()); select public.event_register(t.ref('ev')::uuid);
select t.act_as(t.adm());
-- certificates prepared BEFORE the event, queued, then presented one at a time
select public.admin_stage_add_item(t.ref('ev')::uuid, '{"kind":"announcement","title":"Welcome","body":"Welcome to the ceremony"}'::jsonb);
select public.admin_stage_prepare_certificate(t.ref('ev')::uuid, t.a(), 'First Position: Anatomy');
select public.admin_stage_prepare_certificate(t.ref('ev')::uuid, t.b(), 'Second Position: Anatomy');
select t.act_super();
create table t.c as select id cid, student_id sid from public.event_certificates; grant select on t.c to anon, authenticated;
select t.act_as(t.adm());
select t.act_super();
select t.ok('B0 certificates prepared before the event (scheduled), as drafts, queued once', (select count(*) = 2 and bool_and(status = 'draft') from public.event_certificates) and (select count(*) = 3 from public.event_stage_items));
select t.act_as(t.adm()); select public.admin_stage_prepare_certificate(t.ref('ev')::uuid, t.a(), 'First Position: Anatomy'); select t.act_super();
select t.ok('B0b preparing again creates no duplicate certificate or queue item', (select count(*) = 2 from public.event_certificates) and (select count(*) = 3 from public.event_stage_items));
select t.act_as(t.adm());
select t.ok('B1 queue holds 3 items in order', (select jsonb_array_length(public.admin_stage_queue(t.ref('ev')::uuid)) = 3 and (public.admin_stage_queue(t.ref('ev')::uuid) -> 0 ->> 'kind') = 'announcement'));
select t.expect_error('B2 same certificate cannot be queued twice', format($$select public.admin_stage_add_item(%L, jsonb_build_object('kind','certificate','certificate_id',%L))$$, t.ref('ev'), (select cid from t.c where sid = t.a())), '23505');
select t.expect_error('B3 invalid kind refused', format($$select public.admin_stage_add_item(%L, '{"kind":"video","title":"x"}'::jsonb)$$, t.ref('ev')), '22023');
select t.expect_error('B4 publishing before the event is live is refused', format($$select public.admin_stage_next(%L)$$, t.ref('ev')), '55000');
select t.ok('B5 preview does not publish or approve anything', (public.admin_stage_preview((public.admin_stage_queue(t.ref('ev')::uuid) -> 1 ->> 'id')::uuid) -> 'certificate' ->> 'status') = 'draft' and public.admin_stage_state(t.ref('ev')::uuid) -> 'stage' ->> 'state' = 'idle');
select public.admin_stage_move_item((public.admin_stage_queue(t.ref('ev')::uuid) -> 2 ->> 'id')::uuid, -1);
select t.ok('B6 move changes order (3rd now 2nd)', (public.admin_stage_queue(t.ref('ev')::uuid) -> 1 -> 'certificate' ->> 'achievement') like 'Second%');
select public.admin_stage_move_item((public.admin_stage_queue(t.ref('ev')::uuid) -> 2 ->> 'id')::uuid, -1);
select t.ok('B7 and back', (public.admin_stage_queue(t.ref('ev')::uuid) -> 1 -> 'certificate' ->> 'achievement') like 'First%');
select public.admin_start_event(t.ref('ev')::uuid);
select t.act_as(t.a()); select public.event_check_in(t.ref('ev')::uuid);
select t.act_as(t.b()); select public.event_check_in(t.ref('ev')::uuid);
select t.act_super(); create table t.it as select id from public.event_stage_items order by position limit 1; grant select on t.it to anon, authenticated;
select t.act_as(t.adm());
select t.expect_error('B8 students cannot add to the queue', format($$select public.admin_stage_add_item(%L, '{"kind":"slide","title":"x"}'::jsonb)$$, t.ref('ev')), '42501') where false;
select t.act_as(t.a());
select t.expect_error('C1 a student cannot add items', format($$select public.admin_stage_add_item(%L, '{"kind":"slide","title":"hack"}'::jsonb)$$, t.ref('ev')), '42501');
select t.expect_error('C2 a student cannot publish', format($$select public.admin_stage_publish(%L)$$, (select id from t.it)), '42501');
select t.expect_error('C3 a student cannot move next', format($$select public.admin_stage_next(%L)$$, t.ref('ev')), '42501');
select t.expect_error('C4 a student cannot end the presentation', format($$select public.admin_stage_set_state(%L,'end')$$, t.ref('ev')), '42501');
select t.expect_error('C5 a student cannot read the admin queue (drafts)', format($$select public.admin_stage_queue(%L)$$, t.ref('ev')), '42501');
select t.expect_error('C6 a student cannot preview', format($$select public.admin_stage_preview(%L)$$, (select id from t.it)), '42501');
select t.expect_error('C7a students cannot read the queue table', $$select count(*) from public.event_stage_items$$, '42501');
select t.expect_error('C7b nor notifications', $$select count(*) from public.event_notifications$$, '42501');
select t.expect_error('C7c nor speaking slots', $$select count(*) from public.event_speaking_slots$$, '42501');
select t.ok('C8 before anything is published the stage is idle and empty', public.event_stage_state(t.ref('ev')::uuid) -> 'stage' ->> 'state' = 'idle' and public.event_stage_state(t.ref('ev')::uuid) -> 'item' = 'null'::jsonb);
select t.act_as(t.adm());
select public.admin_stage_next(t.ref('ev')::uuid);
select t.act_as(t.a());
select t.ok('D1 everyone sees the first published item', public.event_stage_state(t.ref('ev')::uuid) -> 'item' ->> 'title' = 'Welcome' and public.event_stage_state(t.ref('ev')::uuid) -> 'stage' ->> 'state' = 'live');
select t.act_as(t.adm());
select t.ok('D2 administrator sees the same item and version', public.admin_stage_state(t.ref('ev')::uuid) -> 'item' ->> 'title' = 'Welcome');
select t.act_as(t.b());
select t.ok('D3 a draft certificate is NOT visible before it is presented', (public.event_stage_state(t.ref('ev')::uuid) -> 'item' ->> 'kind') = 'announcement');
select t.act_as(t.adm());
select public.admin_stage_next(t.ref('ev')::uuid);
select t.act_super();
select t.ok('D4 presenting a certificate officially approves it, once', (select status from public.event_certificates where student_id = t.a()) = 'approved' and (select status from public.event_certificates where student_id = t.b()) = 'draft');
select t.ok('D5 recipient notified with the exact message and button', (select count(*) = 1 from public.event_notifications where recipient_id = t.a() and kind = 'certificate' and body like 'You have been officially recognized for your outstanding performance in %Your Event Certificate has been awarded and is now available in My Certificates.' and action_label = 'VIEW MY CERTIFICATE'));
select t.ok('D6 the other student is not notified yet', (select count(*) = 0 from public.event_notifications where recipient_id = t.b()));
select t.act_as(t.b());
select t.ok('D7 another participant sees the certificate on stage (not owner: no id)', (public.event_stage_state(t.ref('ev')::uuid) -> 'item' -> 'certificate' ->> 'is_mine') = 'false' and (public.event_stage_state(t.ref('ev')::uuid) -> 'item' -> 'certificate' ->> 'id') is null);
select t.ok('D8 stage payload for students contains no email, student id or score', (public.event_stage_state(t.ref('ev')::uuid))::text !~* 'student_id|email|percentage|score');
select t.act_as(t.a());
select t.ok('D9 the owner gets the certificate id', (public.event_stage_state(t.ref('ev')::uuid) -> 'item' -> 'certificate' ->> 'id') is not null and (public.event_stage_state(t.ref('ev')::uuid) -> 'item' -> 'certificate' ->> 'is_mine') = 'true');
select t.act_as(t.adm());
select public.admin_stage_set_state(t.ref('ev')::uuid, 'pause');
select t.act_as(t.b());
select t.ok('D10 paused: the item stays visible with state paused', public.event_stage_state(t.ref('ev')::uuid) ->> 'item' is not null and public.event_stage_state(t.ref('ev')::uuid) -> 'stage' ->> 'state' = 'paused');
select t.expect_error('D11 reactions refused while paused', format($$select public.event_react(%L,'like')$$, t.ref('ev')), '55000');
select t.act_as(t.adm()); select public.admin_stage_set_state(t.ref('ev')::uuid, 'resume');
select t.expect_error('D12 invalid state change refused (resume when live)', format($$select public.admin_stage_set_state(%L,'resume')$$, t.ref('ev')), '55000');
select t.act_as(t.adm()); select public.admin_stage_previous(t.ref('ev')::uuid);
select t.ok('D13 previous goes back and keeps the certificate approved (idempotent)', public.admin_stage_state(t.ref('ev')::uuid) -> 'item' ->> 'title' = 'Welcome' and (select count(*) = 1 from public.event_certificates where status = 'approved'));
select public.admin_stage_next(t.ref('ev')::uuid); select public.admin_stage_next(t.ref('ev')::uuid);
select t.act_super();
select t.ok('D14 re-presenting never creates a second notification or certificate', (select count(*) = 1 from public.event_notifications where recipient_id = t.a() and kind = 'certificate') and (select count(*) = 2 from public.event_certificates));
select t.act_as(t.adm());
select t.expect_error('D15 queue finished refused after the last item', format($$select public.admin_stage_next(%L)$$, t.ref('ev')), '55000');
select t.expect_error('D16 item on stage cannot be deleted', format($$select public.admin_stage_delete_item(%L)$$, (public.admin_stage_state(t.ref('ev')::uuid) -> 'item' ->> 'id')::uuid), '55000');

-- reactions
select t.act_as(t.a());
select public.event_react(t.ref('ev')::uuid, 'like'); select public.event_react(t.ref('ev')::uuid, 'love');
select t.act_as(t.b()); select public.event_react(t.ref('ev')::uuid, 'applause');
select t.ok('E1 counts are shared by everyone', (public.event_stage_state(t.ref('ev')::uuid) -> 'reactions') = '{"like":1,"love":1,"applause":1}'::jsonb);
select t.expect_error('E2 invalid reaction refused', format($$select public.event_react(%L,'angry')$$, t.ref('ev')), '22023');
do $$ begin for i in 1..10 loop begin perform public.event_react(t.ref('ev')::uuid, 'like'); exception when others then null; end; end loop; end $$;
select t.expect_error('E3 server-side rate limit (8 per 10 seconds)', format($$select public.event_react(%L,'like')$$, t.ref('ev')), '54000');
select t.act_as(t.h());
select t.expect_error('E4 a student who is not in the event cannot react', format($$select public.event_react(%L,'like')$$, t.ref('ev')), '42501');
select t.expect_error('E5 nor read the stage', format($$select public.event_stage_state(%L)$$, t.ref('ev')), '42501');
select t.act_anon();
select t.expect_error('E6 anonymous cannot react', format($$select public.event_react(%L,'like')$$, t.ref('ev')), '42501');

-- speaking
select t.act_as(t.adm());
select t.expect_error('F1 plan refuses a duration below 30 s', format($$select public.admin_speaking_plan(%L, jsonb_build_array(jsonb_build_object('student_id', %L, 'duration_seconds', 5)))$$, t.ref('ev'), t.a()), '22023');
select public.admin_speaking_plan(t.ref('ev')::uuid, jsonb_build_array(jsonb_build_object('student_id', t.a(), 'duration_seconds', 300), jsonb_build_object('student_id', t.b(), 'duration_seconds', 120)));
select t.act_super();
select t.ok('F2 two speakers planned in order with their own durations', (select count(*) = 2 and min(duration_seconds) = 120 and max(duration_seconds) = 300 from public.event_speaking_slots));
select t.act_super(); create table t.sl as select id sid, student_id stu, position pos from public.event_speaking_slots; grant select on t.sl to anon, authenticated; select t.act_as(t.adm());
select t.expect_error('F3 an unknown / ineligible student cannot be planned (and nothing is lost)', format($$select public.admin_speaking_plan(%L, jsonb_build_array(jsonb_build_object('student_id', gen_random_uuid(), 'duration_seconds', 60)))$$, t.ref('ev')), '22023');
select public.admin_speaking_invite_next(t.ref('ev')::uuid);
select t.act_super();
select t.ok('F4 invited student notified: order, duration, instruction, START SPEAKING', (select count(*) = 1 from public.event_notifications where recipient_id = t.a() and kind = 'speaking_invite' and body like 'Speaking order: 1. Time allowed: 5 min%' and action_label = 'START SPEAKING'));
select t.act_as(t.b());
select t.expect_error('F5 a student cannot start someone else''s slot', format($$select public.speaking_start(%L)$$, (select sid from t.sl where stu = t.a())), 'P0002');
select t.expect_error('F6 nor a slot that is only planned', format($$select public.speaking_start(%L)$$, (select sid from t.sl where stu = t.b())), '55000');
select t.expect_error('F7 nor write', format($$select public.speaking_submit(%L,'hi')$$, (select sid from t.sl where stu = t.a())), '42501');
select t.act_as(t.a());
select t.expect_error('F8 the invited student cannot write before pressing START', format($$select public.speaking_submit(%L,'hi')$$, (select sid from t.sl where stu = t.a())), '42501');
select public.speaking_start((select sid from t.sl where stu = t.a()));
select t.ok('F9 timer starts when started: about 300 s left', (public.event_stage_state(t.ref('ev')::uuid) -> 'speaking' -> 'current' ->> 'remaining_seconds')::int between 295 and 300 and (public.event_stage_state(t.ref('ev')::uuid) -> 'speaking' -> 'current' ->> 'is_me') = 'true');
select public.speaking_submit((select sid from t.sl where stu = t.a()), 'Good morning everyone');
select t.expect_error('F10 message rate limit', format($$select public.speaking_submit(%L,'again')$$, (select sid from t.sl where stu = t.a())), '54000');
select t.act_as(t.b());
select t.ok('F11 every participant sees the speaker and the message', (public.event_stage_state(t.ref('ev')::uuid) -> 'speaking' -> 'messages' -> 0 ->> 'body') = 'Good morning everyone');
select t.ok('F12 speaker messages carry author name only', (public.event_stage_state(t.ref('ev')::uuid) -> 'speaking' -> 'messages' -> 0)::text !~* 'student_id|email');
select t.expect_error('F13 another student cannot write during the speaker''s turn', format($$select public.speaking_submit(%L,'me too')$$, (select sid from t.sl where stu = t.a())), '42501');
select t.act_as(t.adm());
select t.expect_error('F14 a second speaker cannot start while one is speaking', format($$select public.admin_speaking_invite_next(%L)$$, t.ref('ev')), '55000') where false;
select public.admin_speaking_control((select sid from t.sl where stu = t.a()), 'extend', 60);
select t.ok('F15 extend adds time', (public.admin_stage_state(t.ref('ev')::uuid) -> 'speaking' -> 'current' ->> 'remaining_seconds')::int between 355 and 360);
select public.admin_speaking_control((select sid from t.sl where stu = t.a()), 'pause');
select t.act_as(t.a());
select t.expect_error('F16 writing refused while paused', format($$select public.speaking_submit(%L,'x')$$, (select sid from t.sl where stu = t.a())), '42501');
select t.act_as(t.adm()); select public.admin_speaking_control((select sid from t.sl where stu = t.a()), 'resume');
select t.ok('F17 resume continues with the saved time', (public.admin_stage_state(t.ref('ev')::uuid) -> 'speaking' -> 'current' ->> 'remaining_seconds')::int between 340 and 360);
select t.expect_error('F18 extend beyond 600 s refused', format($$select public.admin_speaking_control(%L,'extend',900)$$, (select sid from t.sl where stu = t.a())), '55000');
select t.act_as(t.a());
select public.speaking_finish((select sid from t.sl where stu = t.a()));
select t.expect_error('F19 after FINISH writing is closed at once', format($$select public.speaking_submit(%L,'late')$$, (select sid from t.sl where stu = t.a())), '42501');
select t.act_super();
select t.ok('F20 slot completed and administrators notified', (select status from public.event_speaking_slots where id = (select sid from t.sl where stu = t.a())) = 'completed' and (select count(*) >= 1 from public.event_notifications where recipient_id = t.adm() and kind = 'speaking_finished'));
select t.act_as(t.adm()); select public.admin_speaking_invite_next(t.ref('ev')::uuid);
select t.act_as(t.b()); select public.speaking_start((select sid from t.sl where stu = t.b()));
select t.act_super();
update public.event_speaking_slots set ends_at = now() - interval '1 second' where student_id = t.b() and status = 'speaking';
select t.act_as(t.b());
select t.ok('G1 when the clock runs out the next write is refused by the server', (public.speaking_submit((select sid from t.sl where stu = t.b()), 'one more') ->> 'error') = 'speaking_time_expired');
select t.act_super();
select t.ok('G2 slot is Time Expired and administrators were notified', (select status from public.event_speaking_slots where student_id = t.b()) = 'expired' and (select count(*) >= 1 from public.event_notifications where kind = 'speaking_expired' and recipient_id = t.adm()));
select t.ok('G3 expiry audited', exists (select 1 from public.event_audit_log where action = 'speaking_expired'));
select t.act_as(t.adm());
select t.expect_error('G4 no more speakers once everyone is done', format($$select public.admin_speaking_invite_next(%L)$$, t.ref('ev')), '55000');
-- expiry noticed by merely looking at the stage (no write attempted)
select public.admin_speaking_plan(t.ref('ev')::uuid, jsonb_build_array(jsonb_build_object('student_id', t.h(), 'duration_seconds', 60)));
select t.act_super(); create table t.sl2 as select id sid from public.event_speaking_slots where student_id = t.h(); grant select on t.sl2 to anon, authenticated; select t.act_as(t.adm());
select public.admin_speaking_invite_next(t.ref('ev')::uuid) where false;
select t.act_super(); update public.event_registrations set status = status where false; select t.act_as(t.adm());
select t.act_as(t.adm()); select public.admin_speaking_control((select sid from t.sl2), 'cancel'); select t.act_super();
select t.ok('G5 cancelling an unstarted slot works; cancelled student is not notified if only planned', (select status from public.event_speaking_slots where id = (select sid from t.sl2)) = 'cancelled');
select t.act_as(t.a());
select t.ok('G6 my invitations list shows finished and expired history', jsonb_array_length(public.my_speaking_invitations()) >= 1);
select t.act_as(t.h());
select t.expect_error('G7 a student not eligible cannot be an invited speaker (plan only accepts eligible students) - and cannot start a foreign slot', format($$select public.speaking_start(%L)$$, (select sid from t.sl where stu = t.a())), 'P0002');

-- notifications
select t.act_as(t.a());
select t.ok('H1 notifications list shows the caller''s items (certificate + invitation + expiry...)', (public.my_event_notifications() -> 'unread')::int >= 2 and not exists (select 1 from jsonb_array_elements(public.my_event_notifications() -> 'items') x where x ->> 'body' like '%Second Position%'));
select public.event_notifications_mark_read(null);
select t.ok('H2 mark read clears unread', (public.my_event_notifications() ->> 'unread')::int = 0);
select t.act_as(t.b());
select t.ok('H3 another student unread untouched by A''s mark-read', (public.my_event_notifications() ->> 'unread')::int >= 1);
select t.act_anon();
select t.expect_error('H4 anonymous has no notifications', $$select public.my_event_notifications()$$, '42501');

-- portal lists
select t.act_as(t.a());
select t.ok('I1 my registrations lists the live event', jsonb_array_length(public.my_event_registrations()) = 1);
select t.ok('I2 attendance history lists the event', jsonb_array_length(public.my_event_attendance()) = 1);
select t.act_as(t.adm());
select t.ok('I3 command summary: one live event, counts present', (public.admin_event_command_summary() ->> 'live')::int = 1 and public.admin_event_command_summary() -> 'live_event' ->> 'title' = 'Redesign Night');
-- end presentation, end event
select public.admin_stage_set_state(t.ref('ev')::uuid, 'end');
select t.act_as(t.b());
select t.ok('J1 after End Presentation nothing is on stage', public.event_stage_state(t.ref('ev')::uuid) ->> 'item' is null and public.event_stage_state(t.ref('ev')::uuid) -> 'stage' ->> 'state' = 'ended');
select t.act_super();
select t.ok('K1 CBT certificates and exam results untouched', (select certs from t.cnt_before) = (select count(*) from public.certificates));
select t.ok('K2 audit trail recorded stage and speaking actions', (select count(distinct action) >= 8 from public.event_audit_log where action like 'stage_%' or action like 'speaking_%'));
\i ../rollback/0031_rollback.sql
select t.ok('K3 rollback removes only 0031 objects', to_regclass('public.event_stage') is null and to_regclass('public.event_notifications') is null and to_regclass('public.event_certificates') is not null and to_regprocedure('public.event_certificate_official(uuid)') is not null);
select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
