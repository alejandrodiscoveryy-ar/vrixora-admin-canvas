import {useEffect,useState} from "react";
import {ChevronLeft,ClipboardList,Truck,MapPinned} from "lucide-react";
import {Button} from "@/components/ui/button";
import {getElToqueIntegration} from "@/lib/eltoque-integration";
import CompanyAccessProvisioning from "./CompanyAccessProvisioning";
import CompanyContactAdmin from "./CompanyContactAdmin";
import CompanyManualRegister from "./CompanyManualRegister";
import CompanyIntakeInbox from "./CompanyIntakeInbox";
import CompanyOwnFleetAdmin from "./CompanyOwnFleetAdmin";
import CompanyOwnFleetConfiguration from "./CompanyOwnFleetConfiguration";
import CompanyReviewInbox from "./CompanyReviewInbox";
import CompanyFleetPlanningOwner from "./CompanyFleetPlanningOwner";
import {AuthorizedCompanyAdminTrackingMap} from "./CompanyAdminTrackingMap";

function havanaDay(d:Date){return new Intl.DateTimeFormat("en-CA",{timeZone:"America/Havana",year:"numeric",month:"2-digit",day:"2-digit"}).format(d)}
// Read-only currency conversion; never blocks the real company directory.
function exchangeRate(settings:Awaited<ReturnType<typeof getElToqueIntegration>>){
 const updated=new Date(settings.rateUpdatedAt);
 if(settings.rateSource !== "elTOQUE"||settings.baseCurrency!=="USD"||settings.chargeCurrency!=="CUP"||settings.autoCurrency!=="USD"||!settings.autoSyncEnabled||settings.lastAutoSyncStatus !== "ok"||!Number.isFinite(settings.currentRate)||settings.currentRate<=0||settings.currentRate>100000||!Number.isFinite(updated.getTime())||havanaDay(updated)!==havanaDay(new Date()))return null;
 return settings.currentRate;
}
export default function EmpresasPilotSection({projectId}:{projectId:string}){
 const trackingEnabled=import.meta.env.VITE_EMPRESAS_TRACKING_V1_ENABLED!=="false";
 const [view,setView]=useState<"directory"|"inbox"|"distribution"|"fleet"|"tracking">("directory"),[rate,setRate]=useState<number|null>(null);
 useEffect(()=>{let cancelled=false;setRate(null);setView("directory");void getElToqueIntegration(projectId).then(exchangeRate).then(v=>{if(!cancelled)setRate(v)}).catch(()=>{});return()=>{cancelled=true}},[projectId]);
 const backToDirectory=()=>setView("directory");
 return <section className="min-w-0 px-1 sm:px-2" aria-label="TukTuk Empresas">
 {view==="directory"?<CompanyManualRegister projectId={projectId} fxRate={rate} trackingDetails={trackingEnabled?(companyId,selection)=><AuthorizedCompanyAdminTrackingMap projectId={projectId} companyId={companyId} selection={selection}/>:undefined} fleetDetails={(companyId)=><CompanyOwnFleetConfiguration projectId={projectId} companyId={companyId}/>} commercialDetails={<CompanyContactAdmin projectId={projectId}/>} accessDetails={(companyId,onUpdated)=><CompanyAccessProvisioning projectId={projectId} companyId={companyId} onUpdated={onUpdated}/>} directoryActions={<><Button variant="outline" size="sm" onClick={()=>setView("inbox")}><ClipboardList/>Solicitudes</Button><Button variant="outline" size="sm" onClick={()=>setView("distribution")}><MapPinned/>Distribución</Button>{trackingEnabled&&<Button variant="outline" size="sm" onClick={()=>setView("tracking")}><MapPinned/>Seguimiento</Button>}{import.meta.env.VITE_EMPRESAS_OWN_FLEET_ADMIN_ENABLED==="true"&&<Button variant="outline" size="sm" onClick={()=>setView("fleet")}><Truck/>Flota propia</Button>}</>}/>:<>
 {view!=="inbox"&&view!=="distribution"&&<div className="mb-2 flex min-w-0 items-center gap-2"><Button variant="outline" size="icon" className="size-11 shrink-0" aria-label="Volver a Empresas" title="Volver a Empresas" onClick={()=>setView("directory")}><ChevronLeft className="size-5"/></Button><strong className="min-w-0 text-base">{view==="tracking"?"Seguimiento":"Flota propia"}</strong></div>}
 {view==="inbox"?<><CompanyIntakeInbox projectId={projectId} initiallyOpen onBack={backToDirectory}/><CompanyReviewInbox projectId={projectId}/></>:view==="distribution"?<><CompanyIntakeInbox projectId={projectId} initiallyOpen mode="distribution" onBack={backToDirectory}/><details className="mt-3 rounded-lg border border-border"><summary className="min-h-11 cursor-pointer px-2 py-3 text-sm text-muted-foreground sm:px-3">Herramientas internas de planificación</summary><div className="min-w-0 border-t border-border p-2 sm:p-3"><CompanyFleetPlanningOwner projectId={projectId}/></div></details></>:view==="tracking"&&trackingEnabled?<AuthorizedCompanyAdminTrackingMap projectId={projectId} companyId={null}/>:<CompanyOwnFleetAdmin projectId={projectId}/>}
 </>}
 </section>;
}
