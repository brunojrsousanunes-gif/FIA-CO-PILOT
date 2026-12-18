import assert from "node:assert/strict";
import { generateEightDigitPin } from "../supabase/functions/guest-collaboration/pin-generator.mjs";

function sequence(...values) {
  let index = 0;
  return (bytes) => {
    assert.equal(bytes.byteLength, 4);
    assert.ok(index < values.length, "unexpected extra random draw");
    new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength)
      .setUint32(0, values[index++], false);
  };
}

assert.equal(generateEightDigitPin(sequence(0)), "00000000");
assert.equal(generateEightDigitPin(sequence(42)), "00000042");
assert.equal(generateEightDigitPin(sequence(4_199_999_999)), "99999999");

let draws = 0;
const afterRejectedMaximum = sequence(0xffff_ffff, 42);
const pinAfterRejectedMaximum = generateEightDigitPin((bytes) => {
  draws += 1;
  afterRejectedMaximum(bytes);
});
assert.equal(pinAfterRejectedMaximum, "00000042");
assert.equal(draws, 2, "out-of-range uint32 values must be rejected");

let boundaryDraws = 0;
const afterRejectedBoundary = sequence(4_200_000_000, 123);
const boundaryPin = generateEightDigitPin((bytes) => {
  boundaryDraws += 1;
  afterRejectedBoundary(bytes);
});
assert.equal(boundaryPin, "00000123");
assert.equal(boundaryDraws, 2, "the rejection boundary must be exclusive");

for (const pin of [
  generateEightDigitPin(sequence(0)),
  generateEightDigitPin(sequence(42)),
  generateEightDigitPin(sequence(4_199_999_999)),
]) {
  assert.match(pin, /^\d{8}$/);
}

console.log("guest-pin-generator: PASS");
