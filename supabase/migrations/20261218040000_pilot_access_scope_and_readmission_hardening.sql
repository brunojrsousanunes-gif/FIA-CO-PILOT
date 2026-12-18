begin;

-- A SECURITY DEFINER predicate lets the RLS policy inspect the private allowlist
-- without granting authenticated users direct table access.
create or replace function private.is_enabled_pilot_scope(target_organization uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select target_organization is not null and exists (
    select 1
    from private.pilot_access_scopes s
    join public.organizations org
      on org.id = s.organization_id
     and org.is_synthetic = true
     and org.status = 'active'
    where s.organization_id = target_organization
      and s.is_enabled
  );
$function$;

revoke all on function private.is_enabled_pilot_scope(uuid) from public, anon;
grant execute on function private.is_enabled_pilot_scope(uuid) to authenticated;

drop policy if exists pilot_access_requests_self_insert on public.pilot_access_requests;
create policy pilot_access_requests_self_insert
on public.pilot_access_requests
for insert
to authenticated
with check (
  user_id = (select auth.uid())
  and requested_member_role = 'member'
  and status = 'pending'
  and private.is_enabled_pilot_scope(organization_id)
);

-- Keep the SECURITY DEFINER RPC constrained independently of RLS.
-- Scope validation happens before profile/request writes.
create or replace function private.request_pilot_access(
  target_demo_code text,
  target_display_name text
)
returns public.pilot_access_requests
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  target_org uuid;
  result public.pilot_access_requests;
begin
  if caller is null then
    raise exception 'AUTH_REQUIRED' using errcode = '42501';
  end if;
  if target_demo_code is null or target_display_name is null
     or pg_catalog.char_length(pg_catalog.btrim(target_display_name)) not between 2 and 120 then
    raise exception 'INVALID_DISPLAY_NAME_OR_ORGANIZATION' using errcode = '22023';
  end if;

  select o.id into target_org
  from public.organizations o
  where o.demo_code = target_demo_code
    and o.is_synthetic = true
    and o.status = 'active';

  if target_org is null then
    raise exception 'PILOT_ORGANIZATION_NOT_AVAILABLE' using errcode = '22023';
  end if;

  if not private.is_enabled_pilot_scope(target_org) then
    raise exception 'PILOT_ORGANIZATION_SCOPE_DISABLED' using errcode = '42501';
  end if;

  insert into public.profiles(user_id, display_name, platform_role)
  values (caller, pg_catalog.btrim(target_display_name), 'member')
  on conflict (user_id) do update
    set display_name = excluded.display_name,
        updated_at = pg_catalog.now()
    where profiles.user_id = caller;

  insert into public.pilot_access_requests(user_id, organization_id)
  values (caller, target_org)
  on conflict (user_id) where status = 'pending'
  do update set organization_id = excluded.organization_id,
                updated_at = pg_catalog.now()
  returning * into result;

  if result.id is null then
    raise exception 'PILOT_ACCESS_REQUEST_NOT_SAVED' using errcode = '23514';
  end if;
  return result;
end;
$function$;

revoke all on function private.request_pilot_access(text, text) from public, anon, authenticated;
grant usage on schema private to authenticated;
grant execute on function private.request_pilot_access(text, text) to authenticated;

-- A fresh approved request may reactivate only a member row that was revoked
-- under a prior pilot grant. Expired-but-not-yet-recorded grants are finalized
-- here so their audit event and partial unique index are handled atomically.
create or replace function private.approve_pilot_access_request(
  target_request uuid,
  target_expires_at timestamptz,
  target_request_key uuid
) returns uuid
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  request_row public.pilot_access_requests;
  existing_grant private.pilot_access_grants;
  created_grant private.pilot_access_grants;
  existing_membership public.organization_members;
  expired_grant private.pilot_access_grants;
  expired_event_key uuid;
begin
  if current_user <> 'postgres' then
    raise exception 'DATABASE_OPERATOR_REQUIRED' using errcode = '42501';
  end if;
  if target_request is null or target_request_key is null
     or target_expires_at is null
     or target_expires_at <= statement_timestamp()
     or target_expires_at > statement_timestamp() + interval '14 days' then
    raise exception 'INVALID_PILOT_GRANT_EXPIRY_OR_REQUEST' using errcode = '22023';
  end if;

  select * into request_row
  from public.pilot_access_requests
  where id = target_request
  for update;

  if not found then
    raise exception 'PILOT_ACCESS_REQUEST_NOT_FOUND' using errcode = 'P0002';
  end if;

  select * into existing_grant
  from private.pilot_access_grants
  where request_id = target_request
  for update;

  if found then
    if existing_grant.request_key = target_request_key
       and existing_grant.expires_at = target_expires_at then
      return existing_grant.id;
    end if;
    raise exception 'PILOT_ACCESS_REQUEST_ALREADY_GRANTED' using errcode = '23505';
  end if;

  if request_row.status <> 'pending'
     or request_row.requested_member_role <> 'member' then
    raise exception 'PILOT_ACCESS_REQUEST_NOT_PENDING_MEMBER' using errcode = '23514';
  end if;

  if not private.is_enabled_pilot_scope(request_row.organization_id) then
    raise exception 'PILOT_ORGANIZATION_SCOPE_DISABLED' using errcode = '42501';
  end if;

  if not exists (
    select 1 from auth.users u
    where u.id = request_row.user_id
      and u.email_confirmed_at is not null
  ) then
    raise exception 'VERIFIED_EMAIL_REQUIRED' using errcode = '42501';
  end if;

  for expired_grant in
    select *
    from private.pilot_access_grants
    where user_id = request_row.user_id
      and organization_id = request_row.organization_id
      and revoked_at is null
      and expired_at is null
      and expires_at <= statement_timestamp()
    for update
  loop
    update private.pilot_access_grants
    set expired_at = statement_timestamp()
    where id = expired_grant.id;

    expired_event_key := pg_catalog.gen_random_uuid();
    insert into private.pilot_access_events (
      grant_id, request_id, user_id, organization_id,
      event_type, actor_db_role, request_key, event_data
    )
    values (
      expired_grant.id, expired_grant.request_id, expired_grant.user_id,
      expired_grant.organization_id, 'expired', current_user,
      expired_event_key,
      pg_catalog.jsonb_build_object('expires_at', expired_grant.expires_at,
                                    'finalized_during_readmission', true)
    );
  end loop;

  -- If an expired grant had not yet been processed by the scheduled/manual
  -- recorder, close the stale membership before deciding whether it can return.
  update public.organization_members om
  set status = 'revoked'
  where om.organization_id = request_row.organization_id
    and om.user_id = request_row.user_id
    and om.member_role = 'member'
    and om.status = 'active'
    and exists (
      select 1
      from private.pilot_access_grants expired
      where expired.user_id = request_row.user_id
        and expired.organization_id = request_row.organization_id
        and expired.expired_at is not null
    )
    and not exists (
      select 1
      from private.pilot_access_grants live
      where live.user_id = request_row.user_id
        and live.organization_id = request_row.organization_id
        and live.revoked_at is null
        and live.expired_at is null
        and live.expires_at > statement_timestamp()
    );

  if exists (
    select 1
    from private.pilot_access_grants g
    where g.user_id = request_row.user_id
      and g.organization_id = request_row.organization_id
      and g.revoked_at is null
      and g.expired_at is null
      and g.expires_at > statement_timestamp()
  ) then
    raise exception 'PILOT_ACCESS_GRANT_ALREADY_ACTIVE' using errcode = '23505';
  end if;

  select * into existing_membership
  from public.organization_members om
  where om.organization_id = request_row.organization_id
    and om.user_id = request_row.user_id
  for update;

  if found then
    if existing_membership.member_role <> 'member'
       or existing_membership.status <> 'revoked'
       or not exists (
         select 1
         from private.pilot_access_grants prior
         where prior.user_id = request_row.user_id
           and prior.organization_id = request_row.organization_id
           and (prior.revoked_at is not null or prior.expired_at is not null)
       ) then
      raise exception 'ORGANIZATION_MEMBERSHIP_ALREADY_EXISTS' using errcode = '23505';
    end if;
  end if;

  insert into private.pilot_access_grants (
    request_id, user_id, organization_id, request_key,
    approved_by_db_role, expires_at
  )
  values (
    request_row.id, request_row.user_id, request_row.organization_id,
    target_request_key, current_user, target_expires_at
  )
  returning * into created_grant;

  if found then
    update public.organization_members
    set status = 'active'
    where organization_id = request_row.organization_id
      and user_id = request_row.user_id
      and member_role = 'member'
      and status = 'revoked';

    if not found then
      insert into public.organization_members (organization_id, user_id, member_role, status)
      values (request_row.organization_id, request_row.user_id, 'member', 'active');
    end if;
  end if;

  update public.pilot_access_requests
  set status = 'approved',
      reviewed_by = null,
      reviewed_at = statement_timestamp(),
      approval_source = 'database_operator',
      updated_at = statement_timestamp()
  where id = request_row.id;

  insert into private.pilot_access_events (
    grant_id, request_id, user_id, organization_id,
    event_type, actor_db_role, request_key, event_data
  )
  values (
    created_grant.id, request_row.id, request_row.user_id, request_row.organization_id,
    'granted', current_user, target_request_key,
    pg_catalog.jsonb_build_object('expires_at', target_expires_at,
                                  'approval_source', 'database_operator',
                                  'membership_reactivated', existing_membership.user_id is not null)
  );

  return created_grant.id;
end;
$function$;

revoke all on function private.approve_pilot_access_request(uuid, timestamptz, uuid)
  from public, anon, authenticated;

commit;
