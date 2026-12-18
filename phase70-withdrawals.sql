-- SmartTrade Phase 70 — Withdrawal Reservation & Admin Settlement
-- Manual custody boundary: this release creates/reserves withdrawal requests and
-- records the final tx hash only after an authorized operator has sent funds.
-- It does NOT broadcast transactions or hold private keys.

begin;

create table if not exists public.live_withdrawals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  wallet_id uuid not null references public.live_wallets(id) on delete restrict,
  asset text not null,
  network text not null,
  destination_address text not null,
  amount numeric(38,18) not null check (amount > 0),
  fee numeric(38,18) not null default 0 check (fee >= 0),
  total_debit numeric(38,18) generated always as (amount + fee) stored,
  status text not null default 'pending' check (status in ('pending','approved','rejected','completed')),
  client_note text,
  admin_note text,
  txid text,
  requested_at timestamptz not null default now(),
  reviewed_by uuid references auth.users(id) on delete restrict,
  reviewed_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (length(btrim(destination_address)) between 10 and 255),
  check (txid is null or length(btrim(txid)) between 8 and 255),
  check ((status = 'completed') = (completed_at is not null)),
  check (status <> 'completed' or txid is not null)
);

create index if not exists live_withdrawals_user_created_idx
  on public.live_withdrawals(user_id, created_at desc);
create index if not exists live_withdrawals_status_created_idx
  on public.live_withdrawals(status, created_at asc);
create unique index if not exists live_withdrawals_txid_unique_idx
  on public.live_withdrawals(lower(btrim(txid))) where txid is not null;

-- Extend the immutable ledger to describe withdrawal lifecycle entries.
alter table public.live_wallet_ledger
  drop constraint if exists live_wallet_ledger_entry_type_check;
alter table public.live_wallet_ledger
  add constraint live_wallet_ledger_entry_type_check
  check (entry_type in ('deposit_credit','withdrawal_reserved','withdrawal_released','withdrawal_completed','adjustment'));

alter table public.live_wallet_ledger
  add column if not exists withdrawal_id uuid references public.live_withdrawals(id) on delete restrict;

create unique index if not exists live_wallet_ledger_withdrawal_reserved_unique_idx
  on public.live_wallet_ledger(withdrawal_id) where entry_type = 'withdrawal_reserved';
create unique index if not exists live_wallet_ledger_withdrawal_released_unique_idx
  on public.live_wallet_ledger(withdrawal_id) where entry_type = 'withdrawal_released';
create unique index if not exists live_wallet_ledger_withdrawal_completed_unique_idx
  on public.live_wallet_ledger(withdrawal_id) where entry_type = 'withdrawal_completed';

alter table public.live_withdrawals enable row level security;
revoke all on public.live_withdrawals from anon, authenticated;
revoke all on public.live_wallet_ledger from anon, authenticated;

create or replace function public.client_request_live_withdrawal(
  p_asset text,
  p_network text,
  p_destination_address text,
  p_amount numeric,
  p_fee numeric default 0,
  p_client_note text default null
)
returns public.live_withdrawals
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_wallet public.live_wallets;
  v_row public.live_withdrawals;
  v_amount numeric := p_amount;
  v_fee numeric := coalesce(p_fee, 0);
  v_total numeric;
  v_asset text := upper(btrim(coalesce(p_asset,'')));
  v_network text := btrim(coalesce(p_network,''));
  v_address text := btrim(coalesce(p_destination_address,''));
  v_note text := nullif(left(btrim(coalesce(p_client_note,'')), 1000), '');
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if v_asset not in ('USDT','BTC','ETH') then raise exception 'Unsupported withdrawal asset'; end if;
  if v_network = '' then raise exception 'Network is required'; end if;
  if v_address = '' then raise exception 'Destination address is required'; end if;
  if v_amount is null or v_amount <= 0 then raise exception 'Withdrawal amount must be greater than zero'; end if;
  if v_fee < 0 then raise exception 'Withdrawal fee cannot be negative'; end if;
  v_total := v_amount + v_fee;

  -- Basic route validation. Custody operators must independently validate the
  -- address on the target blockchain before settlement.
  if v_asset = 'USDT' and v_network not in ('TRC20','ERC20') then raise exception 'Invalid USDT network'; end if;
  if v_asset = 'BTC' and v_network <> 'Bitcoin' then raise exception 'Invalid BTC network'; end if;
  if v_asset = 'ETH' and v_network <> 'Ethereum / ERC20' then raise exception 'Invalid ETH network'; end if;

  select * into v_wallet
    from public.live_wallets
   where user_id = auth.uid() and asset = v_asset
   for update;
  if not found then raise exception 'No live wallet exists for %', v_asset; end if;
  if v_wallet.status <> 'active' then raise exception 'Wallet is frozen'; end if;
  if v_wallet.available_balance < v_total then raise exception 'Insufficient available balance'; end if;

  update public.live_wallets
     set available_balance = available_balance - v_total,
         updated_at = now()
   where id = v_wallet.id;

  insert into public.live_withdrawals(user_id,wallet_id,asset,network,destination_address,amount,fee,client_note)
  values(auth.uid(),v_wallet.id,v_asset,v_network,v_address,v_amount,v_fee,v_note)
  returning * into v_row;

  insert into public.live_wallet_ledger(
    wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,
    withdrawal_id,reference,description,metadata,created_by
  ) values (
    v_wallet.id,auth.uid(),v_asset,'withdrawal_reserved',v_total,
    v_wallet.balance,v_wallet.available_balance-v_total,v_row.id,
    'WDR-'||replace(v_row.id::text,'-',''),'Withdrawal amount reserved',
    jsonb_build_object('network',v_network,'destination_address',v_address,'amount',v_amount,'fee',v_fee),auth.uid()
  );

  return v_row;
