-- SmartTrade Phase 73 — Controlled Spot Execution & Atomic Settlement
-- IMPORTANT: This is an internal controlled execution engine. It does NOT
-- connect to an external exchange, broker, blockchain, or private key.
-- Customer live-wallet balances are moved only by the atomic RPCs below.

begin;

-- ---------- Wallet reservation support ----------
alter table public.live_wallets
  add column if not exists reserved_balance numeric(38,18) not null default 0;

update public.live_wallets set reserved_balance = 0 where reserved_balance is null;

-- Preserve Phase 70 withdrawal reservations when introducing the unified reserved_balance field.
update public.live_wallets lw
set reserved_balance = coalesce((select sum(w.total_debit) from public.live_withdrawals w where w.wallet_id=lw.id and w.status in ('pending','approved')),0);

alter table public.live_wallets drop constraint if exists live_wallets_available_balance_check;
alter table public.live_wallets drop constraint if exists live_wallets_reserved_balance_check;
alter table public.live_wallets
  add constraint live_wallets_reserved_balance_check check (reserved_balance >= 0);
alter table public.live_wallets
  add constraint live_wallets_balance_components_check
  check (available_balance + reserved_balance = balance);

-- Phase 69/70 ledger constraint migration.
alter table public.live_wallet_ledger drop constraint if exists live_wallet_ledger_entry_type_check;
alter table public.live_wallet_ledger
  add constraint live_wallet_ledger_entry_type_check
  check (entry_type in (
    'deposit_credit','adjustment',
    'withdrawal_reserved','withdrawal_released','withdrawal_completed',
    'order_reserved','order_released',
    'trade_debit','trade_credit','trade_fee'
  ));

-- Client wallet read now exposes reserved funds explicitly.
-- PostgreSQL cannot change an existing function's OUT-parameter row type
-- with CREATE OR REPLACE, so remove the older Phase 69/70 signature first.
drop function if exists public.client_list_live_wallets();

create function public.client_list_live_wallets()
returns table(asset text,balance numeric,available_balance numeric,reserved_balance numeric,status text,updated_at timestamptz)
language sql stable security definer set search_path=public,auth
as $$
  select asset,balance,available_balance,reserved_balance,status,updated_at
  from public.live_wallets where user_id=auth.uid() order by asset;
$$;
revoke all on function public.client_list_live_wallets() from public,anon,authenticated;
grant execute on function public.client_list_live_wallets() to authenticated;

-- ---------- Order accounting fields ----------
alter table public.live_orders
  add column if not exists reserved_asset text,
  add column if not exists reserved_amount numeric(38,18),
  add column if not exists filled_quantity numeric(38,18) not null default 0,
  add column if not exists average_fill_price numeric(38,18),
  add column if not exists fee_paid numeric(38,18) not null default 0,
  add column if not exists fee_asset text,
  add column if not exists execution_mode text not null default 'controlled_internal';

alter table public.live_orders drop constraint if exists live_orders_reserved_amount_check;
alter table public.live_orders
  add constraint live_orders_reserved_amount_check check (reserved_amount is null or reserved_amount >= 0);
alter table public.live_orders drop constraint if exists live_orders_filled_quantity_check;
alter table public.live_orders
  add constraint live_orders_filled_quantity_check check (filled_quantity >= 0 and filled_quantity <= quantity);

