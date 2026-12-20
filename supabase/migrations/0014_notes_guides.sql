-- NursePoint Academy - Phase 7 - migration 0014: Lecture Notes and Study Guides.
-- REUSES the books table (kind column), book_access / book_purchases / Paystack / private storage / reader.
-- No new payment system. Additive: every existing book keeps kind = 'book'. Rollback: supabase/rollback/0014_rollback.sql

-- 1. books.kind and books.topic ---------------------------------------------------------------------------------
alter table public.books
  add column kind  text not null default 'book',
  add column topic text not null default '',
  add constraint books_kind_allowed check (kind in ('book', 'lecture_note', 'study_guide')),
  add constraint books_topic_len    check (char_length(topic) <= 120);
create index books_kind_status_idx on public.books (kind, status);

-- A published item needs a PDF, except an online-only Study Guide (its content lives in study_guide_content).
alter table public.books drop constraint books_publish_ready;
alter table public.books add constraint books_publish_ready
  check (status <> 'published' or ((pdf_size_bytes is not null or kind = 'study_guide') and (read_enabled or download_enabled)));

-- 2. Study Guide content (one row per study guide) -----------------------------------------------------------------
create table public.study_guide_content (
  book_id             uuid primary key references public.books (id) on delete cascade,
  learning_objectives text not null default '',
  key_concepts        text not null default '',
  definitions         text not null default '',
  summary_notes       text not null default '',
  revision_points     text not null default '',
  practice_questions  text not null default '',
  recommended_reading text not null default '',
  updated_at          timestamptz not null default now(),
  constraint sgc_lengths check (
    char_length(learning_objectives) <= 20000 and char_length(key_concepts) <= 20000 and char_length(definitions) <= 20000
    and char_length(summary_notes) <= 30000 and char_length(revision_points) <= 20000
    and char_length(practice_questions) <= 30000 and char_length(recommended_reading) <= 10000)
);

create function private.sgc_guard() returns trigger
language plpgsql set search_path = '' as $$
declare v_kind text;
begin
  select kind into v_kind from public.books where id = new.book_id;
  if v_kind is distinct from 'study_guide' then raise exception 'not_a_study_guide' using errcode = '23514'; end if;
  new.updated_at := now();
  return new;
end $$;
create trigger sgc_guard before insert or update on public.study_guide_content
  for each row execute function private.sgc_guard();

-- kind never changes after creation; an online-only guide must have content, and cannot offer Download (no PDF).
create function private.books_kind_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and new.kind <> old.kind then raise exception 'kind_immutable' using errcode = '55000'; end if;
  if new.kind = 'study_guide' and new.status = 'published' and new.pdf_size_bytes is null then
    if new.download_enabled then raise exception 'guide_no_pdf_download' using errcode = '23514'; end if;
    if not exists (select 1 from public.study_guide_content c where c.book_id = new.id) then
      raise exception 'guide_needs_content' using errcode = '23514';
    end if;
  end if;
  return new;
end $$;
create trigger books_kind_guard before insert or update on public.books
  for each row execute function private.books_kind_guard();

-- 3. Bookmarks -----------------------------------------------------------------------------------------------------
create table public.resource_bookmarks (
  student_id uuid not null references public.profiles (id) on delete cascade,
  book_id    uuid not null references public.books (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (student_id, book_id)
);
create index resource_bookmarks_student_idx on public.resource_bookmarks (student_id, created_at desc);

-- 4. Privileges and RLS (deny by default) --------------------------------------------------------------------------
alter table public.study_guide_content enable row level security;
alter table public.resource_bookmarks  enable row level security;
revoke all on public.study_guide_content, public.resource_bookmarks from public, anon, authenticated;

grant insert (kind, topic, programme_id, academic_level_id, semester_id, course_id) on public.books to authenticated;
grant update (topic, programme_id, academic_level_id, semester_id, course_id) on public.books to authenticated;

grant select, insert, update, delete on public.study_guide_content to authenticated;
-- the online guide is readable only with the SAME entitlement rule as the PDF (free, or a verified paid Read Online access)
create policy sgc_select_access on public.study_guide_content for select to authenticated
  using (public.book_access_allowed(book_id, 'read_online'));
create policy sgc_insert_admin on public.study_guide_content for insert to authenticated with check (public.is_admin());
create policy sgc_update_admin on public.study_guide_content for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy sgc_delete_admin on public.study_guide_content for delete to authenticated using (public.is_admin());

grant select on public.resource_bookmarks to authenticated;
create policy bookmarks_select_own on public.resource_bookmarks for select to authenticated using ((select auth.uid()) = student_id);

-- 5. Functions -------------------------------------------------------------------------------------------------------
-- Toggle a bookmark. Only for a published resource the student may see (own department or all departments).
create function public.toggle_resource_bookmark(p_book_id uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if exists (select 1 from public.resource_bookmarks where student_id = v_uid and book_id = p_book_id) then
    delete from public.resource_bookmarks where student_id = v_uid and book_id = p_book_id;
    return false;
  end if;
  if not exists (select 1 from public.books b where b.id = p_book_id and b.status = 'published'
                 and (b.applies_to_all or b.department_id = public.my_department_id())) then
    raise exception 'not_available' using errcode = '42501';
  end if;
  insert into public.resource_bookmarks (student_id, book_id) values (v_uid, p_book_id);
  return true;
end $$;
revoke all on function public.toggle_resource_bookmark(uuid) from public, anon, authenticated;
grant execute on function public.toggle_resource_bookmark(uuid) to authenticated;

-- Records that a student opened an online Study Guide ("recently viewed"). Reuses reading_history. Needs Read Online access.
create function public.record_guide_view(p_book_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if not public.book_access_allowed(p_book_id, 'read_online') then raise exception 'no_access' using errcode = '42501'; end if;
  insert into public.reading_history (student_id, book_id, last_page, last_read_at) values (v_uid, p_book_id, 1, now())
  on conflict (student_id, book_id) do update set last_read_at = now();
end $$;
revoke all on function public.record_guide_view(uuid) from public, anon, authenticated;
grant execute on function public.record_guide_view(uuid) to authenticated;

-- Admin statistics per kind.
create function public.admin_resource_stats(p_kind text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return jsonb_build_object(
    'total',       (select count(*) from public.books where kind = p_kind),
    'published',   (select count(*) from public.books where kind = p_kind and status = 'published'),
    'unpublished', (select count(*) from public.books where kind = p_kind and status = 'draft'),
    'featured',    (select count(*) from public.books where kind = p_kind and featured));
end $$;
revoke all on function public.admin_resource_stats(text) from public, anon, authenticated;
grant execute on function public.admin_resource_stats(text) to authenticated;

-- Book statistics count only real books (lecture notes and study guides have their own statistics above).
create or replace function public.admin_book_stats() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return jsonb_build_object(
    'total',      (select count(*) from public.books where kind = 'book'),
    'published',  (select count(*) from public.books where kind = 'book' and status = 'published'),
    'unpublished',(select count(*) from public.books where kind = 'book' and status = 'draft'),
    'featured',   (select count(*) from public.books where kind = 'book' and featured),
    'all_departments', (select count(*) from public.books where kind = 'book' and applies_to_all),
    'by_department', coalesce((select jsonb_agg(jsonb_build_object('name', d.name, 'slug', d.slug,
        'books', (select count(*) from public.books b where b.kind = 'book' and b.department_id = d.id)) order by d.name)
      from public.departments d), '[]'::jsonb),
    'paid_purchases', (select count(*) from public.book_purchases where payment_status = 'successful' and verification_status = 'verified'));
end $$;
