-- TEST-ONLY. Minimal stand-in for the parts of Supabase that the migrations depend on, so the migrations
-- and RLS policies can be exercised on a plain PostgreSQL server. NEVER run this in a Supabase project.
do $$ begin
  begin create role anon          nologin;              exception when duplicate_object then null; end;
  begin create role authenticated nologin;              exception when duplicate_object then null; end;
  begin create role service_role  nologin bypassrls;    exception when duplicate_object then null; end;
end $$;

create schema auth;
create table auth.users (
  id                 uuid primary key default gen_random_uuid(),
  email              text unique,
  email_confirmed_at timestamptz,
  raw_user_meta_data jsonb,
  banned_until       timestamptz
);
create function auth.uid() returns uuid language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
                  (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid
$$;
grant usage on schema auth   to anon, authenticated;
grant usage on schema public to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;

-- Supabase grants everything on new public objects to these roles by default. Model that dangerous default
-- so the migrations are proven to remove it.
alter default privileges in schema public grant all on tables    to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;

-- Phase 3 (TEST-ONLY): minimal imitation of Supabase Storage tables so migration 0008 can be exercised.
create schema storage;
create table storage.buckets (
  id text primary key, name text not null, public boolean default false,
  file_size_limit bigint, allowed_mime_types text[]
);
create table storage.objects (
  id uuid primary key default gen_random_uuid(), bucket_id text references storage.buckets (id), name text, owner uuid,
  metadata jsonb, created_at timestamptz default now()   -- real Supabase has both
);
alter table storage.objects enable row level security;
grant usage on schema storage to anon, authenticated;
grant all on storage.objects to anon, authenticated;   -- Supabase grants this by default; RLS policies are what protect it
grant select on storage.buckets to anon, authenticated;
