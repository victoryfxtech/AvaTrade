-- SmartTrade Phase 68 — Manual Crypto Deposit Hardening
--
-- Purpose:
--   1. Prevent client-supplied approval and review metadata.
--   2. Enforce valid deposit review states and values in the database.
--   3. Prevent direct browser updates from bypassing the review RPC and audit events.
--   4. Preserve the current safety boundary: approval does not credit a balance.
--
-- Prerequisites:
--   - manual-deposits.sql has already been deployed.
--   - support-chat.sql has already created public.support_is_admin().
--   - Existing rows must satisfy the data-cleanup checks in Section 1 before
--     constraints are validated.
--
-- Run this migration in a non-production Supabase project first. Review all
-- existing rows before applying Section 1 validation statements in production.

begin;

-- ---------------------------------------------------------------------------
-- 1. Preflight checks for existing data
-- ---------------------------------------------------------------------------
-- These statements intentionally fail rather than silently rewriting history.
-- Resolve returned rows before running the constraint section.

-- Invalid status values should already be prevented by the original CHECK.
select id, status, verified_amount, verified_confirmations, reviewed_by,
       reviewed_at, review_note
from public.crypto_deposits
where (verified_amount is not null and verified_amount <= 0)
   or (verified_confirmations is not null and verified_confirmations < 0)
   or (status = 'approved' and
       (verified_amount is null or verified_amount <= 0 or
        reviewed_by is null or reviewed_at is null))
   or (status = 'rejected' and nullif(btrim(coalesce(review_note, '')), '') is null);

-- ---------------------------------------------------------------------------
-- 2. Data constraints
-- ---------------------------------------------------------------------------
-- Drop and recreate named constraints so this migration is repeatable when the
-- hardening file is intentionally re-applied in a development database.

alter table public.crypto_deposits
  drop constraint if exists crypto_deposits_status_check,
  drop constraint if exists crypto_deposits_verified_amount_check,
  drop constraint if exists crypto_deposits_confirmations_check,
  drop constraint if exists crypto_deposits_approved_fields_check,
  drop constraint if exists crypto_deposits_rejected_note_check,
  drop constraint if exists crypto_deposits_review_consistency_check;

alter table public.crypto_deposits
  add constraint crypto_deposits_status_check
  check (status in ('pending', 'under_review', 'approved', 'rejected')),
  add constraint crypto_deposits_verified_amount_check
  check (verified_amount is null or verified_amount > 0),
  add constraint crypto_deposits_confirmations_check
  check (verified_confirmations is null or verified_confirmations >= 0),
  add constraint crypto_deposits_approved_fields_check
  check (
    status <> 'approved'
    or (
      verified_amount is not null and verified_amount > 0
      and reviewed_by is not null
      and reviewed_at is not null
      and nullif(btrim(coalesce(review_note, '')), '') is not null
    )
  ),
  add constraint crypto_deposits_rejected_note_check
  check (
    status <> 'rejected'
    or nullif(btrim(coalesce(review_note, '')), '') is not null
  ),
  add constraint crypto_deposits_review_consistency_check
  check (
    (reviewed_by is null and reviewed_at is null)
    or (reviewed_by is not null and reviewed_at is not null)
  );

-- ---------------------------------------------------------------------------
-- 3. Server-controlled insert and review fields
-- ---------------------------------------------------------------------------
-- This trigger protects the table even if a future RPC or privileged session
-- accidentally supplies client-controlled values.

