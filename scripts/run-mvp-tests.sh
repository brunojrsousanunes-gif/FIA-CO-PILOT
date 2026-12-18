#!/usr/bin/env bash
set -euo pipefail

# Current public surface
node tests/solo-first-collaboration.test.mjs
node tests/guest-collaboration-edge-contract.test.mjs
node tests/guest-pin-generator.test.mjs
node tests/guest-evidence-access.test.mjs
node tests/guest-collaboration-page.test.mjs
node tests/solo-first-owner-ui.test.mjs
node tests/pages-public-private-boundary.test.mjs
node tests/pilot-supabase-environment.test.mjs
node tests/company-inventory-mvp.test.mjs
node tests/private-operation-center-synthetic-isolation.test.mjs
node tests/homepage-v2.test.mjs
node tests/original-business-interface.test.mjs
node tests/unified-app.test.js
node tests/security-skill-alignment.test.mjs
node tests/action-index-legal.test.js
node tests/v1-consolidation-scan.test.js
node tests/fia-guide.test.mjs
node tests/first-contact-ui.test.mjs
node tests/first-contact-payment-automation.test.mjs
node tests/fia-skills-search.test.mjs
node tests/contracts-provider-onboarding.test.mjs
node tests/fia-chat-layout.test.mjs
node tests/fia-piggy-interaction.test.mjs
node tests/fia-mobile-entry.test.mjs
node tests/service-worker-cache.test.mjs
node tests/homepage-role-visuals.test.mjs
node tests/supabase-browser-config.test.mjs
node tests/frontend-idempotency.test.mjs
node tests/architecture-boundaries.test.mjs
node tests/pilot-access.test.mjs
node tests/pilot-security-hardening.test.mjs
node tests/pilot-negative-security-contracts.test.mjs
node tests/pilot-temporary-access-grants.test.mjs
node tests/pilot-access-ui-integration.test.mjs
node tests/security-definer-api-boundary.test.mjs
node tests/ceo-business-registration-contract.test.mjs
node tests/company-authority-and-partner-search-contract.test.mjs
node tests/platform-company-governance-contract.test.mjs
node tests/synthetic-operation-draft-ui.test.mjs
node tests/real-enterprise-operation-ui.test.mjs
node tests/progressive-intake.test.mjs
node tests/document-requirements.test.mjs
node tests/synthetic-fixture-contract.test.mjs

# Compliance architecture
node tests/compliance-gate.test.mjs
node tests/party-classification.test.mjs
node tests/sensitive-data-policy.test.mjs
node tests/versioned-contract.test.mjs
node tests/data-subject-rights.test.mjs
node tests/notice-action.test.mjs
node tests/evidence-metadata.test.mjs
node tests/dac7-readiness.test.mjs
node tests/accessibility-release-gate.test.mjs
node tests/project-legal-profile.test.mjs
node tests/zero-cost-prepilot.test.mjs
node tests/synthetic-failure-drills.test.mjs
node tests/owner-input-register.test.mjs
node tests/synthetic-operation-lifecycle.test.mjs
node tests/synthetic-assurance-report.test.mjs
node scripts/run-synthetic-operation-assurance.mjs >/dev/null
node tests/audit-snapshot-adversarial.test.mjs
node tests/synthetic-adversarial-campaign.test.mjs
node scripts/run-synthetic-adversarial-campaign.mjs >/dev/null
node tests/verified-operation-backup.test.mjs
node tests/synthetic-operational-resilience.test.mjs
node scripts/run-synthetic-resilience-campaign.mjs >/dev/null
node tests/synthetic-fraud-dispute.test.mjs
node scripts/run-synthetic-fraud-disputes.mjs >/dev/null
node tests/consolidated-simulation-report.test.mjs
node scripts/run-consolidated-simulation-report.mjs >/dev/null

node tests/controlled-prepilot.test.mjs
node scripts/run-controlled-prepilot.mjs >/dev/null

node tests/prepilot-blocker-resolution.test.mjs
node scripts/run-prepilot-blocker-resolution.mjs >/dev/null

node tests/secure-intake.test.mjs
node scripts/run-secure-intake.mjs >/dev/null

node tests/counsel-review-scope.test.mjs

# Legal and transport requirements that remain source-of-truth inputs
node tests/legal-2a.test.js
node tests/legal-2bc.test.js
node tests/legal-2d.test.js
node tests/special-transport.test.js
node tests/animal-transport.test.js
node tests/transport-service-role.test.js
node tests/prepilot-legal-readiness.test.mjs

# Current core / preproduction contracts
node tests/core-operation-contract.test.mjs
node tests/preprod-repository-contract.test.mjs
node tests/preprod-org-access-boundary.test.mjs
node tests/preprod-audit-evidence-contract.test.mjs
node tests/preprod-technical-gate.test.mjs
node tests/preprod-observability-recovery.test.mjs
node tests/preprod-session-token.test.mjs
node tests/preprod-client-service.test.mjs
node tests/kill-switch.test.mjs
node tests/retention-policy.test.mjs
node tests/incident-response.test.mjs
node tests/authorized-ai-context.test.mjs
node tests/interaction-risk-engine.test.mjs
node tests/human-presence-check.test.mjs
node tests/first-contact-gate.test.mjs
node tests/hierarchy-security-access.test.mjs
node tests/hierarchy-scoped-operation-service.test.mjs

# FIA Recover / Founding Demonstrator contracts
node tests/recover-engine.test.mjs
node tests/recover-outcomes.test.mjs
node tests/recover-action-gate.test.mjs
node tests/recover-pilot-readiness.test.mjs
node tests/recover-demo.test.mjs
node tests/proof-pack-access.test.mjs
node tests/proof-pack-viewer-context.test.mjs
node tests/operation-economics.test.mjs
node tests/cost-circuit-breaker.test.mjs

# FIA Trust Transaction / permanent financial boundary
node tests/financial-boundary.test.mjs
node tests/financial-copy-boundary.test.mjs
node tests/trust-security-levels.test.mjs
node tests/information-access-levels.test.mjs
node tests/trust-value-framework.test.mjs
node tests/trust-control-evidence.test.mjs
node tests/trust-control-evidence-policy.test.mjs
node tests/trust-evidence-manifest.test.mjs
node tests/trust-capability-search.test.mjs
node tests/purchase-search-transparency.test.mjs
node tests/trust-transaction.test.mjs
node tests/trust-client-view.test.mjs
node tests/trust-client-control-evidence.test.mjs
node tests/trust-transaction-private-demo.test.mjs

# FIA Trust Entry / discovery / low-data entry
node tests/trust-entry.test.mjs
node tests/trust-entry-l1-package.test.mjs
node tests/entry-scenario-selector.test.mjs
node tests/trust-entry-scenarios.test.mjs
node tests/local-shadow.test.mjs
node tests/data-steward-delegation.test.mjs
node tests/trust-entry-private-demo.test.mjs
node tests/commercial-readiness-trust.test.mjs

# End-to-end internal rehearsal across diversified entry scenarios
node tests/synthetic-pilot-rehearsal.test.mjs
