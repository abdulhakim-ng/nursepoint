-- NursePoint Academy - Stage 2 - migration 0017: Results & delayed result release.
-- One result row per (exam, student) kept up to date by the marking hook; students can read it ONLY through my_exam_results() once the
-- release time has passed (and the admin has not put a hold on it). Manual corrections are audited (admin, reason, date, previous value).
-- Requires 0016. Rollback: supabase/rollback/0017_rollback.sql. pg_cron is NOT used.

create table public.exam_results (
  exam_id        uuid not null references public.exams (id) on delete cascade,
  student_id     uuid not null references auth.users (id) on delete cascade,
  attempt_id     uuid references public.exam_attempts (id) on delete set null,   -- the attempt that currently counts
  attempts_count int  not null default 0,
  total          int  not null default 0,
  correct        int  not null default 0,
  score          numeric(8,2) not null default 0,
  percentage     numeric(5,2) not null default 0,
  passed         boolean not null default false,
  corrected      boolean not null default false,
  updated_at     timestamptz not null default now(),
  primary key (exam_id, student_id)
);
create index exam_results_student_idx on public.exam_results (student_id);

create table public.result_corrections (
  id               bigint generated always as identity primary key,
  exam_id          uuid not null references public.exams (id) on delete cascade,
  student_id       uuid not null references auth.users (id) on delete cascade,
  admin_id         uuid references auth.users (id) on delete set null,
  reason           text not null,
  previous_score   numeric(8,2) not null,
  previous_percentage numeric(5,2) not null,
  previous_passed  boolean not null,
  new_score        numeric(8,2) not null,
  new_percentage   numeric(5,2) not null,
  new_passed       boolean not null,
  created_at       timestamptz not null default now(),
  constraint rc_reason check (char_length(btrim(reason)) >= 5)
);
create index result_corrections_exam_idx on public.result_corrections (exam_id, student_id);

alter table public.exam_results enable row level security;
alter table public.result_corrections enable row level security;
create policy exam_results_admin_select on public.exam_results for select to authenticated using ((select public.is_admin()));
create policy result_corrections_admin_select on public.result_corrections for select to authenticated using ((select public.is_admin()));
revoke all on public.exam_results, public.result_corrections from public, anon, authenticated;
grant select on public.exam_results, public.result_corrections to authenticated;   -- RLS: admins only; students use my_exam_results()

-- Are the results of this exam visible to students right now?
create function private.exam_released(e public.exams) returns boolean
language sql stable set search_path = '' as $$
  select e.status = 'published' and not e.results_hold and now() >= e.release_at;
$$;

