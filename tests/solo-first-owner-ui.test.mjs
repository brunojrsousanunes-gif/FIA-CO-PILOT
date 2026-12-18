import assert from "node:assert/strict";
import fs from "node:fs";

const html = fs.readFileSync("frontend/operation-center-private.html", "utf8");
const js = fs.readFileSync("frontend/js/operation-center-private.js", "utf8");
const css = fs.readFileSync("frontend/css/operation-center-private.css", "utf8");
const allowlist = fs.readFileSync("config/pages-public-allowlist.txt", "utf8")
  .split(/\r?\n/).map(line => line.trim());

assert.ok(allowlist.includes("operation-center-private.html"));
assert.ok(allowlist.includes("js/operation-center-private.js"));
assert.ok(allowlist.includes("css/operation-center-private.css"));
assert.ok(!allowlist.includes("guest-collaboration.html"), "guest access stays unpublished until its Edge Function is deployed");
assert.match(js,/if\(ui\.soloFirst\)ui\.soloFirst\.hidden=true/,"solo-first guest access must remain hidden until its Edge Function is deployed");
assert.match(html, /data-solo-first/);
assert.match(html, /data-solo-create/);
assert.match(html, /data-solo-invite/);
assert.match(html, /data-copy-invite-url/);
assert.match(html, /data-copy-invite-pin/);
assert.match(html, /data-solo-invitations/);
assert.match(html, /data-solo-events/);
assert.match(html, /data-solo-evidence/);
assert.match(js, /functions\/v1\/guest-collaboration/);
assert.match(js, /create_solo_first_draft/);
assert.match(js, /create_invitation/);
assert.match(js, /list_guest_invitations/);
assert.match(js, /list_guest_events/);
assert.match(js, /list_guest_evidence/);
assert.match(js, /revoke_invitation/);
assert.match(js, /Authorization:.*state\.accessToken/);
assert.match(js, /ownedOrganizationIds\.has\(item\.owner_organization_id\)/);
assert.match(js, /copySoloFirstField/);
assert.match(js, /No se ha enviado nada automáticamente/);
assert.doesNotMatch(js, /SUPABASE_SERVICE_ROLE_KEY|sb_secret_/i);
assert.doesNotMatch(js, /innerHTML|insertAdjacentHTML/);
assert.match(css, /\.solo-first-panel/);
assert.match(css, /@media\(max-width:760px\)/);

console.log("solo-first-owner-ui: PASS");
