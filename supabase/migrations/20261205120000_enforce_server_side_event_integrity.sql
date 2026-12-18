begin;

-- Incident rows always start open. Resolution fields and timestamps are
-- server-owned, regardless of values supplied by an authenticated client.
create or replace function private.guard_operation_incident_insert()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
begin
  if caller is null then
    raise exception 'AUTH_REQUIRED' using errcode = '42501';
  end if;

  new.opened_by := caller;
  new.created_at := pg_catalog.statement_timestamp();
  new.status := 'open';
  new.resolved_by := null;
  new.resolved_at := null;
  new.resolution_note := null;

  return new;
end;
$function$;

drop trigger if exists guard_operation_incident_insert
  on public.operation_incidents;
create trigger guard_operation_incident_insert
before insert on public.operation_incidents
for each row execute function private.guard_operation_incident_insert();

-- A confirmation is an immutable event attributed to the authenticated
-- caller and timestamped by PostgreSQL, never by the browser.
create or replace function private.guard_operation_confirmation_insert()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
begin
  if caller is null then
    raise exception 'AUTH_REQUIRED' using errcode = '42501';
  end if;

  new.confirmed_by := caller;
  new.confirmed_at := pg_catalog.statement_timestamp();

  return new;
end;
$function$;

drop trigger if exists guard_operation_confirmation_insert
  on public.operation_confirmations;
create trigger guard_operation_confirmation_insert
before insert on public.operation_confirmations
for each row execute function private.guard_operation_confirmation_insert();

-- Confirmations are append-only. No client-side edit or deletion is needed
-- for a recorded confirmation; corrections must be represented by new events.
revoke update, delete on public.operation_confirmations
  from public, anon, authenticated;

revoke all on function private.guard_operation_incident_insert()
  from public, anon, authenticated;
revoke all on function private.guard_operation_confirmation_insert()
  from public, anon, authenticated;

commit;
