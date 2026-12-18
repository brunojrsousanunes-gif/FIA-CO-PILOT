begin;

-- Guest collaboration is deliberately isolated from auth-bound participant,
-- confirmation and evidence tables. No guest receives an auth.users identity.
create table if not exists public.operation_guest_invitations (
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null references public.operations(id) on delete restrict,
  participant_role text not null check (participant_role in ('seller','carrier','buyer')),
  invited_by uuid not null references auth.users(id) on delete restrict,
  token_hash text not null check (token_hash ~ '^[0-9a-f]{64}$'),
  pin_hash text not null check (pin_hash ~ '^[0-9a-f]{64}$'),
  status text not null default 'pending' check (status in ('pending','consumed','locked','expired','revoked')),
  failed_attempts integer not null default 0 check (failed_attempts between 0 and 5),
  max_attempts integer not null default 5 check (max_attempts = 5),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  revoked_at timestamptz,
  constraint guest_invite_expiry_valid check (expires_at > created_at)
);
create index if not exists operation_guest_invitations_operation_idx
  on public.operation_guest_invitations(operation_id, created_at desc);
create index if not exists operation_guest_invitations_pending_expiry_idx
  on public.operation_guest_invitations(expires_at)
  where status = 'pending';
create unique index if not exists operation_guest_invitations_one_pending_role_idx
  on public.operation_guest_invitations(operation_id, participant_role)
  where status = 'pending';

create table if not exists public.operation_guest_sessions (
  id uuid primary key default gen_random_uuid(),
  invitation_id uuid not null references public.operation_guest_invitations(id) on delete restrict,
  operation_id uuid not null references public.operations(id) on delete restrict,
  participant_role text not null check (participant_role in ('seller','carrier','buyer')),
  session_token_hash text not null unique check (session_token_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  last_seen_at timestamptz not null default now(),
  resume_count integer not null default 0 check (resume_count between 0 and 5),
  revoked_at timestamptz,
  constraint guest_session_expiry_valid check (expires_at > created_at)
);
create index if not exists operation_guest_sessions_operation_idx
  on public.operation_guest_sessions(operation_id, expires_at desc);

create table if not exists public.operation_guest_events (
  id bigint generated always as identity primary key,
  operation_id uuid not null references public.operations(id) on delete restrict,
  invitation_id uuid not null references public.operation_guest_invitations(id) on delete restrict,
  session_id uuid not null references public.operation_guest_sessions(id) on delete restrict,
  participant_role text not null check (participant_role in ('seller','carrier','buyer')),
  event_type text not null check (event_type in (
    'milestone.confirmed','pickup.confirmed','delivery.confirmed',
    'receipt.confirmed','issue.reported'
  )),
  event_data jsonb not null default '{}'::jsonb check (jsonb_typeof(event_data) = 'object'),
  request_key uuid not null,
  created_at timestamptz not null default now(),
  constraint operation_guest_events_session_request_key unique (session_id, request_key)
);
create index if not exists operation_guest_events_operation_idx
  on public.operation_guest_events(operation_id, created_at desc);

-- Private evidence bucket. Guests never receive Storage credentials or signed
-- upload URLs: the Edge Function validates each upload and writes server-side.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'operation-guest-evidence',
  'operation-guest-evidence',
  false,
  10485760,
  array['image/jpeg','image/png','application/pdf']::text[]
)
on conflict (id) do update
set name=excluded.name,
    public=false,
    file_size_limit=excluded.file_size_limit,
    allowed_mime_types=excluded.allowed_mime_types;

create table if not exists public.operation_guest_evidence (
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null references public.operations(id) on delete restrict,
  invitation_id uuid not null references public.operation_guest_invitations(id) on delete restrict,
  session_id uuid not null references public.operation_guest_sessions(id) on delete restrict,
  participant_role text not null check (participant_role in ('seller','carrier','buyer')),
  object_path text not null unique,
  sanitized_object_path text unique,
  mime_type text not null check (mime_type in ('image/jpeg','image/png','application/pdf')),
  byte_size bigint not null check (byte_size between 1 and 10485760),
  sha256_hex text not null check (sha256_hex ~ '^[0-9a-f]{64}$'),
  scan_status text not null default 'pending_scan'
    check (scan_status in ('pending_scan','clean','rejected')),
  metadata_status text not null default 'not_processed'
    check (metadata_status in ('not_processed','processed','stripped')),
  created_at timestamptz not null default now(),
  constraint operation_guest_evidence_sanitized_path_distinct
    check (sanitized_object_path is null or sanitized_object_path <> object_path),
  constraint operation_guest_evidence_sanitized_path_scope
    check (
      sanitized_object_path is null
      or sanitized_object_path like
        operation_id::text || '/' || invitation_id::text || '/' || session_id::text || '/sanitized/%'
    ),
  constraint operation_guest_evidence_release_requires_sanitized_copy
    check (
      not (scan_status='clean' and metadata_status='stripped')
      or sanitized_object_path is not null
    ),
  constraint operation_guest_evidence_operation_hash_unique unique (operation_id, sha256_hex)
);
create index if not exists operation_guest_evidence_operation_idx
  on public.operation_guest_evidence(operation_id, created_at desc);

