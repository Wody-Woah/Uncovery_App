# Supabase migrations

These files were written on the `one-app-redesign` branch and have **not** been run against the
live project. Run them in order in the Supabase SQL editor (or with `supabase db push` if the
CLI is linked). Every statement is idempotent (`if not exists` / `or replace`), so re-running
a file is safe.

| Order | File | What it adds |
|---|---|---|
| 1 | `0001_phase1_theme_profiles_flags.sql` | `profiles`: theme_mode, intent, daily_spend, streak_freezes, grace_days_used, grace_awarded_on, reminder_hour, evening_checkin_hour, missed_day_nudge, timezone. `devotions.reflection_question`. `user_flags`: has_seen_onboarding, shown_streak_milestones, shown_clean_milestones, read_update_ids, notif_prompt_seen. New table `profile_partners`. RPC `get_groups_read_today(uuid[])`. |
| 2 | `0002_phase2_groups_compliance.sql` | `blocked_users` + RLS and message hiding, `blocked_terms` + insert trigger on `group_messages`, system messages (`group_messages.is_system`), `delete_my_account()`, `post_daily_question()`. |
| 3 | `0003_phase3_recovery.sql` | `support_verses` (seeded), `partner_alerts`, `check_ins`, `milestone_quotes` (seeded). |
| 4 | `0004_partner_step_down.sql` | Policy letting a partner remove themselves from `profile_partners` (step down). |
| 5 | `0005_partner_contacts.sql` | `partner_contacts`: optional phone number readable only by the owner and the partners they chose. |
| 6 | `0006_bug_reports.sql` | `bug_reports`: "Report a bug" from the app; users file and see their own, admins read and resolve all. 10 per person per day. |
| 7 | `0007_security_hardening.sql` | Join groups only as member (no banned rejoin, creator-only admin), names without emails, `public_profiles` view, partner limits (3, shared group), alert and report rate limits, no client "system" messages, filtered edits, text limits, phone format, avatar delete policy, definer functions hardened. |
| 8 | `0008_private_profiles.sql` | Profiles readable only by their owner. **Run after** the website and app read other people from `public_profiles`. |
| 9 | `0009_read_today_distinct.sql` | Group "read today" counts each person once, and only for today's own devotion (not other days read from the calendar). Safe to run any time. |

After running them:

- Review the seed rows in `support_verses`, `milestone_quotes` and `blocked_terms`; they are starting points, not final copy.
- Fill `devotions.reflection_question` for each day when you have them (the app falls back to a generic question).
- `handle_new_user` is untouched; new columns all have defaults.
