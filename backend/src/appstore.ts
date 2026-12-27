// App Store purchases: checking that a signed transaction really came from Apple.
//
// StoreKit 2 hands the phone each purchase as a JWS (a signed JSON). Its header
// carries three certificates: Apple's signing certificate, Apple's intermediate, and
// Apple Root CA - G3. We check that the root is Apple's (by fingerprint), that each
// certificate is signed by the next, that the first two are the kinds Apple uses for
// App Store receipts, and that the JWS is signed by the first. Then the payload can be
// trusted. Nothing here calls Apple, so no keys or secrets are needed.

/** SHA-256 of Apple Root CA - G3 (https://www.apple.com/certificateauthority/). */
export const APPLE_ROOT_G3_SHA256 =
  "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179";

// Extensions Apple puts on the App Store receipt signing certificate and its intermediate.
const RECEIPT_SIGNING_OID = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x63, 0x64, 0x06, 0x0b, 0x01]; // 1.2.840.113635.100.6.11.1
const WWDR_INTERMEDIATE_OID = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x63, 0x64, 0x06, 0x02, 0x01]; // 1.2.840.113635.100.6.2.1

const P256 = [0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07]; // 1.2.840.10045.3.1.7
const P384 = [0x2b, 0x81, 0x04, 0x00, 0x22]; // 1.3.132.0.34
const ECDSA_SHA256 = [0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x02];
const ECDSA_SHA384 = [0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x03];

export class StoreError extends Error {}

/** The parts of a transaction the backend uses. */
export type StoreTransaction = {
  originalTransactionId: string;
  transactionId: string;
  productId: string;
  bundleId: string;
  expiresDate?: number;   // ms since 1970
  revocationDate?: number;
  environment: string;    // "Production" | "Sandbox" | "Xcode"
};

/** Checks a StoreKit 2 signed transaction and returns what it says. */
export async function verifyTransaction(
  jws: string,
  options: { rootSha256?: string } = {},
): Promise<StoreTransaction> {
  const payload = await verifySigned(jws, options);
  const str = (k: string) => (typeof payload[k] === "string" ? (payload[k] as string) : "");
  const num = (k: string) => (typeof payload[k] === "number" ? (payload[k] as number) : undefined);
  const out: StoreTransaction = {
    originalTransactionId: str("originalTransactionId"),
    transactionId: str("transactionId"),
    productId: str("productId"),
    bundleId: str("bundleId"),
    expiresDate: num("expiresDate"),
    revocationDate: num("revocationDate"),
    environment: str("environment"),
  };
  if (!out.originalTransactionId || !out.productId || !out.bundleId) throw new StoreError("missing fields");
  return out;
}

/** Anything Apple signs this way (transactions, App Store Server Notifications): checks it, returns the payload. */
export async function verifySigned(
  jws: string,
  options: { rootSha256?: string } = {},
): Promise<Record<string, unknown>> {
  const parts = jws.split(".");
  if (parts.length !== 3) throw new StoreError("not a JWS");
  let header: { alg?: string; x5c?: unknown };
  let payload: Record<string, unknown>;
  try {
    header = JSON.parse(text(parts[0]));
    payload = JSON.parse(text(parts[1]));
  } catch {
    throw new StoreError("unreadable");
  }
  if (header.alg !== "ES256") throw new StoreError("unexpected algorithm");
  if (!Array.isArray(header.x5c) || header.x5c.length !== 3 || !header.x5c.every((c) => typeof c === "string")) {
    throw new StoreError("no certificate chain");
  }
  const [leaf, intermediate, root] = (header.x5c as string[]).map((c) => parseCertificate(base64Bytes(c)));

  const fingerprint = hex(new Uint8Array(await crypto.subtle.digest("SHA-256", root.der)));
  if (fingerprint !== (options.rootSha256 ?? APPLE_ROOT_G3_SHA256)) throw new StoreError("not Apple's root");
  if (!contains(leaf.tbs, RECEIPT_SIGNING_OID)) throw new StoreError("not a receipt signing certificate");
  if (!contains(intermediate.tbs, WWDR_INTERMEDIATE_OID)) throw new StoreError("not Apple's intermediate");
  if (!(await signedBy(intermediate, root)) || !(await signedBy(leaf, intermediate))) {
    throw new StoreError("broken certificate chain");
  }

  const key = await importKey(leaf);
  const valid = await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" }, key.key, base64urlBytes(parts[2]),
    new TextEncoder().encode(`${parts[0]}.${parts[1]}`));
  if (!valid) throw new StoreError("bad signature");
  return payload;
}

// MARK: - Certificates (just enough DER)

type Certificate = {
  der: Uint8Array;
  tbs: Uint8Array;          // the signed part, with its header
  signatureAlg: Uint8Array; // the algorithm's OID
  signature: Uint8Array;    // DER SEQUENCE { r, s }
  spki: Uint8Array;         // SubjectPublicKeyInfo, with its header
  curve: Uint8Array;        // the key's curve OID
};

