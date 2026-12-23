-- NursePoint Academy - Results Release Control and e-mail notification DB tests (local PostgreSQL + stub; NOT Supabase). Migration 0021.
\set ON_ERROR_STOP on
create schema t;
grant usage on schema t to anon, authenticated;
create table t.results (n serial, name text, passed boolean, detail text);
create function t.ok(p_name text, p_cond boolean, p_detail text default '') returns void
  language plpgsql security definer as $$ begin insert into t.results(name, passed, detail) values (p_name, coalesce(p_cond,false), p_detail); end $$;
create function t.act_as(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, false);
  reset role; set role authenticated;
end $$;
create function t.act_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '', false);
  reset role; set role anon;
end $$;
create function t.act_super() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims', '', false); reset role; end $$;
create function t.expect_error(p_name text, p_sql text, p_state text default null) returns void language plpgsql as $$
declare v_state text;
begin
  begin
    execute p_sql;
    perform t.ok(p_name, false, 'expected an error but none was raised');
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate;
    perform t.ok(p_name, p_state is null or v_state = p_state, 'sqlstate ' || v_state);
  end;
end $$;
create function t.affected(p_sql text) returns bigint language plpgsql as $$
declare n bigint; begin execute p_sql; get diagnostics n = row_count; return n; end $$;

create function t.scalar(p_sql text) returns boolean language plpgsql as $$
declare v boolean; begin execute p_sql into v; return v; end $$;


grant usage on schema t to service_role;
create table t.refs (k text primary key, v text);
grant all on t.refs to service_role, authenticated;
create function t.act_service() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims', '', false); reset role; set role service_role; end $$;
create function t.ref(p text) returns text language sql security definer as $$ select v from t.refs where k = p $$;
grant execute on function t.ref(text) to service_role, authenticated;
\i ../migrations/0001_departments.sql
\i ../migrations/0002_profiles_admins.sql
\i ../migrations/0003_functions_triggers.sql
\i ../migrations/0004_rls_policies.sql
\i ../migrations/0005_admin_rpc_bootstrap.sql
\i ../migrations/0006_courses_tables.sql
\i ../migrations/0007_courses_rls_functions.sql
\i ../migrations/0008_course_cover_storage.sql
\i ../migrations/0009_books_tables.sql
\i ../migrations/0010_books_rls_functions.sql
\i ../migrations/0011_book_storage.sql
\i ../migrations/0012_payments.sql

select t.act_super();
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
 ('a0000000-0000-0000-0000-00000000000a','a@test.local', now(), '{"full_name":"Student Alpha","phone":"08011112222","institution":"Test College","department":"general-nursing","level_of_study":"year-1"}'),
 ('b0000000-0000-0000-0000-00000000000b','b@test.local', now(), '{"full_name":"Student Bravo","phone":"08033334444","institution":"Other College","department":"midwifery","level_of_study":"year-2"}'),
 ('c0000000-0000-0000-0000-00000000000c','c@test.local', now(), '{"full_name":"Student Charlie","phone":"08055556666","institution":"Third College","department":"community-nursing","level_of_study":"year-3"}'),
 ('f0000000-0000-0000-0000-00000000000f','f@test.local', now(), '{"full_name":"Student Frozen","phone":"08077778888","institution":"Third College","department":"general-nursing","level_of_study":"year-3"}'),
 ('91000000-0000-0000-0000-000000000091','g@test.local', now(), '{"full_name":"Student Gamma","phone":"08099990001","institution":"Test College","department":"general-nursing","level_of_study":"year-1"}'),
 ('92000000-0000-0000-0000-000000000092','h@test.local', now(), '{"full_name":"Student Hotel","phone":"08099990002","institution":"Test College","department":"general-nursing","level_of_study":"year-1"}'),
 ('93000000-0000-0000-0000-000000000093','i@test.local', now(), '{"full_name":"Student India","phone":"08099990003","institution":"Test College","department":"general-nursing","level_of_study":"year-1"}'),
 ('d0000000-0000-0000-0000-0000000000ad','admin@test.local', now(), '{}');
