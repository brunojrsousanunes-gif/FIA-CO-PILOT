import assert from 'node:assert/strict';
import {
  createSoloFirstDraft,
  createCollaborationInvitation,
  verifyCollaborationInvitation,
  verifyGuestCollaborationSession,
  authorizeGuestCollaborationAction,
  revokeGuestCollaborationSession,
  revokeCollaborationInvitation
} from '../core/operations/solo-first-collaboration.mjs';

const secret = 'test-only-secret-with-at-least-thirty-two-bytes';
const now = '2026-12-03T10:00:00.000Z';
const draft = createSoloFirstDraft({
  operationId: 'op-1',
  ownerOrganizationId: 'org-owner',
  actorId: 'user-1',
  ownerRole: 'seller',
  title: 'Entrega de maquinaria',
  createdAt: now
});
assert.equal(draft.collaborationMode, 'SOLO_FIRST');
assert.equal(draft.participants.length, 1);
assert.equal(draft.participants[0].status, 'accepted');
assert.deepEqual(draft.pendingRoles, ['carrier', 'buyer']);
assert.equal(draft.externalActionsTaken, false);
assert.equal(draft.requiresServerAuthorization, true);
assert.throws(() => createSoloFirstDraft({ ...draft, actorId: 'user-1', ownerRole: 'admin' }), /INVALID_PARTICIPANT_ROLE/);
assert.throws(() => createSoloFirstDraft({ ...draft, actorId: 'user-1', ownerRole: 'seller', title: 'ab' }), /INVALID_OPERATION_TITLE/);

const created = createCollaborationInvitation({
  inviteId: 'invite-1', operationId: 'op-1', invitedBy: 'user-1', role: 'carrier'
}, {
  secret, now, baseUrl: 'https://fia-co.example', allowedOrigins: ['https://fia-co.example']
});
assert.equal(created.invite.status, 'PENDING');
const token = new URL(created.share.url).hash.slice('#invite='.length);
assert.notEqual(created.invite.tokenHash, token);
assert.notEqual(created.invite.pinHash, created.share.pin);
assert.equal(created.share.pinMustBeSharedSeparately, true);
assert.equal(new URL(created.share.url).search, '');
assert.ok(new URL(created.share.url).hash.startsWith('#invite='));
assert.equal(new URL(created.share.url).protocol, 'https:');

const verified = verifyCollaborationInvitation(created.invite, { token, pin: created.share.pin }, { secret, now });
assert.equal(verified.verified, true);
assert.equal(verified.nextStep, 'GUEST_SESSION_READY');
assert.equal(verified.invite.status, 'CONSUMED');
assert.equal(verifyCollaborationInvitation(verified.invite, { token, pin: created.share.pin }, { secret, now }).reason, 'INVITE_NOT_PENDING');
assert.equal(verified.guestSession.accountRequired, false);
assert.equal(verified.guestSession.organizationMembershipRequired, false);
assert.equal(verified.guestSession.financialDataVisible, false);
assert.equal(verified.guestSession.otherCompanyDataVisible, false);
assert.equal(verified.guestSession.accessBoundary, 'EDGE_FUNCTION_ONLY');
assert.ok(verified.guestSession.allowedActions.includes('UPLOAD_DELIVERY_PHOTO'));
const decodedSession = verifyGuestCollaborationSession(verified.sessionToken, { secret, now });
assert.equal(decodedSession.operationId, 'op-1');
assert.equal(authorizeGuestCollaborationAction(decodedSession, 'UPLOAD_DELIVERY_PHOTO', { now }).allowed, true);
assert.throws(() => authorizeGuestCollaborationAction(decodedSession, 'VIEW_FINANCIALS', { now }), /GUEST_ACTION_NOT_ALLOWED/);
const revokedSession = revokeGuestCollaborationSession(decodedSession, { actorId: 'owner-user', revokedAt: now });
assert.throws(() => authorizeGuestCollaborationAction(revokedSession, 'CONFIRM_DELIVERY', { now }), /GUEST_SESSION_REVOKED/);
assert.throws(() => verifyGuestCollaborationSession(verified.sessionToken, { secret, now: '2026-12-03T10:20:00.000Z' }), /GUEST_SESSION_EXPIRED/);

const failed = verifyCollaborationInvitation(created.invite, { token, pin: '00000000' }, { secret, now });
assert.equal(failed.verified, false);
assert.equal(failed.invite.attempts, 1);
assert.equal(failed.reason, 'INVITE_CREDENTIALS_INVALID');

let locked = created.invite;
for (let i = 0; i < 5; i++) {
  locked = verifyCollaborationInvitation(locked, { token: 'wrong', pin: 'wrong' }, { secret, now }).invite;
}
assert.equal(locked.status, 'LOCKED');
assert.equal(verifyCollaborationInvitation(locked, { token, pin: created.share.pin }, { secret, now }).reason, 'INVITE_NOT_PENDING');

const expired = verifyCollaborationInvitation(created.invite, { token, pin: created.share.pin }, {
  secret, now: '2026-12-07T10:00:00.000Z'
});
assert.equal(expired.reason, 'INVITE_EXPIRED');
assert.equal(expired.invite.status, 'EXPIRED');

const revoked = revokeCollaborationInvitation(created.invite, { actorId: 'user-1', revokedAt: now });
assert.equal(revoked.status, 'REVOKED');
assert.equal(revoked.revokedBy, 'user-1');
assert.throws(() => revokeCollaborationInvitation(revoked, { actorId: 'user-1' }), /INVITE_CANNOT_BE_REVOKED/);
assert.throws(() => createCollaborationInvitation({ inviteId: 'x', operationId: 'op', invitedBy: 'u', role: 'buyer' }, {
  secret, now, baseUrl: 'http://example.test', allowedOrigins: ['http://example.test']
}), /INVITE_BASE_URL_MUST_USE_HTTPS/);
assert.throws(() => createCollaborationInvitation({ inviteId: 'x', operationId: 'op', invitedBy: 'u', role: 'buyer' }, {
  secret: 'short', now, baseUrl: 'https://fia-co.example', allowedOrigins: ['https://fia-co.example']
}), /COLLABORATION_SECRET_TOO_SHORT/);

console.log('solo-first-collaboration: PASS');
