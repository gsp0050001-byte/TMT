import { DatabaseSync } from "node:sqlite";
import { tokenVault } from "./vault.mjs";

process.umask(0o077);
if (process.stdin.isTTY || process.argv.length !== 2)
  throw Error("Pass a token through a private stdin pipe. See UPSTOX.md.");
const db = new DatabaseSync(process.env.DB_PATH || "tmt.sqlite");
try {
  const vault = tokenVault(db, process.env);
  let input = "";
  for await (const chunk of process.stdin) {
    input += chunk;
    if (input.length > 16386) throw Error("Input too long");
  }
  vault.save(input.trim());
  console.log("Encrypted Upstox token saved. Restart the backend.");
} finally {
  db.close();
}
