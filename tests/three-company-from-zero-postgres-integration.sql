\set ON_ERROR_STOP on

-- FRESH, SELF-CONTAINED THREE-COMPANY TEST.
-- This file runs in its own empty PostgreSQL database after bootstrap + all migrations.
-- All identities, organizations, permissions and operations below are synthetic CI fixtures.
-- No hosted Supabase project, real Auth account, email, or external provider is used.

-- The clean-room workflow seeds the pre-existing verified CEO account
-- before migrations. The migration must bind the platform authority itself.
do $platform_ceo_is_bound_by_migration$
begin
  if not exists (
    select 1
    from private.platform_authorities a
    join auth.users u on u.id=a.user_id
    join public.profiles p on p.user_id=u.id
    where a.authority_key='platform_ceo'
      and a.user_id='71000000-0000-0000-0000-000000000008'
      and a.email_at_binding='brunojrsousanunes@gmail.com'
      and a.status='active'
      and lower(u.email)=a.email_at_binding
      and u.email_confirmed_at is not null
      and p.platform_role='admin'
  ) then
    raise exception 'MIGRATION_DID_NOT_BIND_VERIFIED_PLATFORM_CEO';
  end if;
  if (select count(*) from private.platform_authorities where authority_key='platform_ceo')<>1 then
    raise exception 'PLATFORM_CEO_BINDING_NOT_UNIQUE';
  end if;
end
$platform_ceo_is_bound_by_migration$;

-- 0) New functions must not inherit client EXECUTE privileges by default.
do $function_default_execute_is_revoked$
declare
  global_function_acl aclitem[];
  public_schema_function_acl aclitem[];
begin
  select coalesce(
    (select d.defaclacl from pg_default_acl d
     where d.defaclrole='postgres'::regrole::oid
       and d.defaclnamespace=0 and d.defaclobjtype='f'),
    acldefault('f','postgres'::regrole::oid)
  ) into global_function_acl;

  if exists (
    select 1 from aclexplode(global_function_acl) acl
    where acl.grantee=0 and acl.privilege_type='EXECUTE'
  ) then
    raise exception 'UNSAFE_GLOBAL_FUNCTION_DEFAULT_PUBLIC_EXECUTE_REMAINS';
  end if;

  select coalesce(
    (select d.defaclacl from pg_default_acl d
     where d.defaclrole='postgres'::regrole::oid
       and d.defaclnamespace='public'::regnamespace::oid
       and d.defaclobjtype='f'),
    acldefault('f','postgres'::regrole::oid)
  ) into public_schema_function_acl;

  if exists (
    select 1 from aclexplode(public_schema_function_acl) acl
    where acl.grantee in ('anon'::regrole::oid,'authenticated'::regrole::oid)
      and acl.privilege_type='EXECUTE'
  ) then
    raise exception 'UNSAFE_PUBLIC_FUNCTION_DEFAULT_CLIENT_EXECUTE_REMAINS';
  end if;
end
$function_default_execute_is_revoked$;

-- CEO 008 is created and bound by the preceding CEO registration integration test.
-- New synthetic applicants are isolated to this CI database.
insert into auth.users(id,email,email_confirmed_at) values
 ('71000000-0000-0000-0000-000000000012','seller-applicant@example.test',statement_timestamp()),
 ('71000000-0000-0000-0000-000000000013','buyer-applicant@example.test',statement_timestamp()),
 ('71000000-0000-0000-0000-000000000014','carrier-applicant@example.test',statement_timestamp()),
 ('71000000-0000-0000-0000-000000000015','outsider@example.test',statement_timestamp()),
 ('71000000-0000-0000-0000-000000000016','second-seller-member@example.test',statement_timestamp()),
 ('71000000-0000-0000-0000-000000000017','unverified-member@example.test',null)
on conflict (id) do nothing;

insert into public.profiles(user_id,display_name,platform_role) values
 ('71000000-0000-0000-0000-000000000012','Solicitante vendedor CI','member'),
 ('71000000-0000-0000-0000-000000000013','Solicitante comprador CI','member'),
 ('71000000-0000-0000-0000-000000000014','Solicitante transportista CI','member'),
 ('71000000-0000-0000-0000-000000000015','Usuario externo CI','member'),
 ('71000000-0000-0000-0000-000000000016','Segundo miembro vendedor CI','member'),
 ('71000000-0000-0000-0000-000000000017','Miembro sin correo verificado CI','member')
on conflict (user_id) do nothing;

