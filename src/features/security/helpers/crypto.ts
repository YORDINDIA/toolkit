// WebCrypto primitives: hashes, HMAC, JWT and asymmetric keys.
// No DOM access at module load. Unsupported algorithms throw specific errors.

export type HashAlg = "SHA-1" | "SHA-256" | "SHA-384" | "SHA-512";

export function toHex(bytes: Uint8Array): string {
  return [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");
}

export function fromBase64Url(s: string): Uint8Array {
  const pad = s.length % 4 === 0 ? "" : "=".repeat(4 - (s.length % 4));
  const raw = atob(s.replace(/-/g, "+").replace(/_/g, "/") + pad);
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
  return out;
}

export function toBase64Url(bytes: Uint8Array): string {
  let s = "";
  for (let i = 0; i < bytes.length; i += 8192) s += String.fromCharCode(...bytes.subarray(i, i + 8192));
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export function utf8(s: string): Uint8Array { return new TextEncoder().encode(s); }

/** Copy into a fresh ArrayBuffer so WebCrypto accepts it under strict DOM types. */
function ab(bytes: Uint8Array): ArrayBuffer {
  const out = new ArrayBuffer(bytes.byteLength);
  new Uint8Array(out).set(bytes);
  return out;
}

export async function hashBytes(bytes: Uint8Array, alg: HashAlg): Promise<string> {
  if (!globalThis.crypto?.subtle) throw new Error("WebCrypto is unavailable in this context.");
  return toHex(new Uint8Array(await crypto.subtle.digest(alg, ab(bytes))));
}

export async function hmacBytes(bytes: Uint8Array, keyText: string, alg: HashAlg): Promise<string> {
  if (!globalThis.crypto?.subtle) throw new Error("WebCrypto is unavailable in this context.");
  const key = await crypto.subtle.importKey("raw", ab(utf8(keyText)), { name: "HMAC", hash: alg }, false, ["sign"]);
  return toHex(new Uint8Array(await crypto.subtle.sign("HMAC", key, ab(bytes))));
}

const JWT_ALGS: Record<string, HashAlg> = { HS256: "SHA-256", HS384: "SHA-384", HS512: "SHA-512" };

export function decodeJwt(token: string): { header: unknown; payload: unknown; signature: string; signingInput: string } {
  const parts = token.trim().split(".");
  if (parts.length !== 3) throw new Error("A JWT must have three base64url segments.");
  try {
    return {
      header: JSON.parse(new TextDecoder().decode(fromBase64Url(parts[0]))),
      payload: JSON.parse(new TextDecoder().decode(fromBase64Url(parts[1]))),
      signature: parts[2],
      signingInput: `${parts[0]}.${parts[1]}`,
    };
  } catch {
    throw new Error("The JWT segments are not valid base64url JSON.");
  }
}

export async function verifyHmacJwt(token: string, secret: string): Promise<boolean> {
  const { header, signature, signingInput } = decodeJwt(token);
  const alg = (header as { alg?: string })?.alg ?? "";
  const hash = JWT_ALGS[alg];
  if (!hash) throw new Error(`Only HMAC JWTs (HS256/HS384/HS512) are verified here. Received ${alg || "no alg"}.`);
  const key = await crypto.subtle.importKey("raw", ab(utf8(secret)), { name: "HMAC", hash }, false, ["sign"]);
  const sig = new Uint8Array(await crypto.subtle.sign("HMAC", key, ab(utf8(signingInput))));
  const expected = toBase64Url(sig);
  return expected === signature;
}

export async function signHmacJwt(payload: unknown, secret: string, alg: string): Promise<string> {
  const hash = JWT_ALGS[alg];
  if (!hash) throw new Error(`Unsupported HMAC algorithm: ${alg}.`);
  const header = toBase64Url(utf8(JSON.stringify({ alg, typ: "JWT" })));
  const body = toBase64Url(utf8(JSON.stringify(payload)));
  const input = `${header}.${body}`;
  const key = await crypto.subtle.importKey("raw", ab(utf8(secret)), { name: "HMAC", hash }, false, ["sign"]);
  const sig = new Uint8Array(await crypto.subtle.sign("HMAC", key, ab(utf8(input))));
  return `${input}.${toBase64Url(sig)}`;
}

export interface KeyPairResult {
  algorithm: string;
  publicJwk: JsonWebKey;
  privateJwk: JsonWebKey;
  publicPem: string;
  privatePem: string;
  sshPublic: string;
  fingerprintSha256: string;
  notice: string;
}

export type KeyKind = "rsa" | "ecdsa" | "ed25519";

export async function generateKeyPair(kind: KeyKind, bits = 2048): Promise<KeyPairResult> {
  if (!globalThis.crypto?.subtle) throw new Error("WebCrypto is unavailable in this context.");
  let pair: CryptoKeyPair;
  try {
    if (kind === "rsa") {
      if (bits < 2048) throw new Error("RSA keys below 2048 bits are not offered.");
      pair = await crypto.subtle.generateKey(
        { name: "RSASSA-PKCS1-v1_5", modulusLength: bits, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
        true, ["sign", "verify"],
      );
    } else if (kind === "ecdsa") {
      pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
    } else {
      pair = await crypto.subtle.generateKey({ name: "Ed25519" }, true, ["sign", "verify"]);
    }
  } catch (err) {
    if (kind === "ed25519" && (err as Error)?.name === "NotSupportedError") {
      const { keygenAsync } = await import("@noble/ed25519");
      const { secretKey, publicKey } = await keygenAsync();
      const publicJwk = { kty: "OKP", crv: "Ed25519", ext: true, x: toBase64Url(publicKey) };
      return formatPair(kind, { ...publicJwk, key_ops: ["verify"] },
        { ...publicJwk, key_ops: ["sign"], d: toBase64Url(secretKey) }, bits);
    }
    const message = (err as Error)?.message ?? "";
    throw new Error(kind === "ed25519"
      ? `Ed25519 is not available in this browser. ${message}`.trim()
      : `Key generation failed: ${message}`);
  }
  const publicJwk = await crypto.subtle.exportKey("jwk", pair.publicKey);
  const privateJwk = await crypto.subtle.exportKey("jwk", pair.privateKey);
  return formatPair(kind, publicJwk, privateJwk, bits);
}

async function formatPair(kind: KeyKind, publicJwk: JsonWebKey, privateJwk: JsonWebKey, bits: number): Promise<KeyPairResult> {
  const publicPem = jwkToPem(publicJwk, false);
  const privatePem = jwkToPem(privateJwk, true);
  const sshPublic = toSshPublic(kind, publicJwk);
  const raw = kind === "ed25519"
    ? fromBase64Url(publicJwk.x ?? "")
    : kind === "ecdsa"
      ? concat(fromBase64Url(publicJwk.x ?? ""), fromBase64Url(publicJwk.y ?? ""))
      : concat(fromBase64Url(publicJwk.e ?? ""), fromBase64Url(publicJwk.n ?? ""));
  const fingerprint = await hashBytes(raw, "SHA-256");
  return {
    algorithm: kind === "rsa" ? `RSA-${bits}` : kind === "ecdsa" ? "ECDSA P-256" : "Ed25519",
    publicJwk, privateJwk, publicPem, privatePem, sshPublic,
    fingerprintSha256: fingerprint.match(/.{2}/g)?.join(":") ?? fingerprint,
    notice: "PEM keys are SPKI (public) and PKCS#8 (private). SSH private keys in OpenSSH format need bcrypt KDF and are not generated here; convert the PKCS#8 key with ssh-keygen if needed.",
  };
}

function concat(a: Uint8Array, b: Uint8Array): Uint8Array {
  const out = new Uint8Array(a.length + b.length);
  out.set(a, 0); out.set(b, a.length);
  return out;
}

function derLength(n: number): Uint8Array {
  if (n < 128) return new Uint8Array([n]);
  const bytes: number[] = [];
  let v = n;
  while (v > 0) { bytes.unshift(v & 0xff); v >>= 8; }
  return new Uint8Array([0x80 | bytes.length, ...bytes]);
}

function der(tag: number, content: Uint8Array): Uint8Array {
  const len = derLength(content.length);
  const out = new Uint8Array(1 + len.length + content.length);
  out[0] = tag; out.set(len, 1); out.set(content, 1 + len.length);
  return out;
}

function pem(label: string, derBytes: Uint8Array): string {
  const body = (btoa(String.fromCharCode(...derBytes)).match(/.{1,64}/g) ?? []).join("\n");
  return `-----BEGIN ${label}-----\n${body}\n-----END ${label}-----\n`;
}

function jwkToPem(jwk: JsonWebKey, privateKey: boolean): string {
  const oid = jwk.crv === "P-256"
    ? fromHex("06082A8648CE3D030107")
    : jwk.kty === "OKP"
      ? fromHex("06032B6570")
      : fromHex("06092A864886F70D010101");
  const algId = der(0x30, jwk.kty === "OKP" ? oid : concat(oid, der(0x05, new Uint8Array(0))));
  if (!privateKey) {
    const bitString = der(0x03, concat(new Uint8Array([0]), jwkToSpkiRaw(jwk)));
    return pem("PUBLIC KEY", der(0x30, concat(algId, bitString)));
  }
  const raw = jwkToPkcs8Raw(jwk);
  const version = der(0x02, new Uint8Array([0]));
  const octets = der(0x04, raw);
  const inner = der(0x30, concat(version, concat(algId, octets)));
  return pem("PRIVATE KEY", inner);
}

function jwkToSpkiRaw(jwk: JsonWebKey): Uint8Array {
  if (jwk.kty === "RSA") {
    return der(0x30, concat(der(0x02, stripLeadingZero(fromBase64Url(jwk.n ?? ""))), der(0x02, fromBase64Url(jwk.e ?? ""))));
  }
  if (jwk.kty === "EC") return concat(new Uint8Array([4]), concat(fromBase64Url(jwk.x ?? ""), fromBase64Url(jwk.y ?? "")));
  return fromBase64Url(jwk.x ?? "");
}

function jwkToPkcs8Raw(jwk: JsonWebKey): Uint8Array {
  if (jwk.kty === "RSA") {
    const n = stripLeadingZero(fromBase64Url(jwk.n ?? ""));
    const e = fromBase64Url(jwk.e ?? "");
    const d = stripLeadingZero(fromBase64Url(jwk.d ?? ""));
    const p = stripLeadingZero(fromBase64Url(jwk.p ?? ""));
    const q = stripLeadingZero(fromBase64Url(jwk.q ?? ""));
    const dp = fromBase64Url(jwk.dp ?? "");
    const dq = fromBase64Url(jwk.dq ?? "");
    const qi = fromBase64Url(jwk.qi ?? "");
    return der(0x30, [
      der(0x02, new Uint8Array([0])), der(0x02, n), der(0x02, e), der(0x02, d),
      der(0x02, p), der(0x02, q), der(0x02, dp), der(0x02, dq), der(0x02, qi),
    ].reduce((a, b) => concat(a, b), new Uint8Array(0)));
  }
  if (jwk.kty === "EC") {
    const d = stripLeadingZero(fromBase64Url(jwk.d ?? ""));
    const pub = concat(new Uint8Array([4]), concat(fromBase64Url(jwk.x ?? ""), fromBase64Url(jwk.y ?? "")));
    return der(0x30, concat(der(0x02, new Uint8Array([1])), concat(der(0x04, d), der(0x81, pub))));
  }
  // OKP (Ed25519): RFC 8410 private key is version 0 + 32-byte seed.
  return concat(new Uint8Array([0x04, 0x20]), fromBase64Url(jwk.d ?? ""));
}

function stripLeadingZero(b: Uint8Array): Uint8Array {
  let i = 0;
  while (i < b.length - 1 && b[i] === 0) i++;
  return b.subarray(i);
}

function fromHex(hexString: string): Uint8Array {
  const out = new Uint8Array(hexString.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(hexString.slice(i * 2, i * 2 + 2), 16);
  return out;
}

function sshString(bytes: Uint8Array): Uint8Array {
  const len = new Uint8Array(4);
  new DataView(len.buffer).setUint32(0, bytes.length, false);
  return concat(len, bytes);
}

function toSshPublic(kind: KeyKind, jwk: JsonWebKey): string {
  if (kind === "ed25519") {
    const blob = concat(sshString(utf8("ssh-ed25519")), sshString(fromBase64Url(jwk.x ?? "")));
    return `ssh-ed25519 ${btoa(String.fromCharCode(...blob))}`;
  }
  if (kind === "ecdsa") {
    const blob = concat(sshString(utf8("ecdsa-sha2-nistp256")), concat(sshString(utf8("nistp256")), sshString(concat(new Uint8Array([4]), concat(fromBase64Url(jwk.x ?? ""), fromBase64Url(jwk.y ?? ""))))));
    return `ecdsa-sha2-nistp256 ${btoa(String.fromCharCode(...blob))}`;
  }
  const e = fromBase64Url(jwk.e ?? "");
  const n = stripLeadingZero(fromBase64Url(jwk.n ?? ""));
  const nPadded = n[0] & 0x80 ? concat(new Uint8Array([0]), n) : n;
  const blob = concat(sshString(utf8("ssh-rsa")), concat(sshString(e), sshString(nPadded)));
  return `ssh-rsa ${btoa(String.fromCharCode(...blob))}`;
}
