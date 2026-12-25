// Supplement existing TMT receipts only. Never replace OI or infer a missing price.
import {DatabaseSync} from 'node:sqlite';
import {readFileSync} from 'node:fs';
import {gunzipSync} from 'node:zlib';
import {setTimeout as wait} from 'node:timers/promises';
import {indices,metrics,dateIST} from './market.mjs';
import {tokenVault} from './vault.mjs';

export async function supplement(db,day,get){
  const start=Date.parse(day+'T09:15:00+05:30');
  if(!Number.isFinite(start)||dateIST(start)!==day||day>=dateIST(Date.now()))throw Error('Use a completed date YYYY-MM-DD');
  const addOpen=db.prepare('insert or ignore into option_opens values(?,?,?,?,?,?)');
  const addClose=db.prepare('insert or ignore into option_closes values(?,?,?,?,?,?,?)');
  let opens=0,closes=0;
  for(const [i,key] of indices.entries()){
    const groups=new Map();
    for(const {data} of db.prepare('select data from frames where day=? and i=?').iterate(day,i)){
      const f=JSON.parse(gunzipSync(data));
      if(f.i!==i||dateIST(f.ts)!==day)continue;
      const atm=metrics(f.rows,f.spot)[5], id=f.expiry+'/'+atm;
      if(!groups.has(id))groups.set(id,{atm,expiry:f.expiry,times:[]});
      if(f.source==='upstox-5m-atm5')groups.get(id).times.push(f.ts);
    }
    if(!groups.size) continue;
    const contracts=await get('v2/option/contract?instrument_key='+encodeURIComponent(key));
    for(const {atm,expiry,times} of groups.values()){
      const ids=['CE','PE'].map(side=>contracts.find(c=>c.instrument_type===side&&c.expiry===expiry&&c.strike_price===atm)?.instrument_key);
      if(!ids.every(id=>id?.startsWith('NSE_FO|')))continue;
      const legs=[];
      for(const id of ids){
        const response=await get('v3/historical-candle/'+encodeURIComponent(id)+'/minutes/5/'+day+'/'+day);
        legs.push(new Map(response.candles.map(c=>[Date.parse(c[0]),c])));
      }
      const pair=(ts,field)=>legs.map(m=>m.get(ts)?.[field]);
      const valid=arr=>arr.every(x=>Number.isFinite(x)&&x>0);
      const open=pair(start,1);
      if(valid(open))opens+=addOpen.run(day,i,expiry,atm,...open).changes;
      for(const ts of times){
        const close=pair(ts-300000,4);
        if(valid(close))closes+=addClose.run(day,i,expiry,atm,ts,...close).changes;
      }
    }
  }
  return {day,opens,closes};
}

if(import.meta.main){
 const db=new DatabaseSync('data/tmt.sqlite',{timeout:5000});
 try{
  const token=tokenVault(db,JSON.parse(readFileSync('private.json','utf8'))).load();
  if(!token)throw Error('Upstox token required');
  const get=async path=>{
    await wait(350);
    const res=await fetch('https://api.upstox.com/'+path,{headers:{Authorization:'Bearer '+token},redirect:'error',signal:AbortSignal.timeout(15000)});
    if(!res.ok)throw Error('Upstox HTTP '+res.status);
    return (await res.json()).data;
  };
  console.log('New price pairs',await supplement(db,process.argv[2],get));
 }catch(e){console.error(e.message);process.exitCode=1}finally{db.close()}
}