-- ---------- Fill ledger ----------
create table if not exists public.live_trade_fills (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.live_orders(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  symbol text not null,
  side text not null check (side in ('buy','sell')),
  quantity numeric(38,18) not null check (quantity > 0),
  price numeric(38,18) not null check (price > 0),
  gross_quote numeric(38,18) not null check (gross_quote > 0),
  fee numeric(38,18) not null default 0 check (fee >= 0),
  fee_asset text,
  execution_reference text not null,
  execution_txid text,
  execution_mode text not null default 'controlled_internal',
  created_by uuid references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);
create index if not exists live_trade_fills_order_created_idx on public.live_trade_fills(order_id, created_at desc);
create index if not exists live_trade_fills_user_created_idx on public.live_trade_fills(user_id, created_at desc);
create unique index if not exists live_trade_fills_execution_reference_unique_idx
  on public.live_trade_fills(lower(btrim(execution_reference)));

alter table public.live_trade_fills enable row level security;
revoke all on public.live_trade_fills from anon, authenticated;

-- ---------- Patch Phase 70 withdrawal lifecycle to use reserved_balance ----------
create or replace function public.client_request_live_withdrawal(
  p_asset text,p_network text,p_destination_address text,p_amount numeric,p_fee numeric default 0,p_client_note text default null
)
returns public.live_withdrawals
language plpgsql security definer set search_path=public,auth
as $$
declare v_asset text:=upper(btrim(coalesce(p_asset,''))); v_network text:=btrim(coalesce(p_network,'')); v_address text:=btrim(coalesce(p_destination_address,'')); v_amount numeric:=p_amount; v_fee numeric:=coalesce(p_fee,0); v_total numeric; v_wallet public.live_wallets; v_row public.live_withdrawals;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if v_asset not in ('USDT','BTC','ETH') then raise exception 'Unsupported withdrawal asset'; end if;
 if v_amount is null or v_amount<=0 then raise exception 'Withdrawal amount must be greater than zero'; end if;
 if v_fee<0 then raise exception 'Withdrawal fee cannot be negative'; end if;
 if length(v_address)<8 then raise exception 'Destination address is required'; end if;
 if v_asset='USDT' and v_network not in ('TRC20','ERC20') then raise exception 'Invalid USDT network'; end if;
 if v_asset='BTC' and v_network<>'Bitcoin' then raise exception 'Invalid BTC network'; end if;
 if v_asset='ETH' and v_network<>'Ethereum / ERC20' then raise exception 'Invalid ETH network'; end if;
 v_total:=v_amount+v_fee;
 select * into v_wallet from public.live_wallets where user_id=auth.uid() and asset=v_asset for update;
 if not found then raise exception 'No live wallet exists for %',v_asset; end if;
 if v_wallet.status<>'active' then raise exception 'Wallet is frozen'; end if;
 if v_wallet.available_balance<v_total then raise exception 'Insufficient available balance'; end if;
 update public.live_wallets set available_balance=available_balance-v_total,reserved_balance=reserved_balance+v_total,updated_at=now() where id=v_wallet.id;
 insert into public.live_withdrawals(user_id,wallet_id,asset,network,destination_address,amount,fee,client_note) values(auth.uid(),v_wallet.id,v_asset,v_network,v_address,v_amount,v_fee,nullif(left(btrim(coalesce(p_client_note,'')),1000),'')) returning * into v_row;
 insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,withdrawal_id,reference,description,metadata,created_by)
 values(v_wallet.id,auth.uid(),v_asset,'withdrawal_reserved',v_total,v_wallet.balance,v_wallet.available_balance-v_total,v_row.id,'WDR-'||replace(v_row.id::text,'-',''),'Withdrawal amount reserved',jsonb_build_object('network',v_network,'destination_address',v_address,'amount',v_amount,'fee',v_fee),auth.uid());
 return v_row;
end;
$$;
revoke all on function public.client_request_live_withdrawal(text,text,text,numeric,numeric,text) from public,anon,authenticated;
grant execute on function public.client_request_live_withdrawal(text,text,text,numeric,numeric,text) to authenticated;

