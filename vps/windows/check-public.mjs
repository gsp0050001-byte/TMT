// Check only the loopback service. Never log response bodies or credentials.
async function probe(path, status, check) {
  const r = await fetch("http://127.0.0.1:17321"+path, {
    redirect:"manual", signal:AbortSignal.timeout(12000)
  });
  console.log(path, "HTTP", r.status);
  try {
    if (r.status !== status) throw Error("Expected HTTP "+status);
    if (check) await check(r);
  } finally {
    if (!r.bodyUsed) await r.body?.cancel();
  }
}
try {
  await probe("/live",200, async r=>{
    if (!r.headers.get("content-type")?.startsWith("application/x-ndjson"))
      throw Error("Expected market stream");
    const reader=r.body.pipeThrough(new TextDecoderStream()).getReader();
    try {
      let line="";
      while(!line.includes("\n")){
        const {done,value}=await reader.read();
        if(done || line.length>4000000) throw Error("Invalid stream");
        line+=value;
      }
      if(JSON.parse(line.split("\n")[0]).items?.length!==3) throw Error("Expected three indices");
    } finally {await reader.cancel();}
  });
  await probe("/live?day=2025-01-01",200,async r=>{
    const day=await r.json();
    if (day.day!=="2025-01-01" || day.items?.length!==3) throw Error("Unexpected recording response");
  });
  await probe("/admin/login",403);
} catch(e) {
  console.error("Local verification failed:",e.name,e.cause?.code || (e.name==="SyntaxError"?"Invalid JSON":e.message));
  process.exitCode=1;
}
