import {parseCompanyApprovedMapConfig} from "../src/features/empresas-candidate/company-approved-map-config-model";
import {describe,it,expect} from "bun:test";
import {parseTrackingSnapshot,gpsCurrentlyVisible,havanaTrackingDay,parseTrackingPosition,activeFocusedRoute,TRACKING_LIST_MS,TRACKING_FOCUSED_MS} from "../src/features/empresas-candidate/company-tracking-model";
const company="00000000-0000-4000-8000-000000000101";
const other="00000000-0000-4000-8000-000000000102";
const now=Date.parse("2026-12-31T15:00:00Z");
const p={lat:23.1,lon:-82.4};
const route=(n:number,mode:"own"|"contracted",companyId=company)=>({
 id:`00000000-0000-4000-8000-00000000000${n}`,company_id:companyId,company_name:"Fixture",mode,driver_name:"Conductor "+n,route_ordinal:n,state:"in_service",geometry:[p,{lat:23.11,lon:-82.39}],pickup:p,
 stops:[{...p,ordinal:1,status:"delivered"},{lat:23.11,lon:-82.39,ordinal:2,status:"pending"}],distance_m:1200,duration_s:300,gps:{...p,accuracy_m:20,captured_at:"2026-12-31T14:59:45Z"}
});
describe("company tracking projection",()=>{
 it("keeps mixed simultaneous routes and independent statuses",()=>{
  const data=parseTrackingSnapshot({own_fleet_enabled:true,truncated:false,routes:[route(1,"contracted"),{...route(2,"own"),geometry:[],vehicle_name:"Vehículo propio fixture"}]},company,now);
  expect(data.routes[1].geometry).toEqual([]);expect(data.routes[1].vehicle_name).toBe("Vehículo propio fixture");
  expect(data.routes.map(r=>r.mode)).toEqual(["contracted","own"]);expect(data.routes[1].gps).not.toBeNull();expect(data.routes[0].stops.map(s=>s.status)).toEqual(["delivered","pending"]);
 });
 it("rejects cross-tenant, duplicate and unauthorized own fleet rows",()=>{
  expect(()=>parseTrackingSnapshot({own_fleet_enabled:true,truncated:false,routes:[route(1,"contracted",other)]},company,now)).toThrow("TRACKING_SCOPE");
  expect(()=>parseTrackingSnapshot({own_fleet_enabled:false,truncated:false,routes:[route(1,"own")]},company,now)).toThrow("TRACKING_INVALID");
  expect(()=>parseTrackingSnapshot({own_fleet_enabled:true,truncated:false,routes:[route(1,"own"),route(1,"contracted")]},company,now)).toThrow("TRACKING_SCOPE");
 });
 it("admits multiple authorized company rows for Admin only",()=>{
  expect(parseTrackingSnapshot({own_fleet_enabled:true,truncated:false,routes:[route(1,"own"),route(2,"contracted",other)]},null,now).routes.length).toBe(2);
 });
 it("rejects GPS on closed routes; drops stale or future position",()=>{
  const r=route(1,"contracted");
  expect(()=>parseTrackingSnapshot({own_fleet_enabled:false,truncated:false,routes:[{...r,state:"completed"}]},company,now)).toThrow("TRACKING_GPS");
  const stale={...r,gps:{...r.gps,captured_at:"2026-12-31T14:58:00Z"}};
  expect(parseTrackingSnapshot({own_fleet_enabled:false,truncated:false,routes:[stale]},company,now).routes[0].gps).toBeNull();
  expect(gpsCurrentlyVisible({...r.gps,captured_at:"2026-12-31T15:00:01Z"},now)).toBe(false);
 });
 it("validates a single focused position and never exposes closed routes",()=>{
  const r=route(1,"contracted");
  const raw={execution_id:r.id,company_id:company,gps:r.gps};
  expect(parseTrackingPosition(raw,company,r.id,now)).not.toBeNull();
  expect(parseTrackingPosition(null,company,r.id,now)).toBeNull();
  expect(()=>parseTrackingPosition({...raw,company_id:other},company,r.id,now)).toThrow("TRACKING_SCOPE");
  expect(()=>parseTrackingPosition({...raw,execution_id:route(2,"own").id},company,r.id,now)).toThrow("TRACKING_SCOPE");
  expect(parseTrackingPosition({...raw,gps:{...r.gps,captured_at:"2026-12-31T14:58:00Z"}},company,r.id,now)).toBeNull();
  const snapshot=parseTrackingSnapshot({own_fleet_enabled:false,truncated:false,routes:[{...r,state:"completed",gps:null}]},company,now);
  expect(activeFocusedRoute(snapshot,r.id)).toBeNull();
  expect(TRACKING_LIST_MS).toBe(30000);expect(TRACKING_FOCUSED_MS).toBe(8000);
 });
 it("accepts today's manual journal only as private position, never fake deliveries",()=>{
  const manual={...route(3,"contracted"),manual:true,vehicle_name:"Vehículo fixture",service_date:"2026-12-31",geometry:[],stops:[],pickup:null,distance_m:null,duration_s:null};
  const x=parseTrackingSnapshot({own_fleet_enabled:false,truncated:false,routes:[manual]},company,now).routes[0];
  expect(x.manual).toBe(true);expect(x.gps).not.toBeNull();expect(x.stops).toEqual([]);expect(x.distance_m).toBeNull();
  expect(()=>parseTrackingSnapshot({own_fleet_enabled:false,truncated:false,routes:[{...manual,service_date:"2026-12-30"}]},company,now)).toThrow("TRACKING_MANUAL");
  expect(()=>parseTrackingSnapshot({own_fleet_enabled:false,truncated:false,routes:[{...manual,geometry:[p]}]},company,now)).toThrow("TRACKING_MANUAL");
 });
 it("does not invent a map or delivery for a projection-only journal",()=>{
  const x=parseTrackingSnapshot({own_fleet_enabled:false,truncated:false,routes:[]},company,now);expect(x.routes).toEqual([]);
  expect(()=>parseTrackingSnapshot({own_fleet_enabled:false,truncated:false,routes:[{...route(1,"contracted"),geometry:[],stops:[]}]},company,now)).toThrow("TRACKING_ROUTE");
  expect(havanaTrackingDay(new Date("2026-12-31T04:59:00Z"))).toBe("2026-12-30");
 });
 it("validates historical manual results and refuses any GPS in history",()=>{
  const manual={...route(3,"contracted"),manual:true,vehicle_name:null,service_date:"2026-12-30",geometry:[],stops:[],pickup:null,distance_m:null,duration_s:null,gps:null,state:"completed",assigned:15,delivered:11,not_performed:4};
  const hist={own_fleet_enabled:false,truncated:false,owner_reference_available:true,routes:[manual]};
  const x=parseTrackingSnapshot(hist,company,now,"2026-12-30");
  expect(x.routes[0].delivered).toBe(11);expect(x.owner_reference_available).toBe(true);
  expect(()=>parseTrackingSnapshot({...hist,routes:[{...manual,gps:route(3,"contracted").gps}]},company,now,"2026-12-30")).toThrow("TRACKING_HISTORY_GPS");
  expect(()=>parseTrackingSnapshot({...hist,routes:[{...manual,delivered:12}]},company,now,"2026-12-30")).toThrow("TRACKING_MANUAL_COUNTS");
  expect(()=>parseTrackingSnapshot(hist,other,now,"2026-12-30")).toThrow("TRACKING_SCOPE");
 });
});


describe("Empresa approved public visual config",()=>{
 const style="mapbox://styles/alejandrodiscoveryy/cmuxhqa9v00ez01rwegq7703v";
 const row={capability:"map_visual",enabled:true,provider_code:"mapbox",public_token:"pk.test_fixture",config:{style}};
 it("accepts only unchanged approved style and anonymous pk",()=>{
  expect(parseCompanyApprovedMapConfig({capabilities:[row,{capability:"routing",secret:"ignored"}]})).toEqual({accessToken:"pk.test_fixture",mapStyle:style});
  for(const bad of [{...row,enabled:false},{...row,public_token:"sk.test"},{...row,config:{style:"mapbox/dark-v11"}},{...row,provider_code:"other"}])expect(()=>parseCompanyApprovedMapConfig({capabilities:[bad]})).toThrow("MAP_VISUAL_UNAVAILABLE");
  expect(()=>parseCompanyApprovedMapConfig({capabilities:[row,row]})).toThrow("MAP_VISUAL_UNAVAILABLE");
 });
});
