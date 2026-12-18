-- SmartTrade Phase 72 — Live Order Intent & Execution Queue
-- Safety boundary: this release accepts authenticated live order intents and
-- validates the user's live wallet, but DOES NOT execute trades, match orders,
-- reserve customer funds, or broadcast to an exchange. An approved execution
-- adapter must be connected before any order is marked filled.

begin;

create table if not exists public.live_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  symbol text not null,
  base_asset text not null,
  quote_asset text not null,
  side text not null check (side in ('buy','sell')),
  order_type text not null check (order_type in ('market','limit')),
  quantity numeric(38,18) not null check (quantity > 0),
  limit_price numeric(38,18),
  reference_price numeric(38,18),
  estimated_quote numeric(38,18),
  status text not null default 'pending_execution'
    check (status in ('pending_execution','submitted','partially_filled','filled','cancelled','rejected')),
  client_note text,
  execution_reference text,
  execution_txid text,
  admin_note text,
  requested_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  submitted_at timestamptz,
  filled_at timestamptz,
  cancelled_at timestamptz,
  rejected_at timestamptz,
  created_at timestamptz not null default now(),
  check ((order_type='limit') = (limit_price is not null)),
  check (limit_price is null or limit_price > 0),
  check (reference_price is null or reference_price > 0),
  check (estimated_quote is null or estimated_quote > 0),
  check (execution_txid is null or length(btrim(execution_txid)) between 8 and 255)
);

create index if not exists live_orders_user_requested_idx on public.live_orders(user_id, requested_at desc);
create index if not exists live_orders_status_requested_idx on public.live_orders(status, requested_at asc);
create unique index if not exists live_orders_execution_txid_unique_idx
  on public.live_orders(lower(btrim(execution_txid))) where execution_txid is not null;

alter table public.live_orders enable row level security;
revoke all on public.live_orders from anon, authenticated;

create or replace function public.client_place_live_order_intent(
  p_symbol text,
  p_side text,
  p_order_type text,
  p_quantity numeric,
  p_limit_price numeric default null,
  p_reference_price numeric default null,
  p_client_note text default null
)
returns public.live_orders
language plpgsql security definer set search_path=public,auth
as $$
declare
  v_symbol text := upper(btrim(coalesce(p_symbol,'')));
  v_side text := lower(btrim(coalesce(p_side,'')));
  v_type text := lower(btrim(coalesce(p_order_type,'')));
  v_qty numeric := p_quantity;
  v_limit numeric := p_limit_price;
  v_ref numeric := p_reference_price;
  v_note text := nullif(left(btrim(coalesce(p_client_note,'')),1000),'');
  v_base text;
  v_quote text;
  v_wallet public.live_wallets;
  v_order public.live_orders;
  v_est numeric;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if v_symbol not in ('BTC/USDT','ETH/USDT') then
    raise exception 'Live spot trading currently supports BTC/USDT and ETH/USDT only';
  end if;
  if v_side not in ('buy','sell') then raise exception 'Invalid order side'; end if;
  if v_type not in ('market','limit') then raise exception 'Invalid order type'; end if;
  if v_qty is null or v_qty <= 0 then raise exception 'Quantity must be greater than zero'; end if;
  if v_type='limit' and (v_limit is null or v_limit <= 0) then raise exception 'Limit price is required'; end if;
  if v_type='market' and (v_ref is null or v_ref <= 0) then raise exception 'Reference market price is required'; end if;

  v_base:=split_part(v_symbol,'/',1);
  v_quote:=split_part(v_symbol,'/',2);
  v_est:=v_qty*coalesce(v_limit,v_ref);

  if v_side='buy' then
    select * into v_wallet from public.live_wallets where user_id=auth.uid() and asset=v_quote for update;
    if not found then raise exception 'No live % wallet exists',v_quote; end if;
    if v_wallet.status <> 'active' then raise exception 'Live wallet is frozen'; end if;
    if v_wallet.available_balance < v_est then raise exception 'Insufficient available % balance for this order',v_quote; end if;
  else
    select * into v_wallet from public.live_wallets where user_id=auth.uid() and asset=v_base for update;
    if not found then raise exception 'No live % wallet exists',v_base; end if;
    if v_wallet.status <> 'active' then raise exception 'Live wallet is frozen'; end if;
    if v_wallet.available_balance < v_qty then raise exception 'Insufficient available % balance for this order',v_base; end if;
  end if;

  insert into public.live_orders(user_id,symbol,base_asset,quote_asset,side,order_type,quantity,limit_price,reference_price,estimated_quote,client_note)
  values(auth.uid(),v_symbol,v_base,v_quote,v_side,v_type,v_qty,v_limit,v_ref,v_est,v_note)
  returning * into v_order;
  return v_order;
end;
$$;
revoke all on function public.client_place_live_order_intent(text,text,text,numeric,numeric,numeric,text) from public,anon,authenticated;
grant execute on function public.client_place_live_order_intent(text,text,text,numeric,numeric,numeric,text) to authenticated;

