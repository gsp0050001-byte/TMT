import { randomBytes, createHash } from "node:crypto";
const code = "tmt_" + randomBytes(32).toString("hex");
console.log("Private phone code (keep secret):", code);
console.log("MARKET_DEVICE_HASHES=" + createHash("sha256").update(code).digest("hex"));
