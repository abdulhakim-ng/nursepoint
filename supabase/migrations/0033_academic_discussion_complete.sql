-- NursePoint Academy - ACADEMIC DISCUSSION, COMPLETE (Stages 2-4) - migration 0033 (local branch academic-discussion-complete; NOT applied to production).
-- Builds on 0032. Adds: helpful reactions + accepted answers, saves, popular, reports, in-app notifications, secure image attachments (private bucket),
-- administrator moderation / category management / activity log.
-- Only 0032's discussion functions are redefined (create or replace, same signatures) to carry the new fields; nothing else existing is touched.
-- Security model unchanged: RLS on every table, NO grants or policies for anon/authenticated on the tables, every operation is a SECURITY DEFINER function
-- with search_path '' ; students need an ACTIVE non-admin student identity; administrators use only admin_* functions (public.is_admin()).
-- Storage: private bucket, policies delegate to SECURITY DEFINER helpers. Rollback: supabase/rollback/0033_rollback.sql.

-- 1. new columns on the Stage 1 tables --------------------------------------------------------------------------------------------------------------
alter table public.discussions        add column helpful_count int not null default 0, add column hidden_from text, add column accepted_reply_id uuid references public.discussion_replies (id) on delete set null,
                                      add constraint di_helpful check (helpful_count >= 0), add constraint di_hidden_from check (hidden_from is null or hidden_from in ('open', 'closed'));
alter table public.discussion_replies add column helpful_count int not null default 0, add constraint dr_helpful check (helpful_count >= 0);

-- 2. new tables --------------------------------------------------------------------------------------------------------------------------------------
create table public.discussion_reactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  discussion_id uuid not null references public.discussions (id) on delete cascade,
  reply_id uuid references public.discussion_replies (id) on delete cascade,
  created_at timestamptz not null default now()
);
create unique index discussion_reactions_d_uq on public.discussion_reactions (user_id, discussion_id) where reply_id is null;
create unique index discussion_reactions_r_uq on public.discussion_reactions (user_id, reply_id) where reply_id is not null;
create index discussion_reactions_recent_idx on public.discussion_reactions (user_id, created_at desc);

create table public.discussion_saves (
  user_id uuid not null references public.profiles (id) on delete cascade,
  discussion_id uuid not null references public.discussions (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, discussion_id)
);
create index discussion_saves_list_idx on public.discussion_saves (user_id, created_at desc, discussion_id);

create table public.discussion_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles (id) on delete cascade,
  discussion_id uuid not null references public.discussions (id) on delete cascade,
  reply_id uuid references public.discussion_replies (id) on delete cascade,
  reason text not null,
  details text,
  status text not null default 'open',
  resolved_by uuid references public.admins (id) on delete set null,
  resolved_at timestamptz,
  resolution_note text,
  created_at timestamptz not null default now(),
  constraint drp_reason check (reason in ('spam', 'inappropriate', 'harassment', 'misinformation', 'other')),
  constraint drp_status check (status in ('open', 'resolved', 'dismissed')),
  constraint drp_details check (details is null or char_length(details) <= 500),
  constraint drp_note check (resolution_note is null or char_length(resolution_note) <= 500)
);
create unique index discussion_reports_open_uq on public.discussion_reports (reporter_id, discussion_id, coalesce(reply_id, '00000000-0000-0000-0000-000000000000'::uuid)) where status = 'open';
create index discussion_reports_status_idx on public.discussion_reports (status, created_at desc, id desc);
create index discussion_reports_target_idx on public.discussion_reports (discussion_id) where status = 'open';
create index discussion_reports_rate_idx on public.discussion_reports (reporter_id, created_at desc);

create table public.discussion_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null,
  discussion_id uuid references public.discussions (id) on delete cascade,
  reply_id uuid references public.discussion_replies (id) on delete set null,
  message text not null,
  event_count int not null default 1,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  constraint dn_kind check (kind in ('reply', 'helpful', 'answer', 'moderation')),
  constraint dn_msg check (char_length(message) between 1 and 300)
);
create index discussion_notifications_user_idx on public.discussion_notifications (user_id, created_at desc, id desc);
create index discussion_notifications_unread_idx on public.discussion_notifications (user_id) where read_at is null;

create table public.discussion_attachments (
  id uuid primary key default gen_random_uuid(),
  discussion_id uuid not null references public.discussions (id) on delete cascade,
  reply_id uuid references public.discussion_replies (id) on delete cascade,
  uploader_id uuid not null references public.profiles (id) on delete cascade,
  storage_path text not null unique,
  mime text not null,
  size_bytes int not null,
  status text not null default 'active',
  created_at timestamptz not null default now(),
  constraint da_mime check (mime in ('image/jpeg', 'image/png', 'image/webp')),
  constraint da_size check (size_bytes between 1 and 2097152),
  constraint da_status check (status in ('active', 'removed'))
);
create index discussion_attachments_d_idx on public.discussion_attachments (discussion_id) where status = 'active';
create index discussion_attachments_r_idx on public.discussion_attachments (reply_id) where reply_id is not null and status = 'active';

create table public.discussion_mod_log (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid references public.admins (id) on delete set null,
  action text not null,
  target_type text not null,
  target_id uuid,
  discussion_id uuid,
  note text,
  created_at timestamptz not null default now(),
  constraint dml_note check (note is null or char_length(note) <= 500)
);
create index discussion_mod_log_idx on public.discussion_mod_log (created_at desc, id desc);

alter table public.discussion_reactions enable row level security; alter table public.discussion_saves enable row level security;
alter table public.discussion_reports enable row level security;   alter table public.discussion_notifications enable row level security;
alter table public.discussion_attachments enable row level security; alter table public.discussion_mod_log enable row level security;
revoke all on public.discussion_reactions, public.discussion_saves, public.discussion_reports, public.discussion_notifications, public.discussion_attachments, public.discussion_mod_log from public, anon, authenticated;

