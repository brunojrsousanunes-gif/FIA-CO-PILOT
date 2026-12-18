import assert from 'node:assert/strict';
import fs from 'node:fs';

const privateUi = fs.readFileSync('frontend/js/operation-center-private.js', 'utf8');

assert.doesNotMatch(
  privateUi,
  /operations\?select=[^'"]*amount_cents/i,
  'the operations list must not request the restricted financial amount column'
);
assert.match(
  privateUi,
  /operation_financials\?select=amount_cents/i,
  'the owner-scoped financial resource remains the source for authorized totals'
);
assert.match(
  privateUi,
  /finance\?money\(finance\.amount_cents\):'Solo visible para la empresa titular'/,
  'the UI must hide the total when the caller has no owner-scoped financial row'
);

console.log('Legacy private center finance RLS compatibility: PASS');
