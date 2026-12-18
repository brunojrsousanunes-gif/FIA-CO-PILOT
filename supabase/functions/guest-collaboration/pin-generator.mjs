const UINT32_RANGE = 0x1_0000_0000;
const PIN_SPACE = 100_000_000;
const ACCEPTED_LIMIT = Math.floor(UINT32_RANGE / PIN_SPACE) * PIN_SPACE;

/**
 * Generate an unbiased eight-digit PIN using Web Crypto.
 * fillRandomBytes is injectable only to make rejection/edge cases testable.
 */
export function generateEightDigitPin(
  fillRandomBytes = (bytes) => crypto.getRandomValues(bytes),
) {
  for (;;) {
    const bytes = new Uint8Array(4);
    fillRandomBytes(bytes);
    const value = new DataView(
      bytes.buffer,
      bytes.byteOffset,
      bytes.byteLength,
    ).getUint32(0, false);

    if (value < ACCEPTED_LIMIT) {
      return String(value % PIN_SPACE).padStart(8, "0");
    }
  }
}
