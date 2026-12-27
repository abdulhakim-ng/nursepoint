-- NursePoint Academy - EVENT CENTER, Stage E4 - migration 0026 (winner collection from released exam results).
-- Adds ONLY new objects. Reads exam_results (never writes it). Requires 0001-0025. Rollback: supabase/rollback/0026_rollback.sql.
--
-- Flow: administrator picks a RELEASED exam and criteria (top N, or a minimum percentage) -> candidates are collected as a SNAPSHOT (competition ranking:
-- equal scores share a rank, 1,1,3) -> the administrator reviews, confirms or rejects every candidate -> confirms the run -> draft awards (E3) are prepared
-- for the confirmed candidates only. Nothing is published automatically. Students never see candidates, ranks or other students' results; a score reaches a
-- student only if an administrator switches "show score" on for that award.

create table public.event_winner_runs (
  id              uuid primary key default gen_random_uuid(),
  event_id        uuid not null references public.events (id) on delete cascade,
  exam_id         uuid not null references public.exams (id) on delete restrict,
  mode            text not null,
  top_n           int,
  min_percentage  numeric(5, 2),
  only_passed     boolean not null default true,
  status          text not null default 'review',
  candidate_count int not null default 0,
  created_by      uuid references auth.users (id) on delete set null,
  created_at      timestamptz not null default now(),
  confirmed_by    uuid references auth.users (id) on delete set null,
  confirmed_at    timestamptz,
  constraint evw_mode   check (mode in ('top_n', 'threshold')),
  constraint evw_status check (status in ('review', 'confirmed', 'cancelled')),
  constraint evw_top    check ((mode = 'top_n') = (top_n is not null) and (top_n is null or top_n between 1 and 100)),
  constraint evw_min    check ((mode = 'threshold') = (min_percentage is not null) and (min_percentage is null or min_percentage between 1 and 100)),
  constraint evw_conf   check (status <> 'confirmed' or confirmed_at is not null)
);
create index event_winner_runs_event_idx on public.event_winner_runs (event_id, created_at desc);

create table public.event_winner_candidates (
  id          uuid primary key default gen_random_uuid(),
  run_id      uuid not null references public.event_winner_runs (id) on delete cascade,
  event_id    uuid not null references public.events (id) on delete cascade,
  student_id  uuid not null references public.profiles (id) on delete cascade,
  rank        int not null,
  score       numeric(8, 2) not null,
  percentage  numeric(5, 2) not null,
  passed      boolean not null,
  decision    text not null default 'pending',
  decided_by  uuid references auth.users (id) on delete set null,
  decided_at  timestamptz,
  award_id    uuid references public.event_awards (id) on delete set null,
  constraint evwc_decision check (decision in ('pending', 'confirmed', 'rejected')),
  constraint evwc_unique unique (run_id, student_id)
);
create index event_winner_candidates_run_idx on public.event_winner_candidates (run_id, rank);
alter table public.event_winner_runs       enable row level security;
alter table public.event_winner_candidates enable row level security;
revoke all on public.event_winner_runs, public.event_winner_candidates from public, anon, authenticated;
grant select on public.event_winner_runs, public.event_winner_candidates to authenticated;   -- RLS: administrators only
create policy event_winner_runs_admin_select       on public.event_winner_runs       for select to authenticated using (public.is_admin());
create policy event_winner_candidates_admin_select on public.event_winner_candidates for select to authenticated using (public.is_admin());

-- released, published exams an administrator may collect winners from
create function public.admin_event_released_exams(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare ev public.events;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into ev from public.events where id = p_event;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'title', x.title, 'exam_date', x.start_at, 'results', (select count(*) from public.exam_results r where r.exam_id = x.id)) order by x.start_at desc)
                     from public.exams x where private.exam_released(x)), '[]'::jsonb);
end $$;

