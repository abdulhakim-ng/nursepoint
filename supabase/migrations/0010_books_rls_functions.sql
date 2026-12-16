-- NursePoint Academy - Phase 4 - migration 0010: privileges, Row Level Security and secure functions for books
-- Principle (same as 0004 and 0007): deny by default. Remove every default grant, then grant only what is needed.

alter table public.books            enable row level security;
alter table public.book_purchases   enable row level security;
alter table public.book_access      enable row level security;
alter table public.reading_history  enable row level security;
revoke all on public.books, public.book_purchases, public.book_access, public.reading_history from public, anon, authenticated;
-- anon (not logged in) gets NOTHING on any of these tables.

-- ---------------------------------------------------------------------------------------------------------
-- books: students read PUBLISHED books of their department or ALL DEPARTMENTS. Admins do everything.
-- Only the listed columns can be written; id, created_by, created_at, updated_at, published_at, pdf_updated_at
-- are set by the database.
-- ---------------------------------------------------------------------------------------------------------
grant select on public.books to authenticated;
grant insert (title, author, description, table_of_contents, department_id, applies_to_all, subject, publication_year, isbn,
              read_enabled, read_price, download_enabled, download_price, cover_image_path, pdf_size_bytes, status, featured)
  on public.books to authenticated;
grant update (title, author, description, table_of_contents, department_id, applies_to_all, subject, publication_year, isbn,
              read_enabled, read_price, download_enabled, download_price, cover_image_path, pdf_size_bytes, status, featured)
  on public.books to authenticated;
grant delete on public.books to authenticated;

create policy books_select_student on public.books
  for select to authenticated
  using (public.is_active_student() and status = 'published'
         and (applies_to_all or department_id = public.my_department_id()));
create policy books_select_admin on public.books
  for select to authenticated using (public.is_admin());
create policy books_insert_admin on public.books
  for insert to authenticated with check (public.is_admin());
create policy books_update_admin on public.books
  for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy books_delete_admin on public.books
  for delete to authenticated using (public.is_admin());

-- ---------------------------------------------------------------------------------------------------------
-- purchases / access / reading history: clients may only READ their own rows (admins read all purchases and
-- access rows). No client can insert, update or delete: all changes go through the functions below.
-- ---------------------------------------------------------------------------------------------------------
grant select on public.book_purchases, public.book_access, public.reading_history to authenticated;
create policy purchases_select_own   on public.book_purchases  for select to authenticated using ((select auth.uid()) = student_id);
create policy purchases_select_admin on public.book_purchases  for select to authenticated using (public.is_admin());
create policy access_select_own      on public.book_access     for select to authenticated using ((select auth.uid()) = student_id);
create policy access_select_admin    on public.book_access     for select to authenticated using (public.is_admin());
create policy history_select_own     on public.reading_history for select to authenticated using ((select auth.uid()) = student_id);

