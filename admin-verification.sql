-- SmartTrade Phase 37 — Advanced Admin Verification & KYC Management Center
-- Secure administrator-only review and decision workflow for client verification requests.

create index if not exists client_verification_requests_status_idx
  on public.client_verification_requests(status, created_at desc);

create or replace function public.admin_get_verification_center(
  p_status text default 'pending',
  p_search text default null,
  p_limit integer default 50,
  p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, auth
as $$
declare
  v_status text := lower(trim(coalesce(p_status, 'pending')));
  v_search text := lower(trim(coalesce(p_search, '')));
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
  v_rows jsonb;
  v_total integer;
  v_summary jsonb;
begin
  if auth.uid() is null or not public.support_is_admin() then
    raise exception 'administrator access required';
  end if;

  if v_status not in ('all','pending','approved','rejected','cancelled') then
    v_status := 'pending';
  end if;

  select count(*)::integer into v_total
  from public.client_verification_requests r
  left join auth.users u on u.id = r.user_id
  where (v_status = 'all' or r.status = v_status)
    and (
      v_search = ''
      or lower(coalesce(u.email,'')) like '%' || v_search || '%'
      or r.user_id::text ilike '%' || v_search || '%'
      or r.id::text ilike '%' || v_search || '%'
      or lower(coalesce(r.note,'')) like '%' || v_search || '%'
    );

  select jsonb_build_object(
    'total', count(*) filter (where r.status = 'pending'),
    'approved', count(*) filter (where r.status = 'approved'),
    'rejected', count(*) filter (where r.status = 'rejected'),
    'cancelled', count(*) filter (where r.status = 'cancelled'),
    'all_requests', count(*)
  ) into v_summary
  from public.client_verification_requests r;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc), '[]'::jsonb)
  into v_rows
  from (
    select
      r.id,
      r.user_id,
      r.status,
      r.note,
      r.created_at,
      r.updated_at,
      u.email,
      u.email_confirmed_at,
      u.created_at as account_created_at,
      u.last_sign_in_at,
      p.display_name,
      p.phone,
      p.country,
      p.timezone,
      p.updated_at as profile_updated_at,
      (
        case when nullif(trim(coalesce(p.display_name,'')), '') is not null then 1 else 0 end +
        case when nullif(trim(coalesce(p.phone,'')), '') is not null then 1 else 0 end +
        case when nullif(trim(coalesce(p.country,'')), '') is not null then 1 else 0 end +
        case when nullif(trim(coalesce(p.timezone,'')), '') is not null then 1 else 0 end
      )::integer as profile_completed_fields,
      case
        when u.email_confirmed_at is not null
         and nullif(trim(coalesce(p.display_name,'')), '') is not null
         and nullif(trim(coalesce(p.phone,'')), '') is not null
         and nullif(trim(coalesce(p.country,'')), '') is not null
         and nullif(trim(coalesce(p.timezone,'')), '') is not null
        then true else false
      end as ready_for_review
    from public.client_verification_requests r
    left join auth.users u on u.id = r.user_id
    left join public.client_profiles p on p.user_id = r.user_id
    where (v_status = 'all' or r.status = v_status)
      and (
        v_search = ''
        or lower(coalesce(u.email,'')) like '%' || v_search || '%'
        or r.user_id::text ilike '%' || v_search || '%'
        or r.id::text ilike '%' || v_search || '%'
        or lower(coalesce(r.note,'')) like '%' || v_search || '%'
      )
    order by r.created_at desc
    limit v_limit offset v_offset
  ) x;

  return jsonb_build_object(
    'summary', v_summary,
    'rows', v_rows,
    'total_filtered', v_total,
    'limit', v_limit,
    'offset', v_offset,
    'generated_at', now()
  );
end;
$$;

revoke all on function public.admin_get_verification_center(text,text,integer,integer) from public;
grant execute on function public.admin_get_verification_center(text,text,integer,integer) to authenticated;

create or replace function public.admin_review_verification_request(
  p_request_id uuid,
  p_status text,
  p_note text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, auth
as $$
declare
  v_status text := lower(trim(coalesce(p_status, '')));
  v_user_id uuid;
  v_old_status text;
  v_email text;
  v_note text := nullif(left(trim(coalesce(p_note,'')), 500), '');
  v_result jsonb;
begin
  if auth.uid() is null or not public.support_is_admin() then
    raise exception 'administrator access required';
  end if;

  if p_request_id is null then
    raise exception 'request id is required';
  end if;

  if v_status not in ('approved','rejected','cancelled') then
    raise exception 'invalid review status';
  end if;

  select r.user_id, r.status
    into v_user_id, v_old_status
  from public.client_verification_requests r
  where r.id = p_request_id
  for update;

  if v_user_id is null then
    raise exception 'verification request not found';
  end if;

  select u.email into v_email from auth.users u where u.id = v_user_id;

  if v_old_status <> 'pending' then
    raise exception 'only pending verification requests can be reviewed';
  end if;

  update public.client_verification_requests
  set status = v_status,
      note = coalesce(v_note, note),
      updated_at = now()
  where id = p_request_id;

  insert into public.admin_audit_log(admin_user_id, action, target_type, target_id, metadata)
  values (
    auth.uid(),
    'verification_' || v_status,
    'verification_request',
    p_request_id,
    jsonb_build_object(
      'client_user_id', v_user_id,
      'client_email', v_email,
      'previous_status', v_old_status,
      'new_status', v_status,
      'note', v_note
    )
  );

  -- Best-effort client notification. A notification failure must not undo the review decision.
  begin
    if to_regprocedure('public.admin_send_notification(text,text,text,uuid,boolean)') is not null then
      perform public.admin_send_notification(
        case when v_status = 'approved' then 'Verification approved'
             when v_status = 'rejected' then 'Verification requires attention'
             else 'Verification request cancelled' end,
        case when v_status = 'approved' then 'Your SmartTrade verification request has been approved.'
             when v_status = 'rejected' then coalesce(v_note, 'Your SmartTrade verification request was not approved. Please review the request details and contact support if needed.')
             else coalesce(v_note, 'Your SmartTrade verification request was cancelled by an administrator.') end,
        'security',
        v_user_id,
        true
      );
    end if;
  exception when others then
    null;
  end;

  select jsonb_build_object(
    'id', r.id,
    'user_id', r.user_id,
    'status', r.status,
    'note', r.note,
    'created_at', r.created_at,
    'updated_at', r.updated_at,
    'email', u.email
  ) into v_result
  from public.client_verification_requests r
  left join auth.users u on u.id = r.user_id
  where r.id = p_request_id;

  return v_result;
end;
$$;

revoke all on function public.admin_review_verification_request(uuid,text,text) from public;
grant execute on function public.admin_review_verification_request(uuid,text,text) to authenticated;

comment on function public.admin_get_verification_center(text,text,integer,integer) is 'SmartTrade administrator-only verification/KYC review queue with client identity and profile readiness details.';
comment on function public.admin_review_verification_request(uuid,text,text) is 'SmartTrade administrator-only verification decision workflow with audit logging and best-effort client notification.';
