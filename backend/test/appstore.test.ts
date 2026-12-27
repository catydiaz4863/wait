// Checking App Store transactions: a made-up certificate chain shaped like Apple's
// (made once with openssl; the root's fingerprint stands in for Apple Root CA - G3).
import { describe, expect, it } from "vitest";
import { StoreError, verifyTransaction } from "../src/appstore";

const ROOT = "MIIBuTCCAUCgAwIBAgIUJeKc82XMgGPBz1IIZMCUx2d58bYwCgYIKoZIzj0EAwMwFDESMBAGA1UEAwwJVGVzdCBSb290MB4XDTI2MTIyNzA1NDgwM1oXDTM2MTIyNDA1NDgwM1owFDESMBAGA1UEAwwJVGVzdCBSb290MHYwEAYHKoZIzj0CAQYFK4EEACIDYgAE31lcO828ornTxiuR7M/l6bOVPU1DS9GoDivPiLMAYaA7RZJJdaDhRAEgsfKEfiOIVIp6+BHAajEQJ7W6RSL7yMBDIPsYiEvr33GgJ2XRDKSsTNLZC84QOdiCejDeMLtJo1MwUTAdBgNVHQ4EFgQUNfyNAQP9WK9nxrHcdYyU1Y/IOOEwHwYDVR0jBBgwFoAUNfyNAQP9WK9nxrHcdYyU1Y/IOOEwDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjOPQQDAwNnADBkAjBIYrIokWWco33jrxHqp8NeBW2VHletgIdZ5OU8OrjR64gi1tOCc9aK2adfm1Nk3CICMAQI72cDVGVTHQLrDInHLzkvozuANN88KIY9spTqsBM1SBnCK9/4LzMF0PL9QixFuw==";
const INTERMEDIATE = "MIIB1DCCAVqgAwIBAgIUfw5TOG+YO0fEa0b1+huC7lXakQswCgYIKoZIzj0EAwMwFDESMBAGA1UEAwwJVGVzdCBSb290MB4XDTI2MTIyNzA1NDgwM1oXDTM2MTIyNDA1NDgwM1owHDEaMBgGA1UEAwwRVGVzdCBJbnRlcm1lZGlhdGUwdjAQBgcqhkjOPQIBBgUrgQQAIgNiAARcfGN7KzMsMFp0WnxhEobQk40B807Smd8RWG8hj90F/p1VQxOTfDWtY2dIUuPKdf6JQ8kzLAnoFR5vO6RGt8m3vTRFsPAd98N7ul5M3pLdgp0y4jG33fsL1MDdzUp7t/ejZTBjMA8GA1UdEwEB/wQFMAMBAf8wEAYKKoZIhvdjZAYCAQQCBQAwHQYDVR0OBBYEFDw2y+QHsqDOuFEitm9D7ZK/jMhfMB8GA1UdIwQYMBaAFDX8jQED/VivZ8ax3HWMlNWPyDjhMAoGCCqGSM49BAMDA2gAMGUCMQC1gidMHjz4fmhfM0Y+5C0JsrotVm6tPV/+juTAWBCl3XdcY9qKnJ6t6iPY0il20UwCMEyTZRRb1xSpw7+hMjwKdDkH2LHuhLsK9OSeuIxn9QGTI5/uBBi7bWmHt/Dy/jU+Fw==";
const LEAF = "MIIBpzCCASygAwIBAgIUdb0RPeZ/OysCqjdv+FsOY9wNA9cwCgYIKoZIzj0EAwIwHDEaMBgGA1UEAwwRVGVzdCBJbnRlcm1lZGlhdGUwHhcNMjYxMjI3MDU0ODAzWhcNMzYxMjI0MDU0ODAzWjAUMRIwEAYDVQQDDAlUZXN0IExlYWYwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAATVrGxNn1jrMKaV57McMLJOwyyRMvwAqC+BYGgJ75BGqtd//isyYxaVbT84ezjIkJtzIn7xQ63W/q9ixH8xJA6xo1QwUjAQBgoqhkiG92NkBgsBBAIFADAdBgNVHQ4EFgQUn3lgsdbCN7GlzNhSucaP1V1Ty2cwHwYDVR0jBBgwFoAUPDbL5AeyoM64USK2b0Ptkr+MyF8wCgYIKoZIzj0EAwIDaQAwZgIxAP67wZY1Xw1nFWznXxYIJLUQcxEMgsADMN2RcInUOPpwukfpvEmEl5Gkc1rVgS+1nwIxAPM/Jpl69dIGLagcQp5lcg076ytPqOEj+E8mFkOT3FDG0ByD8qVZzTO9UJpNlh3Cvg==";
/** The same leaf key, but without Apple's receipt-signing extension. */
const PLAIN_LEAF = "MIIBSjCB0QIUdb0RPeZ/OysCqjdv+FsOY9wNA9gwCgYIKoZIzj0EAwIwHDEaMBgGA1UEAwwRVGVzdCBJbnRlcm1lZGlhdGUwHhcNMjYxMjI3MDU0ODAzWhcNMzYxMjI0MDU0ODAzWjAUMRIwEAYDVQQDDAlUZXN0IExlYWYwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAATVrGxNn1jrMKaV57McMLJOwyyRMvwAqC+BYGgJ75BGqtd//isyYxaVbT84ezjIkJtzIn7xQ63W/q9ixH8xJA6xMAoGCCqGSM49BAMCA2gAMGUCMGeQyUdQORuw0161/0KX3XMDt8RjqLcIf6nufG1KNjC9nFeOc0EVyONEoUOOE1dL6AIxAOD/41x/pxrncEQCvjJSvXPzkHoerjYSrPDTigqLuskhniO1Pn/unXSq1Dlc39kv8A==";
const LEAF_KEY = "MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgeBKn/q3NLeJwMbxk6Vk61uhQb/t1uu7D56dPhzhT4pmhRANCAATVrGxNn1jrMKaV57McMLJOwyyRMvwAqC+BYGgJ75BGqtd//isyYxaVbT84ezjIkJtzIn7xQ63W/q9ixH8xJA6x";
const ROOT_SHA256 = "e23f103f6dd9d24f264828ab670b9430c4dae8fbe65dd31c6b642b7cfb86a2c9";

