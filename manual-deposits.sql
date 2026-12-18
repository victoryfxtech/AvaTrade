-- SmartTrade Phase 67 — Manual Crypto Deposit Workflow
-- Tracking + verification foundation. Real-money balance crediting is deliberately disabled
-- until the platform is legally/operationally authorized and a production ledger is enabled.

create extension if not exists pgcrypto;

create table if not exists public.deposit_addresses (
  id uuid primary key default gen_random_uuid(),
  asset text not null,
  network text not null,
  address text not null,
  label text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(asset, network)
);

create table if not exists public.crypto_deposits (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references auth.users(id) on delete restrict,
  asset text not null,
  network text not null,
  deposit_address text not null,
  amount numeric(38,18) not null check (amount > 0),
  txid text not null,
  sender_address text,
  sent_at timestamptz not null default now(),
  screenshot_path text,
  submitted_at timestamptz not null default now(),
  status text not null default 'pending' check (status in ('pending','under_review','approved','rejected')),
  verified_amount numeric(38,18),
  verified_confirmations integer,
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(txid)
);

create table if not exists public.deposit_review_events (
  id uuid primary key default gen_random_uuid(),
  deposit_id uuid not null references public.crypto_deposits(id) on delete cascade,
  admin_user_id uuid not null references auth.users(id) on delete restrict,
  event_type text not null,
  note text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

alter table public.deposit_addresses enable row level security;
alter table public.crypto_deposits enable row level security;

alter table public.crypto_deposits add column if not exists sent_at timestamptz;
update public.crypto_deposits set sent_at=coalesce(sent_at, submitted_at, now()) where sent_at is null;
alter table public.crypto_deposits alter column sent_at set default now();
alter table public.crypto_deposits alter column sent_at set not null;
alter table public.crypto_deposits add column if not exists screenshot_path text;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('deposit-proofs','deposit-proofs',false,5242880,array['image/png','image/jpeg','image/webp'])
on conflict (id) do update set public=false,file_size_limit=5242880,allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "clients can upload own deposit proofs" on storage.objects;
create policy "clients can upload own deposit proofs" on storage.objects
for insert to authenticated
with check (bucket_id='deposit-proofs' and (storage.foldername(name))[1]=auth.uid()::text);

drop policy if exists "clients can view own deposit proofs" on storage.objects;
create policy "clients can view own deposit proofs" on storage.objects
for select to authenticated
using (bucket_id='deposit-proofs' and ((storage.foldername(name))[1]=auth.uid()::text or public.support_is_admin()));

drop policy if exists "clients can delete own deposit proofs" on storage.objects;
create policy "clients can delete own deposit proofs" on storage.objects
for delete to authenticated
using (bucket_id='deposit-proofs' and ((storage.foldername(name))[1]=auth.uid()::text or public.support_is_admin()));
alter table public.deposit_review_events enable row level security;

-- Clients may see only active receiving addresses. Admins may manage them.
drop policy if exists "clients can view active deposit addresses" on public.deposit_addresses;
create policy "clients can view active deposit addresses" on public.deposit_addresses
for select to authenticated using (is_active or public.support_is_admin());

drop policy if exists "admins can manage deposit addresses" on public.deposit_addresses;
create policy "admins can manage deposit addresses" on public.deposit_addresses
for all to authenticated using (public.support_is_admin()) with check (public.support_is_admin());

-- Clients can create/read their own submissions. Admins can read/update through secured RPCs/policies.
drop policy if exists "clients can submit deposits" on public.crypto_deposits;
create policy "clients can submit deposits" on public.crypto_deposits
for insert to authenticated
with check (client_id = auth.uid());

drop policy if exists "clients can view own deposits" on public.crypto_deposits;
create policy "clients can view own deposits" on public.crypto_deposits
for select to authenticated
using (client_id = auth.uid() or public.support_is_admin());

drop policy if exists "admins can update deposits" on public.crypto_deposits;
create policy "admins can update deposits" on public.crypto_deposits
for update to authenticated
using (public.support_is_admin()) with check (public.support_is_admin());

drop policy if exists "admins can view deposit events" on public.deposit_review_events;
create policy "admins can view deposit events" on public.deposit_review_events
for select to authenticated using (public.support_is_admin());

drop policy if exists "admins can insert deposit events" on public.deposit_review_events;
create policy "admins can insert deposit events" on public.deposit_review_events
for insert to authenticated with check (public.support_is_admin() and admin_user_id = auth.uid());

insert into public.deposit_addresses(asset,network,address,label)
values
('USDT','TRC20','TFJwkcAy1ZmSkTLQWJP7nFMvLCXydCNwFD','USDT TRC20'),
('USDT','ERC20','0x8a320cd71c81fba0a8a4ea9b441d9f6e0ab86ad5','USDT ERC20'),
('BTC','Bitcoin','1DbXa7aJvTvuBUJkiQsx96PYmAmRAAmQ39','Bitcoin'),
('ETH','Ethereum / ERC20','0x8a320cd71c81fba0a8a4ea9b441d9f6e0ab86ad5','Ethereum / ERC20')
on conflict (asset,network) do update set address=excluded.address,label=excluded.label,updated_at=now();

create or replace function public.admin_list_crypto_deposits()
returns table (
  id uuid, client_id uuid, client_email text, asset text, network text, deposit_address text,
  amount numeric, txid text, sender_address text, sent_at timestamptz, screenshot_path text, submitted_at timestamptz, status text,
  verified_amount numeric, verified_confirmations integer, reviewed_by uuid, reviewed_at timestamptz,
  review_note text
)
language sql stable security definer set search_path=public
as $$
  select d.id,d.client_id,u.email::text,d.asset,d.network,d.deposit_address,d.amount,d.txid,d.sender_address,
         d.sent_at,d.screenshot_path,d.submitted_at,d.status,d.verified_amount,d.verified_confirmations,d.reviewed_by,d.reviewed_at,d.review_note
  from public.crypto_deposits d
  left join auth.users u on u.id=d.client_id
  where public.support_is_admin()
  order by d.submitted_at desc;
$$;

create or replace function public.admin_review_crypto_deposit(
  p_deposit_id uuid,
  p_status text,
  p_verified_amount numeric default null,
  p_confirmations integer default null,
  p_note text default null
)
returns public.crypto_deposits
language plpgsql security definer set search_path=public
as $$
declare v_row public.crypto_deposits;
begin
  if auth.uid() is null or not public.support_is_admin() then raise exception 'Administrator access required'; end if;
  if p_status not in ('pending','under_review','approved','rejected') then raise exception 'Invalid deposit status'; end if;
  if p_status='approved' and coalesce(p_verified_amount,0) <= 0 then raise exception 'Verified amount is required for approval'; end if;
  update public.crypto_deposits
     set status=p_status,
         verified_amount=case when p_status='approved' then p_verified_amount else verified_amount end,
         verified_confirmations=case when p_confirmations is not null then p_confirmations else verified_confirmations end,
         reviewed_by=auth.uid(), reviewed_at=now(), review_note=left(nullif(trim(coalesce(p_note,'')),''),1000), updated_at=now()
   where id=p_deposit_id returning * into v_row;
  if not found then raise exception 'Deposit not found'; end if;
  insert into public.deposit_review_events(deposit_id,admin_user_id,event_type,note,metadata)
  values(v_row.id,auth.uid(),p_status,left(nullif(trim(coalesce(p_note,'')),''),1000),jsonb_build_object('verified_amount',p_verified_amount,'confirmations',p_confirmations));
  return v_row;
end;
$$;

revoke all on function public.admin_list_crypto_deposits() from public, anon, authenticated;
grant execute on function public.admin_list_crypto_deposits() to authenticated;
revoke all on function public.admin_review_crypto_deposit(uuid,text,numeric,integer,text) from public, anon, authenticated;
grant execute on function public.admin_review_crypto_deposit(uuid,text,numeric,integer,text) to authenticated;

comment on table public.crypto_deposits is 'SmartTrade manual crypto deposit submissions. Approval does not credit a trading balance.';
comment on function public.admin_review_crypto_deposit(uuid,text,numeric,integer,text) is 'Admin review workflow for manual crypto deposits. Real-money balance crediting is intentionally not performed.';