insert into public.admins (id, full_name, email) values ('d0000000-0000-0000-0000-0000000000ad','Admin One','admin@test.local');
update public.profiles set account_status = 'deactivated' where email = 'f@test.local';
\i ../migrations/0013_programmes.sql
\i ../migrations/0014_notes_guides.sql
\i ../migrations/0015_cbt_practice.sql
\i ../migrations/0016_exams.sql
\i ../migrations/0017_exam_results.sql
\i ../migrations/0019_certificates.sql
\i ../migrations/0020_hall_of_fame.sql
\i ../migrations/0021_results_release_control.sql

create function t.a()   returns uuid language sql immutable as $$ select 'a0000000-0000-0000-0000-00000000000a'::uuid $$;
create function t.b()   returns uuid language sql immutable as $$ select 'b0000000-0000-0000-0000-00000000000b'::uuid $$;
create function t.c()   returns uuid language sql immutable as $$ select 'c0000000-0000-0000-0000-00000000000c'::uuid $$;
create function t.f()   returns uuid language sql immutable as $$ select 'f0000000-0000-0000-0000-00000000000f'::uuid $$;
create function t.g()   returns uuid language sql immutable as $$ select '91000000-0000-0000-0000-000000000091'::uuid $$;
create function t.h()   returns uuid language sql immutable as $$ select '92000000-0000-0000-0000-000000000092'::uuid $$;
create function t.i()   returns uuid language sql immutable as $$ select '93000000-0000-0000-0000-000000000093'::uuid $$;
create function t.adm() returns uuid language sql immutable as $$ select 'd0000000-0000-0000-0000-0000000000ad'::uuid $$;

-- ===== fixtures (inserted directly as the database owner; the code under test is the Stage 3 functions) =====
select t.act_super();
update public.profiles set programme_id = (select id from public.programmes where slug='nd-nursing'), department_id = (select department_id from public.programmes where slug='nd-nursing')
 where email in ('a@test.local','b@test.local','g@test.local','h@test.local','i@test.local','f@test.local');
update public.profiles set level_id = (select id from public.academic_levels where programme_id=(select id from public.programmes where slug='nd-nursing') order by sort_order limit 1)
 where email in ('a@test.local','b@test.local','g@test.local');
select t.ok('setup: students placed in programme', (select count(*) = 6 from public.profiles where programme_id is not null));

create function t.chk(p_exam uuid, p_student uuid) returns text language sql security definer as $$ select private.certificate_check(p_exam, p_student) $$;
-- helper: an exam in the past (closed, results released unless told otherwise)
create function t.mkexam(p_title text, p_release interval, p_extra jsonb default '{}') returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into public.exams (title, start_at, end_at, late_window_enabled, release_at, status, pass_mark, total_marks, results_hold)
  values (p_title, now() - interval '3 days', now() - interval '2 days', false, now() + p_release, 'published', 50, 100, coalesce((p_extra->>'hold')::boolean, false)) returning id into v;
  return v;
end $$;
-- helper: a closed attempt + result row for a student
create function t.mkres(p_exam uuid, p_student uuid, p_pct numeric, p_attempt boolean default true) returns void language plpgsql as $$
declare v uuid;
begin
  if p_attempt then
    insert into public.exam_attempts (exam_id, student_id, attempt_no, window_used, started_at, deadline, submitted_at, status, total, correct, score, percentage, passed)
    values (p_exam, p_student, 1, 'main', now() - interval '2 days 2 hours', now() - interval '2 days 1 hour', now() - interval '2 days 90 minutes', 'submitted', 10, (p_pct/10)::int, p_pct, p_pct, p_pct >= 50) returning id into v;
  end if;
  insert into public.exam_results (exam_id, student_id, attempt_id, attempts_count, total, correct, score, percentage, passed)
  values (p_exam, p_student, v, 1, 10, (p_pct/10)::int, p_pct, p_pct, p_pct >= 50);
end $$;


-- ===== fixtures =====
select t.act_super();
insert into t.refs values ('r1', t.mkexam('Reschedule exam', interval '2 days')::text), ('r2', t.mkexam('Old schedule exam', interval '65 seconds')::text),
  ('r3', t.mkexam('Emergency exam', interval '3 days')::text), ('r4', t.mkexam('Announcement exam', interval '3 days')::text), ('r6', t.mkexam('Nobody exam', interval '3 days')::text);
