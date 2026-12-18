-- SmartTrade Phase 29 — Secure Admin Analytics & Reporting
-- Run once in Supabase SQL Editor.
-- No service-role key is used in the browser.

drop function if exists public.admin_get_analytics(timestamptz, timestamptz);

create function public.admin_get_analytics(
  p_start timestamptz default null,
  p_end timestamptz default null
)
returns jsonb
language sql
stable
security definer
set search_path = public, auth
as $$
  with filtered as (
    select
      tx.id,
      tx.user_id,
      lower(coalesce(tx.transaction_type::text,'')) as transaction_type,
      coalesce(tx.amount,0)::numeric as amount,
      tx.symbol::text as symbol,
      lower(coalesce(tx.status::text,'')) as status,
      tx.created_at
    from public.transactions tx
    where public.support_is_admin()
      and (p_start is null or tx.created_at >= p_start)
      and (p_end is null or tx.created_at < p_end)
  ),
  summary as (
    select
      count(*)::bigint as total_transactions,
      coalesce(sum(amount),0)::numeric as total_volume,
      coalesce(sum(amount) filter (where transaction_type='buy'),0)::numeric as buy_volume,
      coalesce(sum(amount) filter (where transaction_type='sell'),0)::numeric as sell_volume,
      count(distinct user_id)::bigint as active_clients,
      count(*) filter (where status='completed')::bigint as completed_count,
      count(*) filter (where status='pending')::bigint as pending_count,
      count(*) filter (where status='cancelled')::bigint as cancelled_count
    from filtered
  ),
  daily as (
    select
      to_char(date_trunc('day', created_at), 'YYYY-MM-DD') as day,
      count(*)::bigint as transactions,
      coalesce(sum(amount),0)::numeric as volume,
      coalesce(sum(amount) filter (where transaction_type='buy'),0)::numeric as buy_volume,
      coalesce(sum(amount) filter (where transaction_type='sell'),0)::numeric as sell_volume
    from filtered
    group by 1
    order by 1
  ),
  symbols as (
    select
      coalesce(nullif(trim(symbol),''),'Unknown') as symbol,
      count(*)::bigint as transactions,
      coalesce(sum(amount),0)::numeric as volume
    from filtered
    group by 1
    order by volume desc, transactions desc, symbol
    limit 8
  )
  select jsonb_build_object(
    'summary', (select to_jsonb(summary) from summary),
    'daily', coalesce((select jsonb_agg(to_jsonb(daily) order by day) from daily), '[]'::jsonb),
    'symbols', coalesce((select jsonb_agg(to_jsonb(symbols) order by volume desc, transactions desc, symbol) from symbols), '[]'::jsonb)
  )
  where public.support_is_admin();
$$;

revoke all on function public.admin_get_analytics(timestamptz, timestamptz) from public;
grant execute on function public.admin_get_analytics(timestamptz, timestamptz) to authenticated;

comment on function public.admin_get_analytics(timestamptz, timestamptz)
is 'SmartTrade admin-only analytics summary and reporting data; protected by support_is_admin().';
