// Fixed immutable public assets only; explicit byte bounds and no credentials/redirects.
export async function fetchAsset(url:string,maximum:number):Promise<Response>{
 if(!/^https:\/\/admin\.vrixora\.com\/assets\/empresas\/havana-(open-v1\.json\.gz|road-v1\.part[012]\.bin)$/.test(url))throw Error("ASSET_URL");
 const response=await fetch(url,{credentials:"omit",redirect:"error",signal:AbortSignal.timeout(15000)});
 if(!response.ok||!response.body)throw Error("ASSET_FETCH");
 const reader=response.body.getReader(),chunks:Uint8Array[]=[];let n=0;
 try{for(;;){const x=await reader.read();if(x.done)break;n+=x.value.length;if(n>maximum){await reader.cancel();throw Error("ASSET_SIZE")}chunks.push(x.value)}}finally{reader.releaseLock()}
 const bytes=new Uint8Array(n);let at=0;for(const c of chunks){bytes.set(c,at);at+=c.length}
 return new Response(bytes,{status:200});
}
