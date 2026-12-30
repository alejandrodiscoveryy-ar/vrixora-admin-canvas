import {createRoot} from "react-dom/client";
import {CompanyRouteDraftPanel} from "../src/features/admin/CompanyRouteDraftPanel";
const parcels=[{parcel_key:"P1",recipient_name:"Prueba 1",address:"Calle I e/ 15 y 17, Vedado"},{parcel_key:"P2",recipient_name:"Prueba 2",address:"Calle 15 entre I y J, Vedado"},{parcel_key:"P3",recipient_name:"Prueba 3",address:"Infanta entre San Lázaro y Jovellar, Centro Habana"},{parcel_key:"P4",recipient_name:"Prueba 4",address:"Calle San Lázaro entre Infanta y Espada, Centro Habana"}];
const id="11111111-1111-4111-8111-111111111111";
createRoot(document.getElementById("root")!).render(<CompanyRouteDraftPanel canReview intakeId={id} parcels={parcels} rpc={async name=>{if(name==="admin_tuktuk_company_route_draft_v4")return null;throw Error("no submission in fixture")}}/>);
