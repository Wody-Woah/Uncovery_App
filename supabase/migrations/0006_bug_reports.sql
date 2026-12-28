-- 0006: "Report a bug" from the app, read and resolved by admins.
-- Users can file reports and read their own; only admins (public.admins) read all of them
-- and mark them resolved. A deleted account keeps its reports, without the link to the person.

create table if not exists public.bug_reports (
  id uuid primary key default gen_random_uuid(),
  user_id uuid default auth.uid() references auth.users (id) on delete set null,
  body text not null check (char_length(btrim(body)) between 5 and 4000),
  app_version text check (char_length(app_version) <= 40),
  device text check (char_length(device) <= 80),
  platform text not null default 'ios' check (platform in ('ios', 'web')),
  status text not null default 'open' check (status in ('open', 'resolved')),
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);

create index if not exists bug_reports_status_created_idx on public.bug_reports (status, created_at desc);

alter table public.bug_reports enable row level security;

drop policy if exists "File own bug reports" on public.bug_reports;
create policy "File own bug reports" on public.bug_reports
  for insert to authenticated
  with check (user_id = auth.uid() and status = 'open' and resolved_at is null);

drop policy if exists "Read own bug reports" on public.bug_reports;
create policy "Read own bug reports" on public.bug_reports
  for select to authenticated
  using (user_id = auth.uid());

drop policy if exists "Admins read bug reports" on public.bug_reports;
create policy "Admins read bug reports" on public.bug_reports
  for select to authenticated
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()));

drop policy if exists "Admins resolve bug reports" on public.bug_reports;
create policy "Admins resolve bug reports" on public.bug_reports
  for update to authenticated
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()))
  with check (exists (select 1 from public.admins a where a.user_id = auth.uid()));

drop policy if exists "Admins delete bug reports" on public.bug_reports;
create policy "Admins delete bug reports" on public.bug_reports
  for delete to authenticated
  using (exists (select 1 from public.admins a where a.user_id = auth.uid()));

-- At most 10 reports per person per day, so one account can't flood the inbox.
create or replace function public.bug_reports_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if (select count(*) from public.bug_reports
      where user_id = new.user_id and created_at > now() - interval '1 day') >= 10 then
    raise exception 'Too many reports today. Thank you, we have plenty to look at.';
  end if;
  return new;
end;
$$;

drop trigger if exists bug_reports_rate_limit on public.bug_reports;
create trigger bug_reports_rate_limit
  before insert on public.bug_reports
  for each row execute function public.bug_reports_rate_limit();
