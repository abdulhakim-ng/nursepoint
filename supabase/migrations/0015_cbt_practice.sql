-- NursePoint Academy - Stage 1 - migration 0015: CBT Practice and Question Bank.
-- Reuses: profiles (department/programme/level/semester), courses + course_visible_to_me(), is_admin(), is_active_student().
-- No payment structures. Students NEVER read question_options / questions directly: they use SECURITY DEFINER functions that
-- never return an answer key before an attempt is submitted. Rollback: supabase/rollback/0015_rollback.sql

-- 1. Question bank -------------------------------------------------------------------------------------------------
create table public.questions (
  id                uuid primary key default gen_random_uuid(),
  question_type     text not null default 'mcq',
  question_text     text not null,
  explanation       text not null default '',
  difficulty        text not null default 'medium',
  topic             text not null default '',
  course_id         uuid references public.courses (id) on delete restrict,
  department_id     uuid references public.departments (id) on delete restrict,   -- null = all departments
  programme_id      uuid references public.programmes (id) on delete restrict,
  academic_level_id uuid references public.academic_levels (id) on delete restrict,
  semester_id       uuid references public.semesters (id) on delete restrict,
  status            text not null default 'draft',
  created_by        uuid references auth.users (id) on delete set null,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint q_type       check (question_type in ('mcq', 'true_false')),
  constraint q_difficulty check (difficulty in ('easy', 'medium', 'hard')),
  constraint q_status     check (status in ('draft', 'published', 'archived')),
  constraint q_text_len   check (char_length(btrim(question_text)) between 5 and 2000),
  constraint q_expl_len   check (char_length(explanation) <= 4000),
  constraint q_topic_len  check (char_length(topic) <= 120),
  constraint q_publish_course check (status <> 'published' or course_id is not null)
);
create index questions_course_status_idx on public.questions (course_id, status);
create index questions_status_idx on public.questions (status);

create table public.question_options (
  id          uuid primary key default gen_random_uuid(),
  question_id uuid not null references public.questions (id) on delete cascade,
  label       text not null,
  is_correct  boolean not null default false,
  position    int not null default 0,
  constraint qo_label_len check (char_length(btrim(label)) between 1 and 500)
);
create index question_options_q_idx on public.question_options (question_id);

-- academic chain guard: programme belongs to department, level to programme, semester to level (same rules as profiles/courses)
create function private.questions_guard() returns trigger
language plpgsql set search_path = '' as $$
declare v_dept uuid; v_prog uuid; v_level uuid;
begin
  new.updated_at := now();
  if new.programme_id is not null then
    select department_id into v_dept from public.programmes where id = new.programme_id;
    if new.department_id is null or v_dept is distinct from new.department_id then raise exception 'programme_department_mismatch' using errcode = '23514'; end if;
  end if;
  if new.academic_level_id is not null then
    select programme_id into v_prog from public.academic_levels where id = new.academic_level_id;
    if new.programme_id is null or v_prog is distinct from new.programme_id then raise exception 'level_programme_mismatch' using errcode = '23514'; end if;
  end if;
  if new.semester_id is not null then
    select level_id into v_level from public.semesters where id = new.semester_id;
    if new.academic_level_id is null or v_level is distinct from new.academic_level_id then raise exception 'semester_level_mismatch' using errcode = '23514'; end if;
  end if;
  return new;
end $$;
create trigger questions_guard before insert or update on public.questions for each row execute function private.questions_guard();

-- 2. Practice settings (one global default row + optional per-course rows) ----------------------------------------
create table public.practice_settings (
  id                      uuid primary key default gen_random_uuid(),
  course_id               uuid unique references public.courses (id) on delete cascade,   -- null = global default
  enabled                 boolean not null default true,
  max_questions           int not null default 20,
  duration_minutes        int not null default 30,
  pass_mark               int not null default 50,
  max_attempts            int,                                   -- null = unlimited (default)
  allow_difficulty_choice boolean not null default true,
  show_results            boolean not null default true,
  show_answers            boolean not null default true,
  show_explanations       boolean not null default true,
  updated_at              timestamptz not null default now(),
  constraint ps_max_q    check (max_questions between 1 and 200),
  constraint ps_duration check (duration_minutes between 1 and 300),
  constraint ps_pass     check (pass_mark between 1 and 100),
  constraint ps_attempts check (max_attempts is null or max_attempts between 1 and 1000)
);
create unique index practice_settings_one_global on public.practice_settings ((true)) where course_id is null;
insert into public.practice_settings (course_id) values (null);

