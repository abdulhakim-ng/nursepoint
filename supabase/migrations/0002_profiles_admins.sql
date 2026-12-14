-- NursePoint Academy - Phase 2 - migration 0002: profiles and admins

create table public.profiles (
  id              uuid primary key references auth.users (id) on delete cascade,
  full_name       text not null,
  email           text not null,
  phone           text not null,
  institution     text not null,
  department_id   uuid not null references public.departments (id) on delete restrict,
  level_of_study  text not null,
  account_status  text not null default 'active',
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  constraint profiles_full_name_len   check (char_length(btrim(full_name)) between 2 and 120),
  constraint profiles_email_format    check (char_length(email) <= 254 and email like '%_@_%._%'),
  constraint profiles_phone_format    check (phone ~ '^\+?[0-9 ()-]{7,20}$'),
  constraint profiles_institution_len check (char_length(btrim(institution)) between 2 and 150),
  constraint profiles_level_allowed   check (level_of_study in ('year-1','year-2','year-3','year-4','other')),
  constraint profiles_status_allowed  check (account_status in ('active','deactivated'))
);
create unique index profiles_email_key         on public.profiles (lower(email));
create index        profiles_department_idx    on public.profiles (department_id);
create index        profiles_status_idx        on public.profiles (account_status);
create index        profiles_created_at_idx    on public.profiles (created_at desc);

-- Administrators. Rows can only be created by the project owner in the SQL Editor (see 0005).
create table public.admins (
  id          uuid primary key references auth.users (id) on delete cascade,
  full_name   text not null,
  email       text not null,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  constraint admins_full_name_len check (char_length(btrim(full_name)) between 2 and 120)
);
create unique index admins_email_key on public.admins (lower(email));
