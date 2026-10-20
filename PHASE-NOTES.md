# One-app redesign — phase notes for Cody

Branch: `claude/one-app-redesign-789ec8`. Nothing has been pushed or deployed. Each phase below
passed `npm run build` and `next lint` before its commit.

---

## Phase 1 — Structure, theme, reading flow

### What changed

**Theme system**
- `lib/theme.ts`, `components/ThemeProvider.tsx`, `app/globals.css`, `tailwind.config.ts`.
- Every color is a CSS variable (RGB triplet) so `bg-steel/20`-style classes still work. Light and dark palettes are the exact values from the boards. `data-theme` on `<html>`; a tiny inline script in `app/layout.tsx` paints the right theme before React loads, from `localStorage`.
- Mode = `clock | light | dark`, stored in `profiles.theme_mode` and mirrored in `localStorage`. Clock mode: light 5:00–18:59 local, dark otherwise, and the phone's `prefers-color-scheme: dark` wins while in clock mode. Re-evaluated every minute, on visibility change and when the phone flips.
- Old Tailwind names still work (`canvas`, `charcoal`, `steel`, `muted`, `sunrise`) plus new `ground`, `paper`, `card`, `nav`, `ink`, `navy`, `gold`, `accent` (steel in light, gold in dark), `link`. `border-line` / `border-line-strong` utilities for the hairlines.
- Auth pages (`/login`, `/signup`, `/forgot-password`, `/reset-password`, `/welcome`) keep the hero photo and are forced to the light palette so their white cards stay readable.

**Shell and navigation**
- `components/AppChrome.tsx` decides per route: hero photo (auth), compact header + tab bar (app), or full screen (reading, chat, support, check-in, milestone, onboarding). See `lib/chrome.ts`.
- Header is now the Uncovery wordmark + avatar, 58px top padding on mobile; desktop nav kept.
- Five tabs: Today / Journey / Groups / Journal / More. The Today icon is a sun in light and a moon in dark, active color is the accent. The "More" sheet is gone; More = `/settings`.
- `components/SessionProvider.tsx` holds the user, profile, admin flag and unread counts in one place (one realtime channel per group instead of two), replacing the duplicated logic in Header and BottomNav.

**Home (`/today`)**
- The dashboard merged into `/today` per the One-Home boards: date eyebrow + greeting by time of day, Today hero card (month theme photo from Storage `themes/month-XX.jpg` with the navy gradient, falling back to the gradient alone), streak and days-clean tiles, "Having a hard moment?" strip, group activity row (members who read today, last message, unread badge), From George card with New badge.
- After 7 PM the evening check-in card leads and the hero becomes the paper "Read this morning" card.
- `/dashboard` redirects to `/today`. Drag-to-reorder and its three localStorage keys are gone; `@dnd-kit` was removed from `package.json`.
- Streak milestone celebration now reads/writes `user_flags.shown_streak_milestones` (server) instead of localStorage.

**Reading (`/today/read`, `/devotion/[month]/[day]`)**
- One `components/DevotionReader.tsx` for both: compact top bar (back, "Month D · Day N", Aa text size with 3 steps persisted in localStorage, bookmark), thin progress bar, eyebrow "Theme · Month", Lora title, verse blockquote with the sunrise/gold rule, body at 17.5px/1.8, prayer card, Listen (Web Speech API), "N min left · counts toward your streak".
- Select text → floating toolbar with Highlight / Note / Share image. Highlights save to `devotion_notes.selected_text` and render as `<mark>`. Share image renders a 1080×1920 canvas card (`lib/shareImage.ts`) and uses `navigator.share`, falling back to a download.
- Mark-as-read is still scroll-based. When read, the bottom bar shows "Reflect".

**After reading (`/reflect/[month]/[day]`)**
- Completion banner (Day N, personal best, tomorrow at 6 AM), prayer card, Today's question (`devotions.reflection_question`, generic fallback), journal textarea saved to `devotion_notes` with the question as the quoted text, Share with group (posts the question + reflection as a group message), next-step cards (Evening check-in, Talk it over with "N in {group} read today").
- The notification ask moved here: a one-time card after the first completed read, tracked in `user_flags.notif_prompt_seen`.

