import crypto from 'node:crypto';

const ROLES = Object.freeze(['seller', 'carrier', 'buyer']);
const MAX_INVITE_TTL_SECONDS = 7 * 24 * 60 * 60;
const DEFAULT_INVITE_TTL_SECONDS = 72 * 60 * 60;
const MAX_PIN_ATTEMPTS = 5;
const GUEST_SESSION_TTL_SECONDS = 900;
const MAX_GUEST_SESSION_TTL_SECONDS = 1800;
const GUEST_ACTIONS = Object.freeze({
  seller: Object.freeze(['VIEW_ASSIGNED_OPERATION', 'CONFIRM_ASSIGNED_MILESTONE', 'UPLOAD_DELIVERY_PHOTO', 'REPORT_OPERATION_ISSUE']),
  carrier: Object.freeze(['VIEW_ASSIGNED_OPERATION', 'CONFIRM_PICKUP', 'UPLOAD_DELIVERY_PHOTO', 'CONFIRM_DELIVERY', 'REPORT_OPERATION_ISSUE']),
  buyer: Object.freeze(['VIEW_ASSIGNED_OPERATION', 'CONFIRM_RECEIPT', 'UPLOAD_DELIVERY_PHOTO', 'REPORT_OPERATION_ISSUE'])
});
const GUEST_VISIBLE_FIELDS = Object.freeze([
  'operation_reference', 'assigned_role', 'assigned_milestone',
  'delivery_status', 'delivery_location', 'delivery_instructions'
]);

function required(value, code, max = 180) {
  const result = String(value ?? '').trim();
  if (!result || result.length > max) throw new Error(code);
  return result;
}

function validDate(value, code) {
  const date = new Date(value);
  if (!Number.isFinite(date.getTime())) throw new Error(code);
  return date;
}

function secretKey(secret) {
  const value = String(secret ?? '');
  if (Buffer.byteLength(value, 'utf8') < 32) throw new Error('COLLABORATION_SECRET_TOO_SHORT');
  return value;
}

function digest(value, secret) {
  return crypto.createHmac('sha256', secretKey(secret)).update(value).digest('hex');
}

function safeEqual(left, right) {
  const a = Buffer.from(String(left ?? ''), 'hex');
  const b = Buffer.from(String(right ?? ''), 'hex');
  return a.length === b.length && a.length > 0 && crypto.timingSafeEqual(a, b);
}

function normalizeRole(role) {
  const value = String(role ?? '').trim().toLowerCase();
  if (!ROLES.includes(value)) throw new Error('INVALID_PARTICIPANT_ROLE');
  return value;
}

export function createSoloFirstDraft(input = {}) {
  const operationId = required(input.operationId, 'OPERATION_ID_REQUIRED', 80);
  const ownerOrganizationId = required(input.ownerOrganizationId, 'OWNER_ORGANIZATION_REQUIRED', 80);
  const actorId = required(input.actorId, 'ACTOR_REQUIRED', 80);
  const ownerRole = normalizeRole(input.ownerRole);
  const title = required(input.title, 'OPERATION_TITLE_REQUIRED', 180);
  if (title.length < 3) throw new Error('INVALID_OPERATION_TITLE');
  const createdAt = validDate(input.createdAt || new Date().toISOString(), 'INVALID_CREATED_AT').toISOString();

  return Object.freeze({
    schemaVersion: 'solo-first-operation.v1',
    operationId,
    title,
    status: 'draft',
    ownerOrganizationId,
    createdBy: actorId,
    collaborationMode: 'SOLO_FIRST',
    participants: Object.freeze([
      Object.freeze({ role: ownerRole, organizationId: ownerOrganizationId, status: 'accepted', actorId })
    ]),
    pendingRoles: Object.freeze(ROLES.filter(role => role !== ownerRole)),
    createdAt,
    externalActionsTaken: false,
    requiresServerAuthorization: true
  });
}

