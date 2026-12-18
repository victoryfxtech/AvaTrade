-- SmartTrade Phase 30 — Admin Risk, Compliance & Audit Center
-- Secure, admin-only reporting. No service-role key is used in the browser.

create table if not exists public.admin_audit_log (
  id uuid primary key default gen_random_uuid(),
  admin_user_id uuid not null references auth.users(id) on delete cascade,
  action text not null,
  target_type text,
  target_id uuid,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists admin_audit_log_created_at_idx on public.admin_audit_log(created_at desc);
create index if not exists admin_audit_log_admin_user_idx on public.admin_audit_log(admin_user_id);

alter table public.admin_audit_log enable row level security;
drop policy if exists "admins can view audit log" on public.admin_audit_log;
create policy "admins can view audit log" on public.admin_audit_log
  for select to authenticated using (public.support_is_admin());

drop function if exists public.admin_record_audit_event(text,text,uuid,jsonb);
create function public.admin_record_audit_event(
  p_action text,
  p_target_type text default null,
  p_target_id uuid default null,
  p_metadata jsonb default '{}'::jsonb
)
returns uuid
language sql
volatile
security definer
set search_path = public, auth
as $$
  insert into public.admin_audit_log(admin_user_id, action, target_type, target_id, metadata)
  select auth.uid(), trim(p_action), nullif(trim(p_target_type), ''), p_target_id, coalesce(p_metadata, '{}'::jsonb)
  where public.support_is_admin() and nullif(trim(p_action), '') is not null
  returning id;
$$;
revoke all on function public.admin_record_audit_event(text,text,uuid,jsonb) from public;
grant execute on function public.admin_record_audit_event(text,text,uuid,jsonb) to authenticated;

-- Returns a JSON payload to avoid OUT-parameter/return-type conflicts with older functions.
drop function if exists public.admin_get_risk_audit(timestamptz,timestamptz,text,text,integer,integer);
create function public.admin_get_risk_audit(
  p_start timestamptz default null,
  p_end timestamptz default null,
  p_status text default null,
  p_symbol text default null,
  p_limit integer default 100,
  p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = public, auth
as $$
  with filtered as (
    select tx.id, tx.user_id, tx.transaction_type::text as transaction_type,
           tx.amount, tx.currency::text as currency, tx.symbol::text as symbol,
           tx.quantity, tx.status::text as status, tx.description::text as description,
           tx.created_at, u.email::text as email
    from public.transactions tx
    left join auth.users u on u.id = tx.user_id
    where public.support_is_admin()
      and (p_start is null or tx.created_at >= p_start)
      and (p_end is null or tx.created_at < p_end)
      and (nullif(trim(p_status),'') is null or lower(coalesce(tx.status::text,'')) = lower(trim(p_status)))
      and (nullif(trim(p_symbol),'') is null or lower(coalesce(tx.symbol::text,'')) = lower(trim(p_symbol)))
  ),
  summary as (
    select count(*)::bigint as total_transactions,
           coalesce(sum(abs(amount)),0)::numeric as total_volume,
           count(distinct user_id)::bigint as active_clients,
           count(*) filter (where lower(coalesce(transaction_type,'')) = 'buy')::bigint as buy_transactions,
           count(*) filter (where lower(coalesce(transaction_type,'')) = 'sell')::bigint as sell_transactions,
           coalesce(sum(abs(amount)) filter (where lower(coalesce(transaction_type,'')) = 'buy'),0)::numeric as buy_volume,
           coalesce(sum(abs(amount)) filter (where lower(coalesce(transaction_type,'')) = 'sell'),0)::numeric as sell_volume,
           count(*) filter (where lower(coalesce(status,'')) = 'pending')::bigint as pending_transactions,
           count(*) filter (where lower(coalesce(status,'')) in ('failed','rejected','cancelled'))::bigint as flagged_transactions
    from filtered
  ),
  risk as (
    select coalesce(jsonb_agg(x order by x.risk_score desc, x.created_at desc),'[]'::jsonb) as items
    from (
      select f.id, f.user_id, f.email, f.symbol, f.transaction_type, f.amount, f.currency,
             f.status, f.description, f.created_at,
             (case when lower(coalesce(f.status,'')) in ('failed','rejected','cancelled') then 50 else 0 end
              + case when abs(coalesce(f.amount,0)) >= 100000 then 40
                     when abs(coalesce(f.amount,0)) >= 25000 then 25
                     when abs(coalesce(f.amount,0)) >= 10000 then 15 else 0 end
              + case when lower(coalesce(f.description,'')) like '%chargeback%' then 35 else 0 end) as risk_score,
             array_remove(array[
               case when lower(coalesce(f.status,'')) in ('failed','rejected','cancelled') then 'Unsuccessful transaction status' end,
               case when abs(coalesce(f.amount,0)) >= 100000 then 'Very high transaction value'
                    when abs(coalesce(f.amount,0)) >= 25000 then 'High transaction value'
                    when abs(coalesce(f.amount,0)) >= 10000 then 'Elevated transaction value' end,
               case when lower(coalesce(f.description,'')) like '%chargeback%' then 'Chargeback keyword detected' end
             ], null) as reasons
      from filtered f
      where lower(coalesce(f.status,'')) in ('failed','rejected','cancelled')
         or abs(coalesce(f.amount,0)) >= 10000
         or lower(coalesce(f.description,'')) like '%chargeback%'
      order by risk_score desc, f.created_at desc
      limit least(greatest(coalesce(p_limit,100),1),1000)
      offset greatest(coalesce(p_offset,0),0)
    ) x
  ),
  audit as (
    select coalesce(jsonb_agg(x order by x.created_at desc),'[]'::jsonb) as items
    from (
      select l.id, l.admin_user_id, u.email::text as admin_email, l.action, l.target_type,
             l.target_id, l.metadata, l.created_at
      from public.admin_audit_log l
      left join auth.users u on u.id = l.admin_user_id
      where public.support_is_admin()
        and (p_start is null or l.created_at >= p_start)
        and (p_end is null or l.created_at < p_end)
      order by l.created_at desc
      limit least(greatest(coalesce(p_limit,100),1),1000)
      offset greatest(coalesce(p_offset,0),0)
    ) x
  )
  select jsonb_build_object(
    'summary', coalesce((select to_jsonb(summary) from summary), '{}'::jsonb),
    'risk_items', (select items from risk),
    'audit_items', (select items from audit),
    'generated_at', now()
  )
  where public.support_is_admin();
$$;
revoke all on function public.admin_get_risk_audit(timestamptz,timestamptz,text,text,integer,integer) from public;
grant execute on function public.admin_get_risk_audit(timestamptz,timestamptz,text,text,integer,integer) to authenticated;

comment on function public.admin_get_risk_audit(timestamptz,timestamptz,text,text,integer,integer)
is 'SmartTrade admin-only risk, compliance and audit reporting; protected by support_is_admin().';
