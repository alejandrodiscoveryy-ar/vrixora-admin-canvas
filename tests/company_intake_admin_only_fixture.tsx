import {createRoot} from "react-dom/client";
import {CompanyIntakePanel} from "../src/features/admin/CompanyIntakePanel";
const id="11111111-1111-4111-8111-111111111111",project="33333333-3333-4333-8333-333333333333";
let reviewed=false;
const rpc=async(name:string,args:Record<string,unknown>)=>{
 if(args.p_project!==project)throw Error("PROJECT");
 if(name==="admin_tuktuk_company_intake_list_v3")return [{intake_id:id,company_name:"Empresa ficticia",created_at:"2026-12-30T00:00:00Z",deliveries:1,unmeasured:reviewed?0:1,state:reviewed?"measurements_reviewed":"pending_load_review"}];
 if(name==="admin_tuktuk_company_intake_details_v3")return [{parcel_key:"PK1",recipient_name:"Receptor ficticio",phone:"00000000",alternate_phone:null,address:"Calle ficticia",reference:"Esquina",weight_g:null,length_mm:300,width_mm:null,height_mm:null,reviewed_load:reviewed?{weight_g:2500,length_mm:300,width_mm:200,height_mm:150}:null}];
 if(name==="admin_tuktuk_company_review_intake_load_v3"){const items=args.p_estimates as Record<string,unknown>[];if(items.length!==1||items[0].parcel_key!=="PK1"||items[0].weight_g!==2500||items[0].width_mm!==200||items[0].height_mm!==150||"length_mm" in items[0])throw Error("INVALID");reviewed=true;return id}
 throw Error("Unexpected");
};
createRoot(document.getElementById("root")!).render(<CompanyIntakePanel projectId={project} canReview rpc={rpc}/>);
