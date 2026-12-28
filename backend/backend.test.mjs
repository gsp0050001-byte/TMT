import test from "node:test";
import assert from "node:assert/strict";
import { metrics, packet, dateIST, validRule, Broker } from "./market.mjs";
import { create } from "./server.mjs";
import { update } from "./stream.mjs";
import { sampleSlot } from "./market.mjs";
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

test("device history requires opt-in and isolates day, rank and index including the last real receipt",async t=>{
  const {createHash}=await import('node:crypto');
  const key='tmt_'+'b'.repeat(64);
  const env={DB_PATH:':memory:',MARKET_DEVICE_HASHES:createHash('sha256').update(key).digest('hex')};
  const app=create(env);
  t.after(()=>app.close());
  await new Promise(done=>app.server.listen(0,'127.0.0.1',done));
  const get=(day,rank=0)=>fetch('http://127.0.0.1:'+app.server.address().port+'/live?day='+day+'&rank='+rank,{headers:{Authorization:'Bearer '+key}});
  const day='2025-02-03',ts=Date.parse(day+'T09:15:00+05:30');
  assert.equal((await get(day)).status,403);
  env.DEVICE_HISTORY='enabled';
  assert.equal((await get('2999-12-01')).status,400);
  for (const delta of [0,15000])app.save({i:1,ts:ts+delta,spot:105,expiry:'2025-02-06',rows},0);
  const data=await(await get(day)).json();
  assert.deepEqual(data.items.map(i=>i.frames.length),[0,2]);
  assert.equal(data.items[1].frames[1][0],ts+15000);
  assert.deepEqual(data.items[1].frames[1][2][0],[100,5800,1000,9400,1000]);
  for(const [d,r] of [[day,1],['2025-02-04',0]])
    assert.equal((await(await get(d,r)).json()).items[1].frames.length,0);
});

test("closed session fallback reports its original date and confirmed holiday", async t=>{
  const app=create({DB_PATH:':memory:',ADMIN_IDS:'admin',UPSTOX_CALENDAR:'enabled'},async()=>'admin');
  await new Promise(done=>app.server.listen(0,'127.0.0.1',done));
  t.after(()=>app.close());
  const today=dateIST(Date.now()), prev=dateIST(Date.now()-86400000);
  app.save({ts:Date.now()-86400000,spot:105,rows,i:0,expiry:prev},0);
  const realFetch=global.fetch;
  t.mock.method(global,'fetch',async()=>Response.json({data:[{date:today,holiday_type:'TRADING_HOLIDAY',closed_exchanges:['NSE','BSE']}]}));
  const r=await realFetch('http://127.0.0.1:'+app.server.address().port+'/day?latest=1&day='+today);
  const session=await r.json();
  assert.equal(session.day,prev);
  assert.equal(session.holiday,true);
  assert.equal(session.items[0].frames.length,1);
});

test('OHLC by index filters bad or extra bars and caches complete days without altering replay',async t=>{
  const app=create({DB_PATH:':memory:',MARKET_PUBLIC_READ:'enabled',DEVICE_HISTORY:'enabled'});
  t.after(()=>app.close());
  await new Promise(done=>app.server.listen(0,'127.0.0.1',done));
  const day='2025-02-03',ts=Date.parse(day+'T09:15:00+05:30');
  for(const i of [0,1])app.save({i,ts,spot:105,expiry:'2025-02-06',rows},0);
  app.broker.token='fixture';
  let calls=0;
  app.broker.get=async path=>{
    calls++;
    const n=path.includes('Bank')?63000:25000;
    return {candles:Array.from({length:376},(_,i)=>[new Date(ts+i*60000).toISOString(),n,n+15,n-12,n+8]).reverse()};
  };
  const url='http://127.0.0.1:'+app.server.address().port+'/live?scope=nse&ohlc=1&day='+day;
  for(let i=0;i<2;i++){
    const data=await(await fetch(url)).json();
    assert.equal(data.items[0].ohlc.length,375);
    assert.deepEqual(data.items[1].ohlc[0],[ts,63000,63015,62988,63008]);
    assert.equal(data.items[0].frames.length,1);
  }
  assert.equal(calls,2);
});