**Onboarding (`/onboarding`)**
- Four steps per A-Onboarding: intent (`profiles.intent`), name, clean date (skipped unless intent = recovery), reminder time (stored, not yet subscribed). Ends on `/today/read`.

**Journey (`/journey`)**
- Clean-time card with badge circles, next milestone, optional money saved (`profiles.daily_spend`), streak card with grace days and the Mon–Sun dots including the "G" day, three secondary metrics, through-the-book bar, 12 computed badges, Calendar link.
- `/browse` is now the calendar with read / saved / journaled dots.

**Settings (`/settings`) and Profile (`/profile`)**
- One-Settings: profile header → Edit profile, Appearance (Follow the clock / Light / Dark + text size), Reminders (morning time, evening check-in time, missed-day nudge toggle, push toggle), Accountability partners (max 3, picked from group members, `profile_partners`), Privacy and account (PIN lock placeholder for Face ID, Blocked people, Delete my account), links (From George, the book, bookmarks, search, privacy, terms, admin, contact, sign out), Install card hidden when `window.Capacitor` exists.
- `/profile` is the edit screen: photo, name, bio (auto-save on blur), what brings you here, clean date, daily spend, password.
- Sign-out uses a full reload.

**Two clocks and server-side state**
- `lib/dates.ts`: the book runs on ET (`getTodayET`), the person runs on their local day (clean time, journal dates, check-ins).
- Shown milestones and read update ids live in `user_flags` now. `/updates` list page added.

**Also**
- `app/page.tsx` resolves the session before routing (no login flash).
- Lora now loads 500/600/700 + italic; Inter is the body font.
- Safety matcher (`lib/safetyPhrases.ts`, `components/SafetyCard.tsx`, `components/SafetyAwareTextarea.tsx`) is already wired into every journal textarea; the check-in and group chat use it in phases 2 and 3.
- Grace-day logic (`lib/grace.ts`, `lib/streaks.ts`) is in place and runs on the home screen; phase 3 documents the rule.

### What you must do manually
1. Run `supabase/migrations/0001_phase1_theme_profiles_flags.sql` in the Supabase SQL editor (see `supabase/migrations/README.md`).
2. Fill `devotions.reflection_question` for each day when you have them. Until then the app shows one generic question.
3. Existing users: their localStorage milestone history does not migrate, so the streak milestone for their *current* streak day may show once more on first load. Clean-time milestones are only shown on the exact day they are hit, so nothing replays there.

### Not verified
- No test account exists, so none of the signed-in screens were checked in a browser. Verification was code-level plus `npm run build` and lint. Please create a test account (or share one) and I will walk every screen at 390px in both themes.
- `get_groups_read_today` and the new columns need the migration before the home screen's group row and grace days work; the UI degrades quietly without them.
- Web Speech voices vary by device; "Listen" uses the system default voice.

---

## Phase 2 — Groups and compliance

### What changed

**Group list (`/groups`, A-Groups board)**
- Left-aligned Lora heading, "+" button opening a sheet (Create a group / Join with a code), navy "Today's question" banner, group cards with last message + unread badge and a footer row of "N of M read today's devotion" avatars (or "Nobody has read yet today. Be the first."), Open Community card with member count and Join, safety line at the bottom. Community rules now include the zero-tolerance sentence.

**Full-screen chat (`/groups/[id]`, One-Chat board)**
- Sticky header: back, group name, "N of M read today · M members", stacked member avatars → members page.
- Today's question is pinned under the header and is also a real system message in the chat (`group_messages.is_system = true`, no author). `post_daily_question()` is called on first open of a group (idempotent, one per group per ET day) and by the hourly cron at 6 AM ET for every group.
- Messages fill the height; composer is an auto-growing textarea with a send button (Enter sends on desktop only). Cursor pagination on scroll-up, 50 per page. Reactions row under each bubble.
- Long-press (or right-click) opens the sheet from the board: quick emoji row with "more", then Reply / Copy / Edit / Delete (own) or Reply / Copy / Report message / Block <name> (others). Reply quotes the message above your text.
- The safety matcher runs on the composer and shows the safety card above it to the author only; sending is never blocked.
- The invite card moved from the chat body to `/groups/[id]/members` (private groups only). Members page also gets a Block / Unblock button per member.

