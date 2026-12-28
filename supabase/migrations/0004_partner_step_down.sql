-- 0004: a partner can step down. Lets the person who was chosen (partner_id) delete that one
-- row in profile_partners. Adds a policy only; no data changes.

drop policy if exists "Partners can step down" on public.profile_partners;
create policy "Partners can step down" on public.profile_partners
  for delete to authenticated
  using (auth.uid() = partner_id);
