-- SmartTrade Phase 33 — Advanced Client Notification & Alert Preferences
-- Server-side, user-scoped notification preferences. No service-role key is used in the browser.

create table if not exists public.notification_preferences (
  user_id uuid primary key references auth.users(id) on delete cascade,
  order_notifications boolean not null default true,
  support_notifications boolean not null default true,
  security_notifications boolean not null default true,
  system_notifications boolean not null default true,
  market_notifications boolean not null default true,
  general_notifications boolean not null default true,
  updated_at timestamptz not null default now()
);

alter table public.notification_preferences enable row level security;

drop policy if exists "clients can view their notification preferences" on public.notification_preferences;
create policy "clients can view their notification preferences"
on public.notification_preferences for select to authenticated
using (user_id = auth.uid());

drop policy if exists "clients can update their notification preferences" on public.notification_preferences;
create policy "clients can update their notification preferences"
on public.notification_preferences for update to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid());

-- Return the signed-in client's preferences, creating defaults on first use.
drop function if exists public.client_get_notification_preferences();
create function public.client_get_notification_preferences()
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, auth
as $$
declare
  result jsonb;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;

  insert into public.notification_preferences(user_id)
  values (auth.uid())
  on conflict (user_id) do nothing;

  select jsonb_build_object(
    'order_notifications', p.order_notifications,
    'support_notifications', p.support_notifications,
    'security_notifications', p.security_notifications,
    'system_notifications', p.system_notifications,
    'market_notifications', p.market_notifications,
    'general_notifications', p.general_notifications,
    'updated_at', p.updated_at
  ) into result
  from public.notification_preferences p
  where p.user_id = auth.uid();

  return result;
end;
$$;
revoke all on function public.client_get_notification_preferences() from public;
grant execute on function public.client_get_notification_preferences() to authenticated;

-- Update only the supported preference keys for the signed-in client.
drop function if exists public.client_update_notification_preferences(jsonb);
create function public.client_update_notification_preferences(p_preferences jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, auth
as $$
declare
  result jsonb;
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;

  insert into public.notification_preferences(user_id)
  values (auth.uid())
  on conflict (user_id) do nothing;

  update public.notification_preferences
  set
    order_notifications = case when p_preferences ? 'order_notifications' then coalesce((p_preferences->>'order_notifications')::boolean, order_notifications) else order_notifications end,
    support_notifications = case when p_preferences ? 'support_notifications' then coalesce((p_preferences->>'support_notifications')::boolean, support_notifications) else support_notifications end,
    security_notifications = case when p_preferences ? 'security_notifications' then coalesce((p_preferences->>'security_notifications')::boolean, security_notifications) else security_notifications end,
    system_notifications = case when p_preferences ? 'system_notifications' then coalesce((p_preferences->>'system_notifications')::boolean, system_notifications) else system_notifications end,
    market_notifications = case when p_preferences ? 'market_notifications' then coalesce((p_preferences->>'market_notifications')::boolean, market_notifications) else market_notifications end,
    general_notifications = case when p_preferences ? 'general_notifications' then coalesce((p_preferences->>'general_notifications')::boolean, general_notifications) else general_notifications end,
    updated_at = now()
  where user_id = auth.uid();

  select jsonb_build_object(
    'order_notifications', order_notifications,
    'support_notifications', support_notifications,
    'security_notifications', security_notifications,
    'system_notifications', system_notifications,
    'market_notifications', market_notifications,
    'general_notifications', general_notifications,
    'updated_at', updated_at
  ) into result
  from public.notification_preferences
  where user_id = auth.uid();

  return result;
end;
$$;
revoke all on function public.client_update_notification_preferences(jsonb) from public;
grant execute on function public.client_update_notification_preferences(jsonb) to authenticated;

-- Admin: aggregated preference adoption for the notification center.
drop function if exists public.admin_get_notification_preference_summary();
create function public.admin_get_notification_preference_summary()
returns jsonb
language sql
stable
security definer
set search_path = public, auth
as $$
  select jsonb_build_object(
    'users_with_preferences', (select count(*) from public.notification_preferences),
    'total_authenticated_users', (select count(*) from auth.users),
    'orders_enabled', (select count(*) from public.notification_preferences where order_notifications),
    'support_enabled', (select count(*) from public.notification_preferences where support_notifications),
    'security_enabled', (select count(*) from public.notification_preferences where security_notifications),
    'system_enabled', (select count(*) from public.notification_preferences where system_notifications),
    'market_enabled', (select count(*) from public.notification_preferences where market_notifications),
    'general_enabled', (select count(*) from public.notification_preferences where general_notifications),
    'generated_at', now()
  )
  where public.support_is_admin();
$$;
revoke all on function public.admin_get_notification_preference_summary() from public;
grant execute on function public.admin_get_notification_preference_summary() to authenticated;

comment on table public.notification_preferences is 'SmartTrade per-user notification visibility preferences.';
comment on function public.client_get_notification_preferences() is 'Returns notification preferences for the authenticated client.';
comment on function public.client_update_notification_preferences(jsonb) is 'Updates supported notification preferences for the authenticated client.';
comment on function public.admin_get_notification_preference_summary() is 'Admin-only aggregate notification preference adoption summary.';
