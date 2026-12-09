// F0.6: Apple-signed data (StoreKit transactions, renewal info, server notifications) checked
// with Web Crypto only.
//
// Apple's App Store Server Library needs node:crypto's X509Certificate.verify / raw / toString,
// which the Supabase Edge runtime (Deno 2.1) doesn't implement ("Not implemented"). This does the
// same checks as that library without its online revocation (OCSP) step:
//   1. the x5c chain is leaf → intermediate → one of Apple's root certificates, each signature valid;
//   2. the intermediate is a CA and both carry Apple's marker extensions;
//   3. every certificate is valid at the time the data was signed (signedDate);
//   4. the JWS signature (ES256) is valid for the leaf's key.
// Callers then check bundle id, environment and app id.
import * as x509 from "npm:@peculiar/x509@1.12.3";
import { compactVerify, decodeProtectedHeader, importSPKI } from "npm:jose@5.9.6";

const LEAF_MARKER = "1.2.840.113635.100.6.11.1";
const INTERMEDIATE_MARKER = "1.2.840.113635.100.6.2.1";

export class AppleJwsError extends Error {}

export async function verifyAppleJws(jws: string, rootsDer: Uint8Array[]): Promise<Record<string, unknown>> {
  let header;
  try {
    header = decodeProtectedHeader(jws);
  } catch {
    throw new AppleJwsError("not a JWS");
  }
  if (header.alg !== "ES256") throw new AppleJwsError(`unexpected alg ${header.alg}`);
  const chain = header.x5c;
  if (!Array.isArray(chain) || chain.length !== 3) throw new AppleJwsError("certificate chain must have 3 entries");

  let leaf: x509.X509Certificate, intermediate: x509.X509Certificate;
  try {
    leaf = new x509.X509Certificate(chain[0]);
    intermediate = new x509.X509Certificate(chain[1]);
  } catch {
    throw new AppleJwsError("unreadable certificate");
  }
  const roots = rootsDer.map((d) => new x509.X509Certificate(new Uint8Array(d)));

  // 1. Chain up to a trusted Apple root (the root in x5c itself is ignored).
  let root: x509.X509Certificate | undefined;
  for (const r of roots) {
    if (intermediate.issuer === r.subject && await intermediate.verify({ publicKey: r, signatureOnly: true })) {
      root = r;
      break;
    }
  }
  if (!root) throw new AppleJwsError("intermediate not issued by an Apple root");
  if (leaf.issuer !== intermediate.subject || !(await leaf.verify({ publicKey: intermediate, signatureOnly: true }))) {
    throw new AppleJwsError("leaf not issued by the intermediate");
  }

  // 2. Apple's markers, and the intermediate is a CA.
  if (!intermediate.getExtension(x509.BasicConstraintsExtension)?.ca) throw new AppleJwsError("intermediate isn't a CA");
  if (!leaf.getExtension(LEAF_MARKER) || !intermediate.getExtension(INTERMEDIATE_MARKER)) {
    throw new AppleJwsError("missing Apple certificate markers");
  }

  // 4. The signature (before trusting signedDate from the payload).
  let payload: Record<string, unknown>;
  try {
    const key = await importSPKI(leaf.publicKey.toString("pem"), "ES256");
    const verified = await compactVerify(jws, key);
    payload = JSON.parse(new TextDecoder().decode(verified.payload));
  } catch {
    throw new AppleJwsError("bad signature");
  }

  // 3. Certificate dates at signing time.
  const at = typeof payload.signedDate === "number" ? new Date(payload.signedDate) : new Date();
  for (const c of [leaf, intermediate, root]) {
    if (c.notBefore > at || c.notAfter < at) throw new AppleJwsError("certificate not valid at signing time");
  }
  return payload;
}