create or replace function public.admin_review_live_withdrawal(p_withdrawal_id uuid,p_status text,p_admin_note text default null,p_txid text default null)
returns public.live_withdrawals
language plpgsql security definer set search_path=public,auth
as $$
declare v_w public.live_withdrawals; v_wallet public.live_wallets; v_old text; v_status text:=lower(btrim(coalesce(p_status,''))); v_note text:=nullif(left(btrim(coalesce(p_admin_note,'')),1000),''); v_txid text:=nullif(btrim(coalesce(p_txid,'')),''); v_available numeric; v_balance numeric;
begin
 if auth.uid() is null or not public.support_is_admin() then raise exception 'Administrator access required'; end if;
 select * into v_w from public.live_withdrawals where id=p_withdrawal_id for update; if not found then raise exception 'Withdrawal not found'; end if;
 v_old:=v_w.status; select * into v_wallet from public.live_wallets where id=v_w.wallet_id for update; if not found then raise exception 'Wallet not found'; end if;
 if v_status not in ('approved','rejected','completed') then raise exception 'Invalid withdrawal review status'; end if;
 if v_status='approved' then if v_old<>'pending' or v_note is null then raise exception 'Only pending withdrawals can be approved and a note is required'; end if;
 elsif v_status='rejected' then if v_old<>'pending' or v_note is null then raise exception 'Only pending withdrawals can be rejected and a note is required'; end if;
 elsif v_status='completed' then if v_old<>'approved' or v_txid is null or v_note is null then raise exception 'Only approved withdrawals can be completed with txid and settlement note'; end if; if v_wallet.balance<v_w.total_debit then raise exception 'Wallet balance cannot cover settlement'; end if; end if;
 if v_status='rejected' then
   update public.live_wallets set available_balance=available_balance+v_w.total_debit,reserved_balance=reserved_balance-v_w.total_debit,updated_at=now() where id=v_wallet.id;
   v_available:=v_wallet.available_balance+v_w.total_debit;
   insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,withdrawal_id,reference,description,metadata,created_by) values(v_wallet.id,v_w.user_id,v_w.asset,'withdrawal_released',v_w.total_debit,v_wallet.balance,v_available,v_w.id,'WDR-RELEASE-'||replace(v_w.id::text,'-',''),'Rejected withdrawal reservation released',jsonb_build_object('reason',v_note),auth.uid());
 elsif v_status='completed' then
   update public.live_wallets set balance=balance-v_w.total_debit,reserved_balance=reserved_balance-v_w.total_debit,updated_at=now() where id=v_wallet.id;
   v_balance:=v_wallet.balance-v_w.total_debit; v_available:=v_wallet.available_balance;
   insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,withdrawal_id,reference,description,metadata,created_by) values(v_wallet.id,v_w.user_id,v_w.asset,'withdrawal_completed',v_w.total_debit,v_balance,v_available,v_w.id,'WDR-COMPLETE-'||replace(v_w.id::text,'-',''),'Withdrawal settled on blockchain',jsonb_build_object('network',v_w.network,'destination_address',v_w.destination_address,'txid',v_txid,'amount',v_w.amount,'fee',v_w.fee),auth.uid());
 end if;
 update public.live_withdrawals set status=v_status,txid=case when v_status='completed' then v_txid else txid end,admin_note=v_note,reviewed_by=auth.uid(),reviewed_at=now(),completed_at=case when v_status='completed' then now() else completed_at end,updated_at=now() where id=v_w.id returning * into v_w;
 return v_w;
end;
$$;
revoke all on function public.admin_review_live_withdrawal(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.admin_review_live_withdrawal(uuid,text,text,text) to authenticated;

-- ---------- Client order placement: reserve funds atomically ----------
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
  v_base text; v_quote text;
  v_wallet public.live_wallets;
  v_order public.live_orders;
  v_price numeric;
  v_reserve numeric;
  v_fee_rate numeric := 0.001; -- 10 bps reservation buffer for controlled execution.
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if v_symbol not in ('BTC/USDT','ETH/USDT') then raise exception 'Live spot trading currently supports BTC/USDT and ETH/USDT only'; end if;
  if v_side not in ('buy','sell') then raise exception 'Invalid order side'; end if;
  if v_type not in ('market','limit') then raise exception 'Invalid order type'; end if;
  if v_qty is null or v_qty <= 0 then raise exception 'Quantity must be greater than zero'; end if;
  if v_type='limit' and (v_limit is null or v_limit <= 0) then raise exception 'Limit price is required'; end if;
  if v_type='market' and (v_ref is null or v_ref <= 0) then raise exception 'Reference market price is required'; end if;

  v_base:=split_part(v_symbol,'/',1); v_quote:=split_part(v_symbol,'/',2);
  v_price:=coalesce(v_limit,v_ref);
  v_reserve:=case when v_side='buy' then v_qty*v_price*(1+v_fee_rate) else v_qty end;

  -- Serialize all live order accounting for this user/pair.
  perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||':'||v_symbol,0));

  select * into v_wallet
  from public.live_wallets
  where user_id=auth.uid() and asset=case when v_side='buy' then v_quote else v_base end
  for update;
  if not found then raise exception 'No live % wallet exists', case when v_side='buy' then v_quote else v_base end; end if;
  if v_wallet.status <> 'active' then raise exception 'Live wallet is frozen'; end if;
  if v_wallet.available_balance < v_reserve then
    raise exception 'Insufficient available % balance for this order', v_wallet.asset;
  end if;

  insert into public.live_orders(
    user_id,symbol,base_asset,quote_asset,side,order_type,quantity,limit_price,reference_price,
    estimated_quote,client_note,reserved_asset,reserved_amount,execution_mode
  ) values (
    auth.uid(),v_symbol,v_base,v_quote,v_side,v_type,v_qty,v_limit,v_ref,v_qty*v_price,v_note,
    v_wallet.asset,v_reserve,'controlled_internal'
  ) returning * into v_order;

  update public.live_wallets
  set available_balance=available_balance-v_reserve,
      reserved_balance=reserved_balance+v_reserve,
      updated_at=now()
  where id=v_wallet.id;

  insert into public.live_wallet_ledger(
    wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,
    reference,description,metadata,created_by
  ) values (
    v_wallet.id,auth.uid(),v_wallet.asset,'order_reserved',v_reserve,
    v_wallet.balance,v_wallet.available_balance-v_reserve,
    'order:'||v_order.id,'Live order funds reserved',
    jsonb_build_object('order_id',v_order.id,'reserved_amount',v_reserve),auth.uid()
  );

  return v_order;
