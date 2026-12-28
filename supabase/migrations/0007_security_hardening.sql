-- 0007: security hardening before the public App Store release.
-- Safe to run while the current website and app are live: nothing here changes what a normal
-- user can do through the app; it closes what a user could do by calling the API directly.
-- (Locking private profile fields is 0008, after the website reads public_profiles.)

-- 1. Joining a group: only as a plain member, never while banned. The one exception is the
--    creator adding themselves as admin of the group they just created.
--    The checks live in a security definer function: reading group_bans/groups from inside a
--    group_members policy would recurse through their own policies.
create or replace function public.can_join_group(gid uuid, wanted_role text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select auth.uid() is not null
    and not exists (select 1 from public.group_bans b where b.group_id = gid and b.user_id = auth.uid())
    and (
      coalesce(wanted_role, 'member') = 'member'
      or (wanted_role = 'admin' and exists (select 1 from public.groups g where g.id = gid and g.created_by = auth.uid()))
    )
$$;

drop policy if exists "Users can join groups" on public.group_members;
create policy "Users can join groups" on public.group_members
  for insert to authenticated
  with check (user_id = auth.uid() and public.can_join_group(group_id, role));

-- 2. Names for member lists: no email fallback, signed-in callers only.
create or replace function public.get_member_display_names(member_ids uuid[])
returns table (id uuid, name text)
language sql
stable
security definer
set search_path = public
as $$
  select p.id, coalesce(nullif(btrim(p.display_name), ''), 'Member')
  from public.profiles p
  where p.id = any (member_ids)
    and auth.uid() is not null
$$;

-- 3. Other people's profiles: only name, photo and bio. Readable by signed-in users even after
--    0008 limits the profiles table to its owner (the view runs with its owner's rights).
create or replace view public.public_profiles
with (security_invoker = false) as
  select id, display_name, avatar_url, bio from public.profiles;
revoke all on public.public_profiles from anon, public;
grant select on public.public_profiles to authenticated;

-- 4. Accountability partners: up to 3, never yourself, and only people you share a group with.
create or replace function public.profile_partners_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.partner_id = new.user_id then
    raise exception 'You can''t choose yourself as a partner.';
  end if;
  if tg_op = 'INSERT' and (select count(*) from public.profile_partners where user_id = new.user_id) >= 3 then
    raise exception 'You can choose up to 3 partners.';
  end if;
  if not exists (
    select 1 from public.group_members a
    join public.group_members b on b.group_id = a.group_id
    where a.user_id = new.user_id and b.user_id = new.partner_id
  ) then
    raise exception 'Partners are chosen from people in your groups.';
  end if;
  return new;
end;
$$;
drop trigger if exists profile_partners_guard on public.profile_partners;
create trigger profile_partners_guard
  before insert or update on public.profile_partners
  for each row execute function public.profile_partners_guard();

-- 5. Partner alerts: at most 5 an hour per person; partners can only mark them seen.
--    Runs as the caller (not security definer) so current_user tells a person from a server job.
create or replace function public.partner_alerts_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    if (select count(*) from public.partner_alerts
        where user_id = new.user_id and created_at > now() - interval '1 hour') >= 5 then
      raise exception 'Your partners were just told. Please give them a little time to reach out.';
    end if;
  elsif current_user in ('authenticated', 'anon')
        and (to_jsonb(new) - 'seen_at') is distinct from (to_jsonb(old) - 'seen_at') then
    raise exception 'Only seen_at can be changed.';
  end if;
  return new;
end;
$$;
drop trigger if exists partner_alerts_guard on public.partner_alerts;
create trigger partner_alerts_guard
  before insert or update on public.partner_alerts
  for each row execute function public.partner_alerts_guard();

-- 6. Group messages: people can't post "system" messages (which skip the word filter and look
--    like Today's question), can't move a message to another group, and edits are filtered too.
--    Server functions (post_daily_question) run as the owner, not as 'authenticated'; this
--    trigger runs as the caller (not security definer) so it can tell the two apart.
create or replace function public.group_messages_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user in ('authenticated', 'anon') then
    if tg_op = 'INSERT' then
      new.is_system := false;
      if (select count(*) from public.group_messages
          where user_id = new.user_id and created_at > now() - interval '1 minute') >= 20 then
        raise exception 'You''re sending messages very quickly. Please wait a moment.';
      end if;
    else
      new.is_system := old.is_system;
      new.group_id := old.group_id;
      new.user_id := old.user_id;
      new.created_at := old.created_at;
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists trg_a_group_messages_guard on public.group_messages;
create trigger trg_a_group_messages_guard   -- "trg_a" runs before trg_check_blocked_terms
  before insert or update on public.group_messages
  for each row execute function public.group_messages_guard();

drop trigger if exists trg_check_blocked_terms on public.group_messages;
create trigger trg_check_blocked_terms
  before insert or update of content on public.group_messages
  for each row execute function public.check_blocked_terms();

-- 7. Message reports: at most 20 a day per person.
create or replace function public.group_reports_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if (select count(*) from public.group_reports
      where reporter_user_id = new.reporter_user_id and created_at > now() - interval '1 day') >= 20 then
    raise exception 'Thank you. You''ve sent a lot of reports today; the team will review them.';
  end if;
  return new;
end;
$$;
drop trigger if exists group_reports_rate_limit on public.group_reports;
create trigger group_reports_rate_limit
  before insert on public.group_reports
  for each row execute function public.group_reports_rate_limit();

-- 8. Length limits on free text (NOT VALID: existing rows are left alone, new writes are checked).
alter table public.group_messages drop constraint if exists group_messages_content_len;
alter table public.group_messages add constraint group_messages_content_len
  check (char_length(content) <= 4000) not valid;
alter table public.check_ins drop constraint if exists check_ins_text_len;
alter table public.check_ins add constraint check_ins_text_len
  check (char_length(coalesce(note, '')) <= 2000 and char_length(coalesce(gratitude, '')) <= 2000) not valid;
alter table public.profiles drop constraint if exists profiles_text_len;
alter table public.profiles add constraint profiles_text_len
  check (char_length(coalesce(display_name, '')) <= 60 and char_length(coalesce(bio, '')) <= 500) not valid;
alter table public.group_reports drop constraint if exists group_reports_text_len;
alter table public.group_reports add constraint group_reports_text_len
  check (char_length(coalesce(reason_note, '')) <= 1000 and char_length(coalesce(message_content, '')) <= 5000) not valid;

-- 9. Partner phone numbers: digits only, with an optional leading +.
alter table public.partner_contacts drop constraint if exists partner_contacts_phone_format;
alter table public.partner_contacts add constraint partner_contacts_phone_format
  check (phone ~ '^\+?[0-9]{7,15}$');

-- 10. People can delete their own profile photo (account deletion removes it first).
drop policy if exists "Users can delete their own avatar" on storage.objects;
create policy "Users can delete their own avatar" on storage.objects
  for delete to authenticated
  using (bucket_id = 'avatars' and (auth.uid())::text = (storage.foldername(name))[1]);

-- 11. Older security definer functions: fixed search_path, and no access for signed-out callers.
alter function public.admin_delete_user(uuid) set search_path = public, extensions;
alter function public.admin_get_users() set search_path = public, extensions;
alter function public.admin_toggle_admin(uuid) set search_path = public, extensions;
alter function public.get_group_id_by_invite_code(text) set search_path = public, extensions;
alter function public.get_my_group_ids() set search_path = public, extensions;
alter function public.handle_new_user() set search_path = public, extensions;
alter function public.handle_new_user_flags() set search_path = public, extensions;
alter function public.is_group_admin(uuid) set search_path = public, extensions;

do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosecdef
  loop
    execute format('revoke execute on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated, service_role', f.sig);
  end loop;
end;
$$;
