import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const migrationsDir = 'supabase/migrations';
const candidates = fs.readdirSync(migrationsDir)
  .filter((name) => name.endsWith('.sql') && /secure_definer_api_boundary/i.test(name));

assert.equal(
  candidates.length,
  1,
  'expected exactly one additive secure_definer_api_boundary migration'
);

const sql = fs.readFileSync(path.join(migrationsDir, candidates[0]), 'utf8');
const normalized = sql.toLowerCase();

const expectedFunctions = [
  'accept_operation_invitation',
  'authorize_organization_admin',
  'authorize_organization_l3',
  'authorize_organization_l3_authority',
  'authorize_platform_admin',
  'authorize_platform_team_role',
  'create_operation_draft',
  'create_solo_first_operation_draft',
  'create_synthetic_operation_draft',
  'create_synthetic_part_recovery',
  'delete_logistics_quote',
  'has_solo_first_operation_authority',
  'list_organization_authority_candidates',
  'list_pending_business_registration_requests',
  'list_platform_operations_overview',
  'list_platform_team_candidates',
  'record_inventory_movement',
  'release_inventory_reservation',
  'request_business_registration',
  'reserve_inventory_item',
  'review_business_registration',
  'revoke_organization_l3_authorization',
  'search_operation_partner_organizations',
  'select_logistics_quote',
  'transition_operation',
];

for (const name of expectedFunctions) {
  assert.ok(normalized.includes("'" + name + "'"), name + ' must be in the explicit migration allowlist');
}

assert.match(normalized, /alter function[\s\S]*set schema private/);
assert.match(normalized, /create function public\./);
assert.match(normalized, /security invoker/);
assert.match(normalized, /pg_get_function_arguments/);
assert.match(normalized, /pg_get_function_result/);
assert.ok(normalized.includes('private.%i(%s)'));
assert.ok(normalized.includes('public.%i(%s)'));
assert.match(normalized, /revoke all on function %s from public, anon/);
assert.match(normalized, /grant execute on function %s to authenticated/);
assert.match(normalized, /grant execute on function %s to service_role/);
assert.match(normalized, /service_role_execute/);
assert.match(normalized, /notify pgrst/);
assert.doesNotMatch(normalized, /grant execute on function public\.[^;]+ to anon/);
assert.doesNotMatch(normalized, /alter default privileges/);

const integrationPath = 'tests/security-definer-api-boundary-postgres-integration.sql';
assert.ok(fs.existsSync(integrationPath), 'catalog integration test must verify actual function schemas, modes and grants');

console.log('SECURITY DEFINER API boundary contract: ok');
