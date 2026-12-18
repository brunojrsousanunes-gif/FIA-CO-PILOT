import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { webcrypto } from 'node:crypto';

function storageMock(){
  const values=new Map();
  return {
    values,
    getItem(key){return values.has(key)?values.get(key):null;},
    setItem(key,value){values.set(key,String(value));},
    removeItem(key){values.delete(key);}
  };
}

function loadHelper(source,startMarker,endMarker,context){
  const start=source.indexOf(startMarker);
  const end=source.indexOf(endMarker,start);
  assert.ok(start>=0&&end>start,'idempotency helper block must exist');
  vm.runInNewContext(source.slice(start,end),context);
}

const privateSource=readFileSync('frontend/js/operation-center-private.js','utf8');
const privateStorage=storageMock();
const privateContext={
  crypto:webcrypto,TextEncoder,sessionStorage:privateStorage,
  state:{user:{id:'user-a'}}
};
loadHelper(privateSource,'const pendingRequestKeys=new Map();','function setMessage',privateContext);

const payload={operation:'op-1',amount:125};
const first=await privateContext.getPendingRequestKey('reserve_inventory_item',payload);
const retry=await privateContext.getPendingRequestKey('reserve_inventory_item',payload);
assert.equal(retry.key,first.key,'same user and payload must reuse a pending key');

const reloadedContext={
  crypto:webcrypto,TextEncoder,sessionStorage:privateStorage,
  state:{user:{id:'user-a'}}
};
loadHelper(privateSource,'const pendingRequestKeys=new Map();','function setMessage',reloadedContext);
const afterReload=await reloadedContext.getPendingRequestKey('reserve_inventory_item',payload);
assert.equal(afterReload.key,first.key,'session storage must preserve the key across a page reload');

reloadedContext.state.user.id='user-b';
const otherUser=await reloadedContext.getPendingRequestKey('reserve_inventory_item',payload);
assert.notEqual(otherUser.key,first.key,'different accounts must never share pending keys');

const changedPayload=await reloadedContext.getPendingRequestKey('reserve_inventory_item',{...payload,amount:250});
assert.notEqual(changedPayload.key,otherUser.key,'changed payloads must receive different keys');

reloadedContext.state.user.id='user-a';
reloadedContext.clearPendingRequestKey(afterReload.storageKey);
const afterSuccess=await reloadedContext.getPendingRequestKey('reserve_inventory_item',payload);
assert.notEqual(afterSuccess.key,first.key,'a confirmed action must not reuse its completed key');

const publicDemoSource=readFileSync('frontend/js/operation-center.js','utf8');
assert.doesNotMatch(publicDemoSource,/pendingBackendRequestKey|SUPABASE_PUBLISHABLE_KEY|service_role/,
  'the public synthetic demo must not contain backend idempotency or credentials');

console.log('frontend idempotency key lifecycle: PASS');
