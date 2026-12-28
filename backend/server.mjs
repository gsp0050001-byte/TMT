import { tokenVault } from "./vault.mjs";
import { allowed, stream, update } from "./stream.mjs";
import { createServer } from "node:http";
import { DatabaseSync } from "node:sqlite";
import { gzipSync, gunzipSync } from "node:zlib";
import { randomUUID } from "node:crypto";
import { GoogleAuth } from "google-auth-library";
import { Broker, LIVE_MS, HISTORY_MS, indices, metrics, validRule, tripped, dateIST } from "./market.mjs";

const json = JSON.stringify;
const names = ["NIFTY", "BANKNIFTY"];
const fields = ["spot", "CIO", "PCR", "call OI change", "put OI change", "ATM"];
export function create(env, identity, sendPush) {
  const db = new DatabaseSync(env.DB_PATH || "tmt.sqlite");
  db.exec(`
 pragma journal_mode=WAL;
 create table if not exists option_opens(day text,i integer,expiry text,strike integer,ce real,pe real,primary key(day,i,expiry,strike));
 create table if not exists option_closes(day text,i integer,expiry text,strike integer,ts integer,ce real,pe real,primary key(day,i,expiry,strike,ts));
 create table if not exists spot_minutes(day text,i integer,data blob,primary key(day,i));
 create table if not exists frames(day text,i integer,expiry text,slot integer,ts integer,data blob,primary key(day,i,expiry,slot));
 create table if not exists session_tail(day text,i integer,expiry text,ts integer,data blob,primary key(day,i,expiry));
 create table if not exists devices(token text primary key,uid text);
 create table if not exists rules(uid text primary key,data text);
 create table if not exists events(id integer primary key,uid text,ts integer,body text);
 create table if not exists outbox(id integer primary key,uid text,token text,body text,attempt integer default 0,due integer default 0);
 `);
  const admins = new Set((env.ADMIN_IDS || "").split(",").filter(Boolean));
  const members = new Set([
    ...admins,
    ...(env.MARKET_USER_IDS || "").split(",").filter(Boolean),
  ]);
  const states = new Map();
  const origin = env.PUBLIC_ORIGIN;
  const callback = origin + "/oauth/callback";
  const auth = new GoogleAuth({
    scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
  });
  async function push(token, body) {
    const client = await auth.getClient();
    await client.request({
      url:
        "https://fcm.googleapis.com/v1/projects/" +
        env.FIREBASE_PROJECT_ID +
        "/messages:send",
      method: "POST",
      data: {
        message: {
          token,
          notification: { title: "TMT CIO", body },
          android: { priority: "high", ttl: "300s" },
        },
      },
    });
  }
  let draining = false;
  async function drain() {
    if (draining || !(env.FIREBASE_PROJECT_ID || sendPush)) return;
    draining = true;
    try {
      for (const row of db
        .prepare("select * from outbox where due<=? limit 30")
        .all(Date.now())) {
        try {
          if (
            db
              .prepare("select 1 from devices where uid=? and token=?")
              .get(row.uid, row.token)
          )
            await (sendPush || push)(row.token, row.body);
        } catch (e) {
          if (e.response?.status === 404)
            db.prepare("delete from devices where token=?").run(row.token);
          else if (row.attempt < 4) {
            db.prepare(
              "update outbox set attempt=attempt+1,due=? where id=?",
            ).run(Date.now() + 5000 * 2 ** row.attempt, row.id);
            continue;
          }
        }
        db.prepare("delete from outbox where id=?").run(row.id);
      }
    } finally {
      draining = false;
    }
  }
  const opening = db.prepare('select ce,pe from option_opens where day=? and i=? and expiry=? and strike=?');
  const closing = db.prepare('select ce,pe from option_closes where day=? and i=? and expiry=? and strike=? and ts=?');
  const pendingOpen = new Set(), retryOpen = new Map();
  const positive = v => Number.isFinite(v) && v>0;
  function premium(f,atm,live=false) {
    const day=dateIST(f.ts);
    const key=[day,f.i,f.expiry,atm];
    const row=f.rows.find(r=>r.strike_price===atm);
    if(!row) return null;
    const legs=[row.call_options,row.put_options];
    const current=legs.map(l=>l.market_data.ltp);
    const open=opening.get(...key);
    const id=key.join('/');
    if(live && !open && broker.token && !pendingOpen.has(id) && (retryOpen.get(id)||0)<=Date.now()
       && legs.every(l=>typeof l.instrument_key==='string' && l.instrument_key.startsWith('NSE_FO|'))){
      pendingOpen.add(id);
      const token=broker.token;
      const start=Date.parse(day+'T09:15:00+05:30');
      // Do not delay or drop a live OI receipt while obtaining the session open.
      Promise.all(legs.map(async leg=>{
        const data=await broker.get('v3/historical-candle/intraday/'+encodeURIComponent(leg.instrument_key)+'/minutes/1',{},token);
        return data.candles.find(c=>Date.parse(c[0])===start)?.[1];
      })).then(values=>{
        if(values.every(positive) && broker.token===token)
          db.prepare('insert or ignore into option_opens values(?,?,?,?,?,?)').run(...key,...values);
      }).catch(()=>{}).finally(()=>{
        pendingOpen.delete(id);
        if(retryOpen.size>256)retryOpen.clear();
        retryOpen.set(id,Date.now()+60000);
      });
    }
    if(!current.every(positive) && f.source==='upstox-5m-atm5'){
      const old=closing.get(...key,f.ts);
      if(old) return [atm,old.ce,old.pe,open?.ce,open?.pe];
    }
    return [atm,...current,open?.ce,open?.pe];
  }
  function save(frame, rank) {
    const { i, expiry, ts, rows, spot } = frame;
    if (!indices[i]) return;
    const day = dateIST(ts);
    const readings = [metrics(rows, spot), metrics(rows, spot, true)];
    const detail=premium(frame,readings[0][5],true);
    if(detail.slice(1).some(positive)) frame.premium=detail;
    db.exec("BEGIN IMMEDIATE");
    try {
      // Keep legacy slot keys and existing imports. Only quarter-hour snapshots
      // are persisted by the scheduled collector. Alerts still run every five minutes.
      if (frame.slotStart == null || (frame.slotStart % HISTORY_MS === 0 && ts - frame.slotStart < 60000)) {
        const compressed = gzipSync(json(frame));
        db.prepare("insert into session_tail values (?,?,?,?,?) on conflict(day,i,expiry) do update set ts=excluded.ts,data=excluded.data where excluded.ts>session_tail.ts")
          .run(day,i,expiry,ts,compressed);
        db.prepare("insert or ignore into frames values (?,?,?,?,?,?)").run(
          day,
          i,
          expiry,
          Math.floor(ts / LIVE_MS),
          ts,
          compressed,
        );
      }
      for (const { uid, data } of db.prepare("select * from rules").all()) {
        if (!members.has(uid)) continue;
        const rules = JSON.parse(data);
        let changed = false;
        for (const r of rules) {
          if (!r.on || r.i !== i || r.rank !== rank) continue;
          const value = readings[r.full ? 1 : 0][r.type];
          if (tripped(r, value, r.last)) {
            r.on = false;
            r.hit = true;
            changed = true;
            const body =
              names[i] +
              " " +
              fields[r.type] +
              " " +
              Number(value.toFixed(2)) +
              " · " +
              expiry;
            db.prepare("insert into events(uid,ts,body) values(?,?,?)").run(
              uid,
              ts,
              body,
            );
            db.prepare(
              "insert into outbox(uid,token,body) select uid,token,? from devices where uid=?",
            ).run(body, uid);
          }
          if (r.type === 5 && r.last !== value) {
            r.last = value;
            changed = true;
          }
        }
        if (changed)
          db.prepare("update rules set data=? where uid=?").run(
            json(rules),
            uid,
          );
      }
      db.exec("COMMIT");
    } catch (e) {
      db.exec("ROLLBACK");
      throw e;
    }
  }
  const vault = env.UPSTOX_VAULT_KEY ? tokenVault(db, env) : null;
  const broker = new Broker(save, () => vault?.clear());
  const savedToken = vault?.load();
  if (savedToken) broker.reset(savedToken);
  async function user(token) {
    if (!token || !env.SUPABASE_URL || token.startsWith("Bearer tmt_")) return;
    const res = await fetch(env.SUPABASE_URL + "/auth/v1/user", {
      headers: { apikey: env.SUPABASE_PUBLISHABLE_KEY, authorization: token },
      signal: AbortSignal.timeout(6000),
      redirect: "error",
    });
    if (res.ok) return (await res.json()).id;
  }
  const holidays = new Map();
  async function holidayOn(day) {
    if ((env.MARKET_HOLIDAYS || "").split(",").includes(day)) return true;
    if (holidays.has(day)) return holidays.get(day);
    if (env.UPSTOX_CALENDAR !== "enabled") return false;
    try {
      const response = await fetch("https://api.upstox.com/v2/market/holidays/" + day,
        { redirect: "error", signal: AbortSignal.timeout(3000) });
      if (!response.ok) return false;
      const result = await response.json();
      if (!Array.isArray(result.data)) return false;
      const closed = result.data.some(item => item.date === day &&
        item.holiday_type === "TRADING_HOLIDAY" &&
        item.closed_exchanges?.includes("NSE"));
      if (holidays.size >= 365) holidays.clear();
      holidays.set(day,closed);
      return closed;
    } catch { return false; }
  }
  // A single exchange day, only the fields used by the dashboard. Keep
  // the original five-minute recording API and access policy intact.
  const pendingBars = new Map(), retryAfter = new Map();
  async function spotMinutes(day, i, today) {
    const key = day + ':' + i;
    const stored = db.prepare('select data from spot_minutes where day=? and i=?').get(day,i);
    if (stored) return JSON.parse(gunzipSync(stored.data));
    if (pendingBars.has(key)) return pendingBars.get(key).catch(()=>[]);
    if (!broker.token || pendingBars.size >= 4) return [];
    if (retryAfter.get(key)?.until>Date.now()) return retryAfter.get(key).rows;
    const start = Date.parse(day+'T09:15:00+05:30');
    const job = (async()=>{
      const id = encodeURIComponent(indices[i]);
      const path = day===today ? 'v3/historical-candle/intraday/'+id+'/minutes/1'
        : 'v3/historical-candle/'+id+'/minutes/1/'+day+'/'+day;
      const data = await broker.get(path);
      const rows = new Map();
      for(const [stamp,o,h,l,c] of data.candles){
        const t=Date.parse(stamp);
        if(!Number.isFinite(t)||t<start||t>=start+375*60000||(t-start)%60000||
           t+60000>Date.now() || ![o,h,l,c].every(n=>Number.isFinite(n)&&n>0) ||
           h<Math.max(o,c)||l>Math.min(o,c)) continue;
        rows.set(t,[t,o,h,l,c]);
      }
      const result=[...rows.values()].sort((a,b)=>a[0]-b[0]);
      if(result.length===375) db.prepare('insert or ignore into spot_minutes values(?,?,?)')
        .run(day,i,gzipSync(json(result)));
      return result;
    })();
    pendingBars.set(key,job);
    let rows=[]; try {rows=await job;return rows;} catch {return [];}
    finally {pendingBars.delete(key);if(retryAfter.size>=24)retryAfter.clear(); retryAfter.set(key,{until:(Math.floor(Date.now()/HISTORY_MS)+1)*HISTORY_MS,rows});}
  }
  async function session(q, reply) {
    const requested = q.get("day"), today = dateIST(Date.now());
    if (!/^\d{4}-\d{2}-\d{2}$/.test(requested) || requested > today ||
        !Number.isFinite(Date.parse(requested)) || dateIST(Date.parse(requested)) !== requested)
      return reply("Invalid trading date", 400);
    let day = requested;
    if (requested === today && q.get("latest") === "1")
      day = db.prepare("select max(day) as day from frames where day<=? and i<?").get(today,indices.length).day || today;
    const rank = q.get("rank") === "1" ? 1 : 0;
    const items = [];
    for (let i=0;i<indices.length;i++) {
      const dates = db.prepare("select distinct expiry from frames where day=? and i=? order by expiry")
        .all(day,i).map(r=>r.expiry);
      const expiry = dates[rank];
      const frames = [];
      if (expiry) {
        const rows = db.prepare("select ts,data from frames where day=? and i=? and expiry=? order by ts limit 288").all(day,i,expiry);
        const last = db.prepare("select ts,data from session_tail where day=? and i=? and expiry=?").get(day,i,expiry);
        if (last && last.ts > rows.at(-1)?.ts) rows.push(last);
        const seen = new Set();
        for (const row of rows) {
          if (q.get('history') === '15') {
            const slot = Math.floor(row.ts / HISTORY_MS);
            if (row.ts % HISTORY_MS >= LIVE_MS || seen.has(slot)) continue;
            seen.add(slot);
          }
          const f = JSON.parse(gunzipSync(row.data));
          if(f.i !== i || f.expiry !== expiry || dateIST(f.ts)!==day) continue;
          frames.push([f.ts,f.spot,f.rows.map(r=>{
            const c=r.call_options.market_data,p=r.put_options.market_data;
            return [r.strike_price,c.oi,c.prev_oi,p.oi,p.prev_oi];
          })]);
          if(q.get('premium')==='1') {
            const atm=metrics(f.rows,f.spot)[5];
            frames.at(-1).push(premium(f,atm));
          }
          if(frames.length%8===0) await new Promise(done=>setImmediate(done));
        }
      }
      items.push({dates,frames});
    }
    const holiday = day !== requested || !items.some(item=>item.dates.length) ? await holidayOn(requested) : false;
    if(q.get('ohlc')==='1') await Promise.all(items.slice(0,2).map(async(item,i)=>{
      if(item.frames.length) item.ohlc=await spotMinutes(day,i,today).catch(()=>[]);
    }));
    return reply({day,items,holiday});
  }
  const publicFeed = env.MARKET_PUBLIC_READ === "enabled";
  let active = 0, starts = 0, windowStart = Date.now();
  const server = createServer(async (req, res) => {
    res.setHeader("Cache-Control", "no-store");
    res.setHeader("Referrer-Policy", "no-referrer");
    res.setHeader("Content-Type", "application/json");
    const reply = (v, status = 200) => {
      res.statusCode = status;
      res.end(json(v));
    };
    try {
      const url = new URL(req.url, "http://localhost"),
        path = url.pathname,
        q = url.searchParams;
      if (publicFeed) {
        if (req.method !== "GET" || !["/health", "/live"].includes(path))
          return reply("Unavailable", 403);
        if (Date.now() - windowStart >= 10000) {
          starts = 0;
          windowStart = Date.now();
        }
        if (path === "/live") {
          if (++starts > 240 || active >= 500) return reply("Busy", 429);
          active++;
          res.once("close", () => active--);
        }
      }
      if (path === "/health") {
        if (q.get("feed") === "1") {
          const now=Date.now();
          const age=ts=>Number.isFinite(ts)?Math.floor((now-ts)/1000):null;
          return reply({state:broker.state,open:broker.open.NSE_INDEX===2,
            indices:indices.map((name,i)=>({
              name,tickAgeSec:age(broker.prices[i]?.ts),spotAgeSec:age(broker.samples[i]?.ts),
              chainAgeSec:age(broker.frames[i+":"+broker.expiries[i]?.[0]]?.ts),
              result:broker.samples[i]?.status ?? "no sample"
            }))});
        }
        if (q.get("cadence") === "1" && broker.sampled) {
          return reply({ok:true, liveMinutes:LIVE_MS/60000, historyMinutes:HISTORY_MS/60000,
            indices, historyEnabled:env.DEVICE_HISTORY === "enabled"});
        }
        return reply({ ok: true });
      }
      if (path === "/oauth/callback") {
        const state = q.get("state"),
          entry = states.get(state);
        states.delete(state);
        if (
          !entry ||
          entry.until < Date.now() ||
          !admins.has(entry.uid) ||
          !q.get("code")
        )
          return reply("Invalid or expired authorization", 400);
        const response = await fetch(
          "https://api.upstox.com/v2/login/authorization/token",
          {
            method: "POST",
            redirect: "error",
            signal: AbortSignal.timeout(10000),
            body: new URLSearchParams({
              grant_type: "authorization_code",
              code: q.get("code"),
              client_id: env.UPSTOX_CLIENT_ID,
              client_secret: env.UPSTOX_CLIENT_SECRET,
              redirect_uri: callback,
            }),
          },
        );
        const data = await response.json();
        if (
          !response.ok ||
          !data.access_token ||
          data.user_id !== env.UPSTOX_USER_ID
        )
          return reply("Broker account mismatch or token exchange failed", 403);
        vault?.save(data.access_token);
        broker.reset(data.access_token);
        return reply("Upstox connected. Return to TMT CIO.");
      }
      if (path === "/live") {
        if (req.method !== "GET") return reply("GET required", 405);
        if (!publicFeed && !allowed(req.headers.authorization, env.MARKET_DEVICE_HASHES))
          return reply("Device access denied", 403);
        if (q.has("day")) {
          if (env.DEVICE_HISTORY !== "enabled") return reply("Recordings disabled",403);
          return await session(q,reply);
        }
        return stream(res, broker, q.get("rank") === "1" ? 1 : 0);
      }
      const uid = await (identity || user)(req.headers.authorization);
      if (!uid) return reply("Sign in required", 401);
      if (!members.has(uid)) return reply("Market access not enabled", 403);
      const admin = admins.has(uid);
      if (path.startsWith("/admin/") && !admin)
        return reply("Administrator required", 403);
      let body = {};
      if (req.method === "POST") {
        let raw = "";
        for await (const chunk of req) {
          raw += chunk;
          if (raw.length > 32768) return reply("Payload too large", 413);
        }
        body = JSON.parse(raw || "{}");
      } else if (req.method !== "GET") return reply("Unsupported method", 405);
      const post = req.method === "POST";
      if (path === "/status")
        return reply({
          admin,
          state: broker.state,
          push: !!env.FIREBASE_PROJECT_ID,
        });
      if (path === "/admin/login" && post) {
        if (
          !origin?.startsWith("https://") ||
          !env.UPSTOX_CLIENT_ID ||
          !env.UPSTOX_CLIENT_SECRET ||
          !env.UPSTOX_USER_ID
        )
          return reply("Server configuration required", 503);
        for (const [k, v] of states)
          if (v.uid === uid || v.until < Date.now()) states.delete(k);
        const state = randomUUID();
        states.set(state, { uid, until: Date.now() + 300000 });
        return reply({
          url:
            "https://api.upstox.com/v2/login/authorization/dialog?" +
            new URLSearchParams({
              response_type: "code",
              client_id: env.UPSTOX_CLIENT_ID,
              redirect_uri: callback,
              state,
            }),
        });
      }
      if (path === "/admin/disconnect" && post) {
        states.clear();
        vault?.clear();
        broker.reset();
        return reply({ ok: true });
      }
      if (path === "/device" && post) {
        const token = body.token;
        if (
          typeof token !== "string" ||
          token.length < 32 ||
          token.length > 4096
        )
          return reply("Invalid token", 400);
        if (body.remove)
          db.prepare("delete from devices where uid=? and token=?").run(
            uid,
            token,
          );
        else if (
          db
            .prepare("select 1 from devices where token=? and uid!=?")
            .get(token, uid)
        )
          return reply("Device already registered", 409);
        else
          db.prepare("insert or ignore into devices values(?,?)").run(
            token,
            uid,
          );
        return reply({ ok: true });
      }
      if (path === "/alerts") {
        if (post) {
          if (
            !Array.isArray(body.rules) ||
            body.rules.length > 100 ||
            !body.rules.every((r) => validRule(r) && [0, 1].includes(r.rank))
          )
            return reply("Invalid rule", 400);
          const rules = body.rules.map(
            ({ i, type, value, above, on, hit, rank, full }) => ({
              i,
              type,
              value,
              above,
              on,
              hit: !!hit,
              rank,
              full: !!full,
            }),
          );
          db.prepare("insert or replace into rules values(?,?)").run(
            uid,
            json(rules),
          );
        }
        return reply({
          rules: JSON.parse(
            db.prepare("select data from rules where uid=?").get(uid)?.data ||
              "[]",
          ),
          events: db
            .prepare(
              "select ts,body from events where uid=? order by id desc limit 100",
            )
            .all(uid),
        });
      }
      if (path === "/snapshot") {
        const rank = q.get("rank") === "1" ? 1 : 0;
        if (broker.sampled) return reply(update(broker, rank, []));
        return reply({
          state: broker.state,
          items: names.map((_, i) => {
            const dates = broker.expiries[i] || [],
              price = broker.prices[i],
              frame =
                broker.frames[
                  i + ":" + dates[Math.min(rank, dates.length - 1)]
                ];
            const fresh = (v) => (v && Date.now() - v.ts < 45000 ? v : null);
            return { dates, price: fresh(price), frame: fresh(frame) };
          }),
        });
      }
      if (path === "/day") return await session(q,reply);
      if (path === "/sessions")
        return reply(
          db
            .prepare(
              "select day,i,expiry,count(*) as count from frames group by day,i,expiry order by day desc,i,expiry",
            )
            .all(),
        );
      if (path === "/history") {
        const rows = db
          .prepare(
            "select data from frames where day=? and i=? and expiry=? order by ts limit 288",
          )
          .all(q.get("day"), Number(q.get("i")), q.get("expiry"));
        return reply(rows.map((r) => JSON.parse(gunzipSync(r.data))));
      }
      reply("Not found", 404);
    } catch {
      reply("Request failed", 503);
    }
  });
  return {
    server,
    broker,
    save,
    drain,
    close() {
      broker.reset();
      server.close();
      server.closeAllConnections();
      db.close();
    },
  };
}
