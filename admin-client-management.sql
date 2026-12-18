-- SmartTrade Phase 27 — Secure Admin Client & Account Management
-- Run once in Supabase SQL Editor.
-- This migration adds admin-only SECURITY DEFINER RPCs. No service-role key is used in the browser.

create or replace function public.admin_list_clients()
returns table (
  user_id uuid,
  email text,
  created_at timestamptz,
  last_sign_in_at timestamptz,
  account_type text,
  currency text,
  balance numeric,
  available_balance numeric,
  account_status text,
  transaction_count bigint,
  last_transaction_at timestamptz
)
language sql
stable
security definer
set search_path = public, auth
as $$
  select
    u.id as user_id,
    u.email::text,
    u.created_at,
    u.last_sign_in_at,
    a.account_type::text,
    a.currency::text,
    a.balance,
    a.available_balance,
    a.status::text as account_status,
    coalesce(t.transaction_count, 0)::bigint,
    t.last_transaction_at
  from auth.users u
  left join lateral (
    select a1.*
    from public.accounts a1
    where a1.user_id = u.id
      and a1.account_type = 'demo'
    order by a1.id
    limit 1
  ) a on true
  left join lateral (
    select count(*)::bigint as transaction_count, max(created_at) as last_transaction_at
    from public.transactions tx
    where tx.user_id = u.id
  ) t on true
  where public.support_is_admin()
  order by coalesce(t.last_transaction_at, u.created_at) desc, u.created_at desc;
$$;

revoke all on function public.admin_list_clients() from public;
grant execute on function public.admin_list_clients() to authenticated;

create or replace function public.admin_get_client_details(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, auth
as $$
declare
  result jsonb;
begin
  if not public.support_is_admin() then
    raise exception 'administrator access required';
  end if;

  if p_user_id is null then
    raise exception 'client user id is required';
  end if;

  select jsonb_build_object(
    'client', jsonb_build_object(
      'user_id', u.id,
      'email', u.email,
      'created_at', u.created_at,
      'last_sign_in_at', u.last_sign_in_at
    ),
    'account', case when a.id is null then null else jsonb_build_object(
      'id', a.id,
      'account_type', a.account_type,
      'currency', a.currency,
      'balance', a.balance,
      'available_balance', a.available_balance,
      'status', a.status
    ) end,
    'transactions', coalesce((
      select jsonb_agg(x order by x.created_at desc)
      from (
        select tx.id, tx.transaction_type, tx.amount, tx.currency, tx.symbol,
               tx.quantity, tx.status, tx.description, tx.created_at
        from public.transactions tx
        where tx.user_id = p_user_id
        order by tx.created_at desc
        limit 100
      ) x
    ), '[]'::jsonb),
    'transaction_count', (select count(*) from public.transactions tx where tx.user_id = p_user_id),
    'last_transaction_at', (select max(tx.created_at) from public.transactions tx where tx.user_id = p_user_id)
  )
  into result
  from auth.users u
  left join lateral (
    select a1.*
    from public.accounts a1
    where a1.user_id = u.id
      and a1.account_type = 'demo'
    order by a1.id
    limit 1
  ) a on true
  where u.id = p_user_id;

  if result is null then
    raise exception 'client not found';
  end if;

  return result;
end;
$$;

revoke all on function public.admin_get_client_details(uuid) from public;
grant execute on function public.admin_get_client_details(uuid) to authenticated;

comment on function public.admin_list_clients() is 'SmartTrade admin-only client/account summary; protected by support_is_admin().';
comment on function public.admin_get_client_details(uuid) is 'SmartTrade admin-only client/account detail; protected by support_is_admin().';
