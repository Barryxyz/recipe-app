// F0.2: Sign in with Apple revocation, against a fake Apple (no network).
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { decodeJwt, decodeProtectedHeader, exportPKCS8, generateKeyPair } from "npm:jose@5.9.6";
import { AppleRevokeError, clientSecret, revokeWithCode } from "./apple_signin.ts";

const { privateKey } = await generateKeyPair("ES256", { extractable: true });
const KEY = { keyId: "ABC123DEFG", p8: await exportPKCS8(privateKey) };

Deno.test("client secret names the team, the app and Apple", async () => {
  const jwt = await clientSecret(KEY, Date.UTC(2026, 11, 6));
  assertEquals(decodeProtectedHeader(jwt), { alg: "ES256", kid: "ABC123DEFG" });
  const claims = decodeJwt(jwt);
  assertEquals(claims.iss, "V2KLBCFV26");
  assertEquals(claims.sub, "com.barryxyz.spoilnot");
  assertEquals(claims.aud, "https://appleid.apple.com");
  assertEquals((claims.exp ?? 0) - (claims.iat ?? 0), 300);
});

function fakeApple(token: Response, revoke = new Response(null, { status: 200 })) {
  const calls: { url: string; body: URLSearchParams }[] = [];
  const fetchFn = (async (url: string, init: RequestInit) => {
    calls.push({ url, body: init.body as URLSearchParams });
    return url.endsWith("/auth/token") ? token : revoke;
  }) as typeof fetch;
  return { calls, fetchFn };
}

Deno.test("exchanges the code, then revokes the refresh token", async () => {
  const apple = fakeApple(Response.json({ refresh_token: "r-1", access_token: "a-1" }));
  await revokeWithCode("code-1", KEY, apple.fetchFn);
  assertEquals(apple.calls.map((c) => c.url), ["https://appleid.apple.com/auth/token", "https://appleid.apple.com/auth/revoke"]);
  assertEquals(apple.calls[0].body.get("code"), "code-1");
  assertEquals(apple.calls[0].body.get("grant_type"), "authorization_code");
  assertEquals(apple.calls[1].body.get("token"), "r-1");
  assertEquals(apple.calls[1].body.get("token_type_hint"), "refresh_token");
  assertEquals(apple.calls[1].body.get("client_id"), "com.barryxyz.spoilnot");
});

Deno.test("a rejected code fails without calling revoke", async () => {
  const apple = fakeApple(Response.json({ error: "invalid_grant" }, { status: 400 }));
  await assertRejects(() => revokeWithCode("old", KEY, apple.fetchFn), AppleRevokeError);
  assertEquals(apple.calls.length, 1);
});

Deno.test("a failed revoke is reported", async () => {
  const apple = fakeApple(Response.json({ refresh_token: "r-1" }), new Response(null, { status: 500 }));
  await assertRejects(() => revokeWithCode("code-1", KEY, apple.fetchFn), AppleRevokeError);
});
