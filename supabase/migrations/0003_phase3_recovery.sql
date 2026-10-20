-- Phase 3: the recovery layer. Support verses, partner alerts, evening check-ins,
-- milestone peer quotes. Safe to re-run.

-- ---------------------------------------------------------------------------
-- support_verses: "Read a verse for this moment" on /support. Edit freely.
-- ---------------------------------------------------------------------------
create table if not exists public.support_verses (
  id         uuid primary key default gen_random_uuid(),
  reference  text not null,
  text       text not null,
  sort_order integer not null default 0,
  active     boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.support_verses enable row level security;

drop policy if exists "Anyone signed in can read support verses" on public.support_verses;
create policy "Anyone signed in can read support verses" on public.support_verses
  for select to authenticated using (active = true);

drop policy if exists "Admins manage support verses" on public.support_verses;
create policy "Admins manage support verses" on public.support_verses
  for all to authenticated
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()))
  with check (exists (select 1 from public.admins a where a.user_id = auth.uid()));

insert into public.support_verses (reference, text, sort_order)
select * from (values
  ('Isaiah 41:10', 'So do not fear, for I am with you; do not be dismayed, for I am your God. I will strengthen you and help you; I will uphold you with my righteous right hand.', 1),
  ('Psalm 34:18', 'The Lord is close to the brokenhearted and saves those who are crushed in spirit.', 2),
  ('1 Corinthians 10:13', 'No temptation has overtaken you except what is common to mankind. And God is faithful; he will not let you be tempted beyond what you can bear. But when you are tempted, he will also provide a way out so that you can endure it.', 3),
  ('Psalm 46:1', 'God is our refuge and strength, an ever-present help in trouble.', 4),
  ('Matthew 11:28', 'Come to me, all you who are weary and burdened, and I will give you rest.', 5),
  ('Lamentations 3:22-23', 'Because of the Lord''s great love we are not consumed, for his compassions never fail. They are new every morning; great is your faithfulness.', 6),
  ('Psalm 40:1-2', 'I waited patiently for the Lord; he turned to me and heard my cry. He lifted me out of the slimy pit, out of the mud and mire; he set my feet on a rock and gave me a firm place to stand.', 7),
  ('2 Corinthians 12:9', 'My grace is sufficient for you, for my power is made perfect in weakness.', 8),
  ('Philippians 4:6-7', 'Do not be anxious about anything, but in every situation, by prayer and petition, with thanksgiving, present your requests to God. And the peace of God, which transcends all understanding, will guard your hearts and your minds in Christ Jesus.', 9),
  ('Psalm 18:19', 'He brought me out into a spacious place; he rescued me because he delighted in me.', 10),
  ('Romans 8:38-39', 'For I am convinced that neither death nor life, neither angels nor demons, neither the present nor the future, nor any powers, neither height nor depth, nor anything else in all creation, will be able to separate us from the love of God that is in Christ Jesus our Lord.', 11),
  ('Isaiah 43:2', 'When you pass through the waters, I will be with you; and when you pass through the rivers, they will not sweep over you.', 12)
) as v(reference, text, sort_order)
where not exists (select 1 from public.support_verses);

-- ---------------------------------------------------------------------------
-- partner_alerts: "Tell my accountability partners" from /support and the safety card.
-- Rows are the audit trail; the push itself is sent by /api/notify-partners.
-- ---------------------------------------------------------------------------
create table if not exists public.partner_alerts (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references auth.users(id) on delete cascade,   -- who asked for help
  partner_id uuid not null references auth.users(id) on delete cascade,   -- who was told
  kind       text not null default 'support' check (kind in ('support','safety')),
  seen_at    timestamptz,
  created_at timestamptz not null default now()
);

alter table public.partner_alerts enable row level security;

drop policy if exists "Users create alerts to their partners" on public.partner_alerts;
create policy "Users create alerts to their partners" on public.partner_alerts
  for insert to authenticated
  with check (
    auth.uid() = user_id
    and exists (select 1 from public.profile_partners p where p.user_id = auth.uid() and p.partner_id = partner_alerts.partner_id)
  );

drop policy if exists "Users see alerts they sent or received" on public.partner_alerts;
create policy "Users see alerts they sent or received" on public.partner_alerts
  for select to authenticated
  using (auth.uid() = user_id or auth.uid() = partner_id);

drop policy if exists "Partners mark alerts seen" on public.partner_alerts;
create policy "Partners mark alerts seen" on public.partner_alerts
  for update to authenticated
  using (auth.uid() = partner_id)
  with check (auth.uid() = partner_id);

-- ---------------------------------------------------------------------------
-- check_ins: the evening check-in. One per person per LOCAL day.
-- ---------------------------------------------------------------------------
create table if not exists public.check_ins (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references auth.users(id) on delete cascade,
  checkin_date date not null,                      -- the person's local day
  stayed_clean boolean,                            -- null when not in recovery
  mood         smallint not null check (mood between 1 and 5),  -- 1 rough … 5 strong
  gratitude    text,
  note         text,
  created_at   timestamptz not null default now(),
  unique (user_id, checkin_date)
);

alter table public.check_ins enable row level security;

drop policy if exists "Users manage own check-ins" on public.check_ins;
create policy "Users manage own check-ins" on public.check_ins
  for all to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- ---------------------------------------------------------------------------
-- milestone_quotes: "What others felt at N days" on the milestone screen.
-- Anonymised starter lines; edit in the admin SQL editor (an admin page can come later).
-- ---------------------------------------------------------------------------
create table if not exists public.milestone_quotes (
  id         uuid primary key default gen_random_uuid(),
  days       integer not null,          -- the milestone this line belongs to (1, 7, 30, 60, 90, 180, 365…)
  quote      text not null,
  attribution text not null default 'a community member, shared with permission',
  active     boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.milestone_quotes enable row level security;

drop policy if exists "Anyone signed in can read milestone quotes" on public.milestone_quotes;
create policy "Anyone signed in can read milestone quotes" on public.milestone_quotes
  for select to authenticated using (active = true);

drop policy if exists "Admins manage milestone quotes" on public.milestone_quotes;
create policy "Admins manage milestone quotes" on public.milestone_quotes
  for all to authenticated
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()))
  with check (exists (select 1 from public.admins a where a.user_id = auth.uid()));

insert into public.milestone_quotes (days, quote)
select * from (values
  (1,   'Day one was the longest day of my life. I kept telling myself: just get to bed clean. I did.'),
  (7,   'The first week I counted hours. By the end of it I was counting mornings I did not dread.'),
  (30,  'At thirty days my hands stopped shaking and my sister started answering my calls again.'),
  (60,  'Two months in I laughed at something and realised I meant it.'),
  (90,  'Ninety days was the first time I believed this could be my actual life and not a pause from it.'),
  (180, 'Six months. I started showing up for other people instead of only asking them to show up for me.'),
  (210, 'Around here I stopped counting days to survive and started counting them to remember.'),
  (365, 'A year ago I could not imagine a year. Now I cannot imagine going back.')
) as v(days, quote)
where not exists (select 1 from public.milestone_quotes);
