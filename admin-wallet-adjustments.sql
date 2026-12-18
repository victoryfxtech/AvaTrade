-- SmartTrade Phase 78 — Admin Wallet Adjustments
-- Admin-only, auditable live-wallet adjustments. Does not edit historical trades.

begin;

create or replace function public.admin_adjust_live_wallet(
  p_user_id uuid,
  p_asset text,
  p_direction text,
  p_amount numeric,
  p_reason text,
  p_note text default null,
  p_reference text default null
)
returns public.live_wallets
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_wallet public.live_wallets;
  v_amount numeric(38,18);
  v_new_balance numeric(38,18);
  v_new_available numeric(38,18);
  v_reason text := nullif(left(btrim(coalesce(p_reason,'')),120),'');
  v_note text := nullif(left(btrim(coalesce(p_note,'')),1000),'');
  v_ref text := nullif(left(btrim(coalesce(p_reference,'')),160),'');
begin
  if auth.uid() is null or not public.support_is_admin() then raise exception 'Administrator access required'; end if;
  if p_user_id is null then raise exception 'Client is required'; end if;
  if upper(coalesce(p_asset,'')) not in ('USDT','BTC','ETH') then raise exception 'Unsupported asset'; end if;
  if p_direction not in ('credit','debit') then raise exception 'Invalid adjustment direction'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Amount must be greater than zero'; end if;
  if v_reason is null then raise exception 'Reason is required'; end if;
  if p_direction = 'debit' and v_note is null then raise exception 'A note is required for debits'; end if;

  v_amount := p_amount;
  select * into v_wallet from public.live_wallets
    where user_id=p_user_id and asset=upper(p_asset) and status='active' for update;
  if not found then raise exception 'Active live wallet not found for client and asset'; end if;

  if p_direction='credit' then
    v_new_balance := v_wallet.balance + v_amount;
    v_new_available := v_wallet.available_balance + v_amount;
  else
    if v_wallet.available_balance < v_amount then raise exception 'Insufficient available balance'; end if;
    v_new_balance := v_wallet.balance - v_amount;
    v_new_available := v_wallet.available_balance - v_amount;
  end if;

  update public.live_wallets
    set balance=v_new_balance, available_balance=v_new_available, updated_at=now()
    where id=v_wallet.id;

  insert into public.live_wallet_ledger(
    wallet_id,user_id,asset,entry_type,amount,balance_after,available_balance_after,reference,description,metadata,created_by
  ) values (
    v_wallet.id,v_wallet.user_id,v_wallet.asset,'adjustment',v_amount,v_new_balance,v_new_available,
    v_ref,coalesce(v_note,v_reason),jsonb_build_object('direction',p_direction,'reason',v_reason,'admin_user_id',auth.uid()),auth.uid()
  );

  insert into public.admin_audit_log(admin_user_id,action,target_type,target_id,metadata)
  values(auth.uid(),'live_wallet_adjustment','live_wallet',v_wallet.id,
    jsonb_build_object('client_id',p_user_id,'asset',v_wallet.asset,'direction',p_direction,'amount',v_amount,'reason',v_reason,'note',v_note,'reference',v_ref));

  select * into v_wallet from public.live_wallets where id=v_wallet.id;
  return v_wallet;
end;
$$;

revoke all on function public.admin_adjust_live_wallet(uuid,text,text,numeric,text,text,text) from public, anon, authenticated;
grant execute on function public.admin_adjust_live_wallet(uuid,text,text,numeric,text,text,text) to authenticated;

comment on function public.admin_adjust_live_wallet(uuid,text,text,numeric,text,text,text) is
'Admin-only audited live wallet adjustment. Intended for documented P&L/reconciliation corrections; does not edit historical trades.';


create or replace function public.admin_list_live_wallets(p_user_id uuid)
returns table (
  id uuid,
  asset text,
  balance numeric,
  available_balance numeric,
  status text,
  updated_at timestamptz
)
language plpgsql
stable
security definer
set search_path = public, auth
as $$
begin
  if auth.uid() is null or not public.support_is_admin() then
    raise exception 'Administrator access required';
  end if;
  if p_user_id is null then
    raise exception 'Client user id is required';
  end if;

  return query
    select w.id, w.asset::text, w.balance, w.available_balance,
           w.status::text, w.updated_at
    from public.live_wallets w
    where w.user_id = p_user_id
    order by w.asset;
end;
$$;

revoke all on function public.admin_list_live_wallets(uuid) from public, anon, authenticated;
grant execute on function public.admin_list_live_wallets(uuid) to authenticated;

comment on function public.admin_list_live_wallets(uuid) is
'Admin-only live wallet viewer for the audited wallet adjustment screen.';

commit;
