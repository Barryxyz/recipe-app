// F0.2: revokes the caller's Sign in with Apple tokens, just before Delete account
// (App Review guideline 5.1.1(v)). Body: { authorization_code } from a fresh Apple sign-in.
// Returns { revoked: true }. Never calls a model; works without a subscription.
import "@supabase/functions-js/edge-runtime.d.ts";
import { z } from "npm:zod@4.6.7";
import { endpoint, HttpError } from "../_shared/http.ts";
import { AppleRevokeError, keyFromEnv, revokeWithCode } from "../_shared/apple_signin.ts";

const Body = z.object({ authorization_code: z.string().min(10).max(2_000) });

export default {
  fetch: endpoint("apple-revoke", async ({ body }) => {
    const parsed = Body.safeParse(body);
    if (!parsed.success) throw new HttpError("bad_request", "Send { authorization_code }.");
    const key = keyFromEnv();
    if (!key) {
      console.log(JSON.stringify({ fn: "apple-revoke", stage: "not_configured" }));
      throw new HttpError("bad_request", "Sign in with Apple revocation isn't set up.");
    }
    try {
      await revokeWithCode(parsed.data.authorization_code, key);
    } catch (e) {
      const reason = e instanceof AppleRevokeError ? e.message : `error (${(e as Error)?.message ?? e})`;
      console.log(JSON.stringify({ fn: "apple-revoke", stage: "failed", reason }));
      throw new HttpError("bad_request", "Couldn't revoke the Apple sign-in.");
    }
    return { revoked: true };
  }, { ai: false }),
};
