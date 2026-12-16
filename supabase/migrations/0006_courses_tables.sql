-- NursePoint Academy - Phase 3 - migration 0006: courses and course enrollments (tables, constraints, triggers)
-- Run AFTER migrations 0001-0005. Do not edit those files; every Phase 3 change is in 0006-0008.
-- RLS, grants and functions are in 0007. Cover-image storage is in 0008.

-- ---------------------------------------------------------------------------------------------------------
-- courses. department_id is NULL only when applies_to_all is true ("all departments").
-- status: draft = not published (invisible to students), published, archived (hidden but kept).
-- ---------------------------------------------------------------------------------------------------------
create table public.courses (
  id                  uuid primary key default gen_random_uuid(),
  code                text not null,
  title               text not null,
  description         text not null default '',
  department_id       uuid references public.departments (id) on delete restrict,
  applies_to_all      boolean not null default false,
  level               text not null default 'all',
  duration_weeks      smallint,
  cover_image_path    text,
  learning_objectives text[] not null default '{}',
  status              text not null default 'draft',
  enrollment_enabled  boolean not null default true,
  requires_approval   boolean not null default false,
  published_at        timestamptz,
  created_by          uuid references auth.users (id) on delete set null,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  constraint courses_code_format     check (code ~ '^[A-Z0-9][A-Z0-9 ._-]{1,19}$'),
  constraint courses_title_len       check (char_length(title) between 3 and 150),
  constraint courses_description_len check (char_length(description) <= 5000),
  constraint courses_dept_scope      check ((applies_to_all and department_id is null)
                                         or (not applies_to_all and department_id is not null)),
  constraint courses_level_allowed   check (level in ('all', 'year-1', 'year-2', 'year-3', 'year-4', 'other')),
  constraint courses_duration_range  check (duration_weeks is null or duration_weeks between 1 and 260),
  constraint courses_status_allowed  check (status in ('draft', 'published', 'archived')),
  constraint courses_objectives_max  check (cardinality(learning_objectives) <= 20),
  constraint courses_cover_path      check (cover_image_path is null
                                         or (char_length(cover_image_path) <= 120
                                             and cover_image_path ~ '^[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*\.(jpg|jpeg|png|webp)$'))
);
-- duplicate course codes are not allowed (archived courses keep reserving their code)
create unique index courses_code_key        on public.courses (upper(code));
create index        courses_department_idx  on public.courses (department_id);
create index        courses_status_dept_idx on public.courses (status, department_id);
create index        courses_created_at_idx  on public.courses (created_at desc);

-- Normalises text, cleans the objectives list, stamps dates and the creator. Cannot be bypassed by the client.
create function private.courses_before_write() returns trigger
language plpgsql set search_path = '' as $$
declare
  v_items text[] := '{}';
  v_item  text;
begin
  new.code        := upper(btrim(new.code));
  new.title       := btrim(new.title);
  new.description := btrim(coalesce(new.description, ''));
  foreach v_item in array coalesce(new.learning_objectives, '{}') loop
    v_item := btrim(v_item);
    if v_item <> '' then
      if char_length(v_item) > 300 then
        raise exception 'objective_too_long' using errcode = '23514';
      end if;
      v_items := v_items || v_item;
    end if;
  end loop;
  new.learning_objectives := v_items;
  if tg_op = 'INSERT' then
    new.created_by := auth.uid();
    new.created_at := now();
  end if;
  new.updated_at := now();
  if new.status = 'published' and new.published_at is null then
    new.published_at := now();
  end if;
  return new;
end $$;
create trigger courses_before_write before insert or update on public.courses
  for each row execute function private.courses_before_write();

-- ---------------------------------------------------------------------------------------------------------
-- course_enrollments: one row per student per course (unique), status pending/active/completed/cancelled.
-- A course that has enrollments cannot be deleted (restrict) - archive it instead.
-- ---------------------------------------------------------------------------------------------------------
create table public.course_enrollments (
  id                uuid primary key default gen_random_uuid(),
  course_id         uuid not null references public.courses (id) on delete restrict,
  student_id        uuid not null references public.profiles (id) on delete cascade,
  status            text not null default 'pending',
  enrolled_at       timestamptz not null default now(),
  status_changed_at timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint course_enrollments_status_allowed check (status in ('pending', 'active', 'completed', 'cancelled')),
  constraint course_enrollments_unique_student_course unique (course_id, student_id)
);
create index course_enrollments_student_idx on public.course_enrollments (student_id);
create index course_enrollments_course_idx  on public.course_enrollments (course_id);
create index course_enrollments_status_idx  on public.course_enrollments (status);

create function private.enrollment_before_update() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.course_id <> old.course_id or new.student_id <> old.student_id then
    raise exception 'enrollment_target_immutable' using errcode = '42501';
  end if;
  if new.status is distinct from old.status then
    new.status_changed_at := now();
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger course_enrollments_before_update before update on public.course_enrollments
  for each row execute function private.enrollment_before_update();
