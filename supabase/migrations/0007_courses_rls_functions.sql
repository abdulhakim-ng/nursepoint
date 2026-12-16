-- NursePoint Academy - Phase 3 - migration 0007: privileges, Row Level Security and secure functions for courses
-- Principle (same as 0004): deny by default. Remove every default grant, then grant only what is needed.

alter table public.courses            enable row level security;
alter table public.course_enrollments enable row level security;
revoke all on public.courses, public.course_enrollments from public, anon, authenticated;
-- anon (not logged in) gets NOTHING on courses or enrollments.

-- Department of the logged-in ACTIVE student (null for anyone else). Used by policies and functions.
create function public.my_department_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select p.department_id from public.profiles p where p.id = (select auth.uid()) and p.account_status = 'active';
$$;
revoke all on function public.my_department_id() from public, anon, authenticated;
grant execute on function public.my_department_id() to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- courses
-- Students: read PUBLISHED courses of their own department or marked for all departments. Nothing else.
-- Admins: read everything, create, edit (including publish/unpublish/archive) and delete.
-- Only the listed columns can be written; id, created_by, created_at, updated_at, published_at are set by the database.
-- ---------------------------------------------------------------------------------------------------------
grant select on public.courses to authenticated;
grant insert (code, title, description, department_id, applies_to_all, level, duration_weeks, cover_image_path,
              learning_objectives, status, enrollment_enabled, requires_approval) on public.courses to authenticated;
grant update (code, title, description, department_id, applies_to_all, level, duration_weeks, cover_image_path,
              learning_objectives, status, enrollment_enabled, requires_approval) on public.courses to authenticated;
grant delete on public.courses to authenticated;

create policy courses_select_student on public.courses
  for select to authenticated
  using (public.is_active_student() and status = 'published'
         and (applies_to_all or department_id = public.my_department_id()));
create policy courses_select_admin on public.courses
  for select to authenticated using (public.is_admin());
create policy courses_insert_admin on public.courses
  for insert to authenticated with check (public.is_admin());
create policy courses_update_admin on public.courses
  for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy courses_delete_admin on public.courses
  for delete to authenticated using (public.is_admin());

-- ---------------------------------------------------------------------------------------------------------
-- course_enrollments: clients may only READ. All changes go through the functions below.
-- ---------------------------------------------------------------------------------------------------------
grant select on public.course_enrollments to authenticated;
create policy enrollments_select_own on public.course_enrollments
  for select to authenticated using ((select auth.uid()) = student_id);
create policy enrollments_select_admin on public.course_enrollments
  for select to authenticated using (public.is_admin());

-- Student enrols in a course. Checks (all inside the database): logged in, active student, course published,
-- enrollment open, course belongs to the student's department or to all departments, no duplicate.
-- A previously CANCELLED enrollment is re-opened instead of creating a duplicate row.
create function public.enroll_in_course(p_course_id uuid) returns public.course_enrollments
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
revoke all on function public.enroll_in_course(uuid) from public, anon, authenticated;
grant execute on function public.enroll_in_course(uuid) to authenticated;

-- Student cancels their OWN pending/active enrollment. Cannot touch completed enrollments or anyone else's.
create function public.cancel_my_enrollment(p_course_id uuid) returns public.course_enrollments
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  e     public.course_enrollments;
begin
  if v_uid is null or not public.is_active_student() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  update public.course_enrollments set status = 'cancelled'
  where course_id = p_course_id and student_id = v_uid and status in ('pending', 'active')
  returning * into e;
  if not found then
    raise exception 'enrollment_not_found' using errcode = 'P0002';
  end if;
  return e;
end $$;
revoke all on function public.cancel_my_enrollment(uuid) from public, anon, authenticated;
grant execute on function public.cancel_my_enrollment(uuid) to authenticated;

-- Admin sets any enrollment status (approve = active, complete, cancel, re-activate).
create function public.admin_set_enrollment_status(p_enrollment_id uuid, p_status text) returns public.course_enrollments
language plpgsql security definer set search_path = '' as $$
declare
  e public.course_enrollments;
begin
  if not public.is_admin() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_status is null or p_status not in ('pending', 'active', 'completed', 'cancelled') then
    raise exception 'invalid_status' using errcode = '22023';
  end if;
  update public.course_enrollments set status = p_status where id = p_enrollment_id returning * into e;
  if not found then
    raise exception 'enrollment_not_found' using errcode = 'P0002';
  end if;
  return e;
end $$;
revoke all on function public.admin_set_enrollment_status(uuid, text) from public, anon, authenticated;
grant execute on function public.admin_set_enrollment_status(uuid, text) to authenticated;

-- Real statistics for the admin dashboard, computed from the tables. Admin only.
create function public.admin_course_stats() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'total',       (select count(*) from public.courses),
    'published',   (select count(*) from public.courses where status = 'published'),
    'unpublished', (select count(*) from public.courses where status = 'draft'),
    'archived',    (select count(*) from public.courses where status = 'archived'),
    'all_departments', (select count(*) from public.courses where applies_to_all),
    'by_department', coalesce((select jsonb_agg(jsonb_build_object(
        'department_id', d.id, 'name', d.name, 'slug', d.slug,
        'courses', (select count(*) from public.courses c where c.department_id = d.id)) order by d.name)
      from public.departments d), '[]'::jsonb),
    'enrollments', jsonb_build_object(
        'total',     (select count(*) from public.course_enrollments),
        'pending',   (select count(*) from public.course_enrollments where status = 'pending'),
        'active',    (select count(*) from public.course_enrollments where status = 'active'),
        'completed', (select count(*) from public.course_enrollments where status = 'completed'),
        'cancelled', (select count(*) from public.course_enrollments where status = 'cancelled'))
  );
end $$;
revoke all on function public.admin_course_stats() from public, anon, authenticated;
grant execute on function public.admin_course_stats() to authenticated;
