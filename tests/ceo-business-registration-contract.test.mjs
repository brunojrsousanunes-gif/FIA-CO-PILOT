import assert from 'node:assert/strict';
import fs from 'node:fs';

const migration = fs.readFileSync(
  'supabase/migrations/20261210120000_ceo_authority_manual_business_registration.sql',
  'utf8'
);
const integration = fs.readFileSync(
  'tests/ceo-business-registration-postgres-integration.sql',
  'utf8'
);
const privateHtml = fs.readFileSync('frontend/operation-center-private.html', 'utf8');
const privateUi = fs.readFileSync('frontend/js/operation-center-private.js', 'utf8');

assert.match(migration, /create table if not exists private\.platform_authorities/i);
assert.match(migration, /lower\(u\.email\) = 'brunojrsousanunes@gmail\.com'[\s\S]*?u\.email_confirmed_at is not null[\s\S]*?p\.platform_role = 'admin'/i);
assert.match(migration, /create or replace function private\.is_platform_ceo\(\)[\s\S]*?a\.user_id = \(select auth\.uid\(\)\)[\s\S]*?lower\(u\.email\) = a\.email_at_binding[\s\S]*?p\.platform_role = 'admin'/i);
assert.match(migration, /create or replace function public\.request_business_registration[\s\S]*?security definer[\s\S]*?VERIFIED_EMAIL_REQUIRED/i);
assert.match(migration, /create or replace function public\.list_pending_business_registration_requests[\s\S]*?private\.is_platform_ceo\(\)/i);
assert.match(migration, /create or replace function public\.review_business_registration[\s\S]*?private\.is_platform_ceo\(\)/i);
assert.match(migration, /create or replace function public\.authorize_platform_admin[\s\S]*?private\.is_platform_ceo\(\)/i);
assert.match(migration, /create or replace function public\.authorize_organization_admin[\s\S]*?private\.is_platform_ceo\(\)/i);
assert.match(migration, /insert into public\.organization_members[\s\S]*?member_role,status[\s\S]*?'member','active'/i);
assert.doesNotMatch(
  migration.match(/create or replace function public\.review_business_registration[\s\S]*?\$function\$;/i)?.[0] ?? '',
  /'admin'|'ceo'|'manager'/i,
  'company approval must never assign an elevated membership role'
);
assert.match(migration, /revoke all on table public\.business_registration_requests from public, anon, authenticated/i);
assert.match(migration, /revoke all on table private\.platform_authorities from public, anon, authenticated, service_role/i);
assert.match(migration, /revoke all on table private\.business_registration_events from public, anon, authenticated, service_role/i);
assert.match(migration, /revoke all on function public\.authorize_platform_admin\(uuid,text,uuid\) from public, anon/i);
assert.match(migration, /revoke all on function public\.authorize_organization_admin\(uuid,uuid,text,uuid\) from public, anon/i);
assert.match(privateHtml, /data-business-registration-form/);
assert.match(privateHtml, /data-ceo-business-queue/);
assert.match(privateUi, /rpc\/request_business_registration/);
assert.match(privateUi, /rpc\/list_pending_business_registration_requests/);
assert.match(privateUi, /rpc\/review_business_registration/);
assert.match(privateUi, /La aprobación solo creará participación básica, nunca administración/);
assert.match(integration, /NON_CEO_ADMIN_APPROVED_BUSINESS/);
assert.match(integration, /BUSINESS_APPROVAL_GRANTED_ELEVATED_ROLE/);
assert.match(integration, /CEO_EMAIL_CHANGE_DID_NOT_REVOKE_AUTHORITY/);
assert.match(integration, /UNVERIFIED_CEO_EMAIL_ACCEPTED/);

console.log('CEO authority and manual business registration contract: PASS');
