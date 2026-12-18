-- SmartTrade Phase 28 — Secure Admin Trading & Transaction Operations
-- FIX: drop any pre-existing function with the same input signature first.
-- This avoids PostgreSQL error 42P13 when an existing function has a
-- different OUT/return type.
-- Run once in Supabase SQL Editor before using admin-trading.html.
-- No service-role key is used in the browser.

-- The Phase 28 frontend expects this exact table return shape.
-- DROP is safe here because this is a new admin reporting RPC and the
-- frontend does not depend on the previous incompatible definition.
drop function if exists public.admin_list_transactions(
  text,
  text,
  text,
  text,
  timestamptz,
  timestamptz,
  integer,
  integer
);

create function public.admin_list_transactions(
  p_search text default null,
  p_transaction_type text default null,
  p_status text default null,
  p_symbol text default null,
  p_start timestamptz default null,
  p_end timestamptz default null,
  p_limit integer default 500,
  p_offset integer default 0
)
returns table (
  id uuid,
  user_id uuid,
  email text,
  transaction_type text,
  amount numeric,
  currency text,
  symbol text,
  quantity numeric,
  status text,
  description text,
  created_at timestamptz,
  total_count bigint
)
language sql
stable
security definer
set search_path = public, auth
as $$
  select
    tx.id,
    tx.user_id,
    u.email::text,
    tx.transaction_type::text,
    tx.amount,
    tx.currency::text,
    tx.symbol::text,
    tx.quantity,
    tx.status::text,
    tx.description::text,
    tx.created_at,
    count(*) over()::bigint as total_count
  from public.transactions tx
  left join auth.users u on u.id = tx.user_id
  where public.support_is_admin()
    and (
      nullif(trim(p_search), '') is null
      or lower(coalesce(u.email::text, '')) like '%' || lower(trim(p_search)) || '%'
      or tx.user_id::text ilike '%' || trim(p_search) || '%'
      or lower(coalesce(tx.symbol::text, '')) like '%' || lower(trim(p_search)) || '%'
    )
    and (
      nullif(trim(p_transaction_type), '') is null
      or lower(coalesce(tx.transaction_type::text, '')) = lower(trim(p_transaction_type))
    )
    and (
      nullif(trim(p_status), '') is null
      or lower(coalesce(tx.status::text, '')) = lower(trim(p_status))
    )
    and (
      nullif(trim(p_symbol), '') is null
      or lower(coalesce(tx.symbol::text, '')) = lower(trim(p_symbol))
    )
    and (p_start is null or tx.created_at >= p_start)
    and (p_end is null or tx.created_at < p_end)
  order by tx.created_at desc, tx.id desc
  limit least(greatest(coalesce(p_limit, 500), 1), 1000)
  offset greatest(coalesce(p_offset, 0), 0);
$$;

revoke all on function public.admin_list_transactions(text,text,text,text,timestamptz,timestamptz,integer,integer) from public;
grant execute on function public.admin_list_transactions(text,text,text,text,timestamptz,timestamptz,integer,integer) to authenticated;

comment on function public.admin_list_transactions(text,text,text,text,timestamptz,timestamptz,integer,integer)
is 'SmartTrade admin-only transaction operations query; protected by support_is_admin().';