-- 1) Each company submits its own authenticated registration request.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
set role authenticated;
select (public.request_business_registration(
  'Empresa Vendedora Prueba S.L.','Vendedora CI','ES','A012',
  'Usuario Vendedor','+34 600 000 012','https://seller.example',
  '80000000-0000-0000-0000-000000000001'
)).id as seller_request_id \gset
select set_config('fia.seller_request_id', :'seller_request_id', false);

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000013';
select (public.request_business_registration(
  'Empresa Compradora Prueba S.L.','Compradora CI','ES','B013',
  'Usuario Comprador','+34 600 000 013','https://buyer.example',
  '80000000-0000-0000-0000-000000000002'
)).id as buyer_request_id \gset
select set_config('fia.buyer_request_id', :'buyer_request_id', false);

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000014';
select (public.request_business_registration(
  'Empresa Transportista Prueba S.L.','Transportista CI','ES','C014',
  'Usuario Transportista','+34 600 000 014','https://carrier.example',
  '80000000-0000-0000-0000-000000000003'
)).id as carrier_request_id \gset
select set_config('fia.carrier_request_id', :'carrier_request_id', false);
reset role;

-- 2) Only the bound platform CEO can approve the three companies.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;
do $ceo_authority_is_required$
declare pending_count integer;
begin
  select count(*) into pending_count
  from public.list_pending_business_registration_requests();
  if pending_count <> 3 then
    raise exception 'CEO_CANNOT_REVIEW_EXPECTED_PENDING_COMPANIES:%',pending_count;
  end if;
end
$ceo_authority_is_required$;

select (public.review_business_registration(
  current_setting('fia.seller_request_id')::uuid,'approve','Aprobación CEO CI',
  '80000000-0000-0000-0000-000000000011'
)).organization_id as seller_org_id \gset
select set_config('fia.seller_org_id', :'seller_org_id', false);

select (public.review_business_registration(
  current_setting('fia.buyer_request_id')::uuid,'approve','Aprobación CEO CI',
  '80000000-0000-0000-0000-000000000012'
)).organization_id as buyer_org_id \gset
select set_config('fia.buyer_org_id', :'buyer_org_id', false);

select (public.review_business_registration(
  current_setting('fia.carrier_request_id')::uuid,'approve','Aprobación CEO CI',
  '80000000-0000-0000-0000-000000000013'
)).organization_id as carrier_org_id \gset
select set_config('fia.carrier_org_id', :'carrier_org_id', false);
reset role;

insert into public.organizations(name,status,is_synthetic)
values ('Empresa no aprobada CI','active',false)
returning id as unapproved_org_id \gset
select set_config('fia.unapproved_org_id', :'unapproved_org_id', false);

insert into public.organization_members(organization_id,user_id,member_role,status)
values
 (current_setting('fia.seller_org_id')::uuid,'71000000-0000-0000-0000-000000000016','member','active'),
 (current_setting('fia.unapproved_org_id')::uuid,'71000000-0000-0000-0000-000000000016','member','active'),
 (current_setting('fia.seller_org_id')::uuid,'71000000-0000-0000-0000-000000000017','member','active');

-- Even a platform CEO cannot appoint a company authority before the company's
-- registration has been manually approved.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;
do $unapproved_company_cannot_receive_authority$
begin
  begin
    perform public.authorize_organization_l3_authority(
      current_setting('fia.unapproved_org_id')::uuid,
      '71000000-0000-0000-0000-000000000016',
      'ceo','grant','ci://registration-to-closure/unapproved-company-attempt',
      statement_timestamp()+interval '30 days',
      '82000000-0000-0000-0000-000000000018'
    );
    raise exception 'UNAPPROVED_COMPANY_RECEIVED_CEO_AUTHORITY';
  exception when insufficient_privilege then
    if sqlerrm <> 'ORGANIZATION_CEO_APPROVAL_REQUIRED' then raise; end if;
  end;
end
$unapproved_company_cannot_receive_authority$;
reset role;

-- The candidate list and the RPC both require a verified account email.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;
do $unverified_member_cannot_receive_authority$
begin
  begin
    perform public.authorize_organization_l3_authority(
      current_setting('fia.seller_org_id')::uuid,
      '71000000-0000-0000-0000-000000000017',
      'zone_manager','grant','ci://registration-to-closure/unverified-member-attempt',
      statement_timestamp()+interval '30 days',
      '82000000-0000-0000-0000-000000000019'
    );
    raise exception 'UNVERIFIED_MEMBER_RECEIVED_COMPANY_AUTHORITY';
  exception when insufficient_privilege then
    if sqlerrm <> 'TARGET_USER_VERIFIED_EMAIL_REQUIRED' then raise; end if;
  end;
end
$unverified_member_cannot_receive_authority$;
reset role;

