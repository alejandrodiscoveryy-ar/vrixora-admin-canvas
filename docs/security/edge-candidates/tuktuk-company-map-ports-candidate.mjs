// Source-only wiring sketch; no default fetch, SDK, credential, or environment access.
import {LIMITS} from './tuktuk-company-map-adapter-candidate.mjs';
const json = async (response,signal) => {
  if (!response.ok || !response.body) throw Error('PROVIDER_FAILED');
  const reader=response.body.getReader();let size=0;const decoder=new TextDecoder('utf-8',{fatal:true});let result='';
  const abort=()=>{void reader.cancel();};signal.addEventListener('abort',abort,{once:true});
  try {
    while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;
      if(size>2_000_000)throw Error('PROVIDER_RESPONSE_LIMIT');
      result+=decoder.decode(value,{stream:true});}
    result+=decoder.decode();if(signal.aborted)throw Error('PROVIDER_ABORT');return JSON.parse(result);
  }finally{signal.removeEventListener('abort',abort);void reader.cancel();}
};
// Only injection by a future audited server-only caller. Fixed host, no user-controlled URL or redirects.
// Existing Mapbox provider; permanent=true ONLY after existing license and no incremental-cost budget are verified.
export function createMapboxProvider(serverFetch) {
  return async (operation,args,credential,signal)=>{
    const params=new URLSearchParams();
    let path;
    if(operation==='geocode'){
      path='search/geocode/v6/forward';
      for(const [k,v] of Object.entries({q:args.address,language:'es',country:'CU',limit:'8',bbox:'-82.75,22.7,-81.95,23.35',permanent:'true'}))params.set(k,v);
      if(args.permanent!==true)throw Error('PERMANENT_STORAGE_GATE');
    }else if(operation==='directions'){
      if(args.profile!=='mapbox/driving'||args.points.length<2||args.points.length>LIMITS.stops+1)throw Error('ROUTE_LIMIT');
      const coord=args.points.map(p=>{
        if(!Number.isFinite(p.lat)||!Number.isFinite(p.lon))throw Error('POINT_INVALID');return p.lon+','+p.lat;
      }).join(';');
      path='directions/v5/mapbox/driving/'+coord;
      params.set('geometries','geojson');params.set('overview','full');params.set('alternatives','false');
    }else throw Error('PROVIDER_OPERATION_FORBIDDEN');
    params.set('access_token',credential);
    // No logging URL (contains token + addresses); no redirects or cache.
    return json(await serverFetch(new URL('https://api.mapbox.com/'+path+'?'+params),{method:'GET',redirect:'error',cache:'no-store',signal}),signal);
  };
}
// Current service client and JWT-context client are injected; no new SDK or secret handling here.
// projectSettings, reserveQuota, capacityReference remain mandatory audited ports, not permissive stubs.
export function createExistingClientPorts({enabled=false,authClient,clientForJwt,serviceClient,serverFetch,projectSettings,reserveQuota,capacityReference}){
  const data=async query=>{const result=await query;if(result?.error||result?.data==null)throw Error('RPC_DENIED');return result.data;};
  return {
    enabled,
    verifyUser:async jwt=>{
      const result=await authClient.auth.getUser(jwt);
      if(result.error||!result.data?.user)throw Error('AUTH_DENIED');
      const u=result.data.user;return {id:u.id,emailVerified:!!u.email_confirmed_at,anonymous:u.is_anonymous===false?false:true};
    },
    userRpc:async(jwt,name,args,signal)=>data(clientForJwt(jwt).rpc(name,args).abortSignal(signal)),
    serviceRpc:async(name,args,signal)=>data(serviceClient.rpc(name,args).abortSignal(signal)),
    managedCredential:async(args,signal)=>data(serviceClient.rpc('get_marketplace_map_provider_secret_service',args).abortSignal(signal)),
    projectSettings,reserveQuota,capacityReference,
    provider:createMapboxProvider(serverFetch)
  };
}
// Existing marketplace_customer_gateway_rate_limit operation accepts read/request; derive scoped
// identity with EXISTING MARKETPLACE_RATE_LIMIT_SECRET using server HMAC in future implementation.
// The reservation must enforce actor, company and global project quotas before each upstream request.
// No process-local budget: distributed worker limits and a no-extra-cost entitlement must be demonstrated.
