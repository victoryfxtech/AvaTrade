-- Ava Trading withdrawal settlement verification / repair
-- Run in Supabase SQL Editor after backing up your project.
-- The original phase70-withdrawals.sql already implements Option 2:
-- approval keeps the reservation; status='completed' atomically subtracts
-- total_debit from live_wallets.balance and writes one withdrawal_completed ledger row.
-- This migration deliberately does not recreate wallet tables or alter existing backend integration.
-- First verify the deployed function body:
select pg_get_functiondef('public.admin_review_live_withdrawal(uuid,text,text,text)'::regprocedure);
-- Confirm completed withdrawals and their ledger entries:
select w.id, w.status, w.total_debit, lw.balance, lw.available_balance,
       count(l.id) filter (where l.entry_type='withdrawal_completed') as completion_ledger_entries
from public.live_withdrawals w
join public.live_wallets lw on lw.id=w.wallet_id
left join public.live_wallet_ledger l on l.withdrawal_id=w.id
where w.status='completed'
group by w.id, w.status, w.total_debit, lw.balance, lw.available_balance
order by w.completed_at desc;
-- Expected: each completed withdrawal has exactly one withdrawal_completed ledger entry.
-- If the deployed function does not subtract total_debit in the completed branch,
-- do not deploy a guessed replacement: restore the matching phase70-withdrawals.sql
-- function definition after comparing the schema and policies in your project.