-- 3. Attempts -------------------------------------------------------------------------------------------------------
create table public.practice_attempts (
  id                uuid primary key default gen_random_uuid(),
  student_id        uuid not null references public.profiles (id) on delete cascade,
  course_id         uuid not null references public.courses (id) on delete restrict,
  difficulty        text,
  topic             text,
  duration_minutes  int not null,
  pass_mark         int not null,
  show_results      boolean not null,
  show_answers      boolean not null,
  show_explanations boolean not null,
  started_at        timestamptz not null default now(),
  deadline          timestamptz not null,
  submitted_at      timestamptz,
  status            text not null default 'in_progress',
  total             int,
  correct           int,
  score_pct         numeric(5, 2),
  passed            boolean,
  constraint pa_status check (status in ('in_progress', 'submitted', 'expired'))
);
create index practice_attempts_student_idx on public.practice_attempts (student_id, course_id, started_at desc);
create unique index practice_one_open_attempt on public.practice_attempts (student_id, course_id) where status = 'in_progress';

create table public.practice_attempt_questions (
  attempt_id         uuid not null references public.practice_attempts (id) on delete cascade,
  question_id        uuid not null references public.questions (id) on delete restrict,
  position           int not null,
  option_order       uuid[] not null,
  selected_option_id uuid,
  marked_review      boolean not null default false,
  answered_at        timestamptz,
  is_correct         boolean,
  -- frozen copy of the question exactly as the student received it (text, options + which is correct, explanation, difficulty, topic).
  -- Reviews and marking read ONLY this, so later admin edits, archiving or option changes never alter a past attempt.
  snapshot           jsonb not null,
  primary key (attempt_id, question_id)
);
create index pa_questions_q_idx on public.practice_attempt_questions (question_id);

