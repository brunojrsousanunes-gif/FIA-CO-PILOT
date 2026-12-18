import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const html=readFileSync(new URL('../frontend/operation-center-private.html',import.meta.url),'utf8');
const js=readFileSync(new URL('../frontend/js/operation-center-private.js',import.meta.url),'utf8');
const migration=readFileSync(new URL('../supabase/migrations/20261210130000_create_synthetic_three_party_operation_draft.sql',import.meta.url),'utf8');

for(const field of ['data-create-owner','data-create-seller','data-create-carrier','data-create-buyer']){
 assert.match(html,new RegExp(field));
}
assert.match(html,/data-operation-create-form/);
assert.match(js,/create_synthetic_operation_draft/);
assert.match(js,/getPendingRequestKey\('create_synthetic_operation_draft'/);
assert.match(js,/new Set\(\[seller,carrier,buyer\]\)\.size!==3/);
assert.match(js,/is_synthetic=eq\.true/);
assert.match(migration,/is_synthetic=true/);
assert.match(migration,/generated_reference,btrim\(target_title\),'invited'/);
assert.match(migration,/member_role in \('ceo','admin','manager'\)/);
assert.match(migration,/set search_path = ''/);
assert.match(migration,/revoke all on function public\.create_synthetic_operation_draft[\s\S]*from public, anon/);
assert.match(migration,/grant execute on function public\.create_synthetic_operation_draft[\s\S]*to authenticated/);
assert.match(js,/rpc\/create_synthetic_operation_draft/,'El formulario sintético debe seguir llamando exclusivamente a su RPC sintético.');
assert.match(js,/ui\.createForm\?\.addEventListener\('submit',submitOperationDraft\)/,'El formulario sintético debe conservar su propio manejador.');

console.log('Synthetic three-party draft UI contract passed');
