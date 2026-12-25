import {DatabaseSync} from 'node:sqlite';
import {gunzipSync} from 'node:zlib';
import {isDeepStrictEqual} from 'node:util';
import {dateIST,metrics} from './market.mjs';

const interval=300000;
async function get(query){
  const r=await fetch('http://127.0.0.1:17321/live?rank=0'+query,
    {signal:AbortSignal.timeout(20000),redirect:'error'});
  if(!r.ok) throw Error('Backend HTTP '+r.status);
  if(query) return r.json();
  const reader=r.body.pipeThrough(new TextDecoderStream()).getReader();
  try {
    let line='';
    while(!line.includes('\n')){
      const chunk=await reader.read();
      if(chunk.done || line.length>16000000) throw Error('Invalid stream');
      line+=chunk.value;
    }
    return JSON.parse(line.split('\n')[0]);
  } finally {await reader.cancel();}
}

export function verify(db,live,archive,now){
  const day=dateIST(now), slot=Math.floor(now/interval);
  return ['NIFTY','BANKNIFTY','SENSEX'].map((name,i)=>{
    const item=live.items[i],expiry=item?.dates?.[0];
    const outcome=status=>({name,expiry,status});
    if(live.state!=='connected') return outcome('Feed: '+live.state);
    if(!expiry || !item.price || !item.frame || item.frame.expiry!==expiry ||
      ![item.price.ts,item.frame.ts].every(t=>t>=now-45000 && t<=now+2000))
      return outcome('Missing fresh spot or chain');
    const rows=db.prepare('SELECT slot,ts,data FROM frames WHERE day=? AND i=? AND expiry=? ORDER BY slot DESC LIMIT 2').all(day,i,expiry);
    if(rows.length<2) return outcome('Need two recorded slots, found '+rows.length);
    if(rows[0].slot<slot-1 || rows[0].slot>slot || rows[0].slot!==rows[1].slot+1)
      return outcome('Stale or skipped slot');
    const a=archive.items[i];
    if(archive.day!==day||a?.dates?.[0]!==expiry) return outcome('Replay day/expiry mismatch');
    for(const row of rows){
      const f=JSON.parse(gunzipSync(row.data));
      if(f.source || f.i!==i || f.expiry!==expiry || f.ts!==row.ts || dateIST(f.ts)!==day ||
         Math.floor(f.ts/interval)!==row.slot || f.ts>now) return outcome('Imported or inconsistent row');
      metrics(f.rows,f.spot);
      const compact=f.rows.map(r=>{
        const c=r.call_options.market_data,p=r.put_options.market_data;
        return [r.strike_price,c.oi,c.prev_oi,p.oi,p.prev_oi];
      });
      if(!a.frames.some(x=>isDeepStrictEqual(x,[f.ts,f.spot,compact]))) return outcome('Replay mismatch');
    }
    return {...outcome('PASS'),timesIST:rows.reverse().map(r=>new Date(r.ts+19800000).toISOString().slice(11,19)).join(', ')};
  });
}

if(import.meta.main){
  try{
    const live=await get('');
    console.log('Feed:',live.state);
    if(live.state!=='connected') throw Error('No active feed. Recording unverified.');
    const archive=await get('&day='+dateIST(Date.now()));
    const db=new DatabaseSync('data/tmt.sqlite',{readOnly:true,timeout:5000});
    try{
      const checks=verify(db,live,archive,Date.now());
      console.table(checks);
      if(checks.some(c=>c.status!=='PASS'))process.exitCode=1;
    }finally{db.close()}
  }catch(e){console.error(e.cause?.code||e.message);process.exitCode=1}
}
