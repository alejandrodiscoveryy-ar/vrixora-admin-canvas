import {COMPANY_APPROVED_MAP_STYLE,type CompanyApprovedMapConfig} from "./company-approved-basemap-model";
export function parseCompanyApprovedMapConfig(raw:unknown):CompanyApprovedMapConfig{
 if(!raw||typeof raw!=="object"||!Array.isArray((raw as {capabilities?:unknown}).capabilities))throw Error("MAP_VISUAL_UNAVAILABLE");
 const rows=(raw as {capabilities:unknown[]}).capabilities.filter((v):v is Record<string,unknown>=>!!v&&typeof v==="object"&&(v as Record<string,unknown>).capability==="map_visual");
 if(rows.length!==1)throw Error("MAP_VISUAL_UNAVAILABLE");
 const r=rows[0],config=r.config as Record<string,unknown>|null;
 const style=typeof config?.style==="string"?config.style.trim().replace(/^mapbox:\/\/styles\//,""):"";
 const token=typeof r.public_token==="string"?r.public_token.trim():"";
 if(r.enabled!==true||r.provider_code!=="mapbox"||style!==COMPANY_APPROVED_MAP_STYLE||!/^pk\.[A-Za-z0-9_.-]+$/.test(token)||token.length>4096)throw Error("MAP_VISUAL_UNAVAILABLE");
 return {accessToken:token,mapStyle:"mapbox://styles/"+style};
}
