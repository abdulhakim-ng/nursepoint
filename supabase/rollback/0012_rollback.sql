-- ROLLBACK for migration 0012 (Payments phase). NOT part of the migrations folder - it is never applied automatically.
-- WARNING: this deletes payment settings, webhook events, refunds and the payment audit log and drops the new columns on
-- book_purchases. Export anything you need FIRST (Supabase dashboard > Table editor > Export, or the SELECTs below).
--   select * from public.book_purchases;  select * from public.refunds;  select * from public.payment_audit_log;
-- Safe to run only while there are no real payments you still need. Students, books, book_access, departments are NOT touched.
begin;
drop function if exists public.admin_update_refund(uuid, text, text, text);
drop function if exists public.admin_request_refund(uuid, numeric, text);
drop function if exists public.admin_payment_stats();
drop function if exists public.admin_payment_detail(uuid);
drop function if exists public.admin_payments_search(text, text, date, date, integer, integer);
drop function if exists public.admin_update_payment_settings(text, numeric, numeric, numeric, numeric, boolean, boolean);
drop function if exists public.apply_refund_event(text, text, bigint, text);
drop function if exists public.finish_payment_event(text, text, text);
drop function if exists public.claim_payment_event(text, text, text, jsonb);
drop function if exists public.record_verified_payment(text, text, bigint, text, bigint, text, timestamptz, text, text);
drop function if exists public.mark_payment_init_failed(text, text);
drop function if exists public.attach_payment_gateway(text, text, text);
drop function if exists public.payment_for_student(text, uuid);
drop function if exists public.create_payment_intent(uuid, uuid, text, boolean);
drop function if exists public.my_payments();
drop function if exists public.quote_book_payment(uuid, text);
drop function if exists private.quote(uuid, uuid, text);
drop function if exists private.apply_refund(public.book_purchases, uuid, uuid, text);
drop function if exists private.sweep_abandoned();
drop function if exists private.calc_customer_fee(numeric, numeric, numeric, numeric, numeric);
drop function if exists private.audit(uuid, text, text, uuid, text, jsonb);
drop table if exists public.payment_audit_log;
drop table if exists public.refunds;
drop table if exists public.payment_events;
drop table if exists public.payment_settings;
drop trigger if exists book_purchases_guard on public.book_purchases;
drop function if exists private.purchase_guard();
drop index if exists public.book_purchases_one_pending;
drop index if exists public.book_purchases_status_idx;
update public.book_purchases set payment_status = 'failed' where payment_status = 'abandoned';
update public.book_purchases set payment_status = 'paid' where payment_status = 'successful';
alter table public.book_purchases
  drop constraint if exists book_purchases_success_verified, drop constraint if exists book_purchases_refund_max,
  drop constraint if exists book_purchases_total, drop constraint if exists book_purchases_price,
  drop constraint if exists book_purchases_fee_mode, drop constraint if exists book_purchases_verification,
  drop constraint if exists book_purchases_payment_status;
alter table public.book_purchases
  drop column if exists price_amount, drop column if exists fee_amount, drop column if exists fee_mode, drop column if exists verification_status,
  drop column if exists gateway, drop column if exists gateway_status, drop column if exists gateway_channel, drop column if exists gateway_fee_actual,
  drop column if exists access_code, drop column if exists authorization_url, drop column if exists paid_at, drop column if exists refunded_amount,
  drop column if exists failure_reason;
alter table public.book_purchases add constraint book_purchases_payment_status check (payment_status in ('pending', 'paid', 'failed', 'refunded'));

-- restore the Phase 4 server function and statistics exactly as in migration 0010
create function public.fulfil_book_purchase(p_student_id uuid, p_book_id uuid, p_type text, p_amount numeric, p_reference text, p_currency text default 'NGN')
returns public.book_purchases language plpgsql security definer set search_path = '' as $$
declare b public.books; p public.book_purchases; v_price numeric;
begin
  if p_type is null or p_type not in ('read_online', 'download') then raise exception 'invalid_type' using errcode = '22023'; end if;
  if p_reference is null or char_length(p_reference) < 3 then raise exception 'reference_required' using errcode = '22023'; end if;
  select * into p from public.book_purchases where transaction_reference = p_reference;
  if found then return p; end if;
  select * into b from public.books where id = p_book_id and status = 'published';
  if not found then raise exception 'book_not_available' using errcode = 'P0002'; end if;
  v_price := case p_type when 'read_online' then b.read_price else b.download_price end;
  if (p_type = 'read_online' and not b.read_enabled) or (p_type = 'download' and not b.download_enabled) then raise exception 'product_not_offered' using errcode = '55000'; end if;
  if p_amount is null or p_amount < v_price then raise exception 'amount_too_low' using errcode = '22023'; end if;
  insert into public.book_purchases (student_id, book_id, purchase_type, amount, currency, payment_status, access_status, transaction_reference)
  values (p_student_id, p_book_id, p_type, p_amount, p_currency, 'paid', 'granted', p_reference) returning * into p;
  insert into public.book_access (student_id, book_id, access_type, status, source, purchase_id)
  values (p_student_id, p_book_id, p_type, 'active', 'purchase', p.id)
  on conflict (student_id, book_id, access_type) do update set status = 'active', source = 'purchase', purchase_id = excluded.purchase_id, granted_at = now(), expires_at = null;
  return p;
end $$;
revoke all on function public.fulfil_book_purchase(uuid, uuid, text, numeric, text, text) from public, anon, authenticated;
grant execute on function public.fulfil_book_purchase(uuid, uuid, text, numeric, text, text) to service_role;
create or replace function public.admin_book_stats() returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return jsonb_build_object('total', (select count(*) from public.books), 'published', (select count(*) from public.books where status = 'published'),
    'unpublished', (select count(*) from public.books where status = 'draft'), 'featured', (select count(*) from public.books where featured),
    'all_departments', (select count(*) from public.books where applies_to_all),
    'by_department', coalesce((select jsonb_agg(jsonb_build_object('name', d.name, 'slug', d.slug, 'books', (select count(*) from public.books b where b.department_id = d.id)) order by d.name) from public.departments d), '[]'::jsonb),
    'paid_purchases', (select count(*) from public.book_purchases where payment_status = 'paid'));
end $$;
commit;
