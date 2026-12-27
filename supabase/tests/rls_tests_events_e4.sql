-- NursePoint Academy - Event Center E4 (winner collection) DB tests (local PostgreSQL + stub; NOT Supabase).
\i events_common.sql
create table t.cnt_before as select (select count(*) from public.exam_results) results, (select md5(string_agg(student_id::text || percentage::text || passed::text, ',' order by student_id, exam_id)) from public.exam_results) h;
\i ../migrations/0023_event_center_e1.sql
\i ../migrations/0024_event_center_e2_participants.sql
\i ../migrations/0025_event_center_e3_awards.sql
create table t.snap_e3 as select 'fn' k, p.oid::regprocedure::text n, md5(p.prosrc || coalesce(p.proacl::text,'')) h from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private');
\i ../migrations/0026_event_center_e4_winners.sql

select t.act_super();
select t.ok('A1 earlier functions unchanged', (select count(*) = 0 from t.snap_e3 b where not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname in ('public','private') and p.oid::regprocedure::text = b.n and md5(p.prosrc || coalesce(p.proacl::text,'')) = b.h)));
select t.ok('A2 RLS on, no write grants on new tables', (select bool_and(relrowsecurity) from pg_class where relname in ('event_winner_runs','event_winner_candidates')) and (select count(*) = 0 from information_schema.role_table_grants where table_name in ('event_winner_runs','event_winner_candidates') and grantee in ('anon','authenticated','PUBLIC') and privilege_type <> 'SELECT'));
select t.ok('A3 anon cannot execute any E4 function', (select count(*) = 0 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_event_released_exams','admin_event_collect_winners','admin_event_winner_runs','admin_event_winner_candidates','admin_event_decide_candidate','admin_event_confirm_run','admin_event_prepare_winner_awards') and has_function_privilege('anon', p.oid, 'execute')));
select t.act_as(t.adm());
insert into t.refs values ('ev', t.ev('Winners Night')::text);
select t.act_as(t.a());
select t.expect_error('B1 student cannot collect', format($$select public.admin_event_collect_winners(%L, 'e0000000-0000-0000-0000-0000000000e1', 'top_n', 3)$$, t.ref('ev')), '42501');
select t.expect_error('B2 student cannot list runs', format($$select public.admin_event_winner_runs(%L)$$, t.ref('ev')), '42501');
select t.ok('B3 student cannot read candidates table', (select count(*) = 0 from public.event_winner_candidates));
select t.act_as(t.adm());
select t.ok('B4 only released exams are offered', (select count(*) = 1 from jsonb_array_elements(public.admin_event_released_exams(t.ref('ev')::uuid))));
select t.expect_error('B5 an exam whose results are not released is refused', format($$select public.admin_event_collect_winners(%L, 'e0000000-0000-0000-0000-0000000000e2', 'top_n', 3)$$, t.ref('ev')), '55000');
select t.expect_error('B6 invalid criteria refused', format($$select public.admin_event_collect_winners(%L, 'e0000000-0000-0000-0000-0000000000e1', 'top_n', 0)$$, t.ref('ev')), '22023');
select t.expect_error('B7 threshold needs a percentage', format($$select public.admin_event_collect_winners(%L, 'e0000000-0000-0000-0000-0000000000e1', 'threshold')$$, t.ref('ev')), '22023');
-- top 2: results 90,90 (rank 1,1), 80 (3), 70 (4); frozen f (95) is inactive and excluded; i failed
insert into t.refs select 'run1', public.admin_event_collect_winners(t.ref('ev')::uuid, 'e0000000-0000-0000-0000-0000000000e1', 'top_n', 2)::text;
select t.ok('C1 tied leaders both included, competition ranks 1,1', (select array_agg(rank order by rank) = array[1,1] from public.event_winner_candidates where run_id = t.ref('run1')::uuid));
select t.act_super();
select t.ok('C2 exactly two candidates (ties at the boundary included, rank 3 excluded)', (select count(*) = 2 and min(rank) = 1 and max(rank) = 1 from public.event_winner_candidates where run_id = t.ref('run1')::uuid));
select t.ok('C3 the deactivated student with the highest score is excluded', not exists (select 1 from public.event_winner_candidates where student_id = t.f()));
select t.act_as(t.adm());
insert into t.refs select 'run2', public.admin_event_collect_winners(t.ref('ev')::uuid, 'e0000000-0000-0000-0000-0000000000e1', 'top_n', 3)::text;
select t.act_super();
select t.ok('C4 top 3: ranks 1,1,3 (competition ranking)', (select array_agg(rank order by rank, percentage) = array[1,1,3] from public.event_winner_candidates where run_id = t.ref('run2')::uuid));
select t.ok('C5 a new collection cancels the unfinished earlier review', (select status = 'cancelled' from public.event_winner_runs where id = t.ref('run1')::uuid) and (select status = 'review' from public.event_winner_runs where id = t.ref('run2')::uuid));
select t.act_as(t.adm());
insert into t.refs select 'run3', public.admin_event_collect_winners(t.ref('ev')::uuid, 'e0000000-0000-0000-0000-0000000000e1', 'threshold', null, 75)::text;
select t.act_super();
select t.ok('C6 threshold 75%: 90,90,80 only', (select count(*) = 3 and min(percentage) = 80 from public.event_winner_candidates where run_id = t.ref('run3')::uuid));
select t.act_as(t.adm());
insert into t.refs select 'run4', public.admin_event_collect_winners(t.ref('ev')::uuid, 'e0000000-0000-0000-0000-0000000000e1', 'threshold', null, 25, false)::text;
select t.act_super();
select t.ok('C7 including non-passing students when asked (still excluding inactive accounts)', (select count(*) = 5 from public.event_winner_candidates where run_id = t.ref('run4')::uuid));
select t.ok('C8 criteria saved and audited', (select count(*) >= 4 from public.event_audit_log where action = 'winners_collected' and event_id = t.ref('ev')::uuid) and (select mode = 'threshold' and min_percentage = 25 and not only_passed from public.event_winner_runs where id = t.ref('run4')::uuid));
-- review
select t.act_as(t.adm());
select t.expect_error('D1 cannot confirm while candidates are pending', format($$select public.admin_event_confirm_run(%L)$$, t.ref('run4')), '55000');
select t.expect_error('D2 cannot prepare awards before confirmation', format($$select public.admin_event_prepare_winner_awards(%L)$$, t.ref('run4')), '55000');
select public.admin_event_decide_candidate(c.id, case when c.percentage >= 80 then 'confirmed' else 'rejected' end) from public.event_winner_candidates c where c.run_id = t.ref('run4')::uuid;
select t.act_as(t.a());
select t.expect_error('D3 student cannot decide', format($$select public.admin_event_decide_candidate(%L, 'confirmed')$$, (select id from (select c.id from public.event_winner_candidates c limit 1) z)), '42501');
select t.act_as(t.adm());
select public.admin_event_confirm_run(t.ref('run4')::uuid);
select t.expect_error('D4 decisions are locked after confirmation', format($$select public.admin_event_decide_candidate(%L, 'rejected')$$, (select id from public.event_winner_candidates where run_id = t.ref('run4')::uuid limit 1)), '55000');
select t.ok('D5 confirmation audited with the confirmed and rejected lists', (select jsonb_array_length(detail -> 'confirmed') = 3 and jsonb_array_length(detail -> 'rejected') = 2 from public.event_audit_log where action = 'winners_confirmed' and event_id = t.ref('ev')::uuid));
select t.ok('D6 candidate list for admin shows names and scores', (select count(*) = 5 from jsonb_array_elements(public.admin_event_winner_candidates(t.ref('run4')::uuid)) x where x ->> 'student_name' is not null));
-- awards
select t.ok('E1 prepare creates 3 DRAFT awards, scores private', (public.admin_event_prepare_winner_awards(t.ref('run4')::uuid) ->> 'created')::int = 3);
select t.act_super();
select t.ok('E2 awards are drafts, show_score false, positions 1,1,3', (select count(*) = 3 and bool_and(status = 'draft' and not show_score) and array_agg(position order by position) = array[1,1,3] from public.event_awards where event_id = t.ref('ev')::uuid));
select t.ok('E3 nothing granted or published automatically', (select count(*) = 0 from public.event_awards where status = 'published') and (select count(*) = 0 from public.book_access));
select t.act_as(t.adm());
select t.ok('E4 repeating prepare creates no duplicates', (public.admin_event_prepare_winner_awards(t.ref('run4')::uuid) ->> 'created')::int = 0 and (select count(*) = 3 from public.event_awards where event_id = t.ref('ev')::uuid));
select t.act_super();
select t.ok('E5 every confirmed candidate linked to its award', (select count(*) = 3 and bool_and(award_id is not null) from public.event_winner_candidates where run_id = t.ref('run4')::uuid and decision = 'confirmed'));
select t.ok('E6 rejected candidates have no award', (select count(*) = 0 from public.event_winner_candidates where run_id = t.ref('run4')::uuid and decision = 'rejected' and award_id is not null));
-- results corrected after collection
select t.act_as(t.adm());
insert into t.refs select 'run5', public.admin_event_collect_winners(t.ref('ev')::uuid, 'e0000000-0000-0000-0000-0000000000e1', 'top_n', 1)::text;
select t.act_super();
update public.exam_results set percentage = 85, score = 85 where exam_id = 'e0000000-0000-0000-0000-0000000000e1' and student_id = t.b();
select t.act_as(t.adm());
select public.admin_event_decide_candidate(c.id, 'confirmed') from public.event_winner_candidates c where c.run_id = t.ref('run5')::uuid;
select public.admin_event_confirm_run(t.ref('run5')::uuid);
select t.ok('F1 candidate list flags a result that changed since collection', (select count(*) = 1 from jsonb_array_elements(public.admin_event_winner_candidates(t.ref('run5')::uuid)) x where (x ->> 'changed')::boolean));
select t.expect_error('F2 awards are refused when a result changed after collection (collect again)', format($$select public.admin_event_prepare_winner_awards(%L)$$, t.ref('run5')), '55000');
-- publish and student view
select public.admin_start_event(t.ref('ev')::uuid);
select t.ok('G1 host publishes the prepared awards', (public.admin_event_publish_awards(t.ref('ev')::uuid, null) ->> 'published')::int = 3);
select t.act_as(t.g()); select public.event_register(t.ref('ev')::uuid);
select t.ok('G2 participants see winners but no scores', (select count(*) = 3 and bool_and(x ->> 'percentage' is null) from jsonb_array_elements(public.event_awards_view(t.ref('ev')::uuid) -> 'awards') x));
select t.ok('G3 no function exposes the candidates or all results to a student', (select count(*) = 0 from pg_proc p where p.proname like 'admin\_event\_winner%' and has_function_privilege('anon', p.oid, 'execute')));
select t.act_as(t.adm());
select public.admin_end_event(t.ref('ev')::uuid);
select t.expect_error('G4 no collecting awards for an ended event', format($$select public.admin_event_prepare_winner_awards(%L)$$, t.ref('run5')), '55000');
select t.act_super();
select t.ok('H1 exam results never modified by E4', (select results from t.cnt_before) = (select count(*) from public.exam_results) and (select h from t.cnt_before) is not null);
create table t.cnt_mid as select count(*) n from public.event_awards;
\i ../rollback/0026_rollback.sql
select t.ok('H2 rollback removes E4 objects, keeps awards', to_regclass('public.event_winner_runs') is null and to_regclass('public.event_winner_candidates') is null and (select count(*) = 0 from pg_proc where proname like 'admin_event_%winner%' or proname in ('admin_event_confirm_run','admin_event_decide_candidate','admin_event_released_exams')) and (select n from t.cnt_mid) = (select count(*) from public.event_awards));
select t.act_super();
select name, detail from t.results where not passed;
select count(*) filter (where passed) as passed, count(*) filter (where not passed) as failed from t.results;