const transaction = {
  originalTransactionId: "2000000111", transactionId: "2000000222",
  productId: "com.waitplanner.wait.plus.monthly", bundleId: "com.waitplanner.wait",
  expiresDate: Date.parse("2027-02-01T00:00:00Z"), environment: "Production",
};

function b64url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function sign(payload: object, x5c = [LEAF, INTERMEDIATE, ROOT]): Promise<string> {
  const der = Uint8Array.from(atob(LEAF_KEY), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const encode = (o: object) => b64url(new TextEncoder().encode(JSON.stringify(o)));
  const head = `${encode({ alg: "ES256", x5c })}.${encode(payload)}`;
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(head));
  return `${head}.${b64url(new Uint8Array(signature))}`;
}

describe("App Store transactions", () => {
  it("reads a transaction signed through the whole chain", async () => {
    const out = await verifyTransaction(await sign(transaction), { rootSha256: ROOT_SHA256 });
    expect(out).toMatchObject({
      originalTransactionId: "2000000111", productId: "com.waitplanner.wait.plus.monthly",
      bundleId: "com.waitplanner.wait", expiresDate: transaction.expiresDate, environment: "Production",
    });
  });

  it("refuses a chain that doesn't end at Apple's root", async () => {
    await expect(verifyTransaction(await sign(transaction))).rejects.toThrow("not Apple's root");
  });

  it("refuses a changed payload", async () => {
    const [head, , sig] = (await sign(transaction)).split(".");
    const forged = b64url(new TextEncoder().encode(JSON.stringify({ ...transaction, expiresDate: 9e12 })));
    await expect(verifyTransaction(`${head}.${forged}.${sig}`, { rootSha256: ROOT_SHA256 })).rejects.toThrow("bad signature");
  });

  it("refuses a certificate that isn't Apple's receipt-signing kind", async () => {
    await expect(verifyTransaction(await sign(transaction, [PLAIN_LEAF, INTERMEDIATE, ROOT]), { rootSha256: ROOT_SHA256 }))
      .rejects.toThrow("not a receipt signing certificate");
  });

  it("refuses a chain in the wrong order", async () => {
    await expect(verifyTransaction(await sign(transaction, [LEAF, ROOT, ROOT]), { rootSha256: ROOT_SHA256 }))
      .rejects.toThrow(StoreError);
  });

  it("refuses things that aren't transactions", async () => {
    await expect(verifyTransaction("nope")).rejects.toThrow("not a JWS");
    await expect(verifyTransaction(await sign({ hello: 1 }), { rootSha256: ROOT_SHA256 })).rejects.toThrow("missing fields");
  });
});
