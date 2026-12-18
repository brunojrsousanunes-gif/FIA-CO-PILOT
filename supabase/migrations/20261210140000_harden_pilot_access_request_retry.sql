begin;

-- Keep the exposed RPC as SECURITY INVOKER. The private helper performs only
-- the caller-scoped upsert that cannot be granted as a direct table UPDATE.
create or replace function private.request_pilot_access(
  target_demo_code text,
  target_display_name text
)
returns public.pilot_access_requests
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  target_org uuid;
  result public.pilot_access_requests;
begin
  if caller is null then
    raise exception 'AUTH_REQUIRED' using errcode='42501';
  end if;
  if target_demo_code is null or target_display_name is null
     or pg_catalog.char_length(pg_catalog.btrim(target_display_name)) not between 2 and 120 then
    raise exception 'INVALID_DISPLAY_NAME_OR_ORGANIZATION' using errcode='22023';
  end if;

  select o.id into target_org
  from public.organizations o
  where o.demo_code=target_demo_code
    and o.is_synthetic=true
    and o.status='active';

  if target_org is null then
    raise exception 'PILOT_ORGANIZATION_NOT_AVAILABLE' using errcode='22023';
  end if;

  insert into public.profiles(user_id,display_name,platform_role)
  values(caller,pg_catalog.btrim(target_display_name),'member')
  on conflict(user_id) do update
    set display_name=excluded.display_name,updated_at=pg_catalog.now()
    where profiles.user_id=caller;

  insert into public.pilot_access_requests(user_id,organization_id)
  values(caller,target_org)
  on conflict(user_id) where status='pending'
  do update set organization_id=excluded.organization_id,updated_at=pg_catalog.now()
  returning * into result;

  if result.id is null then
    raise exception 'PILOT_ACCESS_REQUEST_NOT_SAVED' using errcode='23514';
  end if;
  return result;
end;
$function$;

revoke all on function private.request_pilot_access(text,text) from public,anon,authenticated;
grant usage on schema private to authenticated;
grant execute on function private.request_pilot_access(text,text) to authenticated;

-- Public Data API entry point remains invoker-scoped and exposes no extra
-- table privileges; the private helper always derives the caller from auth.uid().
create or replace function public.request_pilot_access(
  target_demo_code text,
  target_display_name text
)
returns public.pilot_access_requests
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  result public.pilot_access_requests;
begin
  result := private.request_pilot_access(target_demo_code,target_display_name);
  return result;
end;
$function$;

revoke all on function public.request_pilot_access(text,text) from public,anon;
grant execute on function public.request_pilot_access(text,text) to authenticated;

commit;
