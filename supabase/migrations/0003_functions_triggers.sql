-- NursePoint Academy - Phase 2 - migration 0003: helper functions and triggers

-- keep updated_at current
create function private.set_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;
create trigger profiles_set_updated_at before update on public.profiles
  for each row execute function private.set_updated_at();

-- department slugs are used in URLs and must never change
create function private.protect_department_slug() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.slug <> old.slug then
    raise exception 'department slug cannot be changed' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger departments_protect_slug before update on public.departments
  for each row execute function private.protect_department_slug();

-- Create the student profile when a new auth user is created (public sign-up).
-- The signed-up user controls raw_user_meta_data, so ONLY non-privileged profile fields are read from it.
-- Roles/admin rights are never taken from metadata. An unknown or inactive department aborts the sign-up.
create function private.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  meta   jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_dept uuid;
begin
  -- Accounts created without any student details (e.g. an admin created in the dashboard) get no student profile.
  if not (meta ? 'full_name' or meta ? 'phone' or meta ? 'institution'
          or meta ? 'department' or meta ? 'level_of_study') then
    return new;
  end if;

  select d.id into v_dept
  from public.departments d
  where d.slug = (meta ->> 'department') and d.is_active;

  if v_dept is null then
    raise exception 'invalid_department' using errcode = '22023';
  end if;

  insert into public.profiles (id, full_name, email, phone, institution, department_id, level_of_study)
  values (new.id, btrim(meta ->> 'full_name'), new.email, btrim(meta ->> 'phone'),
          btrim(meta ->> 'institution'), v_dept, meta ->> 'level_of_study');
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function private.handle_new_user();

-- keep profiles.email in sync with auth.users.email
create function private.sync_profile_email() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.profiles set email = new.email where id = new.id;
  return new;
end $$;
create trigger on_auth_user_email_changed after update of email on auth.users
  for each row when (old.email is distinct from new.email)
  execute function private.sync_profile_email();

-- Authorization helpers used by RLS policies and by the website.
create function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.admins a where a.id = (select auth.uid()) and a.is_active);
$$;
create function public.is_active_student() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles p where p.id = (select auth.uid()) and p.account_status = 'active');
$$;
-- Supabase grants EXECUTE on new functions to anon/authenticated by default, so revoke from them explicitly.
revoke all on function public.is_admin()          from public, anon, authenticated;
revoke all on function public.is_active_student() from public, anon, authenticated;
grant execute on function public.is_admin()          to authenticated;
grant execute on function public.is_active_student() to authenticated;