export function createCollaborationInvitation(input = {}, options = {}) {
  const inviteId = required(input.inviteId, 'INVITE_ID_REQUIRED', 80);
  const operationId = required(input.operationId, 'OPERATION_ID_REQUIRED', 80);
  const invitedBy = required(input.invitedBy, 'INVITER_REQUIRED', 80);
  const role = normalizeRole(input.role);
  const now = validDate(options.now || new Date().toISOString(), 'INVALID_INVITE_NOW');
  const requestedTtl = Number(options.ttlSeconds) || DEFAULT_INVITE_TTL_SECONDS;
  const ttlSeconds = Math.max(300, Math.min(requestedTtl, MAX_INVITE_TTL_SECONDS));
  const expiresAt = new Date(now.getTime() + ttlSeconds * 1000).toISOString();
  const baseUrl = required(options.baseUrl, 'INVITE_BASE_URL_REQUIRED', 500);
  const parsedBase = new URL(baseUrl);
  if (parsedBase.protocol !== 'https:' && parsedBase.hostname !== 'localhost') {
    throw new Error('INVITE_BASE_URL_MUST_USE_HTTPS');
  }
  const allowedOrigins = Array.isArray(options.allowedOrigins) ? options.allowedOrigins.map(value => new URL(value).origin) : [];
  if (!allowedOrigins.includes(parsedBase.origin)) throw new Error('INVITE_BASE_URL_NOT_ALLOWED');

  const token = crypto.randomBytes(32).toString('base64url');
  const pin = String(crypto.randomInt(0, 100000000)).padStart(8, '0');
  const secret = secretKey(options.secret);
  const tokenHash = digest(`token:${inviteId}:${token}`, secret);
  const pinHash = digest(`pin:${inviteId}:${pin}`, secret);
  const url = new URL('/collaborate', parsedBase);
  url.hash = `invite=${encodeURIComponent(token)}`;

  return Object.freeze({
    invite: Object.freeze({
      schemaVersion: 'collaboration-invite.v1',
      inviteId,
      operationId,
      role,
      invitedBy,
      tokenHash,
      pinHash,
      status: 'PENDING',
      attempts: 0,
      maxAttempts: MAX_PIN_ATTEMPTS,
      createdAt: now.toISOString(),
      expiresAt,
      acceptedBy: null,
      acceptedOrganizationId: null
    }),
    share: Object.freeze({
      url: url.toString(),
      pin,
      pinMustBeSharedSeparately: true
    })
  });
}

function signGuestSession(payload, secret) {
  const header = Buffer.from(JSON.stringify({ alg: 'HS256', typ: 'FIA-GUEST' })).toString('base64url');
  const body = Buffer.from(JSON.stringify(payload)).toString('base64url');
  const data = `${header}.${body}`;
  const signature = crypto.createHmac('sha256', secretKey(secret)).update(data).digest('base64url');
  return `${data}.${signature}`;
}

export function verifyCollaborationInvitation(invite, credentials = {}, options = {}) {
  if (!invite || invite.schemaVersion !== 'collaboration-invite.v1') throw new Error('INVALID_INVITE_RECORD');
  normalizeRole(invite.role);
  const now = validDate(options.now || new Date().toISOString(), 'INVALID_INVITE_NOW');
  if (invite.status !== 'PENDING') return Object.freeze({ verified: false, reason: 'INVITE_NOT_PENDING', invite });
  if (Number(invite.attempts) >= Number(invite.maxAttempts || MAX_PIN_ATTEMPTS)) {
    return Object.freeze({ verified: false, reason: 'INVITE_LOCKED', invite: Object.freeze({ ...invite, status: 'LOCKED' }) });
  }
  if (validDate(invite.expiresAt, 'INVALID_INVITE_EXPIRY') <= now) {
    return Object.freeze({ verified: false, reason: 'INVITE_EXPIRED', invite: Object.freeze({ ...invite, status: 'EXPIRED' }) });
  }

  const secret = secretKey(options.secret);
  const tokenHash = digest(`token:${invite.inviteId}:${String(credentials.token ?? '')}`, secret);
  const pinHash = digest(`pin:${invite.inviteId}:${String(credentials.pin ?? '')}`, secret);
  const valid = safeEqual(tokenHash, invite.tokenHash) && safeEqual(pinHash, invite.pinHash);
  if (!valid) {
    const attempts = Number(invite.attempts || 0) + 1;
    return Object.freeze({
      verified: false,
      reason: attempts >= Number(invite.maxAttempts || MAX_PIN_ATTEMPTS) ? 'INVITE_LOCKED' : 'INVITE_CREDENTIALS_INVALID',
      invite: Object.freeze({ ...invite, attempts, status: attempts >= Number(invite.maxAttempts || MAX_PIN_ATTEMPTS) ? 'LOCKED' : 'PENDING' })
    });
  }

  const sessionId = required(options.sessionId || crypto.randomUUID(), 'GUEST_SESSION_ID_REQUIRED', 80);
  const requestedTtl = Number(options.sessionTtlSeconds) || GUEST_SESSION_TTL_SECONDS;
  const ttlSeconds = Math.max(300, Math.min(requestedTtl, MAX_GUEST_SESSION_TTL_SECONDS));
  const expiresAt = new Date(now.getTime() + ttlSeconds * 1000).toISOString();
  const guestSession = Object.freeze({
    schemaVersion: 'collaboration-guest-session.v1',
    sessionId,
    inviteId: invite.inviteId,
    operationId: invite.operationId,
    role: invite.role,
    guestActorReference: `guest:${invite.inviteId}:${sessionId}`,
    issuedAt: now.toISOString(),
    expiresAt,
    allowedActions: GUEST_ACTIONS[invite.role],
    visibleFields: GUEST_VISIBLE_FIELDS,
    accountRequired: false,
    organizationMembershipRequired: false,
    financialDataVisible: false,
    otherCompanyDataVisible: false,
    accessBoundary: 'EDGE_FUNCTION_ONLY',
    storageAccess: 'SCOPED_PRIVATE_UPLOAD_ONLY'
  });
  const sessionToken = signGuestSession(guestSession, secret);
  return Object.freeze({
    verified: true,
    reason: 'INVITE_VERIFIED',
    nextStep: 'GUEST_SESSION_READY',
    guestSession,
    sessionToken,
    invite: Object.freeze({ ...invite, status: 'CONSUMED', consumedAt: now.toISOString(), activeSessionId: sessionId })
  });
}

