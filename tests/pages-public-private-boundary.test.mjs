import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { resolvePublicOutputPath } from '../scripts/public-output-path.mjs';

const root=process.cwd();
const read=rel=>fs.readFileSync(path.join(root,rel),'utf8');
const allowlist=read('config/pages-public-allowlist.txt')
  .split(/\r?\n/).map(line=>line.trim()).filter(line=>line&&!line.startsWith('#'));

const authenticatedAppPaths=[
  'operation-center-private.html',
  'css/operation-center-private.css',
  'css/pilot-access.css',
  'js/operation-center-private.js',
  'js/supabase-browser-client.js'
];
for(const rel of authenticatedAppPaths){
  assert.ok(allowlist.includes(rel),`Authenticated app asset must be published: ${rel}`);
}
assert.ok(!allowlist.includes('js/account-access.js'),'The disconnected duplicate login must not be published.');
assert.ok(!allowlist.includes('css/account-access.css'),'The disconnected duplicate login stylesheet must not be published.');

const access=read('frontend/access.html');
const privateHtml=read('frontend/operation-center-private.html');
const privateJs=read('frontend/js/operation-center-private.js');
const browserClient=read('frontend/js/supabase-browser-client.js');
assert.match(access,/url=operation-center-private\.html/);
assert.match(privateHtml,/name="robots" content="noindex,nofollow,noarchive"/);
assert.match(privateHtml,/data-login-form/);
assert.match(privateHtml,/data-register-form/);
assert.match(privateHtml,/data-private-app hidden/);
assert.match(privateHtml,/connect-src https:\/\/fsqekjbjmewzdozwvqgt\.supabase\.co/);
assert.match(privateJs,/supabase\.signInWithPassword/);
assert.match(privateJs,/supabase\.signUp/);
assert.match(privateJs,/async function refreshSession/);
assert.match(privateJs,/supabase\.signOut/);
assert.doesNotMatch(privateJs,/localStorage/);
assert.match(browserClient,/SECRET_KEY_PATTERNS/,'The browser client must reject secret-key formats.');
const publicConfig=read('frontend/js/supabase-public-config.js');
assert.doesNotMatch(publicConfig,/service_role|sb_secret_/i,'No secret key material may be emitted in public configuration.');
assert.match(publicConfig,/fsqekjbjmewzdozwvqgt\.supabase\.co/);

const tempRoot=fs.mkdtempSync(path.join(os.tmpdir(),'fia-pages-boundary-'));
const output=path.join(tempRoot,'artifact');
try{
  assert.equal(resolvePublicOutputPath(root,'pages-public'),path.join(root,'pages-public'));
  assert.equal(resolvePublicOutputPath(root,'.pages-public-test'),path.join(root,'.pages-public-test'));
  assert.equal(resolvePublicOutputPath(root,output),output);
  for(const unsafePath of ['.','frontend','docs',path.dirname(root),os.tmpdir()]){
    assert.throws(()=>resolvePublicOutputPath(root,unsafePath),/UNSAFE_PUBLIC_OUTPUT_PATH/,
      `Unsafe output path should be rejected: ${unsafePath}`);
  }
  const build=spawnSync(process.execPath,[path.join(root,'scripts/build-pages-public.mjs'),output],{cwd:root,encoding:'utf8'});
  assert.equal(build.status,0,`Pages build failed: ${build.stderr||build.stdout}`);
  for(const rel of authenticatedAppPaths){
    assert.ok(fs.existsSync(path.join(output,rel)),`Authenticated app asset missing from artifact: ${rel}`);
  }
  assert.ok(fs.existsSync(path.join(output,'index.html')),'Public homepage missing from artifact');
  assert.ok(fs.existsSync(path.join(output,'operation-center.html')),'Public demo missing from artifact');
  assert.ok(fs.existsSync(path.join(output,'access.html')),'Access redirect missing from artifact');
}finally{
  fs.rmSync(tempRoot,{recursive:true,force:true});
}
console.log('public app shell, authenticated access boundary and safe output path: ok');
