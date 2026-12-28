import protobuf from "protobufjs";
import { randomUUID } from "node:crypto";
import WebSocket from "ws";

export const indices = [
  "NSE_INDEX|Nifty 50",
  "NSE_INDEX|Nifty Bank",
];
// Only the fields used here, matched against https://assets.upstox.com/feed/market-data-feed/v3/MarketDataFeed.proto
export const packet = protobuf
  .parse(
    `syntax="proto3";
message Price {double ltp=1; int64 ltt=2;}
message Feed {Price ltpc=1;}
message Info {map<string,int32> segmentStatus=1;}
message Response {map<string,Feed> feeds=2; int64 currentTs=3; Info marketInfo=4;}`,
  )
  .root.lookupType("Response");
export const dateIST = (ms) =>
  new Date(ms + 19800000).toISOString().slice(0, 10);
export function metrics(rows, spot, full = false) {
  if (
    !Array.isArray(rows) ||
    rows.length < 11 ||
    !Number.isFinite(spot) ||
    spot <= 0
  )
    throw Error("invalid market snapshot");
  let center = 0;
  for (const [i, r] of rows.entries()) {
    const k = r.strike_price;
    if (
      !Number.isSafeInteger(k) ||
      k <= 0 ||
      (i && k <= rows[i - 1].strike_price)
    )
      throw Error("invalid strikes");
    if (Math.abs(k - spot) <= Math.abs(rows[center].strike_price - spot))
      center = i;
    for (const opt of [r.call_options, r.put_options]) {
      const { oi, prev_oi } = opt.market_data;
      if (![oi, prev_oi].every((x) => Number.isSafeInteger(x) && x >= 0))
        throw Error("missing baseline");
    }
  }
  if (center < 5 || center + 5 >= rows.length)
    throw Error("incomplete ATM window");
  let call = 0,
    put = 0,
    dc = 0,
    dp = 0;
  for (const [i, r] of rows.entries()) {
    const a = r.call_options.market_data,
      b = r.put_options.market_data;
    const near = Math.abs(i - center) <= 5;
    if (near || full) {
      call += a.oi;
      put += b.oi;
    }
    if (near) {
      dc += a.oi - a.prev_oi;
      dp += b.oi - b.prev_oi;
    }
  }
  const scale = Math.max(Math.abs(dc), Math.abs(dp));
  return [
    spot,
    scale ? (100 * (dp - dc)) / scale : 0,
    call ? put / call : null,
    dc,
    dp,
    rows[center].strike_price,
  ];
}
export function tripped(rule, value, last) {
  if (!Number.isFinite(value)) return false;
  return rule.type === 5
    ? Number.isFinite(last) && last !== value
    : rule.above
      ? value >= rule.value
      : value <= rule.value;
}
export function validRule(r) {
  return (
    r &&
    [0, 1, 2].includes(r.i) &&
    [0, 1, 2, 3, 4, 5].includes(r.type) &&
    typeof r.on === "boolean" &&
    typeof r.above === "boolean" &&
    (r.type === 5 || Number.isFinite(r.value))
  );
}
export const LIVE_MS = 300000;
export const HISTORY_MS = 900000;

// IST (+05:30) shares UTC's five- and fifteen-minute boundaries.
export function sampleSlot(now) {
  const minute = Math.floor((now + 19800000) / 60000) % 1440;
  if (minute < 555 || minute >= 930) return null;
  return Math.floor(now / LIVE_MS);
}

