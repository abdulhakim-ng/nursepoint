-- Rollback of 0016_exams.sql (run 0017 rollback FIRST). Destroys all exam data. Restores exact Stage 1 function definitions.
begin;
drop function if exists public.my_exams(), public.get_exam_attempt(uuid), public.start_exam(uuid), public.save_exam_answer(uuid,uuid,uuid,boolean), public.clear_exam_answer(uuid,uuid), public.submit_exam(uuid), public.exam_focus_lost(uuid), public.admin_save_exam(jsonb), public.admin_exam_question_pool(), public.admin_set_exam_status(uuid,text), public.admin_delete_exam(uuid), public.admin_grant_extra_attempt(uuid,text,int,text);
drop function if exists private.sweep_exam_attempts_for(uuid), private.exam_eligible_any(uuid,uuid), private.sweep_exam_attempts(), private.exam_finalize_if_expired(uuid), private.exam_grade(uuid,text), private.exam_after_grade(uuid), private.exam_eligible(uuid,uuid), private.exam_phase(public.exams,timestamptz), private.exam_audit(text,text,uuid,jsonb);
drop table if exists public.exam_audit_log, public.exam_attempt_questions, public.exam_attempts, public.exam_extra_attempts, public.exam_eligibility, public.exam_courses cascade;
drop table if exists public.exams cascade;
-- Stage 1 functions back to exactly their 0015 definitions (before the column is dropped)
create or replace function private.eligible_questions(p_course uuid, p_difficulty text, p_topic text) returns setof uuid
language sql stable security definer set search_path = '' as $$
  select q.id
  from public.questions q join public.profiles p on p.id = (select auth.uid()) and p.account_status = 'active'
  where q.status = 'published' and q.course_id = p_course
    and (q.department_id is null or q.department_id = p.department_id)
    and (q.programme_id is null or q.programme_id = p.programme_id)
    and (q.academic_level_id is null or q.academic_level_id = p.level_id)
    and (q.semester_id is null or q.semester_id = p.semester_id)
    and (p_difficulty is null or q.difficulty = p_difficulty)
    and (p_topic is null or lower(q.topic) = lower(p_topic))
    and (select count(*) from public.question_options o where o.question_id = q.id) >= 2;
$$;

create or replace function public.admin_save_question(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid := nullif(p->>'id', '')::uuid; v_type text := coalesce(p->>'question_type', 'mcq'); v_status text := coalesce(p->>'status', 'draft');
        v_course uuid := nullif(p->>'course_id', '')::uuid; v_dept uuid := nullif(p->>'department_id', '')::uuid; c public.courses;
        o jsonb; v_opts jsonb := coalesce(p->'options', '[]'::jsonb); v_n int; v_ok int; i int := 0; v_keep uuid[] := '{}'; v_oid uuid;
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if v_type not in ('mcq', 'true_false') then raise exception 'invalid_type' using errcode = '22023'; end if;
  if v_status not in ('draft', 'published', 'archived') then raise exception 'invalid_status' using errcode = '22023'; end if;
  if jsonb_typeof(v_opts) <> 'array' then raise exception 'invalid_options' using errcode = '22023'; end if;
  if v_type = 'true_false' then
    select count(*) filter (where (x->>'is_correct')::boolean) into v_ok from jsonb_array_elements(v_opts) x;
    if jsonb_array_length(v_opts) <> 2 then raise exception 'true_false_needs_two_options' using errcode = '22023'; end if;
  end if;
  v_n := jsonb_array_length(v_opts);
  select count(*) filter (where coalesce((x->>'is_correct')::boolean, false)) into v_ok from jsonb_array_elements(v_opts) x;
  if v_n < 2 or v_n > 6 then raise exception 'options_2_to_6' using errcode = '22023'; end if;
  if v_ok <> 1 then raise exception 'exactly_one_correct' using errcode = '22023'; end if;
  if exists (select 1 from jsonb_array_elements(v_opts) x where char_length(btrim(coalesce(x->>'label', ''))) = 0) then raise exception 'empty_option' using errcode = '22023'; end if;
  if v_course is not null then
    select * into c from public.courses where id = v_course;
    if not found then raise exception 'course_not_found' using errcode = 'P0002'; end if;
    if v_dept is null and not c.applies_to_all then v_dept := c.department_id; end if;
  end if;
  if v_status = 'published' and v_course is null then raise exception 'publish_needs_course' using errcode = '23514'; end if;

  if v_id is null then
    insert into public.questions (question_type, question_text, explanation, difficulty, topic, course_id, department_id, programme_id, academic_level_id, semester_id, status, created_by)
    values (v_type, btrim(coalesce(p->>'question_text', '')), coalesce(p->>'explanation', ''), coalesce(p->>'difficulty', 'medium'), btrim(coalesce(p->>'topic', '')), v_course, v_dept,
            nullif(p->>'programme_id', '')::uuid, nullif(p->>'academic_level_id', '')::uuid, nullif(p->>'semester_id', '')::uuid, 'draft', (select auth.uid()))
    returning id into v_id;
  else
    update public.questions set question_type = v_type, question_text = btrim(coalesce(p->>'question_text', '')), explanation = coalesce(p->>'explanation', ''),
           difficulty = coalesce(p->>'difficulty', 'medium'), topic = btrim(coalesce(p->>'topic', '')), course_id = v_course, department_id = v_dept,
           programme_id = nullif(p->>'programme_id', '')::uuid, academic_level_id = nullif(p->>'academic_level_id', '')::uuid, semester_id = nullif(p->>'semester_id', '')::uuid,
           status = 'draft'
     where id = v_id;
    if not found then raise exception 'question_not_found' using errcode = 'P0002'; end if;
  end if;
  -- options: update by id (keeps ids stable for old attempts), insert new, delete removed
  for o in select * from jsonb_array_elements(v_opts) loop
    i := i + 1;
    v_oid := nullif(o->>'id', '')::uuid;
    if v_oid is not null and exists (select 1 from public.question_options where id = v_oid and question_id = v_id) then
      update public.question_options set label = btrim(o->>'label'), is_correct = coalesce((o->>'is_correct')::boolean, false), position = i where id = v_oid;
    else
      insert into public.question_options (question_id, label, is_correct, position) values (v_id, btrim(o->>'label'), coalesce((o->>'is_correct')::boolean, false), i) returning id into v_oid;
    end if;
    v_keep := v_keep || v_oid;
  end loop;
  delete from public.question_options where question_id = v_id and id <> all (v_keep);
  update public.questions set status = v_status where id = v_id;
  perform private.cbt_audit(case when nullif(p->>'id', '') is null then 'question_created' else 'question_updated' end, 'question', v_id, jsonb_build_object('status', v_status, 'course_id', v_course));
  return v_id;
end $$;

create or replace function public.admin_delete_question(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_authorized' using errcode = '42501'; end if;
  if exists (select 1 from public.practice_attempt_questions where question_id = p_id) then raise exception 'question_in_use' using errcode = '23503'; end if;
  delete from public.questions where id = p_id;
  if not found then raise exception 'question_not_found' using errcode = 'P0002'; end if;
  perform private.cbt_audit('question_deleted', 'question', p_id, '{}'::jsonb);
end $$;
alter table public.questions drop constraint if exists q_usage;
alter table public.questions drop column if exists usage;
commit;
