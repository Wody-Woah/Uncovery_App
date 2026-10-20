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
