// One regular IST session, nearest active expiry confirmed by VPS diagnostics.
import {DatabaseSync} from 'node:sqlite';
import {readFileSync} from 'node:fs';
import {gzipSync} from 'node:zlib';
import {setTimeout as wait} from 'node:timers/promises';
import {tokenVault} from './vault.mjs';
import {indices,metrics} from './market.mjs';

const day='2026-12-24', prior='2026-12-23', interval=300000;
const start=Date.parse(day+'T09:15:00+05:30');
const expiries=['2026-12-29','2026-12-29','2026-12-31'];
const save=process.argv.includes('--save');
const price=x=>Number.isFinite(x)&&x>0;
const valid=x=>Number.isSafeInteger(x)&&x>=0;
async function main(){
 const db=new DatabaseSync('data/tmt.sqlite',{readOnly:!save,timeout:5000});
 try {
 const token=tokenVault(db,JSON.parse(readFileSync('private.json','utf8'))).load();
 if(!token) throw Error('No stored token');
 async function get(path){
  for(let n=0;n<3;n++){
   await wait(300);
   const res=await fetch('https://api.upstox.com/'+path,{redirect:'error',signal:AbortSignal.timeout(20000),
     headers:{Authorization:'Bearer '+token,Accept:'application/json'}});
   if((res.status===429||res.status>=500)&&n<2){await res.body?.cancel();await wait(3000*(n+1));continue}
   if(!res.ok) throw Error('Upstox HTTP '+res.status);
   return (await res.json()).data;
  }
 }
 async function candles(key,daily=false){
  const period=daily?'days/1/'+prior+'/'+prior:'minutes/5/'+day+'/'+day;
  const data=await get('v3/historical-candle/'+encodeURIComponent(key)+'/'+period);
  if(!Array.isArray(data?.candles)) throw Error('Unexpected candle response');
  return data.candles;
 }
 const pending=[];
 for(const [i,key] of indices.entries()){
  const expiry=expiries[i],step=i===0?50:100;
  console.log(key,day,expiry);
  const contracts=await get('v2/option/contract?instrument_key='+encodeURIComponent(key));
  const keys=new Map(contracts.filter(c=>c.expiry===expiry).map(c=>[c.strike_price+c.instrument_type,c.instrument_key]));
  if(!keys.size){console.log('Expiry no longer active');continue}
  const slots=new Map(),needed=new Set();
  for(const [time,,,,spot] of await candles(key)){
   const ts=Date.parse(time);
   if(!price(spot)||ts<start||ts>=start+75*interval||(ts-start)%interval!==0) continue;
   const atm=Math.round(spot/step)*step;
   const strikes=Array.from({length:11},(_,j)=>atm+(j-5)*step);
   if(slots.has(ts)) throw Error('Duplicate spot candle');
   slots.set(ts,{spot,strikes});
   for(const k of strikes) for(const side of ['CE','PE']) needed.add(k+side);
  }
  console.log('Regular spot bars',slots.size,'Option series',needed.size);
  const series=new Map();
  for(const id of needed){
   const instrument=keys.get(id);
   if(!instrument) continue;
   const baseline=(await candles(instrument,true)).filter(c=>c[0].startsWith(prior));
   if(baseline.length!==1||!valid(baseline[0][6])) continue;
   const byTime=new Map();
   for(const c of await candles(instrument)){
    const ts=Date.parse(c[0]);
    if(!slots.has(ts)||!valid(c[6])) continue;
    if(byTime.has(ts)) throw Error('Duplicate option candle');
    byTime.set(ts,{market_data:{oi:c[6],prev_oi:baseline[0][6]}});
   }
   series.set(id,byTime);
  }
  let count=0;
  for(const [time,{spot,strikes}] of slots){
   const rows=strikes.map(k=>({strike_price:k,call_options:series.get(k+'CE')?.get(time),put_options:series.get(k+'PE')?.get(time)}));
   if(rows.some(r=>!r.call_options||!r.put_options)) continue;
   metrics(rows,spot);
   const ts=time+interval;
   pending.push([day,i,expiry,Math.floor(ts/interval),ts,gzipSync(JSON.stringify({i,expiry,ts,spot,rows,source:'upstox-5m-atm5'}))]);
   count++;
  }
  console.log('Complete ATM +/-5 bars',count,'of 75. Series with previous daily OI',series.size);
 }
 if(!pending.length) throw Error('No complete frames. Nothing written.');
 if(!save) return console.log('Preview only. No changes.');
 db.exec('BEGIN IMMEDIATE');
 try{
  const insert=db.prepare('insert or ignore into frames(day,i,expiry,slot,ts,data) values(?,?,?,?,?,?)');
  let added=0;
  for(const row of pending) added+=insert.run(...row).changes;
  db.exec('COMMIT');
  console.log('Inserted',added,'Existing slots preserved',pending.length-added);
 }catch(e){db.exec('ROLLBACK');throw e}
 }finally{db.close()}
}
await main().catch(e=>{console.error('Import stopped:',e.message);process.exitCode=1});
