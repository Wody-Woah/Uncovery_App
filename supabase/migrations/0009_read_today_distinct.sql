-- 0009: "read today" in groups means today's own devotion, one row per person.
--
-- Reading another day from the calendar also writes a devotion_reads row stamped with today's
-- date, so the old function returned that member once per devotion read and counted other days
-- as having read today's. Same signature and result shape, so web and iOS need no change.

create or replace function public.get_groups_read_today(group_ids uuid[])
returns table (group_id uuid, user_id uuid)
language sql
security definer
set search_path = public
stable
as $$
  select distinct gm.group_id, gm.user_id
  from public.group_members gm
  join public.devotion_reads dr
    on dr.user_id = gm.user_id
   and dr.read_on = (now() at time zone 'America/New_York')::date
   and dr.month = extract(month from (now() at time zone 'America/New_York'))::int
   and dr.day   = extract(day   from (now() at time zone 'America/New_York'))::int
  where gm.group_id = any(group_ids)
    and exists (
      select 1 from public.group_members me
      where me.group_id = gm.group_id and me.user_id = auth.uid()
    );
$$;

grant execute on function public.get_groups_read_today(uuid[]) to authenticated;