create or replace function public.client_list_live_orders(p_limit integer default 50)
returns table(
  id uuid,symbol text,base_asset text,quote_asset text,side text,order_type text,quantity numeric,
  limit_price numeric,reference_price numeric,estimated_quote numeric,status text,client_note text,
  execution_reference text,execution_txid text,admin_note text,requested_at timestamptz,updated_at timestamptz,
  submitted_at timestamptz,filled_at timestamptz,cancelled_at timestamptz,rejected_at timestamptz
)
language sql stable security definer set search_path=public,auth
as $$
  select id,symbol,base_asset,quote_asset,side,order_type,quantity,limit_price,reference_price,estimated_quote,status,client_note,
         execution_reference,execution_txid,admin_note,requested_at,updated_at,submitted_at,filled_at,cancelled_at,rejected_at
  from public.live_orders where user_id=auth.uid()
  order by requested_at desc limit greatest(1,least(coalesce(p_limit,50),100));
$$;
revoke all on function public.client_list_live_orders(integer) from public,anon,authenticated;
grant execute on function public.client_list_live_orders(integer) to authenticated;

create or replace function public.client_cancel_live_order(p_order_id uuid)
returns public.live_orders
language plpgsql security definer set search_path=public,auth
as $$
declare v_o public.live_orders;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_o from public.live_orders where id=p_order_id and user_id=auth.uid() for update;
  if not found then raise exception 'Order not found'; end if;
  if v_o.status <> 'pending_execution' then raise exception 'Only pending execution orders can be cancelled'; end if;
  update public.live_orders set status='cancelled',cancelled_at=now(),updated_at=now() where id=v_o.id returning * into v_o;
  return v_o;
end;
$$;
revoke all on function public.client_cancel_live_order(uuid) from public,anon,authenticated;
grant execute on function public.client_cancel_live_order(uuid) to authenticated;

create or replace function public.admin_list_live_orders(p_limit integer default 100)
returns table(
  id uuid,user_id uuid,client_email text,symbol text,side text,order_type text,quantity numeric,
  limit_price numeric,reference_price numeric,estimated_quote numeric,status text,client_note text,
  execution_reference text,execution_txid text,admin_note text,requested_at timestamptz,updated_at timestamptz
)
language sql stable security definer set search_path=public,auth
as $$
  select o.id,o.user_id,u.email::text,o.symbol,o.side,o.order_type,o.quantity,o.limit_price,o.reference_price,o.estimated_quote,o.status,
         o.client_note,o.execution_reference,o.execution_txid,o.admin_note,o.requested_at,o.updated_at
  from public.live_orders o join auth.users u on u.id=o.user_id
  where public.support_is_admin()
  order by o.requested_at asc limit greatest(1,least(coalesce(p_limit,100),500));
$$;
revoke all on function public.admin_list_live_orders(integer) from public,anon,authenticated;
grant execute on function public.admin_list_live_orders(integer) to authenticated;

create or replace function public.admin_review_live_order(
  p_order_id uuid,
  p_status text,
  p_execution_reference text default null,
  p_execution_txid text default null,
  p_admin_note text default null
)
returns public.live_orders
language plpgsql security definer set search_path=public,auth
as $$
declare
  v_o public.live_orders;
  v_status text:=lower(btrim(coalesce(p_status,'')));
  v_ref text:=nullif(left(btrim(coalesce(p_execution_reference,'')),255),'');
  v_tx text:=nullif(btrim(coalesce(p_execution_txid,'')),'');
  v_note text:=nullif(left(btrim(coalesce(p_admin_note,'')),1000),'');
begin
  if auth.uid() is null or not public.support_is_admin() then raise exception 'Administrator access required'; end if;
  if v_status not in ('submitted','rejected') then raise exception 'Only submission or rejection is supported in this release'; end if;
  select * into v_o from public.live_orders where id=p_order_id for update;
  if not found then raise exception 'Order not found'; end if;
  if v_o.status <> 'pending_execution' then raise exception 'Only pending execution orders can be reviewed'; end if;
  if v_status='submitted' and v_ref is null then raise exception 'Execution reference is required'; end if;
  if v_status='rejected' and v_note is null then raise exception 'Rejection note is required'; end if;

  update public.live_orders set
    status=v_status,
    execution_reference=case when v_status='submitted' then v_ref else execution_reference end,
    execution_txid=case when v_status='submitted' then v_tx else execution_txid end,
    admin_note=v_note,
    submitted_at=case when v_status='submitted' then now() else submitted_at end,
    rejected_at=case when v_status='rejected' then now() else rejected_at end,
    updated_at=now()
  where id=v_o.id returning * into v_o;
  return v_o;
end;
$$;
revoke all on function public.admin_review_live_order(uuid,text,text,text,text) from public,anon,authenticated;
grant execute on function public.admin_review_live_order(uuid,text,text,text,text) to authenticated;

comment on table public.live_orders is 'SmartTrade Phase 72 live order intents. No execution or customer-fund movement occurs until an approved execution adapter is connected.';
comment on function public.client_place_live_order_intent(text,text,text,numeric,numeric,numeric,text) is 'Validates an authenticated client live spot order against live-wallet availability and records a pending execution intent without moving funds.';
comment on function public.client_cancel_live_order(uuid) is 'Cancels a client order intent before execution submission. No funds are released because this release does not reserve funds.';
comment on function public.admin_review_live_order(uuid,text,text,text,text) is 'Admin queue transition for live order intents. Submitted/rejected only; it does not execute trades or settle balances.';

commit;
