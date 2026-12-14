# NursePoint Academy - Phase 2 Security Report

## Rules followed
- Only the Project URL and the *publishable* key may appear in `assets/js/supabase-config.js` (empty until you fill it). The code refuses `sb_secret_...` keys and JWTs with role `service_role`.
- No admin password exists anywhere in the source. The first admin is made by you, in the SQL Editor, from an account you registered yourself.
- Nothing connects to, or reuses, the ILMI & LAW HUB database. A separate Supabase project is required.

## Tables
| Table | Purpose |
|---|---|
| `public.departments` | The 3 departments (General Nursing, Community Nursing, Midwifery), seeded exactly. |
| `public.profiles` | One row per student: full_name, email, phone, institution, department_id, level_of_study, account_status, timestamps. |
| `public.admins` | Administrators. Cannot be written from the website at all. |
| `auth.users` | Supabase-managed accounts (passwords, email confirmation). |

## RLS policies (all in 0004_rls_policies.sql; RLS enabled on all 3 tables, everything revoked first)
| Table | Policy | Who / what |
|---|---|---|
| departments | departments_read_active | anyone: SELECT active rows |
| departments | departments_read_all_admin | admins: SELECT all |
| departments | departments_insert_admin / _update_admin / _delete_admin | admins only |
| profiles | profiles_select_own | a student reads only their own row |
| profiles | profiles_select_admin | admins read all |
| profiles | profiles_update_own_active | an ACTIVE student updates own row; column grant limits this to full_name, phone, institution, level_of_study |
| admins | admins_select_own | an admin reads own row |
| admins | admins_select_all_admin | admins read all |
No INSERT/DELETE policy on profiles (rows are created only by the signup trigger) and no write policy on admins.

## Privilege-escalation review
- **Self-promotion to admin:** impossible from the website: no write grant or policy on `admins`; `is_admin()` reads the table, not user metadata. Signup metadata keys such as `role`, `is_admin`, `account_status` are ignored by the trigger (tested).
- **Changing own status/department/email:** blocked by column-level UPDATE grants (tested).
- **Tampered department at signup:** unknown/inactive slug raises an error and no account profile is created (tested).
- **Admin RPC `admin_set_student_status`:** SECURITY DEFINER, `search_path = ''`, checks `is_admin()` inside, refuses admin targets, sets `banned_until` so deactivated users cannot even sign in.
- **Deactivated admin / student:** loses access immediately (tested).
- **Bug found and fixed during review:** Supabase's default privileges grant EXECUTE on new functions to `anon` explicitly, so `revoke ... from public` was not enough: anonymous visitors could call `is_admin()` and the status RPC. Fixed with `revoke all ... from public, anon, authenticated` then a grant to `authenticated` only; retested (79/79). Run `verify_live_project.sql` query 6 on the real project to confirm the same on your side.
- **Private schema:** `private.*` functions are not reachable by website roles.

## Known trade-offs / residual risks
1. **Account enumeration:** registration tells a visitor when an email already exists (better usability). Password reset uses a neutral message. Mitigation: CAPTCHA + rate limits (see setup guide). Say if you prefer the stricter behaviour.
2. **supabase-js from a CDN:** version is pinned but has no Subresource-Integrity hash. Vendoring the file with an SRI hash is recommended before launch.
3. **Client-side guards are convenience only.** The real protection is RLS/RPC in the database.
4. **Email limits:** built-in Supabase email is for testing only; set custom SMTP before launch.
5. **Not tested against a real Supabase project** (see TEST_REPORT.md).
