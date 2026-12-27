-- NursePoint Academy - EVENT CENTER, Stage E5 - migration 0027 (event certificates).
-- A SEPARATE system from the CBT certificates: own table, own numbering (NPE-), own verification function. The tables, functions and QR verification of the CBT
-- certificates (migration 0019) are NOT touched. Requires 0001-0026. Rollback: supabase/rollback/0027_rollback.sql.
--
-- Flow: administrators prepare DRAFT certificates for confirmed recipients (winners of a confirmed run, attendees, or one student by hand) -> may correct the
-- printed name -> APPROVE (this is the publication step) -> the student sees and downloads only their own certificate; anyone can verify the QR code, and the
-- public answer holds only name, event, achievement, number and date. A snapshot of everything printed is stored, so later edits to a profile or event change nothing.

create table public.event_certificates (
  id                 uuid primary key default gen_random_uuid(),
  certificate_no     text not null,
  verification_token text not null,
  event_id           uuid not null references public.events (id) on delete restrict,
  student_id         uuid not null references public.profiles (id) on delete cascade,
  exam_id            uuid references public.exams (id) on delete restrict,
  award_id           uuid references public.event_awards (id) on delete set null,
  status             text not null default 'draft',
  student_name       text not null,
  original_name      text,                                  -- set when an administrator corrected the printed name
  event_title        text not null,
  event_date         timestamptz not null,
  exam_title         text,
  achievement        text not null,
  position           int,
  created_by         uuid references auth.users (id) on delete set null,
  created_at         timestamptz not null default now(),
  approved_by        uuid references auth.users (id) on delete set null,
  approved_at        timestamptz,
  revoked_by         uuid references auth.users (id) on delete set null,
  revoked_at         timestamptz,
  revoke_reason      text,
  constraint evc_status check (status in ('draft', 'approved', 'revoked')),
  constraint evc_no     check (certificate_no ~ '^NPE-[0-9]{4}-[0-9A-F]{10}$'),
  constraint evc_token  check (verification_token ~ '^[0-9a-f]{64}$'),
  constraint evc_name   check (char_length(btrim(student_name)) between 2 and 100),
  constraint evc_ach    check (char_length(btrim(achievement)) between 3 and 160),
  constraint evc_appr   check (status <> 'approved' or approved_at is not null),
  constraint evc_rev    check (status <> 'revoked' or revoked_at is not null)
);
create unique index event_certificates_no_key    on public.event_certificates (certificate_no);
create unique index event_certificates_token_key on public.event_certificates (verification_token);
create unique index event_certificates_no_duplicates on public.event_certificates
  (event_id, student_id, coalesce(exam_id, '00000000-0000-0000-0000-000000000000'::uuid), lower(btrim(achievement))) where status <> 'revoked';
create index event_certificates_student_idx on public.event_certificates (student_id, status);
alter table public.event_certificates enable row level security;
revoke all on public.event_certificates from public, anon, authenticated;
grant select on public.event_certificates to authenticated;     -- RLS: administrators only; students use my_event_certificates()
create policy event_certificates_admin_select on public.event_certificates for select to authenticated using (public.is_admin());

create function private.new_event_certificate_no() returns text
language plpgsql volatile set search_path = '' as $$
declare v text;
begin
  loop
    v := 'NPE-' || to_char(now(), 'YYYY') || '-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));
    exit when not exists (select 1 from public.event_certificates where certificate_no = v);
  end loop;
  return v;
end $$;

create function private.event_certificate_json(c public.event_certificates, p_admin boolean) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', c.id, 'certificate_no', c.certificate_no, 'status', c.status, 'student_name', c.student_name, 'event_id', c.event_id, 'event_title', c.event_title,
      'event_date', c.event_date, 'exam_title', c.exam_title, 'achievement', c.achievement, 'position', c.position, 'approved_at', c.approved_at,
      'verification_token', case when c.status = 'approved' then c.verification_token end)
    || case when p_admin then jsonb_build_object('student_id', c.student_id, 'student_email', (select p.email from public.profiles p where p.id = c.student_id), 'original_name', c.original_name,
          'created_at', c.created_at, 'revoke_reason', c.revoke_reason, 'exam_id', c.exam_id) else '{}'::jsonb end;
