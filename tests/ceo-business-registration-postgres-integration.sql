\set ON_ERROR_STOP on

-- Isolated CI test: platform CEO authority, manual company approval and
-- the invariant that approval never grants an organization admin role.
insert into auth.users(id,email,email_confirmed_at) values
 ('71000000-0000-0000-0000-000000000008','brunojrsousanunes@gmail.com',statement_timestamp()),
 ('71000000-0000-0000-0000-000000000009','applicant-one@example.test',statement_timestamp()),
 ('71000000-0000-0000-0000-000000000010','applicant-two@example.test',statement_timestamp()),
 ('71000000-0000-0000-0000-000000000011','other-admin@example.test',statement_timestamp());

insert into private.platform_authorities
 (authority_key,user_id,email_at_binding,status)
values
 ('platform_ceo','71000000-0000-0000-0000-000000000008',
  'brunojrsousanunes@gmail.com','active');

insert into public.profiles(user_id,display_name,platform_role) values
 ('71000000-0000-0000-0000-000000000008','CEO CI','admin'),
 ('71000000-0000-0000-0000-000000000009','Solicitante Uno','member'),
 ('71000000-0000-0000-0000-000000000010','Solicitante Dos','member'),
 ('71000000-0000-0000-0000-000000000011','Admin sin autoridad CEO','member');

-- Create the second global admin only through the CEO RPC, so the guard
-- verifies the same audited transaction path used by the application.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;
select public.authorize_platform_admin(
 '71000000-0000-0000-0000-000000000011','grant',
 '74000000-0000-0000-0000-000000000299'
);
reset role;

-- A normal authenticated user can submit a request, but cannot create an
-- organization or membership through that request.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000009';
set role authenticated;

select (public.request_business_registration(
  'Empresa solicitante uno','Marca Uno','ES','1234',
  'Solicitante Uno','+34 600 000 001','https://empresa-uno.example',
  '74000000-0000-0000-0000-000000000101'
)).id as approved_request_id \gset
select set_config('test.approved_request_id', :'approved_request_id', false);

select (public.request_business_registration(
  'Empresa solicitante uno','Marca Uno','ES','1234',
  'Solicitante Uno','+34 600 000 001','https://empresa-uno.example',
  '74000000-0000-0000-0000-000000000101'
)).id as replayed_request_id \gset
select set_config('test.replayed_request_id', :'replayed_request_id', false);

do $request_retry_is_idempotent$
begin
  if current_setting('test.approved_request_id') <> current_setting('test.replayed_request_id') then
    raise exception 'IDENTICAL_BUSINESS_REQUEST_RETRY_CREATED_DUPLICATE';
  end if;
end
$request_retry_is_idempotent$;

do $one_pending_request_per_user$
begin
  begin
    perform public.request_business_registration(
      'Otra empresa','Otra marca','ES','9999',
      'Solicitante Uno',null,null,
      '74000000-0000-0000-0000-000000000102'
    );
    raise exception 'SECOND_PENDING_BUSINESS_REQUEST_ACCEPTED';
  exception when unique_violation then
    if sqlerrm <> 'BUSINESS_REGISTRATION_ALREADY_PENDING' then raise; end if;
  end;
end
$one_pending_request_per_user$;

do $requester_cannot_reuse_key_with_new_payload$
begin
  begin
    perform public.request_business_registration(
      'Nombre manipulado','Marca Uno','ES','1234',
      'Solicitante Uno','+34 600 000 001','https://empresa-uno.example',
      '74000000-0000-0000-0000-000000000101'
    );
    raise exception 'BUSINESS_REQUEST_KEY_REUSED_WITH_DIFFERENT_PAYLOAD';
  exception when invalid_parameter_value then
    if sqlerrm <> 'IDEMPOTENCY_KEY_REUSED' then raise; end if;
  end;
end
$requester_cannot_reuse_key_with_new_payload$;

reset role;

