-- NursePoint Academy - Payments phase (Paystack) - migration 0012
-- Extends the Phase 4 purchase tables. Does NOT delete or rewrite any existing student, book, access or purchase data
-- (live project had 0 purchases when this was written). A rollback script is in supabase/rollback/0012_rollback.sql.
--
-- Principles
--  * The browser can NEVER mark a payment successful. Only service_role functions (called by the Paystack Edge
--    Functions after server-side verification with Paystack) can do that.
--  * Prices and fees are computed in the database from books + payment_settings. Nothing the browser sends is trusted.
--  * Read Online and Download remain independent entitlements (separate book_access rows).

-- ---------------------------------------------------------------------------------------------------------
-- 1. payment_settings (single row, admin-editable, NO Paystack fee is hardcoded in code - these are the values)
-- ---------------------------------------------------------------------------------------------------------
create table public.payment_settings (
  id                    boolean primary key default true,
  fee_mode              text          not null default 'customer',   -- 'customer' = student pays price + fee (default); 'owner' = owner absorbs fee
  fee_percent           numeric(6, 5) not null default 0.015,        -- Paystack local decimal fee (1.5%)  - verify against your merchant terms
  fee_flat              numeric(12, 2) not null default 100,         -- Paystack flat fee (NGN 100)
  fee_flat_waived_below numeric(12, 2) not null default 2500,        -- flat fee waived when the transaction is below this
  fee_cap               numeric(12, 2) not null default 2000,        -- Paystack local fee cap (NGN 2,000)
  currency              text          not null default 'NGN',
  payments_enabled      boolean       not null default false,        -- master switch: checkout is closed until the owner turns it on
  live_mode_approved    boolean       not null default false,        -- a LIVE Paystack key is refused unless the owner ticks this
  updated_at            timestamptz   not null default now(),
  updated_by            uuid references auth.users (id) on delete set null,
  constraint payment_settings_single   check (id),
  constraint payment_settings_mode     check (fee_mode in ('customer', 'owner')),
  constraint payment_settings_percent  check (fee_percent >= 0 and fee_percent < 0.2),
  constraint payment_settings_flat     check (fee_flat >= 0 and fee_flat <= 10000),
  constraint payment_settings_waived   check (fee_flat_waived_below >= 0),
  constraint payment_settings_cap      check (fee_cap > 0 and fee_cap <= 1000000),
  constraint payment_settings_currency check (currency = 'NGN')
);
insert into public.payment_settings (id) values (true);
create trigger payment_settings_touch before update on public.payment_settings for each row execute function private.touch_updated_at();

-- ---------------------------------------------------------------------------------------------------------
-- 2. book_purchases: becomes the payment record. Existing columns stay. "amount" = TOTAL CHARGED to the student.
-- ---------------------------------------------------------------------------------------------------------
alter table public.book_purchases
  add column price_amount        numeric(12, 2),                    -- the book price (what the owner is meant to receive)
  add column fee_amount          numeric(12, 2) not null default 0, -- transaction fee charged to the student (0 in owner-pays mode)
  add column fee_mode            text,
  add column verification_status text not null default 'unverified',
  add column gateway             text not null default 'paystack',
  add column gateway_status      text,
  add column gateway_channel     text,
  add column gateway_fee_actual  numeric(12, 2),                    -- the fee Paystack actually reported for the transaction
  add column access_code         text,
  add column authorization_url   text,
  add column paid_at             timestamptz,
  add column refunded_amount     numeric(12, 2) not null default 0,
  add column failure_reason      text;

update public.book_purchases set payment_status = 'successful' where payment_status = 'paid';          -- 0 rows live; kept for safety
update public.book_purchases set verification_status = 'verified' where payment_status = 'successful';
update public.book_purchases set price_amount = amount where price_amount is null;
alter table public.book_purchases alter column price_amount set not null;

alter table public.book_purchases drop constraint book_purchases_payment_status;
alter table public.book_purchases
  add constraint book_purchases_payment_status check (payment_status in ('pending', 'successful', 'failed', 'abandoned', 'refunded')),
  add constraint book_purchases_verification   check (verification_status in ('unverified', 'verified', 'mismatch')),
  add constraint book_purchases_fee_mode       check (fee_mode is null or fee_mode in ('customer', 'owner')),
  add constraint book_purchases_price          check (price_amount >= 0 and fee_amount >= 0 and refunded_amount >= 0),
  add constraint book_purchases_total          check (amount = price_amount + fee_amount),
  add constraint book_purchases_refund_max     check (refunded_amount <= amount),
  -- the database itself refuses a "successful" payment that has not been verified
  add constraint book_purchases_success_verified check (payment_status not in ('successful', 'refunded') or verification_status = 'verified');