do $approved_companies_start_restricted$
begin
  if (
    select count(*) from public.organizations
    where id in (
      current_setting('fia.seller_org_id')::uuid,
      current_setting('fia.buyer_org_id')::uuid,
      current_setting('fia.carrier_org_id')::uuid
    ) and status='active' and is_synthetic=false
  ) <> 3 then
    raise exception 'APPROVED_COMPANIES_NOT_REAL_AND_ACTIVE';
  end if;

  if (
    select count(*) from public.organization_members
    where (organization_id,user_id) in (
      (current_setting('fia.seller_org_id')::uuid,'71000000-0000-0000-0000-000000000012'::uuid),
      (current_setting('fia.buyer_org_id')::uuid,'71000000-0000-0000-0000-000000000013'::uuid),
      (current_setting('fia.carrier_org_id')::uuid,'71000000-0000-0000-0000-000000000014'::uuid)
    ) and member_role='member' and status='active'
  ) <> 3 then
    raise exception 'CEO_APPROVAL_DID_NOT_CREATE_BASIC_MEMBERSHIP';
  end if;

  if exists (
    select 1 from public.organization_members
    where organization_id in (
      current_setting('fia.seller_org_id')::uuid,
      current_setting('fia.buyer_org_id')::uuid,
      current_setting('fia.carrier_org_id')::uuid
    ) and member_role in ('admin','ceo','manager')
  ) then
    raise exception 'COMPANY_APPROVAL_GRANTED_ELEVATED_ROLE';
  end if;

  if (
    select count(*) from private.organization_security_profiles
    where organization_id in (
      current_setting('fia.seller_org_id')::uuid,
      current_setting('fia.buyer_org_id')::uuid,
      current_setting('fia.carrier_org_id')::uuid
    ) and trust_level='L0_DEMO' and verification_status='pending'
  ) <> 3 then
    raise exception 'APPROVED_COMPANIES_DID_NOT_START_AT_L0';
  end if;
end
$approved_companies_start_restricted$;

-- Search is limited to CEO-approved real companies and requires membership
-- in the owner's company. It returns names/IDs only, never contacts or tax data.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
set role authenticated;
do $approved_partner_search_is_scoped$
declare found_count integer;
begin
  select count(*) into found_count
  from public.search_operation_partner_organizations(
    current_setting('fia.seller_org_id')::uuid,'Compradora',10
  );
  if found_count<>1 then raise exception 'APPROVED_PARTNER_SEARCH_FAILED'; end if;
  select count(*) into found_count
  from public.search_operation_partner_organizations(
    current_setting('fia.seller_org_id')::uuid,'no aprobada',10
  );
  if found_count<>0 then raise exception 'UNAPPROVED_COMPANY_APPEARED_IN_PARTNER_SEARCH'; end if;
end
$approved_partner_search_is_scoped$;

do $unapproved_partner_cannot_be_used$
begin
  begin
    perform public.create_operation_draft(
      'Intento con empresa no aprobada','goods_delivery',
      current_setting('fia.seller_org_id')::uuid,
      current_setting('fia.seller_org_id')::uuid,
      current_setting('fia.carrier_org_id')::uuid,
      current_setting('fia.unapproved_org_id')::uuid,
      '81000000-0000-0000-0000-000000000099'
    );
    raise exception 'UNAPPROVED_PARTNER_USED_IN_REAL_OPERATION';
  exception when insufficient_privilege then
    if sqlerrm <> 'ALL_THREE_BUSINESSES_MUST_BE_CEO_APPROVED' then raise; end if;
  end;
end
$unapproved_partner_cannot_be_used$;

reset role;
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000015';
set role authenticated;
do $outsider_cannot_search_partner_directory$
begin
  begin
    perform * from public.search_operation_partner_organizations(
      current_setting('fia.seller_org_id')::uuid,'Compradora',10
    );
    raise exception 'OUTSIDER_SEARCHED_PARTNER_DIRECTORY';
  exception when insufficient_privilege then
    if sqlerrm <> 'ACTIVE_OWNER_ORGANIZATION_MEMBERSHIP_REQUIRED' then raise; end if;
  end;
end
$outsider_cannot_search_partner_directory$;
reset role;

-- 3) The seller creates a real (non-synthetic) draft while belonging only to
-- the seller company. Buyer and carrier membership is not required of creator.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
set role authenticated;
select public.create_operation_draft(
  'Entrega de pieza industrial — ensayo integral CI',
  'goods_delivery',
  current_setting('fia.seller_org_id')::uuid,
  current_setting('fia.seller_org_id')::uuid,
  current_setting('fia.carrier_org_id')::uuid,
  current_setting('fia.buyer_org_id')::uuid,
  '81000000-0000-0000-0000-000000000001'
) as operation_id \gset
select set_config('fia.operation_id', :'operation_id', false);

-- A retry with the same actor, request key and payload must return the
-- original draft. Reusing the key for a different payload must be rejected.
-- Inspect the private audit ledger as the migration-test owner, not as the
-- authenticated browser role (which is deliberately denied direct access).
reset role;
do $draft_idempotency_replay$
declare
  replay_operation_id uuid;
  created_event_count integer;