do $request_did_not_create_company_or_membership$
begin
  if exists (
    select 1 from public.business_registration_requests
    where id = current_setting('test.approved_request_id')::uuid
      and (status <> 'pending' or organization_id is not null)
  ) then
    raise exception 'BUSINESS_REQUEST_NOT_PENDING';
  end if;
  if exists (
    select 1 from public.organization_members
    where user_id = '71000000-0000-0000-0000-000000000009'
  ) then
    raise exception 'REQUEST_AUTOMATICALLY_CREATED_MEMBERSHIP';
  end if;
end
$request_did_not_create_company_or_membership$;

-- A second global admin profile is not the platform CEO unless explicitly
-- present in the protected platform authority registry.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000011';
set role authenticated;

do $non_ceo_admin_cannot_review$
begin
  begin
    perform * from public.list_pending_business_registration_requests();
    raise exception 'NON_CEO_ADMIN_LISTED_BUSINESS_REQUESTS';
  exception when insufficient_privilege then
    if sqlerrm <> 'PLATFORM_CEO_REQUIRED' then raise; end if;
  end;
  begin
    perform public.review_business_registration(
      current_setting('test.approved_request_id')::uuid,'approve',null,
      '74000000-0000-0000-0000-000000000201'
    );
    raise exception 'NON_CEO_ADMIN_APPROVED_BUSINESS';
  exception when insufficient_privilege then
    if sqlerrm <> 'PLATFORM_CEO_REQUIRED' then raise; end if;
  end;
  begin
    perform public.authorize_platform_admin(
      '71000000-0000-0000-0000-000000000009','grant',
      '74000000-0000-0000-0000-000000000204'
    );
    raise exception 'NON_CEO_ADMIN_GRANTED_PLATFORM_ADMIN';
  exception when insufficient_privilege then
    if sqlerrm <> 'PLATFORM_CEO_REQUIRED' then raise; end if;
  end;
  begin
    perform public.authorize_organization_admin(
      '72000000-0000-0000-0000-000000000001',
      '71000000-0000-0000-0000-000000000009','grant',
      '74000000-0000-0000-0000-000000000205'
    );
    raise exception 'NON_CEO_ADMIN_GRANTED_COMPANY_ADMIN';
  exception when insufficient_privilege then
    if sqlerrm <> 'PLATFORM_CEO_REQUIRED' then raise; end if;
  end;
end
$non_ceo_admin_cannot_review$;

-- A member cannot elevate their own global role.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000009';

do $users_cannot_grant_themselves_admin$
begin
  begin
    update public.profiles set platform_role='admin'
    where user_id='71000000-0000-0000-0000-000000000009';
    raise exception 'SELF_ADMIN_ROLE_ESCALATION_ACCEPTED';
  exception when insufficient_privilege then
    null;
  end;
end
$users_cannot_grant_themselves_admin$;

reset role;
-- A privileged SQL path that bypasses RLS must still fail without an
-- authorization event created by the CEO RPC in this same transaction.
do $privileged_sql_cannot_bypass_platform_admin_guard$
begin
  begin
    update public.profiles set platform_role='admin'
    where user_id='71000000-0000-0000-0000-000000000009';
    raise exception 'PRIVILEGED_PLATFORM_ADMIN_PROMOTION_WAS_ALLOWED';
  exception when insufficient_privilege then
    if sqlerrm <> 'CEO_AUTHORIZATION_REQUIRED_FOR_ADMIN' then raise; end if;
  end;
end
$privileged_sql_cannot_bypass_platform_admin_guard$;


-- A second company request exercises the manual rejection path.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000010';
set role authenticated;

select (public.request_business_registration(
  'Empresa solicitante dos','Marca Dos','ES','5678',
  'Solicitante Dos','+34 600 000 002',null,
  '74000000-0000-0000-0000-000000000103'
)).id as rejected_request_id \gset
select set_config('test.rejected_request_id', :'rejected_request_id', false);

reset role;

-- Only the explicitly bound, verified platform CEO can see and review queues.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;

do $ceo_can_review_and_approve$
declare pending_count integer;
begin
  select count(*) into pending_count
  from public.list_pending_business_registration_requests();
  if pending_count <> 2 then
    raise exception 'CEO_PENDING_QUEUE_COUNT_INVALID';
  end if;
