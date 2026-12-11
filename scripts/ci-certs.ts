// GitHub's Mac runners start empty, so every TestFlight build makes Xcode create a new
// "Apple Development: Created via API" certificate, and Apple's per-account limit is soon reached
// (found 2026-12-11). The workflow lists those certificates before the build (`snapshot`) and
// revokes the ones the build added (`revoke-new`). Development certificates only: App Store and
// TestFlight builds are signed by Apple's cloud-managed distribution certificate and aren't affected.
//
//   deno run --allow-read --allow-write --allow-env --allow-net=api.appstoreconnect.apple.com \
//     scripts/ci-certs.ts snapshot|revoke-new|revoke-all <env file> <snapshot file>
import { importPKCS8, SignJWT } from "npm:jose@5.9.6";

const [mode, envFile, snapFile] = Deno.args;
const env = Object.fromEntries((await Deno.readTextFile(envFile)).split("\n").filter((l) => l.includes("="))
  .map((l) => {
    const i = l.indexOf("=");
    return [l.slice(0, i), l.slice(i + 1).replace(/^"|"$/g, "").replace("$HOME", Deno.env.get("HOME")!)];
  }));
const key = await importPKCS8(await Deno.readTextFile(env.ASC_KEY_PATH), "ES256");
const jwt = await new SignJWT({}).setProtectedHeader({ alg: "ES256", kid: env.ASC_KEY_ID, typ: "JWT" })
  .setIssuer(env.ASC_ISSUER_ID).setAudience("appstoreconnect-v1").setIssuedAt().setExpirationTime("10m").sign(key);
const api = (path: string, init: RequestInit = {}) =>
  fetch(`https://api.appstoreconnect.apple.com/v1/${path}`, { ...init, headers: { Authorization: `Bearer ${jwt}` } });

/** Development certificates Xcode created through the API key (never the developer's own). */
async function ciCerts(): Promise<string[]> {
  const r = await api("certificates?limit=200&filter[certificateType]=DEVELOPMENT,IOS_DEVELOPMENT&fields[certificates]=displayName");
  if (!r.ok) throw new Error(`list failed (${r.status})`);
  const d = await r.json() as { data: { id: string; attributes: { displayName?: string } }[] };
  return d.data.filter((c) => c.attributes.displayName === "Created via API").map((c) => c.id);
}

async function revoke(ids: string[]) {
  for (const id of ids) {
    const r = await api(`certificates/${id}`, { method: "DELETE" });
    console.log(`revoke ${id}: ${r.status === 204 ? "ok" : r.status}`);
  }
}

const now = await ciCerts();
if (mode === "snapshot") {
  await Deno.writeTextFile(snapFile, JSON.stringify(now));
  console.log(`${now.length} CI development certificate(s) before the build`);
} else if (mode === "revoke-new") {
  const before = new Set<string>(JSON.parse(await Deno.readTextFile(snapFile)));
  const added = now.filter((id) => !before.has(id));
  console.log(`${added.length} added by this build`);
  await revoke(added);
} else if (mode === "revoke-all") {
  console.log(`${now.length} CI development certificate(s)`);
  await revoke(now);
} else {
  console.log("mode: snapshot | revoke-new | revoke-all");
  Deno.exit(1);
}
