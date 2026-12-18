# Pilot environment and provenance

- Source repository: `brunojrsousanunes-gif/FIA-CO`
- Source branch: `fix/fia-co-operational-access-flow`
- Source commit: `9cc50d9257f7e9f4fe145df77a327fdb3ec2c3e2`
- Source tree: `f1b80a3525f5a5d30b5d809d560398627bbe4fb6`
- Base pilot branch: `pilot/supabase-test`
- Base implementation branch: `pilot/temporary-access-grants`
- Current corrective branch: `pilot/temporary-access-grants-remediation`
- Supabase environment: TEST only (`fsqekjbjmewzdozwvqgt`)

This branch is an isolated copy for pilot preparation and verification. Do not deploy, merge into a shared branch, or connect it to the production Supabase project without a separate review and explicit authorization. The repository's `main` branch remains the bootstrap branch. Work remains on isolated pilot branches.

## Temporary access implementation

- Scope: TEST only; three allowlisted synthetic organizations.
- Initial migration: `supabase/migrations/20261218033409_pilot_temporary_access_grants.sql`
- Scope/readmission hardening: `supabase/migrations/20261218142525_pilot_access_scope_and_readmission_hardening.sql`
- TEST-only scope activation: `supabase/pilot-test-only/enable_scopes.sql`
- Operational runbook: `docs/pilot/TEMPORARY-ACCESS.md`
- PostgreSQL integration test: `tests/pilot-temporary-access-postgres-integration.sql`

Both the initial temporary-access migration and the readmission/scope hardening migration are applied to hosted Supabase TEST. Exactly three allowlisted synthetic organizations have enabled scopes. No pilot grants, access events, pending requests, memberships, operations, or Auth users have been created.

## SECURITY DEFINER API boundary

- Migration: `supabase/migrations/20261218144754_secure_definer_api_boundary.sql`
- Contract test: `tests/security-definer-api-boundary.test.mjs`
- PostgreSQL integration test: `tests/security-definer-api-boundary-postgres-integration.sql`

The 25 authenticated-callable `SECURITY DEFINER` implementations were moved from `public` to `private`. Their original authorization bodies and `search_path = ''` settings remain intact. Public RPC names and argument/result contracts are preserved through `SECURITY INVOKER` wrappers. Per-function `service_role` execute grants are preserved rather than widened; `anon` and `PUBLIC` execution are revoked from the moved implementations and wrappers.

Hosted TEST verification after applying this migration:
- 0 authenticated-callable `SECURITY DEFINER` functions remain in `public`.
- 25 public `SECURITY INVOKER` wrappers and 25 private `SECURITY DEFINER` implementations exist.
- The PostgreSQL catalog/permission integration test passed against hosted TEST.
- Supabase Security issues: 0 warnings and 0 critical findings returned by the Security issue check.
- CI run `50318810517` passed on PostgreSQL 16 and PostgreSQL 17.6.

**Configuration check still required:** confirm in Supabase Dashboard → Settings → API → Exposed schemas that `private` is not listed. The database tooling used here does not expose that remote Data API setting directly.

## Verified environment snapshot (2026-12-18)

- TEST project status: `ACTIVE_HEALTHY`, PostgreSQL 17.12.
- Enabled pilot scopes: 3.
- Pilot grants/events/pending requests/memberships/operations/Auth users: 0.
- Public authenticated-callable SECURITY DEFINER functions: 0.
- Supabase Security issue check: 0 warnings, 0 critical findings.
- PROD (`etttredbkbcgqwciipls`) has not received SQL or migrations; work remained TEST-only.
- PR #1 remains a draft against `pilot/supabase-test`; this remediation branch has not been merged.
- No deployment or production change has been performed.
