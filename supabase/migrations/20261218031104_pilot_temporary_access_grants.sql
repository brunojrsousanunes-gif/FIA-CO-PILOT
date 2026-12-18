begin;

-- A database-operator approval is distinct from a human CEO review.
alter table public.pilot_access_requests
  add column if not exists approval_source text;

update public.pilot_access_requests
set approval_source = 'human'
where status in ('approved','rejected')
  and reviewed_by is not null
  and approval_source is null;

alter table public.pilot_access_requests
  drop constraint if exists pilot_access_requests_check;

alter table public.pilot_access_requests
  add constraint pilot_access_requests_review_state_check
  check (
    (status = 'pending' and reviewed_by is null and reviewed_at is null and approval_source is null)
    or (status = 'approved' and reviewed_at is not null
        and ((reviewed_by is not null and approval_source = 'human')
          or (reviewed_by is null and approval_source = 'database_operator')))
    or (status = 'rejected' and reviewed_by is not null and reviewed_at is not null
        and approval_source = 'human')
    or (status = 'cancelled' and reviewed_at is not null)
  );

alter table public.pilot_access_requests
  add constraint pilot_access_requests_approval_source_check
  check (approval_source is null or approval_source in ('human','database_operator'));

create table private.pilot_access_scopes (
  organization_id uuid primary key references public.organizations(id) on delete restrict,
  is_enabled boolean not null default false,
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),
  constraint pilot_access_scopes_test_allowlist_check
    check (organization_id in (
      'e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid,
      'd53194d1-cf4b-4942-b57e-3a835df350a8'::uuid,
      '8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6'::uuid
    ))
);