end
$ceo_can_review_and_approve$;

select (public.review_business_registration(
  current_setting('test.approved_request_id')::uuid,'approve','Aprobación manual de prueba',
  '74000000-0000-0000-0000-000000000202'
)).organization_id as approved_organization_id \gset
select set_config('test.approved_organization_id', :'approved_organization_id', false);

select (public.review_business_registration(
  current_setting('test.approved_request_id')::uuid,'approve','Aprobación manual de prueba',
  '74000000-0000-0000-0000-000000000202'
)).organization_id as replayed_organization_id \gset
select set_config('test.replayed_organization_id', :'replayed_organization_id', false);

reset role;
do $approved_company_has_only_basic_membership$
begin
  if current_setting('test.approved_organization_id') <> current_setting('test.replayed_organization_id') then
    raise exception 'CEO_APPROVAL_RETRY_CREATED_DUPLICATE_ORGANIZATION';
  end if;
  if not exists (
    select 1 from public.organization_members
    where organization_id = current_setting('test.approved_organization_id')::uuid
      and user_id = '71000000-0000-0000-0000-000000000009'
      and member_role = 'member' and status = 'active'
  ) then
    raise exception 'APPROVED_COMPANY_BASIC_MEMBERSHIP_MISSING';
  end if;
  if exists (
    select 1 from public.organization_members
    where organization_id = current_setting('test.approved_organization_id')::uuid
      and member_role in ('admin','ceo','manager')
  ) then
    raise exception 'BUSINESS_APPROVAL_GRANTED_ELEVATED_ROLE';
  end if;
  if not exists (
    select 1 from public.organization_verifications
    where organization_id = current_setting('test.approved_organization_id')::uuid
      and verification_status = 'pending'
      and verification_method = 'manual_ceo_intake'
  ) then
    raise exception 'COMPANY_VERIFICATION_DID_NOT_REMAIN_PENDING';
  end if;
  if not exists (
    select 1 from private.organization_security_profiles
    where organization_id = current_setting('test.approved_organization_id')::uuid
      and trust_level = 'L0_DEMO' and verification_status = 'pending'
  ) then
    raise exception 'COMPANY_SECURITY_PROFILE_NOT_RESTRICTED_TO_L0';
  end if;
  if (select count(*) from private.business_registration_events
      where request_id = current_setting('test.approved_request_id')::uuid and action='approved') <> 1 then
    raise exception 'CEO_APPROVAL_AUDIT_EVENT_NOT_IDEMPOTENT';
  end if;
end
$approved_company_has_only_basic_membership$;

-- Even the database-owner path cannot promote a member directly: the CEO RPC
-- must create a matching audit event in the same transaction.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
do $privileged_sql_cannot_bypass_company_admin_guard$
begin
  begin
    update public.organization_members set member_role='admin'
    where organization_id=current_setting('test.approved_organization_id')::uuid
      and user_id='71000000-0000-0000-0000-000000000009';
    raise exception 'PRIVILEGED_COMPANY_ADMIN_PROMOTION_WAS_ALLOWED';
  exception when insufficient_privilege then
    if sqlerrm <> 'CEO_AUTHORIZATION_REQUIRED_FOR_ADMIN' then raise; end if;
  end;
end
$privileged_sql_cannot_bypass_company_admin_guard$;

set role authenticated;
-- Admin roles can be granted and revoked only through CEO-authorized RPCs.
select public.authorize_organization_admin(
  current_setting('test.approved_organization_id')::uuid,
  '71000000-0000-0000-0000-000000000009','grant',
  '74000000-0000-0000-0000-000000000206'
);
reset role;
do $company_admin_grant_is_audited$
begin
  if not exists (
    select 1 from public.organization_members
    where organization_id = current_setting('test.approved_organization_id')::uuid
      and user_id = '71000000-0000-0000-0000-000000000009'
      and member_role = 'admin' and status = 'active'
  ) then
    raise exception 'CEO_COMPANY_ADMIN_GRANT_NOT_APPLIED';
  end if;
  if (select count(*) from private.organization_admin_authorization_events
      where organization_id = current_setting('test.approved_organization_id')::uuid
        and target_user_id = '71000000-0000-0000-0000-000000000009'
        and action = 'granted') <> 1 then
    raise exception 'CEO_COMPANY_ADMIN_GRANT_NOT_AUDITED';
  end if;
