begin;

-- Bind each administrator role change to an audit event created by the
-- dedicated CEO authorization RPC in the same database transaction.
alter table private.platform_admin_authorization_events
  add column if not exists transaction_id bigint;
update private.platform_admin_authorization_events
set transaction_id=txid_current()
where transaction_id is null;
alter table private.platform_admin_authorization_events
  alter column transaction_id set default txid_current(),
  alter column transaction_id set not null;

alter table private.organization_admin_authorization_events
  add column if not exists transaction_id bigint;
update private.organization_admin_authorization_events
set transaction_id=txid_current()
where transaction_id is null;
alter table private.organization_admin_authorization_events
  alter column transaction_id set default txid_current(),
  alter column transaction_id set not null;

create index if not exists platform_admin_events_transaction_guard_idx
  on private.platform_admin_authorization_events
  (target_user_id,actor_id,action,transaction_id,previous_role,new_role);

create index if not exists organization_admin_events_transaction_guard_idx
  on private.organization_admin_authorization_events
  (organization_id,target_user_id,actor_id,action,transaction_id,previous_role,new_role);

create or replace function private.guard_platform_admin_role_assignment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  required_action text;
begin
  if tg_op = 'INSERT' then
    if new.platform_role = 'admin' and not exists (
      select 1
      from private.platform_authorities a
      join auth.users u on u.id = a.user_id
      where a.authority_key = 'platform_ceo'
        and a.user_id = new.user_id
        and a.status = 'active'
        and lower(u.email) = a.email_at_binding
        and u.email_confirmed_at is not null
    ) then
      raise exception 'CEO_AUTHORIZATION_REQUIRED_FOR_ADMIN'
        using errcode = '42501';
    end if;
    return new;
  end if;

  if new.platform_role is not distinct from old.platform_role then
    return new;
  end if;

  if new.platform_role = 'admin' then
    required_action := 'granted';
  elsif old.platform_role = 'admin' then
    required_action := 'revoked';
  else
    return new;
  end if;

  if caller is null or not exists (
    select 1
    from private.platform_admin_authorization_events e
    where e.target_user_id = new.user_id
      and e.actor_id = caller
      and e.action = required_action
      and e.previous_role = old.platform_role
      and e.new_role = new.platform_role
      and e.transaction_id = txid_current()
  ) then
    raise exception 'CEO_AUTHORIZATION_REQUIRED_FOR_ADMIN'
      using errcode = '42501';
  end if;

  return new;
end;
$function$;

revoke all on function private.guard_platform_admin_role_assignment()
  from public,anon,authenticated;

create trigger profiles_admin_role_requires_ceo_authorization
before insert or update of platform_role on public.profiles
for each row execute function private.guard_platform_admin_role_assignment();

create or replace function private.guard_organization_admin_role_assignment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  required_action text;
begin
  if tg_op = 'INSERT' then
    if new.member_role = 'admin' then
      raise exception 'CEO_AUTHORIZATION_REQUIRED_FOR_ADMIN'
        using errcode = '42501';
    end if;
    return new;
  end if;

  if new.member_role is not distinct from old.member_role then
    return new;
  end if;

  if new.member_role = 'admin' then
    required_action := 'granted';
  elsif old.member_role = 'admin' then
    required_action := 'revoked';
  else
    return new;
  end if;

  if caller is null or not exists (
    select 1
    from private.organization_admin_authorization_events e
    where e.organization_id = new.organization_id
      and e.target_user_id = new.user_id
      and e.actor_id = caller
      and e.action = required_action
      and e.previous_role = old.member_role
      and e.new_role = new.member_role
      and e.transaction_id = txid_current()
  ) then
    raise exception 'CEO_AUTHORIZATION_REQUIRED_FOR_ADMIN'
      using errcode = '42501';
  end if;

  return new;
end;
$function$;

revoke all on function private.guard_organization_admin_role_assignment()
  from public,anon,authenticated;

create trigger organization_members_admin_role_requires_ceo_authorization
before insert or update of member_role on public.organization_members
for each row execute function private.guard_organization_admin_role_assignment();

commit;
