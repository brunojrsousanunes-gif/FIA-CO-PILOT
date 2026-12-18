import { createClient } from "npm:@supabase/supabase-js@2.120.0";
import { generateEightDigitPin } from "./pin-generator.mjs";
import { isEvidenceReadyForDownload } from "./evidence-access.mjs";

type Json = Record<string, unknown>;
const encoder = new TextEncoder();
const ROLES = ["seller", "carrier", "buyer"] as const;
type Role = typeof ROLES[number];
const ACTIONS: Record<Role, string[]> = {
  seller: ["milestone.confirmed", "issue.reported"],
  carrier: ["pickup.confirmed", "delivery.confirmed", "issue.reported"],
  buyer: ["receipt.confirmed", "issue.reported"],
};
const MAX_BODY_BYTES = 16_384;
const MAX_UPLOAD_BYTES = 10 * 1024 * 1024;
const GUEST_EVIDENCE_BUCKET = "operation-guest-evidence";

function json(status: number, body: Json, origin: string | null, allowed: string[]) {
  const headers = new Headers({
    "content-type": "application/json; charset=utf-8",
    "cache-control": "no-store",
    "x-content-type-options": "nosniff",
    "vary": "Origin",
  });
  if (origin && allowed.includes(origin)) {
    headers.set("access-control-allow-origin", origin);
    headers.set("access-control-allow-headers", "authorization, apikey, content-type");
    headers.set("access-control-allow-methods", "POST, OPTIONS");
  }
  return new Response(JSON.stringify(body), { status, headers });
}
function env(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`MISSING_ENV_${name}`);
  if (name === "GUEST_TOKEN_PEPPER" && new TextEncoder().encode(value).byteLength < 32) throw new Error("GUEST_TOKEN_PEPPER_TOO_SHORT");
  return value;
}
function hex(bytes: Uint8Array): string {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}
function randomBytes(length: number): Uint8Array {
  const value = new Uint8Array(length);
  crypto.getRandomValues(value);
  return value;
}
function base64url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}
async function digest(label: string, value: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw", encoder.encode(env("GUEST_TOKEN_PEPPER")), { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
  );
  return hex(new Uint8Array(await crypto.subtle.sign("HMAC", key, encoder.encode(`${label}:${value}`))));
}
function validRole(value: unknown): value is Role {
  return typeof value === "string" && ROLES.includes(value as Role);
}
function allowedActions(role: Role): string[] {
  return [...ACTIONS[role], "UPLOAD_DELIVERY_PHOTO"];
}
function detectEvidenceMime(bytes: Uint8Array): string | null {
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return "image/jpeg";
  if (bytes.length >= 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e
      && bytes[3] === 0x47 && bytes[4] === 0x0d && bytes[5] === 0x0a
      && bytes[6] === 0x1a && bytes[7] === 0x0a) return "image/png";
  if (bytes.length >= 5 && new TextDecoder().decode(bytes.subarray(0, 5)) === "%PDF-") return "application/pdf";
  return null;
}
function requiredString(value: unknown, name: string, max = 180): string {
  if (typeof value !== "string" || !value.trim() || value.trim().length > max) {
    throw new Error(`INVALID_${name.toUpperCase()}`);
  }
  return value.trim();
}
function uuid(value: unknown, name: string): string {
  const result = requiredString(value, name, 36);
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(result)) {
    throw new Error(`INVALID_${name.toUpperCase()}`);
  }
  return result;
}
function bearer(req: Request): string {
  const value = req.headers.get("authorization") || "";
  if (!value.startsWith("Bearer ")) throw new Error("AUTH_REQUIRED");
  return value.slice(7);
}
function serviceClient() {
  return createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

async function cleanupExpiredGuestUploads(
  db: ReturnType<typeof serviceClient>,
  sessionHash: string,
): Promise<void> {
  try {
    const { data, error } = await db.rpc("claim_expired_operation_guest_evidence_uploads", {
      target_session_hash: sessionHash,
      target_limit: 10,
    });
    if (error || !Array.isArray(data)) return;

    const storage = db.storage.from(GUEST_EVIDENCE_BUCKET);
    for (const candidate of data as Array<Record<string, unknown>>) {
      const evidenceId = candidate.evidence_id;
      const objectPath = candidate.object_path;
      if (typeof evidenceId !== "string" || typeof objectPath !== "string") continue;

      const { error: removeError } = await storage.remove([objectPath]);
      if (removeError) {
        const separator = objectPath.lastIndexOf("/");
        if (separator <= 0) continue;
        const parentPath = objectPath.slice(0, separator);
        const fileName = objectPath.slice(separator + 1);
        const { data: objects, error: listError } = await storage.list(parentPath, {
          search: fileName,
          limit: 10,
        });
        if (listError || (objects ?? []).some((item) => item.name === fileName)) continue;
      }

      await db.rpc("finish_expired_operation_guest_evidence_cleanup", {
        target_evidence_id: evidenceId,
        target_object_path: objectPath,
      });
    }
  } catch {
    // Cleanup is best-effort and must never block a valid guest operation.
  }
}
async function authenticatedUserClient(req: Request) {
  const token = bearer(req);
  const authClient = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data, error } = await authClient.auth.getUser(token);
  if (error || !data.user) throw new Error("AUTH_INVALID");
  return { user: data.user, client: authClient };
}
async function requireOwner(db: ReturnType<typeof serviceClient>, operationId: string, userId: string, allowClosed = false) {
  const { data: operation, error: operationError } = await db
    .from("operations").select("id, owner_organization_id, reference, title, status, origin_label, destination_label, item_description")
    .eq("id", operationId).maybeSingle();
  if (operationError || !operation) throw new Error("OPERATION_NOT_FOUND");
  if (!allowClosed && !["draft", "invited", "accepted"].includes(operation.status)) {
    throw new Error("OPERATION_NOT_MANAGEABLE");
  }
  const { data: organization, error: organizationError } = await db
    .from("organizations").select("id")
    .eq("id", operation.owner_organization_id).eq("status", "active").maybeSingle();
  if (organizationError || !organization) throw new Error("OWNER_ORGANIZATION_INACTIVE");
  const { data: membership, error: membershipError } = await db
    .from("organization_members").select("organization_id")
    .eq("organization_id", operation.owner_organization_id).eq("user_id", userId).eq("status", "active").maybeSingle();
  if (membershipError || !membership) throw new Error("OWNER_MEMBERSHIP_REQUIRED");
  return operation;
}
async function requireVerifiedAuthority(userClient: ReturnType<typeof createClient>, organizationId: string) {
  const { data, error } = await userClient.rpc("has_solo_first_operation_authority", {
    target_organization: organizationId,
  });
  if (error || data !== true) throw new Error("VERIFIED_CEO_OR_ZONE_MANAGER_REQUIRED");
}
async function readJson(req: Request): Promise<Json> {
  const length = Number(req.headers.get("content-length") || "0");
  if (length > MAX_BODY_BYTES) throw new Error("REQUEST_TOO_LARGE");
  const raw = await req.text();
  if (new TextEncoder().encode(raw).byteLength > MAX_BODY_BYTES) throw new Error("REQUEST_TOO_LARGE");
  let value: unknown;
  try {
    value = JSON.parse(raw);
  } catch {
    throw new Error("INVALID_JSON");
  }
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("INVALID_JSON_OBJECT");
  return value as Json;
}
async function readRequest(req: Request): Promise<{ body: Json; uploadFile: File | null }> {
  const contentType = req.headers.get("content-type") || "";
  if (!contentType.toLowerCase().startsWith("multipart/form-data")) {
    return { body: await readJson(req), uploadFile: null };
  }
  const rawLength = req.headers.get("content-length");
  const length = Number(rawLength || "0");
  if (!rawLength || !Number.isSafeInteger(length) || length < 1 || length > MAX_UPLOAD_BYTES + 65_536) {
    throw new Error("REQUEST_TOO_LARGE");
  }
  const form = await req.formData();
  const file = form.get("file");
  if (!(file instanceof File)) throw new Error("EVIDENCE_FILE_REQUIRED");
  const body: Json = {
    action: form.get("action"),
    session_token: form.get("session_token"),
  };
  return { body, uploadFile: file };
}