end;
$$;

revoke all on function public.client_request_live_withdrawal(text,text,text,numeric,numeric,text) from public, anon, authenticated;
grant execute on function public.client_request_live_withdrawal(text,text,text,numeric,numeric,text) to authenticated;

create or replace function public.client_list_live_withdrawals(p_limit integer default 50)
returns table(
  id uuid, asset text, network text, destination_address text, amount numeric, fee numeric,
  total_debit numeric, status text, txid text, requested_at timestamptz,
  reviewed_at timestamptz, completed_at timestamptz, admin_note text
)
language sql stable security definer set search_path=public,auth
as $$
  select id,asset,network,destination_address,amount,fee,total_debit,status,txid,requested_at,reviewed_at,completed_at,admin_note
  from public.live_withdrawals
  where user_id=auth.uid()
  order by requested_at desc
  limit greatest(1,least(coalesce(p_limit,50),100));
$$;
revoke all on function public.client_list_live_withdrawals(integer) from public,anon,authenticated;
grant execute on function public.client_list_live_withdrawals(integer) to authenticated;

create or replace function public.admin_list_live_withdrawals(p_limit integer default 100)
returns table(
  id uuid,user_id uuid,client_email text,asset text,network text,destination_address text,
  amount numeric,fee numeric,total_debit numeric,status text,txid text,client_note text,admin_note text,
  requested_at timestamptz,reviewed_by uuid,reviewed_at timestamptz,completed_at timestamptz
)
language sql stable security definer set search_path=public,auth
as $$
  select w.id,w.user_id,u.email::text,w.asset,w.network,w.destination_address,w.amount,w.fee,w.total_debit,w.status,w.txid,
         w.client_note,w.admin_note,w.requested_at,w.reviewed_by,w.reviewed_at,w.completed_at
  from public.live_withdrawals w join auth.users u on u.id=w.user_id
  where public.support_is_admin()
  order by w.requested_at asc
  limit greatest(1,least(coalesce(p_limit,100),500));
$$;
revoke all on function public.admin_list_live_withdrawals(integer) from public,anon,authenticated;
grant execute on function public.admin_list_live_withdrawals(integer) to authenticated;

-- Admin workflow:
-- pending -> approved: keeps funds reserved.
-- pending -> rejected: releases reservation atomically.
-- approved -> completed: deducts total debit from wallet balance and records txid.
create or replace function public.admin_review_live_withdrawal(
  p_withdrawal_id uuid,
  p_status text,
  p_txid text default null,
  p_admin_note text default null
)
returns public.live_withdrawals
language plpgsql security definer set search_path=public,auth
as $$
declare
  v_w public.live_withdrawals;
  v_wallet public.live_wallets;
  v_old text;
  v_note text := nullif(left(btrim(coalesce(p_admin_note,'')),1000),'');
  v_txid text := nullif(btrim(coalesce(p_txid,'')),'');
  v_balance numeric;
  v_available numeric;
