-- NursePoint Academy - Phase 6 - migration 0013: programmes, academic levels, semesters, student placement.
-- ADDITIVE ONLY: no existing table is dropped, no row is deleted, no existing student is given a placement.
-- Rollback: supabase/rollback/0013_rollback.sql

-- ---------------------------------------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------------------------------------
create table public.programmes (
  id                  uuid primary key default gen_random_uuid(),
  department_id       uuid not null references public.departments (id) on delete restrict,
  slug                text not null,
  name                text not null,
  description         text,
  duration_years      smallint,
  verification_status text not null default 'pending',
  source_name         text,
  source_url          text,
  verification_notes  text,
  verified_at         timestamptz,
  verified_by         uuid references auth.users (id) on delete set null,
  status              text not null default 'draft',
  sort_order          integer not null default 0,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  constraint programmes_slug_format check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(slug) <= 60),
  constraint programmes_name_len    check (char_length(btrim(name)) between 2 and 120),
  constraint programmes_vstatus     check (verification_status in ('verified','pending')),
  constraint programmes_status      check (status in ('draft','published')),
  constraint programmes_duration    check (duration_years is null or duration_years between 1 and 8),
  constraint programmes_verified_needs_facts
    check (verification_status = 'pending' or (duration_years is not null and source_name is not null and verified_at is not null))
);
create unique index programmes_slug_key          on public.programmes (slug);
create unique index programmes_dept_name_key     on public.programmes (department_id, lower(name));
create unique index programmes_id_dept_key       on public.programmes (id, department_id);
create index        programmes_department_idx    on public.programmes (department_id);

create table public.academic_levels (
  id            uuid primary key default gen_random_uuid(),
  programme_id  uuid not null references public.programmes (id) on delete restrict,
  code          text not null,
  name          text not null,
  sort_order    integer not null default 0,
  created_at    timestamptz not null default now(),
  constraint academic_levels_code_len check (char_length(btrim(code)) between 1 and 20),
  constraint academic_levels_name_len check (char_length(btrim(name)) between 2 and 80)
);
create unique index academic_levels_prog_code_key on public.academic_levels (programme_id, lower(code));
create unique index academic_levels_id_prog_key   on public.academic_levels (id, programme_id);

create table public.semesters (
  id          uuid primary key default gen_random_uuid(),
  level_id    uuid not null references public.academic_levels (id) on delete restrict,
  number      smallint not null,
  name        text not null,
  created_at  timestamptz not null default now(),
  constraint semesters_number check (number between 1 and 3),
  constraint semesters_name_len check (char_length(btrim(name)) between 2 and 80)
);
create unique index semesters_level_number_key on public.semesters (level_id, number);
create unique index semesters_id_level_key     on public.semesters (id, level_id);

-- Clinical attachment / similar periods that are NOT academic semesters (e.g. after HND II).
create table public.programme_attachments (
  id              uuid primary key default gen_random_uuid(),
  programme_id    uuid not null references public.programmes (id) on delete restrict,
  after_level_id  uuid,
  name            text not null,
  duration_text   text,
  source_note     text,
  created_at      timestamptz not null default now(),
  constraint programme_attachments_after_fk foreign key (after_level_id, programme_id)
    references public.academic_levels (id, programme_id),
  constraint programme_attachments_name_len check (char_length(btrim(name)) between 2 and 120)
);
create index programme_attachments_prog_idx on public.programme_attachments (programme_id);

create table public.academic_audit_log (
  id          bigint generated always as identity primary key,
  table_name  text not null,
  action      text not null,
  row_id      text,
  actor_id    uuid,
  old_data    jsonb,
  new_data    jsonb,
  created_at  timestamptz not null default now()
);
create index academic_audit_log_created_idx on public.academic_audit_log (created_at desc);

