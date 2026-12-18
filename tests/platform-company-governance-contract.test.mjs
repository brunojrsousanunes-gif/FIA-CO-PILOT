import assert from 'node:assert/strict';
import fs from 'node:fs';

const migration=fs.readFileSync(
  'supabase/migrations/20261211120000_fia_co_platform_company_and_principal_administrator.sql',
  'utf8'
);
const html=fs.readFileSync('frontend/operation-center-private.html','utf8');
const frontend=fs.readFileSync('frontend/js/operation-center-private.js','utf8');
const integration=fs.readFileSync(
  'tests/platform-company-governance-postgres-integration.sql',
  'utf8'
);
const operationsIntegration=fs.readFileSync(
  'tests/registration-to-closure-postgres-integration.sql',
  'utf8'
);

assert.match(migration,/create table if not exists private\.platform_company_profile/i);
assert.match(migration,/values \('fia_co','FIA&CO','unverified'\)/i);
assert.match(migration,/legal_form text check \(legal_form is null or legal_form in \('autonomo','sl','other'\)\)/i);
assert.match(migration,/create table if not exists private\.platform_team_memberships/i);
assert.match(migration,/principal_administrator/i);
assert.match(migration,/create unique index if not exists platform_team_one_active_principal_administrator/i);
assert.match(migration,/create table if not exists private\.platform_team_appointment_events/i);
assert.match(migration,/create or replace function public\.authorize_platform_team_role[\s\S]*?private\.is_platform_ceo\(\)/i);
assert.match(migration,/TARGET_USER_VERIFIED_EMAIL_REQUIRED/i);
assert.match(migration,/PLATFORM_PRINCIPAL_ADMINISTRATOR_ALREADY_ASSIGNED/i);
assert.match(migration,/create or replace function private\.guard_platform_team_role_assignment[\s\S]*?PLATFORM_CEO_AUTHORIZATION_REQUIRED_FOR_TEAM_ROLE/i);
assert.match(migration,/revoke all on table private\.platform_company_profile from public,anon,authenticated,service_role/i);
assert.match(migration,/revoke all on table private\.platform_team_memberships from public,anon,authenticated,service_role/i);
assert.match(migration,/revoke all on table private\.platform_team_appointment_events from public,anon,authenticated,service_role/i);
assert.match(migration,/revoke all on function public\.authorize_platform_team_role\(uuid,text,text,text,uuid\)[\s\S]*?from public,anon/i);
assert.match(migration,/create or replace function public\.list_platform_team_candidates[\s\S]*?private\.is_platform_ceo\(\)/i);
assert.match(migration,/revoke all on function public\.list_platform_team_candidates\(\) from public,anon/i);
assert.match(html,/data-platform-team-panel/);
assert.match(html,/Administración interna de FIA&CO/);
assert.match(html,/Estos permisos son internos de la plataforma/);
assert.match(frontend,/list_platform_team_candidates/);
assert.match(frontend,/authorize_platform_team_role/);
assert.match(frontend,/submitPlatformTeamDecision/);
assert.match(frontend,/window\.confirm\(question\)/);
assert.match(frontend,/await loadPlatformTeamCandidates\(\)/);
assert.match(integration,/PLATFORM_PRINCIPAL_ADMINISTRATOR_GRANTED/);
assert.match(integration,/NON_CEO_ASSIGNED_PLATFORM_PRINCIPAL_ADMINISTRATOR/);
assert.match(integration,/SECOND_ACTIVE_PLATFORM_PRINCIPAL_ADMINISTRATOR_ACCEPTED/);
assert.match(integration,/PLATFORM_PRINCIPAL_ADMINISTRATOR_REVOKED/);
assert.match(integration,/PLATFORM_COMPANY_PROFILE_MIXED_WITH_PARTICIPANT_ORGANIZATIONS/);


const overviewMigration=fs.readFileSync(
  'supabase/migrations/20261212120000_platform_admin_operations_overview.sql',
  'utf8'
);
assert.match(overviewMigration,/create or replace function private\.can_view_platform_operations/i);
assert.match(overviewMigration,/m\.role='principal_administrator'[\s\S]*?m\.status='active'/i);
assert.match(overviewMigration,/create or replace function public\.list_platform_operations_overview/i);
assert.match(overviewMigration,/PLATFORM_OPERATIONS_VIEW_REQUIRED/i);
assert.match(overviewMigration,/delivery_confirmed_at/i);
assert.match(overviewMigration,/buyer_receipt_confirmed_at/i);
assert.match(overviewMigration,/open_incident_count/i);
assert.match(overviewMigration,/resolved_incident_count/i);
assert.match(overviewMigration,/blocking_incident_count/i);
assert.match(overviewMigration,/coalesce\(o\.is_synthetic,false\)=false/i);
for(const confidentialField of ['amount_cents','calculated_margin_cents','margin_floor_cents','resolution_note','description','event_data']){
  assert.doesNotMatch(overviewMigration,new RegExp('\\b'+confidentialField+'\\b','i'));
}
assert.match(html,/data-platform-operations-panel/);
assert.match(html,/seguimiento general de operaciones/i);
assert.match(html,/No muestra importes, márgenes, presupuestos, costes/i);
assert.match(frontend,/list_platform_operations_overview/);
assert.match(frontend,/renderPlatformOperationsOverview/);
assert.match(frontend,/loadPlatformOperationsOverview\(\)/);
assert.match(frontend,/delivery_confirmed_at/);
assert.match(frontend,/open_incident_count/);
assert.match(operationsIntegration,/PLATFORM_ADMIN_OVERVIEW_INCOMPLETE/);
assert.match(operationsIntegration,/PLATFORM_ADMIN_DIRECT_OPERATION_READ_WAS_ALLOWED/);
assert.match(operationsIntegration,/PLATFORM_ADMIN_DIRECT_INCIDENT_READ_WAS_ALLOWED/);
assert.match(operationsIntegration,/PLATFORM_ADMIN_DIRECT_COST_READ_WAS_ALLOWED/);
assert.match(operationsIntegration,/PLATFORM_ADMIN_DIRECT_QUOTE_READ_WAS_ALLOWED/);
assert.match(operationsIntegration,/NON_PLATFORM_MEMBER_READ_PLATFORM_OVERVIEW/);

console.log('FIA&CO platform company and principal administrator contract: PASS');
