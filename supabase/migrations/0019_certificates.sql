-- NursePoint Academy - Stage 3 - migration 0019: Digital certificates + public QR verification.
-- Reuses exams / exam_results / private.exam_released (Stage 2). Certificates are issued ONLY by administrators (single or bulk),
-- never by students, and only for a completed, officially released, passed result of an exam where the admin turned certificates on.
-- Every certificate keeps a snapshot of the data printed on it, a 64-hex-character unpredictable verification token (two gen_random_uuid() values, CSPRNG),
-- and an audit trail. Public verification is one read-only function, verify_certificate(token); there is NO public table access.
-- Requires 0016-0017. Rollback: supabase/rollback/0019_rollback.sql.

-- ---------------------------------------------------------------------------------------------------------
-- 1. Per-exam certificate settings (default OFF: no exam qualifies automatically)
-- ---------------------------------------------------------------------------------------------------------
alter table public.exams
  add column certificate_enabled        boolean not null default false,
  add column certificate_min_percentage int,
  add constraint ex_cert_min check (certificate_min_percentage is null or certificate_min_percentage between 1 and 100);

-- ---------------------------------------------------------------------------------------------------------
-- 2. Tables
-- ---------------------------------------------------------------------------------------------------------
create table public.certificates (
  id                 uuid primary key default gen_random_uuid(),
  certificate_no     text not null,
  verification_token text not null,
  exam_id            uuid not null references public.exams (id) on delete restrict,
  student_id         uuid not null references auth.users (id) on delete cascade,
  version            int  not null default 1,
  status             text not null default 'valid',
  -- snapshot of what is printed on the certificate (it must not change if a profile or exam is edited later)
  student_name       text not null,
  exam_title         text not null,
  programme_name     text,
  department_name    text,
  exam_date          timestamptz not null,
  score              numeric(8,2) not null,
  total_marks        int not null,
  percentage         numeric(5,2) not null,
  result_label       text not null default 'PASSED',
  issued_at          timestamptz not null default now(),
  issued_by          uuid references auth.users (id) on delete set null,
  revoked_at         timestamptz,
  revoked_by         uuid references auth.users (id) on delete set null,
  revoke_reason      text,
  reissued_from      uuid references public.certificates (id) on delete set null,
  constraint cert_status  check (status in ('valid', 'revoked')),
  constraint cert_no_fmt  check (certificate_no ~ '^NPA-[0-9]{4}-[0-9A-F]{10}$'),
  constraint cert_tok_fmt check (verification_token ~ '^[0-9a-f]{64}$'),
  constraint cert_revoked check (status = 'valid' or (revoked_at is not null and char_length(btrim(coalesce(revoke_reason, ''))) >= 5)),
  constraint cert_version check (version >= 1)
);
create unique index certificates_no_key      on public.certificates (certificate_no);
create unique index certificates_token_key   on public.certificates (verification_token);
create unique index certificates_one_valid   on public.certificates (exam_id, student_id) where status = 'valid';   -- no duplicate valid certificate
create unique index certificates_version_key on public.certificates (exam_id, student_id, version);
create index certificates_student_idx on public.certificates (student_id, issued_at desc);
create index certificates_exam_idx    on public.certificates (exam_id, status);

create table public.certificate_audit_logs (
  id             bigint generated always as identity primary key,
  admin_id       uuid references auth.users (id) on delete set null,
  action         text not null,
  certificate_id uuid references public.certificates (id) on delete set null,
  exam_id        uuid references public.exams (id) on delete set null,
  student_id     uuid references auth.users (id) on delete set null,
  detail         jsonb not null default '{}'::jsonb,
  created_at     timestamptz not null default now()
);
create index certificate_audit_logs_created_idx on public.certificate_audit_logs (created_at desc);
create index certificate_audit_logs_cert_idx    on public.certificate_audit_logs (certificate_id);

-- One row per public check of a REAL token (invalid tokens are not stored, so strangers cannot fill the table).
create table public.certificate_verification_log (
  id             bigint generated always as identity primary key,
  certificate_id uuid not null references public.certificates (id) on delete cascade,
  outcome        text not null,
  checked_at     timestamptz not null default now(),
  constraint cvl_outcome check (outcome in ('valid', 'revoked'))
);
create index certificate_verification_log_idx on public.certificate_verification_log (certificate_id, checked_at desc);