**Compliance**
- `blocked_users` table + RLS. Blocked people's messages are hidden client-side and by a *restrictive* RLS policy on `group_messages`, so they are filtered for every query. `/settings/blocked` lists and unblocks.
- `blocked_terms` table (seeded, admin-editable) + a `BEFORE INSERT` trigger on `group_messages`. A rejected message shows "That message includes language we don't allow here. Edit it and try again." inline; nothing is sent.
- `delete_my_account()` security-definer RPC removes everything the person created (groups they made pass to the longest-standing member, or are deleted when empty) and then the auth user. `/delete-account` is a real confirm flow (type DELETE), signs out, and keeps the email fallback for people who cannot sign in.
- "Continue with Apple" above Google on login and signup via `supabase.auth.signInWithOAuth({ provider: 'apple' })`, black Apple-HIG button. Setup steps are in `README.md`.
- Terms of service section 2 now carries the zero-tolerance clause; signup password minimum raised to 8 to match the profile page.

### What you must do manually
1. Run `supabase/migrations/0002_phase2_groups_compliance.sql` after 0001.
2. Configure the Apple provider in Supabase (README → "Sign in with Apple"). Until then the button returns a provider error.
3. Review the seed `blocked_terms` list; add or remove rows in the SQL editor (matching is whole-word, case-insensitive).
4. The cron route (`/api/send-daily-reminder`) now also posts the daily question at 6 AM ET; no Vercel change needed since it already runs hourly.
5. `group_messages.user_id` is now nullable (system messages). The existing SELECT/INSERT policies were not changed; if your INSERT policy is `auth.uid() = user_id` it keeps working because `post_daily_question()` is security definer.

### Not verified
- Chat, blocking, the filter trigger and account deletion need a signed-in session and the migration; verified at code level only.
- `delete_my_account()` assumes the FKs listed in `docs/DB_SCHEMA.md`; if a table has a FK without `on delete cascade` that I did not list, the delete raises and nothing is removed (the function is one transaction). Run it once on a throwaway account.

---

## Phase 3 — Recovery layer

### What changed

**`/support` (C-Support board)**
- "You're still here. That counts." with the four actions and the crisis block.
- Breathe for 60 seconds: animated circle, 4 in / 2 hold / 6 out, a vibration pulse on each phase change where the Vibration API exists (Android Chrome; iOS Safari ignores it, the Capacitor shell can map it to haptics).
- Read a verse: random from `support_verses` (12 seeded), with a built-in fallback list if the table is empty; "Another verse" cycles.
- Tell my accountability partners: inserts `partner_alerts` rows and calls `POST /api/notify-partners`, which pushes a fixed message ("<Name> is having a hard moment…") to each partner's Web Push subscription. The person's own words never leave the device.
- 20-minute timer with a three-button check-in at the end and copy for each answer.
- Crisis block: 988 (tel), SAMHSA 1-800-662-4357 (tel), disclaimer.

**`/checkin` (C-CheckIn + One-CheckIn-Safety boards)**
- Stayed clean Yes / I slipped (hidden for people not in recovery), 5-point mood with the board's colors, gratitude, optional note. Saved to `check_ins`, one per local day; opening it again lets you edit.
- A slip opens "A slip is a day, not a verdict" with three choices: reset my clean date to today, keep my date, go back. Nothing is automatic.
- Pattern hint from the last 7 evenings (trend + which weekday rough nights cluster on) with a small sparkline.
- Safety: the note and gratitude fields run the matcher; on a match the safety card renders inline immediately (988, Text HOME to 741741, Tell partners, 911 line) and the buttons become "Save and close" / "Open support". The entry can still be saved.
- `/checkin/history`: 30-day mood grid and the list of past check-ins. Journal links to it. Both pages sit behind the PIN lock when it is on.

**Safety elsewhere**
- Same matcher on every journal textarea (reader notes, reflect, journal) and on the chat composer, where the card shows to the author only and never blocks the message.

**Grace days (rule)**
- One grace day is earned for every 7 consecutive read days, on the day the 7th read lands; at most 2 are banked (`profiles.streak_freezes`). When yesterday was missed and one is banked, the home screen spends it on yesterday (`profiles.grace_days_used`) so the streak survives. Journey shows the "G" day and "Wednesday used your grace day. You earn another at 14 days." Copy never says "streak lost". Personal best and perfect weeks come from `devotion_reads`.

