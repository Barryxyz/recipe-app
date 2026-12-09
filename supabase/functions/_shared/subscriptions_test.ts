// F0.6: subscription rules, and Apple's library decoding a StoreKit-testing (Xcode) transaction.
import { assertEquals, assertRejects, assertThrows } from "jsr:@std/assert@1";
import { accessFrom, claimedEnvironment, SubscriptionError, type Tx, verifierFor } from "./subscriptions.ts";

const USER = "6f1c2e7a-1111-4222-8333-944455556666";
const NOW = Date.UTC(2026, 10, 13);
const tx = (over: Partial<Tx> = {}): Tx => ({
  productId: "com.barryxyz.spoilnot.yearly", type: "Auto-Renewable Subscription", appAccountToken: USER.toUpperCase(),
  originalTransactionId: "2000000123", expiresDate: NOW + 365 * 86400e3, signedDate: NOW, environment: "Sandbox",
  bundleId: "com.barryxyz.spoilnot", ...over,
});

Deno.test("a valid yearly or monthly subscription grants access until it expires", () => {
  const a = accessFrom(tx(), USER);
  assertEquals(a.product, "com.barryxyz.spoilnot.yearly");
  assertEquals(a.expiresAt.getTime(), NOW + 365 * 86400e3);
  assertEquals(a.environment, "Sandbox");
  assertEquals(accessFrom(tx({ productId: "com.barryxyz.spoilnot.monthly" }), USER).product, "com.barryxyz.spoilnot.monthly");
});

Deno.test("another account's transaction, unknown products and non-subscriptions are refused", () => {
  assertThrows(() => accessFrom(tx({ appAccountToken: "00000000-0000-4000-8000-000000000000" }), USER), SubscriptionError,
    "another account");
  assertThrows(() => accessFrom(tx({ appAccountToken: undefined }), USER), SubscriptionError, "another account");
  assertThrows(() => accessFrom(tx({ productId: "com.other.app.yearly" }), USER), SubscriptionError, "unknown product");
  assertThrows(() => accessFrom(tx({ type: "Consumable" }), USER), SubscriptionError, "not a subscription");
});

Deno.test("a subscription moved after Delete account is accepted for the new account only when marked transferred", () => {
  const old = "00000000-0000-4000-8000-000000000000";
  assertThrows(() => accessFrom(tx({ appAccountToken: old }), USER), SubscriptionError, "another account");
  const a = accessFrom(tx({ appAccountToken: old }), USER, undefined, { transferred: true });
  assertEquals(a.originalTransactionId, "2000000123");
  // The other checks still apply.
  assertThrows(() => accessFrom(tx({ productId: "com.other.app.yearly" }), USER, undefined, { transferred: true }),
    SubscriptionError, "unknown product");
});

Deno.test("refunds end access at the revocation date; the grace period extends it", () => {
  assertEquals(accessFrom(tx({ revocationDate: NOW + 1000 }), USER).expiresAt.getTime(), NOW + 1000);
  const grace = NOW + 400 * 86400e3;
  assertEquals(accessFrom(tx(), USER, grace).expiresAt.getTime(), grace);
});