-- ---------------------------------------------------------------------------------------------------------
-- 2. Student placement and course/book relations (all nullable: nothing is auto-assigned)
-- ---------------------------------------------------------------------------------------------------------
alter table public.profiles alter column level_of_study drop not null;
alter table public.profiles
  add column programme_id          uuid,
  add column level_id              uuid,
  add column semester_id           uuid,
  add column academic_updated_at   timestamptz,
  add constraint profiles_programme_fk foreign key (programme_id, department_id) references public.programmes (id, department_id),
  add constraint profiles_level_fk     foreign key (level_id, programme_id)      references public.academic_levels (id, programme_id),
  add constraint profiles_semester_fk  foreign key (semester_id, level_id)       references public.semesters (id, level_id),
  add constraint profiles_academic_chain check ((semester_id is null or level_id is not null) and (level_id is null or programme_id is not null));
create index profiles_programme_idx on public.profiles (programme_id);
create index profiles_level_idx     on public.profiles (level_id);
create index profiles_semester_idx  on public.profiles (semester_id);

alter table public.courses
  add column programme_id       uuid,
  add column academic_level_id  uuid,
  add column semester_id        uuid,
  add column credit_units       smallint,
  add constraint courses_programme_fk foreign key (programme_id, department_id) references public.programmes (id, department_id),
  add constraint courses_level_fk     foreign key (academic_level_id, programme_id) references public.academic_levels (id, programme_id),
  add constraint courses_semester_fk  foreign key (semester_id, academic_level_id)  references public.semesters (id, level_id),
  add constraint courses_academic_chain check ((semester_id is null or academic_level_id is not null) and (academic_level_id is null or programme_id is not null)),
  add constraint courses_programme_scope check (programme_id is null or (department_id is not null and not applies_to_all)),
  add constraint courses_credit_units check (credit_units is null or credit_units between 0 and 30);
create index courses_programme_idx on public.courses (programme_id);
create index courses_level_idx     on public.courses (academic_level_id);
create index courses_semester_idx  on public.courses (semester_id);

-- Books: relations only, prepared for later filtering. No RLS or UI change in this phase.
alter table public.books
  add column programme_id       uuid,
  add column academic_level_id  uuid,
  add column semester_id        uuid,
  add column course_id          uuid references public.courses (id) on delete set null,
  add constraint books_programme_fk foreign key (programme_id, department_id) references public.programmes (id, department_id),
  add constraint books_level_fk     foreign key (academic_level_id, programme_id) references public.academic_levels (id, programme_id),
  add constraint books_semester_fk  foreign key (semester_id, academic_level_id)  references public.semesters (id, level_id),
  add constraint books_academic_chain check ((semester_id is null or academic_level_id is not null) and (academic_level_id is null or programme_id is not null)),
  add constraint books_programme_scope check (programme_id is null or (department_id is not null and not applies_to_all));
create index books_programme_idx on public.books (programme_id);
create index books_course_idx    on public.books (course_id);

-- ---------------------------------------------------------------------------------------------------------
-- 3. Triggers
-- ---------------------------------------------------------------------------------------------------------
create trigger programmes_set_updated_at before update on public.programmes
  for each row execute function private.set_updated_at();

-- A programme may only be VERIFIED when it has at least one level and every level has at least one semester.
-- verified_at / verified_by are set by the database, never by the client.
create function private.programmes_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and new.department_id <> old.department_id
     and exists (select 1 from public.profiles p where p.programme_id = old.id) then
    raise exception 'programme_has_students' using errcode = '23503';
  end if;
  if new.verification_status = 'verified' then
    if not exists (select 1 from public.academic_levels l where l.programme_id = new.id) then
      raise exception 'verified_needs_levels' using errcode = '23514';
    end if;
    if exists (select 1 from public.academic_levels l
               where l.programme_id = new.id
                 and not exists (select 1 from public.semesters s where s.level_id = l.id)) then
      raise exception 'verified_needs_semesters' using errcode = '23514';
    end if;
    if tg_op = 'INSERT' or old.verification_status <> 'verified' then
      new.verified_at := now();
      new.verified_by := (select auth.uid());
    else
      new.verified_at := old.verified_at;
      new.verified_by := old.verified_by;
    end if;
  else
    new.verified_at := null;
    new.verified_by := null;
  end if;
  return new;
end $$;
create trigger programmes_guard before insert or update on public.programmes
  for each row execute function private.programmes_guard();

-- Levels/semesters of a VERIFIED programme are structural: set the programme to pending first.
create function private.structure_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_prog uuid;
  v_status text;