$$;

-- one draft; the name and event data are snapshotted. Returns the id (existing id when the same certificate already exists).
create function private.event_make_certificate(p_event uuid, p_student uuid, p_exam uuid, p_achievement text, p_position int, p_award uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare e public.events; v_id uuid; v_name text; v_exam text;
begin
  select * into e from public.events where id = p_event;
  select full_name into v_name from public.profiles where id = p_student;
  select title into v_exam from public.exams where id = p_exam;
  select id into v_id from public.event_certificates where event_id = p_event and student_id = p_student and coalesce(exam_id, '00000000-0000-0000-0000-000000000000'::uuid) = coalesce(p_exam, '00000000-0000-0000-0000-000000000000'::uuid)
     and lower(btrim(achievement)) = lower(btrim(p_achievement)) and status <> 'revoked';
  if v_id is not null then return v_id; end if;
  insert into public.event_certificates (certificate_no, verification_token, event_id, student_id, exam_id, award_id, student_name, event_title, event_date, exam_title, achievement, position, created_by)
  values (private.new_event_certificate_no(), replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), p_event, p_student, p_exam, p_award, v_name, e.title, coalesce(e.started_at, e.starts_at), v_exam,
          left(btrim(p_achievement), 160), p_position, (select auth.uid())) returning id into v_id;
  return v_id;
end $$;
revoke all on function private.new_event_certificate_no(), private.event_certificate_json(public.event_certificates, boolean),
  private.event_make_certificate(uuid, uuid, uuid, text, int, uuid) from public, anon, authenticated;

create function private.event_ordinal(n int) returns text language sql immutable set search_path = '' as $$
  select n || case when n % 100 between 11 and 13 then 'th' when n % 10 = 1 then 'st' when n % 10 = 2 then 'nd' when n % 10 = 3 then 'rd' else 'th' end;
$$;
revoke all on function private.event_ordinal(int) from public, anon, authenticated;

-- administrator functions ------------------------------------------------------------------------------------------------------------------------
create function public.admin_event_certificates(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.events where id = p_event) then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  return coalesce((select jsonb_agg(private.event_certificate_json(c, true) order by case c.status when 'draft' then 0 when 'approved' then 1 else 2 end, c.position nulls last, c.student_name)
                     from public.event_certificates c where c.event_id = p_event), '[]'::jsonb);
end $$;

