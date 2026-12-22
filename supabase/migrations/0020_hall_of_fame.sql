-- NursePoint Academy - Stage 3 - migration 0020: Hall of Fame.
-- The ranking is computed live from exam_results (one row per exam + student, already holding the counting attempt and any audited admin correction),
-- so nothing is copied and nothing can drift. Only: released + published-by-admin exams, passed students, active accounts, not hidden by an admin.
-- Public access is read-only through hall_of_fame(); student names are shown only as the admin configured per exam (default: anonymous identifiers).
-- Scores are never editable here (corrections stay in admin_correct_result). Requires 0016-0019. Rollback: supabase/rollback/0020_rollback.sql.

alter table public.exams
  add column hof_enabled   boolean not null default false,
  add column hof_published boolean not null default false,
  add column hof_top_n     int     not null default 10,
  add column hof_name_mode text    not null default 'anonymous',
  add constraint ex_hof_top  check (hof_top_n between 1 and 100),
  add constraint ex_hof_mode check (hof_name_mode in ('full', 'display', 'anonymous')),
  add constraint ex_hof_pub  check (not hof_published or hof_enabled);

-- Admin-approved display names and per-student exclusion. Students cannot write here.
create table public.hall_of_fame_profiles (
  student_id   uuid primary key references auth.users (id) on delete cascade,
  display_name text,
  hidden       boolean not null default false,
  updated_by   uuid references auth.users (id) on delete set null,
  updated_at   timestamptz not null default now(),
  constraint hof_name_len  check (display_name is null or char_length(btrim(display_name)) between 2 and 60),
  constraint hof_name_priv check (display_name is null or (display_name !~ '@' and display_name !~ '[0-9]{5,}'))   -- no e-mail / phone-like text
);
alter table public.hall_of_fame_profiles enable row level security;
create policy hof_profiles_admin_select on public.hall_of_fame_profiles for select to authenticated using ((select public.is_admin()));
revoke all on public.hall_of_fame_profiles from public, anon, authenticated;
grant select on public.hall_of_fame_profiles to authenticated;   -- RLS: admins only

-- Ranking of one exam. rank() = competition ranking: equal scores share a rank (1,1,3). Everyone whose rank is within top N is included (ties at the cut-off stay).
create function private.hof_ranking(p_exam uuid) returns table (pos int, student_id uuid, score numeric, percentage numeric, full_name text, display_name text,
                                                                 programme_name text, department_name text, level_name text, level_id uuid, programme_id uuid, department_id uuid, anon_id text)
language sql stable security definer set search_path = '' as $$
  select x.pos, x.student_id, x.score, x.percentage, x.full_name, x.display_name, x.programme_name, x.department_name, x.level_name, x.level_id, x.programme_id, x.department_id, x.anon_id
  from (
    select rank() over (order by r.score desc)::int as pos, r.student_id, r.score, r.percentage, p.full_name, h.display_name,
           pr.name as programme_name, d.name as department_name, lv.name as level_name, p.level_id, coalesce(p.programme_id, e.programme_id) as programme_id, p.department_id,
           'Student ' || upper(substr(md5(r.student_id::text || r.exam_id::text), 1, 8)) as anon_id
    from public.exam_results r
    join public.exams e on e.id = r.exam_id
    join public.profiles p on p.id = r.student_id and p.account_status = 'active'
    join public.departments d on d.id = p.department_id
    left join public.programmes pr on pr.id = coalesce(p.programme_id, e.programme_id)
    left join public.academic_levels lv on lv.id = p.level_id
    left join public.hall_of_fame_profiles h on h.student_id = r.student_id
    where r.exam_id = p_exam and r.passed and r.attempt_id is not null and coalesce(h.hidden, false) = false
  ) x
  where x.pos <= (select hof_top_n from public.exams where id = p_exam)
  order by x.pos, x.anon_id
  limit 200;
$$;

