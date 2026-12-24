import test from "node:test";
import assert from "node:assert/strict";
import { metrics, packet, dateIST, validRule, Broker } from "./market.mjs";
import { create } from "./server.mjs";
const rows = Array.from({ length: 11 }, (_, i) => ({
  strike_price: 100 + i,
  call_options: { market_data: { oi: 5800, prev_oi: 1000 } },
  put_options: { market_data: { oi: 9400, prev_oi: 1000 } },
}));
test("V3 tick and CIO math, invalid data, expiry", async () => {
  const raw = packet
    .encode({ feeds: { index: { ltpc: { ltp: 123 } } }, currentTs: 999 })
    .finish();
  assert.equal(packet.decode(raw).feeds.index.ltpc.ltp, 123);
  const result = metrics(rows, 105);
  assert.equal(result[3], 52800);
  assert.equal(result[4], 92400);
  assert.ok(Math.abs(result[1] - 42.857142857) < 1e-8);
  assert.throws(() => metrics(rows.slice(1), 105));
  assert.throws(() => metrics([{ strike_price: 99 }, ...rows], 105));
  assert.equal(validRule({ type: 6 }), false);
  const b = new Broker(() => {});
  b.token = "test";
  const saved = global.fetch;
  try {
    global.fetch = async () => new Response("", { status: 401 });
    await assert.rejects(b.get("test"));
    assert.equal(b.token, undefined);
    assert.equal(b.state, "authorization required");
  } finally {
    global.fetch = saved;
  }
});
test("auth, admin scope, session recording, isolated history and one-shot push", async (t) => {
  const sent = [];
  const app = create(
    {
      DB_PATH: ":memory:",
      ADMIN_IDS: "owner",
      MARKET_USER_IDS: "member",
      PUBLIC_ORIGIN: "https://example.com",
      UPSTOX_CLIENT_ID: "id",
      UPSTOX_CLIENT_SECRET: "secret",
      UPSTOX_USER_ID: "test",
    },
    async (token) => token,
    async (token, msg) => sent.push([token, msg]),
  );
  await new Promise((r) => app.server.listen(0, "127.0.0.1", r));
  t.after(() => app.close());
  const api = (path, user, body) =>
    fetch("http://127.0.0.1:" + app.server.address().port + path, {
      headers: user ? { authorization: user } : {},
      method: body ? "POST" : "GET",
      body: JSON.stringify(body),
    });
  assert.equal((await api("/status")).status, 401);
  assert.equal((await api("/snapshot", "other")).status, 403);
  assert.equal((await api("/admin/login", "member", {})).status, 403);
  const login = await (await api("/admin/login", "owner", {})).json();
  assert.ok(login.url.includes("state=") && !login.url.includes("secret"));
  assert.equal(
    (await api("/oauth/callback?state=invalid&code=test")).status,
    400,
  );
  const token = "a".repeat(64);
  assert.equal((await api("/device", "member", { token })).status, 200);
  assert.equal((await api("/device", "owner", { token })).status, 409);
  await api("/alerts", "member", {
    rules: [{ i: 0, type: 1, value: 20, above: true, on: true, rank: 0 }],
  });
  const ts = Date.now(),
    day = dateIST(ts);
  const frame = { ts, rows, spot: 105, i: 0, expiry: day };
  app.save(frame, 0);
  app.save(frame, 0);
  await app.drain();
  assert.equal(sent.length, 1);
  assert.equal(
    (await (await api("/alerts", "member")).json()).events.length,
    1,
  );
  assert.equal((await (await api("/alerts", "owner")).json()).events.length, 0);
  assert.deepEqual(
    await (
      await api("/history?i=0&day=" + day + "&expiry=" + day, "member")
    ).json(),
    [frame],
  );
});
test("one broker collector records fresh open-session chains only and discards incomplete data", async () => {
  const saved = [];
  const b = new Broker((frame, rank) => saved.push([frame, rank]));
  b.token = "test";
  const now = Date.now(),
    expiry = dateIST(now + 7 * 86400000);
  b.prices[0] = { spot: 105, ts: now };
  b.get = async (path, { instrument_key }) =>
    path.endsWith("/contract")
      ? [{ expiry }]
      : rows.map((row) => ({ ...row, underlying_key: instrument_key, expiry }));
  await b.collect();
  assert.equal(saved.length, 0);
  b.open.NSE_INDEX = 2;
  await Promise.all([b.collect(), b.collect()]);
  assert.equal(saved.length, 1);
  assert.equal(saved[0][0].rows.length, 11);
  assert.equal(saved[0][1], 0);
  b.prices[0].ts = Date.now() - 60000;
  await b.collect();
  assert.equal(saved.length, 1);
  b.prices[0].ts = Date.now();
  b.get = async () => [];
  await b.collect();
  assert.equal(saved.length, 1);
  b.reset();
  assert.equal(b.token, undefined);
  assert.deepEqual(b.frames, {});
});