export class Broker {
  constructor(save, onUnauthorized) {
    this.onUnauthorized = onUnauthorized;
    this.save = save;
    this.sampled = false;
    this.attempts = new Map();
    this.reset();
  }
  reset(token) {
    clearTimeout(this.retry);
    clearTimeout(this.watch);
    this.ws?.terminate();
    this.ws = null;
    this.token = token;
    this.attempts.clear();
    this.stalledSlot = null;
    this.delay = 1000;
    this.state = token ? "connecting" : "authorization required";
    this.samples = {};
    this.prices = {};
    this.open = {};
    this.frames = {};
    this.last = {};
    this.expiries = {};
    this.day = "";
    if (token) this.start(token);
  }
  async get(path, params = {}, token = this.token) {
    const res = await fetch(
      "https://api.upstox.com/" + path + "?" + new URLSearchParams(params),
      {
        headers: {
          Authorization: "Bearer " + token,
          Accept: "application/json",
        },
        signal: AbortSignal.timeout(9000),
        redirect: "error",
      },
    );
    if (res.status === 401 && this.token === token) {
      this.reset();
      this.onUnauthorized?.();
    }
    if (!res.ok || this.token !== token) throw Object.assign(Error("upstream unavailable"), {status:res.status});
    return (await res.json()).data;
  }
  reconnect(token) {
    if (this.token !== token) return;
    this.state = "reconnecting";
    this.open = {};
    this.prices = {};
    clearTimeout(this.watch);
    clearTimeout(this.retry);
    this.retry = setTimeout(
      () => this.start(token),
      this.delay + Math.random() * 500,
    );
    this.delay = Math.min(60000, this.delay * 2);
  }
  async start(token) {
    try {
      const auth = await this.get(
        "v3/feed/market-data-feed/authorize",
        {},
        token,
      );
      if (this.token !== token) return;
      const u = new URL(auth.authorized_redirect_uri);
      if (u.protocol !== "wss:" || !u.hostname.endsWith(".upstox.com"))
        throw Error();
      const ws = (this.ws = new WebSocket(u, { handshakeTimeout: 10000 }));
      const alive = () => {
        clearTimeout(this.watch);
        this.watch = setTimeout(() => ws.terminate(), 45000);
      };
      ws.on("open", () => {
        alive();
        this.connectedAt = Date.now();
        ws.send(
          Buffer.from(
            JSON.stringify({
              guid: randomUUID(),
              method: "sub",
              data: { mode: "ltpc", instrumentKeys: indices },
            }),
          ),
        );
      });
      ws.on("ping", alive);
      ws.on("message", (raw) => {
        if (this.ws !== ws) return;
        try {
          alive();
          this.receive(raw);
        } catch {
          ws.terminate();
        }
      });
      ws.on("error", () => ws.terminate());
      ws.on("close", () => {
        if (this.ws === ws) this.reconnect(token);
      });
    } catch {
      this.reconnect(token);
    }
  }
  receive(raw) {
    const p = packet.decode(raw);
    this.state = "connected";
    this.delay = 1000;
    if (p.marketInfo) {
      this.open = p.marketInfo.segmentStatus;
      for (let i=0; i<indices.length; i++) {
        if (this.open.NSE_INDEX !== 2) {
          delete this.samples[i];
          delete this.prices[i];
          for (const date of this.expiries[i] || []) delete this.frames[i + ":" + date];
        }
      }
    }
    for (const [key, feed] of Object.entries(p.feeds)) {
      const i = indices.indexOf(key),
        spot = feed.ltpc?.ltp,
        ts = Number(p.currentTs);
      if (
        i >= 0 &&
        this.open.NSE_INDEX === 2 &&
        Number.isFinite(spot) &&
        spot > 0 &&
        ts >= (this.prices[i]?.ts ?? 0) && ts <= Date.now() + 2000 && Date.now() - ts < 45000
      )
        this.prices[i] = { spot, ts };
    }
  }
  async collect() {
    const token = this.token;
    if (!token || this.busy) return;
    const slot = this.sampled ? sampleSlot(Date.now()) : null;
    if (this.sampled && slot == null) return;
    // A socket can still answer pings while index ticks have stopped.
    if (this.sampled && this.open.NSE_INDEX === 2 && this.ws &&
        this.stalledSlot !== slot && Date.now() - this.connectedAt > 90000 &&
        indices.every((_,i) => Date.now() - (this.prices[i]?.ts ?? 0) > 90000)) {
      this.stalledSlot = slot;
      this.ws.terminate();
      return;
    }
    this.busy = true;
    try {
      const day = dateIST(Date.now());
      if (this.day !== day) {
        this.expiries = {};
        this.frames = {};
        this.samples = {};
        this.day = day;
      }
      const results = await Promise.allSettled(
        indices.map(async (instrument_key, i) => {
          const segment = "NSE_INDEX";
          if (
            this.open[segment] !== 2 ||
            Date.now() - (this.prices[i]?.ts ?? 0) > 45000
          )
            return;
          if (this.sampled) {
            // Wait for an actual tick from this window. No retries or invented bars.
            if (!this.prices[i] || this.prices[i].ts < slot * LIVE_MS ||
                this.attempts.get(i) === slot) return;
            this.attempts.set(i, slot);
            this.samples[i] = {...this.prices[i], slot, status:"loading chain"};
          }
          if (!this.expiries[i]?.length) {
            const data = await this.get(
              "v2/option/contract",
              { instrument_key },
              token,
            );
            if (this.token !== token) return;
            this.expiries[i] = [
              ...new Set(
                data
                  .map((r) => r.expiry)
                  .filter((s) => /^\d{4}-\d{2}-\d{2}$/.test(s) && s >= day),
              ),
            ]
              .sort()
              .slice(0, 2);
          }
          if (!this.expiries[i].length) throw Error("no expiries");
          for (const expiry of this.expiries[i]) {
            const rows = await this.get(
              "v2/option/chain",
              { instrument_key, expiry_date: expiry },
              token,
            );
            const ts = Date.now(),
              price = this.prices[i];
            if (
              this.token !== token ||
              (this.sampled && this.samples[i]?.slot !== slot) ||
              !price ||
              ts - price.ts > 45000 ||
              this.open[segment] !== 2
            )
              return;
            if (
              !rows.length ||
              rows.some(
                (r) =>
                  r.expiry !== expiry || r.underlying_key !== instrument_key,
              )
            )
              continue;
            rows.sort((a, b) => a.strike_price - b.strike_price);
            if (this.sampled && Math.floor(ts / LIVE_MS) !== slot) continue;
            const frame = { i, expiry, ts, spot: price.spot, rows };
            if (this.sampled) {
              frame.slotStart = slot * LIVE_MS;
              frame.priceTs = price.ts;
            }
            metrics(rows, frame.spot);
            this.frames[i + ":" + expiry] = frame;
            this.save(frame, this.expiries[i].indexOf(expiry));
            if (this.sampled && expiry === this.expiries[i][0]) this.samples[i].status = "ready";
          }
        }),
      );
      if (this.sampled && token === this.token) results.forEach((result,i)=>{
        const sample = this.samples[i];
        if (sample?.slot !== slot || sample.status !== "loading chain") return;
        const err = result.reason;
        sample.status = err?.status ? 'HTTP ' + err.status :
          err?.name === 'TimeoutError' ? 'chain timeout' :
          ['no expiries','missing baseline','incomplete ATM window','invalid strikes'].includes(err?.message)
            ? err.message : result.status === 'rejected' ? 'chain or storage error' : 'incomplete chain';
      });
    } finally {
      this.busy = false;
    }
  }
}
