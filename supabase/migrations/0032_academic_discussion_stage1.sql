-- NursePoint Academy - ACADEMIC DISCUSSION, STAGE 1 - migration 0032 (local branch academic-discussion-stage1; NOT applied to production).
-- ADDITIVE ONLY: three new tables, one trigger function, helper and public functions. No existing table, function, policy or grant is changed.
-- Requires 0001-0031. Rollback: supabase/rollback/0032_rollback.sql.
--
-- Security model (same as the Event Center): RLS is ON for every table and NO grant/policy exists for anon or authenticated, so nobody can read or write a
-- table directly. Every operation is a SECURITY DEFINER function with a fixed search_path that
--   * requires an ACTIVE student who is NOT an administrator (an administrator's own student profile can never be used to take part),
--   * never returns e-mail, phone or any internal user id (authors appear as "First L." plus initials),
--   * enforces ownership, state, validation and rate limits on the server.
-- Student-written content is never hard-deleted by students: "delete" sets status 'deleted' (rows stay for the rate limit and for future moderation).

-- 1. tables ------------------------------------------------------------------------------------------------------------------------------------
create table public.discussion_categories (
  id            uuid primary key default gen_random_uuid(),
  slug          text not null unique,
  name          text not null,
  kind          text not null,
  department_id uuid references public.departments (id) on delete restrict,
  sort_order    int  not null default 0,
  is_active     boolean not null default true,
  created_at    timestamptz not null default now(),
  constraint dc_kind check (kind in ('department', 'topic')),
  constraint dc_name check (char_length(btrim(name)) between 2 and 80),
  constraint dc_dept check ((kind = 'department') = (department_id is not null))
);
create unique index discussion_categories_department_uq on public.discussion_categories (department_id) where department_id is not null;

create table public.discussions (
  id               uuid primary key default gen_random_uuid(),
  category_id      uuid not null references public.discussion_categories (id) on delete restrict,
  author_id        uuid not null references public.profiles (id) on delete cascade,
  title            text not null,
  body             text not null,
  status           text not null default 'open',
  is_pinned        boolean not null default false,
  is_featured      boolean not null default false,
  reply_count      int  not null default 0,
  last_activity_at timestamptz not null default now(),
  created_at       timestamptz not null default now(),
  edited_at        timestamptz,
  constraint di_status check (status in ('open', 'closed', 'hidden', 'deleted')),
  constraint di_title  check (char_length(title) between 5 and 150),
  constraint di_body   check (char_length(body) between 10 and 4000),
  constraint di_count  check (reply_count >= 0)
);
create index discussions_feed_idx   on public.discussions (last_activity_at desc, id desc) where status in ('open', 'closed');
create index discussions_cat_idx    on public.discussions (category_id, last_activity_at desc, id desc) where status in ('open', 'closed');
create index discussions_author_idx on public.discussions (author_id, created_at desc);

create table public.discussion_replies (
  id            uuid primary key default gen_random_uuid(),
  discussion_id uuid not null references public.discussions (id) on delete cascade,
  author_id     uuid not null references public.profiles (id) on delete cascade,
  body          text not null,
  status        text not null default 'visible',
  created_at    timestamptz not null default now(),
  edited_at     timestamptz,
  constraint dr_status check (status in ('visible', 'hidden', 'deleted')),
  constraint dr_body   check (char_length(body) between 2 and 2000)
);
create index discussion_replies_thread_idx on public.discussion_replies (discussion_id, created_at, id);
create index discussion_replies_author_idx on public.discussion_replies (author_id, created_at desc, id desc);

alter table public.discussion_categories enable row level security;
alter table public.discussions enable row level security;
alter table public.discussion_replies enable row level security;
revoke all on public.discussion_categories, public.discussions, public.discussion_replies from public, anon, authenticated;

-- 2. categories: the three OFFICIAL departments (linked to the departments table) and the five academic topics (kept separate) --------------------
insert into public.discussion_categories (slug, name, kind, department_id, sort_order)
select d.slug, d.name, 'department', d.id, case d.slug when 'general-nursing' then 1 when 'community-nursing' then 2 when 'midwifery' then 3 else 9 end
  from public.departments d where d.slug in ('general-nursing', 'community-nursing', 'midwifery')
on conflict (slug) do nothing;
insert into public.discussion_categories (slug, name, kind, sort_order) values
  ('anatomy-physiology', 'Anatomy & Physiology', 'topic', 10),
  ('pharmacology', 'Pharmacology', 'topic', 11),
  ('medical-surgical-nursing', 'Medical-Surgical Nursing', 'topic', 12),
  ('research-projects', 'Research & Projects', 'topic', 13),
  ('general-academic', 'General Academic', 'topic', 14)
on conflict (slug) do nothing;

-- 3. helpers -------------------------------------------------------------------------------------------------------------------------------------
-- an administrator must never take part through a student profile: checked in every function AND by a trigger on insert (defence in depth)
create function private.discussion_author_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.admins a where a.id = new.author_id) then raise exception 'admin_cannot_participate' using errcode = '42501'; end if;
  return new;