-- defence in depth (as in 0032): no row carrying an administrator's identity can be created in any of the student-side tables
create function private.discussion_user_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v uuid := coalesce((to_jsonb(new)->>'user_id')::uuid, (to_jsonb(new)->>'reporter_id')::uuid, (to_jsonb(new)->>'uploader_id')::uuid);
begin
  if exists (select 1 from public.admins a where a.id = v) then raise exception 'admin_cannot_participate' using errcode = '42501'; end if;
  return new;
end $$;
create trigger discussion_reactions_guard     before insert on public.discussion_reactions     for each row execute function private.discussion_user_guard();
create trigger discussion_saves_guard         before insert on public.discussion_saves         for each row execute function private.discussion_user_guard();
create trigger discussion_reports_guard       before insert on public.discussion_reports       for each row execute function private.discussion_user_guard();
create trigger discussion_notifications_guard before insert on public.discussion_notifications for each row execute function private.discussion_user_guard();
create trigger discussion_attachments_guard   before insert on public.discussion_attachments   for each row execute function private.discussion_user_guard();
revoke all on function private.discussion_user_guard() from public, anon, authenticated;

-- 3. helpers -------------------------------------------------------------------------------------------------------------------------------------
create function private.discussion_admin() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null or not exists (select 1 from public.admins a where a.id = v_uid and a.is_active) then raise exception 'not_authorized' using errcode = '42501'; end if;
  return v_uid;
end $$;

-- writes one in-app notification. A second unread "reply" notification on the same discussion is merged into the first (count grows), and each user keeps at most the newest 100.
create function private.discussion_notify(p_user uuid, p_kind text, p_discussion uuid, p_reply uuid, p_actor text, p_title text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_t text := left(coalesce(p_title, ''), 60) || case when char_length(coalesce(p_title, '')) > 60 then '...' else '' end; v_id uuid; v_n int; v_m text;
begin
  if p_kind = 'reply' then
    select id, event_count into v_id, v_n from public.discussion_notifications where user_id = p_user and kind = 'reply' and discussion_id = p_discussion and read_at is null order by created_at desc limit 1 for update;
    if found then
      update public.discussion_notifications set event_count = v_n + 1, reply_id = p_reply, created_at = now(), message = (v_n + 1) || ' new replies on your discussion "' || v_t || '"' where id = v_id; return;
    end if;
  end if;
  v_m := case p_kind when 'reply' then p_actor || ' replied to your discussion "' || v_t || '"'
                when 'helpful' then p_actor || ' found your ' || case when p_reply is null then 'discussion' else 'reply' end || ' helpful: "' || v_t || '"'
                when 'answer' then p_actor || ' marked your reply as the helpful answer on "' || v_t || '"'
                else left(p_actor, 300) end;
  -- toggling helpful/answer on and off must not pile up identical unread notices
  if p_kind in ('helpful', 'answer') and exists (select 1 from public.discussion_notifications where user_id = p_user and kind = p_kind and discussion_id = p_discussion
        and reply_id is not distinct from p_reply and read_at is null and message = v_m) then return; end if;
  insert into public.discussion_notifications (user_id, kind, discussion_id, reply_id, message) values (p_user, p_kind, p_discussion, p_reply, v_m);
  delete from public.discussion_notifications where user_id = p_user and id in (select id from public.discussion_notifications where user_id = p_user order by created_at desc, id desc offset 100);
end $$;

create function private.discussion_log(p_admin uuid, p_action text, p_type text, p_target uuid, p_discussion uuid, p_note text) returns void
language sql security definer set search_path = '' as $$
  insert into public.discussion_mod_log (admin_id, action, target_type, target_id, discussion_id, note) values (p_admin, p_action, p_type, p_target, p_discussion, left(nullif(btrim(p_note), ''), 500));
$$;

-- a richer card (helpful count, saved, attachments...) - same signature as 0032
create or replace function private.discussion_card(d public.discussions, p_uid uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', d.id, 'title', d.title, 'preview', left(d.body, 180), 'status', d.status, 'is_pinned', d.is_pinned, 'is_featured', d.is_featured,
      'reply_count', d.reply_count, 'helpful_count', d.helpful_count, 'has_answer', d.accepted_reply_id is not null,
      'created_at', d.created_at, 'last_activity_at', d.last_activity_at, 'edited', d.edited_at is not null, 'is_mine', d.author_id = p_uid,
      'is_saved', exists (select 1 from public.discussion_saves s where s.user_id = p_uid and s.discussion_id = d.id),
      'i_helpful', exists (select 1 from public.discussion_reactions x where x.user_id = p_uid and x.discussion_id = d.id and x.reply_id is null),
      'attachment_count', (select count(*) from public.discussion_attachments a where a.discussion_id = d.id and a.reply_id is null and a.status = 'active'),
      'author_name', private.discussion_name(p.full_name), 'author_initials', private.discussion_initials(p.full_name),
      'category', jsonb_build_object('id', c.id, 'slug', c.slug, 'name', c.name, 'kind', c.kind))
    from public.discussion_categories c, public.profiles p where c.id = d.category_id and p.id = d.author_id;
$$;

-- storage helpers used by the policies (must be executable by authenticated, like public.can_access_book_file in 0010). They return only true/false.
create function public.discussion_storage_can_upload(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null
     and not exists (select 1 from public.admins a where a.id = (select auth.uid()))
     and exists (select 1 from public.profiles p where p.id = (select auth.uid()) and p.account_status = 'active')
     and p_name ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|png|webp)$'
     and split_part(p_name, '/', 1) = (select auth.uid())::text
     and (select count(*) from storage.objects o where o.bucket_id = 'discussion-attachments' and split_part(o.name, '/', 1) = (select auth.uid())::text and o.created_at > now() - interval '1 day') < 30;
$$;
create function public.discussion_storage_can_read(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and (
    exists (select 1 from public.admins a where a.id = (select auth.uid()) and a.is_active)
    or (exists (select 1 from public.profiles p where p.id = (select auth.uid()) and p.account_status = 'active')
        and exists (select 1 from public.discussion_attachments t join public.discussions d on d.id = t.discussion_id
                     left join public.discussion_replies r on r.id = t.reply_id
                    where t.storage_path = p_name and t.status = 'active' and d.status in ('open', 'closed') and (t.reply_id is null or r.status = 'visible'))));
$$;
create function public.discussion_storage_can_delete(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and (
    exists (select 1 from public.admins a where a.id = (select auth.uid()) and a.is_active)
    or (split_part(p_name, '/', 1) = (select auth.uid())::text and not exists (select 1 from public.discussion_attachments t where t.storage_path = p_name and t.status = 'active')));
$$;
revoke all on function public.discussion_storage_can_upload(text), public.discussion_storage_can_read(text), public.discussion_storage_can_delete(text) from public, anon, authenticated;
grant execute on function public.discussion_storage_can_upload(text), public.discussion_storage_can_read(text), public.discussion_storage_can_delete(text) to authenticated;

-- 4. private storage bucket + policies ---------------------------------------------------------------------------------------------------------------
-- PRIVATE (public = false): no public URL exists. Images only, 2 MB each, enforced by Storage itself (bucket limits) and again when an attachment is registered.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('discussion-attachments', 'discussion-attachments', false, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
create policy discussion_att_select on storage.objects for select to authenticated using (bucket_id = 'discussion-attachments' and public.discussion_storage_can_read(name));
create policy discussion_att_insert on storage.objects for insert to authenticated with check (bucket_id = 'discussion-attachments' and public.discussion_storage_can_upload(name));
create policy discussion_att_delete on storage.objects for delete to authenticated using (bucket_id = 'discussion-attachments' and public.discussion_storage_can_delete(name));
-- (no update policy: an uploaded file can never be overwritten)

-- 5. redefined Stage 1 functions (same signatures) --------------------------------------------------------------------------------------------------
create or replace function public.discussion_get(p_id uuid, p_limit int default 100) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); d public.discussions; v_lim int := least(greatest(coalesce(p_limit, 100), 1), 200);
begin
  select * into d from public.discussions where id = p_id and status in ('open', 'closed');
  if not found then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  return jsonb_build_object(
    'discussion', private.discussion_card(d, v_uid) || jsonb_build_object('body', d.body, 'can_reply', d.status = 'open', 'accepted_reply_id', d.accepted_reply_id,
        'can_edit', d.author_id = v_uid and d.status = 'open' and d.reply_count = 0, 'can_delete', d.author_id = v_uid and d.reply_count = 0, 'can_report', d.author_id <> v_uid,
        'i_reported', exists (select 1 from public.discussion_reports x where x.reporter_id = v_uid and x.discussion_id = d.id and x.reply_id is null and x.status = 'open'),
        'attachments', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'path', t.storage_path, 'mime', t.mime, 'size', t.size_bytes, 'can_delete', t.uploader_id = v_uid) order by t.created_at, t.id)
                                  from public.discussion_attachments t where t.discussion_id = d.id and t.reply_id is null and t.status = 'active'), '[]'::jsonb)),
    'replies', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'body', r.body, 'created_at', r.created_at, 'is_mine', r.author_id = v_uid,
                   'author_name', private.discussion_name(p.full_name), 'author_initials', private.discussion_initials(p.full_name),
                   'helpful_count', r.helpful_count, 'is_answer', r.id = d.accepted_reply_id, 'can_report', r.author_id <> v_uid,
                   'can_mark_answer', d.author_id = v_uid and r.author_id <> v_uid,
                   'i_helpful', exists (select 1 from public.discussion_reactions x where x.user_id = v_uid and x.reply_id = r.id),
                   'i_reported', exists (select 1 from public.discussion_reports x where x.reporter_id = v_uid and x.reply_id = r.id and x.status = 'open'),
                   'attachments', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'path', t.storage_path, 'mime', t.mime, 'size', t.size_bytes, 'can_delete', t.uploader_id = v_uid) order by t.created_at, t.id)
                                             from public.discussion_attachments t where t.reply_id = r.id and t.status = 'active'), '[]'::jsonb),
                   'can_delete', r.author_id = v_uid and r.created_at > now() - interval '15 minutes') order by r.created_at, r.id)
                 from (select * from public.discussion_replies x where x.discussion_id = d.id and x.status = 'visible' order by x.created_at, x.id limit v_lim) r
                 join public.profiles p on p.id = r.author_id), '[]'::jsonb),
    'reply_total', d.reply_count);
