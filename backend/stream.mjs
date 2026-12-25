import { createHash } from "node:crypto";

export function allowed(header, hashes) {
  if (!/^Bearer tmt_[a-f0-9]{64}$/.test(header || "")) return false;
  const digest = createHash("sha256").update(header.slice(7)).digest("hex");
  return (hashes || "").split(",").includes(digest);
}

// Each line contains spot prices. Send a chain only when its timestamp changes.
export function update(broker, rank, previous, now = Date.now(), count = 3) {
  const fresh = v => v && v.ts <= now + 2000 && now - v.ts < 45000;
  const items = [0, 1, 2].slice(0,count).map(i => {
    const open = broker.open[i === 2 ? "BSE_INDEX" : "NSE_INDEX"] === 2;
    const dates = broker.expiries[i] || [];
    const expiry = dates[Math.min(rank, dates.length - 1)];
    const price = open && fresh(broker.prices[i]) ? broker.prices[i] : null;
    const f = broker.frames[i + ":" + expiry];
    const frame = price && fresh(f) ? f : null;
    const item = { dates, price };
    if (!frame || previous[i] !== frame.ts) item.frame = frame;
    previous[i] = frame?.ts;
    return item;
  });
  const state = broker.state === "connected" && !items.some(x => x.price)
    ? (count === 2 ? broker.open.NSE_INDEX === 2 : Object.values(broker.open).includes(2)) ? "waiting for quotes" : "market closed"
    : broker.state;
  return { state, items };
}

export function stream(res, broker, rank, count = 3) {
  res.writeHead(200, {
    "Content-Type": "application/x-ndjson",
    "X-Accel-Buffering": "no",
    "Cache-Control": "no-store, no-transform",
  });
  const previous = [];
  const send = () => {
    if (res.writableNeedDrain) return;
    res.write(JSON.stringify(update(broker, rank, previous, Date.now(), count)) + "\n");
  };
  const timer = setInterval(send, 1000);
  res.once("close", () => clearInterval(timer));
  send();
}
