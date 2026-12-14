-- NursePoint Academy - Phase 2 - migration 0004: privileges and Row Level Security
-- Principle: deny by default. Remove every default grant, then grant only what is needed.

alter table public.departments enable row level security;
alter table public.profiles    enable row level security;
alter table public.admins      enable row level security;

revoke all on public.departments, public.profiles, public.admins from public, anon, authenticated;

-- departments: public read of active departments (registration form); only admins change them
grant select                 on public.departments to anon, authenticated;
grant insert, update, delete on public.departments to authenticated;

create policy departments_read_active on public.departments
  for select to anon, authenticated using (is_active);
create policy departments_read_all_admin on public.departments
  for select to authenticated using (public.is_admin());
create policy departments_insert_admin on public.departments
  for insert to authenticated with check (public.is_admin());
create policy departments_update_admin on public.departments
  for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy departments_delete_admin on public.departments
  for delete to authenticated using (public.is_admin());

-- profiles: no INSERT/DELETE for clients (rows are created by the sign-up trigger).
-- Students may read their own row and update ONLY four columns. account_status, department_id, email, id
-- cannot be changed by a student because column privileges do not allow it.
grant select on public.profiles to authenticated;
grant update (full_name, phone, institution, level_of_study) on public.profiles to authenticated;

create policy profiles_select_own on public.profiles
  for select to authenticated using ((select auth.uid()) = id);
create policy profiles_select_admin on public.profiles
  for select to authenticated using (public.is_admin());
create policy profiles_update_own_active on public.profiles
  for update to authenticated
  using      ((select auth.uid()) = id and account_status = 'active')
  with check ((select auth.uid()) = id and account_status = 'active');
-- Admin changes to account_status go through public.admin_set_student_status() (0005), not direct UPDATE.

-- admins: read-only for clients; no INSERT/UPDATE/DELETE policies exist, and no privileges are granted.
grant select on public.admins to authenticated;
create policy admins_select_own on public.admins
  for select to authenticated using ((select auth.uid()) = id);
create policy admins_select_all_admin on public.admins
  for select to authenticated using (public.is_admin());

-- Reminder for later phases: new tables in "public" get default grants to anon/authenticated in Supabase.
-- Always "revoke all ... from anon, authenticated" and enable RLS on every new table.
