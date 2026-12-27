-- NursePoint Academy - EVENT CENTER, Stage E7 - migration 0029 (post-event feedback, feedback summaries, event record for the history page).
-- Adds ONLY new objects. TEXT ONLY: there is no audio or video replay; the "event record" is text, awards, announcements, attendance summary and an
-- administrator-approved chat transcript. Requires 0001-0028. Rollback: supabase/rollback/0029_rollback.sql.

create table public.event_feedback (
  event_id            uuid not null references public.events (id) on delete cascade,
  student_id          uuid not null references public.profiles (id) on delete cascade,
  organization_rating int not null,
  chat_rating         int,
  awards_rating       int,
  suggestions         text not null default '',
  submitted_at        timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  primary key (event_id, student_id),
  constraint evf_org   check (organization_rating between 1 and 5),
  constraint evf_chat  check (chat_rating is null or chat_rating between 1 and 5),
  constraint evf_award check (awards_rating is null or awards_rating between 1 and 5),
  constraint evf_text  check (char_length(suggestions) <= 1000)
);
alter table public.event_feedback enable row level security;
revoke all on public.event_feedback from public, anon, authenticated;
grant select on public.event_feedback to authenticated;     -- RLS: administrators only (a student reads only their own through my_event_feedback)
create policy event_feedback_admin_select on public.event_feedback for select to authenticated using (public.is_admin());

-- a student may give feedback on an ENDED event they actually attended (and was not removed from)
create function private.event_feedback_allowed(p_event uuid, p_uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.events e where e.id = p_event and e.status = 'ended')
     and exists (select 1 from public.event_attendance a where a.event_id = p_event and a.student_id = p_uid)
     and not exists (select 1 from public.event_registrations r where r.event_id = p_event and r.student_id = p_uid and r.status = 'removed');
$$;
revoke all on function private.event_feedback_allowed(uuid, uuid) from public, anon, authenticated;

create function public.event_submit_feedback(p_event uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); e public.events; v_org int; v_chat int; v_awards int; v_text text;
begin
  e := private.event_for_student(p_event);
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'invalid_input' using errcode = '22023'; end if;
  if not private.event_feedback_allowed(p_event, v_uid) then raise exception 'feedback_not_allowed' using errcode = '42501'; end if;
  v_org := nullif(p ->> 'organization_rating', '')::int; v_chat := nullif(p ->> 'chat_rating', '')::int; v_awards := nullif(p ->> 'awards_rating', '')::int;
  v_text := btrim(coalesce(p ->> 'suggestions', ''));
  if v_org is null or v_org not between 1 and 5 or (v_chat is not null and v_chat not between 1 and 5) or (v_awards is not null and v_awards not between 1 and 5) or char_length(v_text) > 1000 then
    raise exception 'invalid_input' using errcode = '22023'; end if;
  insert into public.event_feedback (event_id, student_id, organization_rating, chat_rating, awards_rating, suggestions) values (p_event, v_uid, v_org, v_chat, v_awards, v_text)
  on conflict (event_id, student_id) do update set organization_rating = excluded.organization_rating, chat_rating = excluded.chat_rating, awards_rating = excluded.awards_rating,
    suggestions = excluded.suggestions, updated_at = now();
  return jsonb_build_object('saved', true);
end $$;

create function public.my_event_feedback(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); e public.events; f public.event_feedback;
begin
  e := private.event_for_student(p_event);
  select * into f from public.event_feedback where event_id = p_event and student_id = v_uid;
  return jsonb_build_object('allowed', private.event_feedback_allowed(p_event, v_uid), 'submitted', found,
    'feedback', case when found then jsonb_build_object('organization_rating', f.organization_rating, 'chat_rating', f.chat_rating, 'awards_rating', f.awards_rating, 'suggestions', f.suggestions, 'submitted_at', f.submitted_at) end);
end $$;

