-- 0010: push notifications for new messages in private groups (the iPhone app).
--
-- device_tokens   one row per phone; written only through register/unregister_device_token.
-- group_mutes     groups someone has silenced; the owner manages their own rows.
-- push_sent       one row per message already notified, so a message is never pushed twice.
-- A trigger on group_messages asks the notify-group-message Edge Function to send the pushes.
-- The open community group (is_public) never notifies; it keeps the unread badge only.
-- Everything is deleted with the account (cascade). Safe to re-run.

create table if not exists public.device_tokens (
  token      text primary key check (char_length(token) between 32 and 200),
  user_id    uuid not null references auth.users(id) on delete cascade,
  env        text not null default 'production' check (env in ('sandbox', 'production')),
  updated_at timestamptz not null default now()
);
create index if not exists device_tokens_user_idx on public.device_tokens(user_id);
alter table public.device_tokens enable row level security;
-- No policies: only the definer functions below (and the Edge Function's service role) touch it.

-- A phone that changes hands moves to whoever is signed in now.
create or replace function public.register_device_token(p_token text, p_env text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  insert into public.device_tokens (token, user_id, env, updated_at)
  values (p_token, auth.uid(), coalesce(p_env, 'production'), now())
  on conflict (token) do update set user_id = excluded.user_id, env = excluded.env, updated_at = now();
end $$;

create or replace function public.unregister_device_token(p_token text)
returns void language plpgsql security definer set search_path = public as $$
begin
  delete from public.device_tokens where token = p_token and user_id = auth.uid();
end $$;

revoke all on function public.register_device_token(text, text) from public, anon;
revoke all on function public.unregister_device_token(text) from public, anon;
grant execute on function public.register_device_token(text, text) to authenticated;
grant execute on function public.unregister_device_token(text) to authenticated;

create table if not exists public.group_mutes (
  user_id    uuid not null references auth.users(id) on delete cascade,
  group_id   uuid not null references public.groups(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, group_id)
);
alter table public.group_mutes enable row level security;

drop policy if exists "Owner manages own mutes" on public.group_mutes;
create policy "Owner manages own mutes" on public.group_mutes
  for all to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create table if not exists public.push_sent (
  message_id uuid primary key,
  sent_at    timestamptz not null default now()
);
alter table public.push_sent enable row level security;

-- Queue the push without slowing or ever failing the message insert.
create extension if not exists pg_net with schema extensions;

create or replace function public.notify_group_message()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.is_system or new.user_id is null then return new; end if;
  if exists (select 1 from public.groups g where g.id = new.group_id and g.is_public) then return new; end if;
  begin
    perform net.http_post(
      url := 'https://yaexxxbkjqkqyncpbeoe.supabase.co/functions/v1/notify-group-message',
      body := jsonb_build_object('message_id', new.id),
      headers := '{"Content-Type": "application/json"}'::jsonb,
      timeout_milliseconds := 8000
    );
  exception when others then
    null;
  end;
  return new;
end $$;

drop trigger if exists trg_notify_group_message on public.group_messages;
create trigger trg_notify_group_message
  after insert on public.group_messages
  for each row execute function public.notify_group_message();
