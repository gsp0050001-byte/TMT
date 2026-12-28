import test from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { create } from "./server.mjs";
import { update } from "./stream.mjs";

test("live endpoint restricts devices to quotes and expires stale data", async t => {
  const key = "tmt_" + "a".repeat(64);
  const app = create({DB_PATH:":memory:",MARKET_DEVICE_HASHES:createHash("sha256").update(key).digest("hex")});
  t.after(()=>app.close());
  await new Promise(done=>app.server.listen(0,"127.0.0.1",done));
  const get = (path,code=key)=>fetch("http://127.0.0.1:"+app.server.address().port+path,{headers:{Authorization:"Bearer "+code}});
  assert.equal((await get("/live","invalid")).status,403);
  for(const path of ["/admin/login","/sessions","/snapshot","/rules"])
    assert.equal((await get(path)).status,401);
  const b=app.broker, now=Date.now();
  b.state="connected";
  b.open.NSE_INDEX=2;
  b.prices[0]={spot:24100,ts:now};
  b.expiries[0]=["first","second"];
  b.frames["0:second"]={ts:now,expiry:"second"};
  const res=await get("/live?rank=1");
  const reader=res.body.getReader();
  const line=JSON.parse(new TextDecoder().decode((await reader.read()).value).split("\n")[0]);
  assert.equal(line.items[0].frame.expiry,"second");
  assert.equal(line.items[0].price.spot,24100);
  await reader.cancel();
  assert.equal(update(b,1,[now],now).items[0].frame,undefined);
  assert.equal(update(b,1,[],now+46000).items[0].price,null);
  b.open.NSE_INDEX=3;
  assert.equal(update(b,1,[],now).items[0].frame,null);
});

import { Broker, packet, indices } from "./market.mjs";
test("V3 binary packets reach only NSE indices, ignore older ticks and clear on close", () => {
  const b = new Broker(()=>{});
  const now = Date.now();
  const status = n => b.receive(packet.encode({
    marketInfo:{segmentStatus:{NSE_INDEX:n,BSE_INDEX:n}}
  }).finish());
  const send = (currentTs, value) => b.receive(packet.encode({
    currentTs, feeds:Object.fromEntries(indices.map((key,i)=>[key,{ltpc:{ltp:value+i}}]))
  }).finish());
  assert.deepEqual(indices,["NSE_INDEX|Nifty 50","NSE_INDEX|Nifty Bank"]);
  status(2);
  b.receive(packet.encode({currentTs:now,feeds:{"BSE_INDEX|SENSEX":{ltpc:{ltp:80000}}}}).finish());
  assert.deepEqual(b.prices,{});
  send(now, 100);
  send(now-100, 200);
  assert.deepEqual(update(b,0,[],now).items.map(x=>x.price.spot),[100,101]);
  status(3);
  assert.deepEqual(b.prices,{});
});

test("public mode serves only anonymous read-only market routes", async t => {
  const app=create({DB_PATH:":memory:",MARKET_PUBLIC_READ:"enabled",DEVICE_HISTORY:"enabled"});
  t.after(()=>app.close());
  await new Promise(done=>app.server.listen(0,"127.0.0.1",done));
  const get=(path,method="GET")=>fetch("http://127.0.0.1:"+app.server.address().port+path,{method});
  const scoped=await get("/live?scope=nse");
  const reader=scoped.body.getReader();
  const line=new TextDecoder().decode((await reader.read()).value).split("\n")[0];
  assert.equal(JSON.parse(line).items.length,2);
  await reader.cancel();
  assert.equal((await (await get("/live?day=2025-01-01&scope=nse")).json()).items.length,2);
  const live=await get("/live");
  assert.equal(live.status,200);
  await live.body.cancel();
  assert.equal((await get("/live?day=2025-01-01")).status,200);
  for(const path of ["/admin/login","/oauth/callback","/sessions","/device","/snapshot"])
    assert.equal((await get(path)).status,403);
  assert.equal((await get("/live","POST")).status,403);
});

test('installer verifies running cadence without loading a historical session', async t => {
  const app=create({DB_PATH:":memory:",MARKET_PUBLIC_READ:"enabled",DEVICE_HISTORY:"enabled"});
  t.after(()=>app.close());
  await new Promise(done=>app.server.listen(0,"127.0.0.1",done));
  const get=async suffix=>(await fetch("http://127.0.0.1:"+app.server.address().port+"/health"+suffix)).json();
  assert.deepEqual(await get("?cadence=1"), {ok:true});
  app.broker.sampled=true;
  assert.deepEqual(await get(""), {ok:true});
  assert.deepEqual(await get("?cadence=1"), {ok:true,liveMinutes:5,historyMinutes:15,
    indices:["NSE_INDEX|Nifty 50","NSE_INDEX|Nifty Bank"],historyEnabled:true});
});