end
$company_admin_grant_is_audited$;

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
do $direct_company_admin_revocation_requires_ceo_rpc$
begin
  begin
    update public.organization_members set member_role='member'
    where organization_id=current_setting('test.approved_organization_id')::uuid
      and user_id='71000000-0000-0000-0000-000000000009';
    raise exception 'DIRECT_COMPANY_ADMIN_REVOCATION_WAS_ALLOWED';
  exception when insufficient_privilege then
    if sqlerrm <> 'CEO_AUTHORIZATION_REQUIRED_FOR_ADMIN' then raise; end if;
  end;
end
$direct_company_admin_revocation_requires_ceo_rpc$;

set role authenticated;
select public.authorize_organization_admin(
  current_setting('test.approved_organization_id')::uuid,
  '71000000-0000-0000-0000-000000000009','revoke',
  '74000000-0000-0000-0000-000000000207'
);
reset role;
do $company_admin_revoke_is_audited$
begin
  if not exists (
    select 1 from public.organization_members
    where organization_id = current_setting('test.approved_organization_id')::uuid
      and user_id = '71000000-0000-0000-0000-000000000009'
      and member_role = 'member' and status = 'active'
  ) then
    raise exception 'CEO_COMPANY_ADMIN_REVOKE_NOT_APPLIED';
  end if;
  if (select count(*) from private.organization_admin_authorization_events
      where organization_id = current_setting('test.approved_organization_id')::uuid
        and target_user_id = '71000000-0000-0000-0000-000000000009'
        and action = 'revoked') <> 1 then
    raise exception 'CEO_COMPANY_ADMIN_REVOKE_NOT_AUDITED';
  end if;
end
$company_admin_revoke_is_audited$;

set role authenticated;
select public.authorize_platform_admin(
  '71000000-0000-0000-0000-000000000009','grant',
  '74000000-0000-0000-0000-000000000208'
);
reset role;
do $platform_admin_grant_is_audited$
begin
  if not exists (
    select 1 from public.profiles
    where user_id = '71000000-0000-0000-0000-000000000009'
      and platform_role = 'admin'
  ) then
    raise exception 'CEO_PLATFORM_ADMIN_GRANT_NOT_APPLIED';
  end if;
  if (select count(*) from private.platform_admin_authorization_events
      where target_user_id = '71000000-0000-0000-0000-000000000009'
        and action = 'granted') <> 1 then
    raise exception 'CEO_PLATFORM_ADMIN_GRANT_NOT_AUDITED';
  end if;
end
$platform_admin_grant_is_audited$;

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
do $direct_platform_admin_revocation_requires_ceo_rpc$
begin
  begin
    update public.profiles set platform_role='member'
    where user_id='71000000-0000-0000-0000-000000000009';
    raise exception 'DIRECT_PLATFORM_ADMIN_REVOCATION_WAS_ALLOWED';
  exception when insufficient_privilege then
    if sqlerrm <> 'CEO_AUTHORIZATION_REQUIRED_FOR_ADMIN' then raise; end if;
  end;
end
$direct_platform_admin_revocation_requires_ceo_rpc$;

set role authenticated;
-- A newly authorized global admin still cannot act as the platform CEO.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000009';
do $platform_admin_is_not_automatically_ceo$
begin
  begin
    perform * from public.list_pending_business_registration_requests();
    raise exception 'PLATFORM_ADMIN_AUTOMATICALLY_BECAME_CEO';
  exception when insufficient_privilege then
    if sqlerrm <> 'PLATFORM_CEO_REQUIRED' then raise; end if;
  end;