end;
$$;
revoke all on function public.client_place_live_order_intent(text,text,text,numeric,numeric,numeric,text) from public,anon,authenticated;
grant execute on function public.client_place_live_order_intent(text,text,text,numeric,numeric,numeric,text) to authenticated;

-- ---------- Client cancellation: release remaining reservation ----------
create or replace function public.client_cancel_live_order(p_order_id uuid)
returns public.live_orders
language plpgsql security definer set search_path=public,auth
as $$
declare v_o public.live_orders; v_w public.live_wallets; v_release numeric;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_o from public.live_orders where id=p_order_id and user_id=auth.uid() for update;
  if not found then raise exception 'Order not found'; end if;
  if v_o.status not in ('pending_execution','submitted','partially_filled') then raise exception 'Order cannot be cancelled in its current state'; end if;
  perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||':'||v_o.symbol,0));
  v_release:=coalesce(v_o.reserved_amount,0);
  if v_release > 0 then
    select * into v_w from public.live_wallets where user_id=auth.uid() and asset=v_o.reserved_asset for update;
    if not found then raise exception 'Reserved wallet not found'; end if;
    update public.live_wallets set available_balance=available_balance+v_release,reserved_balance=reserved_balance-v_release,updated_at=now() where id=v_w.id;
    insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,reference,description,metadata,created_by)
    values(v_w.id,auth.uid(),v_w.asset,'order_released',v_release,v_w.balance,v_w.available_balance+v_release,'order:'||v_o.id,'Live order reservation released',jsonb_build_object('order_id',v_o.id),auth.uid());
  end if;
  update public.live_orders set status='cancelled',reserved_amount=0,cancelled_at=now(),updated_at=now() where id=v_o.id returning * into v_o;
  return v_o;
end;
$$;
revoke all on function public.client_cancel_live_order(uuid) from public,anon,authenticated;
grant execute on function public.client_cancel_live_order(uuid) to authenticated;

-- ---------- Admin queue review: submission keeps reservation; rejection releases it ----------
create or replace function public.admin_review_live_order(
  p_order_id uuid,p_status text,p_execution_reference text default null,p_execution_txid text default null,p_admin_note text default null
)
returns public.live_orders
language plpgsql security definer set search_path=public,auth
as $$
declare o public.live_orders; v_status text:=lower(btrim(coalesce(p_status,''))); v_ref text:=nullif(left(btrim(coalesce(p_execution_reference,'')),255),''); v_tx text:=nullif(btrim(coalesce(p_execution_txid,'')),''); v_note text:=nullif(left(btrim(coalesce(p_admin_note,'')),1000),''); w public.live_wallets; v_release numeric;
begin
 if auth.uid() is null or not public.support_is_admin() then raise exception 'Administrator access required'; end if;
 select * into o from public.live_orders where id=p_order_id for update; if not found then raise exception 'Order not found'; end if;
 if o.status<>'pending_execution' then raise exception 'Only pending execution orders can be reviewed'; end if;
 if v_status not in ('submitted','rejected') then raise exception 'Only submission or rejection is supported'; end if;
 if v_status='submitted' and v_ref is null then raise exception 'Execution reference is required'; end if;
 if v_status='rejected' and v_note is null then raise exception 'Rejection note is required'; end if;
 if v_status='rejected' then
   perform pg_advisory_xact_lock(hashtextextended(o.user_id::text||':'||o.symbol,0));
   v_release:=coalesce(o.reserved_amount,0);
   if v_release>0 then
     select * into w from public.live_wallets where user_id=o.user_id and asset=o.reserved_asset for update; if not found then raise exception 'Reserved wallet not found'; end if;
     update public.live_wallets set available_balance=available_balance+v_release,reserved_balance=reserved_balance-v_release,updated_at=now() where id=w.id;
     insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,reference,description,metadata,created_by) values(w.id,o.user_id,w.asset,'order_released',v_release,w.balance,w.available_balance+v_release,'order:'||o.id,'Rejected live order reservation released',jsonb_build_object('order_id',o.id,'reason','admin_rejected'),auth.uid());
   end if;
 end if;
 update public.live_orders set status=v_status,reserved_amount=case when v_status='rejected' then 0 else reserved_amount end,execution_reference=case when v_status='submitted' then v_ref else execution_reference end,execution_txid=case when v_status='submitted' then v_tx else execution_txid end,admin_note=v_note,submitted_at=case when v_status='submitted' then now() else submitted_at end,rejected_at=case when v_status='rejected' then now() else rejected_at end,updated_at=now() where id=o.id returning * into o;
 return o;
