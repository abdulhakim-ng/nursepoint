-- NursePoint Academy - Phase 3 - migration 0008: storage bucket for course cover images
-- Free plan note: Supabase Storage is included in the Free plan (check current storage limit in your dashboard).
-- The website shrinks every cover to about 1000 px wide before upload, so each image is usually 50-150 KB.
--
-- Public bucket: anyone who knows an image's (random, unguessable) file name can view that image, but only
-- ADMINISTRATORS can upload, replace or delete images. Cover images are not secret. The list of courses itself is
-- protected by RLS (0007); students never receive the file name of an unpublished course.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('course-covers', 'course-covers', true, 1048576, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

create policy course_covers_select_admin on storage.objects
  for select to authenticated using (bucket_id = 'course-covers' and public.is_admin());
create policy course_covers_insert_admin on storage.objects
  for insert to authenticated with check (bucket_id = 'course-covers' and public.is_admin());
create policy course_covers_update_admin on storage.objects
  for update to authenticated using (bucket_id = 'course-covers' and public.is_admin())
  with check (bucket_id = 'course-covers' and public.is_admin());
create policy course_covers_delete_admin on storage.objects
  for delete to authenticated using (bucket_id = 'course-covers' and public.is_admin());
