import { randomBytes, createHash } from "node:crypto";
import { existsSync, writeFileSync, readFileSync } from "node:fs";
import { resolve } from "node:path";

// Never inherit another application's broker, database or authentication settings.
for (const key of Object.keys(process.env)) {
  if (/^(UPSTOX_|SUPABASE_|MARKET_|ADMIN_IDS$|PUBLIC_ORIGIN$|FIREBASE_|GOOGLE_APPLICATION_CREDENTIALS$)/i.test(key))
    delete process.env[key];
}
const config = resolve("private.json");
if (process.argv[2] === "init") {
  const code = "tmt_" + randomBytes(32).toString("hex");
  writeFileSync(config, JSON.stringify({
    UPSTOX_VAULT_KEY: randomBytes(32).toString("hex"),
    MARKET_DEVICE_HASHES: createHash("sha256").update(code).digest("hex")
  }), {flag:"wx",mode:0o600});
  console.log("Save this private TMT device code now:",code);
} else {
  const {UPSTOX_VAULT_KEY, MARKET_DEVICE_HASHES} = JSON.parse(readFileSync(config,"utf8"));
  const open = existsSync(resolve("public-read.enabled"));
  if (!/^[a-f0-9]{64}$/.test(UPSTOX_VAULT_KEY) || (!open && !/^[a-f0-9]{64}$/.test(MARKET_DEVICE_HASHES)))
    throw Error("Invalid TMT configuration");
  Object.assign(process.env,{UPSTOX_VAULT_KEY,
    MARKET_PUBLIC_READ:open?"enabled":"disabled",
    MARKET_DEVICE_HASHES:open?"":MARKET_DEVICE_HASHES,
    DEVICE_HISTORY:open||existsSync(resolve("device-history.enabled"))?"enabled":"disabled",
    UPSTOX_CALENDAR:"enabled",
    DB_PATH:resolve("data","tmt.sqlite"), BIND:"127.0.0.1", PORT:"17321"});
  if (process.argv[2] === "token") {
    process.argv.pop();
    await import("./store-token.mjs");
  } else if (process.argv.length === 2) {
    await import("./start.mjs");
  } else throw Error("Invalid action");
}
