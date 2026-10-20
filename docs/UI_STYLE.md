# The Uncovery Devotional — UI Style Guide

## Design Goals
- Reflective, calm, and hopeful
- The book at the center: one hero per screen, the devotion first
- Feels like reading a printed devotional in the morning and a quiet room at night
- Personal and encouraging — never clinical, never a dashboard

---

## One app, two palettes

Every color is a CSS variable (RGB triplet) declared in `app/globals.css` and exposed through
Tailwind in `tailwind.config.ts`, so opacity modifiers (`bg-steel/20`) keep working.
`<html data-theme="light|dark">` flips the palette. Theme mode (`clock | light | dark`) is stored
in `profiles.theme_mode` and mirrored in localStorage for first paint; `clock` = light 5:00–18:59
local, dark otherwise, with the phone's `prefers-color-scheme: dark` taking over in clock mode.

| Token | Tailwind | Light | Dark | Use |
|---|---|---|---|---|
| ground | `bg-ground` | `#F6F2EC` | `#101C30` | page background |
| paper | `bg-paper` / `bg-canvas` | `#FBF8F3` | = ground | reading surface, inputs |
| card | `bg-card` | `#FFFFFF` | `#182A44` | cards, sheets |
| nav | `bg-nav` | `#FBF9F5` | `#0C1626` | tab bar, chat header and composer |
| ink | `text-ink` / `text-charcoal` | `#2B2A28` | `#F2EEE8` | primary text |
| muted | `text-muted` | `#8A857D` | `#8FA3BA` | secondary text, eyebrows |
| steel | `bg-steel` | `#5F7F96` | `#5F7F96` | filled buttons (white text) |
| navy | `bg-navy` | `#1E3A52` | `#1E3A52` | hero cards, primary CTA on light |
| sunrise | `text-sunrise` | `#D4755A` | `#E79A7F` | support strip, destructive, warm accents |
| gold | `text-gold` | `#E0B35A` | `#E0B35A` | milestones, evening CTA |
| accent | `text-accent` | steel | gold | active tab, eyebrows on reading screens, selected states |
| link | `text-link` | steel | `#A9C4D8` | inline links, secondary actions |
| line | `border-line` / `border-line-strong` | `rgba(95,127,150,.18 / .25)` | `rgba(255,255,255,.08 / .14)` | hairlines |

Fixed-color surfaces (same in both themes): the evening "Read this morning" paper card
(`#F7F1E6` on navy text), the safety card (`#F7F1E6` with a gold border), the milestone screen
(`#0C1626`), 988 buttons (`#B3382C`).

Auth pages sit on the hero photo and are wrapped in `.force-light` so their white cards read
correctly at night.

---

## Typography

| Element | Style |
|---|---|
| Screen title | Lora 600, 26px / 1.2, left-aligned (`font-display text-[26px] font-semibold`) |
| Big headline (support, onboarding, check-in) | Lora 600, 28–30px / 1.18, `text-wrap: balance` |
| Card title | Lora 600, 21px / 1.25 |
| Eyebrow | Inter 600, 11px, `letter-spacing .12em`, uppercase (`.eyebrow`) |
| Reading body | Lora, 17.5px / 1.8 (`.reading-body`), 15.5 / 20px at the small / large text steps |
| Verse | Lora italic 600, 16.5px / 1.6, 3px sunrise (gold in dark) left rule |
| Prayer | Lora italic, 16px / 1.7 |
| Big numbers | Lora 600, 30–44px, `tabular-nums` (`.tabular`) |
| Body / UI | Inter 400–600, 13–15px |

Fonts: Lora (500/600/700 + italic) and Inter, loaded with `next/font` as `--font-lora` and
`--font-inter`. `font-display` and `font-serif` both map to Lora.

---

## Layout
- Mobile-first at 390px; content column `max-w-reading` (700px) with `px-5`
- Header: wordmark + avatar, 58px top padding on mobile (`.safe-top`), static (scrolls away)
- Tab bar: five tabs, 44px tall, `padding-bottom: max(26px, safe-area-inset-bottom)`
- Full-screen flows set their own top bar with 54px top padding and no tab bar
- Vertical rhythm: 12–14px between cards (`space-y-3` / `gap-3.5`)

---

## Cards
```
rounded-2xl border border-line bg-card px-4 py-3.5
```
Hero cards (Today, clean time): `rounded-[20px] bg-navy text-white shadow-hero`.
Tiles (streak, clean): same card with a 30px Lora number.
Strips (support, group activity): `flex items-center gap-3 rounded-2xl border border-line bg-card px-3.5 py-3`.

---

## Buttons
Primary (light screens): `h-11 rounded-xl bg-steel text-sm font-semibold text-white`
Hero CTA on navy: `h-11 rounded-xl bg-white text-navy font-semibold`
Evening CTA: `h-11 rounded-xl bg-gold text-[#1E2A3A] font-semibold`
Big primary (onboarding, support): `h-[50px] rounded-[14px] bg-navy text-white`
Secondary: `h-11 rounded-xl border border-line-strong bg-card text-ink font-semibold`
Destructive: `bg-[#B3382C] text-white` (crisis), `bg-sunrise text-white` (report, leave)
Touch targets are at least 44px tall.

---

## Inputs
```
h-12 w-full rounded-xl border border-line-strong bg-ground px-4 text-[15px] text-ink
placeholder:text-muted/60 focus:outline-none focus:ring-2 focus:ring-accent/30
```
Textareas that take personal writing use `SafetyAwareTextarea`.

---

## Navigation
- Tabs: Today (sun in light / moon in dark), Journey, Groups (unread badge), Journal, More
- Active tab: `text-accent font-semibold`; inactive: `text-muted font-medium`
- Desktop header nav: Today · Journey · Groups · Journal · Search · (Admin) · avatar menu

---

## Sheets and modals
- Bottom sheets: `fixed inset-0 bg-black/35` → `rounded-t-2xl bg-card p-5 pb-8`
- Centered modals: `bg-black/40` → `max-w-sm rounded-2xl border border-line bg-card p-6`
- Long-press sheet in chat: emoji row, then stacked rows separated by hairlines, Cancel below
- Always a Cancel or Back; inline confirm steps for delete

---

## Animations
- `AnimatedCard`: opacity 0→1, y 14→0, 0.5s ease-out, staggered 50–60ms
- Breathing circle: 4s in / 2s hold / 6s out via `transform: scale`
- No bounce, no spring, no attention-seeking motion

---

## Emotional Tone
The app should feel gentle and grounded, spacious, personal, sacred without being heavy.
Streak copy never says "lost"; a missed day with a banked grace day says "grace day used".
A slip "is a day, not a verdict". The support screen's first line is "You're still here. That counts."
