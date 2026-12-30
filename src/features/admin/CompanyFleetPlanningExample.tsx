import {useState} from "react";
import {MapPinned, ChevronDown, RotateCcw} from "lucide-react";
import {Button} from "@/components/ui/button";
import {CompanyRouteDraftPanel} from "./CompanyRouteDraftPanel";
import {fleetPickup,fleetParcels} from "./company-fleet-example";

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
    <CompanyRouteDraftPanel key={revision} mode="example" examplePickup={fleetPickup} parcels={fleetParcels} canReview/>
    <div className="flex justify-end"><Button variant="ghost" size="sm" onClick={()=>setRevision(x=>x+1)}><RotateCcw className="size-4"/> Reiniciar ejemplo</Button></div>
   </div>}
 </section>;
}