begin
  if tg_table_name = 'academic_levels' then
    if tg_op = 'DELETE' then v_prog := old.programme_id; else v_prog := new.programme_id; end if;
  else
    if tg_op = 'DELETE' then
      select l.programme_id into v_prog from public.academic_levels l where l.id = old.level_id;
    else
      select l.programme_id into v_prog from public.academic_levels l where l.id = new.level_id;
    end if;
  end if;
  select verification_status into v_status from public.programmes where id = v_prog;
  if v_status = 'verified' and tg_op in ('INSERT','DELETE') then
    raise exception 'programme_verified_locked' using errcode = '55000';
  end if;
  if tg_op = 'UPDATE' then
    if tg_table_name = 'academic_levels' then
      if new.programme_id <> old.programme_id then
        raise exception 'structure_move_not_allowed' using errcode = '55000';
      end if;
    else
      if new.level_id <> old.level_id then
        raise exception 'structure_move_not_allowed' using errcode = '55000';
      end if;
    end if;
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
create trigger academic_levels_guard before insert or update or delete on public.academic_levels
  for each row execute function private.structure_guard();
create trigger semesters_guard before insert or update or delete on public.semesters
  for each row execute function private.structure_guard();

-- Generic audit trigger (admin actions on academic structure).
create function private.academic_audit() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.academic_audit_log (table_name, action, row_id, actor_id, old_data, new_data)
  values (tg_table_name, tg_op,
          coalesce((case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end) ->> 'id', ''),
          (select auth.uid()),
          case when tg_op = 'INSERT' then null else to_jsonb(old) end,
          case when tg_op = 'DELETE' then null else to_jsonb(new) end);
  return case when tg_op = 'DELETE' then old else new end;
end $$;
create trigger programmes_audit before insert or update or delete on public.programmes
  for each row execute function private.academic_audit();
create trigger academic_levels_audit after insert or update or delete on public.academic_levels
  for each row execute function private.academic_audit();
create trigger semesters_audit after insert or update or delete on public.semesters
  for each row execute function private.academic_audit();
create trigger programme_attachments_audit after insert or update or delete on public.programme_attachments
  for each row execute function private.academic_audit();

-- ---------------------------------------------------------------------------------------------------------
-- 4. Placement validation (used by sign-up trigger and by RPCs)
-- Returns ids; raises on any invalid combination.
--   programme slug null  -> level/semester must be null too (placement left empty)
--   verified+published   -> level code and semester number REQUIRED and must belong to the programme
--   pending              -> level/semester must be absent (no official structure exists)
-- ---------------------------------------------------------------------------------------------------------
create function private.resolve_placement(p_dept uuid, p_programme uuid, p_level uuid, p_semester uuid,
                                          out o_programme uuid, out o_level uuid, out o_semester uuid)
language plpgsql security definer set search_path = '' as $$
declare
  pr public.programmes;
begin
  if p_programme is null then
    if p_level is not null or p_semester is not null then
      raise exception 'invalid_academic_selection' using errcode = '22023';
    end if;
    return;
  end if;
  select * into pr from public.programmes where id = p_programme;
  if not found or pr.department_id <> p_dept or pr.status <> 'published' then
    raise exception 'invalid_programme' using errcode = '22023';
  end if;
  if pr.verification_status = 'pending' then
    if p_level is not null or p_semester is not null then
      raise exception 'programme_pending_no_structure' using errcode = '22023';
    end if;
    o_programme := pr.id;
    return;
  end if;
  if p_level is null or p_semester is null
     or not exists (select 1 from public.academic_levels l where l.id = p_level and l.programme_id = pr.id)
     or not exists (select 1 from public.semesters s where s.id = p_semester and s.level_id = p_level) then
    raise exception 'invalid_academic_selection' using errcode = '22023';
  end if;
  o_programme := pr.id; o_level := p_level; o_semester := p_semester;
end $$;
revoke all on function private.resolve_placement(uuid, uuid, uuid, uuid) from public, anon, authenticated;