end $$;

create or replace function public.discussion_reply(p_discussion uuid, p_body text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); d public.discussions; v_body text := btrim(regexp_replace(coalesce(p_body, ''), '[\x01-\x08\x0B\x0C\x0E-\x1F]', '', 'g')); v_id uuid; v_name text;
begin
  perform pg_advisory_xact_lock(hashtextextended('discussion_reply:' || v_uid::text, 12));
  if char_length(v_body) not between 2 and 2000 then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into d from public.discussions where id = p_discussion for update;
  if not found or d.status not in ('open', 'closed') then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  if d.status <> 'open' then raise exception 'discussion_closed' using errcode = '55000'; end if;
  if (select count(*) from public.discussion_replies where author_id = v_uid and created_at > now() - interval '5 minutes') >= 10
     or (select count(*) from public.discussion_replies where author_id = v_uid and created_at > now() - interval '1 day') >= 100 then raise exception 'rate_limited' using errcode = '54000'; end if;
  insert into public.discussion_replies (discussion_id, author_id, body) values (d.id, v_uid, v_body) returning id into v_id;
  update public.discussions set reply_count = reply_count + 1, last_activity_at = now() where id = d.id;
  if d.author_id <> v_uid then
    select private.discussion_name(full_name) into v_name from public.profiles where id = v_uid;
    perform private.discussion_notify(d.author_id, 'reply', d.id, v_id, v_name, d.title);
  end if;
  return v_id;
end $$;