begin
  replay_operation_id := public.create_operation_draft(
    'Entrega de pieza industrial — ensayo integral CI',
    'goods_delivery',
    current_setting('fia.seller_org_id')::uuid,
    current_setting('fia.seller_org_id')::uuid,
    current_setting('fia.carrier_org_id')::uuid,
    current_setting('fia.buyer_org_id')::uuid,
    '81000000-0000-0000-0000-000000000001'
  );
  if replay_operation_id is distinct from current_setting('fia.operation_id')::uuid then
    raise exception 'DRAFT_IDEMPOTENCY_REPLAY_RETURNED_DIFFERENT_OPERATION';
  end if;
  select count(*) into created_event_count
  from public.operation_audit_events
  where actor_id='71000000-0000-0000-0000-000000000012'
    and request_id='81000000-0000-0000-0000-000000000001'
    and event_type='operation.created';
  if created_event_count<>1 then
    raise exception 'DRAFT_IDEMPOTENCY_REPLAY_DUPLICATED_AUDIT_EVENT';
  end if;

  begin
    perform public.create_operation_draft(
      'Otro título con la misma clave',
      'goods_delivery',
      current_setting('fia.seller_org_id')::uuid,
      current_setting('fia.seller_org_id')::uuid,
      current_setting('fia.carrier_org_id')::uuid,
      current_setting('fia.buyer_org_id')::uuid,
      '81000000-0000-0000-0000-000000000001'
    );
    raise exception 'DRAFT_IDEMPOTENCY_KEY_REUSE_ACCEPTED';
  exception when invalid_parameter_value then
    if sqlerrm <> 'IDEMPOTENCY_KEY_REUSED' then raise; end if;
  end;
end
$draft_idempotency_replay$;

-- The buyer must not discover the draft or its participant row before the
-- seller explicitly publishes invitations.
reset role;
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000013';
set role authenticated;
do $draft_is_private_until_publication$
begin
  if exists (
    select 1 from public.operations
    where id=current_setting('fia.operation_id')::uuid
  ) then raise exception 'BUYER_CAN_READ_UNPUBLISHED_DRAFT'; end if;
  if exists (
    select 1 from public.operation_participants
    where operation_id=current_setting('fia.operation_id')::uuid
  ) then raise exception 'BUYER_CAN_READ_UNPUBLISHED_PARTICIPANT_ROWS'; end if;
end
$draft_is_private_until_publication$;
reset role;
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
set role authenticated;

-- L0 companies must not publish a shared operation before L3 is authorized.
do $shared_operation_is_blocked_before_l3$
begin
  begin
    perform public.transition_operation(
      current_setting('fia.operation_id')::uuid,'invited',1,
      '84000000-0000-0000-0000-000000000001'
    );
    raise exception 'OPERATION_PUBLISHED_WITHOUT_L3';
  exception when insufficient_privilege then
    if sqlerrm <> 'TRUST_LEVEL_REQUIRED:L3_SHARED' then raise; end if;
  end;

  if not exists (
    select 1 from public.operations
    where id=current_setting('fia.operation_id')::uuid and status='draft'
  ) then
    raise exception 'L3_BLOCK_DID_NOT_PRESERVE_DRAFT';
  end if;
end
$shared_operation_is_blocked_before_l3$;
reset role;

-- 4) CI-only trust preparation: synthetic evidence and authority records.
-- This deliberately models the verified L3 prerequisites; it does not grant
-- trust to any real company in the hosted Supabase project.
update private.organization_security_profiles
set trust_level='L3_SHARED',
    verification_status='verified',
    verified_controls=jsonb_build_object(
      'organizationIdentified',true,
      'termsAccepted',true,
      'tenantBoundaryReady',true,
      'auditReady',true,
      'incidentContactDefined',true,
      'identityVerified',true,
      'strongAuthenticationReady',true,
      'secretsManaged',true,
      'dataMinimizationReady',true,
      'retentionPolicyReady',true,
      'securityTestsPassed',true,
      'dataPermitsReady',true,
      'grantExpiryReady',true,
      'grantRevocationReady',true,
      'partnerIdentityVerified',true,
      'purposeLimitationReady',true,
      'crossOrgIsolationTestsPassed',true
    ),
    verified_at=statement_timestamp(),
    valid_until=statement_timestamp()+interval '30 days',
    verified_by='71000000-0000-0000-0000-000000000008'
where organization_id in (
  current_setting('fia.seller_org_id')::uuid,
  current_setting('fia.buyer_org_id')::uuid,
  current_setting('fia.carrier_org_id')::uuid
);

-- A basic member cannot authorize L3 without a separately verified authority record.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
set role authenticated;
do $ordinary_member_cannot_self_authorize_l3$
begin
  begin
    perform public.authorize_organization_l3(
      current_setting('fia.seller_org_id')::uuid,
      '82000000-0000-0000-0000-000000000099',
      statement_timestamp()+interval '15 days'
    );
    raise exception 'UNVERIFIED_MEMBER_AUTHORIZED_L3';
  exception when insufficient_privilege then
    if sqlerrm <> 'L3_AUTHORITY_NOT_VERIFIED' then raise; end if;
  end;
end
$ordinary_member_cannot_self_authorize_l3$;
reset role;