end $$;
create trigger discussions_author_guard        before insert on public.discussions        for each row execute function private.discussion_author_guard();
create trigger discussion_replies_author_guard before insert on public.discussion_replies for each row execute function private.discussion_author_guard();

create function private.discussion_actor() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null or exists (select 1 from public.admins a where a.id = v_uid)
     or not exists (select 1 from public.profiles p where p.id = v_uid and p.account_status = 'active') then raise exception 'not_authorized' using errcode = '42501'; end if;
  return v_uid;
end $$;

-- "First L." : first name plus the initial of the last name. Only this and the initials leave the database.
create function private.discussion_name(p_name text) returns text
language plpgsql immutable set search_path = '' as $$
declare w text[]; n int;
begin
  w := array_remove(regexp_split_to_array(btrim(coalesce(p_name, '')), '\s+'), ''); n := coalesce(array_length(w, 1), 0);
  if n = 0 then return 'Student'; end if;
  if n = 1 then return w[1]; end if;
  return w[1] || ' ' || upper(left(w[n], 1)) || '.';
end $$;
create function private.discussion_initials(p_name text) returns text
language plpgsql immutable set search_path = '' as $$
declare w text[]; n int;
begin
  w := array_remove(regexp_split_to_array(btrim(coalesce(p_name, '')), '\s+'), ''); n := coalesce(array_length(w, 1), 0);
  if n = 0 then return 'S'; end if;
  if n = 1 then return upper(left(w[1], 1)); end if;
  return upper(left(w[1], 1)) || upper(left(w[n], 1));
end $$;

create function private.discussion_card(d public.discussions, p_uid uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', d.id, 'title', d.title, 'preview', left(d.body, 180), 'status', d.status, 'is_pinned', d.is_pinned, 'is_featured', d.is_featured,
      'reply_count', d.reply_count, 'created_at', d.created_at, 'last_activity_at', d.last_activity_at, 'edited', d.edited_at is not null, 'is_mine', d.author_id = p_uid,
      'author_name', private.discussion_name(p.full_name), 'author_initials', private.discussion_initials(p.full_name),
      'category', jsonb_build_object('id', c.id, 'slug', c.slug, 'name', c.name, 'kind', c.kind))
    from public.discussion_categories c, public.profiles p where c.id = d.category_id and p.id = d.author_id;
$$;
revoke all on function private.discussion_author_guard(), private.discussion_actor(), private.discussion_name(text), private.discussion_initials(text), private.discussion_card(public.discussions, uuid) from public, anon, authenticated;

-- 4. read functions ------------------------------------------------------------------------------------------------------------------------------
create function public.discussion_categories_list() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor();
begin
  return jsonb_build_object(
    'default_category_id', (select c.id from public.discussion_categories c join public.profiles p on p.department_id = c.department_id where p.id = v_uid and c.is_active),
    'categories', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'slug', c.slug, 'name', c.name, 'kind', c.kind,
                   'count', (select count(*) from public.discussions d where d.category_id = c.id and d.status in ('open', 'closed'))) order by c.sort_order, c.name)
                 from public.discussion_categories c where c.is_active), '[]'::jsonb));
end $$;

-- p_scope: 'all' (pinned discussions first, on the first page only) or 'mine'. Hidden and deleted discussions never appear. Keyset pagination on (last_activity_at, id).
create function public.discussion_feed(p_category uuid default null, p_search text default null, p_scope text default 'all', p_limit int default 15,
                                       p_before_ts timestamptz default null, p_before_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); v_lim int := least(greatest(coalesce(p_limit, 15), 1), 30); v_term text := nullif(left(btrim(coalesce(p_search, '')), 60), '');
        v_pat text; v_rows jsonb; v_n int; v_pinned jsonb := '[]'::jsonb; v_more boolean;
