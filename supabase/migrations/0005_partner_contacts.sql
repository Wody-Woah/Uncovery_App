-- 0005: an optional phone number for accountability partners. Only the owner and the partners
-- the owner chose can read it, so partners can call or text when the owner asks for support.
-- Deleted with the account (cascade).

create table if not exists public.partner_contacts (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  phone      text not null check (char_length(phone) between 7 and 20),
  updated_at timestamptz not null default now()
);

alter table public.partner_contacts enable row level security;

drop policy if exists "Owner manages own contact" on public.partner_contacts;
create policy "Owner manages own contact" on public.partner_contacts
  for all to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "Chosen partners can read contact" on public.partner_contacts;
create policy "Chosen partners can read contact" on public.partner_contacts
  for select to authenticated
  using (exists (
    select 1 from public.profile_partners p
    where p.user_id = partner_contacts.user_id and p.partner_id = auth.uid()
  ));
