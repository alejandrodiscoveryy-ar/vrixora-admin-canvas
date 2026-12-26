import React from "react";
const job=(jobId:string,name:string,driver:string,vehicle:string,lat:number)=>({jobId,status:"en_route",serviceCode:"passenger",originText:name+" origen",destinationText:name+" destino",originLat:lat,originLon:-82.4,destinationLat:lat+.01,destinationLon:-82.42,customerId:null,customerDisplayName:name,driverUserId:driver,vehicleId:vehicle,driverDisplayName:driver,vehicleName:vehicle,vehicleCategoryCode:"tricycle",createdAt:new Date().toISOString(),updatedAt:new Date().toISOString(),estimatedDistanceKm:2,routeDurationSeconds:120});
const driver=(driverUserId:string,vehicleId:string,activeJobId:string,locationFresh:boolean)=>({driverUserId,driverDisplayName:driverUserId,vehicleId,activeJobId,vehicleCategoryCode:"tricycle",acceptingJobs:true,isAvailable:false,locationFresh,latitude:23.1,longitude:-82.4,lastLatitude:23.1,lastLongitude:-82.4,lastLocationSource:"gps",capturedAt:new Date().toISOString(),freshnessSeconds:120});
export async function getMarketplaceOperationalMap(){return {serverTime:new Date().toISOString(),freshnessSeconds:120,summary:{workingDrivers:3,inactiveDrivers:0,driversWithFreshLocation:2,activeJobs:2},jobs:[job("a","Alfa","Driver A","vehicle-a",23.1),job("b","Beta","Driver B","vehicle-b",23.2)],drivers:[driver("Driver A","vehicle-a","a",true),driver("Driver B","vehicle-b","b",false),driver("Driver C","vehicle-c","other",true)]};}
export async function getMarketplaceOperationalMapConfig(){return {accessToken:"fixture",mapStyle:"fixture"};}
export async function getMarketplaceOperationalRoutes(){return ["a","b"].flatMap(jobId=>["pickup","trip"].map(segment=>({jobId,segment,polyline:"_p~iF~ps|U_ulLnnqC_mqNvxq`@",distanceKm:2,durationSeconds:120})));}
export async function getMarketplaceOperationalStaticMap(){return null;}
export async function getMarketplaceOperationalDriverAvatars(){return {};}
export async function getMarketplaceJobNotificationRecipients(){return [];}
export function useDriverVerifications(){return {data:{}};}
export const supabaseServices={marketplace:{getCustomer360:async()=>({customer:null})}};
let fixtureActor = "admin-fixture";
const actorListeners = new Set<()=>void>();
(window as any).switchFixtureActor = (actor:string) => { fixtureActor=actor; for(const listener of actorListeners)listener(); };
(window as any).fixtureSupportReads = 0;
export function useSupabaseAuth(){ const id=React.useSyncExternalStore(listener=>{actorListeners.add(listener);return()=>actorListeners.delete(listener);},()=>fixtureActor);return {user:{id},loading:false}; }
export function getSupabaseClient(){return {auth:{getSession:async()=>({data:{session:{user:{id:fixtureActor}}},error:null})},rpc:async(name:string)=>{
 if(name==="admin_list_marketplace_operational_open_scheduled_offers" && fixtureActor==="support-fixture") { (window as any).fixtureSupportReads++; return {error:{message:"denied"}}; }
 if(name==="admin_marketplace_open_scheduled_ready") return {data:fixtureActor==="admin-fixture"};
 if(name==="admin_list_marketplace_operational_open_scheduled_offers") return {data:(window as any).__offerClaimed?[]:[{id:"offer-fixture",pickup_at:new Date(Date.now()+3600000).toISOString(),pickup_local:"2026-12-26 19:00",claim_deadline:new Date(Date.now()+1800000).toISOString(),deadline_local:"2026-12-26 18:30",price_cup:3000,passenger_count:4,vehicle_code:"tricycle",origin_area:"Centro Habana",destination_area:"Cerro",origin:{lat:23.1,lon:-82.4},destination:{lat:23.12,lon:-82.42},waypoints:[{lat:23.11,lon:-82.41}],distance_km:3.8,duration_minutes:15}]};
 return {data:null};}};}
export function MarketplaceDispatchReference(){return null;}
export default function External(){return null;}