Deno.serve(async (req: Request) => {
  const allowedOrigins = (Deno.env.get("CORS_ALLOWED_ORIGINS") || "").split(",").map((x) => x.trim()).filter(Boolean);
  const origin = req.headers.get("origin");
  if (req.method === "OPTIONS") {
    if (origin && !allowedOrigins.includes(origin)) return json(403, { error: "ORIGIN_NOT_ALLOWED" }, origin, allowedOrigins);
    return json(200, { ok: true }, origin, allowedOrigins);
  }
  if (req.method !== "POST") return json(405, { error: "METHOD_NOT_ALLOWED" }, origin, allowedOrigins);
  if (origin && !allowedOrigins.includes(origin)) return json(403, { error: "ORIGIN_NOT_ALLOWED" }, origin, allowedOrigins);

  try {
    const { body, uploadFile } = await readRequest(req);
    const action = requiredString(body.action, "action", 40);
    const db = serviceClient();

    if (action === "redeem_invitation") {
      const token = requiredString(body.token, "token", 128);
      const pin = requiredString(body.pin, "pin", 8);
      if (!/^\d{8}$/.test(pin)) return json(400, { error: "INVALID_PIN" }, origin, allowedOrigins);
      const tokenHash = await digest("invite-token", token);
      const pinHash = await digest("invite-pin", pin);
      const sessionToken = base64url(randomBytes(32));
      const sessionHash = await digest("guest-session", sessionToken);
      const { data, error } = await db.rpc("redeem_operation_guest_invitation", {
        target_token_hash: tokenHash,
        target_pin_hash: pinHash,
        target_session_hash: sessionHash,
        target_session_ttl_seconds: 900,
      });
      if (error) throw new Error("INVITATION_REDEMPTION_FAILED");
      if (!data?.ok) return json(401, { error: data?.reason || "INVITATION_INVALID" }, origin, allowedOrigins);
      return json(200, {
        session_token: sessionToken,
        expires_at: data.expires_at,
        role: data.role,
        operation_id: data.operation_id,
      }, origin, allowedOrigins);
    }

    if (action === "resume_invitation") {
      const token = requiredString(body.token, "token", 128);
      const pin = requiredString(body.pin, "pin", 8);
      if (!/^\d{8}$/.test(pin)) return json(400, { error: "INVALID_PIN" }, origin, allowedOrigins);
      const tokenHash = await digest("invite-token", token);
      const pinHash = await digest("invite-pin", pin);
      const sessionToken = base64url(randomBytes(32));
      const sessionHash = await digest("guest-session", sessionToken);
      const { data, error } = await db.rpc("resume_operation_guest_invitation", {
        target_token_hash: tokenHash,
        target_pin_hash: pinHash,
        target_session_hash: sessionHash,
        target_session_ttl_seconds: 900,
      });
      if (error) throw new Error("INVITATION_RESUME_FAILED");
      if (!data?.ok) {
        const status = data?.reason === "INVITE_LOCKED" || data?.reason === "GUEST_SESSION_RESUME_LIMIT" ? 429
          : data?.reason === "INVITER_AUTHORITY_NOT_CURRENT" || data?.reason === "OPERATION_UNAVAILABLE" ? 403 : 401;
        return json(status, { error: data?.reason || "INVITATION_NOT_RESUMABLE" }, origin, allowedOrigins);
      }
      return json(200, {
        session_token: sessionToken,
        expires_at: data.expires_at,
        role: data.role,
        operation_id: data.operation_id,
        resumed: true,
      }, origin, allowedOrigins);
    }

    if (action === "guest_view" || action === "guest_event" || action === "guest_upload") {
      const sessionToken = requiredString(body.session_token, "session_token", 128);
      const sessionHash = await digest("guest-session", sessionToken);
      const mapSessionError = (error: { message?: string } | null) => {
        const message = String(error?.message || "");
        if (message.includes("GUEST_SESSION_INVALID_OR_EXPIRED")) return { status: 401, code: "GUEST_SESSION_INVALID_OR_EXPIRED" };
        if (message.includes("INVITER_AUTHORITY_NOT_CURRENT")) return { status: 403, code: "INVITER_AUTHORITY_NOT_CURRENT" };
        if (message.includes("OPERATION_NOT_AVAILABLE")) return { status: 403, code: "OPERATION_NOT_AVAILABLE" };
        return { status: 503, code: "GUEST_SESSION_CHECK_FAILED" };
      };

      if (action === "guest_view") {
        const { data, error } = await db.rpc("read_operation_guest_view", {
          target_session_hash: sessionHash,
        });
        if (error || !data?.ok) {
          const failure = mapSessionError(error);
          return json(failure.status, { error: failure.code }, origin, allowedOrigins);
        }
        await cleanupExpiredGuestUploads(db, sessionHash);
        const role = data.assigned_role as Role;
        return json(200, {
          operation: data.operation,
          assigned_role: role,
          allowed_actions: allowedActions(role),
          financial_data: null,
          other_company_data: null,
        }, origin, allowedOrigins);
      }

      if (action === "guest_upload") {
        if (!uploadFile) return json(400, { error: "EVIDENCE_FILE_REQUIRED" }, origin, allowedOrigins);
        if (uploadFile.size < 1 || uploadFile.size > MAX_UPLOAD_BYTES) {
          return json(413, { error: "EVIDENCE_SIZE_NOT_ALLOWED" }, origin, allowedOrigins);
        }
        const mimeType = uploadFile.type.toLowerCase();
        if (!["image/jpeg", "image/png", "application/pdf"].includes(mimeType)) {
          return json(415, { error: "EVIDENCE_MIME_NOT_ALLOWED" }, origin, allowedOrigins);
        }
        const bytes = new Uint8Array(await uploadFile.arrayBuffer());
        if (bytes.byteLength !== uploadFile.size || detectEvidenceMime(bytes) !== mimeType) {
          return json(415, { error: "EVIDENCE_CONTENT_MISMATCH" }, origin, allowedOrigins);
        }
        const sha256 = hex(new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)));
        await cleanupExpiredGuestUploads(db, sessionHash);
        const evidenceId = crypto.randomUUID();
        const { data: reservation, error: reserveError } = await db.rpc("reserve_operation_guest_evidence_upload", {
          target_session_hash: sessionHash,
          target_evidence_id: evidenceId,
          target_mime_type: mimeType,
          target_byte_size: bytes.byteLength,
          target_sha256_hex: sha256,
        });
        if (reserveError) {
          const message = String(reserveError.message || "");
          if (message.includes("GUEST_EVIDENCE_LIMIT_REACHED")) {
            return json(429, { error: "GUEST_EVIDENCE_LIMIT_REACHED" }, origin, allowedOrigins);
          }
          if (reserveError.code === "23505") {
            return json(409, { error: "DUPLICATE_EVIDENCE" }, origin, allowedOrigins);
          }
          const failure = mapSessionError(reserveError);
          return json(failure.status, { error: failure.code }, origin, allowedOrigins);
        }
        const objectPath = reservation?.object_path;
        if (!reservation?.ok || typeof objectPath !== "string" || !objectPath) {
          return json(503, { error: "EVIDENCE_RESERVATION_FAILED" }, origin, allowedOrigins);
        }
        const releaseReservation = async () => {
          await db.rpc("release_operation_guest_evidence_upload", {
            target_session_hash: sessionHash,
            target_evidence_id: evidenceId,
          });
        };
        const { error: uploadError } = await db.storage.from(GUEST_EVIDENCE_BUCKET).upload(
          objectPath,
          new Blob([bytes], { type: mimeType }),
          { contentType: mimeType, cacheControl: "0", upsert: false },
        );
        if (uploadError) {
          await db.storage.from(GUEST_EVIDENCE_BUCKET).remove([objectPath]);
          await releaseReservation();
          return json(503, { error: "EVIDENCE_STORAGE_UPLOAD_FAILED" }, origin, allowedOrigins);
        }
        let { data: completed, error: completeError } = await db.rpc("complete_operation_guest_evidence_upload", {
          target_session_hash: sessionHash,
          target_evidence_id: evidenceId,
        });
        if (completeError) {
          const message = String(completeError.message || "");
          if (message.includes("GUEST_SESSION_INVALID_OR_EXPIRED")
              || message.includes("INVITER_AUTHORITY_NOT_CURRENT")
              || message.includes("OPERATION_NOT_AVAILABLE")) {
            await db.storage.from(GUEST_EVIDENCE_BUCKET).remove([objectPath]);
            await releaseReservation();
            const failure = mapSessionError(completeError);
            return json(failure.status, { error: failure.code }, origin, allowedOrigins);
          }
          const retry = await db.rpc("complete_operation_guest_evidence_upload", {
            target_session_hash: sessionHash,
            target_evidence_id: evidenceId,
          });
          completed = retry.data;
          completeError = retry.error;
        }
        if (completeError || completed !== true) {
          return json(503, { error: "EVIDENCE_COMPLETION_UNCONFIRMED" }, origin, allowedOrigins);
        }
        return json(201, {
          evidence_id: evidenceId,
          recorded: true,
          scan_status: "pending_scan",
          metadata_status: "not_processed",
        }, origin, allowedOrigins);
      }

      const eventType = requiredString(body.event_type, "event_type", 40);
      const eventData: Json = {};
      if (eventType === "issue.reported") {
        eventData.description = requiredString(body.description, "description", 1000);
      } else {
        eventData.note = typeof body.note === "string" ? body.note.trim().slice(0, 500) : "";
      }
      const requestKey = body.request_key ? uuid(body.request_key, "request_key") : crypto.randomUUID();
      const { data, error } = await db.rpc("record_operation_guest_event", {
        target_session_hash: sessionHash,
        target_request_key: requestKey,
        target_event_type: eventType,
        target_event_data: eventData,
      });
      if (error) {
        const message = String(error.message || "");
        if (message.includes("GUEST_EVENT_IDEMPOTENCY_KEY_REUSED")) {
          return json(409, { error: "GUEST_EVENT_IDEMPOTENCY_KEY_REUSED" }, origin, allowedOrigins);
        }
        if (message.includes("GUEST_ACTION_NOT_ALLOWED")) {
          return json(403, { error: "GUEST_ACTION_NOT_ALLOWED" }, origin, allowedOrigins);
        }
        if (message.includes("GUEST_EVENT_INVALID")) {
          return json(400, { error: "GUEST_EVENT_INVALID" }, origin, allowedOrigins);
        }
        const failure = mapSessionError(error);
        return json(failure.status, { error: failure.code }, origin, allowedOrigins);
      }
      return json(data?.replayed ? 200 : 201, {
        recorded: true,
        replayed: data?.replayed === true,
        request_key: requestKey,
      }, origin, allowedOrigins);
    }

    if (action === "create_solo_first_draft") {
      const { user, client: userClient } = await authenticatedUserClient(req);
      const ownerOrganizationId = uuid(body.owner_organization_id, "owner_organization_id");
      const ownerRole = body.owner_role;
      if (!validRole(ownerRole)) return json(400, { error: "INVALID_OWNER_ROLE" }, origin, allowedOrigins);
      const title = requiredString(body.title, "title", 180);
      if (title.length < 3) return json(400, { error: "INVALID_TITLE" }, origin, allowedOrigins);
      const operationType = requiredString(body.operation_type || "standard", "operation_type", 40);
      const requestKey = body.request_key ? uuid(body.request_key, "request_key") : crypto.randomUUID();
      const { data, error } = await userClient.rpc("create_solo_first_operation_draft", {
        target_title: title,
        target_operation_type: operationType,
        target_owner_organization: ownerOrganizationId,
        target_owner_role: ownerRole,
        request_key: requestKey,
      });
      if (error) throw new Error(error.message?.includes("VERIFIED_CEO_OR_ZONE_MANAGER_REQUIRED")
        ? "VERIFIED_CEO_OR_ZONE_MANAGER_REQUIRED" : "SOLO_FIRST_DRAFT_CREATE_FAILED");
      return json(201, { operation_id: data, request_key: requestKey }, origin, allowedOrigins);
    }

    if (action === "create_invitation") {
      const { user, client: userClient } = await authenticatedUserClient(req);
      const operationId = uuid(body.operation_id, "operation_id");
      const operation = await requireOwner(db, operationId, user.id);
      await requireVerifiedAuthority(userClient, operation.owner_organization_id);
      const role = body.role;
      if (!validRole(role)) return json(400, { error: "INVALID_PARTICIPANT_ROLE" }, origin, allowedOrigins);
      const { data: participant, error: participantError } = await db.from("operation_participants")
        .select("id,status").eq("operation_id", operationId).eq("participant_role", role)
        .in("status", ["accepted", "invited"]).maybeSingle();
      if (participantError) throw new Error("PARTICIPANT_ROLE_CHECK_FAILED");
      if (participant?.status === "accepted") return json(409, { error: "ROLE_ALREADY_ACCEPTED" }, origin, allowedOrigins);
      if (participant?.status === "invited") return json(409, { error: "ROLE_ALREADY_INVITED" }, origin, allowedOrigins);
      const { data: activeGuestSession, error: activeSessionError } = await db.from("operation_guest_sessions")
        .select("id").eq("operation_id", operationId).eq("participant_role", role)
        .is("revoked_at", null).gt("expires_at", new Date().toISOString()).limit(1).maybeSingle();
      if (activeSessionError) throw new Error("GUEST_SESSION_CHECK_FAILED");
      if (activeGuestSession) return json(409, { error: "ROLE_ALREADY_HAS_ACTIVE_GUEST" }, origin, allowedOrigins);
      const inviteToken = base64url(randomBytes(32));
      const pin = generateEightDigitPin();
      const invitationId = crypto.randomUUID();
      const tokenHash = await digest("invite-token", inviteToken);
      const pinHash = await digest("invite-pin", pin);
      const ttl = Math.max(300, Math.min(Number(body.ttl_seconds) || 259200, 604800));
      const expiresAt = new Date(Date.now() + ttl * 1000).toISOString();
      const nowIso = new Date().toISOString();
      await db.from("operation_guest_invitations")
        .update({ status: "expired" })
        .eq("operation_id", operationId)
        .eq("participant_role", role)
        .eq("status", "pending")
        .lte("expires_at", nowIso);
      const baseUrl = new URL(env("GUEST_INVITE_BASE_URL"));
      if (baseUrl.protocol !== "https:" || !allowedOrigins.includes(baseUrl.origin)
          || baseUrl.search || baseUrl.hash) {
        throw new Error("INVITE_BASE_URL_NOT_ALLOWED");
      }
      if (!baseUrl.pathname.endsWith("/")) baseUrl.pathname += "/";
      const inviteUrl = new URL("guest-collaboration.html", baseUrl);
      inviteUrl.hash = `invite=${encodeURIComponent(inviteToken)}`;
      const { error } = await db.from("operation_guest_invitations").insert({
        id: invitationId, operation_id: operationId, participant_role: role,
        invited_by: user.id, token_hash: tokenHash, pin_hash: pinHash, expires_at: expiresAt,
      });
      if (error?.code === "23505") return json(409, { error: "PENDING_INVITATION_ALREADY_EXISTS" }, origin, allowedOrigins);
      if (error) throw new Error("INVITATION_CREATE_FAILED");
      return json(201, {
        invitation_id: invitationId, role, expires_at: expiresAt,
        invitation_url: inviteUrl.toString(), pin, pin_share_separately: true,
        operation_reference: operation.reference,
      }, origin, allowedOrigins);
    }

    if (action === "list_guest_evidence") {
      const { user, client: userClient } = await authenticatedUserClient(req);
      const operationId = uuid(body.operation_id, "operation_id");
      const operation = await requireOwner(db, operationId, user.id, true);
      await requireVerifiedAuthority(userClient, operation.owner_organization_id);
      const requestedLimit = Number(body.limit) || 50;
      const limit = Math.max(1, Math.min(requestedLimit, 100));
      const { data: evidence, error } = await db.from("operation_guest_evidence")
        .select("id,operation_id,invitation_id,session_id,participant_role,mime_type,byte_size,sha256_hex,scan_status,metadata_status,upload_status,created_at,object_path,sanitized_object_path")
        .eq("operation_id", operationId)
        .eq("upload_status", "complete")
        .order("created_at", { ascending: false })
        .limit(limit);
      if (error) throw new Error("GUEST_EVIDENCE_READ_FAILED");
      const items = await Promise.all((evidence || []).map(async (item) => {
        // Fail closed: never issue a download URL before both checks pass.
        let downloadUrl: string | null = null;
        if (isEvidenceReadyForDownload(item)) {
          const { data: signed, error: signedError } = await db.storage
            .from(GUEST_EVIDENCE_BUCKET).createSignedUrl(item.sanitized_object_path, 60, { download: true });
          if (!signedError) downloadUrl = signed?.signedUrl || null;
        }
        return {
          id: item.id,
          role: item.participant_role,
          mime_type: item.mime_type,
          byte_size: item.byte_size,
          sha256: item.sha256_hex,
          scan_status: item.scan_status,
          metadata_status: item.metadata_status,
          created_at: item.created_at,
          download_url: downloadUrl,
        };
      }));
      return json(200, { evidence: items }, origin, allowedOrigins);
    }

    if (action === "list_guest_invitations") {
      const { user, client: userClient } = await authenticatedUserClient(req);
      const operationId = uuid(body.operation_id, "operation_id");
      const operation = await requireOwner(db, operationId, user.id, true);
      await requireVerifiedAuthority(userClient, operation.owner_organization_id);
      const { data: invitations, error } = await db.from("operation_guest_invitations")
        .select("id,participant_role,status,expires_at,created_at,consumed_at,revoked_at")
        .eq("operation_id", operationId)
        .order("created_at", { ascending: false })
        .limit(50);
      if (error) throw new Error("GUEST_INVITATIONS_READ_FAILED");
      return json(200, { invitations: invitations || [] }, origin, allowedOrigins);
    }

    if (action === "list_guest_events") {
      const { user, client: userClient } = await authenticatedUserClient(req);
      const operationId = uuid(body.operation_id, "operation_id");
      const operation = await requireOwner(db, operationId, user.id, true);
      await requireVerifiedAuthority(userClient, operation.owner_organization_id);
      const requestedLimit = Number(body.limit) || 50;
      const limit = Math.max(1, Math.min(requestedLimit, 100));
      const { data: events, error } = await db.from("operation_guest_events")
        .select("id,participant_role,event_type,event_data,created_at")
        .eq("operation_id", operationId)
        .order("created_at", { ascending: false })
        .limit(limit);
      if (error) throw new Error("GUEST_EVENTS_READ_FAILED");
      return json(200, { events: events || [] }, origin, allowedOrigins);
    }

    if (action === "revoke_invitation") {
      const { user, client: userClient } = await authenticatedUserClient(req);
      const invitationId = uuid(body.invitation_id, "invitation_id");
      const { data: invitation, error: inviteError } = await db.from("operation_guest_invitations")
        .select("id,operation_id,status").eq("id", invitationId).maybeSingle();
      if (inviteError || !invitation) return json(404, { error: "INVITATION_NOT_FOUND" }, origin, allowedOrigins);
      const operation = await requireOwner(db, invitation.operation_id, user.id, true);
      await requireVerifiedAuthority(userClient, operation.owner_organization_id);
      if (!["pending", "consumed"].includes(invitation.status)) return json(409, { error: "INVITATION_NOT_REVOCABLE" }, origin, allowedOrigins);
      const { data: revoked, error } = await db.rpc("revoke_operation_guest_invitation", {
        target_invitation: invitationId,
      });
      if (error || revoked !== true) throw new Error("INVITATION_REVOKE_FAILED");
      return json(200, { revoked: true }, origin, allowedOrigins);
    }

    return json(400, { error: "UNKNOWN_ACTION" }, origin, allowedOrigins);
  } catch (error) {
    const message = error instanceof Error ? error.message : "INTERNAL_ERROR";
    const status = message === "AUTH_REQUIRED" || message === "AUTH_INVALID" ? 401
      : message === "VERIFIED_CEO_OR_ZONE_MANAGER_REQUIRED" || message === "OWNER_MEMBERSHIP_REQUIRED"
        || message === "OWNER_ORGANIZATION_INACTIVE" || message === "OPERATION_NOT_MANAGEABLE" || message === "INVITER_AUTHORITY_NOT_CURRENT" ? 403
      : message === "OPERATION_NOT_FOUND" ? 404
      : message === "GUEST_EVENT_IDEMPOTENCY_KEY_REUSED" ? 409
      : message === "REQUEST_TOO_LARGE" ? 413
      : message === "GUEST_EVIDENCE_LIMIT_REACHED" ? 429
      : message === "EVIDENCE_FILE_REQUIRED" ? 400
      : message.startsWith("INVALID_") || ["UNKNOWN_ACTION", "GUEST_ACTION_NOT_ALLOWED", "INVALID_JSON", "INVALID_JSON_OBJECT"].includes(message) ? 400
      : 500;
    // Do not leak database error messages, credentials, or stack traces.
    return json(status, { error: message.startsWith("MISSING_ENV_") ? "SERVER_CONFIGURATION_ERROR" : message }, origin, allowedOrigins);
  }
});
