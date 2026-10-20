# The Uncovery Devotional — App Specification (one-app redesign)

## Goal
A mobile-first daily devotional for The Uncovery Devotional by George A. Wood and Brit Eaton,
built for people in recovery, their families, and anyone rebuilding faith. One app, two palettes
(morning light, night dark), the book at the center, small groups as a core feature, and a
recovery layer (support, evening check-in, grace days, milestones, accountability partners).
Free, no subscription; the support tools are never paywalled.

---

## Tech Stack
- Next.js 14 (App Router, all pages `'use client'`)
- TypeScript, Tailwind CSS (CSS-variable tokens, see `docs/UI_STYLE.md`)
- Supabase (Auth + PostgreSQL + Realtime + Storage)
- Framer Motion (card entrances, welcome page)
- Vercel (hosting; hourly cron for reminders and the daily question)
- Web Push for the PWA; APNs through the Capacitor shell later

## Distribution
- Web / PWA: uncoverydevotional.com
- iOS: App Store via a Capacitor wrapper (separate project). `window.Capacitor` hides web-only UI.

---

## Routes

### Public / auth (hero photo background)
- `/` — resolves the session, then `/today` or `/login`
- `/login`, `/signup` — email/password, Continue with Apple, Continue with Google
- `/forgot-password`, `/reset-password`, `/auth/callback`
- `/welcome` — George's letter, first login only → `/onboarding`
- `/privacy`, `/terms` (section 2 carries the zero-tolerance clause), `/delete-account`

### Today tab
- `/today` — Home. Date eyebrow + greeting by time of day; Today hero card (month theme photo, title, verse, read time, "Read today's devotion"); streak and days-clean tiles; "Having a hard moment?" strip; group activity row (who read today, last message, unread); From George with New badge. After 7 PM the evening check-in card leads and the reading becomes the "Read this morning" paper card. Streak milestone overlay; clean-time milestone redirects to `/milestone/[days]`.
- `/today/read` — today's reading (counts toward the streak)
- `/devotion/[month]/[day]` — any day's reading (same `DevotionReader`)
- `/reflect/[month]/[day]` — after reading: completion banner, prayer, today's question, journal textarea, share with group, next steps, one-time reminder ask
- `/dashboard` — redirects to `/today`

### Journey tab
- `/journey` — clean-time card (badges, next milestone, optional money saved), streak card with grace days and week dots, days read this year / perfect weeks / check-ins in a row, through-the-book bar, badges grid
- `/browse` — calendar with read / saved / journaled dots
- `/milestone/[days]` — clean-time milestone: share card (PNG), peer quote, Tell my group, Keep going

### Groups tab
- `/groups` — today's question banner, group cards ("N of M read today's devotion"), Open Community, "+" (create / join)
- `/groups/[id]` — full-screen chat: sticky header, pinned daily question (system message), paginated messages, reactions, long-press sheet (emoji · Reply · Copy · Edit/Delete or Report/Block), auto-growing composer, safety card for the author
- `/groups/[id]/members` — members, invite code (private groups), Block/Unblock, Remove/Ban for moderators, leave/delete
- `/groups/new`, `/groups/join`

### Journal tab
- `/journal` — entries seeded with today's question, highlights, edit/delete, links to check-ins and bookmarks; PIN lock when enabled
- `/checkin` — evening check-in: stayed clean (Yes / I slipped), 5-point mood, gratitude, optional note; safety card on worrying words; a slip offers (never forces) a clean-date reset
- `/checkin/history` — 30-day mood grid and past check-ins
- `/bookmarks`

### More tab
- `/settings` — profile header, Appearance (Follow the clock / Light / Dark, text size), Reminders (morning time, evening time, missed-day nudge, push toggle), Accountability partners, Privacy and account (PIN/Face ID lock, Blocked people, Delete my account), From George / the book / bookmarks / search / privacy / terms / admin / contact / sign out, Install (web only)
- `/profile` — edit photo, name, bio, intent, clean date, daily spend, password
- `/settings/blocked`, `/updates`, `/updates/[id]`, `/book`, `/search`, `/support`

