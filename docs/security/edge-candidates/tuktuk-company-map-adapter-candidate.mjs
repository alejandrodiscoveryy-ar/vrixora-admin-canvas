// SOURCE CANDIDATE ONLY. Never imported by a deployed Edge Function.
// Dependencies are trusted server-side ports. No default clients, network, secrets or deployment.
export const LIMITS = Object.freeze({ bodyBytes: 1024, parcels: 20, routes: 8, stops: 21,
  geometry: 5000, upstreamCalls: 29, totalMs: 45000, callMs: 10000 });
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const id = x => typeof x === 'string' && UUID.test(x);
const obj = x => !!x && typeof x === 'object' && !Array.isArray(x);
const exact = (x, keys) => obj(x) && Object.keys(x).length === keys.length && keys.every(k => Object.hasOwn(x,k));
const finite = x => typeof x === 'number' && Number.isFinite(x);
const within = (x,min,max) => finite(x) && x >= min && x <= max;
const point = p => obj(p) && within(p.lat,22.7,23.35) && within(p.lon,-82.75,-81.95);
const geoPoint = p => obj(p) && within(p.lat,18,24.5) && within(p.lon,-85.5,-73);
const near = (a,b) => Math.abs(a.lat-b.lat)<=.003 && Math.abs(a.lon-b.lon)<=.003;
const same = (a,b) => a.lat===b.lat && a.lon===b.lon;
const clean = x => typeof x === 'string' && x.trim().length > 0;
const address = x => clean(x) && x.length <= 160;
const normalize = x => x.normalize('NFD').replace(/\p{Diacritic}/gu,'').toLowerCase().replace(/[^\p{Letter}\p{Number}]+/gu,' ').trim();
const types = new Set(['moto','motorcycle','triciclo','tricycle','furgoneta','van','camion','truck']);
class CandidateError extends Error {constructor(code,status){super(code);this.safeCode=code;this.status=status;}}
const fail = (code,status=422) => {throw new CandidateError(code,status);};
const check = (condition,code='INVALID_PROVIDER_RESULT',status=422) => {if(!condition)fail(code,status);};
const response = (status,data) => new Response(JSON.stringify(data),{status,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}});
const scopeKeys=['company_id','order_id','plan_id'];
const scopeArgs=s=>({p_actor:s.actor,p_company:s.company_id,p_order:s.order_id,p_plan:s.plan_id});
const expectedScope = (a,s) => scopeKeys.every(k=>a[k]===s[k]);
const trustedGeocode = (raw,query) => {
  // An exact street-address match only; no guessing from a map pin, locality, or fuzzy result.
  check(obj(raw)&&Array.isArray(raw.features)&&raw.features.length<=8,'GEOCODE_UNAVAILABLE');
  const candidates=raw.features.filter(f=>f?.properties?.feature_type==='address' &&
    f.properties.match_code?.confidence==='exact' &&
    typeof f.properties.full_address==='string' &&
    f.properties.full_address.length<=240 &&
    Array.isArray(f.geometry?.coordinates)&&f.geometry.coordinates.length===2 &&
    point({lon:f.geometry.coordinates[0],lat:f.geometry.coordinates[1]}) &&
    normalize(f.properties.full_address)===normalize(query));
  check(candidates.length===1,'GEOCODE_AMBIGUOUS_OR_UNRESOLVED');
  const [f]=candidates;
  return {lat:f.geometry.coordinates[1],lon:f.geometry.coordinates[0],label:f.properties.full_address,source:'mapbox'};
};
const rawRoute = (raw,stops,pickup) => {
  check(obj(raw)&&raw.code==='Ok'&&Array.isArray(raw.routes)&&raw.routes.length===1,'ROUTE_UNAVAILABLE');
  const route=raw.routes[0];
  check(route?.geometry?.type==='LineString'&&Array.isArray(route.geometry.coordinates)&&
    route.geometry.coordinates.length>=2&&route.geometry.coordinates.length<=LIMITS.geometry&&
    Array.isArray(route.legs)&&route.legs.length===stops.length,'ROUTE_SHAPE_INVALID');
  const geometry=route.geometry.coordinates.map(c=>{
    check(Array.isArray(c)&&c.length===2);const p={lat:c[1],lon:c[0]};check(geoPoint(p));return p;
  });
  check(Array.isArray(raw.waypoints)&&raw.waypoints.length===stops.length+1,'ROUTE_SNAP_INVALID');
  const points=[pickup,...stops];
  raw.waypoints.forEach((w,i)=>{
    check(Array.isArray(w?.location)&&w.location.length===2&&within(w.distance,0,300),'ROUTE_SNAP_INVALID');
    const p={lat:w.location[1],lon:w.location[0]};check(geoPoint(p)&&near(p,points[i]),'ROUTE_SNAP_INVALID');
  });
  check(near(geometry[0],pickup)&&near(geometry.at(-1),stops.at(-1))&&stops.every(p=>geometry.some(g=>near(p,g))),'ROUTE_GEOMETRY_MISMATCH');
  const legs=route.legs.map((leg,i)=>{
    check(within(leg?.distance,0,500000)&&within(leg?.duration,0,86400));
    const distance_m=Math.ceil(leg.distance),duration_seconds=Math.ceil(leg.duration);
    check((distance_m>0&&duration_seconds>0)||same(points[i],points[i+1]),'ROUTE_ZERO_LEG');
    return {parcel_id:stops[i].parcel_id,distance_m,duration_seconds};
  });
  check(legs.reduce((a,l)=>a+l.distance_m,0)<=500000&&legs.reduce((a,l)=>a+l.duration_seconds,0)<=86400,'ROUTE_LIMIT');
  return {legs,geometry};
};
async function readBody(request,signal) {
  const reader=request.body?.getReader();check(reader,'INVALID_BODY',400);
  const abort=()=>{void reader.cancel();};signal.addEventListener('abort',abort,{once:true});
  let bytes=0;const decoder=new TextDecoder('utf-8',{fatal:true});let str='';
  try {
    while(true){const {done,value}=await reader.read();if(done)break;bytes+=value.byteLength;
      check(bytes<=LIMITS.bodyBytes,'BODY_TOO_LARGE',413);str+=decoder.decode(value,{stream:true});}
    str+=decoder.decode();return JSON.parse(str);
  } catch(e){void reader.cancel();if(e instanceof CandidateError)throw e;fail('INVALID_BODY',400);}finally{signal.removeEventListener('abort',abort);}
}
// In production these ports must be implemented using the existing server client + user JWT client.
// quota is a durable atomic reservation port backed by existing gateway quota; never process-local.
// Every upstream attempt reserves scoped budget before making the call; errors are not refunded.
export function makeCompanyMapHandler(ports) {
  return async function handler(request) {
    const started=Date.now();
    let calls=0;
    const timed=async fn=>{
      const remaining=LIMITS.totalMs-(Date.now()-started);
      check(remaining>0,'REQUEST_TIMEOUT',504);
      const controller=new AbortController();
      const ms=Math.min(remaining,LIMITS.callMs);
      let timer;
      try{return await Promise.race([
        Promise.resolve().then(()=>fn(controller.signal)),
        new Promise((_,reject)=>timer=setTimeout(()=>{controller.abort();reject(new CandidateError('REQUEST_TIMEOUT',504));},ms))
      ]);}finally{clearTimeout(timer);controller.abort();}
    };
    try {
      check(request.method==='POST','METHOD_NOT_ALLOWED',405);
      check((request.headers.get('content-type')||'').split(';')[0].trim().toLowerCase()==='application/json','INVALID_CONTENT_TYPE',415);
      const authorization=request.headers.get('authorization')||'';
      check(/^Bearer [A-Za-z0-9_.-]{20,8192}$/.test(authorization),'AUTHENTICATION_REQUIRED',401);
      const body=await timed(signal=>readBody(request,signal));
      check(exact(body,['operation',...scopeKeys])&&body.operation==='verify_route_plan'&&scopeKeys.every(k=>id(body[k])),'INVALID_REQUEST',400);
      check(ports.enabled===true,'MAP_ADAPTER_DISABLED',503);
      const user=await timed(signal=>ports.verifyUser(authorization.slice(7),signal));
      check(id(user?.id)&&user.emailVerified===true&&user.anonymous===false,'AUTHENTICATION_REQUIRED',401);
      const scope={actor:user.id,...Object.fromEntries(scopeKeys.map(k=>[k,body[k]]))};
      // Membership check and immutable order actor authorization happen within user-context SQL BEFORE any provider lookup.
      const input=await timed(signal=>ports.userRpc(authorization.slice(7),'tuktuk_company_route_input',{
        p_company:scope.company_id,p_order:scope.order_id,p_plan:scope.plan_id},signal));
      check(input&&expectedScope(input,scope)&&id(input.project_id),'PLAN_FORBIDDEN',403);
      check(address(input.pickup_address)&&Date.parse(input.depart_at)>Date.now()&&Array.isArray(input.parcels)&&
        input.parcels.length>0&&input.parcels.length<=LIMITS.parcels,'PLAN_LIMIT_OR_INVALID');
      const parcelIds=new Set();
      for(const p of input.parcels){
        check(id(p.parcel_id)&&!parcelIds.has(p.parcel_id)&&address(p.address)&&
          ['weight_g','length_mm','width_mm','height_mm'].every(k=>Number.isSafeInteger(p[k])&&p[k]>0)&&
          Date.parse(p.window_start)<Date.parse(p.window_end),'PLAN_PARCEL_INVALID');parcelIds.add(p.parcel_id);
      }
      scope.project_id=input.project_id;
      const settings=await timed(signal=>ports.projectSettings(scope.project_id,signal));
      // Permanent-storage entitlement and budget are activation gates; never buy a new feature or default to paid usage.
      check(settings?.projectId===scope.project_id&&settings.projectSlug==='tuktuk-control'&&
        settings.provider==='mapbox'&&settings.geocodeEnabled===true&&settings.routeEnabled===true&&
        settings.persistedGeocodeAuthorized===true&&settings.existingBudgetAuthorized===true,'MAP_PROVIDER_NOT_READY',503);
      const allowed=await timed(signal=>ports.reserveQuota({scope:{...scope},category:'request',operation:'plan',units:1},signal));
      check(allowed===true,'MAP_QUOTA_DENIED',429);
      const credential=await timed(signal=>ports.managedCredential({target_project_id:scope.project_id,target_provider_code:'mapbox',target_secret_kind:'server'},signal));
      check(clean(credential),'MAP_PROVIDER_NOT_READY',503);
      const upstream=async(operation,args)=>{
        check(++calls<=LIMITS.upstreamCalls,'MAP_CALL_LIMIT',429);
        const category=operation==='geocode'?'read':'request';
        check(await timed(signal=>ports.reserveQuota({scope:{...scope},category,operation,units:1},signal))===true,'MAP_QUOTA_DENIED',429);
        return timed(signal=>ports.provider(operation,args,credential,signal));
      };
      const geocode=async address=>trustedGeocode(await upstream('geocode',{address,language:'es',country:'CU',bbox:'-82.75,22.7,-81.95,23.35',limit:8,permanent:true}),address);
      // Deduplicate normalized identical stored addresses; no external retries or parallel fan-out.
      const cache=new Map();
      const lookup=async a=>{const k=normalize(a);if(!cache.has(k))cache.set(k,await geocode(a));return cache.get(k);};
      const pickup=await lookup(input.pickup_address),parcels=[];
      for(const p of input.parcels) parcels.push({parcel_id:p.parcel_id,...await lookup(p.address)});
      const service=(name,args)=>timed(signal=>ports.serviceRpc(name,{...scopeArgs(scope),...args},signal));
      const batch=await service('service_tuktuk_company_record_geocodes',{p_pickup:pickup,p_parcels:parcels});
      check(id(batch),'GEOCODE_BATCH_INVALID');
      const bundle=await service('service_tuktuk_company_route_bundle',{p_batch:batch});
      check(bundle?.batch_id===batch&&Date.parse(bundle.expires_at)>Date.now()&&point(bundle.pickup)&&same(bundle.pickup,pickup)&&
        Array.isArray(bundle.routes)&&bundle.routes.length>0&&bundle.routes.length<=LIMITS.routes,'ROUTE_BUNDLE_INVALID');
      const stopsSeen=new Set(),routesSeen=new Set(),known=new Map(parcels.map(p=>[p.parcel_id,p]));
      // Validate full bundle before any directions calls, including exact parcel coverage and coordinate bindings.
      for(const r of bundle.routes){
        check(id(r.route_id)&&!routesSeen.has(r.route_id)&&types.has(r.vehicle_type)&&Array.isArray(r.stops)&&r.stops.length>0&&r.stops.length<=LIMITS.stops,'ROUTE_BUNDLE_INVALID');
        routesSeen.add(r.route_id);
        for(const p of r.stops){check(id(p.parcel_id)&&known.has(p.parcel_id)&&!stopsSeen.has(p.parcel_id)&&point(p)&&same(p,known.get(p.parcel_id)),'ROUTE_BUNDLE_INVALID');stopsSeen.add(p.parcel_id);}
      }
      check(stopsSeen.size===parcelIds.size,'ROUTE_BUNDLE_INVALID');
      const results=[];
      for(const r of bundle.routes){
        check(Date.parse(bundle.expires_at)>Date.now(),'GEOCODE_BATCH_EXPIRED');
        const vehicle=await timed(signal=>ports.capacityReference({scope:{...scope},routeId:r.route_id,vehicleType:r.vehicle_type},signal));
        check(clean(vehicle)&&vehicle.length<=160,'CAPACITY_REFERENCE_UNAVAILABLE');
        const raw=await upstream('directions',{profile:'mapbox/driving',points:[bundle.pickup,...r.stops].map(p=>({lat:p.lat,lon:p.lon})),geometries:'geojson',overview:'full',alternatives:false});
        results.push({route_id:r.route_id,capacity_reference_vehicle_id:vehicle,...rawRoute(raw,r.stops,bundle.pickup)});
      }
      const proof=await service('service_tuktuk_company_record_route_proof',{p_batch:batch,p_results:results});
      check(id(proof),'PROOF_INVALID');
      return response(200,{proof_id:proof}); // No address, secret, route metrics, vehicle id or provider response leak.
    }catch(e){
      // No provider errors, raw SQL errors, user tokens or addresses in response/logs.
      return response(e instanceof CandidateError?e.status:503,{error:e instanceof CandidateError?e.safeCode:'MAP_ADAPTER_UNAVAILABLE'});
    }
  };
}
