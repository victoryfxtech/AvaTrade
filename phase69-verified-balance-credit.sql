-- SmartTrade Phase 69 — Verified Balance Credit
--
-- Purpose:
--   Credit verified crypto deposits into a separate live-asset wallet ledger.
--   This does NOT alter the existing demo/paper account and does NOT perform
--   currency conversion. A USDT deposit credits the user's USDT wallet;
--   BTC credits BTC; ETH credits ETH.
--
-- Safety model:
--   * Only an authorized administrator can approve a deposit.
--   * The deposit row, immutable ledger entry, wallet balance update and audit
--     event happen in the same database transaction.
--   * One deposit can create at most one ledger credit (unique deposit_id).
--   * Approved deposits cannot be approved again.
--   * Direct browser INSERT/UPDATE/DELETE access to the new wallet tables is
--     not granted.
--   * Existing approved Phase 68 deposits are NOT retroactively credited.
--     Reconcile them separately before activating this release.
--
-- Prerequisite: Phase 68 manual-deposit hardening is already deployed.

begin;

create table if not exists public.live_wallets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  asset text not null,
  balance numeric(38,18) not null default 0 check (balance >= 0),
  available_balance numeric(38,18) not null default 0 check (available_balance >= 0),
  status text not null default 'active' check (status in ('active','frozen')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id, asset),
  check (available_balance <= balance)
);