create unique index book_purchases_one_pending on public.book_purchases (student_id, book_id, purchase_type) where payment_status = 'pending';
create index book_purchases_status_idx on public.book_purchases (payment_status, created_at desc);

-- Once a payment exists its money fields never change, and a successful payment can only move to refunded.
create function private.purchase_guard() returns trigger language plpgsql set search_path = '' as $$
begin
  if new.student_id is distinct from old.student_id or new.book_id is distinct from old.book_id
     or new.purchase_type is distinct from old.purchase_type or new.amount is distinct from old.amount
     or new.price_amount is distinct from old.price_amount or new.fee_amount is distinct from old.fee_amount
     or new.currency is distinct from old.currency or new.transaction_reference is distinct from old.transaction_reference then
    raise exception 'payment_immutable' using errcode = '55000';
  end if;
  if old.payment_status = 'refunded' and new.payment_status <> 'refunded' then raise exception 'payment_immutable' using errcode = '55000'; end if;
  if old.payment_status = 'successful' and new.payment_status not in ('successful', 'refunded') then raise exception 'payment_immutable' using errcode = '55000'; end if;
  return new;
end $$;
create trigger book_purchases_guard before update on public.book_purchases for each row execute function private.purchase_guard();

-- ---------------------------------------------------------------------------------------------------------
-- 3. payment_events (webhook log, idempotency), refunds, payment_audit_log
-- ---------------------------------------------------------------------------------------------------------
create table public.payment_events (
  id            uuid primary key default gen_random_uuid(),
  event_key     text not null,                                -- event type + Paystack object id + reference: one row per distinct event
  event_type    text not null,
  reference     text,
  result        text not null default 'processing',
  error         text,
  attempts      integer not null default 1,
  payload       jsonb,                                        -- sanitised subset only (no card/bank details)
  received_at   timestamptz not null default now(),
  processed_at  timestamptz,
  constraint payment_events_key_unique unique (event_key),
  constraint payment_events_result check (result in ('processing', 'processed', 'ignored', 'rejected', 'error'))
);
create index payment_events_reference_idx on public.payment_events (reference);

create table public.refunds (
  id                    uuid primary key default gen_random_uuid(),
  purchase_id           uuid not null references public.book_purchases (id) on delete restrict,
  transaction_reference text not null,
  amount                numeric(12, 2) not null,
  reason                text,
  status                text not null default 'requested',
  gateway_refund_ref    text,
  note                  text,
  source                text not null default 'admin',
  requested_by          uuid references auth.users (id) on delete set null,
  processed_by          uuid references auth.users (id) on delete set null,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  processed_at          timestamptz,
  constraint refunds_amount check (amount > 0),
  constraint refunds_status check (status in ('requested', 'processing', 'completed', 'failed', 'rejected')),
  constraint refunds_source check (source in ('admin', 'paystack_webhook')),
  constraint refunds_reason_len check (reason is null or char_length(reason) <= 500),
  constraint refunds_note_len check (note is null or char_length(note) <= 500)
);
create index refunds_purchase_idx on public.refunds (purchase_id);
create trigger refunds_touch before update on public.refunds for each row execute function private.touch_updated_at();

create table public.payment_audit_log (
  id          bigint generated always as identity primary key,
  at          timestamptz not null default now(),
  actor_id    uuid,
  actor_role  text not null,
  action      text not null,
  purchase_id uuid,
  reference   text,
  details     jsonb not null default '{}'::jsonb,
  constraint payment_audit_actor check (actor_role in ('system', 'admin', 'student'))
);
create index payment_audit_purchase_idx on public.payment_audit_log (purchase_id, at desc);

alter table public.payment_settings  enable row level security;
alter table public.payment_events    enable row level security;
alter table public.refunds           enable row level security;
alter table public.payment_audit_log enable row level security;
revoke all on public.payment_settings, public.payment_events, public.refunds, public.payment_audit_log from public, anon, authenticated;
grant select on public.payment_settings, public.payment_events, public.refunds, public.payment_audit_log to authenticated;
create policy payment_settings_admin_select on public.payment_settings  for select to authenticated using (public.is_admin());
create policy payment_events_admin_select   on public.payment_events    for select to authenticated using (public.is_admin());
create policy refunds_admin_select          on public.refunds           for select to authenticated using (public.is_admin());
create policy payment_audit_admin_select    on public.payment_audit_log for select to authenticated using (public.is_admin());
-- (no insert/update/delete grants for authenticated: all writes go through the security-definer functions below)

-- The books table was already readable only per Phase 4 rules; book_purchases keeps the Phase 4 select policies
-- (own rows / admin) and still has NO insert/update/delete grant for authenticated.

