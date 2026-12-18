begin;

-- A company CEO or zone manager is appointed only by FIA&CO's bound platform CEO.
-- The member role and the verified L3 authority record are created atomically.
create table if not exists private.organization_l3_authority_appointment_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  target_user_id uuid not null references auth.users(id) on delete restrict,
  actor_id uuid not null references auth.users(id) on delete restrict,
  authority_type text not null check (authority_type in ('ceo','zone_manager')),
  action text not null check (action in ('granted','revoked')),
  previous_role text not null check (previous_role in ('member','ceo','manager')),
  new_role text not null check (new_role in ('member','ceo','manager')),
  evidence_ref text not null check (char_length(btrim(evidence_ref)) between 3 and 240),
  valid_until timestamptz,
  request_key uuid not null unique,
  transaction_id bigint not null default txid_current(),
  created_at timestamptz not null default clock_timestamp(),
  check (
    (action='granted' and previous_role='member'
      and new_role in ('ceo','manager') and valid_until is not null)
    or
    (action='revoked' and previous_role in ('ceo','manager')
      and new_role='member' and valid_until is null)
  )
);

create index if not exists organization_l3_authority_appointment_org_created_idx
  on private.organization_l3_authority_appointment_events(organization_id,created_at desc,id desc);

alter table private.organization_l3_authority_appointment_events enable row level security;
revoke all on table private.organization_l3_authority_appointment_events from public,anon,authenticated,service_role;

-- Remove the legacy broad membership policy; the hardened visibility policy
-- below is the sole SELECT policy for organization profiles.
drop policy if exists organizations_member_select on public.organizations;

-- Drafts are visible only to their creator until the creator publishes invitations.
-- Participant RLS and every operation child-table policy share this predicate.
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
         join public.organizations owner_org
           on owner_org.id=o.owner_organization_id
          and owner_org.status='active'
         join public.organization_members om
           on om.organization_id=o.owner_organization_id
          and om.user_id=(select auth.uid())
          and om.status='active'
         where o.id=target_operation
           and o.created_by=(select auth.uid())
       )
       or exists (
         select 1
         from public.operation_participants op
         join public.operations o on o.id=op.operation_id
         join public.organizations participant_org
           on participant_org.id=op.organization_id
          and participant_org.status='active'
         join public.organization_members om
           on om.organization_id=op.organization_id
          and om.user_id=(select auth.uid())
          and om.status='active'
         where op.operation_id=target_operation
           and op.status in ('invited','accepted')
           and o.status<>'draft'
       )
     );
$function$;
revoke all on function private.can_access_operation(uuid) from public,anon;
grant execute on function private.can_access_operation(uuid) to authenticated;

-- Keep the generic L3 predicate aligned with verification revocation/expiry.
-- This prevents any caller of the helper from accepting a stale authorization.
create or replace function private.organization_has_l3_authorization(target_organization uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from private.organization_l3_authorization_events latest
    join private.organization_l3_authority_verifications authority
      on authority.id=latest.authority_verification_id
    where latest.organization_id=target_organization
      and latest.action='authorized'
      and latest.valid_until>statement_timestamp()
      and authority.verification_status='verified'
      and authority.verified_at<=statement_timestamp()
      and authority.valid_until>statement_timestamp()
      and not exists (
        select 1
        from private.organization_l3_authorization_events newer
        where newer.organization_id=latest.organization_id
          and (newer.created_at,newer.id)>(latest.created_at,latest.id)
      )
  );
$function$;
revoke all on function private.organization_has_l3_authorization(uuid) from public,anon,authenticated;

create or replace function public.authorize_organization_l3_authority(
  target_organization uuid,
  target_user uuid,
  target_authority_type text,
  decision text,
  evidence_ref text,
  authority_valid_until timestamptz,
  target_request_key uuid
) returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  org_status text;
  org_is_synthetic boolean;
  previous_role text;
  next_role text;
  normalized_evidence text := nullif(btrim(evidence_ref),'');
  existing_event private.organization_l3_authority_appointment_events;
  event_id uuid;