-- source: 'winners' (confirmed candidates of a confirmed run: p_run), 'attendees' (everyone who attended at least p_min_minutes) or 'one' (p_student + p_achievement)
create function public.admin_event_prepare_certificates(p_event uuid, p_source text, p_run uuid default null, p_student uuid default null, p_achievement text default null, p_min_minutes int default 0) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; r public.event_winner_runs; c record; v_before int; v_after int; v_ach text;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_source not in ('winners', 'attendees', 'one') then raise exception 'invalid_input' using errcode = '22023'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status = 'cancelled' or e.status = 'scheduled' then raise exception 'event_bad_state' using errcode = '55000'; end if;   -- certificates are prepared during or after the event
  select count(*) into v_before from public.event_certificates where event_id = p_event;
  if p_source = 'winners' then
    select * into r from public.event_winner_runs where id = p_run and event_id = p_event;
    if not found then raise exception 'run_not_found' using errcode = 'P0002'; end if;
    if r.status <> 'confirmed' then raise exception 'run_not_confirmed' using errcode = '55000'; end if;
    for c in select wc.student_id, wc.rank, (select x.title from public.exams x where x.id = r.exam_id) as exam_title, wc.award_id from public.event_winner_candidates wc where wc.run_id = p_run and wc.decision = 'confirmed' order by wc.rank loop
      perform private.event_make_certificate(p_event, c.student_id, r.exam_id, private.event_ordinal(c.rank) || ' Position: ' || c.exam_title, c.rank, c.award_id);
    end loop;
  elsif p_source = 'attendees' then
    v_ach := 'Certificate of Participation';
    for c in select a.student_id from public.event_attendance a join public.profiles p on p.id = a.student_id and p.account_status = 'active'
             where a.event_id = p_event group by a.student_id
             having coalesce(sum(extract(epoch from (coalesce(a.check_out_at, a.last_seen_at) - a.check_in_at)) / 60), 0) >= greatest(coalesce(p_min_minutes, 0), 0) loop
      perform private.event_make_certificate(p_event, c.student_id, null, v_ach, null, null);
    end loop;
  else
    if p_student is null or not exists (select 1 from public.profiles where id = p_student) then raise exception 'student_not_found' using errcode = 'P0002'; end if;
    if char_length(btrim(coalesce(p_achievement, ''))) not between 3 and 160 then raise exception 'invalid_input' using errcode = '22023'; end if;
    perform private.event_make_certificate(p_event, p_student, null, p_achievement, null, null);
  end if;
  select count(*) into v_after from public.event_certificates where event_id = p_event;
  perform private.event_audit('certificates_prepared', p_event, jsonb_build_object('source', p_source, 'run_id', p_run, 'created', v_after - v_before));
  return jsonb_build_object('created', v_after - v_before);
end $$;

create function public.admin_event_correct_certificate_name(p_cert uuid, p_name text) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.event_certificates; v_name text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if char_length(v_name) not between 2 and 100 or v_name ~ '@' or v_name ~ '[0-9]{4,}' then raise exception 'invalid_name' using errcode = '22023'; end if;
  select * into c from public.event_certificates where id = p_cert for update;
  if not found then raise exception 'certificate_not_found' using errcode = 'P0002'; end if;
  if c.status <> 'draft' then raise exception 'certificate_not_editable' using errcode = '55000'; end if;   -- an approved certificate is revoked and prepared again
  update public.event_certificates set student_name = v_name, original_name = coalesce(original_name, c.student_name) where id = p_cert;
  perform private.event_audit('certificate_name_corrected', c.event_id, jsonb_build_object('certificate_id', p_cert, 'from', c.student_name, 'to', v_name));
end $$;