end;
$$;
revoke all on function public.admin_review_live_order(uuid,text,text,text,text) from public,anon,authenticated;
grant execute on function public.admin_review_live_order(uuid,text,text,text,text) to authenticated;

-- ---------- Admin execution: one atomic fill + settlement ----------
create or replace function public.admin_execute_live_order(
  p_order_id uuid,
  p_fill_quantity numeric,
  p_execution_price numeric,
  p_execution_reference text,
  p_fee_bps numeric default 10,
  p_execution_txid text default null,
  p_admin_note text default null
)
returns public.live_trade_fills
language plpgsql security definer set search_path=public,auth
as $$
declare
  o public.live_orders; bw public.live_wallets; qw public.live_wallets;
  f public.live_trade_fills;
  v_qty numeric:=p_fill_quantity; v_price numeric:=p_execution_price; v_fee_bps numeric:=coalesce(p_fee_bps,10);
  v_gross numeric; v_fee numeric; v_required numeric; v_remaining numeric; v_new_filled numeric;
  v_new_avg numeric; v_ref text:=nullif(left(btrim(coalesce(p_execution_reference,'')),255),'');
  v_tx text:=nullif(btrim(coalesce(p_execution_txid,'')),'');
  v_note text:=nullif(left(btrim(coalesce(p_admin_note,'')),1000),'');
