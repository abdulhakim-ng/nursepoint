-- NursePoint Academy - Phase 4 - migration 0011: storage for book covers (public) and book PDFs (PRIVATE)
-- Free plan note: Supabase Storage is included in the Free plan (check the current storage limit in your dashboard).

-- Covers: public bucket (a cover is only a picture shown in the catalogue). Only administrators can write.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('book-covers', 'book-covers', true, 1048576, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

create policy book_covers_select_admin on storage.objects
  for select to authenticated using (bucket_id = 'book-covers' and public.is_admin());
create policy book_covers_insert_admin on storage.objects
  for insert to authenticated with check (bucket_id = 'book-covers' and public.is_admin());
create policy book_covers_update_admin on storage.objects
  for update to authenticated using (bucket_id = 'book-covers' and public.is_admin())
  with check (bucket_id = 'book-covers' and public.is_admin());
create policy book_covers_delete_admin on storage.objects
  for delete to authenticated using (bucket_id = 'book-covers' and public.is_admin());

-- PDFs: PRIVATE bucket (public = false): there is no public URL. Layout: <book_id>/read.pdf and <book_id>/download.pdf
-- (two copies made by the admin upload, so that Read Online and Download can be authorised separately).
-- Only administrators can write. A student can fetch (via a short-lived signed URL) ONLY the file whose product
-- they are entitled to, decided by public.can_access_book_file (0010). Limit: 25 MB per PDF.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('book-files', 'book-files', false, 26214400, array['application/pdf'])
on conflict (id) do update
  set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

create policy book_files_select on storage.objects
  for select to authenticated using (bucket_id = 'book-files' and (public.is_admin() or public.can_access_book_file(name)));
create policy book_files_insert_admin on storage.objects
  for insert to authenticated with check (bucket_id = 'book-files' and public.is_admin());
create policy book_files_update_admin on storage.objects
  for update to authenticated using (bucket_id = 'book-files' and public.is_admin())
  with check (bucket_id = 'book-files' and public.is_admin());
create policy book_files_delete_admin on storage.objects
  for delete to authenticated using (bucket_id = 'book-files' and public.is_admin());