-- 6. reactions, saves, answers, popular ---------------------------------------------------------------------------------------------------------------
create function public.discussion_toggle_helpful(p_discussion uuid, p_reply uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); d public.discussions; r public.discussion_replies; v_author uuid; v_on boolean; v_n int; v_name text;
begin
  perform pg_advisory_xact_lock(hashtextextended('discussion_react:' || v_uid::text, 13));
  if (select count(*) from public.discussion_reactions where user_id = v_uid and created_at > now() - interval '5 minutes') >= 40 then raise exception 'rate_limited' using errcode = '54000'; end if;
  select * into d from public.discussions where id = p_discussion and status in ('open', 'closed') for update;
  if not found then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  if p_reply is not null then
    select * into r from public.discussion_replies where id = p_reply and discussion_id = d.id and status = 'visible' for update;
    if not found then raise exception 'reply_not_found' using errcode = 'P0002'; end if;
    v_author := r.author_id;
  else v_author := d.author_id; end if;
  if v_author = v_uid then raise exception 'cannot_react_own' using errcode = '22023'; end if;
  if p_reply is null and exists (select 1 from public.discussion_reactions where user_id = v_uid and discussion_id = d.id and reply_id is null)
     or p_reply is not null and exists (select 1 from public.discussion_reactions where user_id = v_uid and reply_id = p_reply) then
    delete from public.discussion_reactions where user_id = v_uid and discussion_id = d.id and reply_id is not distinct from p_reply; v_on := false;
    if p_reply is null then update public.discussions set helpful_count = greatest(helpful_count - 1, 0) where id = d.id returning helpful_count into v_n;
    else update public.discussion_replies set helpful_count = greatest(helpful_count - 1, 0) where id = p_reply returning helpful_count into v_n; end if;
  else
    insert into public.discussion_reactions (user_id, discussion_id, reply_id) values (v_uid, d.id, p_reply); v_on := true;
    if p_reply is null then update public.discussions set helpful_count = helpful_count + 1 where id = d.id returning helpful_count into v_n;
    else update public.discussion_replies set helpful_count = helpful_count + 1 where id = p_reply returning helpful_count into v_n; end if;
    select private.discussion_name(full_name) into v_name from public.profiles where id = v_uid;
    perform private.discussion_notify(v_author, 'helpful', d.id, p_reply, v_name, d.title);
  end if;
  return jsonb_build_object('on', v_on, 'count', v_n);
end $$;

-- the discussion's author marks (or unmarks) one reply as the helpful answer
create function public.discussion_mark_answer(p_discussion uuid, p_reply uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); d public.discussions; r public.discussion_replies; v_on boolean; v_name text;
begin
  select * into d from public.discussions where id = p_discussion and status in ('open', 'closed') for update;
  if not found or d.author_id <> v_uid then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  select * into r from public.discussion_replies where id = p_reply and discussion_id = d.id and status = 'visible';
  if not found then raise exception 'reply_not_found' using errcode = 'P0002'; end if;
  if r.author_id = v_uid then raise exception 'cannot_react_own' using errcode = '22023'; end if;
  v_on := d.accepted_reply_id is distinct from p_reply;
  update public.discussions set accepted_reply_id = case when v_on then p_reply else null end where id = d.id;
  if v_on then select private.discussion_name(full_name) into v_name from public.profiles where id = v_uid; perform private.discussion_notify(r.author_id, 'answer', d.id, r.id, v_name, d.title); end if;
  return jsonb_build_object('on', v_on);
end $$;

create function public.discussion_toggle_save(p_discussion uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor();
begin
  perform pg_advisory_xact_lock(hashtextextended('discussion_save:' || v_uid::text, 14));
  if exists (select 1 from public.discussion_saves where user_id = v_uid and discussion_id = p_discussion) then
    delete from public.discussion_saves where user_id = v_uid and discussion_id = p_discussion; return jsonb_build_object('on', false);
  end if;
  if not exists (select 1 from public.discussions where id = p_discussion and status in ('open', 'closed')) then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  if (select count(*) from public.discussion_saves where user_id = v_uid) >= 200 then raise exception 'save_limit' using errcode = '54000'; end if;
  if (select count(*) from public.discussion_saves where user_id = v_uid and created_at > now() - interval '5 minutes') >= 40 then raise exception 'rate_limited' using errcode = '54000'; end if;
  insert into public.discussion_saves (user_id, discussion_id) values (v_uid, p_discussion);
  return jsonb_build_object('on', true);
end $$;

create function public.discussion_saved_list(p_limit int default 15, p_before_ts timestamptz default null, p_before_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); v_lim int := least(greatest(coalesce(p_limit, 15), 1), 30); v_rows jsonb; v_n int;
begin
  if (p_before_ts is null) <> (p_before_id is null) then raise exception 'invalid_input' using errcode = '22023'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('saved_at', x.saved_at, 'card', private.discussion_card(x.d, v_uid)) order by x.saved_at desc, x.id desc), '[]'::jsonb), count(*) into v_rows, v_n
    from (select s.created_at saved_at, d.id, d from public.discussion_saves s join public.discussions d on d.id = s.discussion_id
           where s.user_id = v_uid and d.status in ('open', 'closed') and (p_before_ts is null or (s.created_at, d.id) < (p_before_ts, p_before_id))
           order by s.created_at desc, d.id desc limit v_lim + 1) x;
  return jsonb_build_object('items', case when v_n > v_lim then v_rows - v_lim else v_rows end, 'has_more', v_n > v_lim);
end $$;

-- Popular: helpful reactions count 3, replies count 2, over the last p_days days of activity. Top 20 only (no paging needed).
create function public.discussion_popular(p_category uuid default null, p_days int default 30) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); v_days int := least(greatest(coalesce(p_days, 30), 1), 365);
begin
  return jsonb_build_object('items', coalesce((select jsonb_agg(private.discussion_card(d, v_uid) order by x.score desc, d.last_activity_at desc, d.id desc)
    from (select q.id, (q.helpful_count * 3 + q.reply_count * 2) score from public.discussions q
           where q.status in ('open', 'closed') and q.last_activity_at > now() - make_interval(days => v_days) and (q.helpful_count * 3 + q.reply_count * 2) > 0
             and (p_category is null or q.category_id = p_category) order by (q.helpful_count * 3 + q.reply_count * 2) desc, q.last_activity_at desc, q.id desc limit 20) x
    join public.discussions d on d.id = x.id), '[]'::jsonb));
