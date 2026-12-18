create extension if not exists pgcrypto;

alter table public.admin_compliance_cases add column if not exists assigned_to uuid references auth.users(id) on delete set null;
alter table public.admin_compliance_cases add column if not exists resolution text;
alter table public.admin_compliance_cases add column if not exists due_at timestamptz;

create index if not exists admin_compliance_cases_assigned_idx on public.admin_compliance_cases(assigned_to);
create index if not exists admin_compliance_cases_due_idx on public.admin_compliance_cases(due_at);

create table if not exists public.admin_compliance_case_events (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.admin_compliance_cases(id) on delete cascade,
  admin_user_id uuid references auth.users(id) on delete set null,
  event_type text not null check (event_type in ('note','assignment','status_change','priority_change','resolution','evidence')),
  content text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists admin_case_events_case_idx on public.admin_compliance_case_events(case_id, created_at desc);
create index if not exists admin_case_events_type_idx on public.admin_compliance_case_events(event_type);
alter table public.admin_compliance_case_events enable row level security;

drop policy if exists "admins can view compliance case events" on public.admin_compliance_case_events;
create policy "admins can view compliance case events" on public.admin_compliance_case_events for select to authenticated using (public.support_is_admin());

drop policy if exists "admins can insert compliance case events" on public.admin_compliance_case_events;
create policy "admins can insert compliance case events" on public.admin_compliance_case_events for insert to authenticated with check (public.support_is_admin() and admin_user_id=auth.uid());

create or replace function public.admin_get_compliance_cases(
  p_status text default 'all', p_priority text default 'all', p_assignee text default 'all', p_search text default '', p_limit integer default 100
) returns jsonb language plpgsql security definer set search_path=public,auth as $$
declare v_result jsonb;
begin
  if not public.support_is_admin() then raise exception 'access denied'; end if;
  with q as (
    select c.*, coalesce(p.display_name,'Client') display_name, u.email,
           au.email assigned_email,
           r.status verification_status, r.note verification_note
    from public.admin_compliance_cases c
    left join public.client_profiles p on p.user_id=c.client_id
    left join auth.users u on u.id=c.client_id
    left join auth.users au on au.id=c.assigned_to
    left join public.client_verification_requests r on r.id=c.verification_request_id
    where (p_status='all' or c.status=p_status)
      and (p_priority='all' or c.priority=p_priority)
      and (p_assignee='all' or (p_assignee='unassigned' and c.assigned_to is null) or c.assigned_to::text=p_assignee)
      and (p_search='' or lower(coalesce(u.email,'')) like '%'||lower(p_search)||'%' or lower(coalesce(p.display_name,'')) like '%'||lower(p_search)||'%' or lower(c.reason) like '%'||lower(p_search)||'%')
    order by case when c.priority='critical' then 1 when c.priority='high' then 2 when c.due_at is not null and c.due_at<now() then 3 else 4 end, c.updated_at desc
    limit greatest(1,least(p_limit,500))
  ), stats as (
    select count(*) total,
      count(*) filter(where status='open') open_count,
      count(*) filter(where status='under_review') review_count,
      count(*) filter(where status='resolved') resolved_count,
      count(*) filter(where status='dismissed') dismissed_count,
      count(*) filter(where priority in ('high','critical') and status in ('open','under_review')) high_risk_count,
      count(*) filter(where due_at is not null and due_at<now() and status in ('open','under_review')) overdue_count
    from public.admin_compliance_cases
  )
  select jsonb_build_object('summary',(select to_jsonb(stats) from stats),'cases',coalesce((select jsonb_agg(to_jsonb(q)) from q),'[]'::jsonb),'generated_at',now()) into v_result;
  return v_result;
end; $$;

create or replace function public.admin_update_compliance_case_ops(
  p_case_id uuid, p_status text, p_priority text, p_assigned_to uuid default null, p_due_at timestamptz default null, p_notes text default null, p_resolution text default null
) returns jsonb language plpgsql security definer set search_path=public,auth as $$
declare old_status text; old_priority text; v_client uuid;
begin
  if not public.support_is_admin() then raise exception 'access denied'; end if;
  if p_status not in ('open','under_review','resolved','dismissed') then raise exception 'invalid status'; end if;
  if p_priority not in ('low','normal','high','critical') then raise exception 'invalid priority'; end if;
  select status,priority,client_id into old_status,old_priority,v_client from public.admin_compliance_cases where id=p_case_id;
  if v_client is null then raise exception 'case not found'; end if;
  if p_assigned_to is not null and not exists(select 1 from public.support_admins where user_id=p_assigned_to) then raise exception 'assignee is not an administrator'; end if;
  update public.admin_compliance_cases set status=p_status,priority=p_priority,assigned_to=p_assigned_to,due_at=p_due_at,notes=coalesce(p_notes,notes),resolution=case when p_status in ('resolved','dismissed') then coalesce(p_resolution,resolution) else resolution end,updated_by=auth.uid(),updated_at=now() where id=p_case_id;
  if old_status is distinct from p_status then insert into public.admin_compliance_case_events(case_id,admin_user_id,event_type,content,metadata) values(p_case_id,auth.uid(),'status_change',p_status,jsonb_build_object('from',old_status,'to',p_status)); end if;
  if old_priority is distinct from p_priority then insert into public.admin_compliance_case_events(case_id,admin_user_id,event_type,content,metadata) values(p_case_id,auth.uid(),'priority_change',p_priority,jsonb_build_object('from',old_priority,'to',p_priority)); end if;
  insert into public.admin_compliance_case_events(case_id,admin_user_id,event_type,content,metadata) values(p_case_id,auth.uid(),'assignment',coalesce(p_assigned_to::text,'Unassigned'),jsonb_build_object('assigned_to',p_assigned_to,'due_at',p_due_at));
  if p_notes is not null and length(trim(p_notes))>0 then insert into public.admin_compliance_case_events(case_id,admin_user_id,event_type,content) values(p_case_id,auth.uid(),'note',p_notes); end if;
  if p_status in ('resolved','dismissed') and p_resolution is not null and length(trim(p_resolution))>0 then insert into public.admin_compliance_case_events(case_id,admin_user_id,event_type,content) values(p_case_id,auth.uid(),'resolution',p_resolution); end if;
  begin perform public.admin_record_audit_event('compliance_case_ops_updated','compliance_case',p_case_id,jsonb_build_object('status',p_status,'priority',p_priority,'assigned_to',p_assigned_to)); exception when others then null; end;
  return jsonb_build_object('success',true,'case_id',p_case_id);
end; $$;

create or replace function public.admin_add_compliance_case_evidence(p_case_id uuid,p_label text,p_reference text,p_description text default null) returns jsonb language plpgsql security definer set search_path=public,auth as $$
begin
  if not public.support_is_admin() then raise exception 'access denied'; end if;
  if not exists(select 1 from public.admin_compliance_cases where id=p_case_id) then raise exception 'case not found'; end if;
  insert into public.admin_compliance_case_events(case_id,admin_user_id,event_type,content,metadata) values(p_case_id,auth.uid(),'evidence',p_description,jsonb_build_object('label',p_label,'reference',p_reference));
  return jsonb_build_object('success',true);
end; $$;

create or replace function public.admin_get_compliance_case_events(p_case_id uuid) returns jsonb language plpgsql security definer set search_path=public,auth as $$
begin
  if not public.support_is_admin() then raise exception 'access denied'; end if;
  return coalesce((select jsonb_agg(to_jsonb(e) order by e.created_at desc) from public.admin_compliance_case_events e where e.case_id=p_case_id),'[]'::jsonb);
end; $$;

revoke all on function public.admin_get_compliance_cases(text,text,text,text,integer) from public,anon;
revoke all on function public.admin_update_compliance_case_ops(uuid,text,text,uuid,timestamptz,text,text) from public,anon;
revoke all on function public.admin_add_compliance_case_evidence(uuid,text,text,text) from public,anon;
revoke all on function public.admin_get_compliance_case_events(uuid) from public,anon;
grant execute on function public.admin_get_compliance_cases(text,text,text,text,integer) to authenticated;
grant execute on function public.admin_update_compliance_case_ops(uuid,text,text,uuid,timestamptz,text,text) to authenticated;
grant execute on function public.admin_add_compliance_case_evidence(uuid,text,text,text) to authenticated;
grant execute on function public.admin_get_compliance_case_events(uuid) to authenticated;