type Element = { tag: number; start: number; contentStart: number; end: number };

function element(bytes: Uint8Array, at: number): Element {
  if (at + 2 > bytes.length) throw new StoreError("bad certificate");
  const tag = bytes[at];
  let length = bytes[at + 1];
  let contentStart = at + 2;
  if (length & 0x80) {
    const count = length & 0x7f;
    if (count === 0 || count > 4) throw new StoreError("bad certificate");
    length = 0;
    for (let i = 0; i < count; i++) length = length * 256 + bytes[at + 2 + i];
    contentStart += count;
  }
  const end = contentStart + length;
  if (end > bytes.length) throw new StoreError("bad certificate");
  return { tag, start: at, contentStart, end };
}

function children(bytes: Uint8Array, parent: Element): Element[] {
  const out: Element[] = [];
  let at = parent.contentStart;
  while (at < parent.end) {
    const child = element(bytes, at);
    out.push(child);
    at = child.end;
  }
  return out;
}

function parseCertificate(der: Uint8Array): Certificate {
  const top = element(der, 0);
  const [tbsEl, algEl, sigEl] = children(der, top);
  if (!tbsEl || !algEl || !sigEl || sigEl.tag !== 0x03) throw new StoreError("bad certificate");
  const tbsParts = children(der, tbsEl);
  // TBSCertificate: [0] version?, serial, signature, issuer, validity, subject, subjectPublicKeyInfo, ...
  const offset = tbsParts[0]?.tag === 0xa0 ? 1 : 0;
  const spkiEl = tbsParts[offset + 5];
  if (!spkiEl) throw new StoreError("bad certificate");
  const [keyAlgEl] = children(der, spkiEl);
  const keyAlgParts = children(der, keyAlgEl);
  const curveEl = keyAlgParts[1];
  const algOid = children(der, algEl)[0];
  if (!curveEl || !algOid) throw new StoreError("bad certificate");
  return {
    der,
    tbs: der.slice(tbsEl.start, tbsEl.end),
    signatureAlg: der.slice(algOid.contentStart, algOid.end),
    signature: der.slice(sigEl.contentStart + 1, sigEl.end), // skip the BIT STRING's unused-bits byte
    spki: der.slice(spkiEl.start, spkiEl.end),
    curve: der.slice(curveEl.contentStart, curveEl.end),
  };
}

async function importKey(cert: Certificate): Promise<{ key: CryptoKey; size: number }> {
  const curve = same(cert.curve, P256) ? "P-256" : same(cert.curve, P384) ? "P-384" : null;
  if (!curve) throw new StoreError("unexpected key");
  const key = await crypto.subtle.importKey("spki", cert.spki, { name: "ECDSA", namedCurve: curve }, false, ["verify"]);
  return { key, size: curve === "P-256" ? 32 : 48 };
}

async function signedBy(cert: Certificate, issuer: Certificate): Promise<boolean> {
  const hash = same(cert.signatureAlg, ECDSA_SHA256) ? "SHA-256" : same(cert.signatureAlg, ECDSA_SHA384) ? "SHA-384" : null;
  if (!hash) throw new StoreError("unexpected signature");
  const { key, size } = await importKey(issuer);
  return crypto.subtle.verify({ name: "ECDSA", hash }, key, rawSignature(cert.signature, size), cert.tbs);
}

/** DER SEQUENCE { INTEGER r, INTEGER s } → r ‖ s, each padded to the curve's size. */
function rawSignature(der: Uint8Array, size: number): Uint8Array {
  const sequence = element(der, 0);
  const [r, s] = children(der, sequence);
  if (!r || !s) throw new StoreError("bad signature");
  const out = new Uint8Array(size * 2);
  for (const [i, part] of [r, s].entries()) {
    let value = der.slice(part.contentStart, part.end);
    while (value.length > size && value[0] === 0) value = value.slice(1);
    if (value.length > size) throw new StoreError("bad signature");
    out.set(value, i * size + (size - value.length));
  }
  return out;
}

// MARK: - Helpers

function same(a: Uint8Array, b: number[]): boolean {
  return a.length === b.length && a.every((x, i) => x === b[i]);
}

function contains(haystack: Uint8Array, needle: number[]): boolean {
  outer: for (let i = 0; i + needle.length <= haystack.length; i++) {
    for (let j = 0; j < needle.length; j++) if (haystack[i + j] !== needle[j]) continue outer;
    return true;
  }
  return false;
}

function hex(bytes: Uint8Array): string {
  return [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");
}

function base64Bytes(base64: string): Uint8Array {
  return Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
}

function base64urlBytes(part: string): Uint8Array {
  return base64Bytes(part.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(part.length / 4) * 4, "="));
}

function text(part: string): string {
  return new TextDecoder().decode(base64urlBytes(part));
}
