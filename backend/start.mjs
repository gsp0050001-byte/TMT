import { create } from "./server.mjs";
process.umask(0o077);
const standalone = !process.env.SUPABASE_URL;
if (standalone && (!(process.env.UPSTOX_ACCESS_TOKEN || process.env.UPSTOX_VAULT_KEY) ||
    process.env.MARKET_PUBLIC_READ !== "enabled" && !/^[a-f0-9]{64}(,[a-f0-9]{64})*$/.test(process.env.MARKET_DEVICE_HASHES || "")))
  throw Error("Set a server access token and device hashes or configure the admin service");
if (!standalone) {
  for (const k of [
    "PUBLIC_ORIGIN",
    "SUPABASE_URL",
    "SUPABASE_PUBLISHABLE_KEY",
    "ADMIN_IDS",
  ])
    if (!process.env[k]) throw Error("Missing " + k);
  for (const k of ["PUBLIC_ORIGIN", "SUPABASE_URL"])
    if (new URL(process.env[k]).protocol !== "https:")
      throw Error("HTTPS required");
}
if (process.env.UPSTOX_VAULT_KEY && process.env.UPSTOX_ACCESS_TOKEN)
  throw Error("Remove UPSTOX_ACCESS_TOKEN when using encrypted storage");
const app = create(process.env);
if (process.env.UPSTOX_ACCESS_TOKEN) app.broker.reset(process.env.UPSTOX_ACCESS_TOKEN);
// Local clock only. The broker admits one collection per index per five-minute slot.
app.broker.sampled = true;
setInterval(() => app.broker.collect(), 3000);
setInterval(
  () => app.drain().catch(() => console.error("Notification dispatch failed")),
  5000,
);
app.server.listen(
  Number(process.env.PORT || 3001),
  process.env.BIND || "127.0.0.1",
);
