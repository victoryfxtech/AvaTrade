create extension if not exists pgcrypto;

create table if not exists public.admin_compliance_cases (
  id uuid primary key default gen_random_uuid(),
  verification_request_id uuid references public.client_verification_requests(id) on delete set null,
  client_id uuid references auth.users(id) on delete set null,
  status text not null default 'open' check (status in ('open','under_review','resolved','dismissed')),
  priority text not null default 'normal' check (priority in ('low','normal','high','critical')),
  reason text not null,
  notes text,
  created_by uuid references auth.users(id) on delete set null,
  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists admin_compliance_cases_status_idx on public.admin_compliance_cases(status);
create index if not exists admin_compliance_cases_priority_idx on public.admin_compliance_cases(priority);
create index if not exists admin_compliance_cases_client_idx on public.admin_compliance_cases(client_id);

alter table public.admin_compliance_cases enable row level security;

drop policy if exists "admins can view compliance cases" on public.admin_compliance_cases;
create policy "admins can view compliance cases" on public.admin_compliance_cases
for select to authenticated using (public.support_is_admin());

drop policy if exists "admins can insert compliance cases" on public.admin_compliance_cases;
create policy "admins can insert compliance cases" on public.admin_compliance_cases
for insert to authenticated with check (public.support_is_admin() and created_by = auth.uid());

drop policy if exists "admins can update compliance cases" on public.admin_compliance_cases;
create policy "admins can update compliance cases" on public.admin_compliance_cases
for update to authenticated using (public.support_is_admin()) with check (public.support_is_admin());

create or replace function public.admin_get_compliance_operations(
  p_status text default 'all',
  p_priority text default 'all',
  p_search text default '',
  p_limit integer default 100
) returns jsonb
language plpgsql security definer set search_path = public, auth
as $$
declare v_result jsonb;
begin
  if not public.support_is_admin() then raise exception 'access denied'; end if;
  with req as (
    select r.id, r.user_id, r.status, r.note, r.created_at, r.updated_at,
           coalesce(p.display_name,'') as display_name,
           coalesce(p.phone,'') as phone,
           coalesce(p.country,'') as country,
           u.email
    from public.client_verification_requests r
    left join public.client_profiles p on p.user_id=r.user_id
    left join auth.users u on u.id=r.user_id
  ), cases as (
    select c.* from public.admin_compliance_cases c
  ), stats as (
    select
      count(*) filter (where r.status='pending') pending_requests,
      count(*) filter (where r.status='approved') approved_requests,
      count(*) filter (where r.status='rejected') rejected_requests,
      count(*) filter (where r.status='cancelled') cancelled_requests,
      (select count(*) from cases c where c.status in ('open','under_review')) open_cases,
      (select count(*) from cases c where c.priority in ('high','critical') and c.status in ('open','under_review')) high_priority_cases
    from req r
  ), queue as (
    select r.*, c.id case_id, coalesce(c.status, case when r.status='pending' then 'open' else 'resolved' end) case_status,
      coalesce(c.priority, case when r.status='pending' then 'high' else 'normal' end) priority,
      c.reason case_reason, c.notes case_notes, c.created_at case_created_at, c.updated_at case_updated_at
    from req r left join lateral (
      select c.* from cases c where c.verification_request_id=r.id order by c.created_at desc limit 1
    ) c on true
    where (p_status='all' or r.status=p_status or coalesce(c.status,'')=p_status)
      and (p_priority='all' or coalesce(c.priority,'normal')=p_priority)
      and (p_search='' or lower(coalesce(r.email,'')) like '%'||lower(p_search)||'%' or lower(coalesce(r.display_name,'')) like '%'||lower(p_search)||'%')
    order by case when coalesce(c.priority,'normal')='critical' then 1 when coalesce(c.priority,'normal')='high' then 2 when r.status='pending' then 3 else 4 end, r.updated_at desc
    limit greatest(1, least(p_limit,500))
  )
  select jsonb_build_object(
    'summary',(select to_jsonb(s) from stats s),
    'queue',coalesce((select jsonb_agg(to_jsonb(q)) from queue q),'[]'::jsonb),
    'generated_at',now()
  ) into v_result;
  return v_result;
end; $$;

create or replace function public.admin_create_compliance_case(
  p_verification_request_id uuid,
  p_priority text,
  p_reason text,
  p_notes text default null
) returns jsonb
language plpgsql security definer set search_path = public, auth
as $$
declare v_client uuid; v_id uuid;
begin
  if not public.support_is_admin() then raise exception 'access denied'; end if;
  if p_priority not in ('low','normal','high','critical') then raise exception 'invalid priority'; end if;
  select user_id into v_client from public.client_verification_requests where id=p_verification_request_id;
  if v_client is null then raise exception 'verification request not found'; end if;
  insert into public.admin_compliance_cases(verification_request_id,client_id,status,priority,reason,notes,created_by,updated_by)
  values(p_verification_request_id,v_client,'open',p_priority,p_reason,p_notes,auth.uid(),auth.uid()) returning id into v_id;
  begin perform public.admin_record_audit_event('compliance_case_created','verification_request',p_verification_request_id,jsonb_build_object('case_id',v_id,'priority',p_priority)); exception when others then null; end;
  return jsonb_build_object('success',true,'case_id',v_id);
end; $$;

create or replace function public.admin_update_compliance_case(
  p_case_id uuid,
  p_status text,
  p_priority text,
  p_notes text default null
) returns jsonb
language plpgsql security definer set search_path = public, auth
as $$
declare v_req uuid;
begin
  if not public.support_is_admin() then raise exception 'access denied'; end if;
  if p_status not in ('open','under_review','resolved','dismissed') then raise exception 'invalid status'; end if;
  if p_priority not in ('low','normal','high','critical') then raise exception 'invalid priority'; end if;
  update public.admin_compliance_cases set status=p_status, priority=p_priority, notes=p_notes, updated_by=auth.uid(), updated_at=now() where id=p_case_id returning verification_request_id into v_req;
  if v_req is null then raise exception 'case not found'; end if;
  begin perform public.admin_record_audit_event('compliance_case_updated','verification_request',v_req,jsonb_build_object('case_id',p_case_id,'status',p_status,'priority',p_priority)); exception when others then null; end;
  return jsonb_build_object('success',true,'case_id',p_case_id);
end; $$;

revoke all on function public.admin_get_compliance_operations(text,text,text,integer) from public, anon;
revoke all on function public.admin_create_compliance_case(uuid,text,text,text) from public, anon;
revoke all on function public.admin_update_compliance_case(uuid,text,text,text) from public, anon;
grant execute on function public.admin_get_compliance_operations(text,text,text,integer) to authenticated;
grant execute on function public.admin_create_compliance_case(uuid,text,text,text) to authenticated;
grant execute on function public.admin_update_compliance_case(uuid,text,text,text) to authenticated;