select t.mkres(t.ref('r1')::uuid, t.a(), 90); select t.mkres(t.ref('r1')::uuid, t.b(), 70); select t.mkres(t.ref('r1')::uuid, t.g(), 80); select t.mkres(t.ref('r1')::uuid, t.c(), 40);
select t.mkres(t.ref('r2')::uuid, t.a(), 90);
select t.mkres(t.ref('r3')::uuid, t.a(), 90); select t.mkres(t.ref('r3')::uuid, t.b(), 70); select t.mkres(t.ref('r3')::uuid, t.g(), 80); select t.mkres(t.ref('r3')::uuid, t.c(), 40);
select t.mkres(t.ref('r4')::uuid, t.a(), 90);
insert into public.exam_eligibility (exam_id, student_id) values (t.ref('r6')::uuid, t.f());
insert into public.exams (title, start_at, end_at, late_window_enabled, release_at, status, pass_mark, total_marks) values ('Running exam', now() - interval '1 hour', now() + interval '1 hour', false, now() + interval '2 days', 'published', 50, 100);
insert into t.refs select 'r5', id::text from public.exams where title = 'Running exam';
insert into public.exam_attempts (exam_id, student_id, attempt_no, window_used, deadline, status) values (t.ref('r5')::uuid, t.a(), 1, 'main', now() + interval '30 minutes', 'in_progress');
select t.ok('setup: new tables empty', (select count(*) = 0 from public.email_notifications) and (select count(*) = 0 from public.results_release_events));

-- ===== A. RESCHEDULE =====
select t.act_as(t.adm());
select t.ok('overview: SCHEDULED before any change', public.admin_release_overview(t.ref('r1')::uuid)->>'state' = 'SCHEDULED');
select t.ok('overview: audience = 6 active eligible students (deactivated excluded), 4 have results', (public.admin_release_overview(t.ref('r1')::uuid)->>'audience_all')::int = 6 and (public.admin_release_overview(t.ref('r1')::uuid)->>'audience_completed')::int = 4);
select t.expect_error('new release time in the past refused (would release results)', format($$select public.admin_reschedule_results(%L, now() - interval '1 day', 'x')$$, t.ref('r1')), '22023');
select t.expect_error('new release time now refused', format($$select public.admin_reschedule_results(%L, now(), 'x')$$, t.ref('r1')), '22023');
select t.expect_error('null release time refused', format($$select public.admin_reschedule_results(%L, null, 'x')$$, t.ref('r1')), '22023');
select t.expect_error('unknown exam refused', $$select public.admin_reschedule_results(gen_random_uuid(), now() + interval '9 days')$$, 'P0002');
select t.ok('refused attempts changed nothing', (select release_changes = 0 and release_at > now() + interval '1 day' from public.exams where id = t.ref('r1')::uuid) and (select count(*) = 0 from public.email_notifications));
select t.act_super();
insert into t.refs select 'r1_old', release_at::text from public.exams where id = t.ref('r1')::uuid;
insert into t.refs values ('k1', gen_random_uuid()::text), ('k2', gen_random_uuid()::text), ('k3', gen_random_uuid()::text), ('k4', gen_random_uuid()::text);
select t.act_as(t.adm());
select t.ok('reschedule succeeds and queues 6 e-mails', (public.admin_reschedule_results(t.ref('r1')::uuid, now() + interval '5 days', 'Moderation not finished', t.ref('k1')::uuid)->>'queued')::int = 6);
select t.act_super();
select t.ok('exam still NOT released after reschedule', (select not private.exam_released(e) from public.exams e where e.id = t.ref('r1')::uuid));
select t.ok('release_at moved, counter 1, change time stored', (select release_changes = 1 and release_changed_at is not null and release_at > now() + interval '4 days' from public.exams where id = t.ref('r1')::uuid));
select t.ok('ORIGINAL schedule preserved in history', (select old_release_at::text = t.ref('r1_old') and new_release_at > now() + interval '4 days' and reason = 'Moderation not finished' from public.results_release_events where exam_id = t.ref('r1')::uuid));
select t.ok('audit log has the reschedule with old and new time', (select count(*) = 1 from public.exam_audit_log where action = 'result_release_rescheduled' and entity_id = t.ref('r1')::uuid and detail ? 'old_release_at' and detail ? 'new_release_at' and admin_id = t.adm()));
select t.ok('6 pending schedule_changed e-mails, one per student, none for the deactivated student', (select count(*) = 6 and count(distinct student_id) = 6 and bool_and(status = 'pending') and bool_and(student_id <> t.f()) from public.email_notifications where kind = 'schedule_changed'));
select t.ok('e-mail payload carries exam title, previous and new time', (select bool_and(payload->>'exam_title' = 'Reschedule exam' and payload ? 'previous_release_at' and payload ? 'new_release_at') from public.email_notifications where kind = 'schedule_changed'));
select t.act_as(t.adm());
select t.ok('same idempotency key twice: duplicate flagged, nothing new', (public.admin_reschedule_results(t.ref('r1')::uuid, now() + interval '6 days', 'again', t.ref('k1')::uuid)->>'duplicate')::boolean);
select t.act_super();
select t.ok('duplicate request changed nothing (still 1 change, 6 e-mails, 1 event)', (select release_changes = 1 from public.exams where id = t.ref('r1')::uuid) and (select count(*) = 6 from public.email_notifications) and (select count(*) = 1 from public.results_release_events));
select t.act_as(t.adm());
select t.expect_error('unchanged time refused', format($$select public.admin_reschedule_results(%L, (select release_at from public.exams where id = %L))$$, t.ref('r1'), t.ref('r1')), '22023');
select t.expect_error('time before end of exam refused by ex_release check', format($$select public.admin_reschedule_results(%L, now() - interval '47 hours')$$, t.ref('r1')), '22023');
select t.ok('overview: RESCHEDULED with history', public.admin_release_overview(t.ref('r1')::uuid)->>'state' = 'RESCHEDULED' and jsonb_array_length(public.admin_release_overview(t.ref('r1')::uuid)->'events') = 1);
select t.act_as(t.a());
select t.expect_error('student cannot reschedule', format($$select public.admin_reschedule_results(%L, now() + interval '9 days')$$, t.ref('r1')), '42501');
select t.expect_error('student cannot read overview', format($$select public.admin_release_overview(%L)$$, t.ref('r1')), '42501');
select t.act_anon();
select t.expect_error('anon cannot reschedule', format($$select public.admin_reschedule_results(%L, now() + interval '9 days')$$, t.ref('r1')), '42501');

