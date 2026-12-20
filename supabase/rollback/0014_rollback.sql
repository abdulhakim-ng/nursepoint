-- NursePoint Academy - Phase 7 - ROLLBACK of migration 0014 (Lecture Notes and Study Guides).
-- SAFE BY DESIGN: refuses to run while any lecture note or study guide exists, because dropping the kind column would
-- turn them into books. Delete (or export) them first. Bookmarks and Study Guide content are removed. Books are untouched.
begin;
do $$ begin
  if exists (select 1 from public.books where kind <> 'book') then
    raise exception 'Delete all lecture notes and study guides first (rows with kind <> book exist).';
  end if;
end $$;
drop function if exists public.admin_resource_stats(text);
-- Phase 4 statistics now count the new status name.
create or replace function public.admin_book_stats() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return jsonb_build_object(
    'total',      (select count(*) from public.books),
    'published',  (select count(*) from public.books where status = 'published'),
    'unpublished',(select count(*) from public.books where status = 'draft'),
    'featured',   (select count(*) from public.books where featured),
    'all_departments', (select count(*) from public.books where applies_to_all),
    'by_department', coalesce((select jsonb_agg(jsonb_build_object('name', d.name, 'slug', d.slug,
        'books', (select count(*) from public.books b where b.department_id = d.id)) order by d.name)
      from public.departments d), '[]'::jsonb),
    'paid_purchases', (select count(*) from public.book_purchases where payment_status = 'successful' and verification_status = 'verified'));
end $$;
drop function if exists public.record_guide_view(uuid);
drop function if exists public.toggle_resource_bookmark(uuid);
drop table if exists public.resource_bookmarks;
drop table if exists public.study_guide_content;
drop function if exists private.sgc_guard();
drop trigger if exists books_kind_guard on public.books;
drop function if exists private.books_kind_guard();
alter table public.books drop constraint if exists books_publish_ready;
alter table public.books add constraint books_publish_ready
  check (status <> 'published' or (pdf_size_bytes is not null and (read_enabled or download_enabled)));
revoke insert (kind, topic, programme_id, academic_level_id, semester_id, course_id) on public.books from authenticated;
revoke update (topic, programme_id, academic_level_id, semester_id, course_id) on public.books from authenticated;
drop index if exists public.books_kind_status_idx;
alter table public.books drop constraint if exists books_topic_len, drop constraint if exists books_kind_allowed,
  drop column if exists topic, drop column if exists kind;
commit;
