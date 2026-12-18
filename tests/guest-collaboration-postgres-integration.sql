\set ON_ERROR_STOP on
insert into private.organization_l3_authority_verifications
 (organization_id,user_id,authority_type,verification_status,evidence_ref,verified_by,verified_at,valid_until)
values
 ('72000000-0000-0000-0000-000000000002','71000000-0000-0000-0000-000000000002',
  'zone_manager','verified','ci://guest-collaboration-authority',
  '71000000-0000-0000-0000-000000000005',statement_timestamp(),statement_timestamp()+interval '90 days');
insert into public.operations
 (id,reference,title,status,operation_type,created_by,owner_organization_id)
values
 ('73000000-0000-0000-0000-000000000020','FIA-GUEST-CI-001',
  'Operación de colaboración invitada CI','draft','standard',
  '71000000-0000-0000-0000-000000000002',
  '72000000-0000-0000-0000-000000000002');
insert into public.operation_participants
 (operation_id,organization_id,participant_role,status,invited_by,accepted_by,accepted_at)
values
 ('73000000-0000-0000-0000-000000000020',
  '72000000-0000-0000-0000-000000000002','buyer','accepted',
  '71000000-0000-0000-0000-000000000002',
  '71000000-0000-0000-0000-000000000002',statement_timestamp());
insert into public.operation_guest_invitations
 (id,operation_id,participant_role,invited_by,token_hash,pin_hash,status,expires_at,consumed_at)
values
 ('75000000-0000-0000-0000-000000000001','73000000-0000-0000-0000-000000000020',
  'carrier','71000000-0000-0000-0000-000000000002',repeat('a',64),repeat('b',64),
  'consumed',statement_timestamp()+interval '1 day',statement_timestamp()),
 ('75000000-0000-0000-0000-000000000002','73000000-0000-0000-0000-000000000020',
  'carrier','71000000-0000-0000-0000-000000000002',repeat('d',64),repeat('e',64),
  'consumed',statement_timestamp()+interval '1 day',statement_timestamp());
insert into public.operation_guest_sessions
 (id,invitation_id,operation_id,participant_role,session_token_hash,expires_at)
values
 ('76000000-0000-0000-0000-000000000001','75000000-0000-0000-0000-000000000001',
  '73000000-0000-0000-0000-000000000020','carrier',repeat('c',64),statement_timestamp()+interval '15 minutes'),
 ('76000000-0000-0000-0000-000000000002','75000000-0000-0000-0000-000000000002',
  '73000000-0000-0000-0000-000000000020','carrier',repeat('f',64),statement_timestamp()+interval '15 minutes');