-- the OLD schedule cannot release results: r2 was due in ~65 s; reschedule it, wait until the old time has passed, results must stay hidden
select t.act_as(t.adm());
select public.admin_reschedule_results(t.ref('r2')::uuid, now() + interval '3 days', 'Postponed', null);
select t.act_super();
select pg_sleep(67);
select t.ok('after the OLD release time passed the exam is still not released', (select not private.exam_released(e) and release_at > now() + interval '2 days' from public.exams e where e.id = t.ref('r2')::uuid));
select t.act_as(t.a());
select t.ok('student a sees NO result of the rescheduled exam after the old time', (select count(*) = 0 from jsonb_array_elements(public.my_exam_results()) x where x->>'exam_id' = t.ref('r2')));
select t.act_super();

-- ===== B. EMERGENCY RELEASE =====
select t.act_as(t.a());
select t.ok('before: student a does not see exam r3 results', (select count(*) = 0 from jsonb_array_elements(public.my_exam_results()) x where x->>'exam_id' = t.ref('r3')));
select t.expect_error('student cannot emergency-release', format($$select public.admin_emergency_release(%L)$$, t.ref('r3')), '42501');
select t.act_anon();
select t.expect_error('anon cannot emergency-release', format($$select public.admin_emergency_release(%L)$$, t.ref('r3')), '42501');
select t.act_as(t.adm());
select t.expect_error('refused while exam is still running', format($$select public.admin_emergency_release(%L)$$, t.ref('r5')), '55000');
select t.expect_error('unknown exam refused', $$select public.admin_emergency_release(gen_random_uuid())$$, 'P0002');
select t.ok('emergency release works and queues 4 e-mails (students with results only)', (public.admin_emergency_release(t.ref('r3')::uuid, t.ref('k2')::uuid)->>'queued')::int = 4);
select t.act_as(t.a());
select t.ok('after: student a sees the result immediately', (select count(*) = 1 from jsonb_array_elements(public.my_exam_results()) x where x->>'exam_id' = t.ref('r3')));
select t.act_as(t.h());
select t.ok('student h (no result) sees nothing for r3', (select count(*) = 0 from jsonb_array_elements(public.my_exam_results()) x where x->>'exam_id' = t.ref('r3')));
select t.act_super();
select t.ok('release recorded: event, emergency_released_at, audit with admin', (select count(*) = 1 from public.results_release_events where exam_id = t.ref('r3')::uuid and action = 'emergency_release' and admin_id = t.adm() and old_release_at > now() + interval '2 days')
  and (select emergency_released_at is not null from public.exams where id = t.ref('r3')::uuid)
  and (select count(*) = 1 from public.exam_audit_log where action = 'results_released_now' and entity_id = t.ref('r3')::uuid and admin_id = t.adm()));
