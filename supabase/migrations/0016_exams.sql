-- NursePoint Academy - Stage 2 - migration 0016: Scheduled examinations (scheduling, eligibility, late-start window, server timers,
-- auto-submit, per-attempt question snapshots, server-side marking). Results management / delayed release is migration 0017.
-- Reuses Stage 1 (questions, question_options, snapshot pattern) and Phase 6 (programme/level/semester). No payment structures.
-- Students never read these tables directly: everything goes through SECURITY DEFINER functions. Rollback: supabase/rollback/0016_rollback.sql
-- NOTE: this migration also REPLACES three Stage 1 functions (eligible_questions, admin_save_question, admin_delete_question) to add the
-- questions.usage rule; the rollback restores the exact Stage 1 definitions.

-- 1. Question usage: practice / exam / both. Existing questions stay 'practice' (default) ----------------------------
alter table public.questions add column usage text not null default 'practice';
alter table public.questions add constraint q_usage check (usage in ('practice', 'exam', 'both'));

-- 2. Exams ---------------------------------------------------------------------------------------------------------
create table public.exams (
  id                   uuid primary key default gen_random_uuid(),
  title                text not null,
  description          text not null default '',
  instructions         text not null default '',
  department_id        uuid references public.departments (id) on delete restrict,   -- null = all
  programme_id         uuid references public.programmes (id) on delete restrict,
  academic_level_id    uuid references public.academic_levels (id) on delete restrict,
  semester_id          uuid references public.semesters (id) on delete restrict,
  start_at             timestamptz not null,
  end_at               timestamptz not null,
  late_window_enabled  boolean not null default true,
  late_window_hours    int not null default 24,
  duration_minutes     int not null default 60,
  total_marks          int not null default 100,
  pass_mark            int not null default 50,            -- percentage of total marks
  release_at           timestamptz not null,
  results_hold         boolean not null default false,     -- admin can withhold results (used by migration 0017)
  max_attempts         int not null default 1,
  scoring_rule         text not null default 'best',       -- which attempt counts when several are allowed
  shuffle_questions    boolean not null default true,
  shuffle_options      boolean not null default true,
  show_review          boolean not null default false,     -- answer review after release (off by default)
  status               text not null default 'draft',
  created_by           uuid references auth.users (id) on delete set null,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),
  constraint ex_title_len  check (char_length(btrim(title)) between 3 and 200),
  constraint ex_status     check (status in ('draft', 'published', 'cancelled')),
  constraint ex_scoring    check (scoring_rule in ('best', 'latest')),
  constraint ex_times      check (end_at > start_at),
  constraint ex_late_hours check (late_window_hours between 1 and 168),
  constraint ex_duration   check (duration_minutes between 1 and 600),
  constraint ex_marks      check (total_marks between 1 and 10000),
  constraint ex_pass       check (pass_mark between 1 and 100),
  constraint ex_attempts   check (max_attempts between 1 and 10),
  -- results can never be released while someone can still start or sit the exam
  constraint ex_release    check (release_at >= end_at + case when late_window_enabled then make_interval(hours => late_window_hours) else interval '0' end)
);
create index exams_status_start_idx on public.exams (status, start_at);
create trigger exams_guard before insert or update on public.exams for each row execute function private.questions_guard();  -- same academic-chain rules + updated_at

create table public.exam_courses (
  exam_id        uuid not null references public.exams (id) on delete cascade,
  course_id      uuid not null references public.courses (id) on delete restrict,
  question_count int not null,
  primary key (exam_id, course_id),
  constraint exc_count check (question_count between 1 and 500)
);

