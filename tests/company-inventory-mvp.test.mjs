import assert from 'node:assert/strict';
import fs from 'node:fs';

const privateUi = fs.readFileSync('frontend/js/operation-center-private.js', 'utf8');
assert.match(privateUi, /\['manager','admin','ceo'\]\.includes\(m\.member_role\)/,
  'the CEO must see and use the inventory module for their own organization');

const expectedAppliedMigrations = [
  '20260917074223_synthetic_prepilot_operations.sql',
  '20260917074350_optimize_prepilot_rls.sql',
  '20260917122224_architecture_boundaries.sql',
  '20260917122344_architecture_boundaries_hardening.sql',
  '20260917122558_architecture_boundaries_anon_revoke.sql',
  '20260917123141_pilot_access_requests.sql',
  '20260917232700_pilot_security_hardening.sql',
  '20261113212739_company_inventory_mvp.sql',
  '20261113212950_inventory_stock_view_privileges_hardening.sql',
  '20261113213334_inventory_reservation_lock_order_and_view_hardening.sql',
  '20261114004644_guard_operation_incident_resolution.sql',
  '20261114005027_bind_trust_levels_to_shared_privileges.sql'
];
const expectedNewMigrations = [
  '20261114130000_prevent_legacy_participant_claim.sql',
  '20261114150000_authorize_l3_by_company_head_or_zone_manager.sql',
  '20261114170000_bind_ceo_membership_to_l3_authority.sql',
  '20261114180000_revoke_ceo_authority_when_membership_ends.sql',
  '20261114190000_company_data_isolation.sql',
  '20261114200000_index_uncovered_foreign_keys.sql',
  '20261114210000_harden_finance_definer_search_paths.sql',
  '20261114220000_harden_financial_trigger_search_path.sql',
  '20261114230000_index_l3_authority_foreign_keys.sql',
  '20261114240000_create_three_party_operation_draft.sql',
  '20261115000000_owner_membership_access_hardening.sql',
  '20261115010000_make_l3_authorization_retry_idempotent.sql',
  '20261115020000_harden_operation_rpc_idempotency.sql',
  '20261115040000_harden_l3_revocation_and_reservation_retries.sql',
  '20261115050000_harden_logistics_quote_selection.sql',
  '20261115060000_harden_logistics_quote_deletion.sql',
  '20261115070000_minimize_company_verification_column_visibility.sql',
  '20261115080000_authorize_carrier_logistics_quote_submission.sql',
  '20261115090000_precheck_inventory_authorization_before_item_locks.sql',
  '20261115100000_restore_financial_recalculation_triggers.sql',
  '20261202120000_revoke_access_when_organization_suspended.sql',
  '20261203120000_solo_first_guest_collaboration.sql',
  '20261205120000_enforce_server_side_event_integrity.sql',
  '20261206120000_harden_guest_session_writes.sql',
  '20261210120000_ceo_authority_manual_business_registration.sql',
  '20261210130000_create_synthetic_three_party_operation_draft.sql',
  '20261210140000_harden_pilot_access_request_retry.sql',
  '20261210150000_guard_admin_role_assignments.sql',
  '20261210160000_platform_ceo_authority_appointments_and_approved_partner_search.sql',
  '20261211120000_fia_co_platform_company_and_principal_administrator.sql',
  '20261212120000_platform_admin_operations_overview.sql',
  '20261218033409_pilot_temporary_access_grants.sql',
  '20261218142525_pilot_access_scope_and_readmission_hardening.sql',
  '20261218144754_secure_definer_api_boundary.sql'
];
const operationRpcHardening = fs.readFileSync(
  'supabase/migrations/20261115020000_harden_operation_rpc_idempotency.sql', 'utf8'
);
assert.match(operationRpcHardening, /create or replace function public\.accept_operation_invitation[\s\S]*?security definer[\s\S]*?set search_path to ''/i);
assert.match(operationRpcHardening, /create or replace function public\.create_operation_draft[\s\S]*?security definer[\s\S]*?set search_path to ''/i);
assert.match(operationRpcHardening, /create or replace function public\.create_synthetic_part_recovery[\s\S]*?security definer[\s\S]*?set search_path to ''/i);
assert.match(operationRpcHardening, /request_key is null/i);
assert.match(operationRpcHardening, /IDEMPOTENCY_KEY_REUSED/i);
assert.match(operationRpcHardening, /pg_advisory_xact_lock/i);
assert.match(operationRpcHardening, /recovery\.created/i);
assert.match(operationRpcHardening, /recovery\.linked/i);
assert.match(operationRpcHardening, /three_distinct_synthetic_organizations_required/i);