-- Marking hook: recompute this student's result from their closed attempts (corrected results are left alone)
create or replace function private.exam_after_grade(p_attempt uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.exam_attempts; e public.exams; pick public.exam_attempts; n int;
begin
  select * into a from public.exam_attempts where id = p_attempt;
  select * into e from public.exams where id = a.exam_id;
  select count(*) into n from public.exam_attempts where exam_id = a.exam_id and student_id = a.student_id and status <> 'in_progress';
  select * into pick from public.exam_attempts x where x.exam_id = a.exam_id and x.student_id = a.student_id and x.status <> 'in_progress'
    order by case when e.scoring_rule = 'best' then x.percentage end desc nulls last, x.attempt_no desc limit 1;
  insert into public.exam_results (exam_id, student_id, attempt_id, attempts_count, total, correct, score, percentage, passed)
  values (a.exam_id, a.student_id, pick.id, n, pick.total, pick.correct, pick.score, pick.percentage, pick.passed)
  on conflict (exam_id, student_id) do update
    set attempts_count = excluded.attempts_count,
        attempt_id = case when public.exam_results.corrected then public.exam_results.attempt_id else excluded.attempt_id end,
        total = case when public.exam_results.corrected then public.exam_results.total else excluded.total end,
        correct = case when public.exam_results.corrected then public.exam_results.correct else excluded.correct end,
        score = case when public.exam_results.corrected then public.exam_results.score else excluded.score end,
        percentage = case when public.exam_results.corrected then public.exam_results.percentage else excluded.percentage end,
        passed = case when public.exam_results.corrected then public.exam_results.passed else excluded.passed end,
        updated_at = now();
end $$;

-- Student: released results only (marks; answers only through get_exam_review when the admin enabled it)
create function public.my_exam_results() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.sweep_exam_attempts_for(v_uid);
  return coalesce((select jsonb_agg(jsonb_build_object(
      'exam_id', e.id, 'title', e.title, 'exam_date', e.start_at, 'released_at', e.release_at,
      'courses', coalesce((select jsonb_agg(c.code order by c.code) from public.exam_courses ec join public.courses c on c.id = ec.course_id where ec.exam_id = e.id), '[]'::jsonb),
      'total_marks', e.total_marks, 'pass_mark', e.pass_mark, 'score', r.score, 'percentage', r.percentage, 'correct', r.correct, 'total_questions', r.total,
      'passed', r.passed, 'status', case when r.passed then 'PASS' else 'FAIL' end, 'scoring_rule', e.scoring_rule, 'attempts_count', r.attempts_count,
      'review_enabled', e.show_review,
      'history', (select coalesce(jsonb_agg(jsonb_build_object('attempt_id', a.id, 'attempt_no', a.attempt_no, 'submitted_at', a.submitted_at, 'score', a.score, 'percentage', a.percentage, 'passed', a.passed) order by a.attempt_no), '[]'::jsonb)
                    from public.exam_attempts a where a.exam_id = e.id and a.student_id = v_uid and a.status <> 'in_progress')
    ) order by e.start_at desc)
    from public.exam_results r join public.exams e on e.id = r.exam_id
    where r.student_id = v_uid and private.exam_released(e)), '[]'::jsonb);
end $$;

-- Student: answer review of ONE of their own closed attempts, only when released AND the admin enabled review for this exam. Reads the frozen snapshot.
create function public.get_exam_review(p_attempt uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); a public.exam_attempts; e public.exams;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into a from public.exam_attempts where id = p_attempt and student_id = v_uid;
  if not found then raise exception 'attempt_not_found' using errcode = 'P0002'; end if;
  perform private.exam_finalize_if_expired(p_attempt);
  select * into a from public.exam_attempts where id = p_attempt;
  select * into e from public.exams where id = a.exam_id;
  if a.status = 'in_progress' or not private.exam_released(e) then raise exception 'results_not_released' using errcode = '55000'; end if;
  if not e.show_review then raise exception 'review_not_enabled' using errcode = '42501'; end if;
  return jsonb_build_object('attempt_id', a.id, 'title', e.title, 'score', a.score, 'percentage', a.percentage,
    'questions', (select coalesce(jsonb_agg(jsonb_build_object('position', pq.position, 'text', pq.snapshot->>'question_text', 'explanation', pq.snapshot->>'explanation',
        'selected_option_id', pq.selected_option_id, 'is_correct', pq.is_correct,
        'options', (select jsonb_agg(jsonb_build_object('id', o->>'id', 'label', o->>'label', 'is_correct', (o->>'is_correct')::boolean) order by array_position(pq.option_order, (o->>'id')::uuid))
                    from jsonb_array_elements(pq.snapshot->'options') o)) order by pq.position), '[]'::jsonb)
      from public.exam_attempt_questions pq where pq.attempt_id = a.id));
end $$;

-- Admin: results table. p_exam optional. Eligible students who never started appear as 'absent' (exam closed) or 'not_started'.
create function public.admin_exam_results(p_exam uuid default null, p_department uuid default null, p_programme uuid default null, p_level uuid default null,
                                          p_semester uuid default null, p_course uuid default null, p_status text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select coalesce(jsonb_agg(x order by x->>'exam_title', x->>'student_name'), '[]'::jsonb) into r from (
    select jsonb_build_object('exam_id', e.id, 'exam_title', e.title, 'student_id', p.id, 'student_name', p.full_name, 'email', p.email,
        'department_id', p.department_id, 'programme_id', p.programme_id, 'level_id', p.level_id, 'semester_id', p.semester_id,
        'courses', coalesce((select jsonb_agg(c.code order by c.code) from public.exam_courses ec join public.courses c on c.id = ec.course_id where ec.exam_id = e.id), '[]'::jsonb),
        'total_marks', e.total_marks, 'score', r.score, 'percentage', r.percentage, 'correct', r.correct, 'total_questions', r.total, 'attempts_count', coalesce(r.attempts_count, 0),
        'corrected', coalesce(r.corrected, false), 'released', private.exam_released(e),
        'focus_losses', (select coalesce(max(a.focus_losses), 0) from public.exam_attempts a where a.exam_id = e.id and a.student_id = p.id),
        'status', case when r.student_id is not null then case when r.passed then 'pass' else 'fail' end
                       when exists (select 1 from public.exam_attempts a where a.exam_id = e.id and a.student_id = p.id and a.status = 'in_progress') then 'in_progress'
                       when private.exam_phase(e) = 'closed' then 'absent' else 'not_started' end) as x
    from public.exams e
    join public.profiles p on (
         exists (select 1 from public.exam_results rr where rr.exam_id = e.id and rr.student_id = p.id)
      or exists (select 1 from public.exam_attempts aa where aa.exam_id = e.id and aa.student_id = p.id)
      or (e.status = 'published' and p.account_status = 'active' and private.exam_eligible(e.id, p.id)))
    left join public.exam_results r on r.exam_id = e.id and r.student_id = p.id
    where (p_exam is null or e.id = p_exam)
      and (p_department is null or p.department_id = p_department)
      and (p_programme is null or p.programme_id = p_programme)
      and (p_level is null or p.level_id = p_level)
      and (p_semester is null or p.semester_id = p_semester)
      and (p_course is null or exists (select 1 from public.exam_courses ec where ec.exam_id = e.id and ec.course_id = p_course))
    limit 5000
  ) y
  where p_status is null or y.x->>'status' = p_status;
  return r;
end $$;

create function public.admin_exam_result_stats(p_exam uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare e public.exams; v_elig int; v_att int; v_pass int; v_fail int; v_in int; v_rows jsonb;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.exams where id = p_exam;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  select count(*) into v_elig from public.profiles p where p.account_status = 'active' and (private.exam_eligible(p_exam, p.id) or exists (select 1 from public.exam_results r where r.exam_id = p_exam and r.student_id = p.id));
  select count(*), count(*) filter (where passed), count(*) filter (where not passed) into v_att, v_pass, v_fail from public.exam_results where exam_id = p_exam;
  select count(distinct student_id) into v_in from public.exam_attempts where exam_id = p_exam and status = 'in_progress';
  return jsonb_build_object('eligible', v_elig, 'completed', v_att, 'in_progress', v_in, 'absent', case when private.exam_phase(e) = 'closed' then greatest(v_elig - v_att - v_in, 0) else null end,
    'passed', v_pass, 'failed', v_fail, 'pass_rate', case when v_att > 0 then round(100.0 * v_pass / v_att, 1) end,
    'average', (select round(avg(percentage), 2) from public.exam_results where exam_id = p_exam),
    'highest', (select max(percentage) from public.exam_results where exam_id = p_exam),
    'lowest',  (select min(percentage) from public.exam_results where exam_id = p_exam),
    'released', private.exam_released(e), 'release_at', e.release_at, 'results_hold', e.results_hold, 'phase', private.exam_phase(e),
    'distribution', jsonb_build_object('0-39', (select count(*) from public.exam_results where exam_id = p_exam and percentage < 40),
        '40-49', (select count(*) from public.exam_results where exam_id = p_exam and percentage >= 40 and percentage < 50),
        '50-59', (select count(*) from public.exam_results where exam_id = p_exam and percentage >= 50 and percentage < 60),
        '60-69', (select count(*) from public.exam_results where exam_id = p_exam and percentage >= 60 and percentage < 70),
        '70-100', (select count(*) from public.exam_results where exam_id = p_exam and percentage >= 70)));
end $$;

-- Admin: every attempt of an exam (attempt history incl. integrity info)
create function public.admin_exam_attempts(p_exam uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('attempt_id', a.id, 'student_name', p.full_name, 'email', p.email, 'attempt_no', a.attempt_no, 'window', a.window_used,
      'started_at', a.started_at, 'submitted_at', a.submitted_at, 'status', a.status, 'score', a.score, 'percentage', a.percentage, 'passed', a.passed, 'focus_losses', a.focus_losses)
      order by p.full_name, a.attempt_no)
    from public.exam_attempts a join public.profiles p on p.id = a.student_id where a.exam_id = p_exam), '[]'::jsonb);
end $$;

-- Admin: audited manual correction (new score in marks). The previous value is kept in result_corrections; later re-marking never overwrites it.
create function public.admin_correct_result(p_exam uuid, p_student uuid, p_new_score numeric, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.exams; r public.exam_results; v_pct numeric; v_pass boolean;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'reason_required' using errcode = '22023'; end if;
  select * into e from public.exams where id = p_exam;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  select * into r from public.exam_results where exam_id = p_exam and student_id = p_student for update;
  if not found then raise exception 'result_not_found' using errcode = 'P0002'; end if;
  if p_new_score is null or p_new_score < 0 or p_new_score > e.total_marks then raise exception 'score_out_of_range' using errcode = '22003'; end if;
  v_pct := round(100.0 * p_new_score / e.total_marks, 2);
  v_pass := v_pct >= e.pass_mark;
  insert into public.result_corrections (exam_id, student_id, admin_id, reason, previous_score, previous_percentage, previous_passed, new_score, new_percentage, new_passed)
  values (p_exam, p_student, (select auth.uid()), btrim(p_reason), r.score, r.percentage, r.passed, p_new_score, v_pct, v_pass);
  update public.exam_results set score = p_new_score, percentage = v_pct, passed = v_pass, corrected = true, updated_at = now() where exam_id = p_exam and student_id = p_student;
  perform private.exam_audit('result_corrected', 'exam', p_exam, jsonb_build_object('student', p_student, 'previous', r.score, 'new', p_new_score, 'reason', btrim(p_reason)));
end $$;

create function public.admin_result_corrections(p_exam uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('student_name', p.full_name, 'email', p.email, 'admin', coalesce(ad.full_name, ad.email), 'reason', c.reason,
      'previous_score', c.previous_score, 'new_score', c.new_score, 'previous_passed', c.previous_passed, 'new_passed', c.new_passed, 'at', c.created_at) order by c.created_at desc)
    from public.result_corrections c join public.profiles p on p.id = c.student_id left join public.admins ad on ad.id = c.admin_id where c.exam_id = p_exam), '[]'::jsonb);