**Milestones (`/milestone/[days]`, C-Milestone board)**
- Opened automatically from Home on the exact day a clean-time milestone is reached (1, 7, 30, 60, 90 days, 6–11 months, yearly), once per milestone (`user_flags.shown_clean_milestones`).
- Share card preview matching the board, "Share this card" renders the 1080×1920 PNG and opens the share sheet (download fallback), peer quote from `milestone_quotes` (8 seeded, nearest milestone when there is no exact match), Tell my group (posts a short message), Keep going.

**Docs**
- `docs/APP_SPEC.md`, `docs/DB_SCHEMA.md`, `docs/UI_STYLE.md`, `CLAUDE.md` and `README.md` describe the new app. `public/sw.js` now opens the URL carried by the push payload.

### What you must do manually
1. Run `supabase/migrations/0003_phase3_recovery.sql` after 0001 and 0002.
2. Review the seed content: `support_verses` (12), `milestone_quotes` (8 anonymised lines written as placeholders, replace with real community lines you have permission to use), `blocked_terms`.
3. Partner push only reaches partners who turned on push notifications; the `partner_alerts` row is written regardless.
4. The evening reminder and missed-day nudge times are stored but the cron does not send them yet (listed under Future in APP_SPEC).

### Not verified
- All of phase 3 needs a signed-in session and the migrations; verified at code level, `npm run build` and lint only.
- Vibration and `navigator.share` with files behave differently per browser; both degrade quietly.

---

## Where things stand

- Three commits on `claude/one-app-redesign-789ec8`, nothing pushed, nothing deployed, `dev` and `main` untouched.
- `npm run build` and lint pass on the final commit.
- Migrations: run 0001, 0002, 0003 in order (`supabase/migrations/README.md`). Apple provider: `README.md`.

## Browser verification (October 19, 2026, evening)

With your OK (relayed by the other session) I created a test account on the local build. It lives on the **live Supabase project**: `uncovery.test+review@example.com`, password in `.env.local` (`TEST_ACCOUNT_PASSWORD`, git-ignored). It confirmed its own email through the admin API because confirmation mail cannot reach example.com. It owns one private group, "Review test group", with one message, one journal entry and one read of October 19. Delete the user from Supabase → Authentication when you are done; the group and data cascade.

Walked at 375×812 in **both** themes (Settings → Light / Dark): welcome, the four onboarding steps, `/today/read` (progress bar, mark-as-read, Reflect buttons), `/reflect` (safety card appears inline on a matching phrase, journal save, saved state), `/today` morning and evening layouts, streak milestone overlay, `/journey`, `/browse`, `/groups`, `/groups/new`, `/groups/[id]` (send, long-press sheet via right-click, pinned question), members page with invite card, `/journal`, `/settings`, `/profile`, `/support` (breathing circle), `/checkin` (slip → "A slip is a day, not a verdict" offer), `/milestone/30`, `/login` and `/signup` on the hero photo.

Fixed from the walk: welcome page back inside the padded auth layout; day-of-year on a 365-day calendar (Oct 19 = Day 292); Reflect no longer loses the prayer when `reflection_question` is missing; "1 days" plural; Journey milestone label no longer wraps at 375px; dark-theme navy lifted to `#2A4A6A` so navy cards and the big primary buttons read as raised on the night ground; check-in shows an error instead of a false "day closed" when the save fails; intent buttons wrap on narrow screens; every profile / user_flags / group_messages read uses `select('*')` so the app degrades quietly before the migrations run.

**Still needs the migrations to show up:** theme mode persisting across devices, intent/clean-date/reminder fields from onboarding (the app shows them from local state but the 400s in the console are the missing columns), grace days, "N of M read today" (the RPC), the daily question as a real system message, blocking, the content filter, accountability partners, partner alerts, check-in saving and history, milestone peer quotes, support verses from the table (the built-in fallback verses show instead), server-side milestone memory (the Day 1 streak overlay will repeat on each load until `shown_streak_milestones` exists), and account deletion.

Not exercised: Listen (no speech voices in the test browser), share image / `navigator.share`, push subscription (no Push API in the test browser), Apple and Google OAuth, the Open Community join (left alone on purpose), realtime from a second member, cursor pagination with more than 50 messages.
