\set ON_ERROR_STOP on

begin;

do $fixture_guard$
begin
  if current_user <> 'postgres' then
    raise exception 'DATABASE_OPERATOR_REQUIRED';
  end if;
  if not exists (
    select 1 from auth.users
    where id = '71000000-0000-0000-0000-000000000016'::uuid
      and email_confirmed_at is not null
  ) then
    raise exception 'VERIFIED_ORDINARY_CI_AUTH_FIXTURE_REQUIRED';
  end if;
  if (select count(*) from private.pilot_access_scopes where is_enabled) <> 3 then
    raise exception 'ALL_THREE_TEST_SCOPES_MUST_BE_ENABLED';
  end if;
end;
$fixture_guard$;
 
-- Both direct RLS insertion and the SECURITY DEFINER RPC must reject a disabled scope.
update private.pilot_access_scopes
set is_enabled = false
where organization_id = '8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6'::uuid;

set local role authenticated;
select set_config('request.jwt.claim.sub', '71000000-0000-0000-0000-000000000016', true);

do $out_of_scope_insert$
begin
  begin
    insert into public.pilot_access_requests (id, user_id, organization_id, requested_member_role)
    values (
      '99000000-0000-0000-0000-000000000090'::uuid,
      '71000000-0000-0000-0000-000000000016'::uuid,
      '8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6'::uuid,
      'member'
    );
    raise exception 'RLS_ACCEPTED_DISABLED_PILOT_SCOPE';
  exception
    when insufficient_privilege then null;
  end;

  begin
    perform public.request_pilot_access('PILOT-NARINO', 'CI Ordinary User');
    raise exception 'RPC_ACCEPTED_DISABLED_PILOT_SCOPE';
  exception
    when insufficient_privilege then null;
  end;
end;
$out_of_scope_insert$;

reset role;
update private.pilot_access_scopes
set is_enabled = true
where organization_id = '8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6'::uuid;



insert into public.pilot_access_requests (id, user_id, organization_id, requested_member_role)
values (
  '99000000-0000-0000-0000-000000000001'::uuid,
  '71000000-0000-0000-0000-000000000016'::uuid,
  'e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid,
  'member'
);

select private.approve_pilot_access_request(
  '99000000-0000-0000-0000-000000000001'::uuid,
  statement_timestamp() + interval '7 days',
  '99000000-0000-0000-0000-000000000101'::uuid
);

-- Approval is idempotent for the same request key and expiry.
select private.approve_pilot_access_request(
  '99000000-0000-0000-0000-000000000001'::uuid,
  (select expires_at from private.pilot_access_grants
   where request_id = '99000000-0000-0000-0000-000000000001'::uuid),
  '99000000-0000-0000-0000-000000000101'::uuid
);

do $approval_assertions$
begin
  if (select count(*) from private.pilot_access_grants
      where request_id = '99000000-0000-0000-0000-000000000001'::uuid) <> 1 then
    raise exception 'APPROVAL_RETRY_MUST_RETURN_SAME_GRANT';
  end if;
  if not exists (
    select 1 from public.organization_members
    where organization_id = 'e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid
      and user_id = '71000000-0000-0000-0000-000000000016'::uuid
      and member_role = 'member'
      and status = 'active'
  ) then
    raise exception 'GRANT_MUST_CREATE_ORDINARY_MEMBER_MEMBERSHIP';
  end if;
  if not exists (
    select 1 from public.pilot_access_requests
    where id = '99000000-0000-0000-0000-000000000001'::uuid
      and status = 'approved'
      and reviewed_by is null
      and approval_source = 'database_operator'
  ) then
    raise exception 'DATABASE_OPERATOR_APPROVAL_MUST_BE_AUDITABLE';
  end if;
end;
$approval_assertions$;

set local role authenticated;
select set_config('request.jwt.claim.sub', '71000000-0000-0000-0000-000000000016', true);

