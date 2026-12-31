import React from "react";
import {createRoot} from "react-dom/client";
import {OwnFleetConfigurationPanel} from "../src/features/admin/CompanyOwnFleetConfiguration";
const id=(n:number)=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const c=id(1),o=id(2),manager=id(3);
let snapshot:any={company_id:c,org_id:o,entitlement:{state:"disabled",revision:0},staff:[{id:manager,email:"fixture@example.test",role:"manager",state:"prepared",revision:0}],vehicles:[],audit:[]};
const calls:any[]=[];(globalThis as any).ownConfigCalls=calls;
const apis:any={config:{read:async()=>{calls.push("read");return structuredClone(snapshot)},change:async(org:string,intent:any,reason:string,confirmed:boolean)=>{calls.push({org,intent,reason,confirmed});if(org!==o||!confirmed||intent.entity!==manager)throw Error("fixture scope");snapshot.staff[0].state="active";snapshot.staff[0].revision=1;snapshot.audit=[{id:id(4),kind:"staff",entity_id:manager,revision:1,previous_state:"prepared",next_state:"active",reason,actor:id(99),happened_at:new Date().toISOString()}];return structuredClone(snapshot)}},prepare:{}};
createRoot(document.getElementById("root")!).render(<OwnFleetConfigurationPanel companyId={c} apis={apis}/>);