-- Sign-up: now also reads optional metadata programme (slug), level (code), semester (number).
-- No academic metadata at all (older cached page) is allowed: profile is created incomplete.
create or replace function private.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  meta     jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_dept   uuid;
  v_prog   uuid;
  v_level  uuid;
  v_sem    uuid;
  v_pslug  text := nullif(btrim(meta ->> 'programme'), '');
  v_lcode  text := nullif(btrim(meta ->> 'level'), '');
  v_snum   text := nullif(btrim(meta ->> 'semester'), '');
  r        record;
begin
  if not (meta ? 'full_name' or meta ? 'phone' or meta ? 'institution'
          or meta ? 'department' or meta ? 'level_of_study') then
    return new;
  end if;

  select d.id into v_dept from public.departments d
  where d.slug = (meta ->> 'department') and d.is_active;
  if v_dept is null then
    raise exception 'invalid_department' using errcode = '22023';
  end if;

  if v_pslug is not null then
    select p.id into v_prog from public.programmes p
    where p.slug = v_pslug and p.department_id = v_dept and p.status = 'published';
    if v_prog is null then
      raise exception 'invalid_programme' using errcode = '22023';
    end if;
    if v_lcode is not null then
      select l.id into v_level from public.academic_levels l where l.programme_id = v_prog and lower(l.code) = lower(v_lcode);
      if v_level is null then raise exception 'invalid_academic_selection' using errcode = '22023'; end if;
    end if;
    if v_snum is not null then
      if v_snum !~ '^[1-3]$' or v_level is null then
        raise exception 'invalid_academic_selection' using errcode = '22023';
      end if;
      select s.id into v_sem from public.semesters s where s.level_id = v_level and s.number = v_snum::smallint;
      if v_sem is null then raise exception 'invalid_academic_selection' using errcode = '22023'; end if;
    end if;
  elsif v_lcode is not null or v_snum is not null then
    raise exception 'invalid_academic_selection' using errcode = '22023';
  end if;

  select * into r from private.resolve_placement(v_dept, v_prog, v_level, v_sem);

  insert into public.profiles (id, full_name, email, phone, institution, department_id, level_of_study,
                               programme_id, level_id, semester_id, academic_updated_at)
  values (new.id, btrim(meta ->> 'full_name'), new.email, btrim(meta ->> 'phone'),
          btrim(meta ->> 'institution'), v_dept, nullif(meta ->> 'level_of_study', ''),
          r.o_programme, r.o_level, r.o_semester, case when r.o_programme is not null then now() end);
  return new;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 5. RLS and grants (deny by default)
-- ---------------------------------------------------------------------------------------------------------
alter table public.programmes            enable row level security;
alter table public.academic_levels       enable row level security;
alter table public.semesters             enable row level security;
alter table public.programme_attachments enable row level security;
alter table public.academic_audit_log    enable row level security;
revoke all on public.programmes, public.academic_levels, public.semesters,
              public.programme_attachments, public.academic_audit_log from public, anon, authenticated;

grant select, delete on public.programmes to authenticated;
grant insert (department_id, slug, name, description, duration_years, verification_status, source_name, source_url,
              verification_notes, status, sort_order) on public.programmes to authenticated;
grant update (name, description, duration_years, verification_status, source_name, source_url,
              verification_notes, status, sort_order) on public.programmes to authenticated;
grant select, delete on public.academic_levels to authenticated;
grant insert (programme_id, code, name, sort_order) on public.academic_levels to authenticated;
grant update (code, name, sort_order) on public.academic_levels to authenticated;
grant select, delete on public.semesters to authenticated;
grant insert (level_id, number, name) on public.semesters to authenticated;
grant update (name) on public.semesters to authenticated;
grant select, delete on public.programme_attachments to authenticated;
grant insert (programme_id, after_level_id, name, duration_text, source_note) on public.programme_attachments to authenticated;
grant update (name, duration_text, source_note, after_level_id) on public.programme_attachments to authenticated;
grant select on public.academic_audit_log to authenticated;

-- Admin only (students read structure through public.programme_catalog()).
create policy programmes_admin_all on public.programmes for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy academic_levels_admin_all on public.academic_levels for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy semesters_admin_all on public.semesters for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy programme_attachments_admin_all on public.programme_attachments for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy academic_audit_log_admin_select on public.academic_audit_log for select to authenticated
  using (public.is_admin());