create or replace function public.crypto_deposits_guard_mutation()
returns trigger
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_is_admin boolean := public.support_is_admin();
begin
  if tg_op = 'INSERT' then
    -- All new submissions begin as pending and contain no review metadata.
    if new.status <> 'pending'
       or new.reviewed_by is not null
       or new.reviewed_at is not null
       or new.verified_amount is not null
       or new.verified_confirmations is not null
       or new.review_note is not null then
      raise exception 'New deposits must begin pending without review metadata';
    end if;

    -- Browser submissions may only be created for the authenticated client.
    if not v_is_admin and (auth.uid() is null or new.client_id <> auth.uid()) then
      raise exception 'A deposit must belong to the authenticated client';
    end if;

    return new;
  end if;

  if tg_op = 'UPDATE' then
    -- The review RPC sets this transaction-local marker immediately before
    -- changing a deposit. Direct table updates are rejected below as well.
    if current_setting('smarttrade.deposit_review', true) <> 'on' then
      raise exception 'Deposit updates must use the administrator review function';
    end if;

    if not v_is_admin then
      raise exception 'Administrator access required';
    end if;

    if new.client_id <> old.client_id
       or new.asset <> old.asset
       or new.network <> old.network
       or new.deposit_address <> old.deposit_address
       or new.amount <> old.amount
       or new.txid <> old.txid
       or new.sender_address is distinct from old.sender_address
       or new.sent_at <> old.sent_at
       or new.screenshot_path is distinct from old.screenshot_path
       or new.submitted_at <> old.submitted_at
       or new.created_at <> old.created_at then
      raise exception 'Deposit submission fields are immutable';
    end if;

    return new;
  end if;

  if tg_op = 'DELETE' then
    raise exception 'Deposit records cannot be deleted';
  end if;

  return new;
end;
$$;

drop trigger if exists crypto_deposits_guard_mutation
  on public.crypto_deposits;

create trigger crypto_deposits_guard_mutation
before insert or update or delete on public.crypto_deposits
for each row execute function public.crypto_deposits_guard_mutation();

-- ---------------------------------------------------------------------------
-- 4. Explicit review state machine
-- ---------------------------------------------------------------------------
-- Allowed transitions:
--   pending      -> under_review or rejected
--   under_review -> approved or rejected
--   rejected     -> under_review      (reopen for a new review)
--   approved     -> no further change
--
-- A rejected deposit may be reopened, but it must pass through under_review.
-- This prevents a direct rejected -> approved transition.

create or replace function public.crypto_deposits_validate_transition()
returns trigger
language plpgsql
security definer
set search_path = public, auth
as $$
begin
  if old.status = new.status then
    return new;
  end if;

  if (old.status = 'pending' and new.status in ('under_review', 'rejected'))
     or (old.status = 'under_review' and new.status in ('approved', 'rejected'))
     or (old.status = 'rejected' and new.status = 'under_review') then
    return new;
  end if;

  raise exception 'Invalid deposit status transition: % -> %', old.status, new.status;
end;
$$;

drop trigger if exists crypto_deposits_validate_transition
  on public.crypto_deposits;

create trigger crypto_deposits_validate_transition
before update of status on public.crypto_deposits
for each row execute function public.crypto_deposits_validate_transition();

-- ---------------------------------------------------------------------------
-- 5. Admin review RPC
-- ---------------------------------------------------------------------------
-- This replaces the previous function body while preserving its signature.
-- Approval requires a positive verified amount, non-negative confirmations,
-- and a non-empty note. Rejection requires a non-empty note. Every successful
-- status decision writes one review event in the same transaction.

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
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_old_status text;
begin
  if auth.uid() is null or not public.support_is_admin() then
    raise exception 'Administrator access required';
  end if;

  if p_status is null or p_status not in ('pending', 'under_review', 'approved', 'rejected') then
    raise exception 'Invalid deposit status';
  end if;

  if p_status = 'pending' then
    raise exception 'Pending is the initial submission state and cannot be set by review';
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

  select status into v_old_status
  from public.crypto_deposits
  where id = p_deposit_id
  for update;

  if not found then
    raise exception 'Deposit not found';
  end if;

  -- The transition trigger remains the final database-level authority.
  perform set_config('smarttrade.deposit_review', 'on', true);

  update public.crypto_deposits
     set status = p_status,
         verified_amount = case
           when p_status = 'approved' then p_verified_amount
           when p_status in ('pending', 'under_review', 'rejected') then null
           else verified_amount
         end,
         verified_confirmations = case
           when p_status in ('approved', 'under_review') then p_confirmations
           when p_status in ('pending', 'rejected') then null
           else verified_confirmations
         end,
         reviewed_by = auth.uid(),
         reviewed_at = now(),
         review_note = v_note,
         updated_at = now()
   where id = p_deposit_id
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
      'confirmations', p_confirmations
    )
  );

  return v_row;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Client submission RPC
