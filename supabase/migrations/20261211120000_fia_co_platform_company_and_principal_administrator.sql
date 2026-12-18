begin;

-- FIA&CO's own platform identity is not a participant organization.
-- Legal form and identifying details remain NULL until independently verified.
create table if not exists private.platform_company_profile (
  profile_key text primary key check (profile_key = 'fia_co'),
  trade_name text not null check (char_length(btrim(trade_name)) between 2 and 160),
  legal_form text check (legal_form is null or legal_form in ('autonomo','sl','other')),
  legal_name text,
  tax_identifier text,
  fiscal_address text,
  registered_address text,
  public_contact_email text,
  legal_status text not null default 'unverified'
    check (legal_status in ('unverified','verified')),
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),
  check (legal_name is null or char_length(btrim(legal_name)) between 2 and 200),
  check (tax_identifier is null or char_length(btrim(tax_identifier)) between 3 and 32),
  check (fiscal_address is null or char_length(btrim(fiscal_address)) between 5 and 500),
  check (registered_address is null or char_length(btrim(registered_address)) between 5 and 500),
  check (public_contact_email is null or char_length(btrim(public_contact_email)) between 3 and 320)
);

alter table private.platform_company_profile enable row level security;
revoke all on table private.platform_company_profile from public,anon,authenticated,service_role;

insert into private.platform_company_profile(profile_key,trade_name,legal_status)
values ('fia_co','FIA&CO','unverified')
on conflict (profile_key) do nothing;

-- These are functional application roles, not statutory appointments as
-- administrators of a future SL. They are separate from platform CEO authority
-- and from memberships/roles in participating customer organizations.
create table if not exists private.platform_team_memberships (
  user_id uuid primary key references auth.users(id) on delete restrict,
  role text not null check (role in ('principal_administrator','administrator','staff')),
  status text not null default 'active' check (status in ('active','revoked')),
  appointed_by uuid not null references auth.users(id) on delete restrict,
  appointed_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),
  revoked_at timestamptz,
  check ((status='active' and revoked_at is null) or (status='revoked' and revoked_at is not null))
);

create unique index if not exists platform_team_one_active_principal_administrator
  on private.platform_team_memberships(role)
  where role='principal_administrator' and status='active';

alter table private.platform_team_memberships enable row level security;
revoke all on table private.platform_team_memberships from public,anon,authenticated,service_role;

create table if not exists private.platform_team_appointment_events (
  id uuid primary key default gen_random_uuid(),
  target_user_id uuid not null references auth.users(id) on delete restrict,
  actor_id uuid not null references auth.users(id) on delete restrict,
  target_role text not null check (target_role in ('principal_administrator','administrator','staff')),
  action text not null check (action in ('granted','revoked')),
  previous_role text check (previous_role is null or previous_role in ('principal_administrator','administrator','staff')),
  new_role text check (new_role is null or new_role in ('principal_administrator','administrator','staff')),
  reason text not null check (char_length(btrim(reason)) between 3 and 240),
  request_key uuid not null unique,
  transaction_id bigint not null default txid_current(),
  created_at timestamptz not null default clock_timestamp(),
  check (
    (action='granted' and new_role=target_role)
    or
    (action='revoked' and previous_role=target_role and new_role is null)
  )
);

create index if not exists platform_team_appointment_target_created_idx
  on private.platform_team_appointment_events(target_user_id,created_at desc,id desc);

alter table private.platform_team_appointment_events enable row level security;
revoke all on table private.platform_team_appointment_events from public,anon,authenticated,service_role;

-- Even privileged SQL paths must carry the matching CEO-created event in
-- the same transaction before inserting/changing a platform team role.
create or replace function private.guard_platform_team_role_assignment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  required_action text;
  required_previous_role text;
  required_new_role text;
begin
  if tg_op='INSERT' then
    required_action := 'granted';
    required_previous_role := null;
    required_new_role := new.role;
  elsif new.role is distinct from old.role or new.status is distinct from old.status then
    if new.status='active' then
      required_action := 'granted';
      required_previous_role := old.role;
      required_new_role := new.role;
    else
      required_action := 'revoked';
      required_previous_role := old.role;
      required_new_role := null;
    end if;
  else
    return new;
  end if;

  if new.status not in ('active','revoked')
     or (tg_op='INSERT' and new.status<>'active')
     or caller is null
     or not exists (
       select 1
       from private.platform_team_appointment_events e
       where e.target_user_id=new.user_id
         and e.actor_id=caller
         and e.action=required_action
         and e.previous_role is not distinct from required_previous_role
         and e.new_role is not distinct from required_new_role
         and e.transaction_id=txid_current()
     ) then
    raise exception 'PLATFORM_CEO_AUTHORIZATION_REQUIRED_FOR_TEAM_ROLE'
      using errcode='42501';
  end if;

  return new;
end;
$function$;

revoke all on function private.guard_platform_team_role_assignment()
  from public,anon,authenticated;

create trigger platform_team_role_requires_ceo_authorization
before insert or update of role,status on private.platform_team_memberships
for each row execute function private.guard_platform_team_role_assignment();