begin
  if auth.uid() is null or not public.support_is_admin() then raise exception 'Administrator access required'; end if;
  if p_status not in ('approved','rejected','completed') then raise exception 'Invalid withdrawal review status'; end if;

  select * into v_w from public.live_withdrawals where id=p_withdrawal_id for update;
  if not found then raise exception 'Withdrawal not found'; end if;
  v_old:=v_w.status;

  select * into v_wallet from public.live_wallets where id=v_w.wallet_id for update;
  if not found then raise exception 'Wallet not found'; end if;

  if p_status='approved' then
    if v_old <> 'pending' then raise exception 'Only pending withdrawals can be approved'; end if;
    if v_note is null then raise exception 'Approval note is required'; end if;
  elsif p_status='rejected' then
    if v_old <> 'pending' then raise exception 'Only pending withdrawals can be rejected'; end if;
    if v_note is null then raise exception 'Rejection note is required'; end if;
  elsif p_status='completed' then
    if v_old <> 'approved' then raise exception 'Only approved withdrawals can be completed'; end if;
    if v_txid is null then raise exception 'Blockchain transaction ID is required'; end if;
    if v_note is null then raise exception 'Settlement note is required'; end if;
    if v_wallet.balance < v_w.total_debit then raise exception 'Wallet balance cannot cover settlement'; end if;
  end if;

  if p_status='rejected' then
    update public.live_wallets
       set available_balance=available_balance+v_w.total_debit, updated_at=now()
     where id=v_wallet.id;
    v_available:=v_wallet.available_balance+v_w.total_debit;
    insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,withdrawal_id,reference,description,metadata,created_by)
    values(v_wallet.id,v_w.user_id,v_w.asset,'withdrawal_released',v_w.total_debit,v_wallet.balance,v_available,v_w.id,'WDR-RELEASE-'||replace(v_w.id::text,'-',''),'Rejected withdrawal reservation released',jsonb_build_object('reason',v_note),auth.uid());
  elsif p_status='completed' then
    update public.live_wallets
       set balance=balance-v_w.total_debit, updated_at=now()
     where id=v_wallet.id;
    v_balance:=v_wallet.balance-v_w.total_debit;
    v_available:=v_wallet.available_balance;
    insert into public.live_wallet_ledger(wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,withdrawal_id,reference,description,metadata,created_by)
    values(v_wallet.id,v_w.user_id,v_w.asset,'withdrawal_completed',v_w.total_debit,v_balance,v_available,v_w.id,'WDR-COMPLETE-'||replace(v_w.id::text,'-',''),'Withdrawal settled on blockchain',jsonb_build_object('network',v_w.network,'destination_address',v_w.destination_address,'txid',v_txid,'amount',v_w.amount,'fee',v_w.fee),auth.uid());
  end if;

  update public.live_withdrawals
     set status=p_status,txid=case when p_status='completed' then v_txid else txid end,
         admin_note=v_note,reviewed_by=auth.uid(),reviewed_at=now(),
         completed_at=case when p_status='completed' then now() else completed_at end,
         updated_at=now()
   where id=v_w.id returning * into v_w;
  return v_w;
end;
$$;
revoke all on function public.admin_review_live_withdrawal(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.admin_review_live_withdrawal(uuid,text,text,text) to authenticated;

create or replace function public.admin_reconcile_live_withdrawals(p_limit integer default 100)
returns table(
  withdrawal_id uuid,user_id uuid,client_email text,asset text,status text,total_debit numeric,
  reserved_ledger_amount numeric,released_ledger_amount numeric,completed_ledger_amount numeric,
  wallet_balance numeric,wallet_available numeric,is_reconciled boolean
)
language sql stable security definer set search_path=public,auth
as $$
  select w.id,w.user_id,u.email::text,w.asset,w.status,w.total_debit,
    coalesce(sum(l.amount) filter(where l.entry_type='withdrawal_reserved'),0),
    coalesce(sum(l.amount) filter(where l.entry_type='withdrawal_released'),0),
    coalesce(sum(l.amount) filter(where l.entry_type='withdrawal_completed'),0),
    lw.balance,lw.available_balance,
    case
      when w.status='pending' then count(*) filter(where l.entry_type='withdrawal_reserved')=1 and count(*) filter(where l.entry_type in ('withdrawal_released','withdrawal_completed'))=0 and lw.available_balance >= 0
      when w.status='approved' then count(*) filter(where l.entry_type='withdrawal_reserved')=1 and count(*) filter(where l.entry_type in ('withdrawal_released','withdrawal_completed'))=0 and lw.available_balance >= 0
      when w.status='rejected' then count(*) filter(where l.entry_type='withdrawal_reserved')=1 and count(*) filter(where l.entry_type='withdrawal_released')=1 and count(*) filter(where l.entry_type='withdrawal_completed')=0 and lw.available_balance >= 0
      when w.status='completed' then count(*) filter(where l.entry_type='withdrawal_reserved')=1 and count(*) filter(where l.entry_type='withdrawal_completed')=1 and count(*) filter(where l.entry_type='withdrawal_released')=0 and lw.balance >= 0
      else false end
  from public.live_withdrawals w join auth.users u on u.id=w.user_id join public.live_wallets lw on lw.id=w.wallet_id
  left join public.live_wallet_ledger l on l.withdrawal_id=w.id
  where public.support_is_admin()
  group by w.id,u.email,lw.balance,lw.available_balance
  order by w.requested_at desc
  limit greatest(1,least(coalesce(p_limit,100),500));
$$;
revoke all on function public.admin_reconcile_live_withdrawals(integer) from public,anon,authenticated;
grant execute on function public.admin_reconcile_live_withdrawals(integer) to authenticated;

comment on table public.live_withdrawals is 'SmartTrade Phase 70 withdrawal requests. Funds are reserved atomically; blockchain settlement is manual and must be recorded with a txid.';
comment on function public.client_request_live_withdrawal(text,text,text,numeric,numeric,text) is 'Client-only atomic withdrawal request. Reduces available balance and writes a reservation ledger entry.';
comment on function public.admin_review_live_withdrawal(uuid,text,text,text) is 'Admin-only withdrawal workflow. Rejection releases reservation; completion deducts wallet balance and records the blockchain txid.';
comment on function public.admin_reconcile_live_withdrawals(integer) is 'Admin-only withdrawal reservation/settlement reconciliation.';

commit;
