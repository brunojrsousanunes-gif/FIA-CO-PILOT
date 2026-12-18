# Temporary access for the FIA&CO TEST pilot

## Status and boundaries

This mechanism is limited to the isolated pilot and the three synthetic TEST organizations:

- Recalvo — `e16f04b6-333c-47c7-971f-188d1a3867ee`
- Agrícola Moreno — `d53194d1-cf4b-4942-b57e-3a835df350a8`
- Nariño — `8ee8d500-da1b-4ab0-abf2-941d8bd6f1d6`

The database migration hard-codes this allowlist in a CHECK constraint. The TEST setup script additionally verifies that all three rows exist, are active, and have `is_synthetic = true`. It fails closed if any check is not satisfied. The request RLS policy and the SECURITY DEFINER request helper both verify that the organization has an enabled scope; the RPC cannot bypass the allowlist.

Do not run the setup script in PROD. The migration itself creates the private access model but does not enable any organization scope. No hosted Supabase project is changed by CI.

## Access model

1. A user submits the existing pilot access request.
2. A database operator reviews the request in the TEST SQL Editor and grants access for a maximum of 14 days.
3. The grant creates an ordinary `organization_members.member_role = 'member'` membership. It does not assign CEO, admin, or manager authority.
4. Every authorization decision derives the user from `auth.uid()`; the access-check function accepts only an organization ID, never a caller-supplied user ID.
5. The check requires a verified Auth email, an enabled scope, an active synthetic organization, an active ordinary membership, and a grant that is not expired or revoked.
6. Revocation immediately denies access. Expiry is enforced by the access predicate even before the audit/cleanup function is run.
7. After revocation or expiry, the user may submit a new request. A database operator must approve that new request; the approval creates a new grant and a new `granted` event.
8. Approval may reactivate only the existing `member` membership row when it is `revoked` and a prior terminal pilot grant exists. It never reactivates a manager/admin membership and never inserts a duplicate membership row.
9. If a prior grant has expired but the expiry recorder has not yet run, a subsequent approval finalizes that old grant and records its `expired` event before reactivating the membership.

The private tables have RLS enabled and no client table privileges. Approval, revocation, and expiry recording are invoker functions restricted to the `postgres` database operator. There is no scheduled job; expiry is evaluated on every access check and recorded manually.

## TEST-only activation

After the migration has been reviewed and applied to TEST, run this script in the TEST SQL Editor as `postgres`:

```sql
-- Run the checked-in script:
-- supabase/pilot-test-only/enable_scopes.sql
```

The script is intentionally separate from the migration. It enables only the three allowlisted synthetic organizations and raises an exception if the environment does not contain the expected records.

## Grant approval

Use the request UUID from the pending pilot access request. Set an expiry no more than 14 days from the approval statement and use a new UUID as the idempotency key:

```sql
select private.approve_pilot_access_request(
  '<pilot_access_request_uuid>'::uuid,
  statement_timestamp() + interval '7 days',
  '<new_request_key_uuid>'::uuid
);
```

The returned UUID is the grant ID. Repeating the exact same request with the same request key and expiry returns the existing grant. A different key or expiry for an already granted request is rejected.

System approval is recorded as `approval_source = 'database_operator'` with no fabricated human reviewer identity. The grant and its audit event record the database role that performed the action.

## Revocation

```sql
select private.revoke_pilot_access(
  '<grant_uuid>'::uuid,
  'Reason for revocation',
  '<new_request_key_uuid>'::uuid
);
```

Revocation records the operator role, timestamp, reason, and audit event, and changes the pilot-created ordinary membership to `revoked` when no other active grant exists.

## Expiry audit

Run periodically from the TEST SQL Editor as `postgres`:

```sql
select private.record_expired_pilot_access();
```

The function records each newly expired grant and revokes its pilot-created membership when no other active grant exists. No cron or recurring paid service is required.

## Verification

The CI clean-room PostgreSQL test covers:

- verified-email requirement and ordinary member role;
- organization-scoped grants and idempotent approval;
- synthetic operation creation and invitation acceptance;
- role-bound evidence upload and rejection of the wrong participant role;
- immediate revocation and operation-access denial;
- immediate access denial after `expires_at` and before expiry recording;
- expiry recording and membership revocation;
- readmission after revocation and expiry, preserving prior grants/events and reusing exactly one ordinary membership row;
- rejection of requests to disabled scopes through both direct RLS insertion and the SECURITY DEFINER RPC.

CI uses a disposable PostgreSQL database and synthetic fixtures. Passing CI does not apply the migration to hosted TEST or PROD.

## Explicitly out of scope

- Any production organization or production Auth user.
- Direct writes to `auth.users` or `auth.identities` by this feature.
- CEO, admin, manager, L3, or platform authority assignment.
- Automatic scheduled expiry processing.
- Applying the migration to a hosted project, deployment, merge, or release.