-- ---------------------------------------------------------------------------------------------------------
-- 4. audit helper and fee formula
-- ---------------------------------------------------------------------------------------------------------
create function private.audit(p_actor uuid, p_role text, p_action text, p_purchase uuid, p_reference text, p_details jsonb default '{}'::jsonb)
returns void language sql set search_path = '' as $$
  insert into public.payment_audit_log (actor_id, actor_role, action, purchase_id, reference, details)
  values (p_actor, p_role, p_action, p_purchase, p_reference, coalesce(p_details, '{}'::jsonb));
$$;

-- Fee the STUDENT pays on top of the price so that the owner still receives the intended price.
-- Paystack's published method ("pass the transaction charges to customers"):
--   Final = ((Price + FlatFee) / (1 - DecimalFee)) + 0.01 ;  if the fee would exceed the cap: Final = Price + Cap.
-- The flat fee is waived when the transaction is below the waiver threshold. All inputs come from payment_settings.
create function private.calc_customer_fee(p_price numeric, p_percent numeric, p_flat numeric, p_waived_below numeric, p_cap numeric)
returns numeric language plpgsql immutable set search_path = '' as $$
declare v_total numeric; v_fee numeric;
begin
  if p_price is null or p_price <= 0 then return 0; end if;
  v_total := ceil(p_price / (1 - p_percent) * 100) / 100 + 0.01;                       -- try with the flat fee waived
  if not (p_waived_below > 0 and v_total < p_waived_below) then
    v_total := ceil((p_price + p_flat) / (1 - p_percent) * 100) / 100 + 0.01;
  end if;
  v_fee := v_total - p_price;
  if v_fee > p_cap then v_fee := p_cap; end if;
  return round(v_fee, 2);
end $$;

-- One decision for "what may this student buy and what does it cost" - used for the checkout preview AND for
-- creating the payment, so they can never disagree.
create function private.quote(p_student uuid, p_book uuid, p_type text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  pr public.profiles; b public.books; s public.payment_settings;
  v_price numeric; v_fee numeric := 0; v_enabled boolean;
begin
  if p_type is null or p_type not in ('read_online', 'download') then raise exception 'invalid_type' using errcode = '22023'; end if;
  select * into pr from public.profiles where id = p_student;
  if not found or pr.account_status <> 'active' then raise exception 'student_not_active' using errcode = '42501'; end if;
  select * into b from public.books where id = p_book and status = 'published'
    and (applies_to_all or department_id = pr.department_id);
  if not found then raise exception 'book_not_available' using errcode = 'P0002'; end if;
  v_enabled := case p_type when 'read_online' then b.read_enabled else b.download_enabled end;
  v_price   := case p_type when 'read_online' then b.read_price   else b.download_price   end;
  if not v_enabled then raise exception 'product_not_offered' using errcode = '55000'; end if;
  if v_price <= 0 then raise exception 'free_product' using errcode = '22023'; end if;
  if exists (select 1 from public.book_access a where a.student_id = p_student and a.book_id = p_book and a.access_type = p_type
             and a.status = 'active' and (a.expires_at is null or a.expires_at > now())) then
    raise exception 'already_owned' using errcode = '23505';
  end if;
  select * into s from public.payment_settings where id;
  if s.fee_mode = 'customer' then
    v_fee := private.calc_customer_fee(v_price, s.fee_percent, s.fee_flat, s.fee_flat_waived_below, s.fee_cap);
  end if;
  return jsonb_build_object('book_id', b.id, 'title', b.title, 'purchase_type', p_type, 'price', v_price, 'fee', v_fee,
    'total', v_price + v_fee, 'currency', s.currency, 'fee_mode', s.fee_mode, 'payments_enabled', s.payments_enabled,
    'student_name', pr.full_name, 'student_email', pr.email);
end $$;
revoke all on function private.quote(uuid, uuid, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 5. Student-facing functions (authenticated)
-- ---------------------------------------------------------------------------------------------------------
-- Checkout preview. Read-only. The price shown here is recomputed again on the server when the payment is created.
create function public.quote_book_payment(p_book_id uuid, p_type text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  return private.quote((select auth.uid()), p_book_id, p_type);
end $$;
revoke all on function public.quote_book_payment(uuid, text) from public, anon, authenticated;
grant execute on function public.quote_book_payment(uuid, text) to authenticated;

create function private.sweep_abandoned() returns void language sql set search_path = '' as $$
  update public.book_purchases set payment_status = 'abandoned', gateway_status = coalesce(gateway_status, 'expired')
  where payment_status = 'pending' and created_at < now() - interval '60 minutes';
$$;

-- The student's own payment history. Only their own rows (auth.uid()).
create function public.my_payments() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  perform private.sweep_abandoned();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', p.id, 'reference', p.transaction_reference, 'book_id', p.book_id, 'title', b.title, 'purchase_type', p.purchase_type,
      'price', p.price_amount, 'fee', p.fee_amount, 'amount', p.amount, 'currency', p.currency,
      'payment_status', p.payment_status, 'access_status', p.access_status, 'created_at', p.created_at, 'paid_at', p.paid_at,
      'refunded_amount', p.refunded_amount) order by p.created_at desc)
    from public.book_purchases p join public.books b on b.id = p.book_id where p.student_id = v_uid), '[]'::jsonb);