alter table public.operation_guest_invitations enable row level security;
alter table public.operation_guest_sessions enable row level security;
alter table public.operation_guest_events enable row level security;
alter table public.operation_guest_evidence enable row level security;

-- Deny browser roles. The Edge Function uses the server-only service role.
revoke all on public.operation_guest_invitations,
  public.operation_guest_sessions, public.operation_guest_events,
  public.operation_guest_evidence
  from public, anon, authenticated;
grant select, insert, update on public.operation_guest_invitations,
  public.operation_guest_sessions to service_role;
grant select, insert on public.operation_guest_events to service_role;
grant select, insert, update on public.operation_guest_evidence to service_role;
grant usage, select on sequence public.operation_guest_events_id_seq to service_role;

-- Reuse the project's verified CEO/zone-manager attestation rather than
-- treating any active organization member as an authorized operator.
create or replace function public.has_solo_first_operation_authority(
  target_organization uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select (select auth.uid()) is not null and exists (
    select 1
    from public.organization_members om
    where om.organization_id=target_organization
      and om.user_id=(select auth.uid())
      and om.status='active'
      and exists (
        select 1
        from (
          select v.authority_type, v.verification_status, v.verified_at, v.valid_until
          from private.organization_l3_authority_verifications v
          where v.organization_id=target_organization
            and v.user_id=(select auth.uid())
          order by v.created_at desc, v.id desc
          limit 1
        ) latest
        where latest.authority_type in ('ceo','zone_manager')
          and latest.verification_status='verified'
          and latest.verified_at <= statement_timestamp()
          and latest.valid_until > statement_timestamp()
      )
  );
$function$;
revoke all on function public.has_solo_first_operation_authority(uuid) from public, anon;
grant execute on function public.has_solo_first_operation_authority(uuid) to authenticated;

create or replace function public.create_solo_first_operation_draft(
  target_title text,
  target_operation_type text,
  target_owner_organization uuid,
  target_owner_role text,
  request_key uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller uuid := (select auth.uid());
  new_operation_id uuid;
  existing_operation_id uuid;
  generated_reference text;
begin
  if caller is null then
    raise exception 'AUTH_REQUIRED' using errcode='42501';
  end if;
  if request_key is null or target_owner_organization is null then
    raise exception 'OWNER_AND_REQUEST_KEY_REQUIRED' using errcode='22023';
  end if;
  if target_title is null or char_length(btrim(target_title)) not between 3 and 180 then
    raise exception 'INVALID_OPERATION_TITLE' using errcode='22023';
  end if;
  if target_operation_type is null or target_operation_type not in ('standard','machinery_purchase','goods_delivery','repair_part_delivery') then
    raise exception 'INVALID_OPERATION_TYPE' using errcode='22023';
  end if;
  if target_owner_role is null or target_owner_role not in ('seller','carrier','buyer') then
    raise exception 'INVALID_OWNER_ROLE' using errcode='22023';
  end if;
  if not public.has_solo_first_operation_authority(target_owner_organization) then
    raise exception 'VERIFIED_CEO_OR_ZONE_MANAGER_REQUIRED' using errcode='42501';
  end if;
  if not exists (
    select 1 from public.organizations o
    where o.id=target_owner_organization and o.status='active' and not o.is_synthetic
  ) then
    raise exception 'ACTIVE_REAL_OWNER_ORGANIZATION_REQUIRED' using errcode='42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(caller::text || ':' || request_key::text,0));
  select e.operation_id into existing_operation_id
  from public.operation_audit_events e
  where e.actor_id=caller and e.request_id=request_key and e.event_type='operation.created'
  limit 1;
  if existing_operation_id is not null then
    if not exists (
      select 1
      from public.operation_audit_events e
      join public.operations o on o.id=e.operation_id
      where e.operation_id=existing_operation_id
        and e.actor_id=caller
        and e.request_id=request_key
        and e.event_type='operation.created'
        and e.event_data->>'collaboration_mode'='SOLO_FIRST'
        and e.event_data->>'owner_organization_id'=target_owner_organization::text
        and e.event_data->>'owner_role'=target_owner_role
        and e.event_data->>'operation_type'=target_operation_type
        and o.title=btrim(target_title)
    ) then
      raise exception 'IDEMPOTENCY_KEY_REUSED' using errcode='22023';
    end if;
    return existing_operation_id;
  end if;

  generated_reference := 'FIA-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,16));
  insert into public.operations(reference,title,status,operation_type,created_by,owner_organization_id)
  values(generated_reference,btrim(target_title),'draft',target_operation_type,caller,target_owner_organization)
  returning id into new_operation_id;

  insert into public.operation_participants(
    operation_id,organization_id,participant_role,status,invited_by,accepted_by,accepted_at,responsibility
  ) values (
    new_operation_id,target_owner_organization,target_owner_role,'accepted',caller,caller,now(),
    'Empresa propietaria de la operación'
  );

  perform private.append_operation_audit(
    new_operation_id,'operation.created',caller,
    jsonb_build_object(
      'owner_organization_id',target_owner_organization,
      'owner_role',target_owner_role,
      'operation_type',target_operation_type,
      'collaboration_mode','SOLO_FIRST'
    ),
    request_key
  );
  return new_operation_id;
end;
$function$;

revoke all on function public.create_solo_first_operation_draft(text,text,uuid,text,uuid) from public, anon;
grant execute on function public.create_solo_first_operation_draft(text,text,uuid,text,uuid) to authenticated;

-- Check the inviter's current verified authority whenever a guest session
-- is redeemed or used. Expired/revoked authority must not leave a live guest token.
create or replace function public.is_guest_invitation_authority_current(
  target_invitation uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from public.operation_guest_invitations i
    join public.operations o on o.id=i.operation_id
    join public.organizations org on org.id=o.owner_organization_id
    join public.organization_members om
      on om.organization_id=org.id
     and om.user_id=i.invited_by
     and om.status='active'
    join lateral (
      select v.authority_type, v.verification_status, v.verified_at, v.valid_until
      from private.organization_l3_authority_verifications v
      where v.organization_id=org.id and v.user_id=i.invited_by
      order by v.created_at desc, v.id desc
      limit 1
    ) latest on true
    where i.id=target_invitation
      and i.status in ('pending','consumed')
      and org.status='active'
      and o.status in ('draft','invited','accepted')
      and latest.authority_type in ('ceo','zone_manager')
      and latest.verification_status='verified'
      and latest.verified_at <= statement_timestamp()
      and latest.valid_until > statement_timestamp()
  );
$function$;
revoke all on function public.is_guest_invitation_authority_current(uuid) from public, anon, authenticated;
grant execute on function public.is_guest_invitation_authority_current(uuid) to service_role;

-- Atomic PIN attempt accounting and single-use redemption. Only service_role
-- may execute this RPC; it is never exposed to anon/authenticated clients.
create or replace function public.redeem_operation_guest_invitation(
  target_token_hash text,
  target_pin_hash text,
  target_session_hash text,
  target_session_ttl_seconds integer default 900
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  invite public.operation_guest_invitations%rowtype;
  new_session_id uuid;
  safe_ttl integer;
begin
  if target_token_hash !~ '^[0-9a-f]{64}$'
     or target_pin_hash !~ '^[0-9a-f]{64}$'
     or target_session_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'INVALID_GUEST_CREDENTIAL_FORMAT' using errcode='22023';
  end if;

  select * into invite
  from public.operation_guest_invitations
  where token_hash=target_token_hash
  for update;

  if not found then
    return jsonb_build_object('ok',false,'reason','INVITE_INVALID');
  end if;
  if invite.status <> 'pending' then
    return jsonb_build_object('ok',false,'reason','INVITE_NOT_PENDING');
  end if;
  if invite.expires_at <= now() then
    update public.operation_guest_invitations set status='expired' where id=invite.id;
    return jsonb_build_object('ok',false,'reason','INVITE_EXPIRED');
  end if;
  if invite.failed_attempts >= invite.max_attempts then
    update public.operation_guest_invitations set status='locked' where id=invite.id;
    return jsonb_build_object('ok',false,'reason','INVITE_LOCKED');
  end if;
  if not public.is_guest_invitation_authority_current(invite.id) then
    update public.operation_guest_invitations
      set status='revoked', revoked_at=now()
      where id=invite.id;
    return jsonb_build_object('ok',false,'reason','INVITER_AUTHORITY_NOT_CURRENT');
  end if;
  if invite.pin_hash <> target_pin_hash then
    update public.operation_guest_invitations
      set failed_attempts=failed_attempts+1,
          status=case when failed_attempts+1 >= max_attempts then 'locked' else 'pending' end
      where id=invite.id;
    return jsonb_build_object('ok',false,'reason',
      case when invite.failed_attempts+1 >= invite.max_attempts then 'INVITE_LOCKED' else 'CREDENTIALS_INVALID' end);
  end if;

  if not exists (
    select 1
    from public.operations o
    join public.organizations org on org.id=o.owner_organization_id
    where o.id=invite.operation_id
      and org.status='active'
      and o.status in ('draft','invited','accepted')
  ) then
    update public.operation_guest_invitations
      set status='revoked', revoked_at=now()
      where id=invite.id;
    return jsonb_build_object('ok',false,'reason','OPERATION_UNAVAILABLE');
  end if;

  if exists (
    select 1 from public.operation_guest_sessions s
    where s.operation_id=invite.operation_id
      and s.participant_role=invite.participant_role
      and s.revoked_at is null
      and s.expires_at > now()
  ) then
    return jsonb_build_object('ok',false,'reason','ROLE_ALREADY_HAS_ACTIVE_GUEST');
  end if;

  safe_ttl := greatest(300,least(coalesce(target_session_ttl_seconds,900),1800));
  insert into public.operation_guest_sessions(
    invitation_id,operation_id,participant_role,session_token_hash,expires_at
  ) values (
    invite.id,invite.operation_id,invite.participant_role,target_session_hash,
    now() + make_interval(secs => safe_ttl)
  ) returning id into new_session_id;

  update public.operation_guest_invitations
    set status='consumed',consumed_at=now()
    where id=invite.id;

  return jsonb_build_object(
    'ok',true,'session_id',new_session_id,'operation_id',invite.operation_id,
    'invitation_id',invite.id,'role',invite.participant_role,
    'expires_at',now() + make_interval(secs => safe_ttl)
  );
end;
$function$;

revoke all on function public.redeem_operation_guest_invitation(text,text,text,integer) from public, anon, authenticated;
grant execute on function public.redeem_operation_guest_invitation(text,text,text,integer) to service_role;


create or replace function public.resume_operation_guest_invitation(
  target_token_hash text,
  target_pin_hash text,
  target_session_hash text,
  target_session_ttl_seconds integer default 900
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  invite public.operation_guest_invitations%rowtype;
  guest_session public.operation_guest_sessions%rowtype;
  safe_ttl integer;
begin
  if target_token_hash !~ '^[0-9a-f]{64}$'
     or target_pin_hash !~ '^[0-9a-f]{64}$'
     or target_session_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'INVALID_GUEST_CREDENTIAL_FORMAT' using errcode='22023';
  end if;

  select * into invite
  from public.operation_guest_invitations
  where token_hash=target_token_hash
  for update;

  if not found or invite.status <> 'consumed' then
    return jsonb_build_object('ok',false,'reason','INVITE_NOT_RESUMABLE');
  end if;
  if invite.failed_attempts >= invite.max_attempts then
    return jsonb_build_object('ok',false,'reason','INVITE_LOCKED');
  end if;
  if invite.pin_hash <> target_pin_hash then
    update public.operation_guest_invitations
      set failed_attempts=failed_attempts+1,
          status=case when failed_attempts+1 >= max_attempts then 'locked' else 'consumed' end
      where id=invite.id;
    if invite.failed_attempts+1 >= invite.max_attempts then
      update public.operation_guest_sessions
        set revoked_at=now()
        where invitation_id=invite.id and revoked_at is null;
      return jsonb_build_object('ok',false,'reason','INVITE_LOCKED');
    end if;
    return jsonb_build_object('ok',false,'reason','CREDENTIALS_INVALID');
  end if;
  if not public.is_guest_invitation_authority_current(invite.id) then
    update public.operation_guest_invitations
      set status='revoked', revoked_at=now()
      where id=invite.id;
    update public.operation_guest_sessions
      set revoked_at=now()
      where invitation_id=invite.id and revoked_at is null;
    return jsonb_build_object('ok',false,'reason','INVITER_AUTHORITY_NOT_CURRENT');
  end if;
  if not exists (
    select 1
    from public.operations o
    join public.organizations org on org.id=o.owner_organization_id
    where o.id=invite.operation_id
      and org.status='active'
      and o.status in ('draft','invited','accepted')
  ) then
    update public.operation_guest_invitations
      set status='revoked', revoked_at=now()
      where id=invite.id;
    update public.operation_guest_sessions
      set revoked_at=now()
      where invitation_id=invite.id and revoked_at is null;
    return jsonb_build_object('ok',false,'reason','OPERATION_UNAVAILABLE');
  end if;

  select * into guest_session
  from public.operation_guest_sessions
  where invitation_id=invite.id
    and revoked_at is null
  order by created_at desc
  limit 1
  for update;

  if not found or guest_session.expires_at <= now() then
    return jsonb_build_object('ok',false,'reason','GUEST_SESSION_EXPIRED');
  end if;
  if guest_session.resume_count >= 5 then
    return jsonb_build_object('ok',false,'reason','GUEST_SESSION_RESUME_LIMIT');
  end if;

  safe_ttl := greatest(300,least(coalesce(target_session_ttl_seconds,900),1800));
  update public.operation_guest_sessions
    set session_token_hash=target_session_hash,
        expires_at=now() + make_interval(secs => safe_ttl),
        last_seen_at=now(),
        resume_count=resume_count+1
    where id=guest_session.id;

  return jsonb_build_object(
    'ok',true,'session_id',guest_session.id,'operation_id',invite.operation_id,
    'invitation_id',invite.id,'role',invite.participant_role,
    'expires_at',now() + make_interval(secs => safe_ttl),
    'resume_count',guest_session.resume_count+1
  );
end;
$function$;

revoke all on function public.resume_operation_guest_invitation(text,text,text,integer) from public, anon, authenticated;
grant execute on function public.resume_operation_guest_invitation(text,text,text,integer) to service_role;

create or replace function public.revoke_operation_guest_invitation(
  target_invitation uuid
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  invite public.operation_guest_invitations%rowtype;
begin
  select * into invite
  from public.operation_guest_invitations
  where id=target_invitation
  for update;
  if not found or invite.status not in ('pending','consumed') then
    return false;
  end if;

  update public.operation_guest_invitations
    set status='revoked', revoked_at=now()
    where id=invite.id;

  update public.operation_guest_sessions
    set revoked_at=now()
    where invitation_id=invite.id and revoked_at is null;
  return true;
end;
$function$;
revoke all on function public.revoke_operation_guest_invitation(uuid) from public, anon, authenticated;
grant execute on function public.revoke_operation_guest_invitation(uuid) to service_role;


-- Organization suspension/closure revokes all guest invitations and sessions
-- in the same transaction, so reactivation cannot resurrect an old guest token.
create or replace function private.revoke_guest_access_on_org_status_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if old.status='active' and new.status <> 'active' then
    update public.operation_guest_invitations i
      set status='revoked', revoked_at=now()
      where i.status in ('pending','consumed')
        and i.operation_id in (
          select o.id from public.operations o
          where o.owner_organization_id=new.id
        );

    update public.operation_guest_sessions s
      set revoked_at=now()
      where s.revoked_at is null
        and s.operation_id in (
          select o.id from public.operations o
          where o.owner_organization_id=new.id
        );
  end if;
  return new;
end;
$function$;
revoke all on function private.revoke_guest_access_on_org_status_change() from public, anon, authenticated;

create trigger revoke_guest_collaboration_on_org_suspension
after update of status on public.organizations
for each row
when (old.status='active' and new.status <> 'active')
execute function private.revoke_guest_access_on_org_status_change();


-- Also revoke the invitations issued by a CEO/zone manager when that issuer's
-- active organization membership is removed, suspended or changed.
create or replace function private.revoke_guest_access_on_issuer_membership_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  target_org uuid;
  target_user uuid;
begin
  if tg_op='DELETE' then
    target_org := old.organization_id;
    target_user := old.user_id;
  elsif old.status='active'
     and (new.status <> 'active' or new.member_role is distinct from old.member_role) then
    target_org := old.organization_id;
    target_user := old.user_id;
  else
    return new;
  end if;

  update public.operation_guest_invitations i
    set status='revoked', revoked_at=now()
    where i.invited_by=target_user
      and i.status in ('pending','consumed')
      and i.operation_id in (
        select o.id from public.operations o
        where o.owner_organization_id=target_org
      );

  update public.operation_guest_sessions s
    set revoked_at=now()
    where s.revoked_at is null
      and s.invitation_id in (
        select i.id from public.operation_guest_invitations i
        where i.invited_by=target_user
          and i.operation_id in (
            select o.id from public.operations o
            where o.owner_organization_id=target_org
          )
      );

  if tg_op='DELETE' then
    return old;
  end if;
  return new;
end;
$function$;
revoke all on function private.revoke_guest_access_on_issuer_membership_change() from public, anon, authenticated;

create trigger revoke_guest_collaboration_on_issuer_membership_change
after update of member_role, status or delete
on public.organization_members
for each row
execute function private.revoke_guest_access_on_issuer_membership_change();

commit;
