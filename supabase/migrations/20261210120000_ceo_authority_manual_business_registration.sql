begin;

-- Platform-level CEO authority is separate from company-level CEO membership.
-- The initial binding is seeded only when the verified, pre-existing FIA&CO
-- account is present and already has the protected global admin profile.
create table if not exists private.platform_authorities (
  authority_key text primary key check (authority_key = 'platform_ceo'),
  user_id uuid not null unique references auth.users(id) on delete restrict,
  email_at_binding text not null check (email_at_binding = lower(btrim(email_at_binding))),
  status text not null default 'active'
    check (status in ('active','suspended','revoked')),
  verified_at timestamptz not null default statement_timestamp(),
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp()
);

alter table private.platform_authorities enable row level security;
revoke all on table private.platform_authorities from public, anon, authenticated, service_role;

do $bootstrap_platform_ceo$
declare
  bootstrap_user_id uuid;
  bootstrap_email text;
begin
  select u.id, lower(u.email)
    into bootstrap_user_id, bootstrap_email
  from auth.users u
  join public.profiles p on p.user_id = u.id
  where lower(u.email) = 'brunojrsousanunes@gmail.com'
    and u.email_confirmed_at is not null
    and p.platform_role = 'admin'
  limit 1;

  -- Empty local CI databases have no real CEO account. Production already has
  -- the verified account, so the migration binds it without hardcoding its UUID.
  if bootstrap_user_id is not null then
    insert into private.platform_authorities
      (authority_key,user_id,email_at_binding,status,verified_at)
    values
      ('platform_ceo',bootstrap_user_id,bootstrap_email,'active',statement_timestamp())
    on conflict (authority_key) do nothing;

    if not exists (
      select 1 from private.platform_authorities a
      where a.authority_key = 'platform_ceo'
        and a.user_id = bootstrap_user_id
        and a.email_at_binding = bootstrap_email
        and a.status = 'active'
    ) then
      raise exception 'PLATFORM_CEO_BINDING_CONFLICT';
    end if;
  end if;
end
$bootstrap_platform_ceo$;

create or replace function private.is_platform_ceo()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from private.platform_authorities a
    join auth.users u on u.id = a.user_id
    join public.profiles p on p.user_id = u.id
    where a.authority_key = 'platform_ceo'
      and a.status = 'active'
      and a.user_id = (select auth.uid())
      and lower(u.email) = a.email_at_binding
      and u.email_confirmed_at is not null
      and p.platform_role = 'admin'
  );
$function$;

revoke all on function private.is_platform_ceo() from public, anon, authenticated;

create table if not exists public.business_registration_requests (
  id uuid primary key default gen_random_uuid(),
  request_key uuid not null unique,
  requester_id uuid not null references auth.users(id) on delete restrict,
  requester_email text not null check (char_length(requester_email) between 3 and 320),
  company_legal_name text not null check (char_length(btrim(company_legal_name)) between 2 and 200),
  trade_name text check (trade_name is null or char_length(btrim(trade_name)) between 2 and 160),
  country_code text not null check (country_code ~ '^[A-Z]{2}$'),
  tax_id_last4 text check (tax_id_last4 is null or tax_id_last4 ~ '^[A-Z0-9]{4}$'),
  contact_name text not null check (char_length(btrim(contact_name)) between 2 and 120),
  contact_phone text check (contact_phone is null or char_length(btrim(contact_phone)) between 5 and 40),
  website text check (
    website is null
    or (char_length(website) <= 2048 and website ~ '^https://[^[:space:]]+$')
  ),
  status text not null default 'pending'
    check (status in ('pending','approved','rejected')),
  organization_id uuid references public.organizations(id) on delete restrict,
  reviewed_by uuid references auth.users(id) on delete restrict,
  reviewed_at timestamptz,
  review_note text check (review_note is null or char_length(review_note) <= 500),
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),
  constraint business_registration_review_state_check check (
    (status = 'pending' and organization_id is null and reviewed_by is null and reviewed_at is null)
    or (status = 'approved' and organization_id is not null and reviewed_by is not null and reviewed_at is not null)
    or (status = 'rejected' and organization_id is null and reviewed_by is not null and reviewed_at is not null)
  )
);

