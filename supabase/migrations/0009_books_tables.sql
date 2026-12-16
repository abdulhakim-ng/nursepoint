-- NursePoint Academy - Phase 4 - migration 0009: books, purchases, access entitlements, reading history (tables, constraints, triggers)
-- Run AFTER migrations 0001-0008. Do not edit those files; every Phase 4 change is in 0009-0011.
-- RLS, grants and functions are in 0010. Storage buckets and storage policies are in 0011.

-- ---------------------------------------------------------------------------------------------------------
-- books. department_id is NULL only when applies_to_all is true ("ALL DEPARTMENTS").
-- Two INDEPENDENT products: Read Online (read_enabled + read_price) and Download (download_enabled + download_price).
--   enabled = false  -> that product is not sold/offered for this book ("not available")
--   enabled = true, price = 0 -> free
--   enabled = true, price > 0 -> paid
-- The PDF itself is NOT stored in this table: it lives in the PRIVATE storage bucket 'book-files'
-- (see 0011). pdf_size_bytes is set once the admin has uploaded it; a book cannot be published without it.
-- ---------------------------------------------------------------------------------------------------------
create table public.books (
  id                 uuid primary key default gen_random_uuid(),
  title              text not null,
  author             text not null,
  description        text not null default '',
  table_of_contents  text not null default '',
  department_id      uuid references public.departments (id) on delete restrict,
  applies_to_all     boolean not null default false,
  subject            text not null default '',
  publication_year   smallint,
  isbn               text,
  read_enabled       boolean not null default true,
  read_price         numeric(12, 2) not null default 0,
  download_enabled   boolean not null default true,
  download_price     numeric(12, 2) not null default 0,
  cover_image_path   text,
  pdf_size_bytes     bigint,
  pdf_updated_at     timestamptz,
  status             text not null default 'draft',
  featured           boolean not null default false,
  published_at       timestamptz,
  created_by         uuid references auth.users (id) on delete set null,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  constraint books_title_len       check (char_length(title) between 2 and 200),
  constraint books_author_len      check (char_length(author) between 2 and 150),
  constraint books_description_len check (char_length(description) <= 5000),
  constraint books_toc_len         check (char_length(table_of_contents) <= 10000),
  constraint books_subject_len     check (char_length(subject) <= 80),
  constraint books_dept_scope      check ((applies_to_all and department_id is null)
                                       or (not applies_to_all and department_id is not null)),
  constraint books_year_range      check (publication_year is null or publication_year between 1900 and 2100),
  constraint books_isbn_format     check (isbn is null or isbn ~ '^([0-9]{9}[0-9X]|[0-9]{13})$'),
  constraint books_read_price      check (read_price >= 0 and read_price <= 10000000),
  constraint books_download_price  check (download_price >= 0 and download_price <= 10000000),
  constraint books_status_allowed  check (status in ('draft', 'published')),
  constraint books_pdf_size        check (pdf_size_bytes is null or pdf_size_bytes between 1 and 26214400),
  constraint books_cover_path      check (cover_image_path is null
                                       or (char_length(cover_image_path) <= 120
                                           and cover_image_path ~ '^[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*\.(jpg|jpeg|png|webp)$')),
  -- a published book must have its PDF uploaded and at least one way to be accessed
  constraint books_publish_ready   check (status <> 'published' or (pdf_size_bytes is not null and (read_enabled or download_enabled)))
);
create index books_department_idx   on public.books (department_id);
create index books_status_dept_idx  on public.books (status, department_id);
create index books_featured_idx     on public.books (featured) where featured;
create index books_created_at_idx   on public.books (created_at desc);
create index books_subject_idx      on public.books (lower(subject));
create unique index books_isbn_key  on public.books (isbn) where isbn is not null;

create function private.books_before_write() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.title             := btrim(new.title);
  new.author            := btrim(new.author);
  new.description       := btrim(coalesce(new.description, ''));
  new.table_of_contents := btrim(coalesce(new.table_of_contents, ''));
  new.subject           := btrim(coalesce(new.subject, ''));
  if new.isbn is not null then
    new.isbn := upper(regexp_replace(new.isbn, '[\s-]', '', 'g'));
    if new.isbn = '' then new.isbn := null; end if;
  end if;
  if tg_op = 'INSERT' then
    new.created_by := auth.uid();
    new.created_at := now();
    if new.pdf_size_bytes is not null then new.pdf_updated_at := now(); end if;
  elsif new.pdf_size_bytes is distinct from old.pdf_size_bytes then
    new.pdf_updated_at := case when new.pdf_size_bytes is null then null else now() end;
  end if;
  new.updated_at := now();
  if new.status = 'published' and new.published_at is null then
    new.published_at := now();
  end if;
  return new;