end $$;

-- Admin: reschedule or hold/unhold the release. The ex_release constraint stops a release time earlier than the end of the late window.
create function public.admin_set_result_release(p_exam uuid, p_release_at timestamptz default null, p_hold boolean default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  update public.exams set release_at = coalesce(p_release_at, release_at), results_hold = coalesce(p_hold, results_hold) where id = p_exam;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  perform private.exam_audit('result_release_set', 'exam', p_exam, jsonb_build_object('release_at', p_release_at, 'hold', p_hold));
end $$;

-- Admin: release now. Only once nobody can still start or sit the exam.
create function public.admin_release_results_now(p_exam uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.exams; x uuid;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.exams where id = p_exam;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  if e.status <> 'published' then raise exception 'exam_not_published' using errcode = '55000'; end if;
  for x in select id from public.exam_attempts where exam_id = p_exam and status = 'in_progress' and now() >= deadline loop perform private.exam_grade(x, 'auto_submitted'); end loop;
  if private.exam_phase(e) <> 'closed' or exists (select 1 from public.exam_attempts where exam_id = p_exam and status = 'in_progress') then
    raise exception 'exam_still_running' using errcode = '55000';
  end if;
  update public.exams set release_at = now(), results_hold = false where id = p_exam;
  perform private.exam_audit('results_released_now', 'exam', p_exam, '{}'::jsonb);
end $$;

do $$
declare f text;
begin
  foreach f in array array['my_exam_results()', 'get_exam_review(uuid)', 'admin_exam_results(uuid,uuid,uuid,uuid,uuid,uuid,text)', 'admin_exam_result_stats(uuid)', 'admin_exam_attempts(uuid)',
    'admin_correct_result(uuid,uuid,numeric,text)', 'admin_result_corrections(uuid)', 'admin_set_result_release(uuid,timestamptz,boolean)', 'admin_release_results_now(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