create unique index if not exists business_registration_one_pending_per_requester
  on public.business_registration_requests(requester_id)
  where status = 'pending';
create index if not exists business_registration_status_created_idx
  on public.business_registration_requests(status,created_at,id);

alter table public.business_registration_requests enable row level security;
drop policy if exists business_registration_requester_select
  on public.business_registration_requests;
create policy business_registration_requester_select
  on public.business_registration_requests
  for select to authenticated
  using (requester_id = (select auth.uid()));

revoke all on table public.business_registration_requests from public, anon, authenticated;
grant select on table public.business_registration_requests to authenticated;

create table if not exists private.business_registration_events (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.business_registration_requests(id) on delete restrict,
  actor_id uuid not null references auth.users(id) on delete restrict,
  action text not null check (action in ('submitted','approved','rejected')),
  request_key uuid not null unique,
  event_data jsonb not null default '{}'::jsonb
    check (jsonb_typeof(event_data) = 'object'),
  created_at timestamptz not null default clock_timestamp()
);

alter table private.business_registration_events enable row level security;
revoke all on table private.business_registration_events from public, anon, authenticated, service_role;

create or replace function public.request_business_registration(
  target_legal_name text,
  target_trade_name text,
  target_country_code text,
  target_tax_id_last4 text,
  target_contact_name text,
  target_contact_phone text,
  target_website text,
  target_request_key uuid
)
returns public.business_registration_requests
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  caller_email text;
  result public.business_registration_requests;
  normalized_legal_name text := nullif(btrim(target_legal_name),'');
  normalized_trade_name text := nullif(btrim(target_trade_name),'');
  normalized_tax_id_last4 text := nullif(upper(btrim(target_tax_id_last4)),'');
  normalized_contact_name text := nullif(btrim(target_contact_name),'');
  normalized_phone text := nullif(btrim(target_contact_phone),'');
  normalized_website text := nullif(btrim(target_website),'');
  normalized_country text := upper(btrim(target_country_code));
begin
  if caller is null then raise exception 'AUTH_REQUIRED' using errcode = '42501'; end if;
  if target_request_key is null then raise exception 'REQUEST_KEY_REQUIRED' using errcode = '22023'; end if;

  select lower(u.email) into caller_email
  from auth.users u
  where u.id = caller and u.email_confirmed_at is not null;
  if caller_email is null then
    raise exception 'VERIFIED_EMAIL_REQUIRED' using errcode = '42501';
  end if;

  if normalized_legal_name is null or char_length(normalized_legal_name) not between 2 and 200
     or (normalized_trade_name is not null and char_length(normalized_trade_name) not between 2 and 160)
     or normalized_country is null or normalized_country !~ '^[A-Z]{2}$'
     or (normalized_tax_id_last4 is not null and normalized_tax_id_last4 !~ '^[A-Z0-9]{4}$')
     or normalized_contact_name is null or char_length(normalized_contact_name) not between 2 and 120
     or (normalized_phone is not null and char_length(normalized_phone) not between 5 and 40)
     or (normalized_website is not null and (
       char_length(normalized_website) > 2048
       or normalized_website !~ '^https://[^[:space:]]+$'
     )) then
    raise exception 'BUSINESS_REGISTRATION_INPUT_INVALID' using errcode = '22023';
  end if;

  select r.* into result
  from public.business_registration_requests r
  where r.request_key = target_request_key;

  if found then
    if result.requester_id <> caller
       or result.requester_email <> caller_email
       or result.company_legal_name <> normalized_legal_name
       or result.trade_name is distinct from normalized_trade_name
       or result.country_code <> normalized_country
       or result.tax_id_last4 is distinct from normalized_tax_id_last4
       or result.contact_name <> normalized_contact_name
       or result.contact_phone is distinct from normalized_phone
       or result.website is distinct from normalized_website then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode = '22023';
    end if;
    return result;
  end if;

  if exists (
    select 1 from public.business_registration_requests r
    where r.requester_id = caller and r.status = 'pending'
  ) then
    raise exception 'BUSINESS_REGISTRATION_ALREADY_PENDING' using errcode = '23505';
  end if;

  insert into public.profiles(user_id,display_name,platform_role)
  values (caller,normalized_contact_name,'member')
  on conflict (user_id) do nothing;

  insert into public.business_registration_requests
    (request_key,requester_id,requester_email,company_legal_name,trade_name,
     country_code,tax_id_last4,contact_name,contact_phone,website)
  values
    (target_request_key,caller,caller_email,normalized_legal_name,normalized_trade_name,
     normalized_country,normalized_tax_id_last4,normalized_contact_name,normalized_phone,normalized_website)
  returning * into result;

  insert into private.business_registration_events
    (request_id,actor_id,action,request_key,event_data)
  values
    (result.id,caller,'submitted',target_request_key,
     jsonb_build_object('country_code',normalized_country));

  return result;
