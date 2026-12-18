import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const migration=readFileSync('supabase/migrations/20261210160000_platform_ceo_authority_appointments_and_approved_partner_search.sql','utf8');
const integration=readFileSync('tests/registration-to-closure-postgres-integration.sql','utf8');
const html=readFileSync('frontend/operation-center-private.html','utf8');
const js=readFileSync('frontend/js/operation-center-private.js','utf8');

assert.match(migration,/create table if not exists private\.organization_l3_authority_appointment_events/i);
assert.match(migration,/drop policy if exists organizations_member_select on public\.organizations/i,
  'La política antigua no debe seguir permitiendo visibilidad por una segunda regla RLS.');
assert.match(migration,/create or replace function private\.can_access_operation[\s\S]*?o\.status<>'draft'/i,
  'Las empresas participantes no deben ver borradores antes de publicar invitaciones.');
assert.match(migration,/owner_org\.status='active'[\s\S]*?participant_org\.status='active'/i,
  'El nuevo control de borradores debe conservar el bloqueo de empresas suspendidas.');
assert.match(migration,/create or replace function private\.organization_has_l3_authorization[\s\S]*?authority\.verification_status='verified'[\s\S]*?authority\.valid_until>statement_timestamp\(\)/i,
  'La revocación o caducidad de la autoridad debe invalidar inmediatamente la autorización L3.');
assert.match(migration,/alter table private\.organization_l3_authority_appointment_events enable row level security/i);
assert.match(migration,/revoke all on table private\.organization_l3_authority_appointment_events from public,anon,authenticated,service_role/i);
assert.match(migration,/create or replace function public\.authorize_organization_l3_authority[\s\S]*?private\.is_platform_ceo\(\)/i);
assert.match(migration,/create or replace function public\.list_organization_authority_candidates[\s\S]*?private\.is_platform_ceo\(\)/i);
assert.match(migration,/ORGANIZATION_CEO_APPROVAL_REQUIRED/i,
  'El nombramiento debe estar limitado a empresas reales aprobadas por el CEO.');
assert.match(migration,/TARGET_USER_VERIFIED_EMAIL_REQUIRED/i,
  'El nombramiento debe exigir una cuenta con correo verificado.');
assert.match(migration,/create or replace function public\.search_operation_partner_organizations[\s\S]*?ACTIVE_OWNER_ORGANIZATION_MEMBERSHIP_REQUIRED/i);
assert.match(migration,/target_limit not between 1 and 10/i);
assert.match(migration,/char_length\(normalized_query\) not between 3 and 80/i);
assert.match(migration,/revoke all on function public\.authorize_organization_l3_authority[\s\S]*?from public,anon/i);
assert.match(migration,/grant execute on function public\.authorize_organization_l3_authority[\s\S]*?to authenticated/i);
assert.match(migration,/ALL_THREE_BUSINESSES_MUST_BE_CEO_APPROVED/i);

const draft=migration.match(/create or replace function public\.create_operation_draft[\s\S]*?\$function\$;/i)?.[0]??'';
assert.ok(draft,'Debe reemplazarse el RPC de borradores real con el control de admisión.');
assert.match(draft,/om\.organization_id=target_owner_organization[\s\S]*?om\.user_id=caller[\s\S]*?om\.status='active'/i);
assert.match(draft,/count\(distinct r\.organization_id\)[\s\S]*?r\.status='approved'/i);
assert.doesNotMatch(draft,/om\.organization_id=target_seller_organization|om\.organization_id=target_carrier_organization|om\.organization_id=target_buyer_organization/i,
 'El creador no necesita ser miembro de las otras dos empresas invitadas.');

const partnerSearch=migration.match(/create or replace function public\.search_operation_partner_organizations[\s\S]*?\$function\$;/i)?.[0]??'';
assert.match(partnerSearch,/returns table \(\s*organization_id uuid,\s*organization_name text/i);
assert.doesNotMatch(partnerSearch,/requester_email|tax_id_last4|contact_phone|contact_name/i,
 'La búsqueda no debe exponer datos de contacto ni identificadores fiscales.');

assert.match(integration,/COMPANY_CEO_APPOINTED_SECOND_CEO/);
assert.match(integration,/ORGANIZATION_CEO_ALREADY_ASSIGNED/);
assert.match(integration,/COMPANY_AUTHORITY_APPOINTMENT_AUDIT_INCOMPLETE/);
assert.match(integration,/ALL_THREE_BUSINESSES_MUST_BE_CEO_APPROVED/);
assert.match(integration,/OUTSIDER_SEARCHED_PARTNER_DIRECTORY/);
assert.match(integration,/No hosted Supabase project, real Auth account, email, or external provider is used/);

assert.match(html,/data-ceo-authority-panel/);
assert.match(html,/data-ceo-authority-form/);
assert.match(html,/data-search-partner="seller"/);
assert.match(html,/data-search-partner="carrier"/);
assert.match(html,/data-search-partner="buyer"/);
assert.match(js,/rpc\/authorize_organization_l3_authority/);
assert.match(js,/rpc\/list_organization_authority_candidates/);
assert.match(js,/rpc\/search_operation_partner_organizations/);
assert.match(js,/rpc\/transition_operation/);
assert.match(js,/No se ha concedido administración de plataforma/);

console.log('Company authority and approved partner search contract: PASS');
