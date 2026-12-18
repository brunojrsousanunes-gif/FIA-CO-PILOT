begin;

-- Keep the elevated implementations outside the exposed public API schema.
-- Public RPC names and argument/result contracts remain stable through
-- SECURITY INVOKER wrappers. The private implementations retain their
-- existing auth.uid()/authorization checks and SECURITY DEFINER behavior.
set local search_path = public, pg_catalog;

grant usage on schema private to authenticated, service_role;

do $migration$
declare
  expected_names text[] := array[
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
  candidate_count integer;
  moved_count integer := 0;
  function_oids oid[];
  function_oid oid;
  f record;
  function_identity text;
  private_identity text;
  public_identity text;
  call_arguments text;
  sql_body text;
  volatility_clause text;
  strict_clause text;
begin
  if current_user <> 'postgres' then
    raise exception 'POSTGRES_MIGRATION_ROLE_REQUIRED' using errcode = '42501';
  end if;

  select count(*) into candidate_count
  from pg_catalog.pg_proc p
  join pg_catalog.pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = any(expected_names)
    and p.prosecdef
    and has_function_privilege('authenticated', p.oid, 'EXECUTE');

  if candidate_count <> cardinality(expected_names) then
    raise exception 'SECURITY_DEFINER_MIGRATION_INVENTORY_MISMATCH: expected %, found %',
      cardinality(expected_names), candidate_count;
  end if;

  if exists (
    select 1
    from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'private'
      and p.proname = any(expected_names)
  ) then
    raise exception 'PRIVATE_FUNCTION_NAME_COLLISION';
  end if;

  select array_agg(p.oid order by p.proname) into function_oids
  from pg_catalog.pg_proc p
  join pg_catalog.pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = any(expected_names)
    and p.prosecdef
    and has_function_privilege('authenticated', p.oid, 'EXECUTE');

  foreach function_oid in array function_oids
  loop
    select
      p.oid,
      p.proname,
      pg_catalog.pg_get_function_arguments(p.oid) as arguments,
      pg_catalog.pg_get_function_result(p.oid) as result_type,
      p.proargtypes,
      p.provolatile,
      p.proisstrict,
      p.proretset,
      has_function_privilege('service_role', p.oid, 'EXECUTE') as service_role_execute,
      pg_catalog.obj_description(p.oid, 'pg_proc') as function_comment
    into f
    from pg_catalog.pg_proc p
    where p.oid = function_oid;
    function_identity := format(
      'public.%I(%s)',
      f.proname,
      pg_catalog.pg_get_function_identity_arguments(f.oid)
    );
    private_identity := format(
      'private.%I(%s)',
      f.proname,
      pg_catalog.pg_get_function_identity_arguments(f.oid)
    );
    public_identity := function_identity;

    select string_agg(format('$%s', a.ordinality), ', ' order by a.ordinality)
      into call_arguments
    from unnest(f.proargtypes::oid[]) with ordinality as a(type_oid, ordinality);

    call_arguments := coalesce(call_arguments, '');

    if f.proretset then
      sql_body := format('SELECT * FROM private.%I(%s)', f.proname, call_arguments);
    else
      sql_body := format('SELECT private.%I(%s)', f.proname, call_arguments);
    end if;

    volatility_clause := case f.provolatile
      when 'i' then 'IMMUTABLE'
      when 's' then 'STABLE'
      else 'VOLATILE'
    end;
    strict_clause := case when f.proisstrict then ' STRICT' else '' end;

    execute format('ALTER FUNCTION %s SET SCHEMA private', function_identity);

    -- Remove inherited public/anonymous access from the elevated implementation.
    -- authenticated and service_role are retained for the invoker wrapper call.
    execute format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', private_identity);

    execute format(
      'CREATE FUNCTION public.%I(%s) RETURNS %s LANGUAGE sql %s%s SECURITY INVOKER SET search_path = '''' AS %L',
      f.proname,
      f.arguments,
      f.result_type,
      volatility_clause,
      strict_clause,
      sql_body
    );

    -- Keep the existing public RPC contract, but never grant it to anon/PUBLIC.
    execute format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, service_role', public_identity);
    execute format('GRANT EXECUTE ON FUNCTION %s TO authenticated', public_identity);
    if f.service_role_execute then
      execute format('GRANT EXECUTE ON FUNCTION %s TO service_role', public_identity);
    end if;

    if f.function_comment is not null then
      execute format('COMMENT ON FUNCTION %s IS %L', public_identity, f.function_comment);
    end if;

    moved_count := moved_count + 1;
  end loop;

  if moved_count <> cardinality(expected_names) then
    raise exception 'SECURITY_DEFINER_MIGRATION_INCOMPLETE: expected %, moved %',
      cardinality(expected_names), moved_count;
  end if;

  if exists (
    select 1
    from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prosecdef
      and has_function_privilege('authenticated', p.oid, 'EXECUTE')
  ) then
    raise exception 'PUBLIC_AUTHENTICATED_SECURITY_DEFINER_FUNCTIONS_REMAIN';
  end if;
end;
$migration$;

notify pgrst, 'reload schema';

commit;
