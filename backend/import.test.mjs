import {supplement} from './TMT-Premiums.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,writeFileSync,rmSync,mkdirSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {tokenVault} from './vault.mjs';
import {create} from './server.mjs';
import {DatabaseSync} from 'node:sqlite';
import timers from 'node:timers/promises';
import {syncBuiltinESMExports} from 'node:module';

test('archive skips missing puts and out of session bars, preserves slots and serves recordings',async t=>{
 const dir=mkdtempSync(join(tmpdir(),'tmt-check-'));
 const old=process.cwd(),real=global.fetch;
 process.chdir(dir);
 mkdirSync('data');
 const app=create({DB_PATH:'data/tmt.sqlite',MARKET_PUBLIC_READ:'enabled',DEVICE_HISTORY:'enabled'});
 const config={UPSTOX_VAULT_KEY:'c'.repeat(64)};
 const db=new DatabaseSync('data/tmt.sqlite');
 t.after(()=>{global.fetch=real;db.close();app.close();process.chdir(old);rmSync(dir,{recursive:true,force:true})});
 writeFileSync('private.json',JSON.stringify(config));
 tokenVault(db,config).save('fixture');
 global.fetch=async url=>{
  assert.ok(!url.includes('SENSEX'));
  const contracts=[];
  for(let k=500;k<=1500;k+=50)for(const side of ['CE','PE'])
   contracts.push({strike_price:k,instrument_type:side,expiry:'2026-12-29',instrument_key:k+side});
  const candles=url.includes('days/1')?[['2026-12-23',0,0,0,0,0,9]]:
   ['09:10','09:15','09:20','15:30'].filter(x=>x!=='09:20'||!url.includes('1000PE')).map(x=>['2026-12-24T'+x+':00+05:30',0,0,0,1000,0,10]);
  return Response.json({data:url.includes('contract')?contracts:{candles}});
 };
 t.mock.method(timers,'setTimeout',async()=>{});
 syncBuiltinESMExports();
 process.argv.push('--save');
 for(let n=0;n<2;n++){
  await import('./TMT-Import.mjs?'+n);
  assert.equal(db.prepare('select count(*) n from frames').get().n,2);
 }
 process.argv.pop();
 const get=async path=>path.includes('/contract')?['CE','PE'].map(instrument_type=>({
   instrument_type,expiry:'2026-12-29',strike_price:1000,instrument_key:'NSE_FO|'+instrument_type
 })):{candles:[['2026-12-24T09:15:00+05:30',20,25,10,15]]};
 const result=await supplement(db,'2026-12-24',get);
 assert.equal(result.opens,2);
 assert.equal(result.closes,2);
 assert.equal((await supplement(db,'2026-12-24',get)).closes,0);
 await new Promise(ok=>app.server.listen(0,'127.0.0.1',ok));
 const body=await (await real('http://127.0.0.1:'+app.server.address().port+'/live?day=2026-12-24&premium=1')).json();
 for(const item of body.items)assert.deepEqual(item.frames[0][3],[1000,15,15,20,20]);
 for(const item of body.items)assert.deepEqual(item.frames[0][2][5],[1000,10,9,10,9]);
});
