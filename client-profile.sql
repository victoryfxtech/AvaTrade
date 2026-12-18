-- SmartTrade Phase 35 — Advanced Client Profile & Identity Center
-- Client-scoped profile data. No service-role key is used in the browser.

drop table if exists public.client_profiles cascade;
create table public.client_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text check (char_length(coalesce(display_name,'')) <= 60),
  phone text check (char_length(coalesce(phone,'')) <= 30),
  country text check (char_length(coalesce(country,'')) <= 80),
  timezone text check (char_length(coalesce(timezone,'')) <= 80),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.client_profiles enable row level security;

create policy "clients can view own profile"
on public.client_profiles for select to authenticated
using (user_id = auth.uid());

create policy "clients can insert own profile"
on public.client_profiles for insert to authenticated
with check (user_id = auth.uid());

create policy "clients can update own profile"
on public.client_profiles for update to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid());

drop function if exists public.client_get_identity();
create function public.client_get_identity()
returns jsonb
language sql
stable
security definer
set search_path = public, auth
as $$
  select jsonb_build_object(
    'user', (
      select jsonb_build_object(
        'user_id', u.id,
        'email', u.email,
        'created_at', u.created_at,
        'last_sign_in_at', u.last_sign_in_at,
        'email_confirmed_at', u.email_confirmed_at
      )
      from auth.users u where u.id = auth.uid()
    ),
    'profile', coalesce((select to_jsonb(p) - 'user_id' from public.client_profiles p where p.user_id = auth.uid()), '{}'::jsonb),
    'generated_at', now()
  )
  where auth.uid() is not null;
$$;

revoke all on function public.client_get_identity() from public;
grant execute on function public.client_get_identity() to authenticated;

drop function if exists public.client_update_identity(text,text,text,text);
create function public.client_update_identity(
  p_display_name text default null,
  p_phone text default null,
  p_country text default null,
  p_timezone text default null
)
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
    raise exception 'authenticated user required';
  end if;
  insert into public.client_profiles(user_id, display_name, phone, country, timezone, updated_at)
  values (
    auth.uid(),
    nullif(trim(p_display_name), ''),
    nullif(trim(p_phone), ''),
    nullif(trim(p_country), ''),
    nullif(trim(p_timezone), ''),
    now()
  )
  on conflict (user_id) do update set
    display_name = excluded.display_name,
    phone = excluded.phone,
    country = excluded.country,
    timezone = excluded.timezone,
    updated_at = now();

  perform public.admin_record_audit_event(
    'client_profile_updated', 'user', auth.uid(),
    jsonb_build_object('source','client_identity_center')
  );

  select jsonb_build_object(
    'display_name', p.display_name,
    'phone', p.phone,
    'country', p.country,
    'timezone', p.timezone,
    'updated_at', p.updated_at
  ) into result
  from public.client_profiles p where p.user_id = auth.uid();
  return result;
end;
$$;

revoke all on function public.client_update_identity(text,text,text,text) from public;
grant execute on function public.client_update_identity(text,text,text,text) to authenticated;

comment on table public.client_profiles is 'SmartTrade client identity/profile fields; each user can access only their own row.';
comment on function public.client_get_identity() is 'SmartTrade client identity center read function; scoped to auth.uid().';
comment on function public.client_update_identity(text,text,text,text) is 'SmartTrade client identity update function; scoped to auth.uid().';
