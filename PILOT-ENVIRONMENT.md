# Pilot environment and provenance

- Source repository: `brunojrsousanunes-gif/FIA-CO`
- Source branch: `fix/fia-co-operational-access-flow`
- Source commit: `9cc50d9257f7e9f4fe145df77a327fdb3ec2c3e2`
- Source tree: `f1b80a3525f5a5d30b5d809d560398627bbe4fb6`
- Base pilot branch: `pilot/supabase-test`
- Current implementation branch: `pilot/temporary-access-grants`
- Supabase environment: TEST only (`fsqekjbjmewzdozwvqgt`)

This branch is an isolated copy for pilot preparation and verification. Do not deploy, merge into a shared branch, or connect it to the production Supabase project without a separate review and explicit authorization. The repository's `main` branch remains the bootstrap branch.


## Temporary access implementation

- Scope: TEST only; three allowlisted synthetic organizations.
- Migration: \`supabase/migrations/20261218031104_pilot_temporary_access_grants.sql\`
- TEST-only scope activation: \`supabase/pilot-test-only/enable_scopes.sql\`
- Operational runbook: \`docs/pilot/TEMPORARY-ACCESS.md\`
- PostgreSQL integration test: \`tests/pilot-temporary-access-postgres-integration.sql\`

The migration and tests are committed to the isolated implementation branch only. The scope activation script has not been run against hosted TEST. No migration has been applied to hosted TEST or PROD, and no deployment or merge has been performed.