create table public.cbt_audit_log (
  id         bigint generated always as identity primary key,
  admin_id   uuid,
  action     text not null,
  entity     text not null,
  entity_id  uuid,
  detail     jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- 4. Privileges and RLS (deny by default; ALL writes go through functions) ------------------------------------------
alter table public.questions                enable row level security;
alter table public.question_options         enable row level security;
alter table public.practice_settings        enable row level security;
alter table public.practice_attempts        enable row level security;
alter table public.practice_attempt_questions enable row level security;
alter table public.cbt_audit_log            enable row level security;
revoke all on public.questions, public.question_options, public.practice_settings, public.practice_attempts,
              public.practice_attempt_questions, public.cbt_audit_log from public, anon, authenticated;

grant select on public.questions, public.question_options, public.practice_attempts, public.practice_attempt_questions, public.cbt_audit_log to authenticated;
grant select, insert, update, delete on public.practice_settings to authenticated;
create policy questions_admin_select  on public.questions                 for select to authenticated using (public.is_admin());
create policy qoptions_admin_select   on public.question_options          for select to authenticated using (public.is_admin());
create policy attempts_admin_select   on public.practice_attempts         for select to authenticated using (public.is_admin());
create policy paq_admin_select        on public.practice_attempt_questions for select to authenticated using (public.is_admin());
create policy cbt_audit_admin_select  on public.cbt_audit_log             for select to authenticated using (public.is_admin());
create policy psettings_admin_select  on public.practice_settings for select to authenticated using (public.is_admin());
create policy psettings_admin_insert  on public.practice_settings for insert to authenticated with check (public.is_admin() and course_id is not null);
create policy psettings_admin_update  on public.practice_settings for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy psettings_admin_delete  on public.practice_settings for delete to authenticated using (public.is_admin() and course_id is not null);
-- students have NO direct table access at all (answer keys, other students' attempts, settings are reached only via functions)

-- audit helper + settings audit trigger
create function private.cbt_audit(p_action text, p_entity text, p_id uuid, p_detail jsonb) returns void
language sql set search_path = '' as $$
  insert into public.cbt_audit_log (admin_id, action, entity, entity_id, detail) values ((select auth.uid()), p_action, p_entity, p_id, coalesce(p_detail, '{}'::jsonb));
$$;
create function private.psettings_audit() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.updated_at := now();
  perform private.cbt_audit('settings_saved', 'practice_settings', new.id, to_jsonb(new));
  return new;
end $$;
create trigger psettings_audit before insert or update on public.practice_settings for each row execute function private.psettings_audit();

-- 5. Helpers -------------------------------------------------------------------------------------------------------
create function private.practice_cfg(p_course uuid) returns public.practice_settings
language sql stable security definer set search_path = '' as $$
  select s.* from public.practice_settings s where s.course_id = p_course
  union all
  select s.* from public.practice_settings s where s.course_id is null
  order by course_id nulls last limit 1;
$$;

-- ids of published questions the CURRENT student may practise for a course (department, programme, level, semester respected)
create function private.eligible_questions(p_course uuid, p_difficulty text, p_topic text) returns setof uuid
language sql stable security definer set search_path = '' as $$
  select q.id
  from public.questions q join public.profiles p on p.id = (select auth.uid()) and p.account_status = 'active'
  where q.status = 'published' and q.course_id = p_course
    and (q.department_id is null or q.department_id = p.department_id)
    and (q.programme_id is null or q.programme_id = p.programme_id)
    and (q.academic_level_id is null or q.academic_level_id = p.level_id)
    and (q.semester_id is null or q.semester_id = p.semester_id)
    and (p_difficulty is null or q.difficulty = p_difficulty)
    and (p_topic is null or lower(q.topic) = lower(p_topic))
    and (select count(*) from public.question_options o where o.question_id = q.id) >= 2;
$$;

-- server-side marking (the ONLY place marks are computed)
create function private.grade_attempt(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare t int; c int; a public.practice_attempts;
begin
  update public.practice_attempt_questions pq
     set is_correct = coalesce((select (o->>'is_correct')::boolean from jsonb_array_elements(pq.snapshot->'options') o where (o->>'id')::uuid = pq.selected_option_id limit 1), false)
   where pq.attempt_id = p_id;
  select count(*), count(*) filter (where is_correct) into t, c from public.practice_attempt_questions where attempt_id = p_id;
  select * into a from public.practice_attempts where id = p_id;
  update public.practice_attempts
     set status = p_status, total = t, correct = c, score_pct = round(100.0 * c / greatest(t, 1), 2),
         passed = (round(100.0 * c / greatest(t, 1), 2) >= a.pass_mark),
         submitted_at = case when p_status = 'expired' then a.deadline else now() end
   where id = p_id;
end $$;

-- lazy auto-submit: any function that touches an attempt first closes it if its server deadline passed
create function private.finalize_if_expired(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.practice_attempts where id = p_id and status = 'in_progress' and now() >= deadline) then
    perform private.grade_attempt(p_id, 'expired');
  end if;
end $$;

-- 6. Student functions ---------------------------------------------------------------------------------------------
-- Courses the student may practise, with question counts and the effective rules.
create function public.practice_catalog() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); r jsonb;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select coalesce(jsonb_agg(x order by x->>'title'), '[]'::jsonb) into r from (
    select jsonb_build_object(
      'course_id', c.id, 'code', c.code, 'title', c.title,
      'question_count', (select count(*) from private.eligible_questions(c.id, null, null)),
      'easy',   (select count(*) from private.eligible_questions(c.id, 'easy', null)),
      'medium', (select count(*) from private.eligible_questions(c.id, 'medium', null)),
      'hard',   (select count(*) from private.eligible_questions(c.id, 'hard', null)),
      'topics', coalesce((select jsonb_agg(distinct q.topic) from public.questions q where q.id in (select private.eligible_questions(c.id, null, null)) and q.topic <> ''), '[]'::jsonb),
      'attempts_used', (select count(*) from public.practice_attempts a where a.student_id = v_uid and a.course_id = c.id),
      'open_attempt', (select a.id from public.practice_attempts a where a.student_id = v_uid and a.course_id = c.id and a.status = 'in_progress' and now() < a.deadline limit 1),
      'rules', (select jsonb_build_object('enabled', s.enabled, 'max_questions', s.max_questions, 'duration_minutes', s.duration_minutes, 'pass_mark', s.pass_mark,
                 'max_attempts', s.max_attempts, 'allow_difficulty_choice', s.allow_difficulty_choice, 'show_results', s.show_results)
                from private.practice_cfg(c.id) s)) as x
    from public.courses c
    where c.status = 'published' and public.course_visible_to_me(c)
      and exists (select 1 from private.eligible_questions(c.id, null, null))
  ) y;
  return r;
end $$;

create function public.get_practice_attempt(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); a public.practice_attempts; r jsonb; qs jsonb; v_course jsonb;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.finalize_if_expired(p_id);
  select * into a from public.practice_attempts where id = p_id and student_id = v_uid;
  if not found then raise exception 'attempt_not_found' using errcode = 'P0002'; end if;
  select jsonb_build_object('code', c.code, 'title', c.title) into v_course from public.courses c where c.id = a.course_id;
  r := jsonb_build_object('id', a.id, 'status', a.status, 'course', v_course, 'started_at', a.started_at, 'deadline', a.deadline, 'server_now', now(),
                          'duration_minutes', a.duration_minutes, 'pass_mark', a.pass_mark, 'difficulty', a.difficulty, 'topic', a.topic,
                          'question_count', (select count(*) from public.practice_attempt_questions where attempt_id = a.id));
  if a.status = 'in_progress' then
    -- NO is_correct, NO explanation here
    select coalesce(jsonb_agg(jsonb_build_object('id', pq.question_id, 'position', pq.position, 'type', pq.snapshot->>'question_type', 'text', pq.snapshot->>'question_text', 'difficulty', pq.snapshot->>'difficulty',
             'marked', pq.marked_review, 'selected_option_id', pq.selected_option_id,
             'options', (select jsonb_agg(jsonb_build_object('id', o->>'id', 'label', o->>'label') order by array_position(pq.option_order, (o->>'id')::uuid))
                         from jsonb_array_elements(pq.snapshot->'options') o)) order by pq.position), '[]'::jsonb)
      into qs from public.practice_attempt_questions pq where pq.attempt_id = a.id;
    return r || jsonb_build_object('questions', qs);
  end if;
  if a.show_results then
    r := r || jsonb_build_object('total', a.total, 'correct', a.correct, 'incorrect', a.total - a.correct, 'score_pct', a.score_pct, 'passed', a.passed, 'submitted_at', a.submitted_at);
  else
    r := r || jsonb_build_object('results_hidden', true, 'submitted_at', a.submitted_at);
  end if;
  if a.show_results and a.show_answers then
    select coalesce(jsonb_agg(jsonb_build_object('id', pq.question_id, 'position', pq.position, 'text', pq.snapshot->>'question_text', 'is_correct', pq.is_correct, 'selected_option_id', pq.selected_option_id,
             'explanation', case when a.show_explanations then pq.snapshot->>'explanation' else null end,
             'options', (select jsonb_agg(jsonb_build_object('id', o->>'id', 'label', o->>'label', 'is_correct', (o->>'is_correct')::boolean) order by array_position(pq.option_order, (o->>'id')::uuid))
                         from jsonb_array_elements(pq.snapshot->'options') o)) order by pq.position), '[]'::jsonb)
      into qs from public.practice_attempt_questions pq where pq.attempt_id = a.id;
    r := r || jsonb_build_object('review', qs);
  end if;
  return r;
end $$;

create function public.start_practice(p_course uuid, p_count int default null, p_difficulty text default null, p_topic text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); c public.courses; s public.practice_settings; v_id uuid; n int; v_diff text; v_topic text; v_open uuid; v_used int;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into c from public.courses where id = p_course and status = 'published';
  if not found or not public.course_visible_to_me(c) then raise exception 'course_not_available' using errcode = '42501'; end if;
  s := private.practice_cfg(p_course);
  if not s.enabled then raise exception 'practice_disabled' using errcode = '55000'; end if;
  -- close any expired attempt first, then resume an open one instead of starting a second
  for v_open in select id from public.practice_attempts where student_id = v_uid and course_id = p_course and status = 'in_progress' loop
    perform private.finalize_if_expired(v_open);
  end loop;
  select id into v_open from public.practice_attempts where student_id = v_uid and course_id = p_course and status = 'in_progress';
  if v_open is not null then return public.get_practice_attempt(v_open) || jsonb_build_object('resumed', true); end if;
  select count(*) into v_used from public.practice_attempts where student_id = v_uid and course_id = p_course;
  if s.max_attempts is not null and v_used >= s.max_attempts then raise exception 'attempt_limit_reached' using errcode = '55000'; end if;
  n := least(coalesce(p_count, s.max_questions), s.max_questions);
  if n < 1 then raise exception 'invalid_count' using errcode = '22023'; end if;
  v_diff  := case when s.allow_difficulty_choice and p_difficulty in ('easy', 'medium', 'hard') then p_difficulty else null end;
  v_topic := nullif(btrim(coalesce(p_topic, '')), '');
  if not exists (select 1 from private.eligible_questions(p_course, v_diff, v_topic)) then raise exception 'no_questions' using errcode = 'P0002'; end if;
  insert into public.practice_attempts (student_id, course_id, difficulty, topic, duration_minutes, pass_mark, show_results, show_answers, show_explanations, deadline)
  values (v_uid, p_course, v_diff, v_topic, s.duration_minutes, s.pass_mark, s.show_results, s.show_answers, s.show_explanations, now() + make_interval(mins => s.duration_minutes))
  returning id into v_id;
  insert into public.practice_attempt_questions (attempt_id, question_id, position, option_order, snapshot)
  select v_id, e.id, row_number() over (order by random()),
         (select array_agg(o.id order by random()) from public.question_options o where o.question_id = e.id),
         (select jsonb_build_object('question_type', q.question_type, 'question_text', q.question_text, 'explanation', q.explanation, 'difficulty', q.difficulty, 'topic', q.topic,
                   'options', (select jsonb_agg(jsonb_build_object('id', o.id, 'label', o.label, 'is_correct', o.is_correct) order by o.position) from public.question_options o where o.question_id = q.id))
            from public.questions q where q.id = e.id)
  from (select id from private.eligible_questions(p_course, v_diff, v_topic) as id order by random() limit n) e(id);
  return public.get_practice_attempt(v_id);
end $$;

create function public.save_practice_answer(p_attempt uuid, p_question uuid, p_option uuid default null, p_marked boolean default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); a public.practice_attempts;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.finalize_if_expired(p_attempt);
  select * into a from public.practice_attempts where id = p_attempt and student_id = v_uid;
  if not found then raise exception 'attempt_not_found' using errcode = 'P0002'; end if;
  -- closed attempts return a flag instead of raising, so that the auto-submit performed above is committed
  if a.status <> 'in_progress' then return jsonb_build_object('ok', false, 'closed', true, 'status', a.status); end if;
  if not exists (select 1 from public.practice_attempt_questions where attempt_id = p_attempt and question_id = p_question) then raise exception 'question_not_in_attempt' using errcode = '22023'; end if;
  if p_option is not null and not exists (select 1 from public.practice_attempt_questions pq where pq.attempt_id = p_attempt and pq.question_id = p_question and p_option = any (pq.option_order)) then
    raise exception 'invalid_option' using errcode = '22023';
  end if;
  update public.practice_attempt_questions
     set selected_option_id = case when p_option is not null then p_option else selected_option_id end,
         answered_at = case when p_option is not null then now() else answered_at end,
         marked_review = coalesce(p_marked, marked_review)
   where attempt_id = p_attempt and question_id = p_question;
  return jsonb_build_object('ok', true, 'server_now', now(), 'deadline', a.deadline);
end $$;

create function public.clear_practice_answer(p_attempt uuid, p_question uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); a public.practice_attempts;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.finalize_if_expired(p_attempt);
  select * into a from public.practice_attempts where id = p_attempt and student_id = v_uid;
  if not found then raise exception 'attempt_not_found' using errcode = 'P0002'; end if;
  -- closed attempts return a flag instead of raising, so that the auto-submit performed above is committed
  if a.status <> 'in_progress' then return jsonb_build_object('ok', false, 'closed', true, 'status', a.status); end if;
  update public.practice_attempt_questions set selected_option_id = null, answered_at = null where attempt_id = p_attempt and question_id = p_question;
  return jsonb_build_object('ok', true);
end $$;

create function public.submit_practice(p_attempt uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); a public.practice_attempts;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.finalize_if_expired(p_attempt);
  select * into a from public.practice_attempts where id = p_attempt and student_id = v_uid;
  if not found then raise exception 'attempt_not_found' using errcode = 'P0002'; end if;
  if a.status = 'in_progress' then perform private.grade_attempt(p_attempt, 'submitted'); end if;
  return public.get_practice_attempt(p_attempt);
end $$;

create function public.my_practice_history() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); r jsonb; x uuid;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  for x in select id from public.practice_attempts where student_id = v_uid and status = 'in_progress' loop perform private.finalize_if_expired(x); end loop;
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'course', c.code || ' - ' || c.title, 'started_at', a.started_at, 'status', a.status,
           'total', a.total, 'correct', case when a.show_results then a.correct end, 'score_pct', case when a.show_results then a.score_pct end,
           'passed', case when a.show_results then a.passed end) order by a.started_at desc), '[]'::jsonb)
    into r from (select * from public.practice_attempts where student_id = v_uid order by started_at desc limit 50) a join public.courses c on c.id = a.course_id;
  return r;