end
$platform_admin_is_not_automatically_ceo$;

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
select public.authorize_platform_admin(
  '71000000-0000-0000-0000-000000000009','revoke',
  '74000000-0000-0000-0000-000000000209'
);
reset role;
do $platform_admin_revoke_is_audited$
begin
  if not exists (
    select 1 from public.profiles
    where user_id = '71000000-0000-0000-0000-000000000009'
      and platform_role = 'member'
  ) then
    raise exception 'CEO_PLATFORM_ADMIN_REVOKE_NOT_APPLIED';
  end if;
  if (select count(*) from private.platform_admin_authorization_events
      where target_user_id = '71000000-0000-0000-0000-000000000009'
        and action = 'revoked') <> 1 then
    raise exception 'CEO_PLATFORM_ADMIN_REVOKE_NOT_AUDITED';
  end if;
end
$platform_admin_revoke_is_audited$;

set role authenticated;
select (public.review_business_registration(
  current_setting('test.rejected_request_id')::uuid,'reject','No se acredita la empresa en esta prueba',
  '74000000-0000-0000-0000-000000000203'
)).status;
reset role;
do $rejected_company_created_no_organization$
begin
  if exists (
    select 1 from public.business_registration_requests
    where id = current_setting('test.rejected_request_id')::uuid
      and (status <> 'rejected' or organization_id is not null)
  ) then
    raise exception 'REJECTED_REQUEST_HAS_ORGANIZATION';
  end if;
  if exists (
    select 1 from public.organization_members
    where user_id = '71000000-0000-0000-0000-000000000010'
  ) then
    raise exception 'REJECTED_REQUEST_CREATED_MEMBERSHIP';
  end if;
end
$rejected_company_created_no_organization$;

-- Direct table writes are not an alternate route around the RPC controls.
do $business_registration_direct_writes_are_revoked$
begin
  if has_table_privilege('authenticated','public.business_registration_requests','INSERT')
     or has_table_privilege('authenticated','public.business_registration_requests','UPDATE')
     or has_table_privilege('authenticated','public.business_registration_requests','DELETE')
     or has_table_privilege('authenticated','private.platform_authorities','SELECT')
     or has_table_privilege('authenticated','private.business_registration_events','SELECT') then
    raise exception 'DIRECT_BUSINESS_REGISTRATION_OR_AUTHORITY_ACCESS_GRANTED';
  end if;
end
$business_registration_direct_writes_are_revoked$;

reset role;

-- Changing or un-verifying the bound email immediately disables platform CEO
-- authority, even while the old user id and global admin profile remain.
update auth.users
set email='ceo-address-changed@example.test'
where id='71000000-0000-0000-0000-000000000008';

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;

do $changed_ceo_email_is_rejected$
begin
  begin
    perform * from public.list_pending_business_registration_requests();
    raise exception 'CEO_EMAIL_CHANGE_DID_NOT_REVOKE_AUTHORITY';
  exception when insufficient_privilege then
    if sqlerrm <> 'PLATFORM_CEO_REQUIRED' then raise; end if;
  end;
end
$changed_ceo_email_is_rejected$;

reset role;
update auth.users
set email='brunojrsousanunes@gmail.com',email_confirmed_at=null
where id='71000000-0000-0000-0000-000000000008';

set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;

do $unverified_ceo_email_is_rejected$
begin
  begin
    perform * from public.list_pending_business_registration_requests();
    raise exception 'UNVERIFIED_CEO_EMAIL_ACCEPTED';
  exception when insufficient_privilege then
    if sqlerrm <> 'PLATFORM_CEO_REQUIRED' then raise; end if;
  end;
end
$unverified_ceo_email_is_rejected$;

reset role;

-- Restore the disposable CI CEO fixture so later integration tests start
-- from a verified bound identity. The revocation assertions above have already
-- proved that changed and unverified email states are denied.
update auth.users
set email='brunojrsousanunes@gmail.com',
    email_confirmed_at=statement_timestamp()
where id='71000000-0000-0000-0000-000000000008';

select 'PLATFORM CEO AUTHORITY AND MANUAL BUSINESS REGISTRATION: PASS' as result;