begin
  if auth.uid() is null or not public.support_is_admin() then raise exception 'Administrator access required'; end if;
  if v_qty is null or v_qty <= 0 then raise exception 'Fill quantity must be greater than zero'; end if;
  if v_price is null or v_price <= 0 then raise exception 'Execution price must be greater than zero'; end if;
  if v_ref is null then raise exception 'Execution reference is required'; end if;
  if v_fee_bps < 0 or v_fee_bps > 1000 then raise exception 'Fee must be between 0 and 1000 bps'; end if;

  select * into o from public.live_orders where id=p_order_id for update;
  if not found then raise exception 'Order not found'; end if;
  if o.status not in ('submitted','partially_filled') then raise exception 'Order is not executable in its current state'; end if;
  v_remaining:=o.quantity-o.filled_quantity;
  if v_qty > v_remaining then raise exception 'Fill quantity exceeds remaining order quantity'; end if;
  if o.order_type='limit' and ((o.side='buy' and v_price>o.limit_price) or (o.side='sell' and v_price<o.limit_price)) then
    raise exception 'Execution price does not satisfy the limit price';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(o.user_id::text||':'||o.symbol,0));

  -- Lock both wallets in deterministic asset order to avoid cross-order deadlocks.
  if o.base_asset < o.quote_asset then
    select * into bw from public.live_wallets where user_id=o.user_id and asset=o.base_asset for update;
    select * into qw from public.live_wallets where user_id=o.user_id and asset=o.quote_asset for update;
  else
    select * into qw from public.live_wallets where user_id=o.user_id and asset=o.quote_asset for update;
    select * into bw from public.live_wallets where user_id=o.user_id and asset=o.base_asset for update;
  end if;
  if bw.id is null or qw.id is null then raise exception 'Required live trading wallets are missing'; end if;
  if bw.status<>'active' or qw.status<>'active' then raise exception 'A live trading wallet is frozen'; end if;

  v_gross:=v_qty*v_price;
  v_fee:=v_gross*v_fee_bps/10000;
  if o.side='buy' then
    v_required:=v_gross+v_fee;
    if coalesce(o.reserved_amount,0) < v_required then raise exception 'Reserved quote balance is insufficient for this fill'; end if;
    update public.live_wallets set balance=balance-v_required,reserved_balance=reserved_balance-v_required,updated_at=now() where id=qw.id;
    update public.live_wallets set balance=balance+v_qty,available_balance=available_balance+v_qty,updated_at=now() where id=bw.id;
    insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,reference,description,metadata,created_by)
    values(qw.id,o.user_id,qw.asset,'trade_debit',v_required,qw.balance-v_required,qw.available_balance,'fill:'||v_ref,'Spot purchase quote debit',jsonb_build_object('order_id',o.id,'fill_quantity',v_qty,'price',v_price),auth.uid());
    if v_fee>0 then
      insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,reference,description,metadata,created_by)
      values(qw.id,o.user_id,qw.asset,'trade_fee',v_fee,qw.balance-v_required,qw.available_balance,'fill:'||v_ref,'Spot trading fee (quote asset)',jsonb_build_object('order_id',o.id,'fee_bps',v_fee_bps),auth.uid());
    end if;
    insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,reference,description,metadata,created_by)
    values(bw.id,o.user_id,bw.asset,'trade_credit',v_qty,bw.balance+v_qty,bw.available_balance+v_qty,'fill:'||v_ref,'Spot purchase base-asset credit',jsonb_build_object('order_id',o.id,'price',v_price),auth.uid());
  else
    if coalesce(o.reserved_amount,0) < v_qty then raise exception 'Reserved base balance is insufficient for this fill'; end if;
    if qw.status<>'active' then raise exception 'Quote wallet is frozen'; end if;
    update public.live_wallets set balance=balance-v_qty,reserved_balance=reserved_balance-v_qty,updated_at=now() where id=bw.id;
    update public.live_wallets set balance=balance+(v_gross-v_fee),available_balance=available_balance+(v_gross-v_fee),updated_at=now() where id=qw.id;
    insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,reference,description,metadata,created_by)
    values(bw.id,o.user_id,bw.asset,'trade_debit',v_qty,bw.balance-v_qty,bw.available_balance,'fill:'||v_ref,'Spot sale base-asset debit',jsonb_build_object('order_id',o.id,'price',v_price),auth.uid());
    insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,reference,description,metadata,created_by)
    values(qw.id,o.user_id,qw.asset,'trade_credit',v_gross-v_fee,qw.balance+(v_gross-v_fee),qw.available_balance+(v_gross-v_fee),'fill:'||v_ref,'Spot sale quote-asset credit net of fee',jsonb_build_object('order_id',o.id,'price',v_price),auth.uid());
    if v_fee>0 then
      insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,reference,description,metadata,created_by)
      values(qw.id,o.user_id,qw.asset,'trade_fee',v_fee,qw.balance+(v_gross-v_fee),qw.available_balance+(v_gross-v_fee),'fill:'||v_ref,'Spot trading fee (quote asset)',jsonb_build_object('order_id',o.id,'fee_bps',v_fee_bps),auth.uid());
    end if;
  end if;

  v_new_filled:=o.filled_quantity+v_qty;
  v_new_avg:=case when v_new_filled>0 then ((coalesce(o.average_fill_price,0)*o.filled_quantity)+(v_price*v_qty))/v_new_filled else v_price end;
  insert into public.live_trade_fills(order_id,user_id,symbol,side,quantity,price,gross_quote,fee,fee_asset,execution_reference,execution_txid,execution_mode,created_by)
  values(o.id,o.user_id,o.symbol,o.side,v_qty,v_price,v_gross,v_fee,o.quote_asset,v_ref,v_tx,'controlled_internal',auth.uid()) returning * into f;

  update public.live_orders set
    status=case when v_new_filled=o.quantity then 'filled' else 'partially_filled' end,
    filled_quantity=v_new_filled,
    average_fill_price=v_new_avg,
    fee_paid=fee_paid+v_fee,
    fee_asset=o.quote_asset,
    reserved_amount=greatest(0,coalesce(reserved_amount,0)-case when o.side='buy' then v_required else v_qty end),
    execution_reference=v_ref, execution_txid=coalesce(v_tx,execution_txid), admin_note=v_note,
    submitted_at=coalesce(submitted_at,now()), filled_at=case when v_new_filled=o.quantity then now() else filled_at end,
    updated_at=now()
  where id=o.id;

  return f;
exception when unique_violation then
  raise exception 'Execution reference already used; duplicate fill rejected safely';
end;
$$;
revoke all on function public.admin_execute_live_order(uuid,numeric,numeric,text,numeric,text,text) from public,anon,authenticated;
grant execute on function public.admin_execute_live_order(uuid,numeric,numeric,text,numeric,text,text) to authenticated;

