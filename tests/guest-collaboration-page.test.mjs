import assert from "node:assert/strict";
import fs from "node:fs";

const html = fs.readFileSync("frontend/guest-collaboration.html", "utf8");
const js = fs.readFileSync("frontend/js/guest-collaboration.js", "utf8");
const css = fs.readFileSync("frontend/css/guest-collaboration.css", "utf8");
const config = fs.readFileSync("frontend/js/supabase-public-config.js", "utf8");
const allowlist = fs.readFileSync("config/pages-public-allowlist.txt", "utf8")
  .split(/\r?\n/).map(line => line.trim());

for (const path of [
  "guest-collaboration.html",
  "css/guest-collaboration.css",
  "js/guest-collaboration.js",
]) assert.ok(!allowlist.includes(path), `Guest collaboration must stay unpublished until its Edge Function is deployed: ${path}`);

assert.match(html, /name="robots" content="noindex,nofollow,noarchive"/);
assert.match(html, /name="referrer" content="no-referrer"/);
assert.match(html, /script-src 'self'/);
assert.doesNotMatch(html, /script-src[^"]*unsafe-inline/);
assert.match(html, /data-redeem-form/);
assert.match(html, /data-event-form/);
assert.match(html, /data-upload-form/);
assert.match(html, /accept="image\/jpeg,image\/png,application\/pdf"/);
assert.match(js, /from "\.\/supabase-public-config\.js"/);
assert.match(config, /sb_publishable_/);
assert.doesNotMatch(config, /sb_secret_|service_role/i);
assert.match(js, /apikey: SUPABASE_PUBLISHABLE_KEY/);
assert.doesNotMatch(js, /Authorization\s*:/i);
assert.doesNotMatch(js, /SUPABASE_SERVICE_ROLE_KEY|sb_secret_/i);
assert.match(js, /guest_view/);
assert.match(js, /guest_event/);
assert.match(js, /guest_upload/);
assert.match(js, /resume_invitation/);
assert.match(js, /request_key: pendingEventRequest\.key/);
assert.match(js, /history\.replaceState/);
assert.doesNotMatch(js, /innerHTML|insertAdjacentHTML/);
assert.match(css, /@media\(max-width:600px\)/);

console.log("guest-collaboration-page: PASS");
