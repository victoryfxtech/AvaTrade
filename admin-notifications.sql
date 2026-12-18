-- SmartTrade Phase 32 — Secure Admin Notification & Announcement Center
-- Server-side client notifications. No service-role key is used in the browser.

create table if not exists public.user_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  message text not null,
  type text not null default 'general',
  metadata jsonb not null default '{}'::jsonb,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  read_at timestamptz
);

create index if not exists user_notifications_user_created_idx
  on public.user_notifications(user_id, created_at desc);
create index if not exists user_notifications_created_idx
  on public.user_notifications(created_at desc);

alter table public.user_notifications enable row level security;

drop policy if exists "clients can view their notifications" on public.user_notifications;
create policy "clients can view their notifications"
on public.user_notifications for select to authenticated
using (user_id = auth.uid());

drop policy if exists "clients can update their notifications" on public.user_notifications;
create policy "clients can update their notifications"
on public.user_notifications for update to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid());

drop policy if exists "clients can delete their notifications" on public.user_notifications;
create policy "clients can delete their notifications"
on public.user_notifications for delete to authenticated
using (user_id = auth.uid());

-- Client: latest server-side notifications.
drop function if exists public.client_list_notifications(integer);
create function public.client_list_notifications(p_limit integer default 50)
returns jsonb
language sql
stable
security definer
set search_path = public, auth
as $$
  select coalesce(jsonb_agg(x order by x.created_at desc), '[]'::jsonb)
  from (
    select n.id, n.title, n.message, n.type, n.metadata, n.created_at, n.read_at
    from public.user_notifications n
    where n.user_id = auth.uid()
    order by n.created_at desc
    limit least(greatest(coalesce(p_limit,50),1),100)
  ) x;
$$;
revoke all on function public.client_list_notifications(integer) from public;
grant execute on function public.client_list_notifications(integer) to authenticated;

-- Client: mark one notification read.
drop function if exists public.client_mark_notification_read(uuid);
create function public.client_mark_notification_read(p_notification_id uuid)
returns boolean
language sql
volatile
security definer
set search_path = public, auth
as $$
  update public.user_notifications
  set read_at = coalesce(read_at, now())
  where id = p_notification_id and user_id = auth.uid()
  returning true;
$$;
revoke all on function public.client_mark_notification_read(uuid) from public;
grant execute on function public.client_mark_notification_read(uuid) to authenticated;

-- Client: mark all their notifications read.
drop function if exists public.client_mark_all_notifications_read();
create function public.client_mark_all_notifications_read()
returns integer
language sql
volatile
security definer
set search_path = public, auth
as $$
  with changed as (
    update public.user_notifications
    set read_at = now()
    where user_id = auth.uid() and read_at is null
    returning id
  )
  select count(*)::integer from changed;
$$;
revoke all on function public.client_mark_all_notifications_read() from public;
grant execute on function public.client_mark_all_notifications_read() to authenticated;

-- Client: clear their server-side notifications.
drop function if exists public.client_clear_notifications();
create function public.client_clear_notifications()
returns integer
language sql
volatile
security definer
set search_path = public, auth
as $$
  with removed as (
    delete from public.user_notifications
    where user_id = auth.uid()
    returning id
  )
  select count(*)::integer from removed;
$$;
revoke all on function public.client_clear_notifications() from public;
grant execute on function public.client_clear_notifications() to authenticated;

-- Admin: notification center summary + latest announcements.
drop function if exists public.admin_get_notification_center();
create function public.admin_get_notification_center()
returns jsonb
language sql
stable
security definer
set search_path = public, auth
as $$
  select jsonb_build_object(
    'summary', jsonb_build_object(
      'total', (select count(*) from public.user_notifications),
      'unread', (select count(*) from public.user_notifications where read_at is null),
      'recipients', (select count(distinct user_id) from public.user_notifications),
      'generated_at', now()
    ),
    'recent', coalesce((
      select jsonb_agg(x order by x.created_at desc)
      from (
        select n.id, n.user_id, u.email, n.title, n.message, n.type,
               n.created_at, n.read_at, n.metadata, n.created_by
        from public.user_notifications n
        left join auth.users u on u.id = n.user_id
        order by n.created_at desc
        limit 100
      ) x
    ), '[]'::jsonb)
  )
  where public.support_is_admin();
$$;
revoke all on function public.admin_get_notification_center() from public;
grant execute on function public.admin_get_notification_center() to authenticated;

-- Admin: send to one user or broadcast to all authenticated users.
drop function if exists public.admin_send_notification(text,text,text,uuid,boolean);
create function public.admin_send_notification(
  p_title text,
  p_message text,
  p_type text default 'general',
  p_recipient_user_id uuid default null,
  p_broadcast boolean default false
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, auth
as $$
declare
  target_count integer := 0;
  normalized_type text;
  normalized_title text;
  normalized_message text;
begin
  if not public.support_is_admin() then
    raise exception 'administrator access required';
  end if;

  normalized_title := nullif(trim(coalesce(p_title,'')), '');
  normalized_message := nullif(trim(coalesce(p_message,'')), '');
  normalized_type := lower(nullif(trim(coalesce(p_type,'general')), ''));

  if normalized_title is null then raise exception 'title is required'; end if;
  if normalized_message is null then raise exception 'message is required'; end if;
  if length(normalized_title) > 120 then raise exception 'title is too long (max 120 characters)'; end if;
  if length(normalized_message) > 2000 then raise exception 'message is too long (max 2000 characters)'; end if;
  if normalized_type not in ('general','orders','support','security','market','system') then
    normalized_type := 'general';
  end if;
  if not coalesce(p_broadcast,false) and p_recipient_user_id is null then
    raise exception 'choose a recipient or enable broadcast';
  end if;
  if coalesce(p_broadcast,false) and p_recipient_user_id is not null then
    raise exception 'choose either one recipient or broadcast, not both';
  end if;

  if coalesce(p_broadcast,false) then
    insert into public.user_notifications(user_id,title,message,type,created_by,metadata)
    select u.id, normalized_title, normalized_message, normalized_type, auth.uid(),
           jsonb_build_object('source','admin_notification_center','broadcast',true)
    from auth.users u;
    get diagnostics target_count = row_count;
  else
    if not exists(select 1 from auth.users u where u.id = p_recipient_user_id) then
      raise exception 'recipient user not found';
    end if;
    insert into public.user_notifications(user_id,title,message,type,created_by,metadata)
    values (p_recipient_user_id, normalized_title, normalized_message, normalized_type, auth.uid(),
            jsonb_build_object('source','admin_notification_center','broadcast',false));
    target_count := 1;
  end if;

  perform public.admin_record_audit_event(
    case when coalesce(p_broadcast,false) then 'notification_broadcast_sent' else 'notification_sent' end,
    'notification', null,
    jsonb_build_object('title',normalized_title,'type',normalized_type,'recipient_count',target_count,'broadcast',coalesce(p_broadcast,false))
  );

  return jsonb_build_object('sent',true,'recipient_count',target_count,'broadcast',coalesce(p_broadcast,false));
end;
$$;
revoke all on function public.admin_send_notification(text,text,text,uuid,boolean) from public;
grant execute on function public.admin_send_notification(text,text,text,uuid,boolean) to authenticated;

comment on table public.user_notifications is 'SmartTrade server-side client notification inbox; writes are controlled by SECURITY DEFINER RPCs.';
comment on function public.admin_send_notification(text,text,text,uuid,boolean) is 'SmartTrade admin-only notification delivery; protected by support_is_admin().';
comment on function public.admin_get_notification_center() is 'SmartTrade admin-only notification center data; protected by support_is_admin().';
