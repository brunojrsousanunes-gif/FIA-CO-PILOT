import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const migrationsDir = 'supabase/migrations';
const candidates = fs.readdirSync(migrationsDir)
  .filter((name) => name.endsWith('.sql') && /pilot_temporary_access_grants/i.test(name));

assert.equal(
  candidates.length,
  1,
  'expected exactly one versioned pilot_temporary_access_grants migration'
);

const sql = fs.readFileSync(path.join(migrationsDir, candidates[0]), 'utf8');
const normalized = sql.toLowerCase();
const scopeSetup = fs.readFileSync('supabase/pilot-test-only/enable_scopes.sql', 'utf8').toLowerCase();

for (const table of ['pilot_access_scopes', 'pilot_access_grants', 'pilot_access_events']) {
  assert.ok(normalized.includes('create table private.' + table), table + ' must live in private schema');
  assert.ok(normalized.includes('alter table private.' + table + ' enable row level security'), table + ' must enable RLS');
}

assert.match(normalized, /create or replace function private\.has_active_pilot_access\(target_organization uuid\)/);
assert.match(normalized, /auth\.uid\(\)/);
assert.match(normalized, /email_confirmed_at is not null/);
assert.match(normalized, /expires_at > statement_timestamp\(\)/);
assert.match(normalized, /revoked_at is null/);
assert.match(normalized, /is_enabled/);

for (const name of ['approve_pilot_access_request', 'revoke_pilot_access', 'record_expired_pilot_access']) {
  assert.ok(normalized.includes('create or replace function private.' + name + '('), name + ' must exist');
  assert.ok(normalized.includes('revoke all on function private.' + name + '('), name + ' must revoke default PUBLIC execution');
}

assert.match(normalized, /revoke all on function private\.has_active_pilot_access\(uuid\) from public,\s*anon/);
assert.match(normalized, /revoke all on function private\.approve_pilot_access_request\([^;]+ from public,\s*anon,\s*authenticated/);
assert.match(normalized, /revoke all on function private\.revoke_pilot_access\([^;]+ from public,\s*anon,\s*authenticated/);
assert.match(normalized, /revoke all on function private\.record_expired_pilot_access\(\) from public,\s*anon,\s*authenticated/);
assert.match(normalized, /grant execute on function private\.has_active_pilot_access\(uuid\) to authenticated/);

assert.match(normalized, /insert into public\.organization_members[\s\S]*?'member'/);
assert.match(normalized, /create or replace function private\.can_access_operation\(target_operation uuid\)/);
assert.match(normalized, /create or replace function private\.can_manage_operation\(target_operation uuid\)/);
assert.match(normalized, /create or replace function private\.has_operation_role\(target_operation uuid, target_role text\)[\s\S]*?private\.is_org_member\(op\.organization_id\)[\s\S]*?private\.organization_has_trust_level\(op\.organization_id,'l3_shared'\)/);
assert.match(normalized, /private\.has_active_pilot_access\(/);
assert.match(normalized, /create or replace function private\.validate_evidence_role\(/);
assert.match(normalized, /create or replace function public\.accept_operation_invitation\(/);
assert.match(normalized, /create or replace function public\.create_synthetic_operation_draft\(/);
assert.doesNotMatch(normalized, /member_role in \('ceo','admin','manager'\)/);

assert.match(scopeSetup, /pilot_access_scopes/);
for (const id of [
  'e16f04b6-333c-47c7-971f-188d1a3867ee',
  'd53194d1-cf4b-4942-b57e-3a835df350a8',
  '8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6',
]) assert.ok(scopeSetup.includes(id), 'TEST allowlist must include approved organization ' + id);
assert.match(scopeSetup, /is_synthetic\s*=\s*true/);
assert.match(scopeSetup, /status\s*=\s*'active'/);
assert.match(scopeSetup, /raise exception/);

assert.doesNotMatch(normalized, /insert into auth\.(users|identities)/);
assert.doesNotMatch(normalized, /service_role|sb_secret_/);
assert.doesNotMatch(normalized, /brunojrsousanunes|@gmail\.com/i);


const remediationPath = path.join(migrationsDir, '20261218040000_pilot_access_scope_and_readmission_hardening.sql');
assert.ok(fs.existsSync(remediationPath), 'remediation migration must be additive; never rewrite the applied migration');
const remediation = fs.readFileSync(remediationPath, 'utf8').toLowerCase();
assert.match(remediation, /drop policy if exists pilot_access_requests_self_insert/);
assert.match(remediation, /create or replace function private\\.is_enabled_pilot_scope\\(target_organization uuid\\)[\\s\\S]*pilot_access_scopes[\\s\\S]*is_enabled/);
assert.match(remediation, /create policy pilot_access_requests_self_insert[\\s\\S]*private\\.is_enabled_pilot_scope\\(organization_id\\)/);
assert.match(remediation, /create or replace function private\\.request_pilot_access[\\s\\S]*private\\.is_enabled_pilot_scope\\(target_org\\)/);
assert.match(remediation, /update public\\.organization_members[\\s\\S]*set status = 'active'[\\s\\S]*member_role = 'member'[\\s\\S]*status = 'revoked'/);
assert.doesNotMatch(remediation, /insert into auth\\.(users|identities)/);

console.log('pilot temporary access grants contract: ok');
