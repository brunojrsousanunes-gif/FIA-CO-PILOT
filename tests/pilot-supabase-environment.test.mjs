import assert from 'node:assert/strict';
import fs from 'node:fs';

const read=path=>fs.readFileSync(path,'utf8');
const testProject='fsqekjbjmewzdozwvqgt';
const productionProject='etttredbkbcgqwciipls';

const config=read('frontend/js/supabase-public-config.js');
const privateHtml=read('frontend/operation-center-private.html');
const headers=read('frontend/_headers');
const guestCollaboration=read('frontend/guest-collaboration.html');

assert.match(config,new RegExp(testProject+'\\.supabase\\.co'),
  'Pilot browser config must point to FIA-CO-TEST.');
assert.doesNotMatch(config,new RegExp(productionProject),
  'Pilot browser config must never point to production.');
assert.match(privateHtml,new RegExp('connect-src https://'+testProject+'\\.supabase\\.co'),
  'Private app CSP must allow the TEST project.');
assert.doesNotMatch(privateHtml,new RegExp(productionProject),
  'Private app CSP must not allow the production project.');
assert.match(headers,new RegExp('connect-src[^\\n]*https://'+testProject+'\\.supabase\\.co'),
  'Pages response CSP must allow the TEST project.');
assert.match(guestCollaboration,new RegExp('connect-src[^>]*https://'+testProject+'\\.supabase\\.co'),
  'Guest collaboration on the pilot preview must also use TEST.');
assert.doesNotMatch(guestCollaboration,new RegExp(productionProject),
  'Guest collaboration must not connect to production from the pilot preview.');
assert.doesNotMatch(headers,new RegExp(productionProject),
  'Pages response CSP must not allow the production project.');
assert.doesNotMatch(config,/service_role|sb_secret_/i,
  'Browser config must never contain a Supabase secret key.');

function collectFrontendTextFiles(directory){
  const files=[];
  for(const entry of fs.readdirSync(directory,{withFileTypes:true})){
    const fullPath=directory+'/'+entry.name;
    if(entry.isDirectory())files.push(...collectFrontendTextFiles(fullPath));
    else if(entry.name==='_headers'||/\\.(?:html|js|mjs|json)$/.test(entry.name))files.push(fullPath);
  }
  return files;
}
for(const path of collectFrontendTextFiles('frontend')){
  assert.doesNotMatch(read(path),new RegExp(productionProject),
    `Pilot preview frontend must not reference production: ${path}`);
}

console.log('pilot Supabase environment isolation: OK');