begin
  if p_scope not in ('all', 'mine') then raise exception 'invalid_input' using errcode = '22023'; end if;
  if (p_before_ts is null) <> (p_before_id is null) then raise exception 'invalid_input' using errcode = '22023'; end if;
  if v_term is not null then v_pat := '%' || replace(replace(replace(v_term, '\', '\\'), '%', '\%'), '_', '\_') || '%'; end if;
  if p_scope = 'all' and p_before_ts is null then
    select coalesce(jsonb_agg(private.discussion_card(d, v_uid) order by d.last_activity_at desc, d.id desc), '[]'::jsonb) into v_pinned
      from public.discussions d where d.status in ('open', 'closed') and d.is_pinned and (p_category is null or d.category_id = p_category)
       and (v_pat is null or d.title ilike v_pat escape '\' or d.body ilike v_pat escape '\');
  end if;
  select coalesce(jsonb_agg(private.discussion_card(x, v_uid) order by x.last_activity_at desc, x.id desc), '[]'::jsonb), count(*) into v_rows, v_n
    from (select d.* from public.discussions d
           where d.status in ('open', 'closed') and (p_scope = 'mine' and d.author_id = v_uid or p_scope = 'all' and not d.is_pinned)
             and (p_category is null or d.category_id = p_category)
             and (v_pat is null or d.title ilike v_pat escape '\' or d.body ilike v_pat escape '\')
             and (p_before_ts is null or (d.last_activity_at, d.id) < (p_before_ts, p_before_id))
           order by d.last_activity_at desc, d.id desc limit v_lim + 1) x;
  v_more := v_n > v_lim;
  if v_more then v_rows := v_rows - v_lim; end if;   -- drop the extra look-ahead row
  return jsonb_build_object('pinned', v_pinned, 'items', v_rows, 'has_more', v_more);
end $$;

create function public.discussion_get(p_id uuid, p_limit int default 100) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); d public.discussions; v_lim int := least(greatest(coalesce(p_limit, 100), 1), 200);
begin
  select * into d from public.discussions where id = p_id and status in ('open', 'closed');
  if not found then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  return jsonb_build_object(
    'discussion', private.discussion_card(d, v_uid) || jsonb_build_object('body', d.body, 'can_reply', d.status = 'open',
        'can_edit', d.author_id = v_uid and d.status = 'open' and d.reply_count = 0, 'can_delete', d.author_id = v_uid and d.reply_count = 0),
    'replies', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'body', r.body, 'created_at', r.created_at, 'is_mine', r.author_id = v_uid,
                   'author_name', private.discussion_name(p.full_name), 'author_initials', private.discussion_initials(p.full_name),
                   'can_delete', r.author_id = v_uid and r.created_at > now() - interval '15 minutes') order by r.created_at, r.id)
                 from (select * from public.discussion_replies x where x.discussion_id = d.id and x.status = 'visible' order by x.created_at, x.id limit v_lim) r
                 join public.profiles p on p.id = r.author_id), '[]'::jsonb),
    'reply_total', d.reply_count);
end $$;

-- the student's own replies, newest first, with the discussion they belong to (keyset on (created_at, id))
create function public.discussion_my_replies(p_limit int default 15, p_before_ts timestamptz default null, p_before_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); v_lim int := least(greatest(coalesce(p_limit, 15), 1), 30); v_rows jsonb; v_n int;
begin
  if (p_before_ts is null) <> (p_before_id is null) then raise exception 'invalid_input' using errcode = '22023'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'body', left(x.body, 240), 'created_at', x.created_at, 'can_delete', x.created_at > now() - interval '15 minutes',
            'discussion', jsonb_build_object('id', d.id, 'title', d.title, 'status', d.status, 'reply_count', d.reply_count, 'category', jsonb_build_object('id', c.id, 'name', c.name, 'kind', c.kind)))
            order by x.created_at desc, x.id desc), '[]'::jsonb), count(*) into v_rows, v_n
    from (select r.* from public.discussion_replies r where r.author_id = v_uid and r.status = 'visible'
             and (p_before_ts is null or (r.created_at, r.id) < (p_before_ts, p_before_id)) order by r.created_at desc, r.id desc limit v_lim + 1) x
    join public.discussions d on d.id = x.discussion_id and d.status in ('open', 'closed') join public.discussion_categories c on c.id = d.category_id;
  return jsonb_build_object('items', case when v_n > v_lim then v_rows - v_lim else v_rows end, 'has_more', v_n > v_lim);
end $$;

-- 5. write functions -----------------------------------------------------------------------------------------------------------------------------
-- rate limits (3 per 10 minutes and 10 per day) count every row the student has ever made, deleted or not, so delete-and-repost cannot bypass them
create function public.discussion_create(p_category uuid, p_title text, p_body text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); v_title text := regexp_replace(btrim(coalesce(p_title, '')), '\s+', ' ', 'g'); v_body text := btrim(regexp_replace(coalesce(p_body, ''), '[\x01-\x08\x0B\x0C\x0E-\x1F]', '', 'g')); v_id uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended('discussion:' || v_uid::text, 11));
  if char_length(v_title) not between 5 and 150 or char_length(v_body) not between 10 and 4000 then raise exception 'invalid_input' using errcode = '22023'; end if;
  if not exists (select 1 from public.discussion_categories c where c.id = p_category and c.is_active) then raise exception 'category_not_found' using errcode = 'P0002'; end if;
  if (select count(*) from public.discussions where author_id = v_uid and created_at > now() - interval '10 minutes') >= 3
     or (select count(*) from public.discussions where author_id = v_uid and created_at > now() - interval '1 day') >= 10 then raise exception 'rate_limited' using errcode = '54000'; end if;
  if exists (select 1 from public.discussions where author_id = v_uid and category_id = p_category and lower(title) = lower(v_title) and status <> 'deleted' and created_at > now() - interval '1 day') then
    raise exception 'duplicate_submission' using errcode = '23505'; end if;
  insert into public.discussions (category_id, author_id, title, body) values (p_category, v_uid, v_title, v_body) returning id into v_id;
  return v_id;
