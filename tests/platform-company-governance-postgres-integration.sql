-- FIA&CO's internal platform identity and staff roles stay separate from
-- the customer organizations created by business registration.
do $platform_company_profile_is_separate$
begin
  if not exists (
    select 1 from private.platform_company_profile
    where profile_key='fia_co' and trade_name='FIA&CO'
      and legal_form is null and legal_name is null and tax_identifier is null
      and legal_status='unverified'
  ) then
    raise exception 'FIA_CO_PLATFORM_PROFILE_NOT_SEEDED_SAFELY';
  end if;
  if exists (select 1 from public.organizations where lower(name)='fia&co') then
    raise exception 'PLATFORM_COMPANY_PROFILE_MIXED_WITH_PARTICIPANT_ORGANIZATIONS';
  end if;
end
$platform_company_profile_is_separate$;

-- Only the bound platform CEO may appoint FIA&CO's principal administrator.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;
select public.authorize_platform_team_role(
  '71000000-0000-0000-0000-000000000009',
  'principal_administrator','grant','Nombramiento inicial de prueba',
  '74000000-0000-0000-0000-000000000301'
);
reset role;

do $principal_administrator_granted$
begin
  if not exists (
    select 1 from private.platform_team_memberships
    where user_id='71000000-0000-0000-0000-000000000009'
      and role='principal_administrator' and status='active'
  ) then
    raise exception 'PLATFORM_PRINCIPAL_ADMINISTRATOR_GRANTED';
  end if;
end
$principal_administrator_granted$;

-- The CEO can enumerate verified accounts for the FIA&CO team panel.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;
do $ceo_can_list_platform_team_candidates$
begin
  if not exists (
    select 1 from public.list_platform_team_candidates()
    where user_id='71000000-0000-0000-0000-000000000009'
      and membership_status='active'
      and role_name='principal_administrator'
  ) then
    raise exception 'CEO_PLATFORM_TEAM_CANDIDATE_LIST_MISSING_APPOINTED_MEMBER';
  end if;
end
$ceo_can_list_platform_team_candidates$;
reset role;

-- A non-CEO authenticated account cannot enumerate the platform team.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000011';
set role authenticated;
do $non_ceo_cannot_list_platform_team_candidates$
begin
  begin
    perform * from public.list_platform_team_candidates();
    raise exception 'NON_CEO_LISTED_PLATFORM_TEAM_CANDIDATES';
  exception when insufficient_privilege then
    if sqlerrm<>'PLATFORM_CEO_REQUIRED' then raise; end if;
  end;
end
$non_ceo_cannot_list_platform_team_candidates$;
reset role;

-- A global admin profile without the bound CEO authority cannot appoint staff.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000011';
set role authenticated;
do $non_ceo_cannot_appoint_platform_team$
begin
  begin
    perform public.authorize_platform_team_role(
      '71000000-0000-0000-0000-000000000010',
      'principal_administrator','grant','Intento no autorizado',
      '74000000-0000-0000-0000-000000000302'
    );
    raise exception 'NON_CEO_ASSIGNED_PLATFORM_PRINCIPAL_ADMINISTRATOR';
  exception when insufficient_privilege then
    if sqlerrm<>'PLATFORM_CEO_REQUIRED' then raise; end if;
  end;
end
$non_ceo_cannot_appoint_platform_team$;
reset role;

-- A second active principal administrator is rejected even when requested by
-- the CEO; the unique index is the final concurrency-safe invariant.
set request.jwt.claim.sub = '71000000-0000-0000-0000-000000000008';
set role authenticated;
do $only_one_principal_administrator$
begin
  begin
    perform public.authorize_platform_team_role(
      '71000000-0000-0000-0000-000000000010',
      'principal_administrator','grant','Segundo nombramiento de prueba',
      '74000000-0000-0000-0000-000000000303'
    );
    raise exception 'SECOND_ACTIVE_PLATFORM_PRINCIPAL_ADMINISTRATOR_ACCEPTED';
  exception when unique_violation then
    if sqlerrm<>'PLATFORM_PRINCIPAL_ADMINISTRATOR_ALREADY_ASSIGNED' then raise; end if;
  end;
end
$only_one_principal_administrator$;

select public.authorize_platform_team_role(
  '71000000-0000-0000-0000-000000000009',
  'principal_administrator','revoke','Revocación de prueba',
  '74000000-0000-0000-0000-000000000304'
);
select public.authorize_platform_team_role(
  '71000000-0000-0000-0000-000000000010',
  'principal_administrator','grant','Relevo de prueba',
  '74000000-0000-0000-0000-000000000305'
);
reset role;

do $principal_administrator_revocation_and_replacement$
begin
  if not exists (
    select 1 from private.platform_team_memberships
    where user_id='71000000-0000-0000-0000-000000000009'
      and role='principal_administrator' and status='revoked'
  ) or not exists (
    select 1 from private.platform_team_memberships
    where user_id='71000000-0000-0000-0000-000000000010'
      and role='principal_administrator' and status='active'
  ) then
    raise exception 'PLATFORM_PRINCIPAL_ADMINISTRATOR_REVOKED';
  end if;
end
$principal_administrator_revocation_and_replacement$;

-- Direct privileged SQL cannot bypass the audited CEO RPC.
do $platform_team_role_cannot_be_promoted_directly$
begin
  begin
    update private.platform_team_memberships
    set role='administrator'
    where user_id='71000000-0000-0000-0000-000000000010';
    raise exception 'DIRECT_PLATFORM_TEAM_ROLE_CHANGE_WAS_ALLOWED';
  exception when insufficient_privilege then
    if sqlerrm<>'PLATFORM_CEO_AUTHORIZATION_REQUIRED_FOR_TEAM_ROLE' then raise; end if;
  end;
end
$platform_team_role_cannot_be_promoted_directly$;