exception
  when unique_violation then
    raise exception 'BUSINESS_REGISTRATION_ALREADY_PENDING' using errcode = '23505';
end;
$function$;

create or replace function public.list_pending_business_registration_requests()
returns setof public.business_registration_requests
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if not private.is_platform_ceo() then
    raise exception 'PLATFORM_CEO_REQUIRED' using errcode = '42501';
  end if;

  return query
    select r.*
    from public.business_registration_requests r
    where r.status = 'pending'
    order by r.created_at,r.id;
end;
$function$;

create or replace function public.review_business_registration(
  target_request uuid,
  decision text,
  review_note text,
  target_request_key uuid
)
returns public.business_registration_requests
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  existing_event private.business_registration_events;
  application public.business_registration_requests;
  created_organization uuid;
  normalized_note text := nullif(btrim(review_note),'');
begin
  if caller is null then raise exception 'AUTH_REQUIRED' using errcode = '42501'; end if;
  if not private.is_platform_ceo() then
    raise exception 'PLATFORM_CEO_REQUIRED' using errcode = '42501';
  end if;
  if target_request is null or target_request_key is null
     or decision is null or decision not in ('approve','reject')
     or (normalized_note is not null and char_length(normalized_note) > 500) then
    raise exception 'BUSINESS_REGISTRATION_REVIEW_INPUT_INVALID' using errcode = '22023';
  end if;

  select r.* into application
  from public.business_registration_requests r
  where r.id = target_request
  for update;

  if not found then raise exception 'BUSINESS_REGISTRATION_NOT_FOUND' using errcode = 'P0002'; end if;

  -- Locking the application before checking the idempotency event serializes
  -- simultaneous CEO retries for the same decision.
  select e.* into existing_event
  from private.business_registration_events e
  where e.request_key = target_request_key;

  if found then
    if existing_event.request_id <> target_request
       or existing_event.actor_id <> caller
       or existing_event.action <> (case when decision = 'approve' then 'approved' else 'rejected' end) then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode = '22023';
    end if;
    return application;
  end if;

  if application.status <> 'pending' then
    raise exception 'BUSINESS_REGISTRATION_NOT_PENDING' using errcode = '22023';
  end if;

  if decision = 'approve' then
    insert into public.organizations(name,status,is_synthetic)
    values (coalesce(application.trade_name,application.company_legal_name),'active',false)
    returning id into created_organization;

    insert into public.organization_verifications
      (organization_id,verification_status,verification_method,legal_name,tax_id_last4)
    values
      (created_organization,'pending','manual_ceo_intake',
       application.company_legal_name,application.tax_id_last4);

    insert into private.organization_security_profiles
      (organization_id,trust_level,verification_status)
    values
      (created_organization,'L0_DEMO','pending');

    -- Approval activates ordinary participation only. Administrative roles
    -- require a separate, explicit CEO authorization workflow.
    insert into public.organization_members
      (organization_id,user_id,member_role,status)
    values
      (created_organization,application.requester_id,'member','active');

    update public.business_registration_requests
    set status = 'approved',
        organization_id = created_organization,
        reviewed_by = caller,
        reviewed_at = statement_timestamp(),
        review_note = normalized_note,
        updated_at = statement_timestamp()
    where id = target_request
    returning * into application;
  else
    update public.business_registration_requests
    set status = 'rejected',
        reviewed_by = caller,
        reviewed_at = statement_timestamp(),
        review_note = normalized_note,
        updated_at = statement_timestamp()
    where id = target_request
    returning * into application;
  end if;

  insert into private.business_registration_events
    (request_id,actor_id,action,request_key,event_data)
  values
    (target_request,caller,
     case when decision = 'approve' then 'approved' else 'rejected' end,
     target_request_key,
     jsonb_build_object(
       'decision',decision,
       'organization_id',created_organization,
       'review_note',normalized_note
     ));

  return application;