create or replace function public.authorize_platform_team_role(
  target_user uuid,
  target_role text,
  decision text,
  reason text,
  target_request_key uuid
) returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  target_email text;
  current_membership private.platform_team_memberships;
  previous_role text;
  next_role text;
  membership_found boolean := false;
  normalized_reason text := nullif(btrim(reason),'');
  normalized_decision text := lower(btrim(decision));
  existing_event private.platform_team_appointment_events;
  event_id uuid;
begin
  if caller is null then
    raise exception 'AUTH_REQUIRED' using errcode='42501';
  end if;
  if not private.is_platform_ceo() then
    raise exception 'PLATFORM_CEO_REQUIRED' using errcode='42501';
  end if;
  if target_user is null or target_request_key is null
     or target_role is null
     or target_role not in ('principal_administrator','administrator','staff')
     or normalized_decision is null or normalized_decision not in ('grant','revoke')
     or normalized_reason is null
     or char_length(normalized_reason) not between 3 and 240 then
    raise exception 'PLATFORM_TEAM_ROLE_INPUT_INVALID' using errcode='22023';
  end if;

  select lower(u.email) into target_email
  from auth.users u
  where u.id=target_user and u.email_confirmed_at is not null
  for update;
  if not found or target_email is null then
    raise exception 'TARGET_USER_VERIFIED_EMAIL_REQUIRED' using errcode='42501';
  end if;

  select m.* into current_membership
  from private.platform_team_memberships m
  where m.user_id=target_user
  for update;

  membership_found := found;
  if membership_found then previous_role := current_membership.role; end if;

  select e.* into existing_event
  from private.platform_team_appointment_events e
  where e.request_key=target_request_key;
  if found then
    if existing_event.target_user_id is distinct from target_user
       or existing_event.actor_id is distinct from caller
       or existing_event.target_role is distinct from target_role
       or existing_event.action is distinct from (case when normalized_decision='grant' then 'granted' else 'revoked' end)
       or existing_event.reason is distinct from normalized_reason then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode='22023';
    end if;
    return existing_event.id;
  end if;

  if normalized_decision='grant' then
    if membership_found and current_membership.status='active' then
      raise exception 'PLATFORM_TEAM_MEMBER_ALREADY_ACTIVE' using errcode='23505';
    end if;
    if target_role='principal_administrator' and exists (
      select 1 from private.platform_team_memberships m
      where m.role='principal_administrator' and m.status='active'
        and m.user_id<>target_user
    ) then
      raise exception 'PLATFORM_PRINCIPAL_ADMINISTRATOR_ALREADY_ASSIGNED' using errcode='23505';
    end if;
    next_role := target_role;
  else
    if not membership_found or current_membership.status<>'active'
       or current_membership.role<>target_role then
      raise exception 'PLATFORM_TEAM_ROLE_NOT_ACTIVE' using errcode='22023';
    end if;
    next_role := null;
  end if;

  insert into private.platform_team_appointment_events
    (target_user_id,actor_id,target_role,action,previous_role,new_role,reason,request_key)
  values
    (target_user,caller,target_role,
     case when normalized_decision='grant' then 'granted' else 'revoked' end,
     previous_role,next_role,normalized_reason,target_request_key)
  returning id into event_id;

  if normalized_decision='grant' then
    if current_membership.user_id is null then
      insert into private.platform_team_memberships
        (user_id,role,status,appointed_by,appointed_at,updated_at,revoked_at)
      values
        (target_user,target_role,'active',caller,statement_timestamp(),statement_timestamp(),null);
    else
      update private.platform_team_memberships
      set role=target_role,status='active',appointed_by=caller,
          appointed_at=statement_timestamp(),updated_at=statement_timestamp(),revoked_at=null
      where user_id=target_user;
    end if;
  else
    update private.platform_team_memberships
    set status='revoked',updated_at=statement_timestamp(),revoked_at=statement_timestamp()
    where user_id=target_user;
  end if;

  return event_id;
end;
$function$;

revoke all on function public.authorize_platform_team_role(uuid,text,text,text,uuid)
  from public,anon;
grant execute on function public.authorize_platform_team_role(uuid,text,text,text,uuid)
  to authenticated;


-- Only the platform CEO can enumerate verified accounts for an internal
-- FIA&CO appointment. This is deliberately not exposed to participant admins.
create or replace function public.list_platform_team_candidates()
returns table(
  user_id uuid,
  user_email text,
  display_name text,
  role_name text,
  membership_status text,
  appointed_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null or not private.is_platform_ceo() then
    raise exception 'PLATFORM_CEO_REQUIRED' using errcode='42501';
  end if;

  return query
  select u.id,
         lower(u.email),
         null::text,
         m.role,
         m.status,
         m.appointed_at
  from auth.users u
  left join private.platform_team_memberships m on m.user_id=u.id
  where u.email_confirmed_at is not null
  order by case when m.status='active' then 0 else 1 end,
           lower(u.email)
  limit 200;
end;
$function$;

revoke all on function public.list_platform_team_candidates() from public,anon;
grant execute on function public.list_platform_team_candidates() to authenticated;


commit;