-- ---------------------------------------------------------------------------------------------------------
-- THE access decision. p_mode is 'read_online' or 'download'.
--   admin                      -> always (admins manage every file, including unpublished ones)
--   active student             -> only if the book is published, belongs to the student's department or ALL
--                                 DEPARTMENTS, the product is enabled, and the product is FREE (price 0) or the
--                                 student holds an ACTIVE, unexpired entitlement for THAT product.
-- Read Online entitlement never implies Download and vice versa. Used by the storage policy (0011) and by the app.
-- ---------------------------------------------------------------------------------------------------------
create function public.book_access_allowed(p_book_id uuid, p_mode text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((
    select public.is_admin()
        or (public.is_active_student()
            and b.status = 'published'
            and (b.applies_to_all or b.department_id = public.my_department_id())
            and case p_mode
                  when 'read_online' then b.read_enabled and (b.read_price = 0 or exists (
                      select 1 from public.book_access a
                      where a.book_id = b.id and a.student_id = (select auth.uid()) and a.access_type = 'read_online'
                        and a.status = 'active' and (a.expires_at is null or a.expires_at > now())))
                  when 'download'    then b.download_enabled and (b.download_price = 0 or exists (
                      select 1 from public.book_access a
                      where a.book_id = b.id and a.student_id = (select auth.uid()) and a.access_type = 'download'
                        and a.status = 'active' and (a.expires_at is null or a.expires_at > now())))
                  else false end)
    from public.books b where b.id = p_book_id
  ), false);
$$;
revoke all on function public.book_access_allowed(uuid, text) from public, anon, authenticated;
grant execute on function public.book_access_allowed(uuid, text) to authenticated;

-- Storage helper: decides whether the file at <book_id>/read.pdf or <book_id>/download.pdf may be fetched.
create function public.can_access_book_file(p_name text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare
  m text[] := regexp_match(coalesce(p_name, ''), '^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})/(read|download)\.pdf$');
begin
  if m is null then return false; end if;
  return public.book_access_allowed(m[1]::uuid, case m[2] when 'read' then 'read_online' else 'download' end);
end $$;
revoke all on function public.can_access_book_file(text) from public, anon, authenticated;
grant execute on function public.can_access_book_file(text) to authenticated;

-- Student saves reading progress. Requires Read Online access to that book.
create function public.save_reading_progress(p_book_id uuid, p_page integer, p_page_count integer default null)
returns public.reading_history
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  r     public.reading_history;
begin
  if v_uid is null or not public.is_active_student() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if not public.book_access_allowed(p_book_id, 'read_online') then
    raise exception 'no_access' using errcode = '42501';
  end if;
  if p_page is null or p_page < 1 or p_page > 100000 or (p_page_count is not null and (p_page_count < 1 or p_page_count > 100000)) then
    raise exception 'invalid_page' using errcode = '22023';
  end if;
  insert into public.reading_history (student_id, book_id, last_page, page_count, last_read_at)
  values (v_uid, p_book_id, p_page, p_page_count, now())
  on conflict (student_id, book_id) do update
    set last_page = excluded.last_page, page_count = coalesce(excluded.page_count, public.reading_history.page_count), last_read_at = now()
  returning * into r;
  return r;
end $$;
revoke all on function public.save_reading_progress(uuid, integer, integer) from public, anon, authenticated;
grant execute on function public.save_reading_progress(uuid, integer, integer) to authenticated;

-- Admin manually grants or revokes one product for one student (e.g. support cases, testing before the Payments phase).
-- This is a recorded admin action (source = 'admin_grant'); it is NOT a payment and creates no purchase record.
create function public.admin_grant_book_access(p_book_id uuid, p_email text, p_type text, p_expires_at timestamptz default null)
returns public.book_access
language plpgsql security definer set search_path = '' as $$
declare
  v_student uuid;
  a public.book_access;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_type is null or p_type not in ('read_online', 'download') then raise exception 'invalid_type' using errcode = '22023'; end if;
  select id into v_student from public.profiles where lower(email) = lower(btrim(coalesce(p_email, '')));
  if not found then raise exception 'student_not_found' using errcode = 'P0002'; end if;
  if not exists (select 1 from public.books where id = p_book_id) then raise exception 'book_not_found' using errcode = 'P0002'; end if;
  insert into public.book_access (student_id, book_id, access_type, status, source, granted_by, expires_at)
  values (v_student, p_book_id, p_type, 'active', 'admin_grant', (select auth.uid()), p_expires_at)
  on conflict (student_id, book_id, access_type) do update
    set status = 'active', source = 'admin_grant', granted_by = (select auth.uid()), granted_at = now(), expires_at = excluded.expires_at
  returning * into a;
  return a;
end $$;
revoke all on function public.admin_grant_book_access(uuid, text, text, timestamptz) from public, anon, authenticated;
grant execute on function public.admin_grant_book_access(uuid, text, text, timestamptz) to authenticated;

create function public.admin_revoke_book_access(p_book_id uuid, p_email text, p_type text)
returns public.book_access
language plpgsql security definer set search_path = '' as $$
declare
  a public.book_access;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  update public.book_access x set status = 'revoked'
  where x.book_id = p_book_id and x.access_type = p_type
    and x.student_id = (select id from public.profiles where lower(email) = lower(btrim(coalesce(p_email, ''))))
  returning * into a;
  if not found then raise exception 'access_not_found' using errcode = 'P0002'; end if;
  return a;
end $$;
revoke all on function public.admin_revoke_book_access(uuid, text, text) from public, anon, authenticated;
grant execute on function public.admin_revoke_book_access(uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- PAYMENTS PHASE HOOK. Called only by trusted server code (an Edge Function using the service role key,
-- AFTER the payment provider has verified the payment). It is NOT executable by anon or authenticated users,
-- so a browser can never create a paid entitlement. Nothing in Phase 4 calls it. It is idempotent by reference.
-- ---------------------------------------------------------------------------------------------------------
create function public.fulfil_book_purchase(p_student_id uuid, p_book_id uuid, p_type text, p_amount numeric,
                                            p_reference text, p_currency text default 'NGN')
returns public.book_purchases
language plpgsql security definer set search_path = '' as $$
declare
  b public.books;
  p public.book_purchases;
  v_price numeric;
begin
  if p_type is null or p_type not in ('read_online', 'download') then raise exception 'invalid_type' using errcode = '22023'; end if;
  if p_reference is null or char_length(p_reference) < 3 then raise exception 'reference_required' using errcode = '22023'; end if;
  select * into p from public.book_purchases where transaction_reference = p_reference;
  if found then return p; end if;                                            -- idempotent: same verified payment twice
  select * into b from public.books where id = p_book_id and status = 'published';
  if not found then raise exception 'book_not_available' using errcode = 'P0002'; end if;
  v_price := case p_type when 'read_online' then b.read_price else b.download_price end;
  if (p_type = 'read_online' and not b.read_enabled) or (p_type = 'download' and not b.download_enabled) then
    raise exception 'product_not_offered' using errcode = '55000';
  end if;
  if p_amount is null or p_amount < v_price then raise exception 'amount_too_low' using errcode = '22023'; end if;
  insert into public.book_purchases (student_id, book_id, purchase_type, amount, currency, payment_status, access_status, transaction_reference)
  values (p_student_id, p_book_id, p_type, p_amount, p_currency, 'paid', 'granted', p_reference) returning * into p;
  insert into public.book_access (student_id, book_id, access_type, status, source, purchase_id)
  values (p_student_id, p_book_id, p_type, 'active', 'purchase', p.id)
  on conflict (student_id, book_id, access_type) do update
    set status = 'active', source = 'purchase', purchase_id = excluded.purchase_id, granted_at = now(), expires_at = null;
  return p;
end $$;
revoke all on function public.fulfil_book_purchase(uuid, uuid, text, numeric, text, text) from public, anon, authenticated;
grant execute on function public.fulfil_book_purchase(uuid, uuid, text, numeric, text, text) to service_role;

-- Real statistics for the admin dashboard. Admin only.
create function public.admin_book_stats() returns jsonb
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
    'paid_purchases', (select count(*) from public.book_purchases where payment_status = 'paid'));
end $$;
revoke all on function public.admin_book_stats() from public, anon, authenticated;
grant execute on function public.admin_book_stats() to authenticated;
