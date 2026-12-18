-- SmartTrade Support Center
-- Run this file in Supabase SQL Editor before using support.html/admin-support.html.
-- Never put a Supabase service-role key in the website.

create extension if not exists pgcrypto;

create table if not exists public.support_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.support_conversations (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'open' check (status in ('open','closed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.support_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.support_conversations(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(trim(body)) between 1 and 4000),
  created_at timestamptz not null default now()
);

create index if not exists support_conversations_client_idx
  on public.support_conversations(client_id, updated_at desc);
create index if not exists support_messages_conversation_idx
  on public.support_messages(conversation_id, created_at);

create or replace function public.support_is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.support_admins
    where user_id = auth.uid()
  );
$$;

revoke all on function public.support_is_admin() from public;
grant execute on function public.support_is_admin() to authenticated;

create or replace function public.support_touch_conversation()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.support_conversations
     set updated_at = now()
   where id = new.conversation_id;
  return new;
end;
$$;

drop trigger if exists support_messages_touch_conversation on public.support_messages;
create trigger support_messages_touch_conversation
after insert on public.support_messages
for each row execute function public.support_touch_conversation();

alter table public.support_admins enable row level security;
alter table public.support_conversations enable row level security;
alter table public.support_messages enable row level security;

drop policy if exists "support admins can view admin list" on public.support_admins;
create policy "support admins can view admin list"
on public.support_admins for select to authenticated
using (public.support_is_admin());

drop policy if exists "clients and admins can view conversations" on public.support_conversations;
create policy "clients and admins can view conversations"
on public.support_conversations for select to authenticated
using (client_id = auth.uid() or public.support_is_admin());

drop policy if exists "registered clients can open conversations" on public.support_conversations;
create policy "registered clients can open conversations"
on public.support_conversations for insert to authenticated
with check (client_id = auth.uid());

drop policy if exists "admins can update conversations" on public.support_conversations;
create policy "admins can update conversations"
on public.support_conversations for update to authenticated
using (public.support_is_admin())
with check (public.support_is_admin());

drop policy if exists "clients and admins can view messages" on public.support_messages;
create policy "clients and admins can view messages"
on public.support_messages for select to authenticated
using (
  public.support_is_admin()
  or exists (
    select 1 from public.support_conversations c
    where c.id = conversation_id and c.client_id = auth.uid()
  )
);

drop policy if exists "clients can send to their support chat" on public.support_messages;
create policy "clients can send to their support chat"
on public.support_messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and exists (
    select 1 from public.support_conversations c
    where c.id = conversation_id
      and c.client_id = auth.uid()
      and c.status = 'open'
  )
);

drop policy if exists "admins can send to support chats" on public.support_messages;
create policy "admins can send to support chats"
on public.support_messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and public.support_is_admin()
  and exists (
    select 1 from public.support_conversations c
    where c.id = conversation_id
  )
);

-- Realtime is used by the client and admin pages for instant messages.
alter table public.support_messages replica identity full;
alter table public.support_conversations replica identity full;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'support_messages'
  ) then
    alter publication supabase_realtime add table public.support_messages;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'support_conversations'
  ) then
    alter publication supabase_realtime add table public.support_conversations;
  end if;
end $$;

-- IMPORTANT: After you create your administrator account in SmartTrade,
-- replace the UUID below with that account's auth.users.id and run:
-- insert into public.support_admins(user_id) values ('YOUR-ADMIN-USER-UUID') on conflict do nothing;

-- Secure admin-only conversation list. It returns client email without exposing auth.users to the browser.
create or replace function public.support_list_conversations()
returns table (
  id uuid,
  client_id uuid,
  client_email text,
  status text,
  created_at timestamptz,
  updated_at timestamptz
)
language sql
stable
security definer
set search_path = public
as $$
  select c.id, c.client_id, u.email::text, c.status, c.created_at, c.updated_at
  from public.support_conversations c
  join auth.users u on u.id = c.client_id
  where public.support_is_admin()
  order by c.updated_at desc;
$$;

revoke all on function public.support_list_conversations() from public;
grant execute on function public.support_list_conversations() to authenticated;
