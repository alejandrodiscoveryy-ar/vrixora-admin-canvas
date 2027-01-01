import React from "react";
import {createRoot} from "react-dom/client";
import {CompanyProfileData,CompanyProfileAccess} from "../src/features/admin/CompanyProfileDetails";
import "../src/features/admin/empresas-directory.css";
const company={id:"00000000-0000-4000-8000-000000000001",name:"Empresa fixture",manual:true};
const projectId="00000000-0000-4000-8000-000000000002";
let profile:any={company_id:company.id,name:company.name,contract_version:1,contact:null,manual_terms:{version:1,driver_usd_cents:200,agency_usd_cents:50,helper_cup_cents:300000},access:null};
const writes:any[]=[];(globalThis as any).profileWrites=writes;
async function rpc(name:string,args:Record<string,unknown>){
 if(args.p_company!==company.id)throw Error("wrong company");
 if(name==="admin_tuktuk_company_profile_v2")return structuredClone(profile);
 if(name==="tuktuk_company_contact_get")return structuredClone(profile.contact);
 if(name==="admin_tuktuk_company_profile_rename_v2"){
  if(args.p_expected!==profile.contract_version)throw Error("stale");
  writes.push({name,args});profile.name=args.p_name;profile.contract_version++;return {company_id:company.id,version:profile.contract_version};
 }
 if(name==="admin_tuktuk_company_profile_contact_v2"){
  if(args.p_expected!==(profile.contact?.version??0))throw Error("stale");
  writes.push({name,args});profile.contact={company_id:company.id,version:1,email:args.p_email,whatsapp:args.p_phone};return structuredClone(profile.contact);
 }
 if(name==="admin_tuktuk_company_manual_terms_v2"){
  if(args.p_expected!==profile.manual_terms.version)throw Error("stale");
  writes.push({name,args});profile.manual_terms={version:2,driver_usd_cents:args.p_driver,agency_usd_cents:args.p_agency,helper_cup_cents:args.p_helper};return {company_id:company.id,version:2};
 }
 if(name==="admin_tuktuk_company_prepare_access_v2"){
  writes.push({name,args});profile.access={prepared:true,enabled:false,member_active:false,manager_email:args.p_manager_email};return company.id;
 }
 throw Error("unexpected rpc");
}
createRoot(document.getElementById("root")!).render(<><section className="company-card"><CompanyProfileData projectId={projectId} company={company} rpc={rpc} agreement={{usd_cents:250,commission_bps:2000,helper_cup_cents:300000,version:1,name:company.name}} agreementCards={null} fxRate={400}/></section><section className="company-card"><CompanyProfileAccess projectId={projectId} company={company} rpc={rpc} legacyAccess={()=> <span data-testid="prepared-continuation">Acceso privado fixture</span>}/></section></>);