### Support (any time)
- `/support` — "You're still here. That counts." Breathe for 60 seconds (animated, vibration), Read a verse (from `support_verses`), Tell my accountability partners (push), 20-minute timer with a check-in at the end, crisis block (988, SAMHSA, disclaimer)

### Admin
- `/admin`, `/admin/devotions`, `/admin/updates`, `/admin/users`, `/admin/reports`, `/admin/analytics`

### API
- `POST/DELETE /api/subscribe` — Web Push subscription
- `GET /api/send-daily-reminder` — hourly cron: reminders at the subscriber's hour, and `post_daily_question()` at 6 AM ET
- `POST /api/notify-partners` — fixed-text push to the caller's accountability partners

---

## Key behaviors

**Two clocks.** The book runs on Eastern Time (`getTodayET()`): which devotion is today and reading streaks. The person runs on their local day (`lib/dates.ts`): clean time, journal dates, check-ins.

**Theme.** `profiles.theme_mode` ∈ clock / light / dark, mirrored in localStorage for first paint. Clock = light 5:00–18:59 local, dark otherwise; the phone's dark preference wins in clock mode. Re-evaluated each minute and on visibility change.

**Reading and streaks.** Scroll to the end marks the day read (`devotion_reads`). Streak = consecutive ET days read or covered by a grace day, ending today or yesterday. Grace days: earn one per 7 consecutive read days, bank at most 2 (`profiles.streak_freezes`); when yesterday was missed and one is banked it is spent on yesterday (`profiles.grace_days_used`) and the Journey shows a "G" day. Copy says "grace day used", never "streak lost". Personal best and perfect weeks are computed from reads.

**Milestones.** Streak milestones (1, 7, 14, 30, 60, 90, 180, 365) show an overlay once per streak run (`user_flags.shown_streak_milestones`). Clean-time milestones (1, 7, 30, 60, 90 days, 6–11 months, yearly) open `/milestone/[days]` once (`user_flags.shown_clean_milestones`), only on the exact day.

**Safety.** `lib/safetyPhrases.ts` matches self-harm and harm-to-others phrases on every journal textarea, the check-in note and the chat composer. On a match the One-CheckIn-Safety card renders inline (988, Text HOME to 741741, Tell partners, 911). Nothing is sent unless tapped; saving and sending are never blocked. In chat the card shows to the author only.

**Groups.** Membership via invite code or the open community (rules acceptance). The daily question is a system message (`is_system`) posted once per group per ET day. Blocking hides the blocked person's messages everywhere (client + restrictive RLS). A `BEFORE INSERT` trigger rejects messages containing `blocked_terms`; the app shows a gentle inline notice. Reports go to admins; reviewed within 24 hours.

**Notifications.** Asked for once after the first completed reading, never on launch. Morning reminder at `profiles.reminder_hour` (local). The evening time and missed-day nudge are stored for the next cron iteration.

**Accountability partners.** Up to 3, picked from group members (`profile_partners`). "Tell my partners" inserts `partner_alerts` rows and pushes a fixed message; the person's own words never leave the device.

**Server-side state.** Shown milestones, read update ids and the notification ask live in `user_flags`, so nothing replays on a new device.

**Auth transitions** use `window.location.href` after login, signup, welcome, onboarding and sign-out.

---

## Custom browser events
| Event | Meaning |
|---|---|
| `uncovery:group-read` | a group was opened; clears its unread badge |
| `uncovery:groups-changed` | memberships changed; re-fetch unread |
| `uncovery:profile-changed` | profile fields changed; `SessionProvider` reloads the profile |

---

## Future (not in this branch)
- Native widgets (C-Widgets board), APNs push and Face ID through the Capacitor shell
- Missed-day nudge and evening check-in reminders in the cron route
- Admin pages for `support_verses`, `milestone_quotes`, `blocked_terms`
- Video section (see `docs/ENGAGEMENT_ROADMAP.md`)
