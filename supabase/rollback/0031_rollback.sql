-- Rollback of 0031 (Event Center redesign: stage, reactions, speaking, notifications). Removes only what 0031 added.
drop function if exists public.admin_event_command_summary(), public.my_event_attendance(), public.my_event_registrations(), public.speaking_submit(uuid, text), public.speaking_finish(uuid),
  public.speaking_start(uuid), public.my_speaking_invitations(), public.admin_speaking_control(uuid, text, int), public.admin_speaking_invite_next(uuid), public.admin_speaking_invite(uuid),
  public.admin_speaking_plan(uuid, jsonb), public.admin_speaking_slots(uuid), public.event_react(uuid, text), public.admin_stage_set_state(uuid, text), public.admin_stage_previous(uuid),
  public.admin_stage_next(uuid), public.admin_stage_publish(uuid), public.admin_stage_preview(uuid), public.admin_stage_move_item(uuid, int), public.admin_stage_delete_item(uuid),
  public.admin_stage_add_item(uuid, jsonb), public.admin_stage_prepare_certificate(uuid, uuid, text, uuid, text), public.admin_stage_queue(uuid), public.admin_stage_state(uuid), public.event_stage_state(uuid), public.event_notifications_mark_read(bigint[]),
  public.my_event_notifications(int);
drop function if exists private.speaking_invite(uuid), private.stage_present(uuid), private.stage_access(uuid), private.stage_state(uuid, uuid, boolean), private.slot_json(public.event_speaking_slots, boolean),
  private.speaking_expire(uuid), private.stage_item_json(public.event_stage_items, uuid, boolean), private.stage_bump(uuid, text, uuid), private.event_notify_admins(uuid, text, text, text),
  private.event_notify(uuid, uuid, text, text, text, text, text);
drop table if exists public.event_speaker_messages, public.event_speaking_slots, public.event_reactions, public.event_stage, public.event_stage_items, public.event_notifications;
