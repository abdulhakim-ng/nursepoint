-- NursePoint Academy - Phase 6 - ROLLBACK of migration 0013_programmes.sql
-- WARNING: this removes programmes, levels, semesters, attachments and every student/course/book placement made with them.
-- Student accounts, profiles, departments, books, courses and payments are NOT deleted. Take a backup first.
-- Students who registered WITHOUT the legacy level_of_study keep NULL there (restored below to 'other' so the old NOT NULL rule holds).
begin;

-- restore the pre-0013 course policy and enrolment function
drop policy if exists courses_select_student on public.courses;
create policy courses_select_student on public.courses
  for select to authenticated
  using (public.is_active_student() and status = 'published'
         and (applies_to_all or department_id = public.my_department_id()));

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
  if not c.applies_to_all and c.department_id is distinct from public.my_department_id() then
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
drop function if exists public.course_visible_to_me(public.courses);

-- restore the pre-0013 sign-up trigger function
create or replace function private.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  meta   jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_dept uuid;
begin
  if not (meta ? 'full_name' or meta ? 'phone' or meta ? 'institution'
          or meta ? 'department' or meta ? 'level_of_study') then
    return new;
  end if;
  select d.id into v_dept from public.departments d where d.slug = (meta ->> 'department') and d.is_active;
  if v_dept is null then
    raise exception 'invalid_department' using errcode = '22023';
  end if;
  insert into public.profiles (id, full_name, email, phone, institution, department_id, level_of_study)
  values (new.id, btrim(meta ->> 'full_name'), new.email, btrim(meta ->> 'phone'),
          btrim(meta ->> 'institution'), v_dept, meta ->> 'level_of_study');
  return new;
end $$;

drop function if exists public.programme_catalog();
drop function if exists public.my_academic_profile();
drop function if exists public.set_my_academic_profile(uuid, uuid, uuid);
drop function if exists public.admin_set_student_academic(uuid, uuid, uuid, uuid, uuid);
drop function if exists public.admin_programme_catalog();

-- columns on existing tables (this drops their composite foreign keys and constraints too)
alter table public.books
  drop constraint if exists books_programme_scope, drop constraint if exists books_academic_chain,
  drop constraint if exists books_semester_fk, drop constraint if exists books_level_fk, drop constraint if exists books_programme_fk,
  drop column if exists course_id, drop column if exists semester_id, drop column if exists academic_level_id, drop column if exists programme_id;
alter table public.courses
  drop constraint if exists courses_credit_units, drop constraint if exists courses_programme_scope, drop constraint if exists courses_academic_chain,
  drop constraint if exists courses_semester_fk, drop constraint if exists courses_level_fk, drop constraint if exists courses_programme_fk,
  drop column if exists credit_units, drop column if exists semester_id, drop column if exists academic_level_id, drop column if exists programme_id;
alter table public.profiles
  drop constraint if exists profiles_academic_chain, drop constraint if exists profiles_semester_fk,
  drop constraint if exists profiles_level_fk, drop constraint if exists profiles_programme_fk,
  drop column if exists academic_updated_at, drop column if exists semester_id, drop column if exists level_id, drop column if exists programme_id;
update public.profiles set level_of_study = 'other' where level_of_study is null;
alter table public.profiles alter column level_of_study set not null;

drop table if exists public.programme_attachments;
drop table if exists public.semesters;
drop table if exists public.academic_levels;
drop table if exists public.programmes;
drop table if exists public.academic_audit_log;
drop function if exists private.resolve_placement(uuid, uuid, uuid, uuid);
drop function if exists private.programmes_guard();
drop function if exists private.structure_guard();
drop function if exists private.academic_audit();

commit;
