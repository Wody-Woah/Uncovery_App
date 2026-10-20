-- Phase 1: theme, onboarding intent, reminders, grace days, server-side user state,
-- reflection questions, accountability partners, and a cross-user "who read today" RPC.
-- Safe to re-run: every statement is IF NOT EXISTS / OR REPLACE.

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists theme_mode text not null default 'clock',
  add column if not exists intent text,
  add column if not exists daily_spend numeric(10,2),
  add column if not exists streak_freezes integer not null default 0,
  add column if not exists grace_days_used date[] not null default '{}',
  add column if not exists grace_awarded_on date,
  add column if not exists reminder_hour integer not null default 7,          -- local hour, morning reading
  add column if not exists evening_checkin_hour integer not null default 21,  -- local hour
  add column if not exists missed_day_nudge boolean not null default true,
  add column if not exists timezone text;

do $$ begin
  alter table public.profiles
    add constraint profiles_theme_mode_check check (theme_mode in ('clock','light','dark'));
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.profiles
    add constraint profiles_intent_check check (intent is null or intent in ('recovery','supporting','faith','reading'));
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.profiles
    add constraint profiles_streak_freezes_check check (streak_freezes between 0 and 2);
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------------
-- devotions: one reflection question per day (shown after reading and posted to groups)
-- ---------------------------------------------------------------------------
alter table public.devotions
  add column if not exists reflection_question text;

-- ---------------------------------------------------------------------------
-- user_flags: state that used to live in localStorage and reset per device
-- ---------------------------------------------------------------------------
alter table public.user_flags
  add column if not exists has_seen_onboarding boolean not null default false,
  add column if not exists shown_streak_milestones jsonb not null default '{}'::jsonb, -- {"start":"YYYY-MM-DD","days":[1,7]}
  add column if not exists shown_clean_milestones integer[] not null default '{}',
  add column if not exists read_update_ids uuid[] not null default '{}',
  add column if not exists notif_prompt_seen boolean not null default false;

-- ---------------------------------------------------------------------------
-- profile_partners: accountability partners picked from group members (max 3, enforced in app)
-- ---------------------------------------------------------------------------
create table if not exists public.profile_partners (
  user_id    uuid not null references auth.users(id) on delete cascade,
  partner_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, partner_id),
  check (user_id <> partner_id)
);

alter table public.profile_partners enable row level security;

drop policy if exists "Users manage own partners" on public.profile_partners;
create policy "Users manage own partners" on public.profile_partners
  for all to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "Partners can see who picked them" on public.profile_partners;
create policy "Partners can see who picked them" on public.profile_partners
  for select to authenticated
  using (auth.uid() = partner_id);

-- ---------------------------------------------------------------------------
-- get_groups_read_today(group_ids): which members of my groups read today's devotion.
-- devotion_reads is own-rows-only under RLS, so this is a security definer.
-- "Today" is the book's day: Eastern Time.
-- ---------------------------------------------------------------------------
create or replace function public.get_groups_read_today(group_ids uuid[])
returns table (group_id uuid, user_id uuid)
language sql
security definer
set search_path = public
stable
as $$
  select gm.group_id, gm.user_id
  from public.group_members gm
  join public.devotion_reads dr
    on dr.user_id = gm.user_id
   and dr.read_on = (now() at time zone 'America/New_York')::date
  where gm.group_id = any(group_ids)
    and exists (
      select 1 from public.group_members me
      where me.group_id = gm.group_id and me.user_id = auth.uid()
    );
$$;

grant execute on function public.get_groups_read_today(uuid[]) to authenticated;