-- 4) The platform CEO appoints and verifies company CEOs / zone managers
-- through the same audited RPC exposed to the private CEO control panel.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;
select public.authorize_organization_l3_authority(
 current_setting('fia.seller_org_id')::uuid,
 '71000000-0000-0000-0000-000000000012',
 'ceo','grant','ci://registration-to-closure/seller-ceo',
 statement_timestamp()+interval '30 days',
 '82000000-0000-0000-0000-000000000011'
);
select public.authorize_organization_l3_authority(
 current_setting('fia.buyer_org_id')::uuid,
 '71000000-0000-0000-0000-000000000013',
 'zone_manager','grant','ci://registration-to-closure/buyer-manager',
 statement_timestamp()+interval '30 days',
 '82000000-0000-0000-0000-000000000012'
);
select public.authorize_organization_l3_authority(
 current_setting('fia.carrier_org_id')::uuid,
 '71000000-0000-0000-0000-000000000014',
 'zone_manager','grant','ci://registration-to-closure/carrier-manager',
 statement_timestamp()+interval '30 days',
 '82000000-0000-0000-0000-000000000013'
);

-- A company CEO or manager is not the FIA&CO platform CEO and cannot appoint
-- another administrator or authority.
reset role;
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
set role authenticated;
do $company_ceo_cannot_appoint_another_authority$
begin
  begin
    perform public.authorize_organization_l3_authority(
      current_setting('fia.seller_org_id')::uuid,
      '71000000-0000-0000-0000-000000000016',
      'ceo','grant','ci://unauthorized-company-ceo',
      statement_timestamp()+interval '30 days',
      '82000000-0000-0000-0000-000000000014'
    );
    raise exception 'COMPANY_CEO_APPOINTED_SECOND_CEO';
  exception when insufficient_privilege then
    if sqlerrm <> 'PLATFORM_CEO_REQUIRED' then raise; end if;
  end;
end
$company_ceo_cannot_appoint_another_authority$;
reset role;

-- A second active member cannot be appointed as company CEO while one is
-- already assigned. The platform CEO must explicitly revoke the former CEO first.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;
do $organization_has_only_one_active_ceo$
begin
  begin
    perform public.authorize_organization_l3_authority(
      current_setting('fia.seller_org_id')::uuid,
      '71000000-0000-0000-0000-000000000016',
      'ceo','grant','ci://registration-to-closure/second-ceo-attempt',
      statement_timestamp()+interval '30 days',
      '82000000-0000-0000-0000-000000000017'
    );
    raise exception 'SECOND_COMPANY_CEO_WAS_ASSIGNED';
  exception when unique_violation then
    if sqlerrm <> 'ORGANIZATION_CEO_ALREADY_ASSIGNED' then raise; end if;
  end;
end
$organization_has_only_one_active_ceo$;

-- The platform CEO alone can review the candidate list; a company not yet
-- admitted by manual approval is not listed.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;
do $ceo_authority_candidate_list_is_scoped$
declare candidate_count integer;
begin
  select count(*) into candidate_count from public.list_organization_authority_candidates();
  if candidate_count<>4 then raise exception 'CEO_AUTHORITY_CANDIDATE_LIST_INVALID:%',candidate_count; end if;
  if exists (
    select 1 from public.list_organization_authority_candidates()
    where user_id='71000000-0000-0000-0000-000000000017'
  ) then raise exception 'UNVERIFIED_EMAIL_APPEARED_IN_CEO_CANDIDATES'; end if;
  if exists (
    select 1 from public.list_organization_authority_candidates()
    where organization_id=current_setting('fia.unapproved_org_id')::uuid
  ) then raise exception 'UNAPPROVED_ORGANIZATION_APPEARED_IN_CEO_CANDIDATES'; end if;
end
$ceo_authority_candidate_list_is_scoped$;



set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
set role authenticated;
select public.authorize_organization_l3(
  current_setting('fia.seller_org_id')::uuid,
  '82000000-0000-0000-0000-000000000001',
  statement_timestamp()+interval '15 days'
);

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000013';
select public.authorize_organization_l3(
  current_setting('fia.buyer_org_id')::uuid,
  '82000000-0000-0000-0000-000000000002',
  statement_timestamp()+interval '15 days'
);

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000014';
select public.authorize_organization_l3(
  current_setting('fia.carrier_org_id')::uuid,
  '82000000-0000-0000-0000-000000000003',
  statement_timestamp()+interval '15 days'
);

-- The platform CEO revokes the buyer's manager authority after it has already
-- authorized L3. Both the general L3 predicate and the trust-level predicate
-- must fail immediately, even though the old authorization event still exists.
reset role;
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;
select public.authorize_organization_l3_authority(
 current_setting('fia.buyer_org_id')::uuid,
 '71000000-0000-0000-0000-000000000013',
 'zone_manager','revoke','ci://registration-to-closure/buyer-manager-revoked',
 null,
 '82000000-0000-0000-0000-000000000015'
);
reset role;

