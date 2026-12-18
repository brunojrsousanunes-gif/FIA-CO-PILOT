-- Verifies that privileged implementations are private and the public RPC
-- contract remains SECURITY INVOKER with the same argument/result metadata.
do $test$
declare
  expected text[] := array[
    'accept_operation_invitation',
    'authorize_organization_admin',
    'authorize_organization_l3',
    'authorize_organization_l3_authority',
    'authorize_platform_admin',
    'authorize_platform_team_role',
    'create_operation_draft',
    'create_solo_first_operation_draft',
    'create_synthetic_operation_draft',
    'create_synthetic_part_recovery',
    'delete_logistics_quote',
    'has_solo_first_operation_authority',
    'list_organization_authority_candidates',
    'list_pending_business_registration_requests',
    'list_platform_operations_overview',
    'list_platform_team_candidates',
    'record_inventory_movement',
    'release_inventory_reservation',
    'request_business_registration',
    'reserve_inventory_item',
    'review_business_registration',
    'revoke_organization_l3_authorization',
    'search_operation_partner_organizations',
    'select_logistics_quote',
    'transition_operation'
  ];
  public_definers integer;
  private_definers integer;
  public_wrappers integer;
  f record;
begin
  select count(*) into public_definers
  from pg_catalog.pg_proc p
  join pg_catalog.pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = any(expected)
    and p.prosecdef
    and has_function_privilege('authenticated', p.oid, 'EXECUTE');

  if public_definers <> 0 then
    raise exception 'PUBLIC_SECURITY_DEFINER_ENDPOINTS_REMAIN: %', public_definers;
  end if;

  select count(*) into private_definers
  from pg_catalog.pg_proc p
  join pg_catalog.pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'private'
    and p.proname = any(expected)
    and p.prosecdef;

  if private_definers <> cardinality(expected) then
    raise exception 'PRIVATE_IMPLEMENTATION_COUNT_MISMATCH: expected %, got %',
      cardinality(expected), private_definers;
  end if;

  select count(*) into public_wrappers
  from pg_catalog.pg_proc p
  join pg_catalog.pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = any(expected)
    and not p.prosecdef;

  if public_wrappers <> cardinality(expected) then
    raise exception 'PUBLIC_INVOKER_WRAPPER_COUNT_MISMATCH: expected %, got %',
      cardinality(expected), public_wrappers;
  end if;

  if not has_schema_privilege('authenticated', 'private', 'USAGE')
     or not has_schema_privilege('service_role', 'private', 'USAGE')
     or has_schema_privilege('anon', 'private', 'USAGE') then
    raise exception 'PRIVATE_SCHEMA_USAGE_GRANTS_INVALID';
  end if;

  for f in
    select
      pub.oid as public_oid,
      impl.oid as private_oid,
      pub.proname,
      pub.provolatile as public_volatility,
      impl.provolatile as private_volatility,
      pub.proargtypes as public_argtypes,
      impl.proargtypes as private_argtypes,
      pub.prorettype as public_return_type,
      impl.prorettype as private_return_type,
      pub.proretset as public_returns_set,
      impl.proretset as private_returns_set,
      pub.pronargdefaults as public_default_count,
      impl.pronargdefaults as private_default_count,
      pg_get_functiondef(pub.oid) as public_definition,
      pg_get_functiondef(impl.oid) as private_definition,
      has_function_privilege('service_role', pub.oid, 'EXECUTE') as public_service_execute,
      has_function_privilege('service_role', impl.oid, 'EXECUTE') as private_service_execute,
      pg_get_userbyid(pub.proowner) as public_owner,
      pg_get_userbyid(impl.proowner) as private_owner,
      impl.proconfig as private_settings
    from pg_catalog.pg_proc pub
    join pg_catalog.pg_namespace pub_ns on pub_ns.oid = pub.pronamespace
    join pg_catalog.pg_proc impl
      on impl.proname = pub.proname
     and impl.proargtypes = pub.proargtypes
    join pg_catalog.pg_namespace impl_ns
      on impl_ns.oid = impl.pronamespace
    where pub_ns.nspname = 'public'
      and impl_ns.nspname = 'private'
      and pub.proname = any(expected)
  loop
    if f.public_volatility <> f.private_volatility
       or f.public_argtypes <> f.private_argtypes
       or f.public_return_type <> f.private_return_type
       or f.public_returns_set <> f.private_returns_set
       or f.public_default_count <> f.private_default_count then
      raise exception 'PUBLIC_CONTRACT_METADATA_MISMATCH: %', f.proname;
    end if;

    if f.public_owner <> 'postgres' or f.private_owner <> 'postgres' then
      raise exception 'FUNCTION_OWNER_MISMATCH: %', f.proname;
    end if;

    if position('private.' || f.proname in lower(f.public_definition)) = 0 then
      raise exception 'PUBLIC_WRAPPER_DOES_NOT_DELEGATE_TO_PRIVATE: %', f.proname;
    end if;

    if not has_function_privilege('authenticated', f.public_oid, 'EXECUTE')
       or has_function_privilege('anon', f.public_oid, 'EXECUTE')
       or f.public_service_execute <> f.private_service_execute then
      raise exception 'PUBLIC_WRAPPER_GRANTS_INVALID: %', f.proname;
    end if;

    if not has_function_privilege('authenticated', f.private_oid, 'EXECUTE')
       or has_function_privilege('anon', f.private_oid, 'EXECUTE') then
      raise exception 'PRIVATE_IMPLEMENTATION_GRANTS_INVALID: %', f.proname;
    end if;

    if not coalesce(array_to_string(f.private_settings, ',') like '%search_path=""%', false) then
      raise exception 'PRIVATE_IMPLEMENTATION_SEARCH_PATH_NOT_EMPTY: %', f.proname;
    end if;
  end loop;

  if (select count(*) from pg_catalog.pg_proc p
      join pg_catalog.pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public'
        and p.prosecdef
        and has_function_privilege('authenticated', p.oid, 'EXECUTE')) <> 0 then
    raise exception 'UNEXPECTED_PUBLIC_SECURITY_DEFINER_WARNING_REMAINS';
  end if;
end;
$test$;

-- Exercise the public RPC wrapper as an authenticated role without a user JWT.
-- The wrapper must reach the private implementation, which must reject the call.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub', '', true);
do $auth_boundary$
begin
  begin
    perform public.transition_operation(
      null::uuid, 'delivered', 0, '00000000-0000-0000-0000-000000000001'::uuid
    );
    raise exception 'UNAUTHENTICATED_TRANSITION_WAS_ACCEPTED';
  exception
    when sqlstate '42501' then null;
  end;

  begin
    perform public.list_pending_business_registration_requests();
    raise exception 'NON_CEO_ADMIN_LIST_WAS_ACCEPTED';
  exception
    when sqlstate '42501' then null;
  end;
end;
$auth_boundary$;
rollback;