select t.ok('4 results_released e-mails pending', (select count(*) = 4 and bool_and(status = 'pending') from public.email_notifications where kind = 'results_released' and exam_id = t.ref('r3')::uuid));
select t.act_as(t.adm());
select t.ok('state RELEASED', public.admin_release_overview(t.ref('r3')::uuid)->>'state' = 'RELEASED');
select t.expect_error('second emergency release refused (no duplicate)', format($$select public.admin_emergency_release(%L)$$, t.ref('r3')), '55000');
select t.ok('retry with the same key is flagged duplicate', (public.admin_emergency_release(t.ref('r3')::uuid, t.ref('k2')::uuid)->>'duplicate')::boolean);
select t.expect_error('reschedule after release refused', format($$select public.admin_reschedule_results(%L, now() + interval '9 days')$$, t.ref('r3')), '55000');
select t.act_super();
select t.ok('still exactly 4 e-mails and 1 release event for r3', (select count(*) = 4 from public.email_notifications where exam_id = t.ref('r3')::uuid) and (select count(*) = 1 from public.results_release_events where exam_id = t.ref('r3')::uuid));
select t.ok('unique key makes a second enqueue a no-op', private.enqueue_emails('results_released', t.ref('r3')::uuid, t.ref('r3'), 'completed', '{}') = 0);

-- ===== C. ANNOUNCEMENT =====
select t.act_super();
insert into t.refs select 'r4_rel', release_at::text from public.exams where id = t.ref('r4')::uuid;
select t.act_as(t.adm());
select t.expect_error('short title refused', format($$select public.admin_create_announcement(%L, 'Hi', 'A long enough message body')$$, t.ref('r4')), '22023');
select t.expect_error('short message refused', format($$select public.admin_create_announcement(%L, 'Valid title', 'short')$$, t.ref('r4')), '22023');
select t.expect_error('exam without recipients refused', format($$select public.admin_create_announcement(%L, 'Valid title', 'A long enough message body')$$, t.ref('r6')), '55000');
select t.act_as(t.a());
select t.expect_error('student cannot announce', format($$select public.admin_create_announcement(%L, 'Valid title', 'A long enough message body')$$, t.ref('r4')), '42501');
select t.act_as(t.adm());
select t.ok('announcement queued to 6 students', (public.admin_create_announcement(t.ref('r4')::uuid, 'Venue change', 'Please read: the helpdesk is closed on Friday.', t.ref('k3')::uuid)->>'queued')::int = 6);
select t.ok('same key again: duplicate, no new e-mails', (public.admin_create_announcement(t.ref('r4')::uuid, 'Venue change', 'Please read: the helpdesk is closed on Friday.', t.ref('k3')::uuid)->>'duplicate')::boolean);
select t.act_super();
select t.ok('results still UNRELEASED and release time UNCHANGED after announcement', (select not private.exam_released(e) and release_at::text = t.ref('r4_rel') and release_changes = 0 and emergency_released_at is null from public.exams e where e.id = t.ref('r4')::uuid));
select t.ok('announcement stored with admin and recipients; 6 announcement e-mails', (select count(*) = 1 and bool_and(recipient_count = 6 and admin_id = t.adm()) from public.exam_announcements)
  and (select count(*) = 6 and bool_and(payload->>'title' = 'Venue change') from public.email_notifications where kind = 'announcement'));
select t.act_as(t.a());
select t.ok('student a still sees no result of r4', (select count(*) = 0 from jsonb_array_elements(public.my_exam_results()) x where x->>'exam_id' = t.ref('r4')));
select t.act_as(t.adm());
select t.ok('overview shows announcement history', jsonb_array_length(public.admin_release_overview(t.ref('r4')::uuid)->'announcements') = 1 and public.admin_release_overview(t.ref('r4')::uuid)->>'state' = 'SCHEDULED');

