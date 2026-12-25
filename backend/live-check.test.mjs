import test from 'node:test';
import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import {gzipSync} from 'node:zlib';
import {verify} from './TMT-Live-Check.mjs';
test('live check requires two adjacent real slots and matching replay per index',()=>{
 const db=new DatabaseSync(':memory:');
 db.exec('create table frames(day,i,expiry,slot,ts,data)');
 const day='2026-12-28',expiry='2026-12-29',now=Date.parse(day+'T09:26:00+05:30');
 const live={state:'connected',items:[]}, archive={day,items:[]};
 const option={market_data:{oi:100,prev_oi:90}};
 const rows=Array.from({length:11},(_,j)=>({strike_price:100+j,call_options:option,put_options:option}));
 for(let i=0;i<3;i++){
   const frames=[];
   live.items.push({dates:[expiry],price:{ts:now},frame:{ts:now,expiry}});
   archive.items.push({dates:[expiry],frames});
   for(const ts of [now-360000,now-60000]){
     const f={i,expiry,ts,spot:105,rows};
     db.prepare('insert into frames values(?,?,?,?,?,?)').run(day,i,expiry,Math.floor(ts/300000),ts,gzipSync(JSON.stringify(f)));
     frames.push([ts,105,rows.map(r=>[r.strike_price,100,90,100,90])]);
   }
 }
 const run=()=>verify(db,live,archive,now).map(c=>c.status);
 assert.deepEqual(run(),['PASS','PASS','PASS']);
 archive.items[0].frames[0][1]++;
 db.exec('delete from frames where i=1');
 live.items[2].price=null;
 assert.ok(run().every(x=>x!=='PASS'));
 db.close();
});