begin
  if caller is null then
    raise exception 'AUTH_REQUIRED' using errcode='42501';
  end if;
  if not private.is_platform_ceo() then
    raise exception 'PLATFORM_CEO_REQUIRED' using errcode='42501';
  end if;
  if target_organization is null or target_user is null or target_request_key is null
     or target_authority_type is null or target_authority_type not in ('ceo','zone_manager')
     or decision is null or decision not in ('grant','revoke')
     or normalized_evidence is null
     or char_length(normalized_evidence) not between 3 and 240 then
    raise exception 'ORGANIZATION_AUTHORITY_INPUT_INVALID' using errcode='22023';
  end if;

  select o.status,o.is_synthetic into org_status,org_is_synthetic
  from public.organizations o
  where o.id=target_organization
  for update;
  if not found or org_status <> 'active' or org_is_synthetic then
    raise exception 'ORGANIZATION_NOT_ACTIVE_REAL_COMPANY_REQUIRED' using errcode='42501';
  end if;
  if not exists (
    select 1 from public.business_registration_requests r
    where r.organization_id=target_organization and r.status='approved'
  ) then
    raise exception 'ORGANIZATION_CEO_APPROVAL_REQUIRED' using errcode='42501';
  end if;

  select om.member_role into previous_role
  from public.organization_members om
  where om.organization_id=target_organization
    and om.user_id=target_user
    and om.status='active'
  for update;
  if not found then
    raise exception 'ACTIVE_ORGANIZATION_MEMBERSHIP_REQUIRED' using errcode='42501';
  end if;
  if not exists (
    select 1 from auth.users u
    where u.id=target_user and u.email_confirmed_at is not null
  ) then
    raise exception 'TARGET_USER_VERIFIED_EMAIL_REQUIRED' using errcode='42501';
  end if;

  select e.* into existing_event
  from private.organization_l3_authority_appointment_events e
  where e.request_key=target_request_key;
  if found then
    if existing_event.organization_id is distinct from target_organization
       or existing_event.target_user_id is distinct from target_user
       or existing_event.actor_id is distinct from caller
       or existing_event.authority_type is distinct from target_authority_type
       or existing_event.action is distinct from (case when decision='grant' then 'granted' else 'revoked' end)
       or existing_event.evidence_ref is distinct from normalized_evidence
       or existing_event.valid_until is distinct from authority_valid_until then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode='22023';
    end if;
    return existing_event.id;
  end if;

  next_role := case when target_authority_type='ceo' then 'ceo' else 'manager' end;

  if decision='grant' then
    if previous_role <> 'member' then
      raise exception 'TARGET_MUST_BE_ACTIVE_BASIC_MEMBER' using errcode='22023';
    end if;
    if authority_valid_until is null
       or authority_valid_until <= statement_timestamp()
       or authority_valid_until > statement_timestamp()+interval '365 days' then
      raise exception 'INVALID_AUTHORITY_EXPIRY' using errcode='22023';
    end if;
    if target_authority_type='ceo' and exists (
      select 1 from public.organization_members om
      where om.organization_id=target_organization
        and om.status='active'
        and om.member_role='ceo'
        and om.user_id<>target_user
    ) then
      raise exception 'ORGANIZATION_CEO_ALREADY_ASSIGNED' using errcode='23505';
    end if;
  else
    if previous_role <> next_role then
      raise exception 'TARGET_AUTHORITY_ROLE_NOT_ACTIVE' using errcode='22023';
    end if;
    if authority_valid_until is not null then
      raise exception 'REVOCATION_EXPIRY_MUST_BE_NULL' using errcode='22023';
    end if;
    next_role := 'member';
  end if;

  insert into private.organization_l3_authority_appointment_events
    (organization_id,target_user_id,actor_id,authority_type,action,
     previous_role,new_role,evidence_ref,valid_until,request_key)
  values
    (target_organization,target_user,caller,target_authority_type,
     case when decision='grant' then 'granted' else 'revoked' end,
     previous_role,next_role,normalized_evidence,authority_valid_until,target_request_key)
  returning id into event_id;

  update public.organization_members
  set member_role=next_role
  where organization_id=target_organization
    and user_id=target_user
    and status='active';

  if decision='grant' then
    insert into private.organization_l3_authority_verifications
      (organization_id,user_id,authority_type,verification_status,evidence_ref,
       verified_by,verified_at,valid_until)
    values
      (target_organization,target_user,target_authority_type,'verified',normalized_evidence,
       caller,statement_timestamp(),authority_valid_until);
  else
    update private.organization_l3_authority_verifications v
    set verification_status='revoked',updated_at=statement_timestamp()
    where organization_id=target_organization
      and user_id=target_user
      and v.authority_type=target_authority_type
      and verification_status<>'revoked';
  end if;

  return event_id;
