-- TEST-ONLY: fixtures + migrations 0023-0029 for the browser tests (tests/pgbridge.py). Local PostgreSQL, NOT Supabase.
\i events_common.sql
\i ../migrations/0023_event_center_e1.sql
\i ../migrations/0024_event_center_e2_participants.sql
\i ../migrations/0025_event_center_e3_awards.sql
\i ../migrations/0026_event_center_e4_winners.sql
\i ../migrations/0027_event_center_e5_certificates.sql
\i ../migrations/0028_event_center_e6_chat.sql
\i ../migrations/0029_event_center_e7_feedback_history.sql
\i ../migrations/0030_event_certificate_signature_room.sql
\i ../migrations/0031_event_center_stage_speaking.sql
\i ../migrations/0032_academic_discussion_stage1.sql
\i ../migrations/0033_academic_discussion_complete.sql
select t.act_super();
