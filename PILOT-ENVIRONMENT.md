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
- Migration: `supabase/migrations/20261218033409_pilot_temporary_access_grants.sql`
- TEST-only scope activation: `supabase/pilot-test-only/enable_scopes.sql`
- Operational runbook: `docs/pilot/TEMPORARY-ACCESS.md`
- PostgreSQL integration test: `tests/pilot-temporary-access-postgres-integration.sql`

The original migration `20261218033409_pilot_temporary_access_grants.sql` is applied to hosted Supabase TEST (`fsqekjbjmewzdozwvqgt`). The TEST-only activation script was run and verified: exactly three allowlisted synthetic organizations have enabled scopes, with no out-of-scope scope rows. The corrective migration `20261218142525_pilot_access_scope_and_readmission_hardening.sql` is committed only to the isolated remediation branch and has NOT been applied to hosted TEST. Supabase PROD (`etttredbkbcgqwciipls`) has only been inspected; no SQL or migration has been run there. No deployment or merge has been performed.

 
## Verified environment snapshot (2026-12-18)

- TEST project status was verified as `ACTIVE_HEALTHY`.
- Hosted TEST has the original temporary-access migration and exactly three enabled allowlisted scopes.
- Hosted TEST currently has no pilot grants, access events, pending requests, memberships, operations, or Auth users from this implementation.
- PROD was read-only during this work; no production database changes were made.
- The remediation migration is pending review and CI only; it has not been applied to either hosted project.
- PR #1 remains a draft against `pilot/supabase-test`; the remediation work is on a separate branch and has not been merged.
