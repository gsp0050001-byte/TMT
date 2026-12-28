import { createHash } from "node:crypto";

export function allowed(header, hashes) {
  if (!/^Bearer tmt_[a-f0-9]{64}$/.test(header || "")) return false;
  const digest = createHash("sha256").update(header.slice(7)).digest("hex");
  return (hashes || "").split(",").includes(digest);
}

import { LIVE_MS } from "./market.mjs";

// Each line contains spot prices. Send a chain only when its timestamp changes.
export function update(broker, rank, previous, now = Date.now()) {
  const fresh = v => v && v.ts <= now + 2000 &&
    now - v.ts < (broker.sampled ? LIVE_MS + 45000 : 45000);
  const items = [0, 1].map(i => {
    const open = broker.open.NSE_INDEX === 2;
    const dates = broker.expiries[i] || [];
    const expiry = dates[Math.min(rank, dates.length - 1)];
    const f = broker.frames[i + ":" + expiry];
    const sample = broker.samples[i];
    const matched = f && sample && f.slotStart === sample.slot * LIVE_MS;
    // Never attach an older option chain to a newer spot observation.
    const quote = !broker.sampled ? broker.prices[i] : matched
      ? {spot:f.spot, ts:f.priceTs}
      : sample && {spot:sample.spot,ts:sample.ts};
    const price = open && fresh(quote) ? quote : null;
    const frame = price && (!broker.sampled || matched) && fresh(f) ? f : null;
    const item = { dates, price };
    if (!frame || previous[i] !== frame.ts) item.frame = frame;
    previous[i] = frame?.ts;
    return item;
  });
  const state = broker.state === "connected" && !items.some(x => x.price)
    ? broker.open.NSE_INDEX === 2 ? "waiting for quotes" : "market closed"
    : broker.state;
  return { state, items };
}

export function stream(res, broker, rank) {
  res.writeHead(200, {
    "Content-Type": "application/x-ndjson",
    "X-Accel-Buffering": "no",
    "Cache-Control": "no-store, no-transform",
  });
  const previous = [];
  let lastKey;
  const send = () => {
    if (res.writableNeedDrain) return;
    const data = update(broker, rank, previous);
    const key = JSON.stringify([data.state, previous, data.items.map(x=>x.price?.ts)]);
    // Keep the socket alive without re-sending the option chain or polling Upstox.
    if (broker.sampled && key === lastKey) data.heartbeat = true;
    lastKey = key;
    res.write(JSON.stringify(data) + "\n");
  };
  const timer = setInterval(send, 4000);
  res.once("close", () => clearInterval(timer));
  send();
}
