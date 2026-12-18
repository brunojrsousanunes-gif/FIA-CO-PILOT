begin;

-- An active membership is not sufficient when the organization itself is
-- suspended. Apply the same organization-state boundary to every operation
-- access decision and to finance authorization.
-- Treat organization membership as an authorization relationship only while
-- the organization itself is active. This also closes suspended-company reads
-- through organization, verification and provider-qualification RLS policies.
create or replace function private.is_inventory_manager(target_org uuid)
returns boolean language sql stable security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null and exists (
    select 1 from public.organizations org
    join public.organization_members om on om.organization_id = org.id
    where org.id = target_org
      and org.status = 'active'
      and om.user_id = (select auth.uid())
      and om.status = 'active'
      and om.member_role in ('manager','admin','ceo')
  );
$$;

create or replace function private.organization_has_trust_level(
  target_organization uuid,
  required_level text
) returns boolean
language sql stable security definer
set search_path = ''
as $$
 select exists (
  select 1 from public.organizations org
  join private.organization_security_profiles p on p.organization_id=org.id
  where org.id=target_organization and org.status='active' and p.verification_status='verified'
   and p.verified_at<=statement_timestamp() and p.valid_until>statement_timestamp()
   and case required_level
    when 'L1_ISOLATED' then p.trust_level in ('L1_ISOLATED','L2_VERIFIED','L3_SHARED','L4_ADVANCED')
     and coalesce((p.verified_controls->>'organizationIdentified')::boolean,false)
     and coalesce((p.verified_controls->>'termsAccepted')::boolean,false)
     and coalesce((p.verified_controls->>'tenantBoundaryReady')::boolean,false)
     and coalesce((p.verified_controls->>'auditReady')::boolean,false)
     and coalesce((p.verified_controls->>'incidentContactDefined')::boolean,false)
    when 'L2_VERIFIED' then p.trust_level in ('L2_VERIFIED','L3_SHARED','L4_ADVANCED')
     and coalesce((p.verified_controls->>'organizationIdentified')::boolean,false)
     and coalesce((p.verified_controls->>'termsAccepted')::boolean,false)
     and coalesce((p.verified_controls->>'tenantBoundaryReady')::boolean,false)
     and coalesce((p.verified_controls->>'auditReady')::boolean,false)
     and coalesce((p.verified_controls->>'incidentContactDefined')::boolean,false)
     and coalesce((p.verified_controls->>'identityVerified')::boolean,false)
     and coalesce((p.verified_controls->>'strongAuthenticationReady')::boolean,false)
     and coalesce((p.verified_controls->>'secretsManaged')::boolean,false)
     and coalesce((p.verified_controls->>'dataMinimizationReady')::boolean,false)
     and coalesce((p.verified_controls->>'retentionPolicyReady')::boolean,false)
     and coalesce((p.verified_controls->>'securityTestsPassed')::boolean,false)
    when 'L3_SHARED' then p.trust_level in ('L3_SHARED','L4_ADVANCED')
     and coalesce((p.verified_controls->>'organizationIdentified')::boolean,false)
     and coalesce((p.verified_controls->>'termsAccepted')::boolean,false)
     and coalesce((p.verified_controls->>'tenantBoundaryReady')::boolean,false)
     and coalesce((p.verified_controls->>'auditReady')::boolean,false)
     and coalesce((p.verified_controls->>'incidentContactDefined')::boolean,false)
     and coalesce((p.verified_controls->>'identityVerified')::boolean,false)
     and coalesce((p.verified_controls->>'strongAuthenticationReady')::boolean,false)
     and coalesce((p.verified_controls->>'secretsManaged')::boolean,false)
     and coalesce((p.verified_controls->>'dataMinimizationReady')::boolean,false)
     and coalesce((p.verified_controls->>'retentionPolicyReady')::boolean,false)
     and coalesce((p.verified_controls->>'securityTestsPassed')::boolean,false)
     and coalesce((p.verified_controls->>'dataPermitsReady')::boolean,false)
     and coalesce((p.verified_controls->>'grantExpiryReady')::boolean,false)
     and coalesce((p.verified_controls->>'grantRevocationReady')::boolean,false)
     and coalesce((p.verified_controls->>'partnerIdentityVerified')::boolean,false)
     and coalesce((p.verified_controls->>'purposeLimitationReady')::boolean,false)
     and coalesce((p.verified_controls->>'crossOrgIsolationTestsPassed')::boolean,false)
    when 'L4_ADVANCED' then p.trust_level='L4_ADVANCED'
     and coalesce((p.verified_controls->>'legalRoleValidated')::boolean,false)
     and coalesce((p.verified_controls->>'processorTermsReady')::boolean,false)
     and coalesce((p.verified_controls->>'subprocessorsDocumented')::boolean,false)
     and coalesce((p.verified_controls->>'personalDataWorkflowReviewed')::boolean,false)
     and coalesce((p.verified_controls->>'enhancedSecurityReviewPassed')::boolean,false)
     and coalesce((p.verified_controls->>'regulatedProviderGateReady')::boolean,false)
    else false end
   and (
     required_level not in ('L3_SHARED','L4_ADVANCED')
     or exists (
       select 1 from private.organization_l3_authorization_events latest
       where latest.organization_id=target_organization
         and latest.action='authorized'
         and latest.valid_until>statement_timestamp()
         and exists (
           select 1 from private.organization_l3_authority_verifications authority
           where authority.id=latest.authority_verification_id
             and authority.verification_status='verified'
             and authority.verified_at<=statement_timestamp()
             and authority.valid_until>statement_timestamp()
         )
         and not exists (
           select 1 from private.organization_l3_authorization_events newer
           where newer.organization_id=latest.organization_id
             and (newer.created_at,newer.id)>(latest.created_at,latest.id)
         )
     )
   )
 );