end $$;

-- 7. Admin functions (the only way to write questions) -------------------------------------------------------------
-- p: {id?, question_type, question_text, explanation, difficulty, topic, course_id, department_id?, programme_id?, academic_level_id?, semester_id?,
--     status, options:[{id?, label, is_correct}]}.  Saves the question and its options atomically.
create function public.admin_save_question(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid := nullif(p->>'id', '')::uuid; v_type text := coalesce(p->>'question_type', 'mcq'); v_status text := coalesce(p->>'status', 'draft');
        v_course uuid := nullif(p->>'course_id', '')::uuid; v_dept uuid := nullif(p->>'department_id', '')::uuid; c public.courses;
        o jsonb; v_opts jsonb := coalesce(p->'options', '[]'::jsonb); v_n int; v_ok int; i int := 0; v_keep uuid[] := '{}'; v_oid uuid;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if v_type not in ('mcq', 'true_false') then raise exception 'invalid_type' using errcode = '22023'; end if;
  if v_status not in ('draft', 'published', 'archived') then raise exception 'invalid_status' using errcode = '22023'; end if;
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
    insert into public.questions (question_type, question_text, explanation, difficulty, topic, course_id, department_id, programme_id, academic_level_id, semester_id, status, created_by)
    values (v_type, btrim(coalesce(p->>'question_text', '')), coalesce(p->>'explanation', ''), coalesce(p->>'difficulty', 'medium'), btrim(coalesce(p->>'topic', '')), v_course, v_dept,
            nullif(p->>'programme_id', '')::uuid, nullif(p->>'academic_level_id', '')::uuid, nullif(p->>'semester_id', '')::uuid, 'draft', (select auth.uid()))
    returning id into v_id;
  else
    update public.questions set question_type = v_type, question_text = btrim(coalesce(p->>'question_text', '')), explanation = coalesce(p->>'explanation', ''),
           difficulty = coalesce(p->>'difficulty', 'medium'), topic = btrim(coalesce(p->>'topic', '')), course_id = v_course, department_id = v_dept,
           programme_id = nullif(p->>'programme_id', '')::uuid, academic_level_id = nullif(p->>'academic_level_id', '')::uuid, semester_id = nullif(p->>'semester_id', '')::uuid,
           status = 'draft'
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

create function public.admin_set_question_status(p_ids uuid[], p_status text) returns int
language plpgsql security definer set search_path = '' as $$
declare v_n int;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_status not in ('draft', 'published', 'archived') then raise exception 'invalid_status' using errcode = '22023'; end if;
  if p_status = 'published' and exists (
       select 1 from public.questions q where q.id = any (p_ids) and (q.course_id is null
         or (select count(*) from public.question_options o where o.question_id = q.id) < 2
         or (select count(*) from public.question_options o where o.question_id = q.id and o.is_correct) <> 1)) then
    raise exception 'question_not_ready' using errcode = '23514';
  end if;
  update public.questions set status = p_status where id = any (p_ids);
  get diagnostics v_n = row_count;
  perform private.cbt_audit('question_status', 'question', null, jsonb_build_object('status', p_status, 'count', v_n, 'ids', to_jsonb(p_ids)));
  return v_n;
end $$;

create function public.admin_delete_question(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if exists (select 1 from public.practice_attempt_questions where question_id = p_id) then raise exception 'question_in_use' using errcode = '23503'; end if;
  delete from public.questions where id = p_id;
  if not found then raise exception 'question_not_found' using errcode = 'P0002'; end if;
  perform private.cbt_audit('question_deleted', 'question', p_id, '{}'::jsonb);
end $$;

create function public.admin_cbt_stats() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return jsonb_build_object(
    'questions',  (select count(*) from public.questions),
    'published',  (select count(*) from public.questions where status = 'published'),
    'draft',      (select count(*) from public.questions where status = 'draft'),
    'archived',   (select count(*) from public.questions where status = 'archived'),
    'attempts',   (select count(*) from public.practice_attempts),
    'completed',  (select count(*) from public.practice_attempts where status <> 'in_progress'),
    'passed',     (select count(*) from public.practice_attempts where passed),
    'average_score', (select coalesce(round(avg(score_pct), 1), 0) from public.practice_attempts where status <> 'in_progress'));
end $$;

do $$
declare f text;
begin
  foreach f in array array['practice_catalog()', 'get_practice_attempt(uuid)', 'start_practice(uuid,int,text,text)', 'save_practice_answer(uuid,uuid,uuid,boolean)',
    'clear_practice_answer(uuid,uuid)', 'submit_practice(uuid)', 'my_practice_history()', 'admin_save_question(jsonb)', 'admin_set_question_status(uuid[],text)',
    'admin_delete_question(uuid)', 'admin_cbt_stats()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