create table if not exists public.live_wallet_ledger (
  id uuid primary key default gen_random_uuid(),
  wallet_id uuid not null references public.live_wallets(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  asset text not null,
  entry_type text not null check (entry_type in ('deposit_credit','adjustment')),
  amount numeric(38,18) not null check (amount > 0),
  balance_after numeric(38,18) not null check (balance_after >= 0),
  available_balance_after numeric(38,18) not null check (available_balance_after >= 0),
  deposit_id uuid references public.crypto_deposits(id) on delete restrict,
  reference text,
  description text,
  metadata jsonb not null default '{}'::jsonb,
  created_by uuid references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint live_wallet_ledger_deposit_credit_ref_check check (
    entry_type <> 'deposit_credit' or deposit_id is not null
  ),
  constraint live_wallet_ledger_deposit_unique unique (deposit_id)
);

create index if not exists live_wallets_user_asset_idx
  on public.live_wallets(user_id, asset);

create index if not exists live_wallet_ledger_user_created_idx
  on public.live_wallet_ledger(user_id, created_at desc);

alter table public.live_wallets enable row level security;
alter table public.live_wallet_ledger enable row level security;

-- No direct client table policies are intentionally created. Clients/admins
-- access these records through narrowly scoped SECURITY DEFINER RPCs.
revoke all on public.live_wallets from anon, authenticated;
revoke all on public.live_wallet_ledger from anon, authenticated;

create or replace function public.admin_review_crypto_deposit(
  p_deposit_id uuid,
  p_status text,
  p_verified_amount numeric default null,
  p_confirmations integer default null,
  p_note text default null
)
returns public.crypto_deposits
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_row public.crypto_deposits;
  v_note text := nullif(left(btrim(coalesce(p_note, '')), 1000), '');
  v_old_status text;
  v_wallet public.live_wallets;
  v_new_balance numeric(38,18);
  v_new_available numeric(38,18);
begin
  if auth.uid() is null or not public.support_is_admin() then
    raise exception 'Administrator access required';
  end if;

  if p_status is null or p_status not in ('under_review', 'approved', 'rejected') then
    raise exception 'Invalid deposit review status';
  end if;

  if p_verified_amount is not null and p_verified_amount <= 0 then
    raise exception 'Verified amount must be greater than zero';
  end if;

  if p_confirmations is not null and p_confirmations < 0 then
    raise exception 'Confirmations cannot be negative';
  end if;

  if p_status = 'approved' then
    if p_verified_amount is null or p_verified_amount <= 0 then
      raise exception 'Verified amount is required for approval';
    end if;
    if p_confirmations is null then
      raise exception 'Confirmation count is required for approval';
    end if;
    if v_note is null then
      raise exception 'A verification note is required for approval';
    end if;
  elsif p_status = 'rejected' and v_note is null then
    raise exception 'A rejection note is required';
  end if;

  -- Lock the deposit first. This serializes concurrent admin decisions.
  select * into v_row
  from public.crypto_deposits
  where id = p_deposit_id
  for update;

  if not found then
    raise exception 'Deposit not found';
  end if;

  v_old_status := v_row.status;

  if v_old_status = 'approved' then
    raise exception 'Approved deposits are immutable and cannot be credited again';
  end if;

  if p_status = 'approved' and v_old_status <> 'under_review' then
    raise exception 'A deposit must be under review before approval';
  end if;

  if p_status = 'under_review' and v_old_status not in ('pending', 'rejected') then
    raise exception 'Only pending or rejected deposits can enter under review';
  end if;

  if p_status = 'rejected' and v_old_status not in ('pending', 'under_review') then
    raise exception 'Only pending or under-review deposits can be rejected';
  end if;

  -- Transaction-local marker permits the Phase 68 mutation guard to allow
  -- this controlled update while continuing to reject direct table updates.
  perform set_config('smarttrade.deposit_review', 'on', true);

  if p_status = 'approved' then
    -- Create or lock the asset wallet. No FX conversion is performed.
    insert into public.live_wallets(user_id, asset)
    values (v_row.client_id, upper(btrim(v_row.asset)))
    on conflict (user_id, asset) do nothing;

    select * into v_wallet
    from public.live_wallets
    where user_id = v_row.client_id
      and asset = upper(btrim(v_row.asset))
    for update;

    if v_wallet.status <> 'active' then
      raise exception 'Client % wallet for % is frozen', v_row.client_id, v_row.asset;
    end if;

    v_new_balance := v_wallet.balance + p_verified_amount;
    v_new_available := v_wallet.available_balance + p_verified_amount;

    update public.live_wallets
       set balance = v_new_balance,
           available_balance = v_new_available,
           updated_at = now()
     where id = v_wallet.id;

    -- Unique(deposit_id) is the final idempotency guard.
    insert into public.live_wallet_ledger(
      wallet_id, user_id, asset, entry_type, amount,
      balance_after, available_balance_after, deposit_id,
      reference, description, metadata, created_by
    )
    values (
      v_wallet.id,
      v_row.client_id,
      upper(btrim(v_row.asset)),
      'deposit_credit',
      p_verified_amount,
      v_new_balance,
      v_new_available,
      v_row.id,
      'DEP-' || replace(v_row.id::text, '-', ''),
      'Verified crypto deposit credit',
      jsonb_build_object(
        'network', v_row.network,
        'txid', v_row.txid,
        'submitted_amount', v_row.amount,
        'verified_amount', p_verified_amount,
        'confirmations', p_confirmations,
        'deposit_address', v_row.deposit_address
      ),
      auth.uid()
    );
  end if;

  update public.crypto_deposits
     set status = p_status,
         verified_amount = case
           when p_status = 'approved' then p_verified_amount
           when p_status in ('under_review', 'rejected') then null
         end,
         verified_confirmations = case
           when p_status in ('approved', 'under_review') then p_confirmations
           when p_status = 'rejected' then null
         end,
         reviewed_by = auth.uid(),
         reviewed_at = now(),
         review_note = v_note,
         updated_at = now()
   where id = v_row.id
   returning * into v_row;

  insert into public.deposit_review_events(
    deposit_id, admin_user_id, event_type, note, metadata
  )
  values (
    v_row.id,
    auth.uid(),
    p_status,
    v_note,
    jsonb_build_object(
      'previous_status', v_old_status,
      'new_status', p_status,
      'verified_amount', p_verified_amount,
      'confirmations', p_confirmations,
      'balance_credit', (p_status = 'approved')
    )
  );

  return v_row;
end;
$$;

revoke all on function public.admin_review_crypto_deposit(uuid,text,numeric,integer,text)
  from public, anon, authenticated;
grant execute on function public.admin_review_crypto_deposit(uuid,text,numeric,integer,text)
  to authenticated;

-- Client read RPC: only the authenticated user's live asset wallets.
create or replace function public.client_list_live_wallets()
returns table (
  asset text,
  balance numeric,
  available_balance numeric,
  status text,
  updated_at timestamptz
)
language sql
stable
security definer
set search_path = public, auth
as $$
  select asset, balance, available_balance, status, updated_at
  from public.live_wallets
  where user_id = auth.uid()
  order by asset;
$$;

revoke all on function public.client_list_live_wallets() from public, anon, authenticated;
grant execute on function public.client_list_live_wallets() to authenticated;

-- Admin reconciliation view: deposit credits and their matching ledger entries.
create or replace function public.admin_reconcile_deposit_credits(
  p_limit integer default 100
)
returns table (
  deposit_id uuid,
  client_id uuid,
  client_email text,
  asset text,
  network text,
  txid text,
  deposit_status text,
  verified_amount numeric,
  ledger_amount numeric,
  wallet_balance_after numeric,
  ledger_created_at timestamptz,
  is_reconciled boolean
)
language sql
stable
security definer
set search_path = public, auth
as $$
  select
    d.id,
    d.client_id,
    u.email::text,
    d.asset,
    d.network,
    d.txid,
    d.status,
    d.verified_amount,
    l.amount,
    l.balance_after,
    l.created_at,
    (d.status = 'approved' and l.deposit_id is not null and l.amount = d.verified_amount)
  from public.crypto_deposits d
  left join public.live_wallet_ledger l on l.deposit_id = d.id
  left join auth.users u on u.id = d.client_id
  where public.support_is_admin()
  order by d.submitted_at desc
  limit greatest(1, least(coalesce(p_limit,100),500));
$$;

revoke all on function public.admin_reconcile_deposit_credits(integer) from public, anon, authenticated;
grant execute on function public.admin_reconcile_deposit_credits(integer) to authenticated;

comment on table public.live_wallets is
  'SmartTrade Phase 69 live crypto asset wallets. Separate from demo/paper accounts.';
comment on table public.live_wallet_ledger is
  'Immutable accounting entries for live crypto wallets. Deposit credits are linked to crypto_deposits.';
comment on function public.admin_review_crypto_deposit(uuid,text,numeric,integer,text) is
  'Admin-only atomic crypto deposit review. Approval credits the verified amount to the client live asset wallet and creates one ledger entry in the same transaction.';
comment on function public.client_list_live_wallets() is
  'Authenticated client read-only list of the client live asset wallets.';
comment on function public.admin_reconcile_deposit_credits(integer) is
  'Admin-only reconciliation between approved crypto deposits and live wallet ledger credits.';

commit;