create function public.admin_event_delete_certificate_draft(p_cert uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.event_certificates;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into c from public.event_certificates where id = p_cert for update;
  if not found then raise exception 'certificate_not_found' using errcode = 'P0002'; end if;
  if c.status <> 'draft' then raise exception 'certificate_not_editable' using errcode = '55000'; end if;
  delete from public.event_certificates where id = p_cert;
  perform private.event_audit('certificate_draft_deleted', c.event_id, jsonb_build_object('certificate_id', p_cert, 'student_id', c.student_id));
end $$;

-- approval = publication. Idempotent. A published 'certificate' award is added so the certificate also appears among the event's awards.
create function public.admin_event_approve_certificates(p_event uuid, p_ids uuid[] default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events; c public.event_certificates; v_ids uuid[]; v_new int := 0; v_award uuid;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status not in ('live', 'ended') then raise exception 'event_bad_state' using errcode = '55000'; end if;
  v_ids := coalesce(p_ids, (select array_agg(id) from public.event_certificates where event_id = p_event and status = 'draft'), '{}');
  if cardinality(v_ids) > 500 then raise exception 'invalid_input' using errcode = '22023'; end if;
  for c in select * from public.event_certificates where id = any (v_ids) order by created_at for update loop
    if c.event_id <> p_event then raise exception 'certificate_not_found' using errcode = 'P0002'; end if;
    continue when c.status = 'approved';
    if c.status <> 'draft' then raise exception 'certificate_not_editable' using errcode = '55000'; end if;
    if not exists (select 1 from public.profiles where id = c.student_id and account_status = 'active') then raise exception 'student_not_active' using errcode = '22023'; end if;
    insert into public.event_awards (event_id, student_id, kind, title, reason, exam_id, position, status, published_at, published_by, created_by)
    values (p_event, c.student_id, 'certificate', left('Certificate: ' || c.achievement, 120), 'Event certificate ' || c.certificate_no, c.exam_id, c.position, 'published', now(), (select auth.uid()), (select auth.uid()))
    on conflict do nothing returning id into v_award;
    update public.event_certificates set status = 'approved', approved_by = (select auth.uid()), approved_at = now(), award_id = coalesce(v_award, award_id) where id = c.id;
    v_award := null; v_new := v_new + 1;
  end loop;
  perform private.event_audit('certificates_approved', p_event, jsonb_build_object('approved', v_new));
  return jsonb_build_object('approved', v_new);
end $$;

create function public.admin_event_revoke_certificate(p_cert uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.event_certificates; v_reason text := btrim(coalesce(p_reason, ''));
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if char_length(v_reason) < 5 or char_length(v_reason) > 500 then raise exception 'reason_required' using errcode = '22023'; end if;
  select * into c from public.event_certificates where id = p_cert for update;
  if not found then raise exception 'certificate_not_found' using errcode = 'P0002'; end if;
  if c.status <> 'approved' then raise exception 'certificate_not_editable' using errcode = '55000'; end if;
  update public.event_certificates set status = 'revoked', revoked_by = (select auth.uid()), revoked_at = now(), revoke_reason = v_reason where id = p_cert;
  update public.event_awards set status = 'revoked', revoked_at = now(), revoked_by = (select auth.uid()), revoke_reason = 'Certificate revoked' where id = c.award_id and kind = 'certificate' and status = 'published';
  perform private.event_audit('certificate_revoked', c.event_id, jsonb_build_object('certificate_id', p_cert, 'student_id', c.student_id, 'reason', v_reason));
end $$;

-- student: own approved certificates only
create function public.my_event_certificates() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(private.event_certificate_json(c, false) order by c.approved_at desc) from public.event_certificates c where c.student_id = v_uid and c.status = 'approved'), '[]'::jsonb);
end $$;

-- PUBLIC verification: exactly the same generic answer for every malformed or unknown token; no e-mail, phone, score or student id
create function public.verify_event_certificate(p_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c public.event_certificates; v_tok text := lower(btrim(coalesce(p_token, '')));
begin
  if v_tok !~ '^[0-9a-f]{64}$' then return jsonb_build_object('status', 'invalid'); end if;
  select * into c from public.event_certificates where verification_token = v_tok and status in ('approved', 'revoked');
  if not found then return jsonb_build_object('status', 'invalid'); end if;
  if c.status = 'revoked' then return jsonb_build_object('status', 'revoked', 'certificate_no', c.certificate_no); end if;
  return jsonb_build_object('status', 'valid', 'certificate_no', c.certificate_no, 'student_name', c.student_name, 'event_title', c.event_title, 'achievement', c.achievement, 'event_date', c.event_date, 'issued_at', c.approved_at);
end $$;

revoke all on function public.admin_event_certificates(uuid), public.admin_event_prepare_certificates(uuid, text, uuid, uuid, text, int), public.admin_event_correct_certificate_name(uuid, text),
  public.admin_event_delete_certificate_draft(uuid), public.admin_event_approve_certificates(uuid, uuid[]), public.admin_event_revoke_certificate(uuid, text),
  public.my_event_certificates(), public.verify_event_certificate(text) from public, anon, authenticated;
grant execute on function public.admin_event_certificates(uuid), public.admin_event_prepare_certificates(uuid, text, uuid, uuid, text, int), public.admin_event_correct_certificate_name(uuid, text),
  public.admin_event_delete_certificate_draft(uuid), public.admin_event_approve_certificates(uuid, uuid[]), public.admin_event_revoke_certificate(uuid, text), public.my_event_certificates() to authenticated;
grant execute on function public.verify_event_certificate(text) to anon, authenticated;   -- public, read-only