end $$;

-- 7. reports ---------------------------------------------------------------------------------------------------------------------------------------------
create function public.discussion_report(p_discussion uuid, p_reply uuid, p_reason text, p_details text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); d public.discussions; r public.discussion_replies; v_details text := left(nullif(btrim(regexp_replace(coalesce(p_details, ''), '[\x01-\x08\x0B\x0C\x0E-\x1F]', '', 'g')), ''), 500);
begin
  perform pg_advisory_xact_lock(hashtextextended('discussion_report:' || v_uid::text, 15));
  if p_reason is null or p_reason not in ('spam', 'inappropriate', 'harassment', 'misinformation', 'other') then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into d from public.discussions where id = p_discussion and status in ('open', 'closed');
  if not found then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  if p_reply is not null then
    select * into r from public.discussion_replies where id = p_reply and discussion_id = d.id and status = 'visible';
    if not found then raise exception 'reply_not_found' using errcode = 'P0002'; end if;
  end if;
  if coalesce(r.author_id, d.author_id) = v_uid then raise exception 'cannot_report_own' using errcode = '22023'; end if;
  if (select count(*) from public.discussion_reports where reporter_id = v_uid and created_at > now() - interval '1 day') >= 10 then raise exception 'rate_limited' using errcode = '54000'; end if;
  if exists (select 1 from public.discussion_reports where reporter_id = v_uid and discussion_id = d.id and reply_id is not distinct from p_reply and status = 'open') then raise exception 'duplicate_submission' using errcode = '23505'; end if;
  insert into public.discussion_reports (reporter_id, discussion_id, reply_id, reason, details) values (v_uid, d.id, p_reply, p_reason, v_details);
end $$;

-- 8. notifications ---------------------------------------------------------------------------------------------------------------------------------------
create function public.discussion_unread_count() returns int
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor();
begin return (select count(*) from public.discussion_notifications where user_id = v_uid and read_at is null)::int; end $$;

create function public.discussion_notifications_list(p_limit int default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); v_lim int := least(greatest(coalesce(p_limit, 20), 1), 50);
begin
  delete from public.discussion_notifications where user_id = v_uid and read_at is not null and read_at < now() - interval '30 days';
  return jsonb_build_object('unread', (select count(*) from public.discussion_notifications where user_id = v_uid and read_at is null),
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'message', n.message, 'discussion_id', n.discussion_id, 'reply_id', n.reply_id,
                'created_at', n.created_at, 'is_read', n.read_at is not null, 'count', n.event_count) order by n.created_at desc, n.id desc)
              from (select * from public.discussion_notifications where user_id = v_uid order by created_at desc, id desc limit v_lim) n), '[]'::jsonb));
end $$;

create function public.discussion_notifications_read(p_id uuid default null) returns int
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); v_n int;
begin
  update public.discussion_notifications set read_at = now() where user_id = v_uid and read_at is null and (p_id is null or id = p_id);
  get diagnostics v_n = row_count; return v_n;
end $$;

-- 9. attachments ------------------------------------------------------------------------------------------------------------------------------------------
-- Flow: the page uploads the image to the private bucket (policy: own folder, image types, 2 MB, 30 per day), then calls this function, which re-checks the
-- stored object (type and size come from Storage itself), the ownership of the discussion/reply and the limit of 3 images per post.
create function public.discussion_attachment_add(p_discussion uuid, p_reply uuid, p_path text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); d public.discussions; r public.discussion_replies; o record; v_mime text; v_size bigint; v_id uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended('discussion_att:' || v_uid::text, 16));
  if p_path is null or split_part(p_path, '/', 1) <> v_uid::text or p_path !~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|png|webp)$' then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into d from public.discussions where id = p_discussion and status in ('open', 'closed') for update;
  if not found then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  if p_reply is null then
    if d.author_id <> v_uid then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  else
    select * into r from public.discussion_replies where id = p_reply and discussion_id = d.id and status = 'visible';
    if not found or r.author_id <> v_uid then raise exception 'reply_not_found' using errcode = 'P0002'; end if;
  end if;
  if (select count(*) from public.discussion_attachments where discussion_id = d.id and reply_id is not distinct from p_reply and status = 'active') >= 3 then raise exception 'attachment_limit' using errcode = '54000'; end if;
  select * into o from storage.objects where bucket_id = 'discussion-attachments' and name = p_path;
  if not found then raise exception 'attachment_not_found' using errcode = 'P0002'; end if;
  v_mime := o.metadata->>'mimetype'; v_size := (o.metadata->>'size')::bigint;
  if v_mime is null or v_mime not in ('image/jpeg', 'image/png', 'image/webp') or v_size is null or v_size < 1 or v_size > 2097152
     or (v_mime = 'image/jpeg') <> (p_path like '%.jpg') or (v_mime = 'image/png') <> (p_path like '%.png') or (v_mime = 'image/webp') <> (p_path like '%.webp') then raise exception 'invalid_file' using errcode = '22023'; end if;
  insert into public.discussion_attachments (discussion_id, reply_id, uploader_id, storage_path, mime, size_bytes) values (d.id, p_reply, v_uid, p_path, v_mime, v_size) returning id into v_id;
  return v_id;
end $$;