do $buyer_l3_is_revoked_immediately$
begin
  if private.organization_has_l3_authorization(current_setting('fia.buyer_org_id')::uuid) then
    raise exception 'BUYER_L3_REMAINS_ACTIVE_AFTER_AUTHORITY_REVOCATION';
  end if;
  if private.organization_has_trust_level(current_setting('fia.buyer_org_id')::uuid,'L3_SHARED') then
    raise exception 'BUYER_L3_TRUST_LEVEL_REMAINS_ACTIVE_AFTER_AUTHORITY_REVOCATION';
  end if;
end
$buyer_l3_is_revoked_immediately$;

-- Re-appointment is a new CEO decision with new evidence and a new expiry.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;
select public.authorize_organization_l3_authority(
 current_setting('fia.buyer_org_id')::uuid,
 '71000000-0000-0000-0000-000000000013',
 'zone_manager','grant','ci://registration-to-closure/buyer-manager-reappointed',
 statement_timestamp()+interval '30 days',
 '82000000-0000-0000-0000-000000000016'
);
reset role;
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000013';
set role authenticated;
select public.authorize_organization_l3(
  current_setting('fia.buyer_org_id')::uuid,
  '82000000-0000-0000-0000-000000000004',
  statement_timestamp()+interval '15 days'
);
reset role;

do $company_authority_appointments_are_audited$
begin
  if not exists (
    select 1 from public.organization_members
    where organization_id=current_setting('fia.seller_org_id')::uuid
      and user_id='71000000-0000-0000-0000-000000000012'
      and member_role='ceo' and status='active'
  ) then raise exception 'SELLER_CEO_ROLE_NOT_ASSIGNED'; end if;
  if not exists (
    select 1 from public.organization_members
    where organization_id=current_setting('fia.buyer_org_id')::uuid
      and user_id='71000000-0000-0000-0000-000000000013'
      and member_role='manager' and status='active'
  ) then raise exception 'BUYER_MANAGER_ROLE_NOT_ASSIGNED'; end if;
  if not exists (
    select 1 from private.organization_l3_authority_verifications v
    where v.organization_id=current_setting('fia.buyer_org_id')::uuid
      and v.user_id='71000000-0000-0000-0000-000000000013'
      and v.authority_type='zone_manager'
      and v.verification_status='verified'
      and v.valid_until>statement_timestamp()
      and v.id=(
        select latest.id from private.organization_l3_authority_verifications latest
        where latest.organization_id=v.organization_id
          and latest.user_id=v.user_id
          and latest.authority_type=v.authority_type
        order by latest.created_at desc,latest.id desc limit 1
      )
  ) then raise exception 'BUYER_MANAGER_LATEST_VERIFICATION_NOT_ACTIVE'; end if;
  if not exists (
    select 1 from private.organization_l3_authority_verifications
    where organization_id=current_setting('fia.buyer_org_id')::uuid
      and user_id='71000000-0000-0000-0000-000000000013'
      and verification_status='revoked'
  ) then raise exception 'BUYER_MANAGER_OLD_VERIFICATION_NOT_REVOKED'; end if;
  if (select count(*) from private.organization_l3_authority_appointment_events
      where organization_id in (
        current_setting('fia.seller_org_id')::uuid,
        current_setting('fia.buyer_org_id')::uuid,
        current_setting('fia.carrier_org_id')::uuid
      ))<>5 then raise exception 'COMPANY_AUTHORITY_APPOINTMENT_AUDIT_INCOMPLETE'; end if;
end
$company_authority_appointments_are_audited$;

-- 5) The seller publishes the operation only after all three L3 authorizations.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
set role authenticated;
select version as operation_version from public.operations where id=current_setting('fia.operation_id')::uuid \gset
select public.transition_operation(
  current_setting('fia.operation_id')::uuid,'invited',:'operation_version'::integer,
  '84000000-0000-0000-0000-000000000002'
);

-- A user outside all three companies cannot accept an invitation or read the operation.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000015';
do $outsider_cannot_join_or_read$
begin
  begin
    perform public.accept_operation_invitation(
      current_setting('fia.operation_id')::uuid,'seller',
      '81000000-0000-0000-0000-000000000099'
    );
    raise exception 'OUTSIDER_ACCEPTED_COMPANY_INVITATION';
  exception when insufficient_privilege then
    if sqlerrm <> 'INVITATION_NOT_ACCESSIBLE' then raise; end if;
  end;

  if private.can_access_operation(current_setting('fia.operation_id')::uuid)
     or exists (
       select 1 from public.operations
       where id=current_setting('fia.operation_id')::uuid
     ) then
    raise exception 'OUTSIDER_CAN_READ_OPERATION';
  end if;
end
$outsider_cannot_join_or_read$;

