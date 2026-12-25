const date=process.argv[2] || '2026-12-24';
if(!/^\d{4}-\d{2}-\d{2}$/.test(date)) throw Error('Use YYYY-MM-DD');
const url='http://127.0.0.1:17321/live?scope=nse&ohlc=1&day='+date;
const response=await fetch(url,{signal:AbortSignal.timeout(20000),redirect:'error'});
if(!response.ok)throw Error('Backend HTTP '+response.status);
const session=await response.json();
for(const [i,symbol] of ['NIFTY','BANKNIFTY'].entries()){
  const item=session.items[i];
  console.log(symbol,session.day,'OI frames',item.frames.length,'1m OHLC candles',item.ohlc?.length??0);
}