-- name shown publicly under the exam's privacy mode
create function private.hof_public_name(p_mode text, p_full text, p_display text, p_anon text) returns text
language sql immutable set search_path = '' as $$
  select case p_mode when 'full' then p_full when 'display' then coalesce(p_display, p_anon) else p_anon end;
$$;

-- PUBLIC: published + released Halls of Fame, optionally filtered. Returns no e-mail, phone or student id.
create function public.hall_of_fame(p_department uuid default null, p_programme uuid default null, p_level uuid default null, p_exam uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare e public.exams; v_exams jsonb := '[]'::jsonb; v_entries jsonb; v_cnt int := 0;
  f_dep jsonb := '{}'::jsonb; f_prog jsonb := '{}'::jsonb; f_lvl jsonb := '{}'::jsonb; f_exam jsonb := '[]'::jsonb; q record;
begin
  for e in select * from public.exams x where x.hof_enabled and x.hof_published and private.exam_released(x) order by x.start_at desc limit 50 loop
    f_exam := f_exam || jsonb_build_array(jsonb_build_object('id', e.id, 'title', e.title));
    for q in select * from private.hof_ranking(e.id) loop
      f_dep  := f_dep  || jsonb_build_object(q.department_id::text, q.department_name);
      if q.programme_id is not null then f_prog := f_prog || jsonb_build_object(q.programme_id::text, jsonb_build_object('name', q.programme_name, 'department_id', q.department_id)); end if;
      if q.level_id is not null then f_lvl := f_lvl || jsonb_build_object(q.level_id::text, jsonb_build_object('name', q.level_name, 'programme_id', q.programme_id)); end if;
    end loop;
    continue when p_exam is not null and e.id <> p_exam;
    select coalesce(jsonb_agg(jsonb_build_object('rank', q2.pos, 'name', private.hof_public_name(e.hof_name_mode, q2.full_name, q2.display_name, q2.anon_id),
        'programme', q2.programme_name, 'department', q2.department_name, 'level', q2.level_name, 'score', q2.score, 'total_marks', e.total_marks, 'percentage', q2.percentage) order by q2.pos, q2.anon_id), '[]'::jsonb)
      into v_entries
      from private.hof_ranking(e.id) q2
      where (p_department is null or q2.department_id = p_department) and (p_programme is null or q2.programme_id = p_programme) and (p_level is null or q2.level_id = p_level);
    if jsonb_array_length(v_entries) > 0 then
      v_exams := v_exams || jsonb_build_array(jsonb_build_object('exam_id', e.id, 'title', e.title, 'exam_date', e.start_at, 'top_n', e.hof_top_n, 'entries', v_entries));
    end if;
  end loop;
  return jsonb_build_object('exams', v_exams, 'filters', jsonb_build_object(
    'departments', (select coalesce(jsonb_agg(jsonb_build_object('id', k, 'name', v)), '[]'::jsonb) from jsonb_each_text(f_dep) as t(k, v)),
    'programmes',  (select coalesce(jsonb_agg(jsonb_build_object('id', k, 'name', v->>'name', 'department_id', v->>'department_id')), '[]'::jsonb) from jsonb_each(f_prog) as t(k, v)),
    'levels',      (select coalesce(jsonb_agg(jsonb_build_object('id', k, 'name', v->>'name', 'programme_id', v->>'programme_id')), '[]'::jsonb) from jsonb_each(f_lvl) as t(k, v)),
    'exams', f_exam));
end $$;

-- ADMIN
create function public.admin_set_exam_hof(p_exam uuid, p_enabled boolean, p_top_n int, p_name_mode text, p_published boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.exams;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_enabled is null or p_published is null or p_top_n is null or p_top_n < 1 or p_top_n > 100 or p_name_mode not in ('full', 'display', 'anonymous') then
    raise exception 'invalid_input' using errcode = '22023';
  end if;
  select * into e from public.exams where id = p_exam;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  if p_published and not p_enabled then raise exception 'hall_of_fame_not_enabled' using errcode = '55000'; end if;
  if p_published and e.status <> 'published' then raise exception 'exam_not_published' using errcode = '55000'; end if;
  update public.exams set hof_enabled = p_enabled, hof_top_n = p_top_n, hof_name_mode = p_name_mode, hof_published = (p_enabled and p_published) where id = p_exam;
  perform private.cert_audit('hof_settings', null, p_exam, null, jsonb_build_object('enabled', p_enabled, 'top_n', p_top_n, 'name_mode', p_name_mode, 'published', p_enabled and p_published));
end $$;

-- Preview: what the public page WOULD show (even before release/publication), plus the real names for the admin
create function public.admin_hall_of_fame_preview(p_exam uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare e public.exams;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.exams where id = p_exam;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  return jsonb_build_object('exam_id', e.id, 'title', e.title, 'exam_date', e.start_at, 'enabled', e.hof_enabled, 'published', e.hof_published, 'top_n', e.hof_top_n,
    'name_mode', e.hof_name_mode, 'released', private.exam_released(e), 'total_marks', e.total_marks,
    'entries', coalesce((select jsonb_agg(jsonb_build_object('rank', q.pos, 'student_id', q.student_id, 'full_name', q.full_name, 'display_name', q.display_name,
        'public_name', private.hof_public_name(e.hof_name_mode, q.full_name, q.display_name, q.anon_id), 'programme', q.programme_name, 'department', q.department_name,
        'score', q.score, 'percentage', q.percentage) order by q.pos, q.anon_id) from private.hof_ranking(e.id) q), '[]'::jsonb));
end $$;

create function public.admin_set_hof_profile(p_student uuid, p_display_name text default null, p_hidden boolean default false) returns void
language plpgsql security definer set search_path = '' as $$
declare v_name text := nullif(btrim(coalesce(p_display_name, '')), '');
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.profiles where id = p_student) then raise exception 'student_not_found' using errcode = 'P0002'; end if;
  if v_name is not null and (char_length(v_name) not between 2 and 60 or v_name ~ '@' or v_name ~ '[0-9]{5,}') then raise exception 'invalid_display_name' using errcode = '22023'; end if;
  insert into public.hall_of_fame_profiles (student_id, display_name, hidden, updated_by, updated_at) values (p_student, v_name, coalesce(p_hidden, false), (select auth.uid()), now())
  on conflict (student_id) do update set display_name = excluded.display_name, hidden = excluded.hidden, updated_by = excluded.updated_by, updated_at = now();
  perform private.cert_audit('hof_profile', null, null, p_student, jsonb_build_object('display_name', v_name, 'hidden', coalesce(p_hidden, false)));
end $$;

-- Management overview: every published exam with its certificate + Hall of Fame settings
create function public.admin_hof_overview() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('exam_id', e.id, 'title', e.title, 'exam_date', e.start_at, 'released', private.exam_released(e), 'enabled', e.hof_enabled,
      'published', e.hof_published, 'top_n', e.hof_top_n, 'name_mode', e.hof_name_mode,
      'passed', (select count(*) from public.exam_results r where r.exam_id = e.id and r.passed)) order by e.start_at desc)
    from public.exams e where e.status = 'published'), '[]'::jsonb);
end $$;

revoke all on function private.hof_ranking(uuid), private.hof_public_name(text, text, text, text) from public, anon, authenticated;
do $$
declare f text;
begin
  foreach f in array array['admin_set_exam_hof(uuid,boolean,int,text,boolean)', 'admin_hall_of_fame_preview(uuid)', 'admin_set_hof_profile(uuid,text,boolean)', 'admin_hof_overview()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  revoke all on function public.hall_of_fame(uuid, uuid, uuid, uuid) from public, anon, authenticated;
  grant execute on function public.hall_of_fame(uuid, uuid, uuid, uuid) to anon, authenticated;   -- public, read-only
end $$;
