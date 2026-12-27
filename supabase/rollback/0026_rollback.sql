-- Rollback of 0026 (Event Center E4). Draft/published awards created from winner runs stay in event_awards (their candidate link is dropped).
drop function if exists public.admin_event_prepare_winner_awards(uuid, text, boolean, text);
drop function if exists public.admin_event_confirm_run(uuid);
drop function if exists public.admin_event_decide_candidate(uuid, text);
drop function if exists public.admin_event_winner_candidates(uuid);
drop function if exists public.admin_event_winner_runs(uuid);
drop function if exists public.admin_event_collect_winners(uuid, uuid, text, int, numeric, boolean);
drop function if exists public.admin_event_released_exams(uuid);
drop table if exists public.event_winner_candidates;
drop table if exists public.event_winner_runs;
