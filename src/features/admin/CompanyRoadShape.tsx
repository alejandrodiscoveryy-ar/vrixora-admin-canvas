import type {RoadEstimate} from "./havana-road-graph";
import {CompanyRoadPreview} from "../empresas-candidate/CompanyRoadPreview";

export function CompanyRoadShape({route,startLabel="R",endLabel,basemap=true}:{route:RoadEstimate;startLabel?:string;endLabel?:string;basemap?:boolean}){
 return <CompanyRoadPreview geometry={route.geometry} points={route.stops} label="Trazado estimado de la red vial" startLabel={startLabel} endLabel={endLabel} basemap={basemap}/>;
}
