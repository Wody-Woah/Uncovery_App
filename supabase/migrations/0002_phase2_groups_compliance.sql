-- Phase 2: groups and App Store compliance.
-- Per-user blocking, an automated content filter, system messages for the daily question,
-- and self-service account deletion. Safe to re-run.

-- ---------------------------------------------------------------------------
-- blocked_users: a person never sees messages from someone they blocked (client + RLS)
-- ---------------------------------------------------------------------------
create table if not exists public.blocked_users (
  user_id    uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, blocked_id),
  check (user_id <> blocked_id)
);

alter table public.blocked_users enable row level security;

drop policy if exists "Users manage own blocks" on public.blocked_users;
create policy "Users manage own blocks" on public.blocked_users
  for all to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- Restrictive policy: AND-ed with the existing permissive SELECT policies on group_messages,
-- so blocked people's messages disappear for the person who blocked them.
drop policy if exists "Hide messages from blocked users" on public.group_messages;
create policy "Hide messages from blocked users" on public.group_messages
  as restrictive for select to authenticated
  using (
    group_messages.user_id is null
    or not exists (
      select 1 from public.blocked_users b
      where b.user_id = auth.uid() and b.blocked_id = group_messages.user_id
    )
  );

-- ---------------------------------------------------------------------------
-- blocked_terms + BEFORE INSERT filter on group_messages
-- The app shows a gentle inline message when the insert is rejected.
-- ---------------------------------------------------------------------------
create table if not exists public.blocked_terms (
  term       text primary key,
  created_at timestamptz not null default now()
);

alter table public.blocked_terms enable row level security;

drop policy if exists "Admins manage blocked terms" on public.blocked_terms;
create policy "Admins manage blocked terms" on public.blocked_terms
  for all to authenticated
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()))
  with check (exists (select 1 from public.admins a where a.user_id = auth.uid()));

-- Starter list. Review and extend in the admin SQL editor; matching is whole-word, case-insensitive.
insert into public.blocked_terms (term) values
  ('kys'), ('kill yourself'), ('go die'), ('nigger'), ('nigga'), ('faggot'), ('fag'),
  ('retard'), ('retarded'), ('tranny'), ('kike'), ('spic'), ('chink'), ('wetback'),
  ('cunt'), ('whore'), ('slut'), ('rape you'), ('i will kill you'), ('ill kill you'),
  ('buy drugs'), ('sell drugs'), ('got pills'), ('onlyfans'), ('cashapp me'), ('venmo me')
on conflict (term) do nothing;

create or replace function public.check_blocked_terms()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  hit text;
begin
  if new.is_system then
    return new;
  end if;
  select t.term into hit
  from public.blocked_terms t
  where new.content ~* ('(^|[^a-z0-9])' || regexp_replace(t.term, '([.^$*+?()\[\]{}|\\])', '\\\1', 'g') || '([^a-z0-9]|$)')
  limit 1;
  if hit is not null then
    raise exception 'UNCOVERY_BLOCKED_TERM' using hint = 'That message includes language we do not allow here.';
  end if;
  return new;
end;
$$;

-- System messages (the daily question) have no author.
alter table public.group_messages
  add column if not exists is_system boolean not null default false;
alter table public.group_messages alter column user_id drop not null;

drop trigger if exists trg_check_blocked_terms on public.group_messages;
create trigger trg_check_blocked_terms
  before insert on public.group_messages
  for each row execute function public.check_blocked_terms();

-- ---------------------------------------------------------------------------
-- post_daily_question(group_id): one system message per group per book day (ET).
-- Idempotent. Called on first open of a group and by the cron route at 6 AM ET
-- (p_group_id null = every group).
-- ---------------------------------------------------------------------------
create or replace function public.post_daily_question(p_group_id uuid default null)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  et_date date := (now() at time zone 'America/New_York')::date;
  m int := extract(month from et_date);
  d int := extract(day from et_date);
  q text;
  t text;
  inserted int := 0;
  g record;
begin
  select coalesce(reflection_question, 'What in today''s reading do you want to carry with you, and where will you need it?'), title
    into q, t
  from public.devotions
  where month = m and day = d and published = true
  limit 1;

  if q is null then
    return 0;
  end if;

  for g in
    select id from public.groups
    where (p_group_id is null or id = p_group_id)
      and (p_group_id is null or exists (select 1 from public.group_members gm where gm.group_id = id and gm.user_id = auth.uid()))
  loop
    if not exists (
      select 1 from public.group_messages
      where group_id = g.id and is_system = true and month = m and day = d
    ) then
      insert into public.group_messages (group_id, user_id, content, month, day, is_system)
      values (g.id, null, q, m, d, true);
      inserted := inserted + 1;
    end if;
  end loop;
  return inserted;
end;
$$;

grant execute on function public.post_daily_question(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- delete_my_account(): removes everything the person created, then the auth user.
-- Tables with ON DELETE CASCADE handle the rest. Reports they filed are kept (anonymised by
-- the cascade on reporter_user_id if that FK cascades; otherwise left for moderation history).
-- ---------------------------------------------------------------------------
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Not signed in';
  end if;

  delete from public.group_message_reactions where user_id = uid;
  delete from public.group_messages where user_id = uid;
  delete from public.group_read_receipts where user_id = uid;
  delete from public.group_members where user_id = uid;
  -- Groups this person created: hand to the longest-standing member, or delete if empty.
  update public.groups g
     set created_by = sub.user_id
    from (
      select distinct on (gm.group_id) gm.group_id, gm.user_id
      from public.group_members gm
      join public.groups gg on gg.id = gm.group_id
      where gg.created_by = uid
      order by gm.group_id, gm.joined_at asc
    ) sub
   where g.id = sub.group_id;
  delete from public.groups where created_by = uid;

  -- Bans this person issued stay in force; only the moderator reference is cleared.
  update public.group_bans set banned_by = null where banned_by = uid;

  delete from public.push_subscriptions where user_id = uid;
  delete from public.bookmarks where user_id = uid;
  delete from public.devotion_reads where user_id = uid;
  delete from public.devotion_notes where user_id = uid;
  delete from public.profile_partners where user_id = uid or partner_id = uid;
  delete from public.blocked_users where user_id = uid or blocked_id = uid;
  delete from public.user_flags where user_id = uid;
  delete from public.admins where user_id = uid;
  delete from public.profiles where id = uid;

  delete from auth.users where id = uid;
end;
$$;

grant execute on function public.delete_my_account() to authenticated;