-- ===== E-MAIL QUEUE: privacy =====
select t.act_as(t.a());
select t.ok('student sees NO e-mail notification rows (own or others)', (select count(*) = 0 from public.email_notifications));
select t.ok('student sees no release events or announcements', (select count(*) = 0 from public.results_release_events) and (select count(*) = 0 from public.exam_announcements));
select t.expect_error('student cannot read the e-mail log function', format($$select public.admin_email_log(%L)$$, t.ref('r4')), '42501');
select t.expect_error('student cannot write the queue', $$update public.email_notifications set status = 'sent'$$, '42501');
select t.act_anon();
select t.expect_error('anon cannot read the queue', $$select count(*) from public.email_notifications$$, '42501');
select t.act_as(t.adm());
select t.ok('admin can read the e-mail log with addresses', (select count(*) = 6 and bool_and(x->>'email' like '%@test.local') from jsonb_array_elements(public.admin_email_log(t.ref('r4')::uuid)) x));
select t.expect_error('admin cannot call the sender functions', $$select public.email_claim_batch(5)$$, '42501');
select t.act_as(t.a());
select t.expect_error('student cannot call the sender functions', $$select public.email_claim_batch(5)$$, '42501');

-- ===== E-MAIL QUEUE: sender (service role), retry, delivery status =====
select t.act_service();
select t.ok('service role claims a batch and leases the rows', (select jsonb_array_length(public.email_claim_batch(3, t.ref('r4')::uuid)) = 3));
select t.act_super();
select t.ok('claimed rows are now "sending" with attempts = 1', (select count(*) = 3 and bool_and(attempts = 1) from public.email_notifications where status = 'sending'));
select t.act_service();
select t.ok('a second sender gets only the other 3 rows (no double claim)', (select jsonb_array_length(public.email_claim_batch(10, t.ref('r4')::uuid)) = 3));
select t.act_super();
insert into t.refs select 'q1', id::text from public.email_notifications where exam_id = t.ref('r4')::uuid order by id limit 1;
insert into t.refs select 'q2', id::text from public.email_notifications where exam_id = t.ref('r4')::uuid and id <> t.ref('q1')::uuid order by id limit 1;
select t.act_service();
select t.ok('temporary failure puts the row back to pending for a later retry', public.email_mark_result(t.ref('q1')::uuid, false, 'brevo', null, 'HTTP 503', true) = 'pending');
select t.ok('success marks sent with provider message id', public.email_mark_result(t.ref('q2')::uuid, true, 'brevo', 'msg-123', null, true) = 'sent');
select t.ok('a sent e-mail is never downgraded or re-sent', public.email_mark_result(t.ref('q2')::uuid, false, 'brevo', null, 'late error', true) = 'sent');
select t.ok('permanent failure marks failed at once', public.email_mark_result((select id from public.email_notifications where exam_id = t.ref('r4')::uuid and status = 'sending' limit 1), false, 'brevo', null, 'HTTP 400 invalid address', false) = 'failed');
select t.ok('delivery event: delivered', public.email_apply_event('msg-123', 'delivered') = 1);
select t.act_super();
select t.ok('status delivered with timestamp', (select status = 'delivered' and delivered_at is not null from public.email_notifications where id = t.ref('q2')::uuid));
select t.ok('retry row backed off into the future', (select status = 'pending' and next_attempt_at > now() and error = 'HTTP 503' from public.email_notifications where id = t.ref('q1')::uuid));
select t.act_service();
select t.ok('backed-off row is not claimed yet', (select not exists (select 1 from jsonb_array_elements(public.email_claim_batch(50, t.ref('r4')::uuid)) x where x->>'id' = t.ref('q1'))));
select t.act_super();
-- exhaust attempts: 5 temporary failures end as failed
update public.email_notifications set status = 'pending', next_attempt_at = now(), attempts = 0 where id = t.ref('q1')::uuid;
do $$ declare i int; s text; begin
  for i in 1..5 loop
    update public.email_notifications set next_attempt_at = now() where id = t.ref('q1')::uuid and status = 'pending';
    perform set_config('request.jwt.claims', '', false); set local role service_role;
    perform public.email_claim_batch(50, t.ref('r4')::uuid);
    s := public.email_mark_result(t.ref('q1')::uuid, false, 'brevo', null, 'timeout', true);
    reset role;
  end loop;
  insert into t.refs values ('q1_final', s);