-- ---------------------------------------------------------------------------------------------------------
-- 3. RLS: deny by default. Admin may read; nobody can write directly; students/public use the functions below.
-- ---------------------------------------------------------------------------------------------------------
alter table public.certificates                  enable row level security;
alter table public.certificate_audit_logs        enable row level security;
alter table public.certificate_verification_log  enable row level security;
create policy certificates_admin_select on public.certificates                 for select to authenticated using ((select public.is_admin()));
create policy cert_audit_admin_select   on public.certificate_audit_logs       for select to authenticated using ((select public.is_admin()));
create policy cert_verif_admin_select   on public.certificate_verification_log for select to authenticated using ((select public.is_admin()));
revoke all on public.certificates, public.certificate_audit_logs, public.certificate_verification_log from public, anon, authenticated;
grant select on public.certificates, public.certificate_audit_logs, public.certificate_verification_log to authenticated;   -- RLS: admins only

-- ---------------------------------------------------------------------------------------------------------
-- 4. Private helpers
-- ---------------------------------------------------------------------------------------------------------
-- 'ok' or the reason why this student cannot get a certificate for this exam.
create function private.certificate_check(p_exam uuid, p_student uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare e public.exams; r public.exam_results; p public.profiles;
begin
  select * into e from public.exams where id = p_exam;
  if not found then return 'exam_not_found'; end if;
  if not e.certificate_enabled then return 'certificates_disabled'; end if;
  if not private.exam_released(e) then return 'results_not_released'; end if;
  select * into r from public.exam_results where exam_id = p_exam and student_id = p_student;
  if not found or r.attempt_id is null then return 'not_completed'; end if;
  if not r.passed then return 'not_passed'; end if;
  if r.percentage < coalesce(e.certificate_min_percentage, e.pass_mark) then return 'below_minimum'; end if;
  select * into p from public.profiles where id = p_student;
  if not found or p.account_status <> 'active' then return 'student_inactive'; end if;
  return 'ok';
end $$;

create function private.new_certificate_no() returns text
language plpgsql volatile set search_path = '' as $$
declare v text;
begin
  loop
    v := 'NPA-' || to_char(now(), 'YYYY') || '-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));
    exit when not exists (select 1 from public.certificates where certificate_no = v);
  end loop;
  return v;
end $$;

create function private.cert_audit(p_action text, p_cert uuid, p_exam uuid, p_student uuid, p_detail jsonb) returns void
language sql set search_path = '' as $$
  insert into public.certificate_audit_logs (admin_id, action, certificate_id, exam_id, student_id, detail)
  values ((select auth.uid()), p_action, p_cert, p_exam, p_student, coalesce(p_detail, '{}'::jsonb));
$$;

-- Insert one certificate from the CURRENT released result (caller already ran certificate_check).
create function private.issue_certificate_row(p_exam uuid, p_student uuid, p_version int, p_from uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare e public.exams; r public.exam_results; p public.profiles; v_id uuid; v_prog text; v_dept text;
begin
  select * into e from public.exams where id = p_exam;
  select * into r from public.exam_results where exam_id = p_exam and student_id = p_student;
  select * into p from public.profiles where id = p_student;
  select name into v_prog from public.programmes where id = coalesce(p.programme_id, e.programme_id);
  select name into v_dept from public.departments where id = p.department_id;
  insert into public.certificates (certificate_no, verification_token, exam_id, student_id, version, student_name, exam_title, programme_name, department_name,
                                   exam_date, score, total_marks, percentage, issued_by, reissued_from)
  values (private.new_certificate_no(), replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), p_exam, p_student, p_version, p.full_name, e.title, v_prog, v_dept,
          e.start_at, r.score, e.total_marks, r.percentage, (select auth.uid()), p_from)
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 5. Admin functions
-- ---------------------------------------------------------------------------------------------------------
create function public.admin_set_exam_certificate(p_exam uuid, p_enabled boolean, p_min_percentage int default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if p_enabled is null then raise exception 'invalid_input' using errcode = '22023'; end if;
  if p_min_percentage is not null and (p_min_percentage < 1 or p_min_percentage > 100) then raise exception 'invalid_input' using errcode = '22023'; end if;
  update public.exams set certificate_enabled = p_enabled, certificate_min_percentage = p_min_percentage where id = p_exam;
  if not found then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  perform private.cert_audit('certificate_settings', null, p_exam, null, jsonb_build_object('enabled', p_enabled, 'min_percentage', p_min_percentage));
end $$;

-- Issue certificates for one exam: every eligible student who has no certificate yet (bulk), or one named student.
create function public.admin_issue_certificates(p_exam uuid, p_student uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare s uuid; v_reason text; v_id uuid; n_issued int := 0; n_skipped int := 0; v_last uuid;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.exams where id = p_exam) then raise exception 'exam_not_found' using errcode = 'P0002'; end if;
  perform pg_advisory_xact_lock(hashtext('cert-issue-' || p_exam::text));
  for s in select r.student_id from public.exam_results r where r.exam_id = p_exam and (p_student is null or r.student_id = p_student) loop
    v_reason := private.certificate_check(p_exam, s);
    if v_reason <> 'ok' then
      if p_student is not null then raise exception '%', v_reason using errcode = '55000'; end if;
      n_skipped := n_skipped + 1; continue;
    end if;
    if exists (select 1 from public.certificates where exam_id = p_exam and student_id = s) then
      if p_student is not null then raise exception 'already_issued_use_reissue' using errcode = '23505'; end if;
      n_skipped := n_skipped + 1; continue;
    end if;
    v_id := private.issue_certificate_row(p_exam, s, 1, null);
    perform private.cert_audit('issued', v_id, p_exam, s, '{}'::jsonb);
    n_issued := n_issued + 1; v_last := v_id;
  end loop;
  if p_student is not null and v_last is null then raise exception 'not_completed' using errcode = '55000'; end if;
  return jsonb_build_object('issued', n_issued, 'skipped', n_skipped, 'certificate_id', v_last);
end $$;

create function public.admin_revoke_certificate(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.certificates;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'reason_required' using errcode = '22023'; end if;
  select * into c from public.certificates where id = p_id for update;
  if not found then raise exception 'certificate_not_found' using errcode = 'P0002'; end if;
  if c.status = 'revoked' then raise exception 'already_revoked' using errcode = '55000'; end if;
  update public.certificates set status = 'revoked', revoked_at = now(), revoked_by = (select auth.uid()), revoke_reason = btrim(p_reason) where id = p_id;
  perform private.cert_audit('revoked', p_id, c.exam_id, c.student_id, jsonb_build_object('reason', btrim(p_reason), 'certificate_no', c.certificate_no));
end $$;

-- Authorized reissue: a NEW certificate number and token; any still-valid older one is revoked. Eligibility is re-checked against the current (possibly corrected) result.
create function public.admin_reissue_certificate(p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.certificates; v_reason text; v_new uuid; v_ver int;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'reason_required' using errcode = '22023'; end if;
  select * into c from public.certificates where id = p_id for update;
  if not found then raise exception 'certificate_not_found' using errcode = 'P0002'; end if;
  perform pg_advisory_xact_lock(hashtext('cert-issue-' || c.exam_id::text));
  v_reason := private.certificate_check(c.exam_id, c.student_id);
  if v_reason <> 'ok' then raise exception '%', v_reason using errcode = '55000'; end if;
  if c.status = 'valid' then
    update public.certificates set status = 'revoked', revoked_at = now(), revoked_by = (select auth.uid()), revoke_reason = 'Reissued: ' || btrim(p_reason) where id = c.id;
    perform private.cert_audit('revoked', c.id, c.exam_id, c.student_id, jsonb_build_object('reason', 'Reissued: ' || btrim(p_reason), 'certificate_no', c.certificate_no));
  end if;
  select max(version) + 1 into v_ver from public.certificates where exam_id = c.exam_id and student_id = c.student_id;
  v_new := private.issue_certificate_row(c.exam_id, c.student_id, v_ver, c.id);
  perform private.cert_audit('reissued', v_new, c.exam_id, c.student_id, jsonb_build_object('reason', btrim(p_reason), 'replaces', c.id, 'version', v_ver));
  return jsonb_build_object('certificate_id', v_new, 'version', v_ver);
end $$;

-- Admin list (filters optional). still_eligible tells the admin when a later result correction means the certificate no longer matches the result.
create function public.admin_certificates(p_exam uuid default null, p_status text default null, p_search text default null, p_limit int default 200, p_offset int default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_lim int := least(greatest(coalesce(p_limit, 200), 1), 500); v_q text := nullif(btrim(coalesce(p_search, '')), '');
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(x order by (x->>'issued_at') desc) from (
    select jsonb_build_object('id', c.id, 'certificate_no', c.certificate_no, 'version', c.version, 'status', c.status, 'student_id', c.student_id, 'student_name', c.student_name,
        'email', pr.email, 'exam_id', c.exam_id, 'exam_title', c.exam_title, 'programme_name', c.programme_name, 'department_name', c.department_name,
        'percentage', c.percentage, 'issued_at', c.issued_at, 'issued_by', coalesce(ia.full_name, ia.email), 'revoked_at', c.revoked_at, 'revoked_by', coalesce(ra.full_name, ra.email),
        'revoke_reason', c.revoke_reason, 'reissued_from', c.reissued_from,
        'still_eligible', case when c.status = 'valid' then private.certificate_check(c.exam_id, c.student_id) = 'ok' end,
        'verification_checks', (select count(*) from public.certificate_verification_log l where l.certificate_id = c.id)) as x
    from public.certificates c
    left join public.profiles pr on pr.id = c.student_id
    left join public.admins ia on ia.id = c.issued_by
    left join public.admins ra on ra.id = c.revoked_by
    where (p_exam is null or c.exam_id = p_exam) and (p_status is null or c.status = p_status)
      and (v_q is null or c.student_name ilike '%' || v_q || '%' or c.certificate_no ilike '%' || v_q || '%' or pr.email ilike '%' || v_q || '%')
    order by c.issued_at desc limit v_lim offset greatest(coalesce(p_offset, 0), 0)) y), '[]'::jsonb);
end $$;

-- Admin: one certificate in full (for preview / print / PDF)
create function public.admin_get_certificate(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c public.certificates;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into c from public.certificates where id = p_id;
  if not found then raise exception 'certificate_not_found' using errcode = 'P0002'; end if;
  return jsonb_build_object('id', c.id, 'certificate_no', c.certificate_no, 'verification_token', c.verification_token, 'status', c.status, 'student_name', c.student_name,
    'exam_title', c.exam_title, 'programme_name', c.programme_name, 'department_name', c.department_name, 'exam_date', c.exam_date, 'score', c.score, 'total_marks', c.total_marks,
    'percentage', c.percentage, 'result_label', c.result_label, 'issued_at', c.issued_at, 'revoked_at', c.revoked_at);
end $$;

-- Admin: how many released, passed students still have no certificate (per exam) - drives the "Issue certificates" button
create function public.admin_certificate_overview() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('exam_id', e.id, 'title', e.title, 'exam_date', e.start_at, 'status', e.status, 'released', private.exam_released(e),
      'pass_mark', e.pass_mark, 'certificate_enabled', e.certificate_enabled, 'certificate_min_percentage', e.certificate_min_percentage,
      'completed', (select count(*) from public.exam_results r where r.exam_id = e.id),
      'eligible', (select count(*) from public.exam_results r where r.exam_id = e.id and private.certificate_check(e.id, r.student_id) = 'ok'),
      'issued_valid', (select count(*) from public.certificates c where c.exam_id = e.id and c.status = 'valid'),
      'revoked', (select count(*) from public.certificates c where c.exam_id = e.id and c.status = 'revoked'),
      'awaiting', (select count(*) from public.exam_results r where r.exam_id = e.id and private.certificate_check(e.id, r.student_id) = 'ok'
                    and not exists (select 1 from public.certificates c where c.exam_id = e.id and c.student_id = r.student_id))
    ) order by e.start_at desc) from public.exams e where e.status = 'published'), '[]'::jsonb);
end $$;

create function public.admin_certificate_audit(p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'action', l.action, 'at', l.created_at, 'admin', coalesce(a.full_name, a.email),
      'certificate_no', c.certificate_no, 'exam_title', e.title, 'student_name', coalesce(c.student_name, p.full_name), 'detail', l.detail) order by l.created_at desc, l.id desc)
    from (select * from public.certificate_audit_logs order by created_at desc, id desc limit least(greatest(coalesce(p_limit, 200), 1), 500)) l
    left join public.admins a on a.id = l.admin_id
    left join public.certificates c on c.id = l.certificate_id
    left join public.exams e on e.id = l.exam_id
    left join public.profiles p on p.id = l.student_id), '[]'::jsonb);