create table private.pilot_access_grants (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null unique references public.pilot_access_requests(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete cascade,
  organization_id uuid not null references public.organizations(id) on delete restrict,
  request_key uuid not null unique,
  approved_at timestamptz not null default statement_timestamp(),
  approved_by_db_role text not null,
  expires_at timestamptz not null,
  revoked_at timestamptz,
  revoked_by_db_role text,
  revoke_reason text,
  expired_at timestamptz,
  constraint pilot_access_grants_expiry_check
    check (expires_at > approved_at and expires_at <= approved_at + interval '14 days'),
  constraint pilot_access_grants_revocation_check
    check ((revoked_at is null and revoked_by_db_role is null and revoke_reason is null)
        or (revoked_at is not null and revoked_by_db_role is not null and revoke_reason is not null)),
  constraint pilot_access_grants_terminal_state_check
    check (not (revoked_at is not null and expired_at is not null))
);

create unique index pilot_access_grants_one_live_user_org
  on private.pilot_access_grants(user_id, organization_id)
  where revoked_at is null and expired_at is null;

create index pilot_access_grants_expiry_idx
  on private.pilot_access_grants(expires_at)
  where revoked_at is null and expired_at is null;

create table private.pilot_access_events (
  id bigint generated always as identity primary key,
  grant_id uuid not null references private.pilot_access_grants(id) on delete restrict,
  request_id uuid not null references public.pilot_access_requests(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  organization_id uuid not null references public.organizations(id) on delete restrict,
  event_type text not null check (event_type in ('granted','revoked','expired')),
  actor_db_role text not null,
  request_key uuid not null unique,
  event_data jsonb not null default '{}'::jsonb check (jsonb_typeof(event_data) = 'object'),
  created_at timestamptz not null default statement_timestamp()
);

alter table private.pilot_access_scopes enable row level security;
alter table private.pilot_access_grants enable row level security;
alter table private.pilot_access_events enable row level security;

revoke all on private.pilot_access_scopes, private.pilot_access_grants, private.pilot_access_events
  from public, anon, authenticated;

create or replace function private.has_active_pilot_access(target_organization uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select (select auth.uid()) is not null
    and exists (
      select 1
      from private.pilot_access_scopes s
      join private.pilot_access_grants g
        on g.organization_id = s.organization_id
       and g.user_id = (select auth.uid())
      join public.organizations org
        on org.id = s.organization_id
       and org.status = 'active'
       and org.is_synthetic = true
      join public.organization_members om
        on om.organization_id = s.organization_id
       and om.user_id = (select auth.uid())
       and om.member_role = 'member'
       and om.status = 'active'
      join auth.users u
        on u.id = g.user_id
       and u.email_confirmed_at is not null
      where s.organization_id = target_organization
        and s.is_enabled
        and g.revoked_at is null
        and g.expired_at is null
        and g.expires_at > statement_timestamp()
    );
$function$;

revoke all on function private.has_active_pilot_access(uuid) from public, anon;
grant execute on function private.has_active_pilot_access(uuid) to authenticated;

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

  if not exists (
    select 1
    from private.pilot_access_scopes s
    join public.organizations org on org.id = s.organization_id
    where s.organization_id = request_row.organization_id
      and s.is_enabled
      and org.is_synthetic = true
      and org.status = 'active'
  ) then
    raise exception 'PILOT_ORGANIZATION_SCOPE_DISABLED' using errcode = '42501';
  end if;

  if not exists (
    select 1 from auth.users u
    where u.id = request_row.user_id
      and u.email_confirmed_at is not null
  ) then
    raise exception 'VERIFIED_EMAIL_REQUIRED' using errcode = '42501';
  end if;

  if exists (
    select 1 from public.organization_members om
    where om.organization_id = request_row.organization_id
      and om.user_id = request_row.user_id
  ) then
    raise exception 'ORGANIZATION_MEMBERSHIP_ALREADY_EXISTS' using errcode = '23505';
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

  insert into public.organization_members (organization_id, user_id, member_role, status)
  values (request_row.organization_id, request_row.user_id, 'member', 'active');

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
    jsonb_build_object('expires_at', target_expires_at, 'approval_source', 'database_operator')
  );

  return created_grant.id;
end;
$function$;

revoke all on function private.approve_pilot_access_request(uuid, timestamptz, uuid)
  from public, anon, authenticated;

create or replace function private.revoke_pilot_access(
  target_grant uuid,
  target_reason text,
  target_request_key uuid
) returns uuid
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  grant_row private.pilot_access_grants;
  existing_event private.pilot_access_events;
begin
  if current_user <> 'postgres' then
    raise exception 'DATABASE_OPERATOR_REQUIRED' using errcode = '42501';
  end if;
  if target_grant is null or target_request_key is null
     or target_reason is null
     or char_length(pg_catalog.btrim(target_reason)) not between 3 and 500 then
    raise exception 'INVALID_PILOT_ACCESS_REVOCATION' using errcode = '22023';
  end if;

  select * into existing_event
  from private.pilot_access_events
  where request_key = target_request_key;

  if found then
    if existing_event.grant_id = target_grant and existing_event.event_type = 'revoked' then
      return target_grant;
    end if;
    raise exception 'PILOT_ACCESS_REQUEST_KEY_REUSED' using errcode = '22023';
  end if;

  select * into grant_row
  from private.pilot_access_grants
  where id = target_grant
  for update;

  if not found then
    raise exception 'PILOT_ACCESS_GRANT_NOT_FOUND' using errcode = 'P0002';
  end if;
  if grant_row.revoked_at is not null or grant_row.expired_at is not null
     or grant_row.expires_at <= statement_timestamp() then
    raise exception 'PILOT_ACCESS_GRANT_NOT_ACTIVE' using errcode = '23514';
  end if;

  update private.pilot_access_grants
  set revoked_at = statement_timestamp(),
      revoked_by_db_role = current_user,
      revoke_reason = pg_catalog.btrim(target_reason)
  where id = target_grant;

  if not exists (
    select 1 from private.pilot_access_grants other
    where other.user_id = grant_row.user_id
      and other.organization_id = grant_row.organization_id
      and other.id <> target_grant
      and other.revoked_at is null
      and other.expired_at is null
      and other.expires_at > statement_timestamp()
  ) then
    update public.organization_members
    set status = 'revoked'
    where organization_id = grant_row.organization_id
      and user_id = grant_row.user_id
      and member_role = 'member'
      and status = 'active';
  end if;

  insert into private.pilot_access_events (
    grant_id, request_id, user_id, organization_id,
    event_type, actor_db_role, request_key, event_data
  )
  values (
    grant_row.id, grant_row.request_id, grant_row.user_id, grant_row.organization_id,
    'revoked', current_user, target_request_key,
    jsonb_build_object('reason', pg_catalog.btrim(target_reason))
  );

  return target_grant;
end;
$function$;

revoke all on function private.revoke_pilot_access(uuid, text, uuid)
  from public, anon, authenticated;

create or replace function private.record_expired_pilot_access()
returns integer
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  grant_row private.pilot_access_grants;
  recorded_count integer := 0;
  event_key uuid;
begin
  if current_user <> 'postgres' then
    raise exception 'DATABASE_OPERATOR_REQUIRED' using errcode = '42501';
  end if;

  for grant_row in
    select * from private.pilot_access_grants
    where revoked_at is null
      and expired_at is null
      and expires_at <= statement_timestamp()
    for update
  loop
    update private.pilot_access_grants
    set expired_at = statement_timestamp()
    where id = grant_row.id;

    if not exists (
      select 1 from private.pilot_access_grants other
      where other.user_id = grant_row.user_id
        and other.organization_id = grant_row.organization_id
        and other.id <> grant_row.id
        and other.revoked_at is null
        and other.expired_at is null
        and other.expires_at > statement_timestamp()
    ) then
      update public.organization_members
      set status = 'revoked'
      where organization_id = grant_row.organization_id
        and user_id = grant_row.user_id
        and member_role = 'member'
        and status = 'active';
    end if;

    event_key := pg_catalog.gen_random_uuid();
    insert into private.pilot_access_events (
      grant_id, request_id, user_id, organization_id,
      event_type, actor_db_role, request_key, event_data
    )
    values (
      grant_row.id, grant_row.request_id, grant_row.user_id, grant_row.organization_id,
      'expired', current_user, event_key,
      jsonb_build_object('expires_at', grant_row.expires_at)
    );
    recorded_count := recorded_count + 1;
  end loop;

  return recorded_count;
end;
$function$;

revoke all on function private.record_expired_pilot_access() from public, anon, authenticated;

create or replace function private.is_org_member(target_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select (select auth.uid()) is not null and exists (
    select 1
    from public.organizations org
    join public.organization_members om
      on om.organization_id = org.id
    where org.id = target_org
      and org.status = 'active'
      and om.user_id = (select auth.uid())
      and om.status = 'active'
      and (
        not exists (
          select 1 from private.pilot_access_scopes s
          where s.organization_id = org.id
        )
        or private.has_active_pilot_access(org.id)
      )
  );
$function$;

revoke all on function private.is_org_member(uuid) from public, anon;
grant execute on function private.is_org_member(uuid) to authenticated;

-- Preserve the existing L3 trust gate while also enforcing temporary-grant expiry.
create or replace function private.has_operation_role(target_operation uuid, target_role text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select (select auth.uid()) is not null and exists (
    select 1
    from public.operation_participants op
    join public.organizations org
      on org.id = op.organization_id
     and org.status = 'active'
    where op.operation_id = target_operation
      and op.participant_role = target_role
      and op.status = 'accepted'
      and op.accepted_by = (select auth.uid())
      and private.is_org_member(op.organization_id)
      and private.organization_has_trust_level(op.organization_id,'L3_SHARED')
  );
$function$;

revoke all on function private.has_operation_role(uuid, text) from public, anon;
grant execute on function private.has_operation_role(uuid, text) to authenticated;

create or replace function private.can_access_operation(target_operation uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select (select auth.uid()) is not null
    and (
      exists (
        select 1
        from public.operations o
        join public.organizations org
          on org.id = o.owner_organization_id
         and org.status = 'active'
        where o.id = target_operation
          and o.created_by = (select auth.uid())
          and private.is_org_member(o.owner_organization_id)
      )
      or exists (
        select 1
        from public.operation_participants op
        join public.organizations org
          on org.id = op.organization_id
         and org.status = 'active'
        join public.operations participant_operation
          on participant_operation.id = op.operation_id
         and participant_operation.status <> 'draft'
        where op.operation_id = target_operation
          and op.status in ('invited','accepted')
          and private.is_org_member(op.organization_id)
      )
    );
$function$;

revoke all on function private.can_access_operation(uuid) from public, anon;
grant execute on function private.can_access_operation(uuid) to authenticated;

create or replace function private.can_manage_operation(target_operation uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select (select auth.uid()) is not null and exists (
    select 1
    from public.operations o
    join public.organizations org
      on org.id = o.owner_organization_id
     and org.status = 'active'
    where o.id = target_operation
      and o.created_by = (select auth.uid())
      and o.status in ('draft','invited','accepted','blocked')
      and private.is_org_member(o.owner_organization_id)
  );
$function$;

revoke all on function private.can_manage_operation(uuid) from public, anon;
grant execute on function private.can_manage_operation(uuid) to authenticated;

create or replace function private.guard_operation_owner_organization()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if tg_op = 'UPDATE'
     and old.owner_organization_id is not null
     and new.owner_organization_id is distinct from old.owner_organization_id then
    raise exception 'OPERATION_OWNER_IMMUTABLE' using errcode = '42501';
  end if;

  if new.owner_organization_id is not null and not exists (
    select 1
    from public.organization_members om
    join public.organizations org
      on org.id = om.organization_id
     and org.status = 'active'
    where om.organization_id = new.owner_organization_id
      and om.user_id = new.created_by
      and om.status = 'active'
      and (
        not exists (
          select 1 from private.pilot_access_scopes s
          where s.organization_id = new.owner_organization_id
        )
        or (
          new.created_by = (select auth.uid())
          and private.has_active_pilot_access(new.owner_organization_id)
        )
      )
  ) then
    raise exception 'OPERATION_OWNER_MUST_BE_CREATOR_ACTIVE_ORGANIZATION'
      using errcode = '42501';
  end if;

  return new;
end;
$function$;

revoke all on function private.guard_operation_owner_organization() from public, anon, authenticated;

create or replace function public.accept_operation_invitation(
  target_operation uuid,
  target_role text,
  request_key uuid
)
returns public.operation_participants
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  participant public.operation_participants;
  existing_event public.operation_audit_events;
begin
  if caller is null then
    raise exception 'AUTH_REQUIRED' using errcode='42501';
  end if;
  if target_operation is null or request_key is null then
    raise exception 'OPERATION_AND_REQUEST_KEY_REQUIRED' using errcode='22023';
  end if;
  if target_role is null or target_role not in ('seller','buyer','carrier') then
    raise exception 'INVALID_ROLE' using errcode='22023';
  end if;

  if not exists (
    select 1
    from public.operation_participants op
    join public.organizations org
      on org.id = op.organization_id
     and org.status = 'active'
    where op.operation_id = target_operation
      and op.participant_role = target_role
      and private.is_org_member(op.organization_id)
  ) then
    raise exception 'INVITATION_NOT_ACCESSIBLE' using errcode='42501';
  end if;

  perform 1 from public.operations o
  where o.id = target_operation
  for update;
  if not found then
    raise exception 'OPERATION_NOT_FOUND' using errcode='P0002';
  end if;

  perform 1
  from public.operation_participants op
  join public.organizations org on org.id = op.organization_id
  where op.operation_id = target_operation
    and op.participant_role = target_role
    and org.status = 'active'
    and private.is_org_member(op.organization_id)
  for share of org;
  if not found then
    raise exception 'INVITATION_NOT_ACCESSIBLE' using errcode='42501';
  end if;

  select op.* into participant
  from public.operation_participants op
  join public.organizations org
    on org.id = op.organization_id
   and org.status = 'active'
  where op.operation_id = target_operation
    and op.participant_role = target_role
    and private.is_org_member(op.organization_id)
  for update of op;

  if not found then
    raise exception 'INVITATION_NOT_ACCESSIBLE' using errcode='42501';
  end if;

  select e.* into existing_event
  from public.operation_audit_events e
  where e.operation_id = target_operation
    and e.request_id = request_key;

  if found and (
    existing_event.event_type <> 'participant.accepted'
    or existing_event.actor_id is distinct from caller
    or existing_event.event_data->>'role' is distinct from target_role
  ) then
    raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode='22023';
  end if;

  if participant.status = 'accepted' then
    if participant.accepted_by is null then
      raise exception 'LEGACY_ACCEPTANCE_REQUIRES_REVALIDATION' using errcode='42501';
    elsif participant.accepted_by is distinct from caller then
      raise exception 'ROLE_ALREADY_BOUND' using errcode='42501';
    end if;
    return participant;
  end if;

  if participant.status <> 'invited' then
    raise exception 'INVITATION_NOT_PENDING' using errcode='22023';
  end if;
  if existing_event.id is not null then
    raise exception 'INVITATION_AUDIT_STATE_MISMATCH' using errcode='23514';
  end if;

  update public.operation_participants
  set status = 'accepted',
      accepted_at = clock_timestamp(),
      accepted_by = caller
  where id = participant.id
  returning * into participant;

  perform private.append_operation_audit(
    target_operation,
    'participant.accepted',
    caller,
    jsonb_build_object('role', target_role),
    request_key
  );

  select e.* into existing_event
  from public.operation_audit_events e
  where e.operation_id = target_operation
    and e.request_id = request_key;

  if not found
     or existing_event.event_type <> 'participant.accepted'
     or existing_event.actor_id is distinct from caller
     or existing_event.event_data->>'role' is distinct from target_role then
    raise exception 'INVITATION_AUDIT_WRITE_FAILED' using errcode='23514';
  end if;

  return participant;
end;
$function$;

revoke all on function public.accept_operation_invitation(uuid, text, uuid) from public, anon;
grant execute on function public.accept_operation_invitation(uuid, text, uuid) to authenticated;

create or replace function public.create_synthetic_operation_draft(
  target_title text,
  target_operation_type text,
  target_owner_organization uuid,
  target_seller_organization uuid,
  target_carrier_organization uuid,
  target_buyer_organization uuid,
  request_key uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  new_operation_id uuid;
  existing_event public.operation_audit_events;
  existing_operation public.operations;
  generated_reference text;
  synthetic_org_count integer;
  enabled_scope_count integer;
  event_count integer;
begin
  if caller is null then
    raise exception 'AUTH_REQUIRED' using errcode='42501';
  end if;
  if request_key is null or target_owner_organization is null
     or target_seller_organization is null or target_carrier_organization is null
     or target_buyer_organization is null then
    raise exception 'ALL_PARTIES_AND_REQUEST_KEY_REQUIRED' using errcode='22023';
  end if;
  if target_title is null or char_length(btrim(target_title)) not between 3 and 180 then
    raise exception 'INVALID_OPERATION_TITLE' using errcode='22023';
  end if;
  if target_operation_type is null
     or target_operation_type not in ('standard','machinery_purchase','goods_delivery','repair_part_delivery') then
    raise exception 'INVALID_OPERATION_TYPE' using errcode='22023';
  end if;
  if target_seller_organization=target_carrier_organization
     or target_seller_organization=target_buyer_organization
     or target_carrier_organization=target_buyer_organization then
    raise exception 'THREE_DISTINCT_ORGANIZATIONS_REQUIRED' using errcode='22023';
  end if;
  if target_owner_organization not in (target_seller_organization,target_carrier_organization,target_buyer_organization) then
    raise exception 'OWNER_MUST_BE_A_PARTICIPANT' using errcode='22023';
  end if;
  if not private.has_active_pilot_access(target_owner_organization) then
    raise exception 'ACTIVE_PILOT_ACCESS_REQUIRED' using errcode='42501';
  end if;

  select count(*) into synthetic_org_count
  from public.organizations o
  where o.id in (target_seller_organization,target_carrier_organization,target_buyer_organization)
    and o.status='active' and o.is_synthetic=true;
  select count(*) into enabled_scope_count
  from private.pilot_access_scopes s
  where s.organization_id in (target_seller_organization,target_carrier_organization,target_buyer_organization)
    and s.is_enabled;
  if synthetic_org_count<>3 or enabled_scope_count<>3 then
    raise exception 'ALL_THREE_SYNTHETIC_ORGANIZATIONS_AND_SCOPES_MUST_BE_ACTIVE' using errcode='42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(caller::text || ':' || request_key::text,0));
  select count(*) into event_count
  from public.operation_audit_events e
  where e.actor_id=caller and e.request_id=request_key;
  if event_count>0 then
    if event_count<>1 then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode='22023';
    end if;
    select e.* into existing_event
    from public.operation_audit_events e
    where e.actor_id=caller and e.request_id=request_key;
    if existing_event.event_type<>'synthetic.operation.created' then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode='22023';
    end if;
    select o.* into existing_operation
    from public.operations o
    where o.id=existing_event.operation_id;
    if not found
       or existing_operation.created_by is distinct from caller
       or existing_operation.owner_organization_id is distinct from target_owner_organization
       or existing_operation.title is distinct from btrim(target_title)
       or existing_operation.operation_type is distinct from target_operation_type
       or existing_event.event_data->>'seller_organization_id' is distinct from target_seller_organization::text
       or existing_event.event_data->>'carrier_organization_id' is distinct from target_carrier_organization::text
       or existing_event.event_data->>'buyer_organization_id' is distinct from target_buyer_organization::text then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode='22023';
    end if;
    return existing_operation.id;
  end if;

  generated_reference := 'FIA-SYN-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,12));
  insert into public.operations(
    reference,title,status,operation_type,created_by,owner_organization_id,is_synthetic
  )
  values(
    generated_reference,btrim(target_title),'invited',target_operation_type,
    caller,target_owner_organization,true
  )
  returning id into new_operation_id;

  insert into public.operation_participants(
    operation_id,organization_id,participant_role,status,invited_by,responsibility
  )
  values
    (new_operation_id,target_seller_organization,'seller','invited',caller,'Preparar la oferta y confirmar la expedición'),
    (new_operation_id,target_carrier_organization,'carrier','invited',caller,'Aceptar la logística y confirmar recogida y entrega'),
    (new_operation_id,target_buyer_organization,'buyer','invited',caller,'Revisar la oferta y confirmar la recepción');

  perform private.append_operation_audit(
    new_operation_id,'synthetic.operation.created',caller,
    jsonb_build_object(
      'owner_organization_id',target_owner_organization,
      'seller_organization_id',target_seller_organization,
      'carrier_organization_id',target_carrier_organization,
      'buyer_organization_id',target_buyer_organization,
      'operation_type',target_operation_type
    ),
    request_key
  );
  return new_operation_id;
end;
$function$;

revoke all on function public.create_synthetic_operation_draft(text, text, uuid, uuid, uuid, uuid, uuid)
  from public, anon;
grant execute on function public.create_synthetic_operation_draft(text, text, uuid, uuid, uuid, uuid, uuid)
  to authenticated;

create or replace function private.validate_evidence_role()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  required_role text;
begin
  if caller is null or new.uploaded_by is distinct from caller then
    raise exception 'EVIDENCE_UPLOADER_MUST_BE_CALLER' using errcode = '42501';
  end if;

  required_role := case new.evidence_type
    when 'pre_dispatch_photo' then 'seller'
    when 'pickup_photo' then 'carrier'
    when 'delivery_photo' then 'carrier'
    when 'receipt_photo' then 'buyer'
    else null
  end;

  if not exists (
    select 1
    from public.operation_participants op
    where op.operation_id = new.operation_id
      and op.status = 'accepted'
      and op.accepted_by = caller
      and private.is_org_member(op.organization_id)
      and (required_role is null or op.participant_role = required_role)
  ) then
    raise exception 'EVIDENCE_ROLE_NOT_AUTHORIZED' using errcode = '42501';
  end if;

  return new;
end;
$function$;

revoke all on function private.validate_evidence_role() from public, anon, authenticated;

drop trigger if exists operation_evidence_role_guard on public.operation_evidence;
create trigger operation_evidence_role_guard
before insert on public.operation_evidence
for each row execute function private.validate_evidence_role();

commit;
