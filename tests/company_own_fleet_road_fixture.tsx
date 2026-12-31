import React,{useState} from "react";
import {createRoot} from "react-dom/client";
import {CompanyFleetPlanningExample} from "../src/features/admin/CompanyFleetPlanningExample";
import {OwnFleetRoutePreview} from "../src/features/empresas-candidate/OwnFleetRoutePreview";
import {fleetAddresses,fleetPickup} from "../src/features/admin/company-fleet-example";
import type {FleetParcel,FleetVehicle,FleetRoute} from "../src/features/empresas-candidate/own-fleet-api";
const large=new URLSearchParams(location.search).has("large");
const addresses=large?Array.from({length:40},(_,i)=>fleetAddresses[i%fleetAddresses.length]):fleetAddresses.slice(0,4);
const parcels:FleetParcel[]=addresses.map((address,i)=>({parcel_key:"P"+(i+1),recipient_name:"Ficticia "+(i+1),address,reference:"",phone:"50000000",alternate_phone:null,weight_g:i===3?null:1000,length_mm:100,width_mm:100,height_mm:100,window_from:i===0?"09:00:00":null,window_until:i===0?"12:00:00":null}));
const vehicles:FleetVehicle[]=[1,2].map(i=>({id:"00000000-0000-0000-0000-00000000050"+i,vehicle_code:"Vehículo ficticio "+i,category:"triciclo",max_weight_g:large?20000:3000,cargo_length_mm:1500,cargo_width_mm:1000,cargo_height_mm:1000}));
function Fixture(){const [routes,setRoutes]=useState<FleetRoute[]>([]),[pickup,setPickup]=useState(fleetPickup);return <main><label>Origen de prueba<input value={pickup} onChange={e=>setPickup(e.target.value)}/></label><OwnFleetRoutePreview parcels={parcels} vehicles={vehicles} pickup={pickup} depart="2026-12-30T08:30" onApply={setRoutes}/><output aria-label="Borrador copiado">{JSON.stringify(routes)}</output></main>}
createRoot(document.getElementById("root")!).render(new URLSearchParams(location.search).has("owner")?<CompanyFleetPlanningExample/>:<Fixture/>)