-- Extend course column grants (admin only through the existing policies).
grant insert (programme_id, academic_level_id, semester_id, credit_units) on public.courses to authenticated;
grant update (programme_id, academic_level_id, semester_id, credit_units) on public.courses to authenticated;

-- Students: courses are filtered by programme/level/semester ONLY where the course sets them.
-- A course with no programme is department-wide (as before). Students without placement see only unplaced courses.
drop policy courses_select_student on public.courses;
create function public.course_visible_to_me(c public.courses) returns boolean
language sql stable security definer set search_path = '' as $$
  select (c.applies_to_all or c.department_id = p.department_id)
     and (c.programme_id is null or c.programme_id = p.programme_id)
     and (c.academic_level_id is null or c.academic_level_id = p.level_id)
     and (c.semester_id is null or c.semester_id = p.semester_id)
  from public.profiles p
  where p.id = (select auth.uid()) and p.account_status = 'active';
$$;
revoke all on function public.course_visible_to_me(public.courses) from public, anon, authenticated;
grant execute on function public.course_visible_to_me(public.courses) to authenticated;
create policy courses_select_student on public.courses
  for select to authenticated
  using (public.is_active_student() and status = 'published' and public.course_visible_to_me(courses));

-- enroll_in_course: same rule as the select policy.
create or replace function public.enroll_in_course(p_course_id uuid) returns public.course_enrollments
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  c     public.courses;
  e     public.course_enrollments;
  v_new text;
begin
  if v_uid is null or not public.is_active_student() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  select * into c from public.courses where id = p_course_id and status = 'published';
  if not found then
    raise exception 'course_not_available' using errcode = 'P0002';
  end if;
  if not public.course_visible_to_me(c) then
    raise exception 'wrong_department' using errcode = '42501';
  end if;
  if not c.enrollment_enabled then
    raise exception 'enrollment_closed' using errcode = '55000';
  end if;
  v_new := case when c.requires_approval then 'pending' else 'active' end;
  select * into e from public.course_enrollments where course_id = p_course_id and student_id = v_uid for update;
  if found then
    if e.status = 'cancelled' then
      update public.course_enrollments set status = v_new where id = e.id returning * into e;
      return e;
    end if;
    raise exception 'already_enrolled' using errcode = '23505';
  end if;
  insert into public.course_enrollments (course_id, student_id, status) values (p_course_id, v_uid, v_new) returning * into e;
  return e;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 6. RPCs
-- ---------------------------------------------------------------------------------------------------------
-- Public catalogue for registration/profile: published programmes only. Levels and semesters are returned ONLY
-- for verified programmes; pending programmes carry verification_status='pending' and no structure.
create function public.programme_catalog() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', p.id, 'slug', p.slug, 'name', p.name, 'department', d.slug,
    'verification_status', p.verification_status, 'duration_years', p.duration_years,
    'levels', case when p.verification_status = 'verified' then coalesce((
        select jsonb_agg(jsonb_build_object('id', l.id, 'code', l.code, 'name', l.name,
          'semesters', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'number', s.number, 'name', s.name)
                                 order by s.number) from public.semesters s where s.level_id = l.id), '[]'::jsonb))
          order by l.sort_order, l.code) from public.academic_levels l where l.programme_id = p.id), '[]'::jsonb)
      else '[]'::jsonb end
  ) order by d.name, p.sort_order, p.name), '[]'::jsonb)
  from public.programmes p join public.departments d on d.id = p.department_id
  where p.status = 'published' and d.is_active;
$$;
revoke all on function public.programme_catalog() from public, anon, authenticated;
grant execute on function public.programme_catalog() to anon, authenticated;

-- The signed-in student's own placement.
create function public.my_academic_profile() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'programme_id', p.programme_id, 'level_id', p.level_id, 'semester_id', p.semester_id,
    'programme', pr.name, 'verification_status', pr.verification_status,
    'level', l.name, 'semester', s.name, 'complete', (pr.id is not null and
        (pr.verification_status = 'pending' or s.id is not null)))
  from public.profiles p
  left join public.programmes pr on pr.id = p.programme_id
  left join public.academic_levels l on l.id = p.level_id
  left join public.semesters s on s.id = p.semester_id
  where p.id = (select auth.uid());