-- ---------------------------------------------------------------------------
-- The browser should call this function instead of inserting directly into
-- crypto_deposits. It derives the owner, route address, status, and timestamps.
-- It accepts no client-controlled review fields.

create or replace function public.client_submit_crypto_deposit(
  p_asset text,
  p_network text,
  p_amount numeric,
  p_txid text,
  p_sender_address text default null,
  p_sent_at timestamptz default null,
  p_screenshot_path text default null
)
returns public.crypto_deposits
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_row public.crypto_deposits;
  v_address public.deposit_addresses;
  v_txid text := nullif(btrim(coalesce(p_txid, '')), '');
  v_sender text := nullif(btrim(coalesce(p_sender_address, '')), '');
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'Amount must be greater than zero';
  end if;

  if v_txid is null then
    raise exception 'Transaction ID is required';
  end if;

  if p_screenshot_path is not null
     and split_part(p_screenshot_path, '/', 1) <> auth.uid()::text then
    raise exception 'Screenshot path must belong to the authenticated client';
  end if;

  select * into v_address
  from public.deposit_addresses
  where asset = btrim(p_asset)
    and network = btrim(p_network)
    and is_active = true;

  if not found then
    raise exception 'The selected deposit route is not active';
  end if;

  perform set_config('smarttrade.deposit_submission', 'on', true);

  insert into public.crypto_deposits(
    client_id, asset, network, deposit_address, amount, txid,
    sender_address, sent_at, screenshot_path, status,
    verified_amount, verified_confirmations, reviewed_by, reviewed_at,
    review_note
  )
  values (
    auth.uid(), v_address.asset, v_address.network, v_address.address,
    p_amount, v_txid, v_sender, coalesce(p_sent_at, now()),
    p_screenshot_path, 'pending', null, null, null, null, null
  )
  returning * into v_row;

  return v_row;
exception
  when unique_violation then
    raise exception 'That transaction ID has already been submitted';
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Privilege boundary
-- ---------------------------------------------------------------------------
-- RLS is defense in depth. These grants ensure the browser cannot bypass the
-- submission/review functions with direct table mutations.

revoke insert, update, delete on public.crypto_deposits from anon, authenticated;
grant select on public.crypto_deposits to authenticated;

revoke insert, update, delete on public.deposit_review_events from anon, authenticated;
revoke all on function public.client_submit_crypto_deposit(text,text,numeric,text,text,timestamptz,text)
  from public, anon, authenticated;
revoke all on function public.admin_review_crypto_deposit(uuid,text,numeric,integer,text)
  from public, anon, authenticated;
grant execute on function public.client_submit_crypto_deposit(text,text,numeric,text,text,timestamptz,text)
  to authenticated;
grant execute on function public.admin_review_crypto_deposit(uuid,text,numeric,integer,text)
  to authenticated;

-- Clients may not delete submitted proof files. Retain the existing upload and
-- authenticated read policies from manual-deposits.sql, then remove deletion.
drop policy if exists "clients can delete own deposit proofs" on storage.objects;

commit;

-- ---------------------------------------------------------------------------
-- 8. Required client change
-- ---------------------------------------------------------------------------
-- Update deposit.html to call client_submit_crypto_deposit(...) rather than
-- supabase.from('crypto_deposits').insert(...). The screenshot upload may still
-- occur first; if the RPC fails, remove the just-uploaded object as cleanup.
-- The RPC receives the authenticated user from auth.uid() and must not receive
-- client_id, status, review fields, or deposit_address from the browser.
--
-- Required client history fix:
--   Add sent_at to the select list in deposit.html:
--   .select('asset,network,amount,txid,status,sent_at,submitted_at,verified_amount,review_note')
