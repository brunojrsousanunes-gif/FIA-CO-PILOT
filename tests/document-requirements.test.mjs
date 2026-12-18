import assert from 'node:assert/strict';
import { buildDocumentRequirementRequest } from '../core/identity/document-requirements.mjs';

const account = buildDocumentRequirementRequest({ task: 'account' });
assert.equal(account.documentTier, 'D1_BASIC');
assert.deepEqual(account.documents, []);
assert.equal(account.permissionGrant, false);
assert.equal(account.verificationPerformed, false);
assert.equal(account.persistencePerformed, false);

const provider = buildDocumentRequirementRequest({
  task: 'service_provider',
  conditions: {
    requiresFormalQualification: true,
    requiresSectorAuthorization: true,
    requiresInsuranceProof: true
  },
  alreadyVerifiedDocuments: ['insurance_evidence']
});
assert.deepEqual(provider.documents.map(item => item.key), [
  'business_activity_proof',
  'sector_authorization'
]);
assert.ok(provider.optionalProfileFields.every(item => item.required === false && item.voluntary === true));

const transport = buildDocumentRequirementRequest({
  task: 'transport_provider',
  conditions: { requiresTransportAuthorization: true, requiresInsuranceProof: true, requiresVehicleProof: true }
});
assert.equal(transport.documents.length, 3);
assert.equal(transport.documentTier, 'D2_ACTIVITY');

const relationship = buildDocumentRequirementRequest({ task: 'organization_relationship' });
assert.deepEqual(relationship.requiredControls.map(item => item.key), ['organization_admin_approval']);
assert.deepEqual(relationship.documents, []);

const highRisk = buildDocumentRequirementRequest({ task: 'high_risk_authority' });
assert.equal(highRisk.documentTier, 'D3_AUTHORITY');
assert.deepEqual(highRisk.documents.map(item => item.key), ['representation_authority']);
assert.deepEqual(highRisk.requiredControls.map(item => item.key), ['authorized_reviewer_approval']);

assert.throws(() => buildDocumentRequirementRequest({ task: 'unknown' }), /UNSUPPORTED_DOCUMENT_TASK/);
assert.throws(() => buildDocumentRequirementRequest({ task: 'account', alreadyVerifiedDocuments: 'insurance_evidence' }), /VERIFIED_DOCUMENTS_MUST_BE_ARRAY/);
assert.throws(() => buildDocumentRequirementRequest({ task: 'account', alreadyVerifiedDocuments: ['<script>'] }), /INVALID_DOCUMENT_KEY/);

console.log('Document requirement policy passed');
