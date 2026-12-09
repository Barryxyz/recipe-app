// F0.6: App Store Server Notifications V2 (renewals, expiry, grace period, refunds,
// revocation). Apple calls this URL directly, so there's no user JWT: the signed payload is
// the proof, checked with Apple's library. Keeps access right without the app being opened.
// Responds 200 once a notification is verified (even if it changes nothing), so Apple stops
// retrying; 400 for anything that doesn't verify.
import "@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.118.0";
import { accessFrom, claimedEnvironment, ownerOf, store, SubscriptionError, verifyApple } from "../_shared/subscriptions.ts";

const log = (o: Record<string, unknown>) => console.log(JSON.stringify({ fn: "appstore-notifications", ...o }));

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("Use POST.", { status: 405 });
  let signedPayload: string;
  try {
    signedPayload = (await req.json()).signedPayload;
    if (typeof signedPayload !== "string") throw new Error();
  } catch {
    return new Response("Send { signedPayload }.", { status: 400 });
  }

  try {
    const envName = claimedEnvironment(signedPayload, (p) => (p.data as Record<string, unknown>)?.environment);
    const { n, tx, renewal } = await verifyApple(envName, async (verifier) => {
      const n = await verifier.verifyAndDecodeNotification(signedPayload);
      const signedTx = n.data?.signedTransactionInfo;
      const tx = signedTx ? await verifier.verifyAndDecodeTransaction(signedTx) : null;
      const renewal = n.data?.signedRenewalInfo ? await verifier.verifyAndDecodeRenewalInfo(n.data.signedRenewalInfo) : null;
      return { n, tx, renewal };
    });
    const type = n.notificationType;
    if (!tx) {
      log({ stage: "ignored", type });                 // e.g. TEST
      return new Response("ok");
    }

    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
      auth: { persistSession: false },
    });
    // The account: the one that holds this subscription now (it may have moved after Delete
    // account); else appAccountToken, the user id set at purchase.
    const userId = (tx.originalTransactionId ? await ownerOf(admin, tx.originalTransactionId) : undefined)
      ?? tx.appAccountToken?.toLowerCase();
    if (!userId) {
      log({ stage: "no_account", type });
      return new Response("ok");
    }
    // The notification's own date decides which data is newest.
    const access = accessFrom({ ...tx, appAccountToken: userId, signedDate: n.signedDate ?? tx.signedDate }, userId,
      renewal?.gracePeriodExpiresDate);
    await store(admin, userId, access);
    log({ stage: "applied", type, subtype: n.subtype, expires: access.expiresAt.toISOString() });
    return new Response("ok");
  } catch (e) {
    const reason = e instanceof SubscriptionError ? e.reason : (e as Error)?.message ?? String(e);
    log({ stage: "rejected", reason });
    return new Response("Not verified.", { status: 400 });
  }
});
