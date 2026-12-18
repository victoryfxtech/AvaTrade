-- SmartTrade Phase 36 — Advanced Client Account & Verification Center
-- Client-scoped verification status and secure verification requests.

create table if not exists public.client_verification_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled')),
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists client_verification_requests_user_idx
  on public.client_verification_requests(user_id, created_at desc);

alter table public.client_verification_requests enable row level security;

drop policy if exists "clients can view own verification requests" on public.client_verification_requests;
create policy "clients can view own verification requests"
on public.client_verification_requests for select
to authenticated
using (user_id = auth.uid() or public.support_is_admin());

drop policy if exists "clients can create own verification request" on public.client_verification_requests;
create policy "clients can create own verification request"
on public.client_verification_requests for insert
to authenticated
with check (user_id = auth.uid());

drop policy if exists "admins can update verification requests" on public.client_verification_requests;
create policy "admins can update verification requests"
on public.client_verification_requests for update
to authenticated
using (public.support_is_admin())
with check (public.support_is_admin());

drop function if exists public.client_get_verification_center();
create function public.client_get_verification_center()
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
        'email_confirmed_at', u.email_confirmed_at,
        'created_at', u.created_at
      ) from auth.users u where u.id = auth.uid()
    ),
    'profile', coalesce((
      select jsonb_build_object(
        'display_name', p.display_name,
        'phone', p.phone,
        'country', p.country,
        'timezone', p.timezone,
        'updated_at', p.updated_at
      ) from public.client_profiles p where p.user_id = auth.uid()
    ), '{}'::jsonb),
    'requests', coalesce((
      select jsonb_agg(x order by x.created_at desc)
      from (
        select id, status, note, created_at, updated_at
        from public.client_verification_requests
        where user_id = auth.uid()
        order by created_at desc
        limit 10
      ) x
    ), '[]'::jsonb),
    'generated_at', now()
  )
  where auth.uid() is not null;
$$;
revoke all on function public.client_get_verification_center() from public;
grant execute on function public.client_get_verification_center() to authenticated;

drop function if exists public.client_request_verification(text);
create function public.client_request_verification(p_note text default null)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, auth
as $$
declare
  existing_status text;
  new_id uuid;
  result jsonb;
begin
  if auth.uid() is null then
    raise exception 'authenticated user required';
  end if;

  select status into existing_status
  from public.client_verification_requests
  where user_id = auth.uid() and status = 'pending'
  order by created_at desc limit 1;

  if existing_status is not null then
    raise exception 'a verification request is already pending';
  end if;

  insert into public.client_verification_requests(user_id, status, note)
  values (auth.uid(), 'pending', nullif(left(trim(coalesce(p_note,'')), 500), ''))
  returning id into new_id;

  select jsonb_build_object(
    'id', r.id,
    'status', r.status,
    'note', r.note,
    'created_at', r.created_at
  ) into result
  from public.client_verification_requests r where r.id = new_id;

  return result;
end;
$$;
revoke all on function public.client_request_verification(text) from public;
grant execute on function public.client_request_verification(text) to authenticated;

comment on table public.client_verification_requests is 'SmartTrade client verification requests; clients can create/view their own and admins can review/update.';
comment on function public.client_get_verification_center() is 'SmartTrade client verification center read function scoped to auth.uid().';
comment on function public.client_request_verification(text) is 'SmartTrade client verification request creation function scoped to auth.uid().';