end $$;

create function public.discussion_update(p_id uuid, p_title text, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); d public.discussions; v_title text := regexp_replace(btrim(coalesce(p_title, '')), '\s+', ' ', 'g'); v_body text := btrim(regexp_replace(coalesce(p_body, ''), '[\x01-\x08\x0B\x0C\x0E-\x1F]', '', 'g'));
begin
  select * into d from public.discussions where id = p_id for update;
  if not found or d.author_id <> v_uid or d.status not in ('open', 'closed') then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  if d.status <> 'open' or d.reply_count > 0 then raise exception 'not_editable' using errcode = '55000'; end if;
  if char_length(v_title) not between 5 and 150 or char_length(v_body) not between 10 and 4000 then raise exception 'invalid_input' using errcode = '22023'; end if;
  update public.discussions set title = v_title, body = v_body, edited_at = now() where id = d.id;
end $$;

create function public.discussion_delete(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); d public.discussions;
begin
  select * into d from public.discussions where id = p_id for update;
  if not found or d.author_id <> v_uid or d.status not in ('open', 'closed') then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  if d.reply_count > 0 then raise exception 'not_deletable' using errcode = '55000'; end if;
  update public.discussions set status = 'deleted', is_pinned = false, is_featured = false where id = d.id;
end $$;

create function public.discussion_reply(p_discussion uuid, p_body text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); d public.discussions; v_body text := btrim(regexp_replace(coalesce(p_body, ''), '[\x01-\x08\x0B\x0C\x0E-\x1F]', '', 'g')); v_id uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended('discussion_reply:' || v_uid::text, 12));
  if char_length(v_body) not between 2 and 2000 then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into d from public.discussions where id = p_discussion for update;   -- serialises replies and deletes on this discussion
  if not found or d.status not in ('open', 'closed') then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  if d.status <> 'open' then raise exception 'discussion_closed' using errcode = '55000'; end if;
  if (select count(*) from public.discussion_replies where author_id = v_uid and created_at > now() - interval '5 minutes') >= 10
     or (select count(*) from public.discussion_replies where author_id = v_uid and created_at > now() - interval '1 day') >= 100 then raise exception 'rate_limited' using errcode = '54000'; end if;
  insert into public.discussion_replies (discussion_id, author_id, body) values (d.id, v_uid, v_body) returning id into v_id;
  update public.discussions set reply_count = reply_count + 1, last_activity_at = now() where id = d.id;
  return v_id;
end $$;

-- lock order is always discussion first, then reply, so a delete can never deadlock with a new reply
create function public.discussion_reply_delete(p_reply uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); v_disc uuid; r public.discussion_replies;
begin
  select discussion_id into v_disc from public.discussion_replies where id = p_reply;
  if not found then raise exception 'reply_not_found' using errcode = 'P0002'; end if;
  perform 1 from public.discussions where id = v_disc for update;
  select * into r from public.discussion_replies where id = p_reply for update;
  if r.author_id <> v_uid or r.status <> 'visible' then raise exception 'reply_not_found' using errcode = 'P0002'; end if;
  if r.created_at <= now() - interval '15 minutes' then raise exception 'delete_window_passed' using errcode = '55000'; end if;
  update public.discussion_replies set status = 'deleted' where id = r.id;
  update public.discussions set reply_count = greatest(reply_count - 1, 0) where id = v_disc;
end $$;

revoke all on function public.discussion_categories_list(), public.discussion_feed(uuid, text, text, int, timestamptz, uuid), public.discussion_get(uuid, int), public.discussion_my_replies(int, timestamptz, uuid),
  public.discussion_create(uuid, text, text), public.discussion_update(uuid, text, text), public.discussion_delete(uuid), public.discussion_reply(uuid, text), public.discussion_reply_delete(uuid) from public, anon, authenticated;
grant execute on function public.discussion_categories_list(), public.discussion_feed(uuid, text, text, int, timestamptz, uuid), public.discussion_get(uuid, int), public.discussion_my_replies(int, timestamptz, uuid),
  public.discussion_create(uuid, text, text), public.discussion_update(uuid, text, text), public.discussion_delete(uuid), public.discussion_reply(uuid, text), public.discussion_reply_delete(uuid) to authenticated;
