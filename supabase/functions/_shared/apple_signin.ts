// F0.2: Sign in with Apple token revocation (App Review guideline 5.1.1(v): deleting an account
// must also revoke its Sign in with Apple tokens).
//
// The app signs in natively, so the server never holds an Apple refresh token. At Delete account
// the app asks Apple for a fresh authorization code; this module exchanges it for a refresh token
// and revokes that, which ends the app's Apple sign-in for that Apple ID.
//
// Secrets (set by the developer, never committed): APPLE_SIWA_KEY_ID and APPLE_SIWA_P8 (a key with
// "Sign in with Apple" enabled, from Apple Developer → Keys). APPLE_TEAM_ID defaults to the team.
import { importPKCS8, SignJWT } from "npm:jose@5.9.6";
import { BUNDLE_ID } from "./subscriptions.ts";

const APPLE = "https://appleid.apple.com";
const TEAM_ID = Deno.env.get("APPLE_TEAM_ID") ?? "V2KLBCFV26";

export class AppleRevokeError extends Error {}

export interface AppleKey {
  keyId: string;
  /** PKCS#8 PEM, as downloaded (.p8). */
  p8: string;
}

export function keyFromEnv(): AppleKey | null {
  const keyId = Deno.env.get("APPLE_SIWA_KEY_ID");
  const p8 = Deno.env.get("APPLE_SIWA_P8");
  return keyId && p8 ? { keyId, p8: p8.replace(/\\n/g, "\n") } : null;
}

/** The client secret Apple's token endpoints expect: an ES256 JWT signed with the key. */
export async function clientSecret(key: AppleKey, now = Date.now()): Promise<string> {
  const iat = Math.floor(now / 1000);
  return await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: key.keyId })
    .setIssuer(TEAM_ID)
    .setSubject(BUNDLE_ID)
    .setAudience(APPLE)
    .setIssuedAt(iat)
    .setExpirationTime(iat + 300)
    .sign(await importPKCS8(key.p8, "ES256"));
}

/** Exchanges the authorization code for a refresh token, then revokes it. */
export async function revokeWithCode(
  code: string,
  key: AppleKey,
  fetchFn: typeof fetch = fetch,
): Promise<void> {
  const secret = await clientSecret(key);
  const form = (fields: Record<string, string>) => ({
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ client_id: BUNDLE_ID, client_secret: secret, ...fields }),
  });

  const tokenRes = await fetchFn(`${APPLE}/auth/token`, form({ grant_type: "authorization_code", code }));
  if (!tokenRes.ok) throw new AppleRevokeError(`token exchange failed (${tokenRes.status})`);
  const tokens = await tokenRes.json() as { refresh_token?: string; access_token?: string };
  const token = tokens.refresh_token ?? tokens.access_token;
  if (!token) throw new AppleRevokeError("no token in Apple's response");

  const revokeRes = await fetchFn(`${APPLE}/auth/revoke`, form({
    token,
    token_type_hint: tokens.refresh_token ? "refresh_token" : "access_token",
  }));
  if (!revokeRes.ok) throw new AppleRevokeError(`revoke failed (${revokeRes.status})`);
}
