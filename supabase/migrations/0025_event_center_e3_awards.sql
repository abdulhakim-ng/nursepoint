-- NursePoint Academy - EVENT CENTER, Stage E3 - migration 0025 (award preparation, live publication, entitlements).
-- Adds ONLY new objects (table event_awards + functions). Reuses book_access and books.kind for book / lecture-note / study-guide awards; changes no existing
-- table, function, policy or data. CBT awards are RECOGNITION ONLY (no extra attempts, no change to any exam rule). Requires 0001-0024.
-- Rollback: supabase/rollback/0025_rollback.sql.
--
-- Flow: administrators prepare PRIVATE DRAFT awards -> the event host publishes approved awards while the event is LIVE -> participants see them.
-- Publishing a book / lecture-note / study-guide award grants access ONLY to the named student, idempotently (publishing twice changes nothing; an access
-- the student already had is never touched, and revoking the award removes only the access that the award itself created).

create table public.event_awards (
  id               uuid primary key default gen_random_uuid(),
  event_id         uuid not null references public.events (id) on delete cascade,
  student_id       uuid not null references public.profiles (id) on delete cascade,
  kind             text not null,
  title            text not null,
  reason           text not null default '',
  book_id          uuid references public.books (id) on delete restrict,
  exam_id          uuid references public.exams (id) on delete restrict,
  position         int,
  show_score       boolean not null default false,         -- scores are PRIVATE unless an administrator switches this on for this award
  score_percentage numeric(5, 2),                          -- snapshot used only when show_score is true
  name_mode        text not null default 'full',           -- how the awardee is named to other participants
  status           text not null default 'draft',
  grants           jsonb not null default '[]'::jsonb,     -- access types that publishing this award created (so revoking removes only those)
  published_at     timestamptz,
  published_by     uuid references auth.users (id) on delete set null,
  revoked_at       timestamptz,
  revoked_by       uuid references auth.users (id) on delete set null,
  revoke_reason    text,
  created_by       uuid references auth.users (id) on delete set null,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint eva_kind     check (kind in ('book', 'lecture_note', 'study_guide', 'cbt_recognition', 'recognition', 'certificate')),
  constraint eva_status   check (status in ('draft', 'published', 'revoked')),
  constraint eva_name     check (name_mode in ('full', 'display', 'anonymous')),
  constraint eva_title    check (char_length(btrim(title)) between 3 and 120),
  constraint eva_reason   check (char_length(reason) <= 500),
  constraint eva_pos      check (position is null or position between 1 and 1000),
  constraint eva_book     check ((kind in ('book', 'lecture_note', 'study_guide')) = (book_id is not null)),
  constraint eva_pub      check (status <> 'published' or (published_at is not null)),
  constraint eva_rev      check (status <> 'revoked' or (revoked_at is not null))
);
-- duplicate protection: the same student cannot hold the same live award twice
create unique index event_awards_no_duplicates on public.event_awards
  (event_id, student_id, kind, coalesce(book_id, '00000000-0000-0000-0000-000000000000'::uuid), coalesce(exam_id, '00000000-0000-0000-0000-000000000000'::uuid), lower(btrim(title)))
  where status <> 'revoked';