set role service_role;
do $guest_session_reads_and_events_are_serialized$
declare view_result jsonb; first_event jsonb; retry_event jsonb; reservation jsonb;
begin
  view_result := public.read_operation_guest_view(repeat('c',64));
  if view_result->>'ok' <> 'true'
     or view_result->>'assigned_role' <> 'carrier'
     or view_result#>>'{operation,reference}' <> 'FIA-GUEST-CI-001' then
    raise exception 'GUEST_VIEW_RPC_RETURNED_INVALID_CONTEXT';
  end if;
  first_event := public.record_operation_guest_event(
    repeat('c',64),'74000000-0000-0000-0000-000000000201',
    'pickup.confirmed','{"note":"Recogida verificada"}'::jsonb);
  retry_event := public.record_operation_guest_event(
    repeat('c',64),'74000000-0000-0000-0000-000000000201',
    'pickup.confirmed','{"note":"Recogida verificada"}'::jsonb);
  if first_event->>'replayed' <> 'false' or retry_event->>'replayed' <> 'true' then
    raise exception 'GUEST_EVENT_IDEMPOTENCY_NOT_ENFORCED';
  end if;
  if (select count(*) from public.operation_guest_events
      where session_id='76000000-0000-0000-0000-000000000001'
        and request_key='74000000-0000-0000-0000-000000000201') <> 1 then
    raise exception 'GUEST_EVENT_RETRY_CREATED_DUPLICATE';
  end if;
  reservation := public.reserve_operation_guest_evidence_upload(
    repeat('c',64),'77000000-0000-0000-0000-000000000001',
    'application/pdf',123,repeat('1',64));
  if reservation->>'ok' <> 'true'
     or reservation->>'object_path' not like
       '73000000-0000-0000-0000-000000000020/75000000-0000-0000-0000-000000000001/76000000-0000-0000-0000-000000000001/%' then
    raise exception 'GUEST_EVIDENCE_RESERVATION_PATH_INVALID';
  end if;
  if not public.complete_operation_guest_evidence_upload(
    repeat('c',64),'77000000-0000-0000-0000-000000000001') then
    raise exception 'GUEST_EVIDENCE_UPLOAD_COMPLETION_FAILED';
  end if;
  if not exists (select 1 from public.operation_guest_evidence
    where id='77000000-0000-0000-0000-000000000001' and upload_status='complete') then
    raise exception 'GUEST_EVIDENCE_NOT_MARKED_COMPLETE';
  end if;
  reservation := public.reserve_operation_guest_evidence_upload(
    repeat('c',64),'77000000-0000-0000-0000-000000000002',
    'application/pdf',123,repeat('2',64));
  if not public.release_operation_guest_evidence_upload(
    repeat('c',64),'77000000-0000-0000-0000-000000000002') then
    raise exception 'GUEST_EVIDENCE_RESERVATION_RELEASE_FAILED';
  end if;
  if exists (select 1 from public.operation_guest_evidence
    where id='77000000-0000-0000-0000-000000000002') then
    raise exception 'GUEST_EVIDENCE_RELEASE_LEFT_METADATA';
  end if;

  reservation := public.reserve_operation_guest_evidence_upload(
    repeat('c',64),'77000000-0000-0000-0000-000000000003',
    'application/pdf',123,repeat('3',64));

  if has_table_privilege('service_role','public.operation_guest_events','INSERT')
     or has_table_privilege('service_role','public.operation_guest_evidence','INSERT')
     or has_table_privilege('service_role','public.operation_guest_evidence','UPDATE')
     or has_table_privilege('service_role','public.operation_guest_sessions','INSERT')
     or has_table_privilege('service_role','public.operation_guest_sessions','UPDATE') then
    raise exception 'SERVICE_ROLE_CAN_BYPASS_GUEST_WRITE_RPC';
  end if;
  if not has_function_privilege('service_role','public.record_operation_guest_event(text,uuid,text,jsonb)','EXECUTE')
     or not has_function_privilege('service_role','public.reserve_operation_guest_evidence_upload(text,uuid,text,bigint,text)','EXECUTE')
     or not has_function_privilege('service_role','public.claim_expired_operation_guest_evidence_uploads(text,integer)','EXECUTE')
     or not has_function_privilege('service_role','public.finish_expired_operation_guest_evidence_cleanup(uuid,text)','EXECUTE') then
    raise exception 'SERVICE_ROLE_GUEST_RPC_EXECUTE_MISSING';
  end if;
end
$guest_session_reads_and_events_are_serialized$;
reset role;

-- Age the test reservation as the database owner; service_role must not gain
-- direct UPDATE rights merely to exercise the cleanup worker.
update public.operation_guest_evidence
set created_at=statement_timestamp()-interval '2 hours'
where id='77000000-0000-0000-0000-000000000003';

set role service_role;
do $guest_abandoned_upload_cleanup$
declare cleanup_count integer; cleanup_path text;
begin
  select count(*) into cleanup_count
  from public.claim_expired_operation_guest_evidence_uploads(repeat('c',64),10);
  if cleanup_count <> 1 then
    raise exception 'GUEST_ABANDONED_UPLOAD_WAS_NOT_CLAIMED';
  end if;
  select object_path into cleanup_path
  from public.operation_guest_evidence
  where id='77000000-0000-0000-0000-000000000003'
    and upload_status='cleanup_pending'
    and cleanup_claimed_at is not null;
  if cleanup_path is null then
    raise exception 'GUEST_CLEANUP_CLAIM_STATE_INVALID';
  end if;
  begin
    perform public.complete_operation_guest_evidence_upload(
      repeat('c',64),'77000000-0000-0000-0000-000000000003');
    raise exception 'CLEANUP_PENDING_UPLOAD_WAS_COMPLETED';
  exception when check_violation then
    if sqlerrm <> 'EVIDENCE_RESERVATION_INVALID' then raise; end if;
  end;
  if not public.finish_expired_operation_guest_evidence_cleanup(
    '77000000-0000-0000-0000-000000000003',cleanup_path) then
    raise exception 'GUEST_ABANDONED_UPLOAD_CLEANUP_FINALIZATION_FAILED';
  end if;
  if exists (select 1 from public.operation_guest_evidence
    where id='77000000-0000-0000-0000-000000000003') then
    raise exception 'GUEST_ABANDONED_UPLOAD_METADATA_REMAINS';
  end if;
end
$guest_abandoned_upload_cleanup$;
reset role;
select 'GUEST SESSION LOCKING, IDEMPOTENCY, EVIDENCE AND ABANDONED UPLOAD CLEANUP: PASS' as guest_result;