export function verifyGuestCollaborationSession(token, options = {}) {
  const parts = String(token || '').split('.');
  if (parts.length !== 3) throw new Error('INVALID_GUEST_SESSION_TOKEN');
  const [header, body, signature] = parts;
  let headerPayload;
  try { headerPayload = JSON.parse(Buffer.from(header, 'base64url').toString('utf8')); }
  catch { throw new Error('INVALID_GUEST_SESSION_HEADER'); }
  if (headerPayload.alg !== 'HS256' || headerPayload.typ !== 'FIA-GUEST') throw new Error('INVALID_GUEST_SESSION_HEADER');
  const data = `${header}.${body}`;
  const expected = crypto.createHmac('sha256', secretKey(options.secret)).update(data).digest('base64url');
  const a = Buffer.from(signature);
  const b = Buffer.from(expected);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) throw new Error('INVALID_GUEST_SESSION_SIGNATURE');
  let payload;
  try {
    payload = JSON.parse(Buffer.from(body, 'base64url').toString('utf8'));
  } catch {
    throw new Error('INVALID_GUEST_SESSION_PAYLOAD');
  }
  if (payload.schemaVersion !== 'collaboration-guest-session.v1') throw new Error('INVALID_GUEST_SESSION_VERSION');
  const now = validDate(options.now || new Date().toISOString(), 'INVALID_GUEST_SESSION_NOW');
  if (validDate(payload.expiresAt, 'INVALID_GUEST_SESSION_EXPIRY') <= now) throw new Error('GUEST_SESSION_EXPIRED');
  if (!GUEST_ACTIONS[payload.role] || JSON.stringify(payload.allowedActions) !== JSON.stringify(GUEST_ACTIONS[payload.role])) {
    throw new Error('GUEST_SESSION_SCOPE_INVALID');
  }
  if (payload.accountRequired !== false || payload.organizationMembershipRequired !== false
      || payload.financialDataVisible !== false || payload.otherCompanyDataVisible !== false
      || payload.accessBoundary !== 'EDGE_FUNCTION_ONLY') {
    throw new Error('GUEST_SESSION_BOUNDARY_INVALID');
  }
  return Object.freeze(payload);
}

export function authorizeGuestCollaborationAction(session, action, options = {}) {
  if (!session || session.schemaVersion !== 'collaboration-guest-session.v1') throw new Error('INVALID_GUEST_SESSION');
  if (session.status === 'REVOKED' || options.revoked === true) throw new Error('GUEST_SESSION_REVOKED');
  if (!GUEST_ACTIONS[session.role] || JSON.stringify(session.allowedActions) !== JSON.stringify(GUEST_ACTIONS[session.role])) throw new Error('GUEST_SESSION_SCOPE_INVALID');
  if (validDate(session.expiresAt, 'INVALID_GUEST_SESSION_EXPIRY') <= validDate(options.now || new Date().toISOString(), 'INVALID_GUEST_SESSION_NOW')) {
    throw new Error('GUEST_SESSION_EXPIRED');
  }
  const normalized = String(action || '').trim().toUpperCase();
  if (!GUEST_ACTIONS[session.role]?.includes(normalized)) throw new Error('GUEST_ACTION_NOT_ALLOWED');
  return Object.freeze({ allowed: true, operationId: session.operationId, role: session.role, action: normalized, accessBoundary: 'EDGE_FUNCTION_ONLY' });
}

export function revokeGuestCollaborationSession(session, input = {}) {
  if (!session || session.schemaVersion !== 'collaboration-guest-session.v1') throw new Error('INVALID_GUEST_SESSION');
  const revokedBy = required(input.actorId, 'REVOCATION_ACTOR_REQUIRED', 80);
  return Object.freeze({ ...session, status: 'REVOKED', revokedBy, revokedAt: validDate(input.revokedAt || new Date().toISOString(), 'INVALID_REVOCATION_TIME').toISOString() });
}

export function revokeCollaborationInvitation(invite, input = {}) {
  if (!invite || invite.schemaVersion !== 'collaboration-invite.v1') throw new Error('INVALID_INVITE_RECORD');
  required(input.actorId, 'REVOCATION_ACTOR_REQUIRED', 80);
  if (invite.status !== 'PENDING') {
    throw new Error('INVITE_CANNOT_BE_REVOKED');
  }
  return Object.freeze({ ...invite, status: 'REVOKED', revokedBy: String(input.actorId), revokedAt: validDate(input.revokedAt || new Date().toISOString(), 'INVALID_REVOCATION_TIME').toISOString() });
}
