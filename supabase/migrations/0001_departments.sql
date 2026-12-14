-- NursePoint Academy - Phase 2 - migration 0001: departments
-- Run migrations in numeric order in the Supabase SQL Editor (or with the Supabase CLI).

-- Private schema for internal functions. It is NOT exposed through the Supabase Data API
-- and anon/authenticated have no USAGE on it.
create schema if not exists private;
revoke all on schema private from public;

create table public.departments (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  slug        text not null,
  description text,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  constraint departments_name_len    check (char_length(btrim(name)) between 2 and 80),
  constraint departments_slug_format check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(slug) <= 50)
);
create unique index departments_slug_key on public.departments (slug);
create unique index departments_name_key on public.departments (lower(name));

-- Reference data (exactly three departments). The slugs are the same IDs used in the website URLs.
insert into public.departments (name, slug, description) values
  ('General Nursing',   'general-nursing',   'Textbooks, lecture notes, past questions and CBT practice for General Nursing students.'),
  ('Community Nursing', 'community-nursing', 'Textbooks, lecture notes, past questions and CBT practice for Community Nursing students.'),
  ('Midwifery',         'midwifery',         'Textbooks, lecture notes, past questions and CBT practice for Midwifery students.');