test("NSE-only collector leaves old SENSEX history intact and refuses new SENSEX frames",async t=>{
  const {DatabaseSync}=await import('node:sqlite');
  const {mkdtempSync,rmSync}=await import('node:fs');
  const {tmpdir}=await import('node:os');
  const {join}=await import('node:path');
  const dir=mkdtempSync(join(tmpdir(),'tmt-nse-'));
  const DB_PATH=join(dir,'test.sqlite');
  create({DB_PATH}).close();
  const db=new DatabaseSync(DB_PATH);
  db.exec("insert into frames values('2025-01-01',2,'2025-01-02',1,1,x'AB')");
  const app=create({DB_PATH});
  t.after(()=>{app.close();db.close();rmSync(dir,{recursive:true,force:true})});
  const b=app.broker, ts=Date.now(), expiry=dateIST(ts+86400000);
  app.save({i:2,ts,spot:105,expiry,rows},0);
  b.token="fixture";
  b.open={NSE_INDEX:2,BSE_INDEX:2};
  for(const i of [0,1,2]) b.prices[i]={spot:105,ts};
  const calls=[];
  b.get=async(path,{instrument_key})=>{
    calls.push(instrument_key);
    return path.endsWith('/contract')?[{expiry}]:rows.map(r=>({...r,expiry,underlying_key:instrument_key}));
  };
  await b.collect();
  assert.deepEqual(calls.sort(),['NSE_INDEX|Nifty 50','NSE_INDEX|Nifty 50','NSE_INDEX|Nifty Bank','NSE_INDEX|Nifty Bank']);
  assert.deepEqual(db.prepare('select i from frames order by i').all().map(r=>r.i),[0,1,2]);
  assert.equal(db.prepare('select hex(data) as value from frames where i=2').get().value,'AB');
});

test('premium uses 09:15 IST for the same expiry and strike and survives replay',async t=>{
 const app=create({DB_PATH:':memory:',MARKET_PUBLIC_READ:'enabled',DEVICE_HISTORY:'enabled'});
 t.after(()=>app.close());
 await new Promise(done=>app.server.listen(0,'127.0.0.1',done));
 const day='2025-02-03', ts=Date.parse(day+'T09:15:00+05:30'),expiry='2025-02-06';
 const broker=app.broker;
 broker.token='fixture';
 broker.get=async path=>({candles:[[new Date(ts+60000).toISOString(),999],[new Date(ts).toISOString(),path.endsWith('/1')&&path.includes('CE')?65:45]]});
 const chain=rows.map(r=>({...r,call_options:{instrument_key:'NSE_FO|CE',market_data:{...r.call_options.market_data,ltp:60}},put_options:{instrument_key:'NSE_FO|PE',market_data:{...r.put_options.market_data,ltp:30}}}));
 const f={i:0,spot:105,expiry,ts,rows:chain};
 app.save(f,0);
 await new Promise(done=>setImmediate(done));
 const next={...f,ts:ts+300000};
 app.save(next,0);
 assert.deepEqual(next.premium,[105,60,30,65,45]);
 const other={...f,expiry:'2025-02-13',ts:ts+300000};
 app.save(other,1);
 assert.equal(other.premium[3],undefined);
 const result=await(await fetch('http://127.0.0.1:'+app.server.address().port+'/live?day='+day+'&premium=1')).json();
 assert.deepEqual(result.items[0].frames[0][3],[105,60,30,65,45]);
});