assert.match(operationRpcHardening, /if not private\.can_access_operation\(target_operation\)[\s\S]*?select \* into current_row[\s\S]*?for update/i,
  'operation access must be checked before locking the operation row');

assert.match(operationRpcHardening, /if not exists \([\s\S]*?op\.operation_id=target_operation[\s\S]*?om\.user_id=caller[\s\S]*?perform 1 from public\.operations[\s\S]*?for update/i,
  'invitation membership must be checked before locking the operation row');
assert.match(operationRpcHardening, /if not private\.can_manage_operation\(target_parent\)[\s\S]*?select o\.\* into parent[\s\S]*?for update/i,
  'synthetic recovery management must be checked before locking the parent');

const quoteSelectionHardening = fs.readFileSync(
  'supabase/migrations/20261115050000_harden_logistics_quote_selection.sql', 'utf8'
);
assert.match(quoteSelectionHardening, /if not private\.can_manage_operation\(target_operation\)[\s\S]*?select o\.id into locked_operation[\s\S]*?for update/i,
  'quote selection management must be checked before locking the operation');

const l3RevocationHardening = fs.readFileSync(
  'supabase/migrations/20261115040000_harden_l3_revocation_and_reservation_retries.sql', 'utf8'
);
assert.match(l3RevocationHardening, /if not exists \([\s\S]*?om\.organization_id=target_organization[\s\S]*?om\.status='active'[\s\S]*?select o\.status into org_status[\s\S]*?for update/i,
  'L3 revocation membership must be checked before locking the organization');

const l3AuthorizationHardening = fs.readFileSync(
  'supabase/migrations/20261115010000_make_l3_authorization_retry_idempotent.sql', 'utf8'
);
assert.match(l3AuthorizationHardening, /if not exists \([\s\S]*?om\.organization_id=target_organization[\s\S]*?om\.status='active'[\s\S]*?select o\.status into org_status[\s\S]*?for update/i,
  'L3 authorization membership must be checked before locking the organization');
assert.match(l3AuthorizationHardening, /for update;[\s\S]*?if not exists \([\s\S]*?om\.organization_id=target_organization[\s\S]*?om\.status='active'/i,
  'L3 authorization membership must be rechecked after locking the organization');

const inventoryLockHardening = fs.readFileSync(
  'supabase/migrations/20261115090000_precheck_inventory_authorization_before_item_locks.sql', 'utf8'
);
assert.match(inventoryLockHardening, /select \* into item_row[\s\S]*?private\.is_inventory_manager[\s\S]*?select \* into item_row[\s\S]*?for update/i);



const postgresIntegration = fs.readFileSync('tests/three-company-from-zero-postgres-integration.sql', 'utf8');
assert.ok(postgresIntegration.includes('DRAFT_IDEMPOTENCY_REPLAY_RETURNED_DIFFERENT_OPERATION'),
  'three-company integration must verify draft retries return the original operation');
assert.ok(postgresIntegration.includes('DRAFT_IDEMPOTENCY_REPLAY_DUPLICATED_AUDIT_EVENT'),
  'three-company integration must verify draft retries do not duplicate audit events');
assert.ok(postgresIntegration.includes('DRAFT_IDEMPOTENCY_KEY_REUSE_ACCEPTED'),
  'three-company integration must reject a different payload with the same request key');
assert.match(postgresIntegration, /create_operation_draft\([\s\S]*?Entrega de pieza industrial — ensayo integral CI[\s\S]*?81000000-0000-0000-0000-000000000001/i,
  'draft idempotency must be exercised by the three-company PostgreSQL integration');

assert.match(operationRpcHardening, /create or replace function public\.create_synthetic_part_recovery[\s\S]*?IDEMPOTENCY_KEY_REUSED[\s\S]*?recovery\.created[\s\S]*?recovery\.linked/i,
  'synthetic recovery must enforce idempotency and audit-link integrity in the server migration');

const l3AndReservationHardening = fs.readFileSync(
  'supabase/migrations/20261115040000_harden_l3_revocation_and_reservation_retries.sql', 'utf8'
);
assert.match(l3AndReservationHardening, /create or replace function public\.revoke_organization_l3_authorization[\s\S]*?authority_verification_id is distinct from authority\.id/i);
assert.match(l3AndReservationHardening, /create or replace function public\.release_inventory_reservation[\s\S]*?reservation_row\.status=final_status[\s\S]*?return reservation_row/i);
assert.match(l3AndReservationHardening, /select \* into item_row[\s\S]*?for update;[\s\S]*?private\.is_inventory_manager\(expected_org_id\)[\s\S]*?select \* into reservation_row[\s\S]*?for update/i,
  'reservation closure must recheck inventory authorization after locking the item');

const logisticsQuoteDeletion = fs.readFileSync(
  'supabase/migrations/20261115060000_harden_logistics_quote_deletion.sql', 'utf8'
);
assert.match(logisticsQuoteDeletion, /create or replace function public\.delete_logistics_quote[\s\S]*?security definer[\s\S]*?set search_path = ''/i);
assert.match(logisticsQuoteDeletion, /pg_advisory_xact_lock/i);
assert.match(logisticsQuoteDeletion, /select q\.operation_id into target_operation[\s\S]*?private\.can_manage_operation\(target_operation\)[\s\S]*?pg_catalog\.pg_advisory_xact_lock/i,
  'quote deletion must reject unauthorized callers before acquiring the request-key lock');
assert.match(logisticsQuoteDeletion, /pg_catalog\.pg_advisory_xact_lock[\s\S]*?select count\(\*\) into prior_count[\s\S]*?if prior_count > 0/i,
  'quote deletion must recheck idempotency after acquiring the request-key lock');
assert.match(logisticsQuoteDeletion, /QUOTE_SELECTED_CANNOT_DELETE/i);
assert.match(logisticsQuoteDeletion, /revoke delete on public\.logistics_quotes from public, anon, authenticated/i);

const verificationVisibility = fs.readFileSync(
  'supabase/migrations/20261115070000_minimize_company_verification_column_visibility.sql', 'utf8'
);
assert.match(verificationVisibility, /revoke select on public\.organization_verifications\s+from public, anon, authenticated/i);
assert.match(verificationVisibility, /revoke select on public\.organization_provider_qualifications\s+from public, anon, authenticated/i);
assert.ok(verificationVisibility.includes('revoke select (tax_id_last4, evidence_ref, verified_by)'));
assert.ok(verificationVisibility.includes('revoke select (evidence_ref, verified_by)'));
assert.doesNotMatch(verificationVisibility, /grant select\s*\([^)]*\b(?:tax_id_last4|evidence_ref|verified_by)\b[^)]*\)/i);
assert.match(verificationVisibility, /grant select \([\s\S]*?verification_status[\s\S]*?\) on public\.organization_verifications to authenticated/i);
assert.match(verificationVisibility, /grant select \([\s\S]*?qualification_status[\s\S]*?\) on public\.organization_provider_qualifications to authenticated/i);
assert.doesNotMatch(verificationVisibility, /revoke[^;]*service_role/i, 'trusted service-role grants must remain untouched');

const carrierQuoteAuthorization = fs.readFileSync(
  'supabase/migrations/20261115080000_authorize_carrier_logistics_quote_submission.sql', 'utf8'
);
assert.match(carrierQuoteAuthorization, /create or replace function private\.can_submit_logistics_quote[\s\S]*?security definer[\s\S]*?set search_path = ''/i);
assert.match(carrierQuoteAuthorization, /participant_role = 'carrier'[\s\S]*?op\.status = 'accepted'[\s\S]*?op\.accepted_by = \(select auth\.uid\(\)\)/i);
assert.match(carrierQuoteAuthorization, /om\.status = 'active'[\s\S]*?org\.status = 'active'/i);
assert.match(carrierQuoteAuthorization, /drop policy if exists logistics_quotes_creator_insert[\s\S]*?create policy logistics_quotes_carrier_submit/i);
assert.match(carrierQuoteAuthorization, /created_by = \(select auth\.uid\(\)\)[\s\S]*?status = 'offered'[\s\S]*?private\.can_submit_logistics_quote/i);
assert.match(carrierQuoteAuthorization, /revoke all on function private\.can_submit_logistics_quote\(uuid, uuid\)[\s\S]*?from public, anon, authenticated/i);

const privateHtml = fs.readFileSync('frontend/operation-center-private.html', 'utf8');
assert.match(privateHtml, /form class="quote-submit" data-quote-submit hidden/);
assert.match(privateHtml, /name="amount" type="number" min="0\.01" step="0\.01"/);
assert.match(privateUi, /function eligibleCarrier\(\)[\s\S]*?participant_role==='carrier'[\s\S]*?status==='accepted'/);
assert.match(privateUi, /participant_role==='carrier'[\s\S]*?status==='accepted'[\s\S]*?accepted_by===state\.user\?\.id/,
  'only the user who accepted the carrier invitation should see quote submission');
assert.match(privateUi, /operation_participants\?select=id,organization_id,participant_role,status,accepted_by,responsibility/,
  'the UI must load the accepted-by identity for client-side action gating');
assert.match(privateUi, /function renderQuoteSubmission\(\)[\s\S]*?\['invited','accepted'\]/);
assert.match(privateUi, /async function submitLogisticsQuote\([\s\S]*?getPendingRequestKey\('logistics_quote_submission'[\s\S]*?on_conflict=id[\s\S]*?IDEMPOTENCY_KEY_REUSED/);
assert.match(privateUi, /provider_organization_id:carrier\.organization_id[\s\S]*?created_by:state\.user\.id/);

const expectedBaselineFiles = [
  '20260916112600_initial_multi_tenant_operations.sql',
  '20260916113200_server_validated_transitions.sql'
];
const availableMigrationFiles = fs.readdirSync('supabase/migrations').filter(file => file.endsWith('.sql')).sort();
const availableBaselineFiles = fs.readdirSync('supabase/baseline').filter(file => file.endsWith('.sql')).sort();
assert.deepEqual(availableBaselineFiles, expectedBaselineFiles,
  'Historical bootstrap SQL must remain outside the executable Supabase migration directory');
assert.deepEqual(availableMigrationFiles, [...expectedAppliedMigrations, ...expectedNewMigrations].sort(),
  'Tracked migrations must match the remote history plus the additive migrations');
assert.deepEqual([...expectedAppliedMigrations].sort(), expectedAppliedMigrations,
  'Applied migration versions must remain chronological');

const eventIntegrityHardening = fs.readFileSync(
  'supabase/migrations/20261205120000_enforce_server_side_event_integrity.sql', 'utf8'
);
assert.ok(eventIntegrityHardening.includes('create or replace function private.guard_operation_incident_insert()'));
assert.ok(eventIntegrityHardening.includes('security invoker'));
assert.ok(eventIntegrityHardening.includes("new.status := 'open';"));
assert.ok(eventIntegrityHardening.includes('new.resolved_by := null;'));
assert.ok(eventIntegrityHardening.includes('new.resolved_at := null;'));
assert.ok(eventIntegrityHardening.includes('new.resolution_note := null;'));
assert.ok(eventIntegrityHardening.includes('create or replace function private.guard_operation_confirmation_insert()'));
assert.ok(eventIntegrityHardening.includes('new.confirmed_by := caller;'));
assert.ok(eventIntegrityHardening.includes('new.confirmed_at := pg_catalog.statement_timestamp();'));
assert.ok(eventIntegrityHardening.includes('revoke update, delete on public.operation_confirmations'));

const organizationSuspensionHardening = fs.readFileSync(
  'supabase/migrations/20261202120000_revoke_access_when_organization_suspended.sql', 'utf8'
);
assert.match(organizationSuspensionHardening, /create or replace function private\.is_org_member[\s\S]*?org\.status = 'active'[\s\S]*?create or replace function private\.can_access_operation/i,
  'organization-scoped reads must require an active organization');
assert.match(organizationSuspensionHardening, /create or replace function private\.is_inventory_manager[\s\S]*?org\.status = 'active'[\s\S]*?create or replace function private\.organization_has_trust_level/i,
  'inventory management must require an active organization');
assert.match(organizationSuspensionHardening, /create or replace function private\.organization_has_trust_level[\s\S]*?org\.status='active'[\s\S]*?create or replace function private\.has_operation_role/i,
  'shared trust must require an active organization');
assert.match(organizationSuspensionHardening, /create or replace function private\.has_operation_role[\s\S]*?org\.status = 'active'[\s\S]*?create or replace function private\.is_org_member/i,
  'operational role authorization must require an active organization');
assert.match(organizationSuspensionHardening, /create or replace function private\.can_access_operation[\s\S]*?join public\.organizations org[\s\S]*?org\.status = 'active'[\s\S]*?create or replace function private\.can_manage_operation/i,
  'operation reads must require an active owner or participant organization');
assert.match(organizationSuspensionHardening, /create or replace function private\.can_manage_operation[\s\S]*?org\.status = 'active'[\s\S]*?create or replace function private\.is_org_finance_manager/i,
  'operation management must require an active owner organization');
assert.match(organizationSuspensionHardening, /create or replace function private\.is_org_finance_manager[\s\S]*?org\.status = 'active'[\s\S]*?om\.member_role in \('admin','ceo'\)/i,
  'finance access must require an active organization and active finance manager');
assert.match(organizationSuspensionHardening, /revoke all on function public\.transition_operation\(uuid,text,integer,uuid\)[\s\S]*?from public, anon[\s\S]*?grant execute on function public\.transition_operation\(uuid,text,integer,uuid\)[\s\S]*?to authenticated/i,
  'transition_operation must be executable only by authenticated clients');
assert.match(organizationSuspensionHardening, /create or replace function public\.accept_operation_invitation[\s\S]*?org\.status = 'active'[\s\S]*?for share of org[\s\S]*?for update of op/i,
  'invitation acceptance must revalidate and lock the active participant organization');

const migration = fs.readFileSync(
  'supabase/migrations/20261113212739_company_inventory_mvp.sql', 'utf8'
);
for (const table of ['inventory_items','inventory_movements','inventory_reservations']) {
  assert.match(migration, new RegExp('create table public\.' + table, 'i'));
  assert.match(migration, new RegExp('alter table public\.' + table + ' enable row level security', 'i'));
  assert.match(migration, new RegExp('revoke all on public\.inventory_items, public\.inventory_movements, public\.inventory_reservations from anon, authenticated', 'i'));
}
assert.match(migration, /private\.is_org_member\(organization_id\)/);
assert.match(migration, /private\.is_inventory_manager\(organization_id\)/);
assert.match(migration, /for update\s*;/i, 'stock-sensitive operations lock the item row');
assert.match(migration, /INSUFFICIENT_AVAILABLE_STOCK/);
assert.match(migration, /unique \(organization_id, request_key\)/);
assert.match(migration, /record_inventory_movement/);
assert.match(migration, /reserve_inventory_item/);
assert.match(migration, /release_inventory_reservation/);
assert.match(migration, /revoke all on function public\.record_inventory_movement[^;]+ from public, anon/i);
assert.doesNotMatch(migration, /grant (?:insert|update|delete).*inventory_movements to authenticated/i);
assert.doesNotMatch(migration, /grant (?:insert|update|delete).*inventory_reservations to authenticated/i);

const viewHardening = fs.readFileSync(
  'supabase/migrations/20261113212950_inventory_stock_view_privileges_hardening.sql', 'utf8'
);
assert.match(viewHardening, /alter view public\.inventory_stock set \(security_invoker = true\)/i);
assert.match(viewHardening, /revoke all on public\.inventory_stock from public, anon/i);
assert.match(viewHardening, /grant select on public\.inventory_stock to authenticated/i);


const financeHardening = fs.readFileSync(
  'supabase/migrations/20261114210000_harden_finance_definer_search_paths.sql', 'utf8'
);
assert.match(financeHardening, /alter function private\.is_org_finance_manager\(uuid\) set search_path = ''/i);
assert.match(financeHardening, /alter function private\.enforce_cost_item_company\(\) set search_path = ''/i);
assert.match(financeHardening, /alter function private\.recalculate_operation_margin\(uuid\) set search_path = ''/i);
assert.match(financeHardening, /alter view public\.operation_audit_timeline set \(security_invoker = true\)/i);
const financeTriggerHardening = fs.readFileSync(
  'supabase/migrations/20261114220000_harden_financial_trigger_search_path.sql', 'utf8'
);
assert.match(financeTriggerHardening, /alter function private\.after_financial_change\(\) set search_path = ''/i);


const companyIsolation = fs.readFileSync(
  'supabase/migrations/20261114190000_company_data_isolation.sql', 'utf8'
);
assert.match(companyIsolation, /current_setting\('fia_co\.migration_mode', true\) = 'company_data_isolation'/i,
  'historical backfill must not append audit rows with a null auth.uid()');
assert.match(companyIsolation, /set_config\('fia_co\.migration_mode', 'company_data_isolation', true\)/i,
  'audit suppression must be transaction-local and scoped to the backfill');
assert.match(companyIsolation, /set_config\('fia_co\.migration_mode', 'off', true\)/i,
  'normal trigger behavior must be restored immediately after backfill');
assert.match(companyIsolation, /rebuild_financial_summaries/i,
  'financial summaries must be rebuilt explicitly after the historical backfill');

const threePartyCreation = fs.readFileSync(
  'supabase/migrations/20261114240000_create_three_party_operation_draft.sql', 'utf8'
);
assert.match(threePartyCreation, /language plpgsql\s+security definer\s+set search_path = ''/i);
assert.match(threePartyCreation, /three_distinct_organizations_required/i);
assert.match(threePartyCreation, /all_three_real_organizations_must_be_active/i);
assert.match(threePartyCreation, /active_owner_organization_membership_required/i);
assert.match(threePartyCreation, /grant execute on function public\.create_operation_draft[^;]+ to authenticated/i);
assert.match(threePartyCreation, /revoke all on function public\.create_operation_draft[^;]+ from public, anon/i);
assert.match(threePartyCreation, /private\.append_operation_audit/i);
assert.doesNotMatch(threePartyCreation, /grant execute[^;]+ to anon/i);


const ownerMembershipHardening = fs.readFileSync(
  'supabase/migrations/20261115000000_owner_membership_access_hardening.sql', 'utf8'
);
assert.match(ownerMembershipHardening, /create or replace function private\.can_access_operation[\s\S]*?join public\.organization_members om[\s\S]*?om\.organization_id = o\.owner_organization_id[\s\S]*?om\.status = 'active'/i,
  'creator access must require active membership in the owning organization');
assert.match(ownerMembershipHardening, /create or replace function private\.can_manage_operation[\s\S]*?join public\.organization_members om[\s\S]*?om\.organization_id = o\.owner_organization_id[\s\S]*?om\.status = 'active'/i,
  'creator management must require active membership in the owning organization');
for (const signature of [
  'private.after_confirmation_insert()',
  'private.after_incident_change()',
  'private.after_participant_acceptance()',
  'private.append_operation_audit(uuid,text,uuid,jsonb,uuid)',
  'private.enqueue_operation_notice(uuid,text,text)',
  'private.is_org_member(uuid)',
  'private.validate_evidence_role()'
]) {
  assert.ok(ownerMembershipHardening.includes(`alter function ${signature} set search_path = ''`),
    `SECURITY DEFINER search_path must be hardened for ${signature}`);
}
assert.ok(ownerMembershipHardening.includes('drop policy if exists operations_creator_draft_update on public.operations;'));
assert.ok((ownerMembershipHardening.match(/and om\.status = 'active'/g) || []).length >= 4,
  'creator access, management and draft UPDATE paths must require active owner membership');
assert.match(ownerMembershipHardening, /revoke all on function private\.can_access_operation\(uuid\) from public, anon/i);
assert.match(ownerMembershipHardening, /revoke all on function private\.can_manage_operation\(uuid\) from public, anon/i);


assert.match(ownerMembershipHardening, /alter default privileges for role postgres\s+revoke execute on functions from public/i,
  'new functions must not inherit PostgreSQL PUBLIC EXECUTE by default');
assert.match(ownerMembershipHardening, /alter default privileges for role postgres in schema public\s+revoke execute on functions from anon, authenticated/i,
  'new public functions must not inherit Supabase client EXECUTE grants');
assert.ok(postgresIntegration.includes('UNSAFE_GLOBAL_FUNCTION_DEFAULT_PUBLIC_EXECUTE_REMAINS'));
assert.ok(postgresIntegration.includes('UNSAFE_PUBLIC_FUNCTION_DEFAULT_CLIENT_EXECUTE_REMAINS'));

const privateOperationCenterJs = fs.readFileSync('frontend/js/operation-center-private.js', 'utf8');
assert.ok(privateOperationCenterJs.includes("ui.password.value='';saveSession(payload)"));
assert.ok(privateOperationCenterJs.includes("ui.registerPassword.value='';if(payload?.access_token)"), 'the account password field must clear immediately after signup');
assert.ok(privateOperationCenterJs.includes('async function refreshSession()'));
assert.ok(privateOperationCenterJs.includes('Promise.allSettled(['));
assert.ok(privateOperationCenterJs.includes("if(error.status!==401||!state.refreshToken)throw error;"));
assert.ok(privateOperationCenterJs.includes("error.code==='SESSION_REFRESH_FAILED'"));
assert.ok(privateOperationCenterJs.includes('remoteRequest=hasSession?supabase.signOut():null'), 'logout must start the shared Supabase client signOut request before clearing local credentials');
assert.match(privateOperationCenterJs, /async function logout\(\)[\s\S]*?remoteRequest=hasSession\?supabase\.signOut\(\):null;[\s\S]*?clearSession\(\);[\s\S]*?await remoteRequest[\s\S]*?catch\{setMessage\(/,
  'the local session must clear immediately while the remote revocation result is reported separately');
assert.doesNotMatch(privateOperationCenterJs, /if\(token\)fetch\(/,
  'logout must not bypass the shared Supabase browser client');
assert.ok(privateOperationCenterJs.includes("finance?money(finance.amount_cents):'Solo visible para la empresa titular'"));
assert.match(privateOperationCenterJs, /operations\?select=id,reference,title,status,version,operation_type/);
assert.doesNotMatch(privateOperationCenterJs, /operations\?select=[^'\u0060]*amount_cents/,
  'the general operations listing must not expose transaction amounts');

assert.ok(ownerMembershipHardening.includes('revoke select (amount_cents, currency) on public.operations from anon, authenticated;'));
assert.ok(ownerMembershipHardening.includes('drop policy if exists organizations_visible_select on public.organizations;'));
const privateOperationCenterHtml = fs.readFileSync('frontend/operation-center-private.html', 'utf8');
assert.match(privateOperationCenterHtml, /connect-src https:\/\/fsqekjbjmewzdozwvqgt\.supabase\.co/i);
assert.match(privateOperationCenterHtml, /data-login-form/);
assert.match(privateOperationCenterHtml, /data-register-form/);
assert.match(privateOperationCenterHtml, /data-business-registration-form/);
assert.match(privateOperationCenterHtml, /data-real-operation-create-form/);
assert.match(privateOperationCenterHtml, /data-platform-operations-panel/);
assert.match(privateOperationCenterJs, /search_operation_partner_organizations/);
assert.match(privateOperationCenterJs, /api\('\/rest\/v1\/rpc\/create_operation_draft'/);
assert.match(privateOperationCenterJs, /new Set\(\[seller,carrier,buyer\]\)\.size!==3/);
assert.match(privateOperationCenterJs, /list_platform_operations_overview/);
assert.doesNotMatch(privateOperationCenterJs, /service_role|localStorage/i,
  'the private browser application must not expose service credentials or persist sessions in localStorage');

const publicDemoHtml = fs.readFileSync('frontend/operation-center.html', 'utf8');
assert.match(publicDemoHtml, /connect-src 'none'/i,
  'the public synthetic demo must remain disconnected from the production backend');
assert.doesNotMatch(publicDemoHtml, /data-backend-login|data-backend-results|data-backend-create/);





console.log('company inventory MVP security and migration history contract: ok');