end $$;

create function public.admin_verification_records(p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return jsonb_build_object(
    'totals', jsonb_build_object('checks', (select count(*) from public.certificate_verification_log), 'valid', (select count(*) from public.certificate_verification_log where outcome = 'valid'),
                                 'revoked', (select count(*) from public.certificate_verification_log where outcome = 'revoked')),
    'recent', coalesce((select jsonb_agg(jsonb_build_object('at', l.checked_at, 'outcome', l.outcome, 'certificate_no', c.certificate_no, 'student_name', c.student_name, 'exam_title', c.exam_title) order by l.checked_at desc)
      from (select * from public.certificate_verification_log order by checked_at desc limit least(greatest(coalesce(p_limit, 200), 1), 500)) l
      join public.certificates c on c.id = l.certificate_id), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 6. Student functions (own certificates only)
-- ---------------------------------------------------------------------------------------------------------
create function public.my_certificates() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'certificate_no', c.certificate_no, 'exam_title', c.exam_title, 'programme_name', c.programme_name,
      'percentage', c.percentage, 'issued_at', c.issued_at, 'status', c.status, 'version', c.version) order by c.issued_at desc)
    from public.certificates c where c.student_id = v_uid), '[]'::jsonb);
end $$;

create function public.get_my_certificate(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); c public.certificates;
begin
  if v_uid is null or not public.is_active_student() then raise exception 'not_authorized' using errcode = '42501'; end if;
  select * into c from public.certificates where id = p_id and student_id = v_uid;
  if not found then raise exception 'certificate_not_found' using errcode = 'P0002'; end if;
  return jsonb_build_object('id', c.id, 'certificate_no', c.certificate_no, 'status', c.status, 'student_name', c.student_name, 'exam_title', c.exam_title,
    'programme_name', c.programme_name, 'department_name', c.department_name, 'exam_date', c.exam_date, 'score', c.score, 'total_marks', c.total_marks,
    'percentage', c.percentage, 'result_label', c.result_label, 'issued_at', c.issued_at, 'revoked_at', c.revoked_at,
    'verification_token', case when c.status = 'valid' then c.verification_token end);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 7. PUBLIC verification (anon + authenticated). Read-only; status comes from the database, never from the QR content.
