\set ON_ERROR_STOP on

begin;

do $pilot_scope_guard$
declare
  expected_ids uuid[] := array[
    'e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid,
    'd53194d1-cf4b-4942-b57e-3a835df350a8'::uuid,
    '8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6'::uuid
  ];
  verified_count integer;
begin
  if current_user <> 'postgres' then
    raise exception 'DATABASE_OPERATOR_REQUIRED';
  end if;

  select count(*) into verified_count
  from public.organizations
  where id = any(expected_ids)
    and is_synthetic = true
    and status = 'active';

  if verified_count <> 3 then
    raise exception 'TEST_SYNTHETIC_ORGANIZATION_ALLOWLIST_MISMATCH';
  end if;

  if exists (
    select 1
    from private.pilot_access_scopes
    where organization_id <> all(expected_ids)
  ) then
    raise exception 'UNEXPECTED_PILOT_SCOPE_FOUND';
  end if;
end;
$pilot_scope_guard$;

insert into private.pilot_access_scopes (organization_id, is_enabled)
select id, true
from public.organizations
where id in (
  'e16f04b6-333c-47c7-971f-188d1a3867ee'::uuid,
  'd53194d1-cf4b-4942-b57e-3a835df350a8'::uuid,
  '8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6'::uuid
)
  and is_synthetic = true
  and status = 'active'
on conflict (organization_id) do update
set is_enabled = true,
    updated_at = statement_timestamp();

commit;
