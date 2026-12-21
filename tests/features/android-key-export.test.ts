// @vitest-environment node
import { sign, verify } from "node:crypto";
import { expect, it, vi } from "vitest";
import { generateKeyPair } from "../../src/features/security/helpers/crypto";

it.each([false, true])("exports interoperable Ed25519 PEMs with fallback %s", async fallback => {
  if (fallback) vi.spyOn(crypto.subtle, "generateKey").mockRejectedValueOnce(new DOMException("Unsupported", "NotSupportedError"));
  try {
    const keys = await generateKeyPair("ed25519");
    const message = Buffer.from("ToolKit compatibility test");
    expect(verify(null, message, keys.publicPem, sign(null, message, keys.privatePem))).toBe(true);
  } finally {
    vi.restoreAllMocks();
  }
});