-- ---------- Admin reject/cancel: release remaining reservation ----------
create or replace function public.admin_release_live_order(
  p_order_id uuid,
  p_status text,
  p_admin_note text
)
returns public.live_orders
language plpgsql security definer set search_path=public,auth
as $$
declare o public.live_orders; w public.live_wallets; v_status text:=lower(btrim(coalesce(p_status,''))); v_release numeric;
begin
  if auth.uid() is null or not public.support_is_admin() then raise exception 'Administrator access required'; end if;
  if v_status not in ('rejected','cancelled') then raise exception 'Status must be rejected or cancelled'; end if;
  if nullif(btrim(coalesce(p_admin_note,'')),'') is null then raise exception 'Admin note is required'; end if;
  select * into o from public.live_orders where id=p_order_id for update;
  if not found then raise exception 'Order not found'; end if;
  if o.status not in ('pending_execution','submitted','partially_filled') then raise exception 'Order cannot be released in its current state'; end if;
  perform pg_advisory_xact_lock(hashtextextended(o.user_id::text||':'||o.symbol,0));
  v_release:=coalesce(o.reserved_amount,0);
  if v_release>0 then
    select * into w from public.live_wallets where user_id=o.user_id and asset=o.reserved_asset for update;
    if not found then raise exception 'Reserved wallet not found'; end if;
    update public.live_wallets set available_balance=available_balance+v_release,reserved_balance=reserved_balance-v_release,updated_at=now() where id=w.id;
    insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,reference,description,metadata,created_by)
    values(w.id,o.user_id,w.asset,'order_released',v_release,w.balance,w.available_balance+v_release,'order:'||o.id,'Live order reservation released by admin',jsonb_build_object('order_id',o.id,'reason',v_status),auth.uid());
  end if;
  update public.live_orders set status=v_status,reserved_amount=0,admin_note=left(btrim(p_admin_note),1000),rejected_at=case when v_status='rejected' then now() else rejected_at end,cancelled_at=case when v_status='cancelled' then now() else cancelled_at end,updated_at=now() where id=o.id returning * into o;
  return o;
end;
$$;
revoke all on function public.admin_release_live_order(uuid,text,text) from public,anon,authenticated;
grant execute on function public.admin_release_live_order(uuid,text,text) to authenticated;

-- ---------- Read APIs ----------
create or replace function public.client_list_live_orders(p_limit integer default 50)
returns table(
 id uuid,symbol text,base_asset text,quote_asset text,side text,order_type text,quantity numeric,
 limit_price numeric,reference_price numeric,estimated_quote numeric,status text,client_note text,
 execution_reference text,execution_txid text,admin_note text,requested_at timestamptz,updated_at timestamptz,
 submitted_at timestamptz,filled_at timestamptz,cancelled_at timestamptz,rejected_at timestamptz,
 reserved_asset text,reserved_amount numeric,filled_quantity numeric,average_fill_price numeric,fee_paid numeric,fee_asset text,execution_mode text
)
language sql stable security definer set search_path=public,auth
as $$
 select id,symbol,base_asset,quote_asset,side,order_type,quantity,limit_price,reference_price,estimated_quote,status,client_note,
 execution_reference,execution_txid,admin_note,requested_at,updated_at,submitted_at,filled_at,cancelled_at,rejected_at,
 reserved_asset,reserved_amount,filled_quantity,average_fill_price,fee_paid,fee_asset,execution_mode
 from public.live_orders where user_id=auth.uid() order by requested_at desc limit greatest(1,least(coalesce(p_limit,50),100));
$$;
revoke all on function public.client_list_live_orders(integer) from public,anon,authenticated;
grant execute on function public.client_list_live_orders(integer) to authenticated;

create or replace function public.client_list_live_trade_fills(p_limit integer default 100)
returns table(id uuid,order_id uuid,symbol text,side text,quantity numeric,price numeric,gross_quote numeric,fee numeric,fee_asset text,execution_reference text,execution_txid text,execution_mode text,created_at timestamptz)
language sql stable security definer set search_path=public,auth
as $$
 select id,order_id,symbol,side,quantity,price,gross_quote,fee,fee_asset,execution_reference,execution_txid,execution_mode,created_at
 from public.live_trade_fills where user_id=auth.uid() order by created_at desc limit greatest(1,least(coalesce(p_limit,100),500));
$$;
revoke all on function public.client_list_live_trade_fills(integer) from public,anon,authenticated;
grant execute on function public.client_list_live_trade_fills(integer) to authenticated;