end;
$function$;


create table if not exists private.platform_admin_authorization_events (
  id uuid primary key default gen_random_uuid(),
  target_user_id uuid not null references auth.users(id) on delete restrict,
  actor_id uuid not null references auth.users(id) on delete restrict,
  action text not null check (action in ('granted','revoked')),
  previous_role text not null check (previous_role in ('member','operator','admin')),
  new_role text not null check (new_role in ('member','admin')),
  request_key uuid not null unique,
  created_at timestamptz not null default clock_timestamp()
);

alter table private.platform_admin_authorization_events enable row level security;
revoke all on table private.platform_admin_authorization_events from public, anon, authenticated, service_role;

create table if not exists private.organization_admin_authorization_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  target_user_id uuid not null references auth.users(id) on delete restrict,
  actor_id uuid not null references auth.users(id) on delete restrict,
  action text not null check (action in ('granted','revoked')),
  previous_role text not null check (previous_role in ('member','manager','admin','ceo')),
  new_role text not null check (new_role in ('member','admin')),
  request_key uuid not null unique,
  created_at timestamptz not null default clock_timestamp()
);

alter table private.organization_admin_authorization_events enable row level security;
revoke all on table private.organization_admin_authorization_events from public, anon, authenticated, service_role;

create or replace function public.authorize_platform_admin(
  target_user uuid,
  decision text,
  target_request_key uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  target_email text;
  previous_role text;
  new_role text;
  existing_event private.platform_admin_authorization_events;
  event_id uuid;
begin
  if caller is null then raise exception 'AUTH_REQUIRED' using errcode = '42501'; end if;
  if not private.is_platform_ceo() then
    raise exception 'PLATFORM_CEO_REQUIRED' using errcode = '42501';
  end if;
  if target_user is null or target_request_key is null
     or decision is null or decision not in ('grant','revoke') then
    raise exception 'PLATFORM_ADMIN_DECISION_INVALID' using errcode = '22023';
  end if;

  select lower(u.email) into target_email
  from auth.users u
  where u.id = target_user and u.email_confirmed_at is not null
  for update;
  if not found or target_email is null then
    raise exception 'TARGET_USER_VERIFIED_EMAIL_REQUIRED' using errcode = '42501';
  end if;

  select p.platform_role into previous_role
  from public.profiles p
  where p.user_id = target_user
  for update;
  if not found then raise exception 'TARGET_PROFILE_REQUIRED' using errcode = 'P0002'; end if;

  select e.* into existing_event
  from private.platform_admin_authorization_events e
  where e.request_key = target_request_key;

  if found then
    if existing_event.target_user_id <> target_user
       or existing_event.actor_id <> caller
       or existing_event.action <> (case when decision = 'grant' then 'granted' else 'revoked' end) then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode = '22023';
    end if;
    return existing_event.id;
  end if;

  if decision = 'grant' then
    if previous_role = 'admin' then
      raise exception 'TARGET_ALREADY_PLATFORM_ADMIN' using errcode = '22023';
    end if;
    if previous_role <> 'member' then
      raise exception 'TARGET_MUST_BE_PLATFORM_MEMBER' using errcode = '22023';
    end if;
    new_role := 'admin';
  else
    if exists (
      select 1 from private.platform_authorities a
      where a.authority_key = 'platform_ceo' and a.user_id = target_user
    ) then
      raise exception 'PLATFORM_CEO_CANNOT_BE_REVOKED_HERE' using errcode = '42501';
    end if;
    if previous_role <> 'admin' then
      raise exception 'TARGET_NOT_PLATFORM_ADMIN' using errcode = '22023';
    end if;
    new_role := 'member';
  end if;

  -- Record the CEO authorization before changing the role. The role guard
  -- validates this event inside the same transaction; any later failure rolls
  -- back both the event and the role update.
  insert into private.platform_admin_authorization_events
    (target_user_id,actor_id,action,previous_role,new_role,request_key)
  values
    (target_user,caller,
     case when decision = 'grant' then 'granted' else 'revoked' end,
     previous_role,new_role,target_request_key)
  returning id into event_id;

  update public.profiles
  set platform_role = new_role, updated_at = statement_timestamp()
  where user_id = target_user;

  return event_id;
end;
$function$;

create or replace function public.authorize_organization_admin(
  target_organization uuid,
  target_user uuid,
  decision text,
  target_request_key uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  organization_status text;
  previous_role text;
  new_role text;
  existing_event private.organization_admin_authorization_events;
  event_id uuid;
begin
  if caller is null then raise exception 'AUTH_REQUIRED' using errcode = '42501'; end if;
  if not private.is_platform_ceo() then
    raise exception 'PLATFORM_CEO_REQUIRED' using errcode = '42501';
  end if;
  if target_organization is null or target_user is null or target_request_key is null
     or decision is null or decision not in ('grant','revoke') then
    raise exception 'ORGANIZATION_ADMIN_DECISION_INVALID' using errcode = '22023';
  end if;

  select o.status into organization_status
  from public.organizations o
  where o.id = target_organization
  for update;
  if not found or organization_status <> 'active' then
    raise exception 'ORGANIZATION_NOT_ACTIVE' using errcode = '42501';
  end if;

  select om.member_role into previous_role
  from public.organization_members om
  where om.organization_id = target_organization
    and om.user_id = target_user
    and om.status = 'active'
  for update;
  if not found then
    raise exception 'ACTIVE_ORGANIZATION_MEMBERSHIP_REQUIRED' using errcode = '42501';
  end if;

  select e.* into existing_event
  from private.organization_admin_authorization_events e
  where e.request_key = target_request_key;

  if found then
    if existing_event.organization_id <> target_organization
       or existing_event.target_user_id <> target_user
       or existing_event.actor_id <> caller
       or existing_event.action <> (case when decision = 'grant' then 'granted' else 'revoked' end) then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode = '22023';
    end if;
    return existing_event.id;
  end if;

  if decision = 'grant' then
    if previous_role <> 'member' then
      raise exception 'TARGET_MUST_BE_ACTIVE_MEMBER' using errcode = '22023';
    end if;
    new_role := 'admin';
  else
    if previous_role <> 'admin' then
      raise exception 'TARGET_NOT_ORGANIZATION_ADMIN' using errcode = '22023';
    end if;
    new_role := 'member';
  end if;

  -- Insert the authorization event first so the role guard can validate
  -- it during the update. Both statements remain atomic in this transaction.
  insert into private.organization_admin_authorization_events
    (organization_id,target_user_id,actor_id,action,previous_role,new_role,request_key)
  values
    (target_organization,target_user,caller,
     case when decision = 'grant' then 'granted' else 'revoked' end,
     previous_role,new_role,target_request_key)
  returning id into event_id;

  update public.organization_members
  set member_role = new_role
  where organization_id = target_organization and user_id = target_user;

  return event_id;
end;
$function$;

revoke all on function public.authorize_platform_admin(uuid,text,uuid) from public, anon;
grant execute on function public.authorize_platform_admin(uuid,text,uuid) to authenticated;

revoke all on function public.authorize_organization_admin(uuid,uuid,text,uuid) from public, anon;
grant execute on function public.authorize_organization_admin(uuid,uuid,text,uuid) to authenticated;

revoke all on function public.request_business_registration(text,text,text,text,text,text,text,uuid) from public, anon;
grant execute on function public.request_business_registration(text,text,text,text,text,text,text,uuid) to authenticated;

revoke all on function public.list_pending_business_registration_requests() from public, anon;
grant execute on function public.list_pending_business_registration_requests() to authenticated;

revoke all on function public.review_business_registration(uuid,text,text,uuid) from public, anon;
grant execute on function public.review_business_registration(uuid,text,text,uuid) to authenticated;

commit;
