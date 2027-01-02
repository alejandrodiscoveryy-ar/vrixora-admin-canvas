import {useEffect,useRef,useState} from "react";
import type mapboxgl from "mapbox-gl";
import "mapbox-gl/dist/mapbox-gl.css";
import {approvedCompanyBasemapConfig,coarsenCompanyMapBounds,companyBasemapResourceAllowed,companyMapViewBoxPoint,validCompanyMapBounds,type CompanyApprovedMapConfig,type CompanyMapBounds,type CompanyMapProjector} from "./company-approved-basemap-model";
export type {CompanyMapBounds,CompanyMapProjector,CompanyApprovedMapConfig} from "./company-approved-basemap-model";

type Props={
 config:CompanyApprovedMapConfig|null|undefined;
 /** Caller must pass public/coarsened map bounds, not a private destination/GPS. */
 bounds:CompanyMapBounds;
 width:number;
 height:number;
 /** null = use local fallback; callback is a function value, not a React
  * state updater. Store with setProjector(() => value). */
 onProjection:(value:CompanyMapProjector|null)=>void;
 onUnavailable?:()=>void;
};
function hasGeography(map:mapboxgl.Map){
 try{return map.queryRenderedFeatures().some(feature=>typeof feature.source==="string"&&feature.source.length>0)}catch{return false}
}
/** Basemap only. The route, GPS, stop and contact overlay remains local SVG.
 * No private features, geolocation APIs, remote route API or geocoding here.
 * Mapbox map-load usage accounting still applies to the authorized public map.
 */
export function CompanyApprovedBasemap({config,bounds,width,height,onProjection,onUnavailable}:Props){
 const node=useRef<HTMLDivElement|null>(null),[visible,setVisible]=useState(false);
 const syncRef=useRef<(()=>void)|null>(null),callback=useRef(onProjection),unavailable=useRef(onUnavailable),frame=useRef({bounds,width,height});
 callback.current=onProjection;unavailable.current=onUnavailable;frame.current={bounds,width,height};
 const approved=approvedCompanyBasemapConfig(config);
 const token=approved?.accessToken,style=approved?.style;
 useEffect(()=>{
  callback.current(null);setVisible(false);
  const container=node.current;
  if(!token||!style||!container||!validCompanyMapBounds(frame.current.bounds)){unavailable.current?.();return}
  let map:mapboxgl.Map|null=null,disposed=false,ready=false,failed=false,geographic=false,timeout=0;
  let observer:ResizeObserver|null=null,sdk:typeof mapboxgl|null=null,lastFrame="";
  const publish=()=>{
   const current=map;if(disposed||failed||!current||!ready)return;
   const {width:w,height:h}=frame.current,cssWidth=container.clientWidth,cssHeight=container.clientHeight;
   if(![w,h,cssWidth,cssHeight].every(v=>Number.isFinite(v)&&v>0)){callback.current(null);return}
   callback.current(point=>{
    const pixel=current.project([point.lon,point.lat]);
    return companyMapViewBoxPoint(pixel.x,pixel.y,cssWidth,cssHeight,w,h);
   });
  };
  const fail=()=>{
   if(disposed||failed)return;failed=true;ready=false;window.clearTimeout(timeout);callback.current(null);setVisible(false);unavailable.current?.();
   const current=map;map=null;
   try{current?.remove()}catch{/* no provider URL or token in logs */}
  };
  const reveal=()=>{
   if(disposed||failed||!map||ready||!(geographic||hasGeography(map)))return;
   ready=true;window.clearTimeout(timeout);setVisible(true);publish();
  };
  const resizeAndFit=()=>{
   if(disposed||failed||!map)return;
   const requested=frame.current.bounds;
   if(!validCompanyMapBounds(requested)){fail();return}
   if(container.clientWidth<1||container.clientHeight<1){callback.current(null);return}
   const b=coarsenCompanyMapBounds(requested),next=JSON.stringify([b,container.clientWidth,container.clientHeight]);
   if(next===lastFrame){publish();return}lastFrame=next;
   try{map.resize();map.fitBounds([[b.minX,b.minY],[b.maxX,b.maxY]],{padding:0,duration:0,maxZoom:18,linear:true});publish()}catch{fail()}
  };
  const initialize=()=>{
   if(disposed||failed||map||!sdk||container.clientWidth<64||container.clientHeight<64)return;
   try{
    const b=coarsenCompanyMapBounds(frame.current.bounds);
    map=new sdk.Map({
     container,accessToken:token,style,projection:"mercator",bearing:0,pitch:0,
     bounds:[[b.minX,b.minY],[b.maxX,b.maxY]],fitBoundsOptions:{padding:0,maxZoom:18,duration:0},
     interactive:false,trackResize:false,renderWorldCopies:false,
     performanceMetricsCollection:false,collectResourceTiming:false,attributionControl:true,
     transformRequest:(url,resourceType)=>({url:companyBasemapResourceAllowed(url,resourceType)?url:"data:application/octet-stream,"}),
    });
    map.on("error",()=>{/* no provider URL/token logging; watchdog handles startup */});
    map.on("sourcedata",event=>{const source=event as {sourceId?:string;sourceDataType?:string;coord?:unknown};if(source.sourceDataType==="content"&&source.coord&&source.sourceId)geographic=true});
    map.on("render",reveal);map.on("idle",reveal);
    map.on("webglcontextlost",fail);
    resizeAndFit();
   }catch{fail()}
  };
  timeout=window.setTimeout(()=>{if(!ready){reveal();if(!ready)fail()}},15000);
  syncRef.current=()=>{if(map)resizeAndFit();else initialize()};
  if(typeof ResizeObserver==="undefined"){fail();return}
  observer=new ResizeObserver(()=>syncRef.current?.());observer.observe(container);
  void import("mapbox-gl").then(module=>{if(!disposed&&!failed){sdk=module.default;initialize()}}).catch(fail);
  return ()=>{
   disposed=true;syncRef.current=null;observer?.disconnect();window.clearTimeout(timeout);
   callback.current(null);setVisible(false);const current=map;map=null;
   try{current?.remove()}catch{/* provider details stay private */}
  };
 },[token,style]);
 useEffect(()=>{syncRef.current?.()},[bounds.minX,bounds.maxX,bounds.minY,bounds.maxY,width,height]);
 return <div ref={node} aria-hidden={!visible} className="absolute inset-0 h-full w-full" style={{position:"absolute",inset:0,width:"100%",height:"100%",visibility:visible?"visible":"hidden",pointerEvents:"none"}}/>;
}