create or replace function public.admin_list_live_orders(p_limit integer default 100)
returns table(
 id uuid,user_id uuid,client_email text,symbol text,side text,order_type text,quantity numeric,limit_price numeric,
 reference_price numeric,estimated_quote numeric,status text,client_note text,execution_reference text,execution_txid text,
 admin_note text,requested_at timestamptz,updated_at timestamptz,reserved_asset text,reserved_amount numeric,
 filled_quantity numeric,average_fill_price numeric,fee_paid numeric,fee_asset text,execution_mode text
)
language sql stable security definer set search_path=public,auth
as $$
 select o.id,o.user_id,u.email::text,o.symbol,o.side,o.order_type,o.quantity,o.limit_price,o.reference_price,o.estimated_quote,o.status,
 o.client_note,o.execution_reference,o.execution_txid,o.admin_note,o.requested_at,o.updated_at,o.reserved_asset,o.reserved_amount,
 o.filled_quantity,o.average_fill_price,o.fee_paid,o.fee_asset,o.execution_mode
 from public.live_orders o join auth.users u on u.id=o.user_id
 where public.support_is_admin() order by o.requested_at asc limit greatest(1,least(coalesce(p_limit,100),500));
$$;
revoke all on function public.admin_list_live_orders(integer) from public,anon,authenticated;
grant execute on function public.admin_list_live_orders(integer) to authenticated;

create or replace function public.admin_list_live_trade_fills(p_limit integer default 200)
returns table(id uuid,order_id uuid,user_id uuid,client_email text,symbol text,side text,quantity numeric,price numeric,gross_quote numeric,fee numeric,fee_asset text,execution_reference text,execution_txid text,execution_mode text,created_at timestamptz)
language sql stable security definer set search_path=public,auth
as $$
 select f.id,f.order_id,f.user_id,u.email::text,f.symbol,f.side,f.quantity,f.price,f.gross_quote,f.fee,f.fee_asset,f.execution_reference,f.execution_txid,f.execution_mode,f.created_at
 from public.live_trade_fills f join auth.users u on u.id=f.user_id
 where public.support_is_admin() order by f.created_at desc limit greatest(1,least(coalesce(p_limit,200),1000));
$$;
revoke all on function public.admin_list_live_trade_fills(integer) from public,anon,authenticated;
grant execute on function public.admin_list_live_trade_fills(integer) to authenticated;

create or replace function public.admin_reconcile_live_trading()
returns table(check_name text,issue_count bigint,details jsonb)
language plpgsql stable security definer set search_path=public,auth
as $$
begin
  if auth.uid() is null or not public.support_is_admin() then raise exception 'Administrator access required'; end if;
  return query
  select 'wallet_component_mismatch',count(*),coalesce(jsonb_agg(jsonb_build_object('wallet_id',id,'asset',asset,'balance',balance,'available',available_balance,'reserved',reserved_balance)) filter (where available_balance+reserved_balance<>balance),'[]'::jsonb)
  from public.live_wallets where available_balance+reserved_balance<>balance;
  return query
  select 'order_reserved_without_wallet_component',count(*),coalesce(jsonb_agg(jsonb_build_object('order_id',id,'reserved_asset',reserved_asset,'reserved_amount',reserved_amount)) filter (where status in ('pending_execution','submitted','partially_filled') and coalesce(reserved_amount,0)>0),'[]'::jsonb)
  from public.live_orders where status in ('pending_execution','submitted','partially_filled') and coalesce(reserved_amount,0)>0;
  return query
  select 'fill_quantity_mismatch',count(*),coalesce(jsonb_agg(jsonb_build_object('order_id',o.id,'order_quantity',o.quantity,'filled_quantity',o.filled_quantity,'sum_fills',coalesce(f.sum_qty,0))) filter (where abs(coalesce(f.sum_qty,0)-o.filled_quantity)>0.000000000000000001),'[]'::jsonb)
  from public.live_orders o left join (select order_id,sum(quantity) sum_qty from public.live_trade_fills group by order_id) f on f.order_id=o.id
  where abs(coalesce(f.sum_qty,0)-o.filled_quantity)>0.000000000000000001;
end;
$$;
revoke all on function public.admin_reconcile_live_trading() from public,anon,authenticated;
grant execute on function public.admin_reconcile_live_trading() to authenticated;

comment on table public.live_trade_fills is 'Phase 73 controlled internal trade fills. This table does not represent external exchange execution.';
comment on function public.admin_execute_live_order(uuid,numeric,numeric,text,numeric,text,text) is 'Atomically settles one controlled internal fill against live wallets; no external venue or blockchain transaction is broadcast.';
comment on function public.admin_reconcile_live_trading() is 'Admin accounting checks for live wallet component, reservation and fill consistency.';

commit;