$$;
revoke all on function public.my_academic_profile() from public, anon, authenticated;
grant execute on function public.my_academic_profile() to authenticated;

-- Student completes / updates own placement. Programme can be chosen once (inside own department);
-- afterwards a student may only move level/semester within the same programme. Changing programme: admin.
create function public.set_my_academic_profile(p_programme uuid, p_level uuid, p_semester uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  me    public.profiles;
  r     record;
begin
  if v_uid is null or not public.is_active_student() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  select * into me from public.profiles where id = v_uid for update;
  if me.programme_id is not null and p_programme is distinct from me.programme_id then
    raise exception 'programme_change_admin_only' using errcode = '42501';
  end if;
  if p_programme is null then
    raise exception 'invalid_programme' using errcode = '22023';
  end if;
  select * into r from private.resolve_placement(me.department_id, p_programme, p_level, p_semester);
  update public.profiles
     set programme_id = r.o_programme, level_id = r.o_level, semester_id = r.o_semester, academic_updated_at = now()
   where id = v_uid;
  return public.my_academic_profile();
end $$;
revoke all on function public.set_my_academic_profile(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.set_my_academic_profile(uuid, uuid, uuid) to authenticated;

-- Admin sets or clears a student's placement (department change allowed only through here).
create function public.admin_set_student_academic(p_student uuid, p_department uuid, p_programme uuid, p_level uuid, p_semester uuid)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  r record;
begin
  if not public.is_admin() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles where id = p_student) then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;
  if not exists (select 1 from public.departments where id = p_department and is_active) then
    raise exception 'invalid_department' using errcode = '22023';
  end if;
  select * into r from private.resolve_placement(p_department, p_programme, p_level, p_semester);
  -- department_id + programme chain are updated together so composite FKs stay valid
  update public.profiles
     set programme_id = null, level_id = null, semester_id = null where id = p_student;
  update public.profiles
     set department_id = p_department, programme_id = r.o_programme, level_id = r.o_level,
         semester_id = r.o_semester, academic_updated_at = now()
   where id = p_student;
  insert into public.academic_audit_log (table_name, action, row_id, actor_id, new_data)
  values ('profiles', 'ADMIN_SET_PLACEMENT', p_student::text, (select auth.uid()),
          jsonb_build_object('department_id', p_department, 'programme_id', p_programme, 'level_id', p_level, 'semester_id', p_semester));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.admin_set_student_academic(uuid, uuid, uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.admin_set_student_academic(uuid, uuid, uuid, uuid, uuid) to authenticated;

-- Full structure for admins (includes pending / draft programmes, attachments, counts).
create function public.admin_programme_catalog() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
    'id', p.id, 'slug', p.slug, 'name', p.name, 'description', p.description, 'department_id', p.department_id,
    'department', d.name, 'department_slug', d.slug, 'duration_years', p.duration_years, 'verification_status', p.verification_status,
    'source_name', p.source_name, 'source_url', p.source_url, 'verification_notes', p.verification_notes,
    'verified_at', p.verified_at, 'status', p.status, 'sort_order', p.sort_order,
    'student_count', (select count(*) from public.profiles x where x.programme_id = p.id),
    'course_count', (select count(*) from public.courses c where c.programme_id = p.id),
    'attachments', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'duration_text', a.duration_text,
        'source_note', a.source_note, 'after_level_id', a.after_level_id) order by a.created_at)
        from public.programme_attachments a where a.programme_id = p.id), '[]'::jsonb),
    'levels', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'code', l.code, 'name', l.name, 'sort_order', l.sort_order,
        'semesters', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'number', s.number, 'name', s.name)
                               order by s.number) from public.semesters s where s.level_id = l.id), '[]'::jsonb))
        order by l.sort_order, l.code) from public.academic_levels l where l.programme_id = p.id), '[]'::jsonb)
  ) order by d.name, p.sort_order, p.name), '[]'::jsonb)
  from public.programmes p join public.departments d on d.id = p.department_id);
