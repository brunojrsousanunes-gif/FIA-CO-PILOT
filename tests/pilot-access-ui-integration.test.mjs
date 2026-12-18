import assert from 'node:assert/strict';
import fs from 'node:fs';

const html = fs.readFileSync('frontend/operation-center-private.html', 'utf8');
const app = fs.readFileSync('frontend/js/operation-center-private.js', 'utf8');
const runner = fs.readFileSync('scripts/run-mvp-tests.sh', 'utf8');

const allowedCodes = ['SYN-NARINO', 'SYN-RECALVO', 'SYN-AGRICOLA-MORENO'];
const selector = html.match(/<select data-access-company required>([\s\S]*?)<\/select>/);
assert.ok(selector, 'pilot access selector must exist');
const optionCodes = [...selector[1].matchAll(/<option value="([^"]+)"/g)].map((match) => match[1]);
assert.deepEqual(optionCodes, allowedCodes, 'pilot selector must contain exactly the three TEST allowlisted organizations');

assert.match(html, /data-access-request-state[^>]*role="status"[^>]*aria-live="polite"/,
  'pilot request state must be announced accessibly');
assert.match(html, /data-access-request[^>]*hidden/,
  'pilot request form must start hidden until an authenticated session is rendered');
assert.match(html, /operation-center-private\\.js\\?v=pilot-access-ui-v1/,
  'the private UI script cache key must change with the pilot access integration');

assert.match(app, /const PILOT_DEMO_CODES\s*=\s*new Set\(\['SYN-NARINO','SYN-RECALVO','SYN-AGRICOLA-MORENO'\]\)/,
  'frontend must enforce the same three-code allowlist');
assert.match(app, /function renderAccessState\(\)[\s\S]*?state\.memberships\.find\([\s\S]*?member_role==='member'[\s\S]*?PILOT_DEMO_CODES\.has\([\s\S]*?ui\.accessRequest\.hidden=false/,
  'authenticated users without an active pilot membership must see the request form');
assert.match(app, /function renderAccessState\(\)[\s\S]*?if\(pilotMembership\)[\s\S]*?ui\.accessRequest\.hidden=true/,
  'active pilot members must not be prompted to request access again');
assert.match(app, /function renderAccessState\(\)[\s\S]*?latestRequest\?\.status==='pending'[\s\S]*?ui\.accessRequestForm\.hidden=true/,
  'pending requests must be shown without allowing duplicate submissions');
assert.match(app, /async function requestPilotAccess\(displayName,demoCode\)[\s\S]*?PILOT_DEMO_CODES\.has\(demoCode\)/,
  'RPC submission must independently reject non-allowlisted demo codes');
assert.match(app, /async function submitAccessRequest\(event\)[\s\S]*?PILOT_DEMO_CODES\.has\(demoCode\)/,
  'form submission must validate the allowlist before calling the RPC');
assert.ok(runner.includes('node tests/pilot-access-ui-integration.test.mjs'),
  'new pilot access UI contract test must be part of the standard test runner');

console.log('pilot access UI integration contract: ok');