-- the owner removes an attachment: the row is marked removed and the path is returned so the page can delete the stored file (policy allows that once removed)
create function public.discussion_attachment_delete(p_attachment uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.discussion_actor(); t public.discussion_attachments;
begin
  select * into t from public.discussion_attachments where id = p_attachment and uploader_id = v_uid and status = 'active' for update;
  if not found then raise exception 'attachment_not_found' using errcode = 'P0002'; end if;
  update public.discussion_attachments set status = 'removed' where id = t.id;
  return t.storage_path;
end $$;

-- 10. administrator functions ---------------------------------------------------------------------------------------------------------------------------
-- Every one starts with private.discussion_admin() (active row in public.admins, else 42501). Students get 42501. Authors are shown as "First L." only.
create function private.discussion_admin_card(d public.discussions) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', d.id, 'title', d.title, 'preview', left(d.body, 140), 'status', d.status, 'is_pinned', d.is_pinned, 'is_featured', d.is_featured,
      'reply_count', d.reply_count, 'helpful_count', d.helpful_count, 'created_at', d.created_at, 'last_activity_at', d.last_activity_at,
      'open_reports', (select count(*) from public.discussion_reports x where x.discussion_id = d.id and x.status = 'open'),
      'attachment_count', (select count(*) from public.discussion_attachments a where a.discussion_id = d.id and a.status = 'active'),
      'author_name', private.discussion_name(p.full_name), 'author_initials', private.discussion_initials(p.full_name),
      'category', jsonb_build_object('id', c.id, 'name', c.name, 'kind', c.kind))
    from public.discussion_categories c, public.profiles p where c.id = d.category_id and p.id = d.author_id;
$$;
revoke all on function private.discussion_admin(), private.discussion_notify(uuid, text, uuid, uuid, text, text), private.discussion_log(uuid, text, text, uuid, uuid, text), private.discussion_admin_card(public.discussions) from public, anon, authenticated;

create function public.admin_discussion_stats() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_a uuid := private.discussion_admin();
begin
  return jsonb_build_object(
    'discussions', (select count(*) from public.discussions where status in ('open', 'closed')), 'open', (select count(*) from public.discussions where status = 'open'),
    'closed', (select count(*) from public.discussions where status = 'closed'), 'hidden', (select count(*) from public.discussions where status = 'hidden'),
    'replies', (select count(*) from public.discussion_replies where status = 'visible'), 'hidden_replies', (select count(*) from public.discussion_replies where status = 'hidden'),
    'open_reports', (select count(*) from public.discussion_reports where status = 'open'), 'categories', (select count(*) from public.discussion_categories where is_active));
end $$;

create function public.admin_discussion_list(p_status text default null, p_category uuid default null, p_search text default null, p_flag text default null,
                                             p_limit int default 20, p_before_ts timestamptz default null, p_before_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_a uuid := private.discussion_admin(); v_lim int := least(greatest(coalesce(p_limit, 20), 1), 50); v_term text := nullif(left(btrim(coalesce(p_search, '')), 60), ''); v_pat text; v_rows jsonb; v_n int;
begin
  if p_status is not null and p_status not in ('open', 'closed', 'hidden', 'deleted') then raise exception 'invalid_input' using errcode = '22023'; end if;
  if p_flag is not null and p_flag not in ('pinned', 'featured', 'reported') then raise exception 'invalid_input' using errcode = '22023'; end if;
  if (p_before_ts is null) <> (p_before_id is null) then raise exception 'invalid_input' using errcode = '22023'; end if;
  if v_term is not null then v_pat := '%' || replace(replace(replace(v_term, '\', '\\'), '%', '\%'), '_', '\_') || '%'; end if;
  select coalesce(jsonb_agg(private.discussion_admin_card(x) order by x.last_activity_at desc, x.id desc), '[]'::jsonb), count(*) into v_rows, v_n
    from (select d.* from public.discussions d
           where (p_status is null or d.status = p_status) and (p_category is null or d.category_id = p_category)
             and (p_flag is null or p_flag = 'pinned' and d.is_pinned or p_flag = 'featured' and d.is_featured
                  or p_flag = 'reported' and exists (select 1 from public.discussion_reports r where r.discussion_id = d.id and r.status = 'open'))
             and (v_pat is null or d.title ilike v_pat escape '\' or d.body ilike v_pat escape '\')
             and (p_before_ts is null or (d.last_activity_at, d.id) < (p_before_ts, p_before_id))
           order by d.last_activity_at desc, d.id desc limit v_lim + 1) x;
  return jsonb_build_object('items', case when v_n > v_lim then v_rows - v_lim else v_rows end, 'has_more', v_n > v_lim);
end $$;

create function public.admin_discussion_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_a uuid := private.discussion_admin(); d public.discussions;
begin
  select * into d from public.discussions where id = p_id;
  if not found then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  return jsonb_build_object(
    'discussion', private.discussion_admin_card(d) || jsonb_build_object('body', d.body, 'accepted_reply_id', d.accepted_reply_id,
        'attachments', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'path', t.storage_path, 'mime', t.mime, 'size', t.size_bytes) order by t.created_at) from public.discussion_attachments t
                                  where t.discussion_id = d.id and t.reply_id is null and t.status = 'active'), '[]'::jsonb)),
    'replies', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'body', r.body, 'status', r.status, 'created_at', r.created_at, 'helpful_count', r.helpful_count,
                   'author_name', private.discussion_name(p.full_name), 'author_initials', private.discussion_initials(p.full_name),
                   'open_reports', (select count(*) from public.discussion_reports x where x.reply_id = r.id and x.status = 'open'),
                   'attachments', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'path', t.storage_path, 'mime', t.mime, 'size', t.size_bytes) order by t.created_at)
                                             from public.discussion_attachments t where t.reply_id = r.id and t.status = 'active'), '[]'::jsonb)) order by r.created_at, r.id)
                 from public.discussion_replies r join public.profiles p on p.id = r.author_id where r.discussion_id = d.id and r.status in ('visible', 'hidden')), '[]'::jsonb));
end $$;