end $$;
revoke all on function public.admin_programme_catalog() from public, anon, authenticated;
grant execute on function public.admin_programme_catalog() to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 7. Seed: only what is verified from the NBTE curricula (2018). Nothing is invented.
-- ---------------------------------------------------------------------------------------------------------
do $$
declare
  v_gn uuid := (select id from public.departments where slug = 'general-nursing');
  v_cn uuid := (select id from public.departments where slug = 'community-nursing');
  v_mw uuid := (select id from public.departments where slug = 'midwifery');
  v_p  uuid;
  v_l  uuid;
  lv   text;
  n    int;
begin
  if v_gn is null or v_cn is null or v_mw is null then
    raise exception 'expected departments missing';
  end if;

  -- pending programmes first (no levels, semesters, duration, codes or credit units)
  insert into public.programmes (department_id, slug, name, description, verification_status, status, sort_order, verification_notes) values
    (v_cn, 'community-nursing', 'Community Nursing', null, 'pending', 'published', 10,
     'Official curriculum, duration, levels and semesters still to be verified. No public NBTE/NMCN curriculum found yet.'),
    (v_mw, 'basic-midwifery', 'Basic Midwifery', null, 'pending', 'published', 10,
     'Official curriculum, duration, levels and semesters still to be verified.'),
    (v_mw, 'nd-community-midwifery', 'ND Community Midwifery', null, 'pending', 'published', 20,
     'Official curriculum, duration, levels and semesters still to be verified. Not listed in the NBTE 2026 curriculum brochure; NMCN lists a Community Midwifery programme.');

  -- ND Nursing: verified
  insert into public.programmes (department_id, slug, name, description, duration_years, verification_status,
                                 source_name, source_url, verification_notes, status, sort_order)
  values (v_gn, 'nd-nursing', 'ND Nursing', 'National Diploma in Nursing', 2, 'pending',
          'NBTE National Diploma in General Nursing curriculum (2018, with N&MCN)',
          'https://digitalnbte.nbte.gov.ng/Public/DownloadCurriculum/7dd1e17fac024bda7297b4abc8cd3374d.pdf',
          '2 years, 4 semesters (ND I and ND II, two semesters each). Course list not imported yet.', 'published', 10)
  returning id into v_p;
  foreach lv in array array['I','II'] loop
    insert into public.academic_levels (programme_id, code, name, sort_order)
    values (v_p, 'ND ' || lv, 'ND ' || lv, case lv when 'I' then 1 else 2 end) returning id into v_l;
    for n in 1..2 loop
      insert into public.semesters (level_id, number, name) values (v_l, n, case n when 1 then 'First Semester' else 'Second Semester' end);
    end loop;
  end loop;
  update public.programmes set verification_status = 'verified' where id = v_p;

  -- HND Nursing: verified, under General Nursing
  insert into public.programmes (department_id, slug, name, description, duration_years, verification_status,
                                 source_name, source_url, verification_notes, status, sort_order)
  values (v_gn, 'hnd-nursing', 'HND Nursing', 'Higher National Diploma in Nursing', 2, 'pending',
          'NBTE Higher National Diploma in Nursing curriculum (2018, with N&MCN)',
          'https://digitalnbte.nbte.gov.ng/Public/DownloadCurriculum/Baf5f55df903dbf31fad248c2ef1cd8f7.pdf',
          '2 academic years, 4 semesters (HND I and HND II). Admission: ND Nursing holders. Course list not imported yet.', 'published', 20)
  returning id into v_p;
  foreach lv in array array['I','II'] loop
    insert into public.academic_levels (programme_id, code, name, sort_order)
    values (v_p, 'HND ' || lv, 'HND ' || lv, case lv when 'I' then 1 else 2 end) returning id into v_l;
    for n in 1..2 loop
      insert into public.semesters (level_id, number, name) values (v_l, n, case n when 1 then 'First Semester' else 'Second Semester' end);
    end loop;
  end loop;
  insert into public.programme_attachments (programme_id, after_level_id, name, duration_text, source_note)
  values (v_p, v_l, 'Supervised clinical attachment', 'One year (per NBTE HND Nursing curriculum 2018)',
          'Follows HND II second semester. Not an academic semester.');
  update public.programmes set verification_status = 'verified' where id = v_p;
end $$;
