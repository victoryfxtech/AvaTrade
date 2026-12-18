-- SmartTrade Support Chat File Attachments — Phase 41
-- Run this file in the Supabase SQL Editor before deploying the Phase 41 package.
-- It adds secure two-way support attachments without exposing a service-role key.

create extension if not exists pgcrypto;

-- Private bucket. Files are stored under: conversation_id/uploader_id/random-file-name
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'support-attachments',
  'support-attachments',
  false,
  10485760,
  array[
    'image/jpeg','image/png','image/gif','image/webp',
    'application/pdf',
    'application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.ms-powerpoint','application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'text/plain','text/csv'
  ]
)
on conflict (id) do update set
  public = false,
  file_size_limit = 10485760,
  allowed_mime_types = excluded.allowed_mime_types;

create table if not exists public.support_attachments (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.support_conversations(id) on delete cascade,
  message_id uuid not null references public.support_messages(id) on delete cascade,
  uploader_id uuid not null references auth.users(id) on delete cascade,
  storage_path text not null unique,
  file_name text not null check (char_length(trim(file_name)) between 1 and 255),
  mime_type text not null,
  file_size bigint not null check (file_size > 0 and file_size <= 10485760),
  created_at timestamptz not null default now()
);

create index if not exists support_attachments_message_idx
  on public.support_attachments(message_id, created_at);
create index if not exists support_attachments_conversation_idx
  on public.support_attachments(conversation_id, created_at);

alter table public.support_attachments enable row level security;

-- Metadata is visible only to the support administrator or the client who owns the chat.
drop policy if exists "support participants can view attachments" on public.support_attachments;
create policy "support participants can view attachments"
on public.support_attachments for select to authenticated
using (
  public.support_is_admin()
  or exists (
    select 1
    from public.support_conversations c
    where c.id = conversation_id
      and c.client_id = auth.uid()
  )
);

-- A sender can create attachment metadata only for their own message in a chat they can send to.
drop policy if exists "support participants can create attachments" on public.support_attachments;
create policy "support participants can create attachments"
on public.support_attachments for insert to authenticated
with check (
  uploader_id = auth.uid()
  and exists (
    select 1
    from public.support_conversations c
    where c.id = conversation_id
      and (
        public.support_is_admin()
        or (c.client_id = auth.uid() and c.status = 'open')
      )
  )
  and exists (
    select 1
    from public.support_messages m
    where m.id = message_id
      and m.conversation_id = conversation_id
      and m.sender_id = auth.uid()
  )
);

-- No browser user can edit or delete attachment metadata through RLS.
drop policy if exists "support participants can update attachments" on public.support_attachments;
drop policy if exists "support participants can delete attachments" on public.support_attachments;

-- Realtime lets both sides receive attachment metadata immediately after upload.
alter table public.support_attachments replica identity full;
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'support_attachments'
  ) then
    alter publication supabase_realtime add table public.support_attachments;
  end if;
end $$;

-- Private Storage object policies.
-- Path format is conversation_id/uploader_id/random-file-name.
drop policy if exists "support users can upload support attachments" on storage.objects;
create policy "support users can upload support attachments"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'support-attachments'
  and split_part(name, '/', 2)::uuid = auth.uid()
  and (
    public.support_is_admin()
    or exists (
      select 1
      from public.support_conversations c
      where c.id = split_part(name, '/', 1)::uuid
        and c.client_id = auth.uid()
        and c.status = 'open'
    )
  )
);

drop policy if exists "support users can read support attachments" on storage.objects;
create policy "support users can read support attachments"
on storage.objects for select to authenticated
using (
  bucket_id = 'support-attachments'
  and (
    public.support_is_admin()
    or exists (
      select 1
      from public.support_conversations c
      where c.id = split_part(name, '/', 1)::uuid
        and c.client_id = auth.uid()
    )
  )
);

-- Browser users do not need update/delete access for support attachments.
drop policy if exists "support users can update support attachments" on storage.objects;
drop policy if exists "support users can delete support attachments" on storage.objects;

-- Helpful verification query (should return the private bucket and attachment table).
select id, name, public, file_size_limit from storage.buckets where id = 'support-attachments';
select column_name, data_type from information_schema.columns
where table_schema = 'public' and table_name = 'support_attachments'
order by ordinal_position;
