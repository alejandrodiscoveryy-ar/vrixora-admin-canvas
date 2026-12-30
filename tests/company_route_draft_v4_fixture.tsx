import {createRoot} from "react-dom/client";
import {CompanyRouteDraftPanel} from "../src/features/admin/CompanyRouteDraftPanel";
const parcels=[{parcel_key:"P1",recipient_name:"Persona de prueba uno",address:"Calle uno"},{parcel_key:"P2",recipient_name:"Persona de prueba dos",address:"Calle dos"}];
const id="11111111-1111-4111-8111-111111111111";
let draft:any=null;
createRoot(document.getElementById("root")!).render(<CompanyRouteDraftPanel canReview intakeId={id} parcels={parcels} rpc={async(name,args)=>{
 if(args.p_intake!==id)throw Error("ID");
 if(name==="admin_tuktuk_company_route_draft_v4")return draft;
 if(name==="admin_tuktuk_company_save_route_draft_v4"){
  const routes=args.p_routes as any[];
  if(routes.length!==2||routes[0].parcel_keys[0]!=="P1"||routes[1].parcel_keys[0]!=="P2"||args.p_pickup!=="Almacén de prueba")throw Error("ROUTE");
  draft={id,revision:1,pickup:args.p_pickup,depart_local:args.p_depart_local,routes,state:"draft_unverified"};return {id,revision:1,state:"draft_unverified"};
 }throw Error("RPC");
}}/>);
