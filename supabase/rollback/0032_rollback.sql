-- Rollback of 0032 (Academic Discussion, Stage 1). WARNING: deletes every discussion and reply. Export them first if the module has been used.
drop function if exists public.discussion_reply_delete(uuid), public.discussion_reply(uuid, text), public.discussion_delete(uuid), public.discussion_update(uuid, text, text), public.discussion_create(uuid, text, text),
  public.discussion_my_replies(int, timestamptz, uuid), public.discussion_get(uuid, int), public.discussion_feed(uuid, text, text, int, timestamptz, uuid), public.discussion_categories_list();
drop function if exists private.discussion_card(public.discussions, uuid);   -- depends on the table's row type: must go before the tables
drop table if exists public.discussion_replies, public.discussions, public.discussion_categories;
drop function if exists private.discussion_initials(text), private.discussion_name(text), private.discussion_actor(), private.discussion_author_guard();