end $$;
select t.ok('after 5 temporary failures the row is FAILED (no endless retry)', t.ref('q1_final') = 'failed');
select t.act_service();
select t.ok('bounce event recorded', public.email_apply_event('msg-123', 'bounced') = 1);
select t.ok('unknown message id changes nothing', public.email_apply_event('no-such-id', 'delivered') = 0);
select t.expect_error('invalid event refused', $$select public.email_apply_event('msg-123', 'opened')$$, '22023');
select t.act_super();
select t.ok('status bounced kept', (select status = 'bounced' from public.email_notifications where id = t.ref('q2')::uuid));
select t.act_as(t.adm());
select t.ok('admin retry re-queues failed e-mails (not bounced ones)', public.admin_retry_failed_emails(t.ref('r4')::uuid) >= 2);
select t.ok('retried rows are pending again', (select count(*) filter (where status = 'bounced') = 1 and count(*) filter (where status = 'failed') = 0 from public.email_notifications where exam_id = t.ref('r4')::uuid));
select t.act_as(t.a());
select t.expect_error('student cannot retry', format($$select public.admin_retry_failed_emails(%L)$$, t.ref('r4')), '42501');

-- ===== old entry points now use the audited logic =====
select t.act_super();
select t.mkres(t.ref('r6')::uuid, t.a(), 90);
select t.act_as(t.adm());
select public.admin_set_result_release(t.ref('r4')::uuid, null, true);
select t.ok('hold flag still works through the old function', (select results_hold from public.exams where id = t.ref('r4')::uuid));
select public.admin_set_result_release(t.ref('r4')::uuid, null, false);
select public.admin_set_result_release(t.ref('r4')::uuid, now() + interval '8 days', null);
select t.ok('old reschedule entry point queues schedule_changed e-mails too', (select count(*) = 6 from public.email_notifications where kind = 'schedule_changed' and exam_id = t.ref('r4')::uuid));
select t.act_as(t.adm());
select public.admin_release_results_now(t.ref('r4')::uuid);
select t.ok('old release-now entry point releases and queues e-mails', (select count(*) = 1 from public.email_notifications where kind = 'results_released' and exam_id = t.ref('r4')::uuid));
select t.expect_error('old release-now twice is refused', format($$select public.admin_release_results_now(%L)$$, t.ref('r4')), '55000');

-- ===== structure =====
select t.act_super();
select t.ok('new tables have RLS', (select bool_and(relrowsecurity) from pg_class where relname in ('results_release_events','exam_announcements','email_notifications')));
select t.ok('new tables are not writable by anon/authenticated', (select count(*) = 0 from information_schema.role_table_grants where table_name in ('results_release_events','exam_announcements','email_notifications') and grantee in ('anon','authenticated') and privilege_type in ('INSERT','UPDATE','DELETE','TRUNCATE')));
select t.ok('no new function is executable by anon', (select count(*) = 0 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
  and p.proname in ('admin_reschedule_results','admin_emergency_release','admin_create_announcement','admin_release_overview','admin_email_log','admin_retry_failed_emails','email_is_admin','email_claim_batch','email_mark_result','email_apply_event')));
select t.ok('sender functions are NOT executable by authenticated', (select count(*) = 0 from pg_proc p where p.proname in ('email_is_admin','email_claim_batch','email_mark_result','email_apply_event') and has_function_privilege('authenticated', p.oid, 'execute')));
select t.ok('sender functions ARE executable by service_role', (select count(*) = 4 from pg_proc p where p.proname in ('email_is_admin','email_claim_batch','email_mark_result','email_apply_event') and has_function_privilege('service_role', p.oid, 'execute')));
select t.ok('all new SECURITY DEFINER functions pin search_path', (select bool_and('search_path=""' = any(proconfig)) from pg_proc where proname in ('admin_reschedule_results','admin_emergency_release','admin_create_announcement','admin_release_overview','admin_email_log','admin_retry_failed_emails','email_is_admin','email_claim_batch','email_mark_result','email_apply_event')));
select t.ok('email_is_admin true only for active admin', public.email_is_admin(t.adm()) and not public.email_is_admin(t.a()));
select t.ok('regression: results stay hidden for unreleased exam r1', (select not private.exam_released(e) from public.exams e where e.id = t.ref('r1')::uuid));

select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
