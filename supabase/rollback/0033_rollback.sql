-- Rollback of 0033 (Academic Discussion complete). WARNING: deletes reactions, saves, reports, notifications, attachment records and the moderation log.
-- Stored image files in the bucket are NOT removed by SQL: empty the 'discussion-attachments' bucket from the dashboard first, then run this.
drop policy if exists discussion_att_select on storage.objects; drop policy if exists discussion_att_insert on storage.objects; drop policy if exists discussion_att_delete on storage.objects;
delete from storage.buckets where id = 'discussion-attachments';
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'admin\_discussion\_%' or p.proname in ('discussion_toggle_helpful','discussion_mark_answer','discussion_toggle_save','discussion_saved_list','discussion_popular','discussion_report','discussion_unread_count','discussion_notifications_list','discussion_notifications_read','discussion_attachment_add','discussion_attachment_delete','discussion_storage_can_upload','discussion_storage_can_read','discussion_storage_can_delete')) loop
    execute 'drop function ' || f.sig; end loop; end $$;
-- restore the Stage 1 versions of the redefined functions (0032) before dropping the columns they read
create or replace function private.discussion_card(d public.discussions, p_uid uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', d.id, 'title', d.title, 'preview', left(d.body, 180), 'status', d.status, 'is_pinned', d.is_pinned, 'is_featured', d.is_featured,
      'reply_count', d.reply_count, 'created_at', d.created_at, 'last_activity_at', d.last_activity_at, 'edited', d.edited_at is not null, 'is_mine', d.author_id = p_uid,
      'author_name', private.discussion_name(p.full_name), 'author_initials', private.discussion_initials(p.full_name),
      'category', jsonb_build_object('id', c.id, 'slug', c.slug, 'name', c.name, 'kind', c.kind))
    from public.discussion_categories c, public.profiles p where c.id = d.category_id and p.id = d.author_id;
$$;
create or replace function public.discussion_get(p_id uuid, p_limit int default 100) returns jsonb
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
create or replace function public.discussion_reply(p_discussion uuid, p_body text) returns uuid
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
drop table if exists public.discussion_mod_log, public.discussion_attachments, public.discussion_notifications, public.discussion_reports, public.discussion_saves, public.discussion_reactions;
alter table public.discussions drop column if exists accepted_reply_id, drop column if exists hidden_from, drop column if exists helpful_count;
alter table public.discussion_replies drop column if exists helpful_count;
drop function if exists private.discussion_admin_card(public.discussions), private.discussion_log(uuid, text, text, uuid, uuid, text), private.discussion_notify(uuid, text, uuid, uuid, text, text), private.discussion_admin(), private.discussion_user_guard();
