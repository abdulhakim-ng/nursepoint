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
