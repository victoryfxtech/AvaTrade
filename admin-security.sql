-- SmartTrade Phase 31 — Admin User, Role & Security Control Center
-- Secure admin-only RPCs. No service-role key is used in the browser.

-- Read-only admin directory + security posture.
drop function if exists public.admin_get_security_center();
create function public.admin_get_security_center()
returns jsonb
language sql
stable
security definer
set search_path = public, auth
as $$
  select jsonb_build_object(
    'current_admin', (
      select jsonb_build_object('user_id', u.id, 'email', u.email, 'created_at', u.created_at, 'last_sign_in_at', u.last_sign_in_at)
      from auth.users u
      where u.id = auth.uid()
    ),
    'admins', coalesce((
      select jsonb_agg(x order by x.created_at asc)
      from (
        select u.id as user_id, u.email, u.created_at, u.last_sign_in_at,
               sa.created_at as admin_since
        from public.support_admins sa
        join auth.users u on u.id = sa.user_id
        order by sa.created_at asc
      ) x
    ), '[]'::jsonb),
    'recent_audit', coalesce((
      select jsonb_agg(x order by x.created_at desc)
      from (
        select l.id, l.admin_user_id, u.email as admin_email, l.action, l.target_type,
               l.target_id, l.metadata, l.created_at
        from public.admin_audit_log l
        left join auth.users u on u.id = l.admin_user_id
        order by l.created_at desc
        limit 50
      ) x
    ), '[]'::jsonb),
    'security', jsonb_build_object(
      'admin_count', (select count(*) from public.support_admins),
      'audit_event_count', (select count(*) from public.admin_audit_log),
      'authenticated_users', (select count(*) from auth.users),
      'generated_at', now()
    )
  )
  where public.support_is_admin();
$$;
revoke all on function public.admin_get_security_center() from public;
grant execute on function public.admin_get_security_center() to authenticated;

-- Admin role management is protected server-side. An admin cannot remove their own access.
drop function if exists public.admin_set_admin_role(uuid,boolean);
create function public.admin_set_admin_role(
  p_user_id uuid,
  p_enabled boolean
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, auth
as $$
declare
  target_email text;
  result jsonb;
begin
  if not public.support_is_admin() then
    raise exception 'administrator access required';
  end if;
  if p_user_id is null then
    raise exception 'user id is required';
  end if;
  if p_user_id = auth.uid() and not coalesce(p_enabled, false) then
    raise exception 'you cannot remove your own administrator access';
  end if;
  select email into target_email from auth.users where id = p_user_id;
  if target_email is null then
    raise exception 'user not found';
  end if;

  if coalesce(p_enabled, false) then
    insert into public.support_admins(user_id) values (p_user_id) on conflict (user_id) do nothing;
  else
    delete from public.support_admins where user_id = p_user_id;
  end if;

  perform public.admin_record_audit_event(
    case when p_enabled then 'admin_role_granted' else 'admin_role_revoked' end,
    'user', p_user_id,
    jsonb_build_object('target_email', target_email, 'enabled', p_enabled)
  );

  select jsonb_build_object('user_id', p_user_id, 'email', target_email, 'admin', p_enabled) into result;
  return result;
end;
$$;
revoke all on function public.admin_set_admin_role(uuid,boolean) from public;
grant execute on function public.admin_set_admin_role(uuid,boolean) to authenticated;

-- Lightweight user lookup for an admin choosing a user to promote. Returns only safe directory fields.
drop function if exists public.admin_search_users(text,integer);
create function public.admin_search_users(
  p_search text default null,
  p_limit integer default 25
)
returns jsonb
language sql
stable
security definer
set search_path = public, auth
as $$
  select coalesce(jsonb_agg(x order by x.created_at desc), '[]'::jsonb)
  from (
    select u.id as user_id, u.email, u.created_at, u.last_sign_in_at,
           exists(select 1 from public.support_admins sa where sa.user_id = u.id) as is_admin
    from auth.users u
    where public.support_is_admin()
      and (
        nullif(trim(p_search),'') is null
        or lower(coalesce(u.email,'')) like '%' || lower(trim(p_search)) || '%'
        or u.id::text ilike '%' || trim(p_search) || '%'
      )
    order by u.created_at desc
    limit least(greatest(coalesce(p_limit,25),1),100)
  ) x;
$$;
revoke all on function public.admin_search_users(text,integer) from public;
grant execute on function public.admin_search_users(text,integer) to authenticated;

comment on function public.admin_get_security_center() is 'SmartTrade admin-only security center data; protected by support_is_admin().';
comment on function public.admin_set_admin_role(uuid,boolean) is 'SmartTrade admin-only role management; protected by support_is_admin() and self-lockout prevention.';
comment on function public.admin_search_users(text,integer) is 'SmartTrade admin-only user lookup for security administration.';