create function public.admin_discussion_set(p_id uuid, p_action text, p_note text default null) returns text
language plpgsql security definer set search_path = '' as $$
declare v_a uuid := private.discussion_admin(); d public.discussions; v_new text; v_msg text;
begin
  if p_action not in ('pin', 'unpin', 'feature', 'unfeature', 'close', 'reopen', 'hide', 'restore') then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into d from public.discussions where id = p_id for update;
  if not found then raise exception 'discussion_not_found' using errcode = 'P0002'; end if;
  if d.status = 'deleted' then raise exception 'not_editable' using errcode = '55000'; end if;
  v_new := d.status;
  case p_action
    when 'pin' then
      if d.status not in ('open', 'closed') then raise exception 'not_editable' using errcode = '55000'; end if;
      if not d.is_pinned and (select count(*) from public.discussions where is_pinned) >= 5 then raise exception 'pin_limit' using errcode = '54000'; end if;
      update public.discussions set is_pinned = true where id = d.id;
    when 'unpin' then update public.discussions set is_pinned = false where id = d.id;
    when 'feature' then
      if d.status not in ('open', 'closed') then raise exception 'not_editable' using errcode = '55000'; end if;
      update public.discussions set is_featured = true where id = d.id;
    when 'unfeature' then update public.discussions set is_featured = false where id = d.id;
    when 'close' then
      if d.status <> 'open' then raise exception 'not_editable' using errcode = '55000'; end if;
      update public.discussions set status = 'closed' where id = d.id; v_new := 'closed'; v_msg := 'was closed by an administrator';
    when 'reopen' then
      if d.status <> 'closed' then raise exception 'not_editable' using errcode = '55000'; end if;
      update public.discussions set status = 'open' where id = d.id; v_new := 'open'; v_msg := 'was reopened by an administrator';
    when 'hide' then
      if d.status not in ('open', 'closed') then raise exception 'not_editable' using errcode = '55000'; end if;
      update public.discussions set status = 'hidden', hidden_from = d.status, is_pinned = false, is_featured = false where id = d.id; v_new := 'hidden'; v_msg := 'was hidden by an administrator';
    when 'restore' then
      if d.status <> 'hidden' then raise exception 'not_editable' using errcode = '55000'; end if;
      v_new := coalesce(d.hidden_from, 'open'); update public.discussions set status = v_new, hidden_from = null where id = d.id; v_msg := 'was restored by an administrator';
  end case;
  perform private.discussion_log(v_a, p_action, 'discussion', d.id, d.id, p_note);
  if v_msg is not null then perform private.discussion_notify(d.author_id, 'moderation', d.id, null, 'Your discussion "' || left(d.title, 60) || '" ' || v_msg, ''); end if;
  return v_new;
end $$;

create function public.admin_discussion_reply_set(p_reply uuid, p_action text, p_note text default null) returns text
language plpgsql security definer set search_path = '' as $$
declare v_a uuid := private.discussion_admin(); r public.discussion_replies; d public.discussions;
begin
  if p_action not in ('hide', 'restore') then raise exception 'invalid_input' using errcode = '22023'; end if;
  select discussion_id into r.discussion_id from public.discussion_replies where id = p_reply;
  if not found then raise exception 'reply_not_found' using errcode = 'P0002'; end if;
  select * into d from public.discussions where id = r.discussion_id for update;
  select * into r from public.discussion_replies where id = p_reply for update;
  if p_action = 'hide' then
    if r.status <> 'visible' then raise exception 'not_editable' using errcode = '55000'; end if;
    update public.discussion_replies set status = 'hidden' where id = r.id;
    update public.discussions set reply_count = greatest(reply_count - 1, 0), accepted_reply_id = case when accepted_reply_id = r.id then null else accepted_reply_id end where id = d.id;
  else
    if r.status <> 'hidden' then raise exception 'not_editable' using errcode = '55000'; end if;
    update public.discussion_replies set status = 'visible' where id = r.id;
    update public.discussions set reply_count = reply_count + 1 where id = d.id;
  end if;
  perform private.discussion_log(v_a, p_action || '_reply', 'reply', r.id, d.id, p_note);
  perform private.discussion_notify(r.author_id, 'moderation', d.id, null, 'Your reply on "' || left(d.title, 60) || '" ' || case when p_action = 'hide' then 'was hidden by an administrator' else 'was restored by an administrator' end, '');
  return case when p_action = 'hide' then 'hidden' else 'visible' end;
end $$;

create function public.admin_discussion_reports(p_status text default 'open', p_limit int default 20, p_before_ts timestamptz default null, p_before_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_a uuid := private.discussion_admin(); v_lim int := least(greatest(coalesce(p_limit, 20), 1), 50); v_rows jsonb; v_n int;
begin
  if p_status is not null and p_status not in ('open', 'resolved', 'dismissed') then raise exception 'invalid_input' using errcode = '22023'; end if;
  if (p_before_ts is null) <> (p_before_id is null) then raise exception 'invalid_input' using errcode = '22023'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'status', x.status, 'reason', x.reason, 'details', x.details, 'created_at', x.created_at, 'resolved_at', x.resolved_at, 'resolution_note', x.resolution_note,
            'reporter_name', private.discussion_name(rp.full_name), 'target_type', case when x.reply_id is null then 'discussion' else 'reply' end, 'reply_id', x.reply_id,
            'discussion_id', d.id, 'discussion_title', d.title, 'discussion_status', d.status,
            'target_text', left(coalesce(r.body, d.body), 300), 'target_status', coalesce(r.status, d.status),
            'target_author', private.discussion_name(ap.full_name)) order by x.created_at desc, x.id desc), '[]'::jsonb), count(*) into v_rows, v_n
    from (select * from public.discussion_reports q where (p_status is null or q.status = p_status) and (p_before_ts is null or (q.created_at, q.id) < (p_before_ts, p_before_id))
           order by q.created_at desc, q.id desc limit v_lim + 1) x
    join public.discussions d on d.id = x.discussion_id join public.profiles rp on rp.id = x.reporter_id
    left join public.discussion_replies r on r.id = x.reply_id join public.profiles ap on ap.id = coalesce(r.author_id, d.author_id);
  return jsonb_build_object('items', case when v_n > v_lim then v_rows - v_lim else v_rows end, 'has_more', v_n > v_lim);
end $$;

