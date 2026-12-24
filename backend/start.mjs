import { create } from "./server.mjs";
process.umask(0o077);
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
const app = create(process.env);
setInterval(() => app.broker.collect(), 15000);
setInterval(
  () => app.drain().catch(() => console.error("Notification dispatch failed")),
  5000,
);
app.server.listen(
  Number(process.env.PORT || 3001),
  process.env.BIND || "127.0.0.1",
);
