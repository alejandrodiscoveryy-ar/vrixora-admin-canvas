import React,{useState} from "react";
import {createRoot} from "react-dom/client";
import {CompanyTrackingMap} from "../src/features/empresas-candidate/CompanyTrackingMap";
import type {TrackingRoute,TrackingSnapshot} from "../src/features/empresas-candidate/company-tracking-model";
const p={lat:23.1,lon:-82.4};
const id=(n:number)=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const routes:TrackingRoute[]=[1,2].map(n=>({id:id(n),company_id:id(10),company_name:"Empresa fixture",mode:n===1?"contracted":"own",driver_name:"Conductor "+n,route_ordinal:n,state:"in_service",geometry:n===1?[p,{lat:23.11,lon:-82.39}]:[],vehicle_name:n===2?"Vehículo propio fixture":null,pickup:p,stops:[{...p,ordinal:1,status:"delivered"},{lat:23.11,lon:-82.39,ordinal:2,status:"pending"}],distance_m:1200,duration_s:300,gps:null}));
const calls:{lists:number;positions:string[]}={lists:0,positions:[]};
(globalThis as unknown as {trackingFixture:typeof calls}).trackingFixture=calls;
const load=async():Promise<TrackingSnapshot>=>{calls.lists++;return {routes,own_fleet_enabled:true,truncated:false}};
const position=async(route:TrackingRoute)=>{calls.positions.push(route.id);return {...p,accuracy_m:20,captured_at:new Date().toISOString()}};
const history=async():Promise<TrackingSnapshot>=>{calls.lists++;return {own_fleet_enabled:false,truncated:false,owner_reference_available:true,routes:[{id:id(3),company_id:id(10),company_name:"Empresa fixture",mode:"contracted",driver_name:"Conductor histórico",route_ordinal:1,state:"completed",geometry:[],pickup:null,stops:[],distance_m:null,duration_s:null,gps:null,manual:true,service_date:"2026-12-30",assigned:15,delivered:11,not_performed:4},{id:id(4),company_id:id(10),company_name:"Empresa fixture",mode:"contracted",driver_name:"Otro conductor histórico",route_ordinal:1,state:"completed",geometry:[],pickup:null,stops:[],distance_m:null,duration_s:null,gps:null,manual:true,service_date:"2026-12-30",assigned:8,delivered:8,not_performed:0}]}};
const directStop=async(route:TrackingRoute,ordinal:number)=>({ordinal,recipient:"Destinatario ejecución fixture",address:"Dirección registrada fixture",phone:null,state:route.stops.find(s=>s.ordinal===ordinal)?.status});
const ownerStop=async(ordinal:number)=>({ordinal,recipient:"Destinatario fixture "+ordinal,address:"Dirección sintética fixture "+ordinal,phone:"+5350000000"});
const empty=async():Promise<TrackingSnapshot>=>{calls.lists++;return {own_fleet_enabled:false,truncated:false,routes:[]}};
function App(){const [open,setOpen]=useState(true),[past,setPast]=useState(false),[noRoutes,setNoRoutes]=useState(false);return <><button onClick={()=>setOpen(false)}>Salir de seguimiento</button><button onClick={()=>{setOpen(true);setPast(true);setNoRoutes(false)}}>Abrir historial</button><button onClick={()=>{setOpen(true);setPast(false);setNoRoutes(true)}}>Abrir hoy vacío</button>{open&&(noRoutes?<CompanyTrackingMap key="empty" load={empty}/>:past?<CompanyTrackingMap key="history" load={history} historyDay="2026-12-30" initialSelected={id(3)} loadOwnerStop={ownerStop}/>:<CompanyTrackingMap load={load} loadPosition={position} loadStop={directStop}/>)}</>}
createRoot(document.getElementById("root")!).render(<App/>);
