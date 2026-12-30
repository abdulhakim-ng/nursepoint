-- NursePoint Academy - EVENT CENTER, certificate enhancement - migration 0030. ADDITIVE ONLY: one new table, new functions. No existing table, function, policy or
-- grant is changed. The CBT certificate system (migration 0019/0020) is not touched. Requires 0001-0029. Rollback: supabase/rollback/0030_rollback.sql.
--
-- 1. event_signature: the single, administrator-managed official signature (transparent PNG, base64) plus the printed signatory name and title.
--    Only administrators can read or write the table; students get the image through event_certificate_signature() (it is printed on every certificate they may see).
-- 2. event_room_certificates(event): the approved certificates of an event, for everyone who may be in that event room (display only; the QR token is public by design).
-- 3. event_certificate_official(cert): OWNER ONLY. The one function the official PDF / print flow calls. Everyone else gets 'certificate_not_found'.
--
-- Historical certificates: the signature applies only to certificates APPROVED ON OR AFTER event_signature.effective_from (set when the signature is first saved).
-- Certificates approved earlier keep exactly the look they were issued with. Nothing is regenerated; numbers, tokens and snapshots are never changed.

create table public.event_signature (
  id             smallint primary key default 1,
  png_base64     text not null,
  signer_name    text not null,
  signer_title   text not null,
  effective_from timestamptz not null default now(),
  updated_by     uuid references auth.users (id) on delete set null,
  updated_at     timestamptz not null default now(),
  constraint evs_single check (id = 1),
  constraint evs_png    check (png_base64 ~ '^iVBORw0KGgo[A-Za-z0-9+/=]+$' and char_length(png_base64) <= 262144),
  constraint evs_name   check (char_length(btrim(signer_name)) between 2 and 80),
  constraint evs_title  check (char_length(btrim(signer_title)) between 2 and 120)
);
alter table public.event_signature enable row level security;
revoke all on public.event_signature from public, anon, authenticated;
grant select on public.event_signature to authenticated;
create policy event_signature_admin_select on public.event_signature for select to authenticated using (public.is_admin());

-- administrator: read / save the official signature ---------------------------------------------------------------------------------------------
create function public.admin_event_signature() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare s public.event_signature;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into s from public.event_signature where id = 1;
  if not found then return jsonb_build_object('configured', false); end if;
  return jsonb_build_object('configured', true, 'png', s.png_base64, 'signer_name', s.signer_name, 'signer_title', s.signer_title, 'effective_from', s.effective_from, 'updated_at', s.updated_at);
end $$;

create function public.admin_set_event_signature(p_png text, p_name text, p_title text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_png text := regexp_replace(coalesce(p_png, ''), '\s', '', 'g'); v_name text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'); v_title text := regexp_replace(btrim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if v_png !~ '^iVBORw0KGgo[A-Za-z0-9+/=]+$' or char_length(v_png) > 262144 then raise exception 'invalid_signature_image' using errcode = '22023'; end if;
  if char_length(v_name) not between 2 and 80 or char_length(v_title) not between 2 and 120 then raise exception 'invalid_input' using errcode = '22023'; end if;
  insert into public.event_signature (id, png_base64, signer_name, signer_title, updated_by) values (1, v_png, v_name, v_title, (select auth.uid()))
  on conflict (id) do update set png_base64 = excluded.png_base64, signer_name = excluded.signer_name, signer_title = excluded.signer_title, updated_by = excluded.updated_by, updated_at = now();
  perform private.event_audit('certificate_signature_saved', null, jsonb_build_object('signer', v_name, 'title', v_title, 'bytes', char_length(v_png)));
end $$;

-- students: the printed signature (no table access). Same data is printed on certificates they may see anyway.
create function public.event_certificate_signature() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare s public.event_signature;
begin
  if not public.is_active_student() and not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into s from public.event_signature where id = 1;
  if not found then return jsonb_build_object('configured', false); end if;
  return jsonb_build_object('configured', true, 'png', s.png_base64, 'signer_name', s.signer_name, 'signer_title', s.signer_title, 'effective_from', s.effective_from);
end $$;

-- the Event Room: approved certificates of the event, visible to whoever may see the event's awards (same rules as event_awards_view) ----------------
create function public.event_room_certificates(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare e public.events; v_uid uuid := (select auth.uid());
begin
  e := private.event_for_student(p_event);
  if exists (select 1 from public.event_registrations r where r.event_id = p_event and r.student_id = v_uid and r.status = 'removed') then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status = 'ended' and not e.history_published then raise exception 'event_not_found' using errcode = 'P0002'; end if;
  if e.status not in ('live', 'ended') then return jsonb_build_object('participant', false, 'certificates', '[]'::jsonb); end if;
  if e.status = 'live' and not exists (select 1 from public.event_registrations r where r.event_id = p_event and r.student_id = v_uid)
     and not exists (select 1 from public.event_attendance a where a.event_id = p_event and a.student_id = v_uid) then
    return jsonb_build_object('participant', false, 'certificates', '[]'::jsonb);
  end if;
  return jsonb_build_object('participant', true, 'certificates', coalesce((
    select jsonb_agg(jsonb_build_object('certificate_no', c.certificate_no, 'student_name', c.student_name, 'event_title', c.event_title, 'event_date', c.event_date,
             'achievement', c.achievement, 'position', c.position, 'approved_at', c.approved_at, 'verification_token', c.verification_token,
             'is_mine', c.student_id = v_uid, 'id', case when c.student_id = v_uid then c.id end) order by c.position nulls last, c.approved_at, c.student_name)
    from (select * from public.event_certificates where event_id = p_event and status = 'approved' order by position nulls last, approved_at limit 300) c), '[]'::jsonb));
end $$;

-- OWNER ONLY: the data for the official PDF / print. Any other caller (another student, an administrator acting as a student, anonymous, a guessed or modified id)
-- gets the same 'certificate_not_found'. Logged (at most once per 10 minutes per certificate) so the academy can see official downloads.
create function public.event_certificate_official(p_cert uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.event_certificates; v_uid uuid := (select auth.uid());
begin
  if not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into c from public.event_certificates where id = p_cert and student_id = v_uid and status = 'approved';
  if not found then raise exception 'certificate_not_found' using errcode = 'P0002'; end if;
  if not exists (select 1 from public.event_audit_log l where l.action = 'certificate_official_access' and l.admin_id = v_uid and l.created_at > now() - interval '10 minutes'
                  and l.detail ->> 'certificate_id' = c.id::text) then
    perform private.event_audit('certificate_official_access', c.event_id, jsonb_build_object('certificate_id', c.id, 'by', 'owner'));
  end if;
  return private.event_certificate_json(c, false);
end $$;

revoke all on function public.admin_event_signature(), public.admin_set_event_signature(text, text, text), public.event_certificate_signature(),
  public.event_room_certificates(uuid), public.event_certificate_official(uuid) from public, anon, authenticated;
grant execute on function public.admin_event_signature(), public.admin_set_event_signature(text, text, text), public.event_certificate_signature(),
  public.event_room_certificates(uuid), public.event_certificate_official(uuid) to authenticated;