create index event_awards_event_idx   on public.event_awards (event_id, status);
create index event_awards_student_idx on public.event_awards (student_id, status);
alter table public.event_awards enable row level security;
revoke all on public.event_awards from public, anon, authenticated;
grant select on public.event_awards to authenticated;       -- RLS: administrators only (students never read drafts or other people's awards directly)
create policy event_awards_admin_select on public.event_awards for select to authenticated using (public.is_admin());

-- helpers ------------------------------------------------------------------------------------------------------------------------------------
create function private.event_can_publish(e public.events) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_admin() and (e.host_id = (select auth.uid()) or e.host_id is null or not exists (select 1 from public.admins a where a.id = e.host_id and a.is_active));
$$;

-- the name shown to OTHER participants (never e-mail or phone). A student hidden from the Hall of Fame is always shown anonymously.
create function private.event_award_name(a public.event_awards) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when a.name_mode = 'anonymous' or coalesce(h.hidden, false) then 'Student ' || upper(substr(md5(a.student_id::text || a.event_id::text), 1, 8))
    when a.name_mode = 'display' then coalesce(h.display_name, split_part(btrim(p.full_name), ' ', 1) || coalesce(' ' || nullif(left(regexp_replace(btrim(p.full_name), '^.*\s', ''), 1), '') || '.', ''))
    else p.full_name end
  from public.profiles p left join public.hall_of_fame_profiles h on h.student_id = p.id where p.id = a.student_id;
$$;

create function private.event_award_json(a public.event_awards, p_admin boolean, p_viewer uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', a.id, 'event_id', a.event_id, 'kind', a.kind, 'title', a.title, 'reason', a.reason, 'position', a.position,
      'exam_title', (select x.title from public.exams x where x.id = a.exam_id), 'book_title', (select b.title from public.books b where b.id = a.book_id),
      'status', a.status, 'published_at', a.published_at, 'show_score', a.show_score,
      'percentage', case when a.show_score or p_admin then a.score_percentage end)
    || case when p_admin then jsonb_build_object('student_id', a.student_id, 'student_name', (select p.full_name from public.profiles p where p.id = a.student_id),
          'student_email', (select p.email from public.profiles p where p.id = a.student_id), 'book_id', a.book_id, 'exam_id', a.exam_id, 'name_mode', a.name_mode,
          'grants', a.grants, 'revoke_reason', a.revoke_reason, 'created_at', a.created_at)
       else jsonb_build_object('awardee', private.event_award_name(a), 'is_mine', a.student_id = p_viewer) end;
$$;

-- publish one draft award (idempotent). Called by the host-only publish functions.
create function private.event_publish_award(p_award uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare a public.event_awards; b public.books; v_t text; x public.book_access; v_grants jsonb := '[]'::jsonb;
begin
  select * into a from public.event_awards where id = p_award for update;
  if not found then raise exception 'award_not_found' using errcode = 'P0002'; end if;
  if a.status = 'published' then return false; end if;               -- already published: nothing changes
  if a.status <> 'draft' then raise exception 'award_bad_state' using errcode = '55000'; end if;
  if a.kind = 'certificate' then raise exception 'use_certificates' using errcode = '55000'; end if;
  if not exists (select 1 from public.profiles p where p.id = a.student_id and p.account_status = 'active') then raise exception 'student_not_active' using errcode = '22023'; end if;
  if a.book_id is not null then
    select * into b from public.books where id = a.book_id;
    if not found or b.status <> 'published' or b.kind <> a.kind then raise exception 'book_not_available' using errcode = '55000'; end if;
    foreach v_t in array array['read_online', 'download'] loop
      continue when (v_t = 'read_online' and not b.read_enabled) or (v_t = 'download' and not b.download_enabled);
      select * into x from public.book_access where student_id = a.student_id and book_id = a.book_id and access_type = v_t for update;
      if not found then
        insert into public.book_access (student_id, book_id, access_type, status, source, granted_by) values (a.student_id, a.book_id, v_t, 'active', 'admin_grant', (select auth.uid()));
        v_grants := v_grants || to_jsonb(v_t);
      elsif x.status = 'revoked' or (x.expires_at is not null and x.expires_at < now()) then
        update public.book_access set status = 'active', expires_at = null, granted_by = (select auth.uid()), granted_at = now() where id = x.id;
        v_grants := v_grants || to_jsonb(v_t);
      end if;
    end loop;
  end if;
  update public.event_awards set status = 'published', published_at = now(), published_by = (select auth.uid()), grants = v_grants, updated_at = now() where id = a.id;
  perform private.event_audit('award_published', a.event_id, jsonb_build_object('award_id', a.id, 'student_id', a.student_id, 'kind', a.kind, 'granted', v_grants));
  return true;
end $$;
revoke all on function private.event_can_publish(public.events), private.event_award_name(public.event_awards), private.event_award_json(public.event_awards, boolean, uuid),
  private.event_publish_award(uuid) from public, anon, authenticated;

-- administrator functions ----------------------------------------------------------------------------------------------------------------------
create function public.admin_event_awards(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.events where id = p_event) then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  return coalesce((select jsonb_agg(private.event_award_json(a, true, null) order by case a.status when 'draft' then 0 when 'published' then 1 else 2 end, a.position nulls last, a.created_at)
                     from public.event_awards a where a.event_id = p_event), '[]'::jsonb);
end $$;

-- create or edit a DRAFT. keys: id, event_id, student_id | student_email, kind, title, reason, book_id, exam_id, position, show_score, name_mode
create function public.admin_save_event_award(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid := nullif(p ->> 'id', '')::uuid; a public.event_awards; e public.events; v_event uuid; v_student uuid; v_kind text; v_title text; v_reason text; v_book uuid; v_exam uuid;
  v_pos int; v_show boolean; v_mode text; v_pct numeric; b public.books;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'invalid_input' using errcode = '22023'; end if;
  if v_id is not null then
    select * into a from public.event_awards where id = v_id for update;
    if not found then raise exception 'award_not_found' using errcode = 'P0002'; end if;
    if a.status <> 'draft' then raise exception 'award_not_editable' using errcode = '55000'; end if;
  end if;
  v_event := coalesce(nullif(p ->> 'event_id', '')::uuid, a.event_id);
  select * into e from public.events where id = v_event for share;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status not in ('scheduled', 'live') then raise exception 'event_closed' using errcode = '55000'; end if;
  if a.id is not null and v_event <> a.event_id then raise exception 'invalid_input' using errcode = '22023'; end if;
  v_student := case when p ? 'student_id' then nullif(p ->> 'student_id', '')::uuid
                    when p ? 'student_email' then (select id from public.profiles where lower(email) = lower(btrim(p ->> 'student_email'))) else a.student_id end;
  if v_student is null then raise exception 'student_not_found' using errcode = 'P0002'; end if;
  if not private.event_eligible(e, v_student) then raise exception 'student_not_eligible' using errcode = '22023'; end if;
  v_kind   := case when p ? 'kind' then p ->> 'kind' else a.kind end;
  v_reason := case when p ? 'reason' then btrim(coalesce(p ->> 'reason', '')) else coalesce(a.reason, '') end;
  v_book   := case when p ? 'book_id' then nullif(p ->> 'book_id', '')::uuid else a.book_id end;
  v_exam   := case when p ? 'exam_id' then nullif(p ->> 'exam_id', '')::uuid else a.exam_id end;
  v_pos    := case when p ? 'position' then nullif(p ->> 'position', '')::int else a.position end;
  v_show   := case when p ? 'show_score' then coalesce((p ->> 'show_score')::boolean, false) else coalesce(a.show_score, false) end;
  v_mode   := case when p ? 'name_mode' then p ->> 'name_mode' else coalesce(a.name_mode, 'full') end;
  if v_kind is null or v_kind not in ('book', 'lecture_note', 'study_guide', 'cbt_recognition', 'recognition') then
    if v_kind = 'certificate' then raise exception 'use_certificates' using errcode = '22023'; end if;
    raise exception 'invalid_input' using errcode = '22023';
  end if;
  if v_kind in ('book', 'lecture_note', 'study_guide') then
    select * into b from public.books where id = v_book;
    if v_book is null or not found or b.kind <> v_kind or b.status <> 'published' then raise exception 'book_not_available' using errcode = '22023'; end if;
  else v_book := null; end if;
  if v_kind = 'cbt_recognition' and v_exam is null then raise exception 'exam_required' using errcode = '22023'; end if;
  if v_exam is not null and not exists (select 1 from public.exams where id = v_exam) then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  v_title := case when p ? 'title' then btrim(coalesce(p ->> 'title', '')) else a.title end;
  if v_title is null or v_title = '' then
    v_title := case v_kind when 'book' then 'Book award: ' || b.title when 'lecture_note' then 'Lecture note award: ' || b.title when 'study_guide' then 'Study guide award: ' || b.title
                           when 'cbt_recognition' then 'CBT recognition' else 'Recognition award' end;
    v_title := left(v_title, 120);
  end if;
  v_pct := (select r.percentage from public.exam_results r where r.exam_id = v_exam and r.student_id = v_student);
  begin
    if a.id is null then
      insert into public.event_awards (event_id, student_id, kind, title, reason, book_id, exam_id, position, show_score, score_percentage, name_mode, created_by)
      values (v_event, v_student, v_kind, v_title, v_reason, v_book, v_exam, v_pos, v_show, v_pct, v_mode, (select auth.uid())) returning id into v_id;
      perform private.event_audit('award_drafted', v_event, jsonb_build_object('award_id', v_id, 'student_id', v_student, 'kind', v_kind));
    else
      update public.event_awards set student_id = v_student, kind = v_kind, title = v_title, reason = v_reason, book_id = v_book, exam_id = v_exam, position = v_pos,
             show_score = v_show, score_percentage = v_pct, name_mode = v_mode, updated_at = now() where id = a.id;
      perform private.event_audit('award_updated', v_event, jsonb_build_object('award_id', a.id));
    end if;
  exception when unique_violation then raise exception 'duplicate_award' using errcode = '23505';
  end;
  return v_id;
end $$;

create function public.admin_delete_event_award(p_award uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.event_awards;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into a from public.event_awards where id = p_award for update;
  if not found then raise exception 'award_not_found' using errcode = 'P0002'; end if;
  if a.status <> 'draft' then raise exception 'award_not_editable' using errcode = '55000'; end if;   -- a published award is revoked, never deleted
  delete from public.event_awards where id = p_award;
  perform private.event_audit('award_draft_deleted', a.event_id, jsonb_build_object('award_id', a.id, 'student_id', a.student_id));
end $$;

-- host-only publication, only while the event is live. Several awards can be published together (one call, one transaction).
create function public.admin_event_publish_awards(p_event uuid, p_awards uuid[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_id uuid; v_new int := 0; v_ids uuid[];
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if not private.event_can_publish(e) then raise exception 'not_event_host' using errcode = '42501'; end if;
  if e.status <> 'live' then raise exception 'event_not_live' using errcode = '55000'; end if;
  v_ids := coalesce(p_awards, (select array_agg(id order by position nulls last, created_at) from public.event_awards where event_id = p_event and status = 'draft'), '{}');
  if cardinality(v_ids) > 200 then raise exception 'invalid_input' using errcode = '22023'; end if;
  foreach v_id in array v_ids loop
    if not exists (select 1 from public.event_awards where id = v_id and event_id = p_event) then raise exception 'award_not_found' using errcode = 'P0002'; end if;
    if private.event_publish_award(v_id) then v_new := v_new + 1; end if;
  end loop;
  return jsonb_build_object('published', v_new, 'already_published', cardinality(v_ids) - v_new);
end $$;

create function public.admin_event_revoke_award(p_award uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.event_awards; v_reason text := btrim(coalesce(p_reason, '')); v_t text;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if char_length(v_reason) < 5 or char_length(v_reason) > 500 then raise exception 'reason_required' using errcode = '22023'; end if;
  select * into a from public.event_awards where id = p_award for update;
  if not found then raise exception 'award_not_found' using errcode = 'P0002'; end if;
  if a.status <> 'published' then raise exception 'award_bad_state' using errcode = '55000'; end if;
  for v_t in select jsonb_array_elements_text(a.grants) loop
    update public.book_access set status = 'revoked' where student_id = a.student_id and book_id = a.book_id and access_type = v_t and source = 'admin_grant';
  end loop;
  update public.event_awards set status = 'revoked', revoked_at = now(), revoked_by = (select auth.uid()), revoke_reason = v_reason, updated_at = now() where id = a.id;
  perform private.event_audit('award_revoked', a.event_id, jsonb_build_object('award_id', a.id, 'student_id', a.student_id, 'reason', v_reason, 'access_removed', a.grants));
end $$;

-- books the administrator may award (published ones of the requested kind)
create function public.admin_event_award_books(p_kind text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_kind not in ('book', 'lecture_note', 'study_guide') then raise exception 'invalid_input' using errcode = '22023'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'title', b.title) order by b.title) from public.books b where b.kind = p_kind and b.status = 'published'), '[]'::jsonb);
end $$;

-- student functions ----------------------------------------------------------------------------------------------------------------------------
-- published awards of an event that the student may see: participants of a live event, or eligible students once the history is published
create function public.event_awards_view(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid());
begin
  e := private.event_for_student(p_event);
  if exists (select 1 from public.event_registrations r where r.event_id = p_event and r.student_id = v_uid and r.status = 'removed') then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status = 'ended' and not e.history_published then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status = 'live' and not exists (select 1 from public.event_registrations r where r.event_id = p_event and r.student_id = v_uid)
     and not exists (select 1 from public.event_attendance a where a.event_id = p_event and a.student_id = v_uid) then
    return jsonb_build_object('awards', '[]'::jsonb, 'participant', false);
  end if;
  return jsonb_build_object('participant', true, 'awards', coalesce((select jsonb_agg(private.event_award_json(a, false, v_uid) order by a.published_at, a.position nulls last)
            from public.event_awards a where a.event_id = p_event and a.status = 'published' and e.status in ('live', 'ended')), '[]'::jsonb));
end $$;

-- the student's OWN published awards across events
create function public.my_event_awards() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(private.event_award_json(a, false, v_uid) || jsonb_build_object('event_title', (select e.title from public.events e where e.id = a.event_id),
            'event_date', (select e.starts_at from public.events e where e.id = a.event_id)) order by a.published_at desc)
            from public.event_awards a where a.student_id = v_uid and a.status = 'published'), '[]'::jsonb);
end $$;

revoke all on function public.admin_event_awards(uuid), public.admin_save_event_award(jsonb), public.admin_delete_event_award(uuid), public.admin_event_publish_awards(uuid, uuid[]),
  public.admin_event_revoke_award(uuid, text), public.admin_event_award_books(text), public.event_awards_view(uuid), public.my_event_awards() from public, anon, authenticated;
grant execute on function public.admin_event_awards(uuid), public.admin_save_event_award(jsonb), public.admin_delete_event_award(uuid), public.admin_event_publish_awards(uuid, uuid[]),
  public.admin_event_revoke_award(uuid, text), public.admin_event_award_books(text), public.event_awards_view(uuid), public.my_event_awards() to authenticated;
