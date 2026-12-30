import {CompanySpreadsheetImport} from "@/features/empresas-candidate/CompanySpreadsheetImport";
import type {Delivery} from "@/features/empresas-candidate/portal-model";
import {useState} from "react";
import {MapPinned, ChevronDown, RotateCcw} from "lucide-react";
import {Button} from "@/components/ui/button";
import {CompanyRouteDraftPanel} from "./CompanyRouteDraftPanel";
import {fleetPickup,fleetParcels} from "./company-fleet-example";
import {OwnFleetRoutePreview} from "@/features/empresas-candidate/OwnFleetRoutePreview";
import type {FleetParcel,FleetVehicle,FleetRoute} from "@/features/empresas-candidate/own-fleet-api";

/** Same production planner, with an example-mode type that has no service or database adapter. */
export function CompanyFleetPlanningExample(){
 const [open,setOpen]=useState(false),[revision,setRevision]=useState(0);
 return <section aria-label="Ejemplo de distribución inteligente" className="mb-3 min-w-0 rounded-xl border bg-card">
   <button type="button" aria-expanded={open} aria-controls="company-fleet-example" className="flex w-full items-center gap-2 rounded-xl p-3 text-left" onClick={()=>setOpen(x=>!x)}>
    <MapPinned className="size-5 shrink-0 text-primary"/>
    <span className="min-w-0 flex-1"><strong className="block text-sm">Distribución inteligente</strong><span className="block text-xs text-muted-foreground">Ejemplo de flota propia · 15 entregas ficticias</span></span>
    <ChevronDown className={"size-4 shrink-0 transition-transform "+(open?"rotate-180":"")}/>
   </button>
   {open&&<div id="company-fleet-example" className="space-y-2 border-t p-3">
    <p className="text-sm">Compara la organización con uno o varios vehículos. Esta modalidad de planificación no requiere contratar conductores de TukTuk.</p>
    <p className="text-xs text-muted-foreground">Ejercicio interno, con bloques de calles públicos y destinatarios ficticios. No registra pedidos, no asigna servicios, no calcula tarifas ni comisiones y no guarda datos. Las ubicaciones, distancias y tiempos son orientativos; no representa seguimiento GPS.</p>
    <CompanySpreadsheetExample key={"spreadsheet-"+revision}/>
    <CompanyRouteDraftPanel key={revision} mode="example" examplePickup={fleetPickup} parcels={fleetParcels} canReview/>
    <FleetCapacityExample key={"capacity-"+revision}/>
    <div className="flex justify-end"><Button variant="ghost" size="sm" onClick={()=>setRevision(x=>x+1)}><RotateCcw className="size-4"/> Reiniciar ejemplo</Button></div>
   </div>}
 </section>;
}

function CompanySpreadsheetExample(){
 const [items,setItems]=useState<Delivery[]>([]);
 return <section className="space-y-2" aria-label="Ejercicio privado de importación">
  <CompanySpreadsheetImport existing={items} example onAdd={rows=>{if(items.length+rows.length>500)return false;setItems(old=>[...old,...rows]);return true}}/>
  {items.length>0&&<div className="rounded-md border p-2 text-sm"><p>{items.length} paquete(s) de prueba. No forman parte de los 15 recorridos del ejemplo.</p><ul className="mt-2 space-y-1" aria-label="Paquetes de prueba importados">{items.slice(0,12).map(p=><li className="break-words text-xs" key={p.key}>{p.recipientName} · {p.address} · {p.phone}</li>)}</ul>{items.length>12&&<p className="text-xs text-muted-foreground">Se muestran los primeros 12 de {items.length}.</p>}<Button type="button" variant="ghost" size="sm" onClick={()=>setItems([])}>Limpiar paquetes de prueba</Button></div>}
 </section>;
}

// Fictional capacity/window values are disclosed as such, not inferred from a real company.
const capacityParcels:FleetParcel[]=fleetParcels.map((p,i)=>({...p,reference:"",phone:"50000000",alternate_phone:null,weight_g:i===14?null:5000,length_mm:300,width_mm:250,height_mm:200,window_from:i===0?"09:00:00":null,window_until:i===0?"12:00:00":null}));
const capacityVehicles:FleetVehicle[]=[1,2,3].map(i=>({id:"00000000-0000-0000-0000-00000000050"+i,vehicle_code:"Vehículo ficticio "+i,category:"triciclo",max_weight_g:30000,cargo_length_mm:1500,cargo_width_mm:1000,cargo_height_mm:1000}));
function FleetCapacityExample(){
 const [routes,setRoutes]=useState<FleetRoute[]>([]);
 return <div className="space-y-2" aria-label="Ejercicio de capacidad y horarios"><p className="text-xs text-muted-foreground">Ejercicio separado: capacidades, pesos (5 kg por paquete, uno sin peso), vehículos y ventana 09:00–12:00 son ficticios. No modifica el recorrido anterior ni asigna servicios.</p><OwnFleetRoutePreview parcels={capacityParcels} vehicles={capacityVehicles} pickup={fleetPickup} depart="2026-12-30T08:30" example onApply={setRoutes}/>{routes.length>0&&<div className="rounded border p-2 text-sm"><strong>Propuesta copiada solo al ejercicio</strong><p>{routes.length} recorridos · {routes.reduce((n,r)=>n+r.parcel_keys.length,0)} entregas ficticias · sin guardar</p><Button size="sm" variant="ghost" onClick={()=>setRoutes([])}>Limpiar propuesta del ejercicio</Button></div>}</div>;
}