end;
$function$;

revoke all on function public.authorize_organization_l3_authority(uuid,uuid,text,text,text,timestamptz,uuid)
  from public,anon;
grant execute on function public.authorize_organization_l3_authority(uuid,uuid,text,text,text,timestamptz,uuid)
  to authenticated;

create or replace function public.list_organization_authority_candidates()
returns table (
  organization_id uuid,
  organization_name text,
  user_id uuid,
  display_name text,
  user_email text,
  member_role text
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if not private.is_platform_ceo() then
    raise exception 'PLATFORM_CEO_REQUIRED' using errcode='42501';
  end if;

  return query
    select o.id,o.name,om.user_id,p.display_name,lower(u.email),om.member_role
    from public.organizations o
    join public.organization_members om
      on om.organization_id=o.id and om.status='active'
    join auth.users u on u.id=om.user_id
    left join public.profiles p on p.user_id=om.user_id
    where o.status='active'
      and o.is_synthetic=false
      and u.email_confirmed_at is not null
      and om.member_role in ('member','manager','ceo')
      and exists (
        select 1 from public.business_registration_requests r
        where r.organization_id=o.id and r.status='approved'
      )
    order by o.name,coalesce(p.display_name,lower(u.email)),om.user_id;
end;
$function$;

revoke all on function public.list_organization_authority_candidates() from public,anon;
grant execute on function public.list_organization_authority_candidates() to authenticated;

-- Search returns only a small, non-sensitive company identity card. A user must
-- already belong to the owning company; target companies must have CEO-approved
-- business registrations. No contact data or membership data is exposed.
create or replace function public.search_operation_partner_organizations(
  target_owner_organization uuid,
  target_query text,
  target_limit integer default 10
) returns table (
  organization_id uuid,
  organization_name text
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  normalized_query text := nullif(btrim(target_query),'');
begin
  if caller is null then
    raise exception 'AUTH_REQUIRED' using errcode='42501';
  end if;
  if target_owner_organization is null
     or normalized_query is null
     or char_length(normalized_query) not between 3 and 80
     or target_limit is null or target_limit not between 1 and 10 then
    raise exception 'PARTNER_SEARCH_INPUT_INVALID' using errcode='22023';
  end if;
  if not exists (
    select 1
    from public.organization_members om
    join public.organizations owner_org
      on owner_org.id=om.organization_id
     and owner_org.status='active'
     and owner_org.is_synthetic=false
    where om.organization_id=target_owner_organization
      and om.user_id=caller
      and om.status='active'
  ) then
    raise exception 'ACTIVE_OWNER_ORGANIZATION_MEMBERSHIP_REQUIRED' using errcode='42501';
  end if;

  return query
    select o.id,o.name
    from public.organizations o
    where o.status='active'
      and o.is_synthetic=false
      and position(lower(normalized_query) in lower(o.name))>0
      and exists (
        select 1 from public.business_registration_requests r
        where r.organization_id=o.id and r.status='approved'
      )
    order by o.name,o.id
    limit target_limit;
end;
$function$;

revoke all on function public.search_operation_partner_organizations(uuid,text,integer) from public,anon;
grant execute on function public.search_operation_partner_organizations(uuid,text,integer) to authenticated;

-- The existing create RPC already checks owner membership, distinct roles,
-- active companies, serialization and idempotency. Keep that contract while
-- adding the non-bypassable requirement that all three participants were
-- admitted by manual CEO approval.
create or replace function public.create_operation_draft(
  target_title text,
  target_operation_type text,
  target_owner_organization uuid,
  target_seller_organization uuid,
  target_carrier_organization uuid,
  target_buyer_organization uuid,
  request_key uuid
) returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  new_operation_id uuid;
  generated_reference text;
  existing_event public.operation_audit_events;
  existing_operation public.operations;
  active_org_count integer;
  approved_org_count integer;
  existing_event_count integer;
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
  if not exists (
    select 1 from public.organization_members om
    where om.organization_id=target_owner_organization
      and om.user_id=caller and om.status='active'
  ) then
    raise exception 'ACTIVE_OWNER_ORGANIZATION_MEMBERSHIP_REQUIRED' using errcode='42501';
  end if;

  select count(*) into active_org_count
  from public.organizations o
  where o.id in (target_seller_organization,target_carrier_organization,target_buyer_organization)
    and o.status='active' and not o.is_synthetic;
  if active_org_count<>3 then
    raise exception 'ALL_THREE_REAL_ORGANIZATIONS_MUST_BE_ACTIVE' using errcode='42501';
  end if;

  select count(distinct r.organization_id) into approved_org_count
  from public.business_registration_requests r
  where r.organization_id in (target_seller_organization,target_carrier_organization,target_buyer_organization)
    and r.status='approved';
  if approved_org_count<>3 then
    raise exception 'ALL_THREE_BUSINESSES_MUST_BE_CEO_APPROVED' using errcode='42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(caller::text || ':' || request_key::text,0));

  -- Revalidate membership, active company state and CEO admission after the
  -- idempotency wait. Row locks serialize creation against suspension/revocation.
  perform 1
  from public.organizations o
  where o.id in (target_seller_organization,target_carrier_organization,target_buyer_organization)
    and o.status='active' and not o.is_synthetic
  order by o.id
  for update;
  get diagnostics active_org_count = row_count;
  if active_org_count<>3 then
    raise exception 'ALL_THREE_REAL_ORGANIZATIONS_MUST_BE_ACTIVE' using errcode='42501';
  end if;

  select count(distinct r.organization_id) into approved_org_count
  from public.business_registration_requests r
  where r.organization_id in (target_seller_organization,target_carrier_organization,target_buyer_organization)
    and r.status='approved';
  if approved_org_count<>3 then
    raise exception 'ALL_THREE_BUSINESSES_MUST_BE_CEO_APPROVED' using errcode='42501';
  end if;

  perform 1
  from public.organization_members om
  where om.organization_id=target_owner_organization
    and om.user_id=caller and om.status='active'
  for update;
  if not found then
    raise exception 'ACTIVE_OWNER_ORGANIZATION_MEMBERSHIP_REQUIRED' using errcode='42501';
  end if;

  select count(*) into existing_event_count
  from public.operation_audit_events e
  where e.actor_id=caller and e.request_id=request_key;
  if existing_event_count>1 then
    raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode='22023';
  end if;

  select e.* into existing_event
  from public.operation_audit_events e
  where e.actor_id=caller and e.request_id=request_key
    and e.event_type='operation.created'
  order by e.id desc
  limit 1;

  if found then
    select o.* into existing_operation
    from public.operations o
    where o.id=existing_event.operation_id;
    if not found then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode='22023';
    end if;
    if existing_event.event_data->>'owner_organization_id' is distinct from target_owner_organization::text
       or existing_event.event_data->>'seller_organization_id' is distinct from target_seller_organization::text
       or existing_event.event_data->>'carrier_organization_id' is distinct from target_carrier_organization::text
       or existing_event.event_data->>'buyer_organization_id' is distinct from target_buyer_organization::text
       or existing_event.event_data->>'operation_type' is distinct from target_operation_type
       or existing_operation.title is distinct from btrim(target_title)
       or existing_operation.owner_organization_id is distinct from target_owner_organization
       or existing_operation.operation_type is distinct from target_operation_type then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode='22023';
    end if;
    return existing_event.operation_id;
  end if;

  if exists (
    select 1 from public.operation_audit_events e
    where e.actor_id=caller and e.request_id=request_key
  ) then
    raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode='22023';
  end if;

  generated_reference := 'FIA-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,16));
  insert into public.operations(reference,title,status,operation_type,created_by,owner_organization_id)
  values(generated_reference,btrim(target_title),'draft',target_operation_type,caller,target_owner_organization)
  returning id into new_operation_id;

  insert into public.operation_participants(operation_id,organization_id,participant_role,status,invited_by,responsibility)
  values
    (new_operation_id,target_seller_organization,'seller','invited',caller,'Preparar la oferta y confirmar la expedición'),
    (new_operation_id,target_carrier_organization,'carrier','invited',caller,'Aceptar la logística y confirmar recogida y entrega'),
    (new_operation_id,target_buyer_organization,'buyer','invited',caller,'Revisar la oferta y confirmar la recepción');

  perform private.append_operation_audit(
    new_operation_id,'operation.created',caller,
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

revoke all on function public.create_operation_draft(text,text,uuid,uuid,uuid,uuid,uuid) from public,anon;
grant execute on function public.create_operation_draft(text,text,uuid,uuid,uuid,uuid,uuid) to authenticated;

commit;