create function public.admin_event_collect_winners(p_event uuid, p_exam uuid, p_mode text, p_top_n int default null, p_min_percentage numeric default null, p_only_passed boolean default true) returns uuid
language plpgsql security definer set search_path = '' as $$
declare ev public.events; x public.exams; v_run uuid; v_n int;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_mode not in ('top_n', 'threshold') or (p_mode = 'top_n' and (p_top_n is null or p_top_n not between 1 and 100))
     or (p_mode = 'threshold' and (p_min_percentage is null or p_min_percentage not between 1 and 100)) then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into ev from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if ev.status = 'cancelled' then raise exception 'event_closed' using errcode = '55000'; end if;
  select * into x from public.exams where id = p_exam;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  if not private.exam_released(x) then raise exception 'exam_not_released' using errcode = '55000'; end if;   -- results must already be public under the normal release rule
  update public.event_winner_runs set status = 'cancelled' where event_id = p_event and exam_id = p_exam and status = 'review';   -- a new collection replaces an unfinished review
  insert into public.event_winner_runs (event_id, exam_id, mode, top_n, min_percentage, only_passed, created_by)
  values (p_event, p_exam, p_mode, case when p_mode = 'top_n' then p_top_n end, case when p_mode = 'threshold' then p_min_percentage end, coalesce(p_only_passed, true), (select auth.uid()))
  returning id into v_run;
  insert into public.event_winner_candidates (run_id, event_id, student_id, rank, score, percentage, passed)
  select v_run, p_event, q.student_id, q.rk, q.score, q.percentage, q.passed
    from (select r.student_id, r.score, r.percentage, r.passed, rank() over (order by r.percentage desc)::int rk
            from public.exam_results r join public.profiles p on p.id = r.student_id and p.account_status = 'active'
           where r.exam_id = p_exam and r.attempt_id is not null and (not coalesce(p_only_passed, true) or r.passed) and private.event_eligible(ev, r.student_id)) q
   where (p_mode = 'top_n' and q.rk <= p_top_n) or (p_mode = 'threshold' and q.percentage >= p_min_percentage)
   order by q.rk limit 200;
  get diagnostics v_n = row_count;
  update public.event_winner_runs set candidate_count = v_n where id = v_run;
  perform private.event_audit('winners_collected', p_event, jsonb_build_object('run_id', v_run, 'exam_id', p_exam, 'mode', p_mode, 'top_n', p_top_n, 'min_percentage', p_min_percentage,
    'only_passed', coalesce(p_only_passed, true), 'candidates', v_n));
  return v_run;
end $$;

create function public.admin_event_winner_runs(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.events where id = p_event) then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'exam_id', r.exam_id, 'exam_title', (select e.title from public.exams e where e.id = r.exam_id), 'mode', r.mode, 'top_n', r.top_n,
      'min_percentage', r.min_percentage, 'only_passed', r.only_passed, 'status', r.status, 'candidate_count', r.candidate_count, 'created_at', r.created_at, 'confirmed_at', r.confirmed_at,
      'pending', (select count(*) from public.event_winner_candidates c where c.run_id = r.id and c.decision = 'pending'),
      'confirmed', (select count(*) from public.event_winner_candidates c where c.run_id = r.id and c.decision = 'confirmed'),
      'prepared', (select count(*) from public.event_winner_candidates c where c.run_id = r.id and c.award_id is not null)) order by r.created_at desc)
    from public.event_winner_runs r where r.event_id = p_event), '[]'::jsonb);
end $$;

create function public.admin_event_winner_candidates(p_run uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.event_winner_runs where id = p_run) then raise exception 'run_not_found' using errcode = 'P0002'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'student_id', c.student_id, 'student_name', p.full_name, 'student_email', p.email, 'rank', c.rank, 'score', c.score,
      'percentage', c.percentage, 'passed', c.passed, 'decision', c.decision, 'award_id', c.award_id,
      'changed', coalesce((select r.percentage <> c.percentage from public.exam_results r where r.exam_id = (select exam_id from public.event_winner_runs where id = p_run) and r.student_id = c.student_id), true)) order by c.rank, p.full_name)
    from public.event_winner_candidates c join public.profiles p on p.id = c.student_id where c.run_id = p_run), '[]'::jsonb);
end $$;

create function public.admin_event_decide_candidate(p_candidate uuid, p_decision text) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.event_winner_candidates; r public.event_winner_runs;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_decision not in ('pending', 'confirmed', 'rejected') then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into c from public.event_winner_candidates where id = p_candidate for update;
  if not found then raise exception 'candidate_not_found' using errcode = 'P0002'; end if;
  select * into r from public.event_winner_runs where id = c.run_id for update;
  if r.status <> 'review' then raise exception 'run_not_in_review' using errcode = '55000'; end if;
  update public.event_winner_candidates set decision = p_decision, decided_by = (select auth.uid()), decided_at = case when p_decision = 'pending' then null else now() end where id = c.id;
end $$;