function b64url(o: unknown) {
  return btoa(JSON.stringify(o)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
const jws = (payload: Record<string, unknown>) => `${b64url({ alg: "ES256", x5c: [] })}.${b64url(payload)}.c2ln`;

Deno.test("the claimed environment picks the verifier; Xcode only when allowed; Production needs the app id", () => {
  assertEquals(claimedEnvironment(jws({ environment: "Sandbox" })), "Sandbox");
  assertThrows(() => claimedEnvironment("garbage"), SubscriptionError);
  assertThrows(() => claimedEnvironment(jws({ environment: "Elsewhere" })), SubscriptionError);
  Deno.env.delete("ALLOW_XCODE");
  assertThrows(() => verifierFor("Xcode"), SubscriptionError, "Xcode transactions not allowed");
  Deno.env.delete("APP_APPLE_ID");
  assertThrows(() => verifierFor("Production"), SubscriptionError, "APP_APPLE_ID");
});

Deno.test("Apple's library decodes an Xcode transaction (runs on Deno) and checks bundle and environment", async () => {
  Deno.env.set("ALLOW_XCODE", "true");
  const payload = { ...tx({ environment: "Xcode" }), transactionId: "1", purchaseDate: NOW, inAppOwnershipType: "PURCHASED" };
  const decoded = await verifierFor("Xcode").verifyAndDecodeTransaction(jws(payload));
  assertEquals(accessFrom(decoded, USER).environment, "Xcode");
  await assertRejects(() => verifierFor("Xcode").verifyAndDecodeTransaction(jws({ ...payload, bundleId: "com.evil" })));
  // A Sandbox claim goes through the real signature check, which a fake signature fails.
  await assertRejects(() => verifierFor("Sandbox").verifyAndDecodeTransaction(jws({ ...payload, environment: "Sandbox" })));
  Deno.env.delete("ALLOW_XCODE");
});

Deno.test("Apple verification errors name their status and cause", async () => {
  const { VerificationException, VerificationStatus } = await import("npm:@apple/app-store-server-library@3.1.0");
  const { describeVerificationError } = await import("./subscriptions.ts");
  assertEquals(
    describeVerificationError(new VerificationException(VerificationStatus.RETRYABLE_VERIFICATION_FAILURE, new Error("timeout"))),
    "RETRYABLE_VERIFICATION_FAILURE (cause: timeout)",
  );
  assertEquals(describeVerificationError(new VerificationException(VerificationStatus.INVALID_CERTIFICATE)), "INVALID_CERTIFICATE");
});

Deno.test("a forged transaction fails both the online and the offline check", async () => {
  const { verifyApple } = await import("./subscriptions.ts");
  const forged = [{ alg: "ES256", x5c: ["AA", "BB", "CC"] }, { environment: "Sandbox", bundleId: "com.barryxyz.spoilnot" }]
    .map((o) => btoa(JSON.stringify(o)).replace(/=+$/, "")).join(".") + ".sig";
  await assertRejects(() => verifyApple("Sandbox", (v) => v.verifyAndDecodeTransaction(forged)), SubscriptionError, "verification failed");
});

Deno.test("the Web Crypto check is used only when Apple's library can't run here", async () => {
  const { verifyApple } = await import("./subscriptions.ts");
  const { VerificationException, VerificationStatus } = await import("npm:@apple/app-store-server-library@3.1.0");
  const failing = (e: Error) => () => ({ verifyAndDecodeTransaction: () => Promise.reject(e) }) as never;
  const ok = () => ({ verifyAndDecodeTransaction: () => Promise.resolve({ productId: "p" }) }) as never;
  const missing = new VerificationException(VerificationStatus.VERIFICATION_FAILURE, new Error("Not implemented: crypto.X509Certificate.prototype.toString"));
  assertEquals(
    await verifyApple("Sandbox", (v) => v.verifyAndDecodeTransaction("x"), { primary: failing(missing), fallback: ok }),
    { productId: "p" },
  );
  const forged = new VerificationException(VerificationStatus.VERIFICATION_FAILURE);
  await assertRejects(
    () => verifyApple("Sandbox", (v) => v.verifyAndDecodeTransaction("x"), { primary: failing(forged), fallback: ok }),
    SubscriptionError,
    "VERIFICATION_FAILURE",
  );
});

Deno.test("a subscription moves only from a deleted or anonymous account", async () => {
  const { mayMoveFrom } = await import("./subscriptions.ts");
  assertEquals(mayMoveFrom({ exists: false, anonymous: false }), true);
  assertEquals(mayMoveFrom({ exists: true, anonymous: true }), true);
  assertEquals(mayMoveFrom({ exists: true, anonymous: false }), false);
});

Deno.test("plain-object database errors are described, not [object Object]", async () => {
  const { describeVerificationError } = await import("./subscriptions.ts");
  assertEquals(
    describeVerificationError({ code: "PGRST100", message: "failed to parse logic tree", hint: null }),
    "PGRST100: failed to parse logic tree",
  );
});