-- 6) Each distinct company account accepts only its own role.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
select public.accept_operation_invitation(
  current_setting('fia.operation_id')::uuid,'seller',
  '81000000-0000-0000-0000-000000000011'
);

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000013';
select public.accept_operation_invitation(
  current_setting('fia.operation_id')::uuid,'buyer',
  '81000000-0000-0000-0000-000000000012'
);

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000014';
select public.accept_operation_invitation(
  current_setting('fia.operation_id')::uuid,'carrier',
  '81000000-0000-0000-0000-000000000013'
);

-- The database automatically accepts the operation when the third
-- distinct participant accepts. The application must not send a duplicate transition.
do $three_acceptances_automatically_accept_operation$
begin
  if not exists (
    select 1 from public.operations
    where id=current_setting('fia.operation_id')::uuid and status='accepted'
  ) then
    raise exception 'THREE_PARTICIPANT_ACCEPTANCE_DID_NOT_ADVANCE_OPERATION';
  end if;
end
$three_acceptances_automatically_accept_operation$;

-- 7) Record a real-flow incident, then resolve it as the operation owner.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000013';
insert into public.operation_incidents
  (operation_id,incident_type,description,blocks_progress,opened_by)
values
  (current_setting('fia.operation_id')::uuid,'logistics',
   'Desajuste de horario detectado en ensayo CI',true,auth.uid())
returning id as incident_id \gset
select set_config('fia.incident_id', :'incident_id', false);

-- Inspect the blocked state with the test owner, not through the participant RLS role.
reset role;
do $blocking_incident_stops_progress$
begin
  if not exists (
    select 1 from public.operations
    where id=current_setting('fia.operation_id')::uuid
      and status='blocked' and status_before_block='accepted'
  ) then
    raise exception 'BLOCKING_INCIDENT_DID_NOT_BLOCK_OPERATION';
  end if;
end
$blocking_incident_stops_progress$;

-- A participant must not be able to confirm while a blocking incident is open.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
set role authenticated;
do $blocked_operation_rejects_confirmation$
begin
  begin
    insert into public.operation_confirmations
      (operation_id,participant_role,confirmation_type,confirmed_by,idempotency_key,metadata)
    values
      (current_setting('fia.operation_id')::uuid,'seller','terms',auth.uid(),
       '83000000-0000-0000-0000-000000000099','{"source":"ci_blocking_incident_attempt"}'::jsonb);
    raise exception 'BLOCKED_OPERATION_ACCEPTED_CONFIRMATION';
  exception when insufficient_privilege then
    if sqlerrm <> 'OPERATION_BLOCKED' then raise; end if;
  end;
end
$blocked_operation_rejects_confirmation$;
reset role;

do $blocked_confirmation_was_not_persisted$
begin
  if exists (
    select 1 from public.operation_confirmations
    where idempotency_key='83000000-0000-0000-0000-000000000099'
  ) then
    raise exception 'BLOCKED_CONFIRMATION_WAS_PERSISTED';
  end if;
end
$blocked_confirmation_was_not_persisted$;

reset role;

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
set role authenticated;
update public.operation_incidents
set status='resolved',
    resolved_by=auth.uid(),
    resolved_at='2000-01-01 00:00:00+00',
    resolution_note='Horario corregido y confirmado en ensayo CI'
where id=current_setting('fia.incident_id')::uuid;
reset role;

do $incident_was_resolved_by_owner_with_server_time$
begin
  if not exists (
    select 1 from public.operation_incidents
    where id=current_setting('fia.incident_id')::uuid
      and status='resolved'
      and resolved_by='71000000-0000-0000-0000-000000000012'
      and resolved_at>statement_timestamp()-interval '1 minute'
      and resolution_note='Horario corregido y confirmado en ensayo CI'
  ) then
    raise exception 'INCIDENT_RESOLUTION_NOT_VERIFIED';
  end if;
end
$incident_was_resolved_by_owner_with_server_time$;

-- 8) Confirmations drive the next stages automatically through database triggers.
-- Seller terms and carrier pickup are recorded first; dispatch plus pickup
-- advances to transit, delivery advances to delivered, and buyer receipt closes.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
set role authenticated;
insert into public.operation_confirmations
  (operation_id,participant_role,confirmation_type,confirmed_by,idempotency_key,metadata)
values
  (current_setting('fia.operation_id')::uuid,'seller','terms',auth.uid(),
   '83000000-0000-0000-0000-000000000001','{"source":"ci_rehearsal"}'::jsonb);

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000014';
insert into public.operation_confirmations
  (operation_id,participant_role,confirmation_type,confirmed_by,idempotency_key,metadata)
values
  (current_setting('fia.operation_id')::uuid,'carrier','pickup',auth.uid(),
   '83000000-0000-0000-0000-000000000002','{"source":"ci_rehearsal"}'::jsonb);

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000012';
insert into public.operation_confirmations
  (operation_id,participant_role,confirmation_type,confirmed_by,idempotency_key,metadata)
values
  (current_setting('fia.operation_id')::uuid,'seller','dispatch',auth.uid(),
   '83000000-0000-0000-0000-000000000006','{"source":"ci_rehearsal"}'::jsonb);

