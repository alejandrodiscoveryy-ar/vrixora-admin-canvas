import {createRoot} from "react-dom/client";
import {CompanyIntakeRequestPanel} from "../src/features/empresas-candidate/CompanyIntakeRequestPanel";
import {intakePayload,type IntakeSummary} from "../src/features/empresas-candidate/company-intake-model";
const company={id:"11111111-1111-4111-8111-111111111111",project_id:"33333333-3333-4333-8333-333333333333",name:"Empresa ficticia"};
let result:IntakeSummary[]=[];
createRoot(document.getElementById("root")!).render(<CompanyIntakeRequestPanel company={company} api={{async list(c){if(c.id!==company.id)throw Error("TENANT");return result},async submit(c,d,k){const p=intakePayload(d);if(c.id!==company.id||!k||p.length!==1||p[0].recipient_name!=="Persona de prueba"||p[0].phone!=="50000000"||p[0].alternate_phone!==null||p[0].weight_g!==null||p[0].length_mm!==null)throw Error("PAYLOAD");const row:IntakeSummary={id:k,company_id:c.id,created_at:"2026-12-30T00:00:00Z",deliveries:1,state:"pending_load_review"};result=[row];return row}}}/>);