do $active_access_assertions$
begin
  if not private.has_active_pilot_access('e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid) then
    raise exception 'ACTIVE_GRANT_MUST_AUTHORIZE_SCOPED_ORGANIZATION';
  end if;
  if private.has_active_pilot_access('d53194d1-cf4b-4942-b57e-3a835df350a8'::uuid) then
    raise exception 'GRANT_MUST_NOT_CROSS_ORGANIZATION_BOUNDARY';
  end if;
  if not private.is_org_member('e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid) then
    raise exception 'ACTIVE_GRANT_MUST_SATISFY_ORG_MEMBERSHIP';
  end if;
end;
$active_access_assertions$;

select public.create_synthetic_operation_draft(
  'CI temporary access integration',
  'standard',
  'e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid,
  'e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid,
  'd53194d1-cf4b-4942-b57e-3a835df350a8'::uuid,
  '8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6'::uuid,
  '99000000-0000-0000-0000-000000000201'::uuid
);

select public.accept_operation_invitation(
  (select id from public.operations where title = 'CI temporary access integration'),
  'seller',
  '99000000-0000-0000-0000-000000000202'::uuid
);

insert into public.operation_evidence (
  operation_id, evidence_type, storage_path, sha256_hex, uploaded_by
)
values (
  (select id from public.operations where title = 'CI temporary access integration'),
  'pre_dispatch_photo',
  'ci/pilot-evidence/pre-dispatch.jpg',
  repeat('a', 64),
  '71000000-0000-0000-0000-000000000016'::uuid
);

do $wrong_evidence_role$
begin
  begin
    insert into public.operation_evidence (
      operation_id, evidence_type, storage_path, sha256_hex, uploaded_by
    )
    values (
      (select id from public.operations where title = 'CI temporary access integration'),
      'pickup_photo',
      'ci/pilot-evidence/wrong-role.jpg',
      repeat('b', 64),
      '71000000-0000-0000-0000-000000000016'::uuid
    );
    raise exception 'EVIDENCE_ROLE_CHECK_DID_NOT_REJECT_WRONG_PARTICIPANT';
  exception
    when insufficient_privilege then
      null;
  end;
end;
$wrong_evidence_role$;

reset role;

select private.revoke_pilot_access(
  (select id from private.pilot_access_grants
   where request_id = '99000000-0000-0000-0000-000000000001'::uuid),
  'CI revocation assertion',
  '99000000-0000-0000-0000-000000000301'::uuid
);

set local role authenticated;
select set_config('request.jwt.claim.sub', '71000000-0000-0000-0000-000000000016', true);

do $revocation_assertions$
begin
  if private.has_active_pilot_access('e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid) then
    raise exception 'REVOKED_GRANT_MUST_NOT_AUTHORIZE_ACCESS';
  end if;
  if private.is_org_member('e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid) then
    raise exception 'REVOKED_GRANT_MUST_REVOKE_ORG_MEMBERSHIP';
  end if;
  if private.can_access_operation(
    (select id from public.operations where title = 'CI temporary access integration')
  ) then
    raise exception 'REVOKED_GRANT_MUST_REVOKE_OPERATION_ACCESS';
  end if;
end;
$revocation_assertions$;


reset role;

-- A fresh request and approval reactivates the existing revoked member row.
insert into public.pilot_access_requests (id, user_id, organization_id, requested_member_role)
values (
  '99000000-0000-0000-0000-000000000003'::uuid,
  '71000000-0000-0000-0000-000000000016'::uuid,
  'e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid,
  'member'
);

select private.approve_pilot_access_request(
  '99000000-0000-0000-0000-000000000003'::uuid,
  statement_timestamp() + interval '7 days',
  '99000000-0000-0000-0000-000000000103'::uuid
);

do $revocation_readmission_assertions$
begin
  if (select count(*) from public.organization_members
      where organization_id = 'e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid
        and user_id = '71000000-0000-0000-0000-000000000016'::uuid
        and member_role = 'member') <> 1
     or not exists (
       select 1 from public.organization_members
       where organization_id = 'e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid
         and user_id = '71000000-0000-0000-0000-000000000016'::uuid
         and member_role = 'member' and status = 'active'
     ) then
    raise exception 'REVOCATION_READMISSION_MUST_REACTIVATE_SINGLE_MEMBER_ROW';
  end if;
  if (select count(*) from private.pilot_access_grants
      where user_id = '71000000-0000-0000-0000-000000000016'::uuid
        and organization_id = 'e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid) <> 2 then
    raise exception 'READMISSION_MUST_PRESERVE_OLD_GRANT_AND_CREATE_NEW_GRANT';
  end if;
  if not exists (
    select 1 from private.pilot_access_grants
    where request_id = '99000000-0000-0000-0000-000000000001'::uuid
      and revoked_at is not null
  ) or not exists (
    select 1 from private.pilot_access_events
    where request_id = '99000000-0000-0000-0000-000000000001'::uuid
      and event_type = 'revoked'
  ) or not exists (
    select 1 from private.pilot_access_events
    where request_id = '99000000-0000-0000-0000-000000000003'::uuid
      and event_type = 'granted'
  ) then
    raise exception 'READMISSION_MUST_KEEP_GRANT_AND_EVENT_HISTORY';
  end if;
end;
$revocation_readmission_assertions$;

insert into public.pilot_access_requests (id, user_id, organization_id, requested_member_role)
values (
  '99000000-0000-0000-0000-000000000002'::uuid,
  '71000000-0000-0000-0000-000000000016'::uuid,
  'd53194d1-cf4b-4942-b57e-3a835df350a8'::uuid,
  'member'
);

select private.approve_pilot_access_request(
  '99000000-0000-0000-0000-000000000002'::uuid,
  statement_timestamp() + interval '2 seconds',
  '99000000-0000-0000-0000-000000000102'::uuid
);

select pg_sleep(3);
 
-- Expiry must deny access immediately, before the audit recorder runs.
set local role authenticated;
select set_config('request.jwt.claim.sub', '71000000-0000-0000-0000-000000000016', true);

do $expiry_access_gate$
begin
  if private.has_active_pilot_access('d53194d1-cf4b-4942-b57e-3a835df350a8'::uuid) then
    raise exception 'EXPIRED_TIMESTAMP_MUST_DENY_PILOT_ACCESS_BEFORE_RECORDER';
  end if;
  if private.is_org_member('d53194d1-cf4b-4942-b57e-3a835df350a8'::uuid) then
    raise exception 'EXPIRED_TIMESTAMP_MUST_DENY_ORG_MEMBERSHIP_BEFORE_RECORDER';
  end if;
end;
$expiry_access_gate$;

reset role;



do $expiry_assertions$
declare
  expired_count integer;
begin
  expired_count := private.record_expired_pilot_access();
  if expired_count <> 1 then
    raise exception 'EXPECTED_ONE_EXPIRED_PILOT_GRANT_GOT_%', expired_count;
  end if;
  if not exists (
    select 1 from private.pilot_access_grants
    where request_id = '99000000-0000-0000-0000-000000000002'::uuid
      and expired_at is not null
  ) then
    raise exception 'EXPIRED_GRANT_EVENT_MUST_BE_RECORDED';
  end if;
  if not exists (
    select 1 from public.organization_members
    where organization_id = 'd53194d1-cf4b-4942-b57e-3a835df350a8'::uuid
      and user_id = '71000000-0000-0000-0000-000000000016'::uuid
      and status = 'revoked'
  ) then
    raise exception 'EXPIRED_GRANT_MUST_REVOKE_ORG_MEMBERSHIP';
  end if;
end;
$expiry_assertions$;
 
-- A new approval after expiry must reactivate the same membership row too.
insert into public.pilot_access_requests (id, user_id, organization_id, requested_member_role)
values (
  '99000000-0000-0000-0000-000000000004'::uuid,
  '71000000-0000-0000-0000-000000000016'::uuid,
  'd53194d1-cf4b-4942-b57e-3a835df350a8'::uuid,
  'member'
);

select private.approve_pilot_access_request(
  '99000000-0000-0000-0000-000000000004'::uuid,
  statement_timestamp() + interval '7 days',
  '99000000-0000-0000-0000-000000000104'::uuid
);

do $expiry_readmission_assertions$
begin
  if (select count(*) from public.organization_members
      where organization_id = 'd53194d1-cf4b-4942-b57e-3a835df350a8'::uuid
        and user_id = '71000000-0000-0000-0000-000000000016'::uuid
        and member_role = 'member') <> 1
     or not exists (
       select 1 from public.organization_members
       where organization_id = 'd53194d1-cf4b-4942-b57e-3a835df350a8'::uuid
         and user_id = '71000000-0000-0000-0000-000000000016'::uuid
         and member_role = 'member' and status = 'active'
     ) then
    raise exception 'EXPIRY_READMISSION_MUST_REACTIVATE_SINGLE_MEMBER_ROW';
  end if;
  if not exists (
    select 1 from private.pilot_access_grants
    where request_id = '99000000-0000-0000-0000-000000000002'::uuid
      and expired_at is not null
  ) or not exists (
    select 1 from private.pilot_access_events
    where request_id = '99000000-0000-0000-0000-000000000002'::uuid
      and event_type = 'expired'
  ) or not exists (
    select 1 from private.pilot_access_events
    where request_id = '99000000-0000-0000-0000-000000000004'::uuid
      and event_type = 'granted'
  ) then
    raise exception 'EXPIRY_READMISSION_MUST_KEEP_GRANT_AND_EVENT_HISTORY';
  end if;
end;
$expiry_readmission_assertions$;




-- Readmission also finalizes an expired grant when the expiry recorder has not run.
insert into public.pilot_access_requests (id, user_id, organization_id, requested_member_role)
values (
  '99000000-0000-0000-0000-000000000005'::uuid,
  '71000000-0000-0000-0000-000000000016'::uuid,
  '8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6'::uuid,
  'member'
);

select private.approve_pilot_access_request(
  '99000000-0000-0000-0000-000000000005'::uuid,
  statement_timestamp() + interval '2 seconds',
  '99000000-0000-0000-0000-000000000105'::uuid
);

select pg_sleep(3);

insert into public.pilot_access_requests (id, user_id, organization_id, requested_member_role)
values (
  '99000000-0000-0000-0000-000000000006'::uuid,
  '71000000-0000-0000-0000-000000000016'::uuid,
  '8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6'::uuid,
  'member'
);

select private.approve_pilot_access_request(
  '99000000-0000-0000-0000-000000000006'::uuid,
  statement_timestamp() + interval '7 days',
  '99000000-0000-0000-0000-000000000106'::uuid
);

do $lazy_expiry_readmission_assertions$
begin
  if not exists (
    select 1 from private.pilot_access_grants
    where request_id = '99000000-0000-0000-0000-000000000005'::uuid
      and expired_at is not null
  ) or not exists (
    select 1 from private.pilot_access_events
    where request_id = '99000000-0000-0000-0000-000000000005'::uuid
      and event_type = 'expired'
      and event_data->>'finalized_during_readmission' = 'true'
  ) then
    raise exception 'READMISSION_MUST_FINALIZE_UNRECORDED_EXPIRY';
  end if;
  if (select count(*) from public.organization_members
      where organization_id = '8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6'::uuid
        and user_id = '71000000-0000-0000-0000-000000000016'::uuid
        and member_role = 'member') <> 1
     or not exists (
       select 1 from public.organization_members
       where organization_id = '8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6'::uuid
         and user_id = '71000000-0000-0000-0000-000000000016'::uuid
         and member_role = 'member' and status = 'active'
     ) then
    raise exception 'LAZY_EXPIRY_READMISSION_MUST_REUSE_MEMBER_ROW';
  end if;
end;
$lazy_expiry_readmission_assertions$;

rollback;

select 'pilot temporary access postgres integration: ok' as result;
