// F0.6: the Web Crypto verifier, against a made-up Apple-like chain (no network).
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import * as x509 from "npm:@peculiar/x509@1.12.3";
import { CompactSign } from "npm:jose@5.9.6";
import { AppleJwsError, verifyAppleJws } from "./apple_jws.ts";

const alg = { name: "ECDSA", namedCurve: "P-256", hash: "SHA-256" };
const from = new Date("2025-01-01"), to = new Date("2030-01-01");
const marker = (oid: string) => new x509.Extension(oid, false, new Uint8Array([5, 0]));

async function makeChain({ leafMarker = true } = {}) {
  const rootKeys = await crypto.subtle.generateKey(alg, true, ["sign", "verify"]);
  const root = await x509.X509CertificateGenerator.createSelfSigned({
    serialNumber: "01", name: "CN=Test Root", notBefore: from, notAfter: to, signingAlgorithm: alg, keys: rootKeys,
    extensions: [new x509.BasicConstraintsExtension(true, undefined, true)],
  });
  const interKeys = await crypto.subtle.generateKey(alg, true, ["sign", "verify"]);
  const inter = await x509.X509CertificateGenerator.create({
    serialNumber: "02", subject: "CN=Test Intermediate", issuer: root.subject, notBefore: from, notAfter: to,
    signingAlgorithm: alg, publicKey: interKeys.publicKey, signingKey: rootKeys.privateKey,
    extensions: [new x509.BasicConstraintsExtension(true, 0, true), marker("1.2.840.113635.100.6.2.1")],
  });
  const leafKeys = await crypto.subtle.generateKey(alg, true, ["sign", "verify"]);
  const leaf = await x509.X509CertificateGenerator.create({
    serialNumber: "03", subject: "CN=Test Leaf", issuer: inter.subject, notBefore: from, notAfter: to,
    signingAlgorithm: alg, publicKey: leafKeys.publicKey, signingKey: interKeys.privateKey,
    extensions: leafMarker ? [marker("1.2.840.113635.100.6.11.1")] : [],
  });
  const b64 = (c: x509.X509Certificate) => btoa(String.fromCharCode(...new Uint8Array(c.rawData)));
  const sign = (payload: unknown) =>
    new CompactSign(new TextEncoder().encode(JSON.stringify(payload)))
      .setProtectedHeader({ alg: "ES256", x5c: [b64(leaf), b64(inter), b64(root)] })
      .sign(leafKeys.privateKey);
  return { rootDer: new Uint8Array(root.rawData), sign };
}

const PAYLOAD = { bundleId: "com.barryxyz.spoilnot", environment: "Sandbox", signedDate: Date.UTC(2026, 11, 9) };

Deno.test("a valid chain and signature decode to the payload", async () => {
  const { rootDer, sign } = await makeChain();
  assertEquals(await verifyAppleJws(await sign(PAYLOAD), [rootDer]), PAYLOAD);
});

Deno.test("a chain from another root is rejected", async () => {
  const { sign } = await makeChain();
  const other = await makeChain();
  await assertRejects(async () => verifyAppleJws(await sign(PAYLOAD), [other.rootDer]), AppleJwsError, "Apple root");
});

Deno.test("a changed payload is rejected", async () => {
  const { rootDer, sign } = await makeChain();
  const [h, , s] = (await sign(PAYLOAD)).split(".");
  const forged = btoa(JSON.stringify({ ...PAYLOAD, productId: "free" })).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
  await assertRejects(() => verifyAppleJws(`${h}.${forged}.${s}`, [rootDer]), AppleJwsError, "bad signature");
});

Deno.test("a leaf without Apple's marker is rejected", async () => {
  const { rootDer, sign } = await makeChain({ leafMarker: false });
  await assertRejects(async () => verifyAppleJws(await sign(PAYLOAD), [rootDer]), AppleJwsError, "markers");
});

Deno.test("data signed outside the certificates' dates is rejected", async () => {
  const { rootDer, sign } = await makeChain();
  await assertRejects(
    async () => verifyAppleJws(await sign({ ...PAYLOAD, signedDate: Date.UTC(2031, 0, 1) }), [rootDer]),
    AppleJwsError,
    "signing time",
  );
});