do $dispatch_and_pickup_advance_to_transit$
begin
  if not exists (
    select 1 from public.operations
    where id=current_setting('fia.operation_id')::uuid and status='in_transit'
  ) then
    raise exception 'DISPATCH_AND_PICKUP_DID_NOT_ADVANCE_TO_TRANSIT';
  end if;
end
$dispatch_and_pickup_advance_to_transit$;

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000014';
insert into public.operation_confirmations
  (operation_id,participant_role,confirmation_type,confirmed_by,idempotency_key,metadata)
values
  (current_setting('fia.operation_id')::uuid,'carrier','delivery',auth.uid(),
   '83000000-0000-0000-0000-000000000003','{"source":"ci_rehearsal"}'::jsonb);

do $carrier_delivery_advances_to_delivered$
begin
  if not exists (
    select 1 from public.operations
    where id=current_setting('fia.operation_id')::uuid and status='delivered'
  ) then
    raise exception 'CARRIER_DELIVERY_DID_NOT_ADVANCE_TO_DELIVERED';
  end if;
end
$carrier_delivery_advances_to_delivered$;

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000013';
insert into public.operation_confirmations
  (operation_id,participant_role,confirmation_type,confirmed_by,idempotency_key,metadata)
values
  (current_setting('fia.operation_id')::uuid,'buyer','receipt',auth.uid(),
   '83000000-0000-0000-0000-000000000004','{"source":"ci_rehearsal"}'::jsonb),
  (current_setting('fia.operation_id')::uuid,'buyer','completion',auth.uid(),
   '83000000-0000-0000-0000-000000000005','{"source":"ci_rehearsal"}'::jsonb);

do $buyer_receipt_advances_to_completed$
begin
  if not exists (
    select 1 from public.operations
    where id=current_setting('fia.operation_id')::uuid and status='completed'
  ) then
    raise exception 'BUYER_RECEIPT_DID_NOT_COMPLETE_OPERATION';
  end if;
end
$buyer_receipt_advances_to_completed$;
reset role;

-- 9) Final evidence: real (non-synthetic) operation, three accepted companies,
-- resolved incident, role-bound confirmations and a complete audit trail.
do $registration_to_closure_is_complete$
begin
  if not exists (
    select 1 from public.operations
    where id=current_setting('fia.operation_id')::uuid
      and status='completed' and version>=6 and is_synthetic=false
  ) then
    raise exception 'REAL_OPERATION_DID_NOT_REACH_COMPLETED';
  end if;

  if (
    select count(*) from public.operation_participants
    where operation_id=current_setting('fia.operation_id')::uuid
      and status='accepted' and accepted_by in (
        '71000000-0000-0000-0000-000000000012',
        '71000000-0000-0000-0000-000000000013',
        '71000000-0000-0000-0000-000000000014'
      )
  ) <> 3 then
    raise exception 'THREE_DISTINCT_PARTICIPANTS_NOT_ACCEPTED';
  end if;

  if (
    select count(*) from public.operation_confirmations
    where operation_id=current_setting('fia.operation_id')::uuid
  ) <> 6 then
    raise exception 'PARTICIPANT_CONFIRMATIONS_INCOMPLETE';
  end if;

  if (
    select count(*) from public.operation_audit_events
    where operation_id=current_setting('fia.operation_id')::uuid
      and event_type='participant.accepted'
  ) <> 3 then
    raise exception 'PARTICIPANT_ACCEPTANCE_AUDIT_INCOMPLETE';
  end if;

  if (
    select count(*) from public.operation_audit_events
    where operation_id=current_setting('fia.operation_id')::uuid
      and event_type='operation.transition'
  ) <> 1 then
    raise exception 'OPERATION_TRANSITION_AUDIT_INCOMPLETE';
  end if;

  if (
    select count(*) from public.operation_audit_events
    where operation_id=current_setting('fia.operation_id')::uuid
      and event_type='operation.accepted'
  ) <> 1 then
    raise exception 'AUTOMATIC_ACCEPTANCE_AUDIT_INCOMPLETE';
  end if;

  if exists (
    select 1 from public.operation_audit_events
    where operation_id=current_setting('fia.operation_id')::uuid
      and (event_hash is null or length(event_hash)<>64)
  ) then
    raise exception 'OPERATION_AUDIT_HASH_INVALID';
  end if;

  if (
    select count(*) from public.business_registration_requests
    where id in (
      current_setting('fia.seller_request_id')::uuid,
      current_setting('fia.buyer_request_id')::uuid,
      current_setting('fia.carrier_request_id')::uuid
    ) and status='approved' and organization_id is not null
  ) <> 3 then
    raise exception 'THREE_BUSINESS_REGISTRATIONS_NOT_APPROVED';
  end if;
end
$registration_to_closure_is_complete$;

\echo 'REGISTRATION_TO_CLOSURE_POSTGRES_INTEGRATION: PASS'