--    Unknown / malformed tokens give the same generic 'invalid' answer. No email, phone, score or student id is returned.
-- ---------------------------------------------------------------------------------------------------------
create function public.verify_certificate(p_token text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare c public.certificates; v_tok text := lower(btrim(coalesce(p_token, '')));
begin
  if v_tok !~ '^[0-9a-f]{64}$' then return jsonb_build_object('status', 'invalid'); end if;
  select * into c from public.certificates where verification_token = v_tok;
  if not found then return jsonb_build_object('status', 'invalid'); end if;
  if not exists (select 1 from public.certificate_verification_log where certificate_id = c.id and checked_at > now() - interval '1 minute') then
    insert into public.certificate_verification_log (certificate_id, outcome) values (c.id, c.status);
  end if;
  if c.status <> 'valid' then
    return jsonb_build_object('status', 'revoked', 'certificate_no', c.certificate_no);
  end if;
  return jsonb_build_object('status', 'valid', 'certificate_no', c.certificate_no, 'student_name', c.student_name, 'exam_title', c.exam_title,
    'programme_name', c.programme_name, 'issued_at', c.issued_at);
end $$;

-- ---------------------------------------------------------------------------------------------------------
-- 8. Grants
-- ---------------------------------------------------------------------------------------------------------
revoke all on function private.certificate_check(uuid, uuid), private.new_certificate_no(), private.cert_audit(text, uuid, uuid, uuid, jsonb),
  private.issue_certificate_row(uuid, uuid, int, uuid) from public, anon, authenticated;
do $$
declare f text;
begin
  foreach f in array array['admin_set_exam_certificate(uuid,boolean,int)', 'admin_issue_certificates(uuid,uuid)', 'admin_revoke_certificate(uuid,text)', 'admin_reissue_certificate(uuid,text)',
    'admin_certificates(uuid,text,text,int,int)', 'admin_get_certificate(uuid)', 'admin_certificate_overview()', 'admin_certificate_audit(int)', 'admin_verification_records(int)',
    'my_certificates()', 'get_my_certificate(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  revoke all on function public.verify_certificate(text) from public, anon, authenticated;
  grant execute on function public.verify_certificate(text) to anon, authenticated;   -- the ONLY public function of this migration (read-only)
end $$;