-- resolves or dismisses this report and every other open report about the same discussion/reply
create function public.admin_discussion_report_resolve(p_report uuid, p_action text, p_note text default null) returns int
language plpgsql security definer set search_path = '' as $$
declare v_a uuid := private.discussion_admin(); x public.discussion_reports; v_n int; v_st text := case p_action when 'resolve' then 'resolved' when 'dismiss' then 'dismissed' end;
begin
  if v_st is null then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into x from public.discussion_reports where id = p_report for update;
  if not found then raise exception 'report_not_found' using errcode = 'P0002'; end if;
  if x.status <> 'open' then raise exception 'not_editable' using errcode = '55000'; end if;
  update public.discussion_reports set status = v_st, resolved_by = v_a, resolved_at = now(), resolution_note = left(nullif(btrim(p_note), ''), 500)
   where status = 'open' and discussion_id = x.discussion_id and reply_id is not distinct from x.reply_id;
  get diagnostics v_n = row_count;
  perform private.discussion_log(v_a, p_action || '_report', case when x.reply_id is null then 'discussion' else 'reply' end, coalesce(x.reply_id, x.discussion_id), x.discussion_id, p_note);
  return v_n;
end $$;

create function public.admin_discussion_categories() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_a uuid := private.discussion_admin();
begin
  return jsonb_build_object('items', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'slug', c.slug, 'name', c.name, 'kind', c.kind, 'is_active', c.is_active, 'sort_order', c.sort_order,
      'count', (select count(*) from public.discussions d where d.category_id = c.id and d.status in ('open', 'closed'))) order by c.sort_order, c.name) from public.discussion_categories c), '[]'::jsonb));
end $$;

-- creates an academic TOPIC category (p_id null) or renames/reorders one. Department categories mirror the official departments and cannot be renamed here.
create function public.admin_discussion_category_save(p_id uuid, p_name text, p_sort int default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_a uuid := private.discussion_admin(); v_name text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'); v_slug text; v_id uuid; c public.discussion_categories;
begin
  if char_length(v_name) not between 2 and 80 then raise exception 'invalid_input' using errcode = '22023'; end if;
  v_slug := btrim(regexp_replace(lower(v_name), '[^a-z0-9]+', '-', 'g'), '-');
  if v_slug = '' then raise exception 'invalid_input' using errcode = '22023'; end if;
  if p_id is null then
    if (select count(*) from public.discussion_categories) >= 30 then raise exception 'category_limit' using errcode = '54000'; end if;
    if exists (select 1 from public.discussion_categories where slug = v_slug or lower(name) = lower(v_name)) then raise exception 'duplicate_submission' using errcode = '23505'; end if;
    insert into public.discussion_categories (slug, name, kind, sort_order) values (v_slug, v_name, 'topic', coalesce(p_sort, 100)) returning id into v_id;
  else
    select * into c from public.discussion_categories where id = p_id for update;
    if not found then raise exception 'category_not_found' using errcode = 'P0002'; end if;
    if c.kind <> 'topic' then raise exception 'not_editable' using errcode = '55000'; end if;
    if exists (select 1 from public.discussion_categories where id <> c.id and (slug = v_slug or lower(name) = lower(v_name))) then raise exception 'duplicate_submission' using errcode = '23505'; end if;
    update public.discussion_categories set name = v_name, slug = v_slug, sort_order = coalesce(p_sort, sort_order) where id = c.id; v_id := c.id;
  end if;
  perform private.discussion_log(v_a, case when p_id is null then 'category_create' else 'category_edit' end, 'category', v_id, null, v_name);
  return v_id;
end $$;

create function public.admin_discussion_category_set_active(p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v_a uuid := private.discussion_admin(); c public.discussion_categories;
begin
  select * into c from public.discussion_categories where id = p_id for update;
  if not found then raise exception 'category_not_found' using errcode = 'P0002'; end if;
  if not p_active and (select count(*) from public.discussion_categories where is_active and id <> c.id) < 1 then raise exception 'not_editable' using errcode = '55000'; end if;
  update public.discussion_categories set is_active = coalesce(p_active, true) where id = c.id;
  perform private.discussion_log(v_a, case when p_active then 'category_activate' else 'category_deactivate' end, 'category', c.id, null, c.name);
end $$;

create function public.admin_discussion_attachment_remove(p_attachment uuid, p_note text default null) returns text
language plpgsql security definer set search_path = '' as $$
declare v_a uuid := private.discussion_admin(); t public.discussion_attachments;
begin
  select * into t from public.discussion_attachments where id = p_attachment and status = 'active' for update;
  if not found then raise exception 'attachment_not_found' using errcode = 'P0002'; end if;
  update public.discussion_attachments set status = 'removed' where id = t.id;
  perform private.discussion_log(v_a, 'remove_attachment', 'attachment', t.id, t.discussion_id, p_note);
  return t.storage_path;
end $$;

create function public.admin_discussion_activity(p_limit int default 30, p_before_ts timestamptz default null, p_before_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_a uuid := private.discussion_admin(); v_lim int := least(greatest(coalesce(p_limit, 30), 1), 100); v_rows jsonb; v_n int;
begin
  if (p_before_ts is null) <> (p_before_id is null) then raise exception 'invalid_input' using errcode = '22023'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'action', x.action, 'target_type', x.target_type, 'note', x.note, 'created_at', x.created_at, 'discussion_id', x.discussion_id,
            'discussion_title', d.title, 'admin_name', a.full_name) order by x.created_at desc, x.id desc), '[]'::jsonb), count(*) into v_rows, v_n
    from (select * from public.discussion_mod_log q where p_before_ts is null or (q.created_at, q.id) < (p_before_ts, p_before_id) order by q.created_at desc, q.id desc limit v_lim + 1) x
    left join public.discussions d on d.id = x.discussion_id left join public.admins a on a.id = x.admin_id;
  return jsonb_build_object('items', case when v_n > v_lim then v_rows - v_lim else v_rows end, 'has_more', v_n > v_lim);
end $$;

-- 11. grants ---------------------------------------------------------------------------------------------------------------------------------------------------
do $$
declare f record;
begin
  for f in select p.oid::regprocedure sig from pg_proc p where p.pronamespace = 'public'::regnamespace
            and (p.proname in ('discussion_toggle_helpful', 'discussion_mark_answer', 'discussion_toggle_save', 'discussion_saved_list', 'discussion_popular', 'discussion_report', 'discussion_unread_count',
                               'discussion_notifications_list', 'discussion_notifications_read', 'discussion_attachment_add', 'discussion_attachment_delete') or p.proname like 'admin\_discussion\_%') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