create function public.admin_event_confirm_run(p_run uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.event_winner_runs;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into r from public.event_winner_runs where id = p_run for update;
  if not found then raise exception 'run_not_found' using errcode = 'P0002'; end if;
  if r.status <> 'review' then raise exception 'run_not_in_review' using errcode = '55000'; end if;
  if exists (select 1 from public.event_winner_candidates where run_id = p_run and decision = 'pending') then raise exception 'pending_candidates' using errcode = '55000'; end if;
  if not exists (select 1 from public.event_winner_candidates where run_id = p_run and decision = 'confirmed') then raise exception 'no_confirmed_candidates' using errcode = '55000'; end if;
  update public.event_winner_runs set status = 'confirmed', confirmed_by = (select auth.uid()), confirmed_at = now() where id = p_run;
  perform private.event_audit('winners_confirmed', r.event_id, jsonb_build_object('run_id', p_run, 'exam_id', r.exam_id,
    'confirmed', (select coalesce(jsonb_agg(jsonb_build_object('student_id', student_id, 'rank', rank, 'percentage', percentage) order by rank), '[]'::jsonb) from public.event_winner_candidates where run_id = p_run and decision = 'confirmed'),
    'rejected', (select coalesce(jsonb_agg(student_id), '[]'::jsonb) from public.event_winner_candidates where run_id = p_run and decision = 'rejected')));
end $$;

-- draft awards for the CONFIRMED candidates of a confirmed run. Safe to repeat: a candidate that already has an award is skipped.
create function public.admin_event_prepare_winner_awards(p_run uuid, p_kind text default 'cbt_recognition', p_show_score boolean default false, p_name_mode text default 'full') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.event_winner_runs; ev public.events; c record; v_id uuid; v_created int := 0; v_existing int := 0; v_title text; v_exam text; v_cur numeric;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_kind not in ('cbt_recognition', 'recognition') or p_name_mode not in ('full', 'display', 'anonymous') then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into r from public.event_winner_runs where id = p_run for update;
  if not found then raise exception 'run_not_found' using errcode = 'P0002'; end if;
  if r.status <> 'confirmed' then raise exception 'run_not_confirmed' using errcode = '55000'; end if;
  select * into ev from public.events where id = r.event_id for share;
  if ev.status not in ('scheduled', 'live') then raise exception 'event_closed' using errcode = '55000'; end if;
  select title into v_exam from public.exams where id = r.exam_id;
  for c in select * from public.event_winner_candidates where run_id = p_run and decision = 'confirmed' order by rank loop
    if c.award_id is not null then v_existing := v_existing + 1; continue; end if;
    select percentage into v_cur from public.exam_results where exam_id = r.exam_id and student_id = c.student_id;
    if v_cur is distinct from c.percentage then raise exception 'results_changed' using errcode = '55000'; end if;   -- a result was corrected after collection: collect again
    v_title := left('Position ' || c.rank || ': ' || v_exam, 120);
    insert into public.event_awards (event_id, student_id, kind, title, reason, exam_id, position, show_score, score_percentage, name_mode, created_by)
    values (r.event_id, c.student_id, p_kind, v_title, 'Ranked ' || c.rank || ' in ' || v_exam, r.exam_id, c.rank, coalesce(p_show_score, false), c.percentage, p_name_mode, (select auth.uid()))
    on conflict do nothing returning id into v_id;
    if v_id is null then
      select id into v_id from public.event_awards where event_id = r.event_id and student_id = c.student_id and kind = p_kind and exam_id = r.exam_id and lower(btrim(title)) = lower(btrim(v_title)) and status <> 'revoked';
      v_existing := v_existing + 1;
    else v_created := v_created + 1; end if;
    update public.event_winner_candidates set award_id = v_id where id = c.id;
    v_id := null;
  end loop;
  perform private.event_audit('winner_awards_prepared', r.event_id, jsonb_build_object('run_id', p_run, 'created', v_created, 'existing', v_existing, 'kind', p_kind, 'show_score', coalesce(p_show_score, false)));
  return jsonb_build_object('created', v_created, 'existing', v_existing);
end $$;

revoke all on function public.admin_event_released_exams(uuid), public.admin_event_collect_winners(uuid, uuid, text, int, numeric, boolean), public.admin_event_winner_runs(uuid),
  public.admin_event_winner_candidates(uuid), public.admin_event_decide_candidate(uuid, text), public.admin_event_confirm_run(uuid),
  public.admin_event_prepare_winner_awards(uuid, text, boolean, text) from public, anon, authenticated;
grant execute on function public.admin_event_released_exams(uuid), public.admin_event_collect_winners(uuid, uuid, text, int, numeric, boolean), public.admin_event_winner_runs(uuid),
  public.admin_event_winner_candidates(uuid), public.admin_event_decide_candidate(uuid, text), public.admin_event_confirm_run(uuid),
  public.admin_event_prepare_winner_awards(uuid, text, boolean, text) to authenticated;
