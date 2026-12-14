-- NursePoint Academy - Phase 2 - migration 0005: admin functions and first-admin bootstrap

-- Activate / deactivate a student. Enforced in the database: only an active admin may call it.
-- Deactivation also blocks new logins and token refresh in Supabase Auth (banned_until).
create function public.admin_set_student_status(p_student_id uuid, p_status text)
returns public.profiles
language plpgsql security definer set search_path = '' as $$
declare
  v_row public.profiles;
begin
  if not public.is_admin() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_status is null or p_status not in ('active', 'deactivated') then
    raise exception 'invalid_status' using errcode = '22023';
  end if;
  if exists (select 1 from public.admins where id = p_student_id) then
    raise exception 'cannot_change_admin_account' using errcode = '42501';
  end if;

  update public.profiles set account_status = p_status
  where id = p_student_id
  returning * into v_row;
  if not found then
    raise exception 'student_not_found' using errcode = 'P0002';
  end if;

  update auth.users
  set banned_until = case when p_status = 'deactivated' then now() + interval '100 years' else null end
  where id = p_student_id;

  return v_row;
end $$;
revoke all on function public.admin_set_student_status(uuid, text) from public, anon, authenticated;
grant execute on function public.admin_set_student_status(uuid, text) to authenticated;

-- FIRST ADMIN (owner only). Run in the Supabase SQL Editor after the owner has created and CONFIRMED an account:
--   select private.bootstrap_first_admin('owner@example.com');
-- It works only while the admins table is empty and cannot be called by website users
-- (the private schema is not accessible to anon/authenticated). No password is stored anywhere in the code.
create function private.bootstrap_first_admin(p_email text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  u record;
begin
  if exists (select 1 from public.admins) then
    raise exception 'An admin already exists. Add further admins manually in the SQL Editor.';
  end if;
  select au.id, au.email, au.email_confirmed_at, au.raw_user_meta_data ->> 'full_name' as full_name
  into u from auth.users au where lower(au.email) = lower(p_email);
  if not found then
    raise exception 'No account with that email. Register or create the user first.';
  end if;
  if u.email_confirmed_at is null then
    raise exception 'Confirm the email address of this account first.';
  end if;
  insert into public.admins (id, full_name, email)
  values (u.id, coalesce(nullif(btrim(u.full_name), ''), 'Administrator'), u.email);
end $$;
revoke all on function private.bootstrap_first_admin(text) from public, anon, authenticated;