test('IST scheduled five-minute quotes, deduplication, expiry and quarter-hour storage', async t => {
  const day='2025-02-03', expiry='2025-02-06';
  const start=Date.parse(day+'T09:15:00+05:30');
  const app=create({DB_PATH:':memory:',MARKET_PUBLIC_READ:'enabled',DEVICE_HISTORY:'enabled'});
  t.after(()=>app.close());
  const b=app.broker;
  b.sampled=true;
  b.token='fixture';
  b.state='connected';
  b.open.NSE_INDEX=2;
  let calls=0;
  b.get=async (path,{instrument_key})=>{
    if(path.endsWith('/contract'))return [{expiry}];
    calls++;
    return rows.map(r=>({...r,expiry,underlying_key:instrument_key}));
  };
  assert.equal(sampleSlot(start-1),null);
  assert.equal(sampleSlot(start+375*60000),null);
  const clock=Date.now;
  try {
    for (const m of [0,5,10,15,20,25,30,35]) {
      const now=start+m*60000+3000;
      Date.now=()=>now;
      b.prices={0:{ts:now,spot:105},1:{ts:now,spot:105}};
      await b.collect();
      await b.collect();
      b.prices[0]={ts:now+60000,spot:106};
      Date.now=()=>now+60000;
      await b.collect();
      assert.equal(update(b,0,[],now+299000).items[0].price.spot,105);
      assert.equal(update(b,0,[],now+346000).items[0].price,null);
    }
  } finally {Date.now=clock}
  assert.equal(calls,16);
  await new Promise(done=>app.server.listen(0,'127.0.0.1',done));
  for(const suffix of ['', '&history=15']){
    const data=await(await fetch('http://127.0.0.1:'+app.server.address().port+'/live?day='+day+suffix)).json();
    for(const item of data.items)
      assert.deepEqual(item.frames.map(r=>Math.floor((r[0]-start)/60000)),[0,15,30]);
  }
});

test('late tick recovers spot, failed chain never borrows prior slot or backfills history', async t=>{
  const day='2025-02-03', expiry='2025-02-06';
  const app=create({DB_PATH:':memory:',MARKET_PUBLIC_READ:'enabled',DEVICE_HISTORY:'enabled'});
  t.after(()=>app.close());
  const b=app.broker,clock=Date.now;
  b.sampled=true; b.token='fixture'; b.state='connected'; b.open.NSE_INDEX=2;
  let calls=0;
  b.get=async (path,{instrument_key})=>{
    if(path.endsWith('/contract'))return [{expiry}];
    calls++;
    if(calls===2) throw Object.assign(Error('test'),{status:429});
    return rows.map(r=>({...r,expiry,underlying_key:instrument_key}));
  };
  const start=Date.parse(day+'T09:15:00+05:30');
  try {
    for(const m of [0,5,10,17]){
      const now=start+m*60000+3000;
      Date.now=()=>now;
      b.prices[0]={ts:now,spot:105};
      await b.collect();
      await b.collect();
      const item=update(b,0,[],now).items[0];
      assert.equal(item.price.spot,105);
      if(m===5){
        assert.equal(item.frame,null);
        assert.equal(b.samples[0].status,'HTTP 429');
      }else assert.equal(item.frame.ts,now);
    }
    assert.equal(calls,4);
    b.connectedAt=start;
    let resets=0;
    b.ws={terminate(){resets++}};
    Date.now=()=>start+20*60000;
    await b.collect(); await b.collect();
    assert.equal(resets,1);
    b.ws=null;
  }finally{Date.now=clock}
  await new Promise(done=>app.server.listen(0,'127.0.0.1',done));
  const url='http://127.0.0.1:'+app.server.address().port;
  const data=await(await fetch(url+'/live?day='+day)).json();
  assert.equal(data.items[0].frames.length,1);
  const health=await(await fetch(url+'/health?feed=1')).json();
  assert.equal(health.indices[0].result,'ready');
  assert.equal(health.indices[1].tickAgeSec,null);
  assert.ok(!JSON.stringify(health).includes('fixture'));
});