-- administrators: anonymous summary (no student id, name or e-mail is ever returned with a comment)
create function public.admin_event_feedback_summary(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_att int;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.events where id = p_event) then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  select count(distinct student_id) into v_att from public.event_attendance where event_id = p_event;
  return jsonb_build_object('attended', v_att, 'responses', (select count(*) from public.event_feedback where event_id = p_event),
    'organization_avg', (select round(avg(organization_rating), 2) from public.event_feedback where event_id = p_event),
    'chat_avg', (select round(avg(chat_rating), 2) from public.event_feedback where event_id = p_event),
    'awards_avg', (select round(avg(awards_rating), 2) from public.event_feedback where event_id = p_event),
    'organization_counts', (select coalesce(jsonb_object_agg(r, n), '{}'::jsonb) from (select organization_rating r, count(*) n from public.event_feedback where event_id = p_event group by 1) x),
    'chat_counts', (select coalesce(jsonb_object_agg(r, n), '{}'::jsonb) from (select chat_rating r, count(*) n from public.event_feedback where event_id = p_event and chat_rating is not null group by 1) x),
    'awards_counts', (select coalesce(jsonb_object_agg(r, n), '{}'::jsonb) from (select awards_rating r, count(*) n from public.event_feedback where event_id = p_event and awards_rating is not null group by 1) x),
    'suggestions', (select coalesce(jsonb_agg(jsonb_build_object('text', suggestions, 'submitted_at', submitted_at) order by submitted_at desc), '[]'::jsonb) from public.event_feedback where event_id = p_event and suggestions <> ''));
end $$;

create function public.admin_event_feedback_overview() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('event_id', e.id, 'title', e.title, 'ended_at', e.ended_at,
      'attended', (select count(distinct student_id) from public.event_attendance a where a.event_id = e.id),
      'responses', (select count(*) from public.event_feedback f where f.event_id = e.id),
      'organization_avg', (select round(avg(organization_rating), 2) from public.event_feedback f where f.event_id = e.id)) order by e.ended_at desc)
    from public.events e where e.status = 'ended'), '[]'::jsonb);
end $$;

-- the approved record of an ended event for the student history page
create function public.event_record(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); e public.events;
begin
  e := private.event_for_student(p_event);
  if e.status <> 'ended' or not e.history_published or exists (select 1 from public.event_registrations r where r.event_id = p_event and r.student_id = v_uid and r.status = 'removed') then
    raise exception 'event_not_found' using errcode = 'P0002'; end if;
  return jsonb_build_object('event', private.event_json(e, false),
    'attendance', jsonb_build_object('attended', (select count(distinct student_id) from public.event_attendance where event_id = p_event),
        'registered', (select count(*) from public.event_registrations where event_id = p_event and status = 'registered'),
        'my_minutes', (select coalesce(round(sum(extract(epoch from (coalesce(check_out_at, last_seen_at) - check_in_at)) / 60)::numeric, 0), 0) from public.event_attendance where event_id = p_event and student_id = v_uid),
        'i_attended', exists (select 1 from public.event_attendance where event_id = p_event and student_id = v_uid)),
    'awards', coalesce((select jsonb_agg(private.event_award_json(a, false, v_uid) order by a.published_at, a.position nulls last) from public.event_awards a where a.event_id = p_event and a.status = 'published'), '[]'::jsonb),
    'announcements', coalesce((select jsonb_agg(private.event_message_json(x, false) order by x.id) from (select * from public.event_messages where event_id = p_event and kind = 'announcement' and deleted_at is null order by id limit 50) x), '[]'::jsonb),
    'transcript_available', exists (select 1 from public.event_transcripts t where t.event_id = p_event and t.published),
    'feedback_allowed', private.event_feedback_allowed(p_event, v_uid),
    'feedback_submitted', exists (select 1 from public.event_feedback where event_id = p_event and student_id = v_uid));
end $$;

revoke all on function public.event_submit_feedback(uuid, jsonb), public.my_event_feedback(uuid), public.admin_event_feedback_summary(uuid), public.admin_event_feedback_overview(), public.event_record(uuid) from public, anon, authenticated;
grant execute on function public.event_submit_feedback(uuid, jsonb), public.my_event_feedback(uuid), public.admin_event_feedback_summary(uuid), public.admin_event_feedback_overview(), public.event_record(uuid) to authenticated;