end $$;
create trigger books_before_write before insert or update on public.books
  for each row execute function private.books_before_write();

-- ---------------------------------------------------------------------------------------------------------
-- book_purchases: the money record (one row per payment). Written ONLY by the server-side function
-- public.fulfil_book_purchase (service role, used by the Payments phase after a VERIFIED payment).
-- ---------------------------------------------------------------------------------------------------------
create table public.book_purchases (
  id                    uuid primary key default gen_random_uuid(),
  student_id            uuid not null references public.profiles (id) on delete restrict,
  book_id               uuid not null references public.books (id) on delete restrict,
  purchase_type         text not null,
  amount                numeric(12, 2) not null,
  currency              text not null default 'NGN',
  payment_status        text not null default 'pending',
  access_status         text not null default 'pending',
  transaction_reference text,
  purchased_at          timestamptz not null default now(),
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  constraint book_purchases_type_allowed   check (purchase_type in ('read_online', 'download')),
  constraint book_purchases_amount         check (amount >= 0),
  constraint book_purchases_currency       check (currency ~ '^[A-Z]{3}$'),
  constraint book_purchases_payment_status check (payment_status in ('pending', 'paid', 'failed', 'refunded')),
  constraint book_purchases_access_status  check (access_status in ('pending', 'granted', 'revoked')),
  constraint book_purchases_reference_len  check (transaction_reference is null or char_length(transaction_reference) between 3 and 120)
);
create unique index book_purchases_reference_key on public.book_purchases (transaction_reference) where transaction_reference is not null;
create index book_purchases_student_idx on public.book_purchases (student_id, purchased_at desc);
create index book_purchases_book_idx    on public.book_purchases (book_id);

-- ---------------------------------------------------------------------------------------------------------
-- book_access: the entitlement. One row per student per book per product. This is what the database checks
-- before anyone can read or download a paid PDF. Read Online and Download are SEPARATE rows: buying one never
-- grants the other.
-- ---------------------------------------------------------------------------------------------------------
create table public.book_access (
  id          uuid primary key default gen_random_uuid(),
  student_id  uuid not null references public.profiles (id) on delete cascade,
  book_id     uuid not null references public.books (id) on delete restrict,
  access_type text not null,
  status      text not null default 'active',
  source      text not null,
  purchase_id uuid references public.book_purchases (id) on delete set null,
  granted_by  uuid references auth.users (id) on delete set null,
  granted_at  timestamptz not null default now(),
  expires_at  timestamptz,
  updated_at  timestamptz not null default now(),
  constraint book_access_type_allowed   check (access_type in ('read_online', 'download')),
  constraint book_access_status_allowed check (status in ('active', 'revoked')),
  constraint book_access_source_allowed check (source in ('purchase', 'admin_grant')),
  constraint book_access_unique unique (student_id, book_id, access_type)
);
create index book_access_book_idx    on public.book_access (book_id);
create index book_access_student_idx on public.book_access (student_id);

-- ---------------------------------------------------------------------------------------------------------
-- reading_history: last page per student per book (reading progress).
-- ---------------------------------------------------------------------------------------------------------
create table public.reading_history (
  id           uuid primary key default gen_random_uuid(),
  student_id   uuid not null references public.profiles (id) on delete cascade,
  book_id      uuid not null references public.books (id) on delete cascade,
  last_page    integer not null default 1,
  page_count   integer,
  last_read_at timestamptz not null default now(),
  constraint reading_history_page  check (last_page between 1 and 100000),
  constraint reading_history_count check (page_count is null or page_count between 1 and 100000),
  constraint reading_history_unique unique (student_id, book_id)
);
create index reading_history_student_idx on public.reading_history (student_id, last_read_at desc);

create function private.touch_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin new.updated_at := now(); return new; end $$;
create trigger book_purchases_touch before update on public.book_purchases for each row execute function private.touch_updated_at();
create trigger book_access_touch    before update on public.book_access    for each row execute function private.touch_updated_at();