$$;

create or replace function private.has_operation_role(target_operation uuid, target_role text)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null and exists (
    select 1
    from public.operation_participants op
    join public.organizations org
      on org.id = op.organization_id
     and org.status = 'active'
    join public.organization_members om
      on om.organization_id = op.organization_id
     and om.user_id = (select auth.uid())
     and om.status = 'active'
    where op.operation_id = target_operation
      and op.participant_role = target_role
      and op.status = 'accepted'
      and op.accepted_by = (select auth.uid())
      and private.organization_has_trust_level(op.organization_id,'L3_SHARED')
  );
$$;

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
  );
$function$;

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
         join public.organization_members om
           on om.organization_id = o.owner_organization_id
          and om.user_id = (select auth.uid())
          and om.status = 'active'
         where o.id = target_operation
           and o.created_by = (select auth.uid())
       )
       or exists (
         select 1
         from public.operation_participants op
         join public.organizations org
           on org.id = op.organization_id
          and org.status = 'active'
         join public.organization_members om
           on om.organization_id = op.organization_id
          and om.user_id = (select auth.uid())
          and om.status = 'active'
         where op.operation_id = target_operation
           and op.status in ('invited','accepted')
       )
     );
$function$;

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
    join public.organization_members om
      on om.organization_id = o.owner_organization_id
     and om.user_id = (select auth.uid())
     and om.status = 'active'
    where o.id = target_operation
      and o.created_by = (select auth.uid())
      and o.status in ('draft','invited','accepted','blocked')
  );
$function$;

create or replace function private.is_org_finance_manager(target_org uuid)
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
      and om.member_role in ('admin','ceo')
  );
$function$;

-- Re-check the organization's status after taking the operation lock and hold
-- a share lock on the organization until commit. This serializes acceptance
-- against a concurrent organization suspension.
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
    join public.organization_members om
      on om.organization_id = op.organization_id
    where op.operation_id = target_operation
      and op.participant_role = target_role
      and om.user_id = caller
      and om.status = 'active'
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
  for share of org;
  if not found then
    raise exception 'INVITATION_NOT_ACCESSIBLE' using errcode='42501';
  end if;

  select op.* into participant
  from public.operation_participants op
  join public.organizations org
    on org.id = op.organization_id
   and org.status = 'active'
  join public.organization_members om
    on om.organization_id = op.organization_id
  where op.operation_id = target_operation
    and op.participant_role = target_role
    and om.user_id = caller
    and om.status = 'active'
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

-- transition_operation predates the repository-wide default EXECUTE hardening.
-- Close its inherited PUBLIC/anon entry point and retain only the signed-in RPC.
revoke all on function public.transition_operation(uuid,text,integer,uuid)
  from public, anon;
grant execute on function public.transition_operation(uuid,text,integer,uuid)
  to authenticated;

commit;
