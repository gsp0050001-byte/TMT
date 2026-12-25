import { createCipheriv, createDecipheriv, randomBytes } from "node:crypto";

export function tokenVault(db, env) {
  const secret = env.UPSTOX_VAULT_KEY;
  if (!/^[a-f0-9]{64}$/i.test(secret || ""))
    throw Error("UPSTOX_VAULT_KEY must contain 32 random bytes encoded as hex");
  const key = Buffer.from(secret, "hex");
  const context = Buffer.from(JSON.stringify(["tmt-upstox-v1", env.UPSTOX_USER_ID || "", env.UPSTOX_CLIENT_ID || ""]));
  db.exec("CREATE TABLE IF NOT EXISTS broker_session(id INTEGER PRIMARY KEY CHECK(id=1), nonce BLOB, tag BLOB, ciphertext BLOB)");
  return {
    save(token) {
      if (typeof token !== "string" || !/^[!-~]{1,16384}$/.test(token))
        throw Error("Invalid token format");
      const nonce = randomBytes(12);
      const cipher = createCipheriv("aes-256-gcm", key, nonce);
      cipher.setAAD(context);
      const ciphertext = Buffer.concat([cipher.update(token, "utf8"), cipher.final()]);
      db.prepare("INSERT OR REPLACE INTO broker_session VALUES(1,?,?,?)")
        .run(nonce, cipher.getAuthTag(), ciphertext);
    },
    load() {
      const row = db.prepare("SELECT * FROM broker_session WHERE id=1").get();
      if (!row) return;
      const cipher = createDecipheriv("aes-256-gcm", key, row.nonce);
      cipher.setAAD(context);
      cipher.setAuthTag(row.tag);
      return Buffer.concat([cipher.update(row.ciphertext), cipher.final()]).toString("utf8");
    },
    clear() {
      db.exec("DELETE FROM broker_session WHERE id=1");
    },
  };
}