-- optional explicit list of eligible students. No rows = everyone matching the exam's department/programme/level/semester
create table public.exam_eligibility (
  exam_id    uuid not null references public.exams (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  primary key (exam_id, student_id)
);

-- extra attempt(s) an admin explicitly allows for one student
create table public.exam_extra_attempts (
  exam_id    uuid not null references public.exams (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  extra      int not null,
  reason     text not null,
  granted_by uuid references auth.users (id) on delete set null,
  granted_at timestamptz not null default now(),
  primary key (exam_id, student_id),
  constraint exe_extra check (extra between 1 and 10)
);

create table public.exam_attempts (
  id            uuid primary key default gen_random_uuid(),
  exam_id       uuid not null references public.exams (id) on delete restrict,
  student_id    uuid not null references public.profiles (id) on delete cascade,
  attempt_no    int not null,
  window_used   text not null,                     -- 'main' or 'late'
  started_at    timestamptz not null default now(),
  deadline      timestamptz not null,              -- decided by the server at start
  submitted_at  timestamptz,
  status        text not null default 'in_progress',
  total         int,
  correct       int,
  score         numeric(8, 2),
  percentage    numeric(5, 2),
  passed        boolean,
  focus_losses  int not null default 0,            -- tab/app switches reported by the browser (information for admin only)
  constraint exa_status check (status in ('in_progress', 'submitted', 'auto_submitted')),
  constraint exa_window check (window_used in ('main', 'late')),
  unique (exam_id, student_id, attempt_no)
);
create unique index exam_one_open_attempt on public.exam_attempts (exam_id, student_id) where status = 'in_progress';
create index exam_attempts_student_idx on public.exam_attempts (student_id, exam_id);
create index exam_attempts_open_deadline_idx on public.exam_attempts (deadline) where status = 'in_progress';

create table public.exam_attempt_questions (
  attempt_id         uuid not null references public.exam_attempts (id) on delete cascade,
  question_id        uuid not null references public.questions (id) on delete restrict,
  position           int not null,
  option_order       uuid[] not null,
  selected_option_id uuid,
  marked_review      boolean not null default false,
  answered_at        timestamptz,
  is_correct         boolean,
  snapshot           jsonb not null,               -- frozen question exactly as the student received it
  primary key (attempt_id, question_id)
);
create index exam_aq_q_idx on public.exam_attempt_questions (question_id);

create table public.exam_audit_log (
  id         bigint generated always as identity primary key,
  admin_id   uuid,
  action     text not null,
  entity     text not null,
  entity_id  uuid,
  detail     jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- 3. Privileges and RLS (deny by default; students have NO direct access; all writes through functions) --------------
alter table public.exams                 enable row level security;
alter table public.exam_courses          enable row level security;
alter table public.exam_eligibility      enable row level security;
alter table public.exam_extra_attempts   enable row level security;
alter table public.exam_attempts         enable row level security;
alter table public.exam_attempt_questions enable row level security;
alter table public.exam_audit_log        enable row level security;
revoke all on public.exams, public.exam_courses, public.exam_eligibility, public.exam_extra_attempts, public.exam_attempts,
              public.exam_attempt_questions, public.exam_audit_log from public, anon, authenticated;
grant select on public.exams, public.exam_courses, public.exam_eligibility, public.exam_extra_attempts, public.exam_attempts,
                public.exam_attempt_questions, public.exam_audit_log to authenticated;
create policy exams_admin_select        on public.exams                  for select to authenticated using (public.is_admin());
create policy exam_courses_admin_select on public.exam_courses           for select to authenticated using (public.is_admin());
create policy exam_elig_admin_select    on public.exam_eligibility       for select to authenticated using (public.is_admin());
create policy exam_extra_admin_select   on public.exam_extra_attempts    for select to authenticated using (public.is_admin());
create policy exam_att_admin_select     on public.exam_attempts          for select to authenticated using (public.is_admin());
create policy exam_aq_admin_select      on public.exam_attempt_questions for select to authenticated using (public.is_admin());
create policy exam_audit_admin_select   on public.exam_audit_log         for select to authenticated using (public.is_admin());

-- 4. Helpers -------------------------------------------------------------------------------------------------------
create function private.exam_audit(p_action text, p_entity text, p_id uuid, p_detail jsonb) returns void
language sql set search_path = '' as $$
  insert into public.exam_audit_log (admin_id, action, entity, entity_id, detail) values ((select auth.uid()), p_action, p_entity, p_id, coalesce(p_detail, '{}'::jsonb));
$$;

-- before | main | late | closed  (the server clock is the only clock that counts)
create function private.exam_phase(e public.exams, p_now timestamptz default now()) returns text
language sql stable set search_path = '' as $$
  select case when p_now < e.start_at then 'before'
              when p_now < e.end_at then 'main'
              when e.late_window_enabled and p_now < e.end_at + make_interval(hours => e.late_window_hours) then 'late'
              else 'closed' end;
$$;

-- is this student allowed to sit this exam?
create function private.exam_eligible(p_exam uuid, p_student uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.exams e join public.profiles p on p.id = p_student and p.account_status = 'active'
     where e.id = p_exam and e.status = 'published'
       and case when exists (select 1 from public.exam_eligibility x where x.exam_id = e.id)
                then exists (select 1 from public.exam_eligibility x where x.exam_id = e.id and x.student_id = p_student)
                else (e.department_id is null or e.department_id = p.department_id)
                 and (e.programme_id is null or e.programme_id = p.programme_id)
                 and (e.academic_level_id is null or e.academic_level_id = p.level_id)
                 and (e.semester_id is null or e.semester_id = p.semester_id) end);
$$;

-- hook run after an attempt is marked; migration 0017 replaces it to refresh the student's result
create function private.exam_after_grade(p_attempt uuid) returns void
language plpgsql set search_path = '' as $$ begin null; end $$;

-- server-side marking (the ONLY place marks are computed). Marks come from the frozen snapshot.
create function private.exam_grade(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare t int; c int; a public.exam_attempts; e public.exams; v_score numeric; v_pct numeric;
begin
  update public.exam_attempt_questions pq
     set is_correct = coalesce((select (o->>'is_correct')::boolean from jsonb_array_elements(pq.snapshot->'options') o where (o->>'id')::uuid = pq.selected_option_id limit 1), false)
   where pq.attempt_id = p_id;
  select count(*), count(*) filter (where is_correct) into t, c from public.exam_attempt_questions where attempt_id = p_id;
  select * into a from public.exam_attempts where id = p_id;
  select * into e from public.exams where id = a.exam_id;
  v_score := round(c * e.total_marks::numeric / greatest(t, 1), 2);
  v_pct   := round(100.0 * c / greatest(t, 1), 2);
  update public.exam_attempts
     set status = p_status, total = t, correct = c, score = v_score, percentage = v_pct, passed = (v_pct >= e.pass_mark),
         submitted_at = case when p_status = 'auto_submitted' then least(a.deadline, now()) else now() end
   where id = p_id;
  perform private.exam_after_grade(p_id);
end $$;

-- lazy auto-submit: any function touching an attempt first closes it if its server deadline has passed
create function private.exam_finalize_if_expired(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.exam_attempts where id = p_id and status = 'in_progress' and now() >= deadline) then
    perform private.exam_grade(p_id, 'auto_submitted');
  end if;
end $$;

-- scheduled sweep (for pg_cron, NOT enabled anywhere): closes every expired open attempt. Idempotent. Not callable by API roles.
create function private.sweep_exam_attempts() returns int
language plpgsql security definer set search_path = '' as $$
declare x uuid; n int := 0;
begin
  for x in select id from public.exam_attempts where status = 'in_progress' and now() >= deadline order by deadline loop
    perform private.exam_grade(x, 'auto_submitted'); n := n + 1;
  end loop;
  return n;
end $$;

-- 5. Student functions ---------------------------------------------------------------------------------------------
-- The exams this student may see, with their own state. Never returns questions, answers or marks.
create function public.my_exams() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); r jsonb;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.sweep_exam_attempts_for(v_uid);
  select coalesce(jsonb_agg(x order by (x->>'start_at')::timestamptz desc), '[]'::jsonb) into r from (
    select jsonb_build_object(
      'id', e.id, 'title', e.title, 'description', e.description, 'instructions', e.instructions, 'status', e.status,
      'start_at', e.start_at, 'end_at', e.end_at, 'late_window_enabled', e.late_window_enabled, 'late_window_hours', e.late_window_hours,
      'late_end_at', case when e.late_window_enabled then e.end_at + make_interval(hours => e.late_window_hours) end,
      'duration_minutes', e.duration_minutes, 'total_marks', e.total_marks, 'pass_mark', e.pass_mark, 'release_at', e.release_at,
      'question_count', (select sum(question_count) from public.exam_courses where exam_id = e.id),
      'courses', coalesce((select jsonb_agg(c.code order by c.code) from public.exam_courses ec join public.courses c on c.id = ec.course_id where ec.exam_id = e.id), '[]'::jsonb),
      'server_now', now(), 'phase', private.exam_phase(e),
      'attempts_used', (select count(*) from public.exam_attempts a where a.exam_id = e.id and a.student_id = v_uid),
      'attempts_allowed', e.max_attempts + coalesce((select x.extra from public.exam_extra_attempts x where x.exam_id = e.id and x.student_id = v_uid), 0),
      'open_attempt', (select a.id from public.exam_attempts a where a.exam_id = e.id and a.student_id = v_uid and a.status = 'in_progress' and now() < a.deadline limit 1),
      'submitted', exists (select 1 from public.exam_attempts a where a.exam_id = e.id and a.student_id = v_uid and a.status <> 'in_progress')
    ) as x
    from public.exams e
    where e.status in ('published', 'cancelled') and private.exam_eligible_any(e.id, v_uid)
  ) y;
  return r;
end $$;

-- helper: like exam_eligible but also true for cancelled exams (so a student still sees that it was cancelled)
create function private.exam_eligible_any(p_exam uuid, p_student uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.exams e join public.profiles p on p.id = p_student and p.account_status = 'active'
     where e.id = p_exam and e.status in ('published', 'cancelled')
       and case when exists (select 1 from public.exam_eligibility x where x.exam_id = e.id)
                then exists (select 1 from public.exam_eligibility x where x.exam_id = e.id and x.student_id = p_student)
                else (e.department_id is null or e.department_id = p.department_id)
                 and (e.programme_id is null or e.programme_id = p.programme_id)
                 and (e.academic_level_id is null or e.academic_level_id = p.level_id)
                 and (e.semester_id is null or e.semester_id = p.semester_id) end);
$$;

-- close this student's expired open attempts (used by my_exams so "open attempt" is always truthful)
create function private.sweep_exam_attempts_for(p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare x uuid;
begin
  for x in select id from public.exam_attempts where student_id = p_student and status = 'in_progress' and now() >= deadline loop
    perform private.exam_grade(x, 'auto_submitted');
  end loop;
end $$;

create function public.get_exam_attempt(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); a public.exam_attempts; e public.exams; r jsonb; qs jsonb;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.exam_finalize_if_expired(p_id);
  select * into a from public.exam_attempts where id = p_id and student_id = v_uid;
  if not found then raise exception 'attempt_not_found' using errcode = 'P0002'; end if;
  select * into e from public.exams where id = a.exam_id;
  r := jsonb_build_object('id', a.id, 'status', a.status, 'exam', jsonb_build_object('id', e.id, 'title', e.title, 'instructions', e.instructions, 'total_marks', e.total_marks),
                          'started_at', a.started_at, 'deadline', a.deadline, 'server_now', now(), 'window', a.window_used,
                          'question_count', (select count(*) from public.exam_attempt_questions where attempt_id = a.id));
  if a.status = 'in_progress' then
    -- NO is_correct, NO explanation, NO marks
    select coalesce(jsonb_agg(jsonb_build_object('id', pq.question_id, 'position', pq.position, 'type', pq.snapshot->>'question_type', 'text', pq.snapshot->>'question_text',
             'marked', pq.marked_review, 'selected_option_id', pq.selected_option_id,
             'options', (select jsonb_agg(jsonb_build_object('id', o->>'id', 'label', o->>'label') order by array_position(pq.option_order, (o->>'id')::uuid))
                         from jsonb_array_elements(pq.snapshot->'options') o)) order by pq.position), '[]'::jsonb)
      into qs from public.exam_attempt_questions pq where pq.attempt_id = a.id;
    return r || jsonb_build_object('questions', qs);
  end if;
  -- closed: never any marks here. Results are only available through my_exam_results() after the release time.
  return r || jsonb_build_object('submitted_at', a.submitted_at, 'results_pending', true, 'release_at', e.release_at);
end $$;

create function public.start_exam(p_exam uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); e public.exams; v_phase text; v_used int; v_allowed int; v_open uuid; v_id uuid; v_deadline timestamptz; v_n int;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtext(p_exam::text || v_uid::text));
  select * into e from public.exams where id = p_exam;
  if not found or not private.exam_eligible(p_exam, v_uid) then raise exception 'exam_not_available' using errcode = '42501'; end if;
  -- an open attempt is resumed (after closing it if its time ran out); never a second one
  for v_open in select id from public.exam_attempts where exam_id = p_exam and student_id = v_uid and status = 'in_progress' loop
    perform private.exam_finalize_if_expired(v_open);
  end loop;
  select id into v_open from public.exam_attempts where exam_id = p_exam and student_id = v_uid and status = 'in_progress';
  if v_open is not null then return public.get_exam_attempt(v_open) || jsonb_build_object('resumed', true); end if;
  v_phase := private.exam_phase(e);
  if v_phase = 'before' then raise exception 'exam_not_started' using errcode = '55000'; end if;
  if v_phase = 'closed' then raise exception 'exam_closed' using errcode = '55000'; end if;
  select count(*) into v_used from public.exam_attempts where exam_id = p_exam and student_id = v_uid;
  v_allowed := e.max_attempts + coalesce((select x.extra from public.exam_extra_attempts x where x.exam_id = p_exam and x.student_id = v_uid), 0);
  if v_used >= v_allowed then raise exception 'attempts_exhausted' using errcode = '55000'; end if;
  v_deadline := least(now() + make_interval(mins => e.duration_minutes),
                      case when v_phase = 'main' then e.end_at else e.end_at + make_interval(hours => e.late_window_hours) end);
  insert into public.exam_attempts (exam_id, student_id, attempt_no, window_used, deadline) values (p_exam, v_uid, v_used + 1, v_phase, v_deadline) returning id into v_id;
  -- pick the configured number of questions per course: published, exam-usage, matching the student's programme/level/semester, with >= 2 options
  insert into public.exam_attempt_questions (attempt_id, question_id, position, option_order, snapshot)
  select v_id, s.qid,
         row_number() over (order by case when e.shuffle_questions then random() else s.rn0 end),
         (select array_agg(o.id order by case when e.shuffle_options then random() else o.position end) from public.question_options o where o.question_id = s.qid),
         (select jsonb_build_object('question_type', q.question_type, 'question_text', q.question_text, 'explanation', q.explanation, 'difficulty', q.difficulty, 'topic', q.topic, 'course_id', q.course_id,
                   'options', (select jsonb_agg(jsonb_build_object('id', o.id, 'label', o.label, 'is_correct', o.is_correct) order by o.position) from public.question_options o where o.question_id = q.id))
            from public.questions q where q.id = s.qid)
  from (
    select q.id as qid, ec.question_count as cnt, row_number() over (partition by ec.course_id order by random()) as rn,
           dense_rank() over (order by ec.course_id) * 100000 + row_number() over (partition by ec.course_id order by q.created_at, q.id) as rn0
      from public.exam_courses ec
      join public.questions q on q.course_id = ec.course_id and q.status = 'published' and q.usage in ('exam', 'both')
      join public.profiles p on p.id = v_uid
     where ec.exam_id = p_exam
       and (q.department_id is null or q.department_id = p.department_id)
       and (q.programme_id is null or q.programme_id = p.programme_id)
       and (q.academic_level_id is null or q.academic_level_id = p.level_id)
       and (q.semester_id is null or q.semester_id = p.semester_id)
       and (select count(*) from public.question_options o where o.question_id = q.id) >= 2
       and (select count(*) from public.question_options o where o.question_id = q.id and o.is_correct) = 1
  ) s where s.rn <= s.cnt;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'no_questions' using errcode = 'P0002'; end if;
  return public.get_exam_attempt(v_id);
end $$;

create function public.save_exam_answer(p_attempt uuid, p_question uuid, p_option uuid default null, p_marked boolean default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); a public.exam_attempts;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.exam_finalize_if_expired(p_attempt);
  select * into a from public.exam_attempts where id = p_attempt and student_id = v_uid;
  if not found then raise exception 'attempt_not_found' using errcode = 'P0002'; end if;
  -- closed attempts return a flag instead of raising, so the auto-submit above is committed
  if a.status <> 'in_progress' then return jsonb_build_object('ok', false, 'closed', true, 'status', a.status); end if;
  if not exists (select 1 from public.exam_attempt_questions where attempt_id = p_attempt and question_id = p_question) then raise exception 'question_not_in_attempt' using errcode = '22023'; end if;
  if p_option is not null and not exists (select 1 from public.exam_attempt_questions pq where pq.attempt_id = p_attempt and pq.question_id = p_question and p_option = any (pq.option_order)) then
    raise exception 'invalid_option' using errcode = '22023';
  end if;
  update public.exam_attempt_questions
     set selected_option_id = case when p_option is not null then p_option else selected_option_id end,
         answered_at = case when p_option is not null then now() else answered_at end,
         marked_review = coalesce(p_marked, marked_review)
   where attempt_id = p_attempt and question_id = p_question;
  return jsonb_build_object('ok', true, 'server_now', now(), 'deadline', a.deadline);
end $$;

create function public.clear_exam_answer(p_attempt uuid, p_question uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); a public.exam_attempts;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.exam_finalize_if_expired(p_attempt);
  select * into a from public.exam_attempts where id = p_attempt and student_id = v_uid;
  if not found then raise exception 'attempt_not_found' using errcode = 'P0002'; end if;
  if a.status <> 'in_progress' then return jsonb_build_object('ok', false, 'closed', true, 'status', a.status); end if;
  update public.exam_attempt_questions set selected_option_id = null, answered_at = null where attempt_id = p_attempt and question_id = p_question;
  return jsonb_build_object('ok', true);
end $$;

create function public.submit_exam(p_attempt uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); a public.exam_attempts;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.exam_finalize_if_expired(p_attempt);
  select * into a from public.exam_attempts where id = p_attempt and student_id = v_uid;
  if not found then raise exception 'attempt_not_found' using errcode = 'P0002'; end if;
  if a.status = 'in_progress' then perform private.exam_grade(p_attempt, 'submitted'); end if;
  return public.get_exam_attempt(p_attempt);
end $$;

-- the browser reports a tab/app switch; recorded for the admin as information only (capped, no automatic penalty)
create function public.exam_focus_lost(p_attempt uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  update public.exam_attempts set focus_losses = least(focus_losses + 1, 999) where id = p_attempt and student_id = v_uid and status = 'in_progress' and now() < deadline;
end $$;

-- 6. Admin functions -----------------------------------------------------------------------------------------------
-- p: {id?, title, description, instructions, department_id?, programme_id?, academic_level_id?, semester_id?, start_at, end_at, late_window_enabled, late_window_hours,
--     duration_minutes, total_marks, pass_mark, release_at, max_attempts, scoring_rule, shuffle_questions, shuffle_options, show_review,
--     courses:[{course_id, question_count}], student_emails?:[text]}   (status is changed only by admin_set_exam_status)
create function public.admin_save_exam(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid := nullif(p->>'id', '')::uuid; e public.exams; v_courses jsonb := coalesce(p->'courses', '[]'::jsonb); c jsonb; v_emails jsonb := p->'student_emails';
        em text; v_sid uuid; v_ids uuid[] := '{}'; v_has_attempts boolean := false; v_keep uuid[] := '{}';
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  v_has_attempts := v_id is not null and exists (select 1 from public.exam_attempts where exam_id = v_id);
  if not v_has_attempts then   -- once students have attempted, only the limited edit below applies and the course list is not touched
    if jsonb_typeof(v_courses) <> 'array' or jsonb_array_length(v_courses) = 0 then raise exception 'exam_needs_courses' using errcode = '22023'; end if;
  else
    v_courses := '[]'::jsonb;
  end if;
  for c in select * from jsonb_array_elements(v_courses) loop
    if nullif(c->>'course_id', '') is null or coalesce((c->>'question_count')::int, 0) < 1 then raise exception 'invalid_course_row' using errcode = '22023'; end if;
    if not exists (select 1 from public.courses where id = (c->>'course_id')::uuid) then raise exception 'course_not_found' using errcode = 'P0002'; end if;
    if (c->>'course_id')::uuid = any (v_keep) then raise exception 'duplicate_course' using errcode = '22023'; end if;
    v_keep := v_keep || (c->>'course_id')::uuid;
  end loop;
  if v_id is not null then
    select * into e from public.exams where id = v_id;
    if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  end if;
  if v_emails is not null and jsonb_typeof(v_emails) = 'array' then
    for em in select jsonb_array_elements_text(v_emails) loop
      select id into v_sid from public.profiles where lower(email) = lower(btrim(em));
      if v_sid is null then raise exception 'unknown_student_email: %', btrim(em) using errcode = 'P0002'; end if;
      v_ids := v_ids || v_sid;
    end loop;
  end if;
  if v_id is null then
    insert into public.exams (title, description, instructions, department_id, programme_id, academic_level_id, semester_id, start_at, end_at, late_window_enabled, late_window_hours,
           duration_minutes, total_marks, pass_mark, release_at, max_attempts, scoring_rule, shuffle_questions, shuffle_options, show_review, created_by)
    values (btrim(coalesce(p->>'title', '')), coalesce(p->>'description', ''), coalesce(p->>'instructions', ''), nullif(p->>'department_id', '')::uuid, nullif(p->>'programme_id', '')::uuid,
           nullif(p->>'academic_level_id', '')::uuid, nullif(p->>'semester_id', '')::uuid, (p->>'start_at')::timestamptz, (p->>'end_at')::timestamptz,
           coalesce((p->>'late_window_enabled')::boolean, true), coalesce((p->>'late_window_hours')::int, 24), coalesce((p->>'duration_minutes')::int, 60),
           coalesce((p->>'total_marks')::int, 100), coalesce((p->>'pass_mark')::int, 50), (p->>'release_at')::timestamptz, coalesce((p->>'max_attempts')::int, 1),
           coalesce(p->>'scoring_rule', 'best'), coalesce((p->>'shuffle_questions')::boolean, true), coalesce((p->>'shuffle_options')::boolean, true),
           coalesce((p->>'show_review')::boolean, false), (select auth.uid()))
    returning id into v_id;
  elsif v_has_attempts then
    -- once students have attempted the exam only these may change: title, description, instructions, result release time, answer review
    update public.exams set title = btrim(coalesce(p->>'title', title)), description = coalesce(p->>'description', description), instructions = coalesce(p->>'instructions', instructions),
           release_at = coalesce((p->>'release_at')::timestamptz, release_at), show_review = coalesce((p->>'show_review')::boolean, show_review) where id = v_id;
    perform private.exam_audit('exam_updated_limited', 'exam', v_id, '{}'::jsonb);
    return v_id;
  else
    update public.exams set title = btrim(coalesce(p->>'title', '')), description = coalesce(p->>'description', ''), instructions = coalesce(p->>'instructions', ''),
           department_id = nullif(p->>'department_id', '')::uuid, programme_id = nullif(p->>'programme_id', '')::uuid, academic_level_id = nullif(p->>'academic_level_id', '')::uuid,
           semester_id = nullif(p->>'semester_id', '')::uuid, start_at = (p->>'start_at')::timestamptz, end_at = (p->>'end_at')::timestamptz,
           late_window_enabled = coalesce((p->>'late_window_enabled')::boolean, true), late_window_hours = coalesce((p->>'late_window_hours')::int, 24),
           duration_minutes = coalesce((p->>'duration_minutes')::int, 60), total_marks = coalesce((p->>'total_marks')::int, 100), pass_mark = coalesce((p->>'pass_mark')::int, 50),
           release_at = (p->>'release_at')::timestamptz, max_attempts = coalesce((p->>'max_attempts')::int, 1), scoring_rule = coalesce(p->>'scoring_rule', 'best'),
           shuffle_questions = coalesce((p->>'shuffle_questions')::boolean, true), shuffle_options = coalesce((p->>'shuffle_options')::boolean, true),
           show_review = coalesce((p->>'show_review')::boolean, false)
     where id = v_id;
  end if;
  delete from public.exam_courses where exam_id = v_id and course_id <> all (v_keep);
  for c in select * from jsonb_array_elements(v_courses) loop
    insert into public.exam_courses (exam_id, course_id, question_count) values (v_id, (c->>'course_id')::uuid, (c->>'question_count')::int)
    on conflict (exam_id, course_id) do update set question_count = excluded.question_count;
  end loop;
  if v_emails is not null then
    delete from public.exam_eligibility where exam_id = v_id;
    insert into public.exam_eligibility (exam_id, student_id) select v_id, x from unnest(v_ids) x on conflict do nothing;
  end if;
  perform private.exam_audit(case when nullif(p->>'id', '') is null then 'exam_created' else 'exam_updated' end, 'exam', v_id, jsonb_build_object('title', p->>'title'));
  return v_id;
end $$;

-- published, exam-usage questions available per course (what the form shows so the admin can pick sensible counts)
create function public.admin_exam_question_pool() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('course_id', course_id, 'available', n)) from (
    select q.course_id, count(*) n from public.questions q
     where q.status = 'published' and q.usage in ('exam', 'both') and q.course_id is not null
       and (select count(*) from public.question_options o where o.question_id = q.id) >= 2
       and (select count(*) from public.question_options o where o.question_id = q.id and o.is_correct) = 1
     group by q.course_id) z), '[]'::jsonb);
end $$;

create function public.admin_set_exam_status(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.exams; x uuid; r record;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_status not in ('draft', 'published', 'cancelled') then raise exception 'invalid_status' using errcode = '22023'; end if;
  select * into e from public.exams where id = p_id;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  if p_status = 'published' then
    if e.status = 'cancelled' then raise exception 'exam_cancelled' using errcode = '55000'; end if;
    if private.exam_phase(e) = 'closed' then raise exception 'exam_already_ended' using errcode = '55000'; end if;
    for r in select ec.course_id, ec.question_count,
                    (select count(*) from public.questions q where q.course_id = ec.course_id and q.status = 'published' and q.usage in ('exam', 'both')
                        and (select count(*) from public.question_options o where o.question_id = q.id) >= 2
                        and (select count(*) from public.question_options o where o.question_id = q.id and o.is_correct) = 1) as available
               from public.exam_courses ec where ec.exam_id = p_id loop
      if r.available < r.question_count then raise exception 'not_enough_questions' using errcode = '23514'; end if;
    end loop;
    if not exists (select 1 from public.exam_courses where exam_id = p_id) then raise exception 'exam_needs_courses' using errcode = '22023'; end if;
  elsif p_status = 'draft' and exists (select 1 from public.exam_attempts where exam_id = p_id) then
    raise exception 'exam_has_attempts' using errcode = '23503';
  end if;
  update public.exams set status = p_status where id = p_id;
  if p_status = 'cancelled' then   -- close anything still running; a cancelled exam cannot be started
    for x in select id from public.exam_attempts where exam_id = p_id and status = 'in_progress' loop perform private.exam_grade(x, 'auto_submitted'); end loop;
  end if;
  perform private.exam_audit('exam_status', 'exam', p_id, jsonb_build_object('status', p_status));
end $$;

create function public.admin_delete_exam(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if exists (select 1 from public.exam_attempts where exam_id = p_id) then raise exception 'exam_has_attempts' using errcode = '23503'; end if;
  delete from public.exams where id = p_id;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  perform private.exam_audit('exam_deleted', 'exam', p_id, '{}'::jsonb);
end $$;

-- explicit permission for one student to sit an exam more than max_attempts times
create function public.admin_grant_extra_attempt(p_exam uuid, p_student_email text, p_extra int, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_sid uuid;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_extra is null or p_extra < 1 or p_extra > 10 then raise exception 'invalid_extra' using errcode = '22023'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'reason_required' using errcode = '22023'; end if;
  if not exists (select 1 from public.exams where id = p_exam) then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  select id into v_sid from public.profiles where lower(email) = lower(btrim(p_student_email));
  if v_sid is null then raise exception 'unknown_student_email' using errcode = 'P0002'; end if;
  insert into public.exam_extra_attempts (exam_id, student_id, extra, reason, granted_by) values (p_exam, v_sid, p_extra, btrim(p_reason), (select auth.uid()))
  on conflict (exam_id, student_id) do update set extra = excluded.extra, reason = excluded.reason, granted_by = excluded.granted_by, granted_at = now();
  perform private.exam_audit('extra_attempt', 'exam', p_exam, jsonb_build_object('student', v_sid, 'extra', p_extra, 'reason', btrim(p_reason)));
end $$;

-- 7. Stage 1 functions updated for questions.usage (exact Stage 1 versions are restored by the rollback) --------------
create or replace function private.eligible_questions(p_course uuid, p_difficulty text, p_topic text) returns setof uuid
language sql stable security definer set search_path = '' as $$
  select q.id
  from public.questions q join public.profiles p on p.id = (select auth.uid()) and p.account_status = 'active'
  where q.status = 'published' and q.usage in ('practice', 'both') and q.course_id = p_course
    and (q.department_id is null or q.department_id = p.department_id)
    and (q.programme_id is null or q.programme_id = p.programme_id)
    and (q.academic_level_id is null or q.academic_level_id = p.level_id)
    and (q.semester_id is null or q.semester_id = p.semester_id)
    and (p_difficulty is null or q.difficulty = p_difficulty)
    and (p_topic is null or lower(q.topic) = lower(p_topic))
    and (select count(*) from public.question_options o where o.question_id = q.id) >= 2;
$$;

create or replace function public.admin_save_question(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid := nullif(p->>'id', '')::uuid; v_type text := coalesce(p->>'question_type', 'mcq'); v_status text := coalesce(p->>'status', 'draft'); v_usage text := p->>'usage';
        v_course uuid := nullif(p->>'course_id', '')::uuid; v_dept uuid := nullif(p->>'department_id', '')::uuid; c public.courses;
        o jsonb; v_opts jsonb := coalesce(p->'options', '[]'::jsonb); v_n int; v_ok int; i int := 0; v_keep uuid[] := '{}'; v_oid uuid;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if v_type not in ('mcq', 'true_false') then raise exception 'invalid_type' using errcode = '22023'; end if;
  if v_status not in ('draft', 'published', 'archived') then raise exception 'invalid_status' using errcode = '22023'; end if;
  if v_usage is not null and v_usage not in ('practice', 'exam', 'both') then raise exception 'invalid_usage' using errcode = '22023'; end if;
  if jsonb_typeof(v_opts) <> 'array' then raise exception 'invalid_options' using errcode = '22023'; end if;
  if v_type = 'true_false' then
    select count(*) filter (where (x->>'is_correct')::boolean) into v_ok from jsonb_array_elements(v_opts) x;
    if jsonb_array_length(v_opts) <> 2 then raise exception 'true_false_needs_two_options' using errcode = '22023'; end if;
  end if;
  v_n := jsonb_array_length(v_opts);
  select count(*) filter (where coalesce((x->>'is_correct')::boolean, false)) into v_ok from jsonb_array_elements(v_opts) x;
  if v_n < 2 or v_n > 6 then raise exception 'options_2_to_6' using errcode = '22023'; end if;
  if v_ok <> 1 then raise exception 'exactly_one_correct' using errcode = '22023'; end if;
  if exists (select 1 from jsonb_array_elements(v_opts) x where char_length(btrim(coalesce(x->>'label', ''))) = 0) then raise exception 'empty_option' using errcode = '22023'; end if;
  if v_course is not null then
    select * into c from public.courses where id = v_course;
    if not found then raise exception 'course_not_found' using errcode = 'P0002'; end if;
    if v_dept is null and not c.applies_to_all then v_dept := c.department_id; end if;
  end if;
  if v_status = 'published' and v_course is null then raise exception 'publish_needs_course' using errcode = '23514'; end if;

  if v_id is null then
    insert into public.questions (question_type, question_text, explanation, difficulty, topic, course_id, department_id, programme_id, academic_level_id, semester_id, status, usage, created_by)
    values (v_type, btrim(coalesce(p->>'question_text', '')), coalesce(p->>'explanation', ''), coalesce(p->>'difficulty', 'medium'), btrim(coalesce(p->>'topic', '')), v_course, v_dept,
            nullif(p->>'programme_id', '')::uuid, nullif(p->>'academic_level_id', '')::uuid, nullif(p->>'semester_id', '')::uuid, 'draft', coalesce(v_usage, 'practice'), (select auth.uid()))
    returning id into v_id;
  else
    update public.questions set question_type = v_type, question_text = btrim(coalesce(p->>'question_text', '')), explanation = coalesce(p->>'explanation', ''),
           difficulty = coalesce(p->>'difficulty', 'medium'), topic = btrim(coalesce(p->>'topic', '')), course_id = v_course, department_id = v_dept,
           programme_id = nullif(p->>'programme_id', '')::uuid, academic_level_id = nullif(p->>'academic_level_id', '')::uuid, semester_id = nullif(p->>'semester_id', '')::uuid,
           status = 'draft', usage = coalesce(v_usage, usage)
     where id = v_id;
    if not found then raise exception 'question_not_found' using errcode = 'P0002'; end if;
  end if;
  -- options: update by id (keeps ids stable for old attempts), insert new, delete removed
  for o in select * from jsonb_array_elements(v_opts) loop
    i := i + 1;
    v_oid := nullif(o->>'id', '')::uuid;
    if v_oid is not null and exists (select 1 from public.question_options where id = v_oid and question_id = v_id) then
      update public.question_options set label = btrim(o->>'label'), is_correct = coalesce((o->>'is_correct')::boolean, false), position = i where id = v_oid;
    else
      insert into public.question_options (question_id, label, is_correct, position) values (v_id, btrim(o->>'label'), coalesce((o->>'is_correct')::boolean, false), i) returning id into v_oid;
    end if;
    v_keep := v_keep || v_oid;
  end loop;
  delete from public.question_options where question_id = v_id and id <> all (v_keep);
  update public.questions set status = v_status where id = v_id;
  perform private.cbt_audit(case when nullif(p->>'id', '') is null then 'question_created' else 'question_updated' end, 'question', v_id, jsonb_build_object('status', v_status, 'course_id', v_course));
  return v_id;
end $$;

create or replace function public.admin_delete_question(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if exists (select 1 from public.practice_attempt_questions where question_id = p_id) then raise exception 'question_in_use' using errcode = '23503'; end if;
  if exists (select 1 from public.exam_attempt_questions where question_id = p_id) then raise exception 'question_in_use' using errcode = '23503'; end if;
  delete from public.questions where id = p_id;
  if not found then raise exception 'question_not_found' using errcode = 'P0002'; end if;
  perform private.cbt_audit('question_deleted', 'question', p_id, '{}'::jsonb);
end $$;

-- 8. Grants: API roles may call only these functions; nothing here is callable by anon ----------------------------
do $$
declare f text;
begin
  foreach f in array array['my_exams()', 'get_exam_attempt(uuid)', 'start_exam(uuid)', 'save_exam_answer(uuid,uuid,uuid,boolean)', 'clear_exam_answer(uuid,uuid)',
    'submit_exam(uuid)', 'exam_focus_lost(uuid)', 'admin_save_exam(jsonb)', 'admin_exam_question_pool()', 'admin_set_exam_status(uuid,text)',
    'admin_delete_exam(uuid)', 'admin_grant_extra_attempt(uuid,text,int,text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
