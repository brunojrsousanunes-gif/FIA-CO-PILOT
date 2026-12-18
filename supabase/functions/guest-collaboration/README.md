# Guest collaboration (solo-first)

## Implementation type

The Edge Function imports the exact `@supabase/supabase-js` version `2.120.0` to avoid an unbounded dependency version.

- PostgreSQL migration: isolated guest invitations, sessions and append-only event records.
- PostgreSQL RPC: authenticated solo-first draft creation and atomic, single-use PIN redemption.
- Supabase Edge Function: validates owner JWTs for privileged actions and validates short-lived guest sessions for guest actions.
- Private Supabase Storage bucket and server-mediated guest evidence uploads; no signed upload credential is exposed to guests.

## Security boundary

Guest records are separate from `operation_participants`, `operation_confirmations` and `operation_evidence`, all of which retain their existing account-bound rules. Browser roles receive no table privileges or RLS policies for the guest tables. The Edge Function uses the service-role key only server-side.

The function sets `verify_jwt = false` because invitation redemption and guest-session actions do not carry a Supabase user JWT. This does **not** make owner actions anonymous: `create_solo_first_draft`, `create_invitation` and `revoke_invitation` independently validate the supplied bearer token with Supabase Auth, and the draft RPC is called with that user's JWT (not the service-role client).

Guest access is limited to the operation summary fields returned by `guest_view` and the role-specific event types. The Edge Function rechecks the operation, owner organization and inviter's current verified authority on every guest action. A database trigger also revokes invitations and sessions in the same transaction when the owner organization is suspended or closed, preventing later reactivation from reviving old access. Financial and other-company data are not returned. PIN attempts are counted under a row lock in PostgreSQL, and an invitation can be consumed only once.

## Edge Function environment and secrets

Supabase injects the standard project variables `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` into Edge Functions. The service-role key is server-only and must never reach browser code. This implementation currently uses the legacy anon/service-role variables; migration to Supabase's newer publishable/secret key model remains a separate compatibility task before the legacy-key sunset at the end of 2026.

Only these application-specific secrets need to be configured when deployment is explicitly authorized:

- `GUEST_TOKEN_PEPPER` (at least 32 bytes of high-entropy random data)
- `GUEST_INVITE_BASE_URL` (HTTPS base URL of the public app, including its project path and ending in `/`, for example `https://host.example/FIA-CO/`)
- `CORS_ALLOWED_ORIGINS` (comma-separated exact HTTPS origins)

No secret values belong in this repository. Do not configure production secrets or deploy this function as part of this PR.

## API actions

All actions use POST. JSON actions use `application/json`; `guest_upload` uses `multipart/form-data`. Owner actions additionally require `Authorization: Bearer <Supabase access token>`.

- `create_solo_first_draft`: `owner_organization_id`, `owner_role`, `title`, optional `operation_type`, optional UUID `request_key`.
- `create_invitation`: `operation_id`, `role`, optional `ttl_seconds`. Returns a one-time URL and an eight-digit PIN; share the PIN separately.
- `redeem_invitation`: `token`, `pin`. Returns a short-lived guest session token.
- `resume_invitation`: `token`, `pin`; rotates an existing active session after a reload, invalidating the previous token. Maximum five resumes.
- `guest_view`: `session_token`. Returns only the permitted operation summary.
- `guest_event`: `session_token`, role-permitted `event_type`, and an optional bounded note or issue description, plus an optional UUID `request_key` for idempotent retries.
- `guest_upload`: multipart fields `session_token` and `file`; JPEG, PNG or PDF up to 10 MB, maximum five files per session.
- `list_guest_evidence`: `operation_id`, optional `limit` (maximum 100); available only to a currently verified CEO/zone manager in the owner organization, returning private 60-second download URLs.
- `revoke_invitation`: `invitation_id`; can revoke an unused invitation or a consumed invitation with an active guest session.
- `list_guest_events`: `operation_id`, optional `limit` (maximum 100); available only to a currently verified CEO/zone manager in the owner organization.
- `list_guest_invitations`: `operation_id`; returns invitation status and expiry metadata without exposing token or PIN hashes.

The URL carries the invite token in its fragment so it is not sent in the initial HTTP request or ordinary referrer headers. The public `guest-collaboration.html` page removes the fragment after reading it. The PIN must be delivered separately. After redemption, the short-lived bearer token exists only in page memory and is never written to browser storage. If the page reloads, the guest reopens the original invitation link and enters the PIN again; the Edge Function rotates the active session token, invalidating the previous one. Resumption is limited to five times and only while the existing 15-minute session remains active. Revocation of an unused invite or an active session is performed transactionally in PostgreSQL.

## Evidence uploads

The migration creates a private `operation-guest-evidence` bucket with a 10 MB per-file limit and an allowlist of JPEG, PNG and PDF. Guests upload through the Edge Function using multipart fields `action=guest_upload`, `session_token` and `file`; the function validates the active guest session, MIME declaration, file signature, size and a maximum of five files per session before writing with the server-side Storage client. No Storage key or signed upload URL is issued to guests.

The owner can call `list_guest_evidence` with an authenticated JWT and verified CEO/zone-manager authority. The original upload remains quarantined. A separate sanitized object must exist, and a private download link is issued only when `scan_status=clean`, `metadata_status=stripped`, and `sanitized_object_path` points to a different object under the same operation/invitation/session quarantine path. Links expire after 60 seconds. Pending, rejected, or partially processed files never receive a download link.

Uploads are stored with `scan_status=pending_scan` and `metadata_status=not_processed`. No antivirus service is connected and EXIF/metadata is not stripped. Treat files as untrusted until a real scanning and metadata-cleaning pipeline is implemented.

## Not included yet

- Guest confirmation rendering in the app UI.
- Notification delivery (email/WhatsApp).
- Automated expiry cleanup and operational rate-limit monitoring.
- Deno integration tests against a local Supabase stack.
- Global storage quota enforcement and retention cleanup.

Supabase documentation currently lists 1 GB of Storage quota on the Free plan; usage beyond plan quota can have billing implications depending on plan and spend-cap settings. The 10 MB file limit and five-file-per-session limit reduce exposure but do not impose a global project quota. Check project usage before production activation.

Do not describe antivirus scanning, EXIF removal, production deployment or end-to-end operation as complete until those pieces exist and have been verified.