end $$;
revoke all on function public.my_payments() from public, anon, authenticated;
grant execute on function public.my_payments() to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 6. Server-only functions (service_role: the Paystack Edge Functions)
-- ---------------------------------------------------------------------------------------------------------
-- Creates (or re-uses) the pending payment. The price comes from the database, never from the caller.
create function public.create_payment_intent(p_student_id uuid, p_book_id uuid, p_type text, p_live_key boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  q jsonb; s public.payment_settings; p public.book_purchases; v_ref text;
begin
  select * into s from public.payment_settings where id;
  if not s.payments_enabled then raise exception 'payments_disabled' using errcode = '55000'; end if;
  -- a LIVE Paystack key is refused until the owner has explicitly approved live mode in Payment Settings
  if p_live_key and not s.live_mode_approved then raise exception 'live_mode_not_approved' using errcode = '55000'; end if;
  q := private.quote(p_student_id, p_book_id, p_type);
  perform pg_advisory_xact_lock(hashtextextended(p_student_id::text || p_book_id::text || p_type, 0));
  perform private.sweep_abandoned();
  select * into p from public.book_purchases where student_id = p_student_id and book_id = p_book_id and purchase_type = p_type and payment_status = 'pending';
  if found then
    if p.amount = (q ->> 'total')::numeric and p.authorization_url is not null then
      return jsonb_build_object('reference', p.transaction_reference, 'total', p.amount, 'total_kobo', round(p.amount * 100)::bigint,
        'email', q ->> 'student_email', 'authorization_url', p.authorization_url, 'access_code', p.access_code, 'reused', true, 'quote', q);
    end if;
    update public.book_purchases set payment_status = 'abandoned', failure_reason = 'superseded' where id = p.id;
  end if;
  v_ref := 'NPA-' || upper(replace(gen_random_uuid()::text, '-', ''));
  insert into public.book_purchases (student_id, book_id, purchase_type, amount, price_amount, fee_amount, fee_mode, currency,
                                     payment_status, verification_status, access_status, transaction_reference)
  values (p_student_id, p_book_id, p_type, (q ->> 'total')::numeric, (q ->> 'price')::numeric, (q ->> 'fee')::numeric, q ->> 'fee_mode',
          q ->> 'currency', 'pending', 'unverified', 'pending', v_ref) returning * into p;
  perform private.audit(p_student_id, 'student', 'payment_initiated', p.id, v_ref, q - 'student_email' - 'student_name');
  return jsonb_build_object('reference', v_ref, 'total', p.amount, 'total_kobo', round(p.amount * 100)::bigint,
    'email', q ->> 'student_email', 'authorization_url', null, 'access_code', null, 'reused', false, 'quote', q);
end $$;

create function public.attach_payment_gateway(p_reference text, p_access_code text, p_authorization_url text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.book_purchases set access_code = p_access_code, authorization_url = p_authorization_url, gateway_status = 'initialized'
  where transaction_reference = p_reference and payment_status = 'pending';
end $$;

create function public.mark_payment_init_failed(p_reference text, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare p public.book_purchases;
begin
  update public.book_purchases set payment_status = 'failed', failure_reason = left(coalesce(p_reason, 'init_failed'), 200)
  where transaction_reference = p_reference and payment_status = 'pending' returning * into p;
  if found then perform private.audit(null, 'system', 'payment_init_failed', p.id, p_reference, jsonb_build_object('reason', left(coalesce(p_reason, ''), 200))); end if;
end $$;

-- THE ONLY WAY a payment becomes successful and access is granted. Called by the Edge Functions with the data Paystack
-- itself returned from its verify API (never with data from the browser).
create function public.record_verified_payment(p_reference text, p_gateway_status text, p_amount_kobo bigint, p_currency text,
                                               p_fees_kobo bigint, p_email text, p_paid_at timestamptz, p_channel text, p_source text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare p public.book_purchases; v_email text;
begin
  select * into p from public.book_purchases where transaction_reference = p_reference for update;
  if not found then raise exception 'unknown_reference' using errcode = 'P0002'; end if;
  if p.payment_status in ('successful', 'refunded') then
    perform private.audit(null, 'system', 'duplicate_confirmation', p.id, p_reference, jsonb_build_object('source', p_source));
    return jsonb_build_object('result', 'already_processed', 'payment_status', p.payment_status, 'purchase_id', p.id);
  end if;

  if p_gateway_status = 'success' then
    select lower(email) into v_email from public.profiles where id = p.student_id;
    if p_currency is distinct from p.currency
       or p_amount_kobo is distinct from round(p.amount * 100)::bigint
       or (p_email is not null and lower(p_email) is distinct from v_email) then
      update public.book_purchases set verification_status = 'mismatch', gateway_status = 'success', failure_reason = 'verification_mismatch' where id = p.id;
      perform private.audit(null, 'system', 'verification_mismatch', p.id, p_reference,
        jsonb_build_object('source', p_source, 'expected_kobo', round(p.amount * 100)::bigint, 'paid_kobo', p_amount_kobo, 'currency', p_currency));
      return jsonb_build_object('result', 'mismatch', 'payment_status', p.payment_status, 'purchase_id', p.id);
    end if;
    update public.book_purchases set payment_status = 'successful', verification_status = 'verified', access_status = 'granted',
        paid_at = coalesce(p_paid_at, now()), gateway_status = 'success', gateway_channel = left(p_channel, 40),
        gateway_fee_actual = case when p_fees_kobo is null then null else p_fees_kobo / 100.0 end, failure_reason = null
      where id = p.id returning * into p;
    insert into public.book_access (student_id, book_id, access_type, status, source, purchase_id)
    values (p.student_id, p.book_id, p.purchase_type, 'active', 'purchase', p.id)
    on conflict (student_id, book_id, access_type) do update
      set status = 'active', source = 'purchase', purchase_id = excluded.purchase_id, granted_at = now(), expires_at = null;
    perform private.audit(null, 'system', 'payment_verified', p.id, p_reference, jsonb_build_object('source', p_source, 'amount_kobo', p_amount_kobo, 'fees_kobo', p_fees_kobo));
    return jsonb_build_object('result', 'granted', 'payment_status', p.payment_status, 'purchase_id', p.id, 'purchase_type', p.purchase_type, 'book_id', p.book_id);
  elsif p_gateway_status = 'failed' then
    update public.book_purchases set payment_status = 'failed', gateway_status = 'failed', failure_reason = 'gateway_failed' where id = p.id;
    perform private.audit(null, 'system', 'payment_failed', p.id, p_reference, jsonb_build_object('source', p_source));
    return jsonb_build_object('result', 'failed', 'payment_status', 'failed', 'purchase_id', p.id);
  elsif p_gateway_status = 'abandoned' then
    update public.book_purchases set payment_status = 'abandoned', gateway_status = 'abandoned' where id = p.id and payment_status = 'pending';
    return jsonb_build_object('result', 'abandoned', 'payment_status', 'abandoned', 'purchase_id', p.id);
  else
    update public.book_purchases set gateway_status = left(coalesce(p_gateway_status, 'unknown'), 40) where id = p.id;
    return jsonb_build_object('result', 'pending', 'payment_status', p.payment_status, 'purchase_id', p.id);
  end if;
end $$;

-- Webhook idempotency: returns true if this call should process the event (new, or a previous attempt errored / stalled).
create function public.claim_payment_event(p_key text, p_type text, p_reference text, p_payload jsonb) returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  insert into public.payment_events (event_key, event_type, reference, payload) values (p_key, p_type, p_reference, p_payload)
  on conflict (event_key) do update set attempts = public.payment_events.attempts + 1, result = 'processing', error = null, received_at = now()
    where public.payment_events.result = 'error' or (public.payment_events.result = 'processing' and public.payment_events.received_at < now() - interval '2 minutes')
  returning id into v_id;
  return v_id is not null;
end $$;

create function public.finish_payment_event(p_key text, p_result text, p_error text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.payment_events set result = p_result, error = left(p_error, 300), processed_at = now() where event_key = p_key;
end $$;

-- Refunds made in the Paystack Dashboard are reported by the signed refund webhook. Updates an existing request or
-- records the refund. Never creates access, only ever reduces it.
create function private.apply_refund(p_purchase public.book_purchases, p_refund_id uuid, p_actor uuid, p_role text)
returns void language plpgsql set search_path = '' as $$
declare v_total numeric;
begin
  select coalesce(sum(amount), 0) into v_total from public.refunds where purchase_id = p_purchase.id and status = 'completed';
  update public.book_purchases set refunded_amount = least(v_total, amount),
      payment_status = case when v_total >= price_amount then 'refunded' else payment_status end,
      access_status  = case when v_total >= price_amount then 'revoked' else access_status end
    where id = p_purchase.id;
  if v_total >= p_purchase.price_amount then
    update public.book_access set status = 'revoked' where purchase_id = p_purchase.id and source = 'purchase';
  end if;
  perform private.audit(p_actor, p_role, 'refund_completed', p_purchase.id, p_purchase.transaction_reference,
    jsonb_build_object('refund_id', p_refund_id, 'refunded_total', v_total, 'access_revoked', v_total >= p_purchase.price_amount));
end $$;

create function public.apply_refund_event(p_reference text, p_status text, p_amount_kobo bigint, p_refund_ref text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare p public.book_purchases; r public.refunds; v_amount numeric := p_amount_kobo / 100.0;
begin
  select * into p from public.book_purchases where transaction_reference = p_reference for update;
  if not found then return jsonb_build_object('result', 'unknown_reference'); end if;
  if p.payment_status not in ('successful', 'refunded') then return jsonb_build_object('result', 'not_refundable'); end if;
  if p_status not in ('processed', 'failed') then return jsonb_build_object('result', 'ignored'); end if;
  select * into r from public.refunds where purchase_id = p.id and status in ('requested', 'processing') and (amount = v_amount or v_amount is null)
    order by created_at limit 1 for update;
  if p_status = 'failed' then
    if found then update public.refunds set status = 'failed', gateway_refund_ref = left(p_refund_ref, 80), processed_at = now() where id = r.id; end if;
    return jsonb_build_object('result', 'refund_failed_recorded');
  end if;
  if not found then
    if v_amount is null or v_amount <= 0 or v_amount + p.refunded_amount > p.amount then return jsonb_build_object('result', 'amount_rejected'); end if;
    insert into public.refunds (purchase_id, transaction_reference, amount, reason, status, gateway_refund_ref, source, processed_at)
    values (p.id, p_reference, v_amount, 'Refund made in Paystack Dashboard', 'completed', left(p_refund_ref, 80), 'paystack_webhook', now()) returning * into r;
  else
    update public.refunds set status = 'completed', gateway_refund_ref = left(p_refund_ref, 80), processed_at = now() where id = r.id returning * into r;
  end if;
  perform private.apply_refund(p, r.id, null, 'system');
  return jsonb_build_object('result', 'refund_recorded', 'refund_id', r.id);
end $$;

-- Lets the verify Edge Function check that a reference belongs to the signed-in student before talking to Paystack.
create function public.payment_for_student(p_reference text, p_student_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare p public.book_purchases; v_title text;
begin
  select * into p from public.book_purchases where transaction_reference = p_reference and student_id = p_student_id;
  if not found then raise exception 'not_found' using errcode = 'P0002'; end if;
  select title into v_title from public.books where id = p.book_id;
  return jsonb_build_object('purchase_id', p.id, 'reference', p.transaction_reference, 'payment_status', p.payment_status,
    'verification_status', p.verification_status, 'purchase_type', p.purchase_type, 'book_id', p.book_id, 'title', v_title,
    'amount', p.amount, 'currency', p.currency, 'access_status', p.access_status);
end $$;

revoke all on function public.create_payment_intent(uuid, uuid, text, boolean), public.payment_for_student(text, uuid), public.attach_payment_gateway(text, text, text),
  public.mark_payment_init_failed(text, text),
  public.record_verified_payment(text, text, bigint, text, bigint, text, timestamptz, text, text),
  public.claim_payment_event(text, text, text, jsonb), public.finish_payment_event(text, text, text),
  public.apply_refund_event(text, text, bigint, text) from public, anon, authenticated;
grant execute on function public.create_payment_intent(uuid, uuid, text, boolean), public.payment_for_student(text, uuid), public.attach_payment_gateway(text, text, text),
  public.mark_payment_init_failed(text, text),
  public.record_verified_payment(text, text, bigint, text, bigint, text, timestamptz, text, text),
  public.claim_payment_event(text, text, text, jsonb), public.finish_payment_event(text, text, text),
  public.apply_refund_event(text, text, bigint, text) to service_role;
revoke all on function private.apply_refund(public.book_purchases, uuid, uuid, text) from public, anon, authenticated;
revoke all on function private.sweep_abandoned() from public, anon, authenticated;
revoke all on function private.audit(uuid, text, text, uuid, text, jsonb) from public, anon, authenticated;
revoke all on function private.calc_customer_fee(numeric, numeric, numeric, numeric, numeric) from public, anon, authenticated;

-- The Phase 4 placeholder is removed: there is no longer any function that creates a paid purchase without a payment.
drop function public.fulfil_book_purchase(uuid, uuid, text, numeric, text, text);

-- ---------------------------------------------------------------------------------------------------------
-- 7. Administrator functions (authenticated + is_admin())
-- ---------------------------------------------------------------------------------------------------------
create function public.admin_update_payment_settings(p_fee_mode text, p_fee_percent numeric, p_fee_flat numeric, p_waived_below numeric,
                                                     p_fee_cap numeric, p_payments_enabled boolean, p_live_mode_approved boolean)
returns public.payment_settings language plpgsql security definer set search_path = '' as $$
declare s public.payment_settings; o public.payment_settings;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into o from public.payment_settings where id;
  update public.payment_settings set fee_mode = p_fee_mode, fee_percent = p_fee_percent, fee_flat = p_fee_flat,
      fee_flat_waived_below = p_waived_below, fee_cap = p_fee_cap, payments_enabled = p_payments_enabled,
      live_mode_approved = p_live_mode_approved, updated_by = (select auth.uid())
    where id returning * into s;
  perform private.audit((select auth.uid()), 'admin', 'settings_updated', null, null,
    jsonb_build_object('old', to_jsonb(o) - 'updated_by', 'new', to_jsonb(s) - 'updated_by'));
  return s;
end $$;

create function public.admin_payments_search(p_search text default null, p_status text default null, p_from date default null,
                                             p_to date default null, p_limit integer default 25, p_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_like text; v_total bigint; v_rows jsonb;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.sweep_abandoned();
  p_limit := least(greatest(coalesce(p_limit, 25), 1), 100); p_offset := greatest(coalesce(p_offset, 0), 0);
  v_like := case when nullif(btrim(p_search), '') is null then null
                 else '%' || replace(replace(replace(btrim(p_search), '\', '\\'), '%', '\%'), '_', '\_') || '%' end;
  with f as (
    select p.id from public.book_purchases p join public.profiles s on s.id = p.student_id
    where (v_like is null or s.full_name ilike v_like or s.email ilike v_like or p.transaction_reference ilike v_like)
      and (nullif(p_status, '') is null or p.payment_status = p_status)
      and (p_from is null or p.created_at >= p_from::timestamptz)
      and (p_to is null or p.created_at < (p_to + 1)::timestamptz))
  select count(*) into v_total from f;
  select coalesce(jsonb_agg(x order by (x ->> 'created_at') desc), '[]'::jsonb) into v_rows from (
    select jsonb_build_object('id', p.id, 'reference', p.transaction_reference, 'student_name', s.full_name, 'student_email', s.email,
      'book_id', p.book_id, 'title', b.title, 'purchase_type', p.purchase_type, 'price', p.price_amount, 'fee', p.fee_amount,
      'amount', p.amount, 'currency', p.currency, 'fee_mode', p.fee_mode, 'gateway_fee_actual', p.gateway_fee_actual,
      'channel', p.gateway_channel, 'payment_status', p.payment_status, 'verification_status', p.verification_status,
      'access_status', p.access_status, 'created_at', p.created_at, 'paid_at', p.paid_at, 'refunded_amount', p.refunded_amount) as x
    from public.book_purchases p join public.profiles s on s.id = p.student_id join public.books b on b.id = p.book_id
    where (v_like is null or s.full_name ilike v_like or s.email ilike v_like or p.transaction_reference ilike v_like)
      and (nullif(p_status, '') is null or p.payment_status = p_status)
      and (p_from is null or p.created_at >= p_from::timestamptz)
      and (p_to is null or p.created_at < (p_to + 1)::timestamptz)
    order by p.created_at desc limit p_limit offset p_offset) q;
  return jsonb_build_object('total', v_total, 'rows', v_rows);
end $$;

create function public.admin_payment_detail(p_purchase_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare p public.book_purchases;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into p from public.book_purchases where id = p_purchase_id;
  if not found then raise exception 'not_found' using errcode = 'P0002'; end if;
  return jsonb_build_object(
    'audit', coalesce((select jsonb_agg(jsonb_build_object('at', a.at, 'role', a.actor_role, 'action', a.action, 'details', a.details) order by a.at) from public.payment_audit_log a where a.purchase_id = p.id), '[]'::jsonb),
    'events', coalesce((select jsonb_agg(jsonb_build_object('at', e.received_at, 'type', e.event_type, 'result', e.result, 'attempts', e.attempts) order by e.received_at) from public.payment_events e where e.reference = p.transaction_reference), '[]'::jsonb),
    'refunds', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'amount', r.amount, 'status', r.status, 'reason', r.reason, 'note', r.note, 'gateway_refund_ref', r.gateway_refund_ref, 'source', r.source, 'created_at', r.created_at) order by r.created_at) from public.refunds r where r.purchase_id = p.id), '[]'::jsonb));
end $$;

-- Real figures from successful, VERIFIED records only. Nothing is estimated.
create function public.admin_payment_stats() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  perform private.sweep_abandoned();
  return jsonb_build_object(
    'successful', (select count(*) from public.book_purchases where payment_status = 'successful' and verification_status = 'verified'),
    'pending',    (select count(*) from public.book_purchases where payment_status = 'pending'),
    'failed',     (select count(*) from public.book_purchases where payment_status = 'failed'),
    'abandoned',  (select count(*) from public.book_purchases where payment_status = 'abandoned'),
    'refunded',   (select count(*) from public.book_purchases where payment_status = 'refunded'),
    'mismatch',   (select count(*) from public.book_purchases where verification_status = 'mismatch'),
    'collected_total', (select coalesce(sum(amount), 0) from public.book_purchases where payment_status in ('successful', 'refunded') and verification_status = 'verified'),
    'book_revenue',    (select coalesce(sum(price_amount), 0) from public.book_purchases where payment_status in ('successful', 'refunded') and verification_status = 'verified'),
    'fees_charged_to_students', (select coalesce(sum(fee_amount), 0) from public.book_purchases where payment_status in ('successful', 'refunded') and verification_status = 'verified'),
    'paystack_fees_reported',   (select coalesce(sum(gateway_fee_actual), 0) from public.book_purchases where payment_status in ('successful', 'refunded') and verification_status = 'verified'),
    'refunded_total',  (select coalesce(sum(amount), 0) from public.refunds where status = 'completed'),
    'refund_requests_open', (select count(*) from public.refunds where status in ('requested', 'processing')),
    'currency', 'NGN');
end $$;

create function public.admin_request_refund(p_purchase_id uuid, p_amount numeric, p_reason text) returns public.refunds
language plpgsql security definer set search_path = '' as $$
declare p public.book_purchases; r public.refunds; v_open numeric;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into p from public.book_purchases where id = p_purchase_id for update;
  if not found then raise exception 'not_found' using errcode = 'P0002'; end if;
  if p.payment_status <> 'successful' or p.verification_status <> 'verified' then raise exception 'not_refundable' using errcode = '55000'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'invalid_amount' using errcode = '22023'; end if;
  select coalesce(sum(amount), 0) into v_open from public.refunds where purchase_id = p.id and status in ('requested', 'processing', 'completed');
  if v_open + p_amount > p.amount then raise exception 'refund_exceeds_payment' using errcode = '22023'; end if;
  insert into public.refunds (purchase_id, transaction_reference, amount, reason, status, requested_by)
  values (p.id, p.transaction_reference, p_amount, left(nullif(btrim(p_reason), ''), 500), 'requested', (select auth.uid())) returning * into r;
  perform private.audit((select auth.uid()), 'admin', 'refund_requested', p.id, p.transaction_reference, jsonb_build_object('refund_id', r.id, 'amount', p_amount));
  return r;
end $$;

-- Manual refunds: the administrator refunds in the Paystack Dashboard, then records the outcome here (with Paystack's refund reference).
create function public.admin_update_refund(p_refund_id uuid, p_status text, p_note text, p_gateway_refund_ref text) returns public.refunds
language plpgsql security definer set search_path = '' as $$
declare r public.refunds; p public.book_purchases;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into r from public.refunds where id = p_refund_id for update;
  if not found then raise exception 'not_found' using errcode = 'P0002'; end if;
  if p_status not in ('processing', 'completed', 'failed', 'rejected') then raise exception 'invalid_status' using errcode = '22023'; end if;
  if r.status in ('completed', 'failed', 'rejected') then raise exception 'refund_closed' using errcode = '55000'; end if;
  if p_status = 'completed' and char_length(btrim(coalesce(p_gateway_refund_ref, ''))) < 3 then raise exception 'gateway_reference_required' using errcode = '22023'; end if;
  update public.refunds set status = p_status, note = left(nullif(btrim(p_note), ''), 500), gateway_refund_ref = left(nullif(btrim(p_gateway_refund_ref), ''), 80),
      processed_by = (select auth.uid()), processed_at = case when p_status = 'processing' then null else now() end
    where id = r.id returning * into r;
  select * into p from public.book_purchases where id = r.purchase_id for update;
  if p_status = 'completed' then perform private.apply_refund(p, r.id, (select auth.uid()), 'admin');
  else perform private.audit((select auth.uid()), 'admin', 'refund_' || p_status, p.id, p.transaction_reference, jsonb_build_object('refund_id', r.id)); end if;
  return r;
end $$;

revoke all on function public.admin_update_payment_settings(text, numeric, numeric, numeric, numeric, boolean, boolean),
  public.admin_payments_search(text, text, date, date, integer, integer), public.admin_payment_detail(uuid), public.admin_payment_stats(),
  public.admin_request_refund(uuid, numeric, text), public.admin_update_refund(uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.admin_update_payment_settings(text, numeric, numeric, numeric, numeric, boolean, boolean),
  public.admin_payments_search(text, text, date, date, integer, integer), public.admin_payment_detail(uuid), public.admin_payment_stats(),
  public.admin_request_refund(uuid, numeric, text), public.admin_update_refund(uuid, text, text, text) to authenticated;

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
