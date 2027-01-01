import {readDeliverySpreadsheetRecords,reviewWorkbookRows,type RecordLine} from "./company-delivery-import";
import {groupDeliveryOrders,type ProductLine,type OrderInput} from "./own-fleet-order-lines";
import type {Delivery} from "./portal-model";
export type OrderContents={orderRef:string|null;packageCount:number|null;products:ProductLine[];sourceRows:number[];observations?:string|null;supplier?:string|null};
export type OrderImport={rowKey:string;delivery:Omit<Delivery,"key">;contents:OrderContents;possibleDuplicate:boolean};
export type OrderImportReview={orders:OrderImport[];issues:{line:number;message:string}[];ignoredHeaders:string[]};
const fields={
 orderRef:["pedido","id pedido","id de pedido","numero de pedido","numero pedido","referencia pedido","orden","id orden","id de orden"],
 packageCount:["bultos","cantidad de bultos","paquetes fisicos","cantidad de paquetes fisicos"],
 productName:["producto","productos","descripcion producto","descripcion del producto"],
 quantity:["cantidad","cantidad producto","cantidad del producto"],
 unit:["unidad","unidad producto","unidad de medida"]
} as const;
type Extra=keyof typeof fields;
const normal=(s:string)=>s.normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase().trim().replace(/[^a-z0-9]+/g," ").trim();
const unknown=(s:string)=>!s.trim()?null:s.trim();
const lookup=new Map<string,Extra>(Object.entries(fields).flatMap(([field,aliases])=>aliases.map(a=>[a,field as Extra] as const)));
function contactKey(d:Omit<Delivery,"key">){return [normal(d.recipientName),d.phone.replace(/^\+?53(?=\d{8}$)/,""),normal(d.address)].join("\u001f")}
export function reviewOwnFleetOrderRows(records:RecordLine[],existing:readonly Delivery[]=[],direct=false):OrderImportReview{
 const review=reviewWorkbookRows(records);
 const observationAliases=new Set(["observaciones","observacion","observaciones particulares","observacion particular"]);const observationIndices=direct?records[0].cells.map((h,i)=>observationAliases.has(normal(h))?i:-1).filter(i=>i>=0):[];if(observationIndices.length>1)throw Error("ORDER_DUPLICATE_HEADERS");
 const supplierAliases=new Set(["proveedor","nombre proveedor","nombre del proveedor","proveedor del pedido"]);const supplierIndices=direct?records[0].cells.map((h,i)=>supplierAliases.has(normal(h))?i:-1).filter(i=>i>=0):[];if(supplierIndices.length>1)throw Error("ORDER_DUPLICATE_HEADERS");
 const extras=records[0].cells.map(h=>lookup.get(normal(h))??null);
 const matched=extras.filter((x):x is Extra=>x!==null);
 if(new Set(matched).size!==matched.length)throw Error("ORDER_DUPLICATE_HEADERS");
 const ignoredHeaders=review.ignoredHeaders.filter(h=>!lookup.has(normal(h))&&!(direct&&(observationAliases.has(normal(h))||supplierAliases.has(normal(h)))));
 const byLine=new Map(records.map(r=>[r.line,r]));
 const blockedGroups=new Set<string>();
 const issues:{line:number;message:string}[]=[],groups=new Map<string,{order:OrderInput;delivery:Omit<Delivery,"key">;observations:string|null;supplier:string|null}[]>();
 for(const row of review.rows){
  const raw=byLine.get(row.line)?.cells??[];
  const extra=Object.fromEntries(Object.keys(fields).map(x=>[x,""])) as Record<Extra,string>;extras.forEach((key,i)=>{if(key)extra[key]=(raw[i]??"").trim()});
  const ref=unknown(extra.orderRef),supplier=direct&&supplierIndices.length?unknown(raw[supplierIndices[0]]??""):null,groupKey=ref===null?"row:"+row.line:direct?"order:"+JSON.stringify([supplier,ref]):"order:"+ref;
  try{
   if(!row.delivery)throw Error(row.issues.join(" · "));
   if(supplier!==null&&(supplier.length>120||/[\u0000-\u001f\u007f]/.test(supplier)||/^\s*[=@]/.test(supplier)))throw Error("Proveedor no válido");
   if(extra.packageCount&&!/^\d{1,3}$/.test(extra.packageCount))throw Error("Cantidad de bultos no válida");
   const count=extra.packageCount?Number(extra.packageCount):null;
   const observations=direct&&observationIndices.length?unknown(raw[observationIndices[0]]??""):null;if(observations!==null&&(observations.length>500||/[\u0000-\u001f\u007f]/.test(observations)||/^\s*[=@]/.test(observations)))throw Error("Observaciones no válidas");
   if(extra.quantity&&!extra.productName||extra.unit&&!extra.productName)throw Error("Falta identificar el producto");
   const product=extra.productName?{name:extra.productName,quantity:unknown(extra.quantity.replace(",",".")),unit:unknown(extra.unit)}:null;
   const order:OrderInput={sourceRow:row.line,orderRef:ref,recipient:row.delivery.recipientName,phone:row.delivery.phone,address:row.delivery.address,reference:row.delivery.reference,packageCount:count,product};
   // Apply full validation per line before attempting whole-order grouping.
   groupDeliveryOrders([order]);
   const group=groups.get(groupKey)??[];group.push({order,delivery:row.delivery,observations,supplier});groups.set(groupKey,group);
  }catch(e){blockedGroups.add(groupKey);issues.push({line:row.line,message:e instanceof Error?e.message:"Pedido requiere revisión"})}
 }
 const orders:OrderImport[]=[],seen=new Set(existing.map(contactKey));
 for(const [key,group] of groups){
  if(blockedGroups.has(key)){for(const {order} of group)issues.push({line:order.sourceRow,message:"Otra fila del mismo pedido necesita corregirse"});continue}
  try{
   const first=group[0].delivery;
   // Weight/dimensions/time are order-level values; don't sum values repeated
   // beside product lines or overwrite a previously known value.
   if(group.some(x=>JSON.stringify(x.delivery)!==JSON.stringify(first)))throw Error("Datos de entrega, carga u horario distintos para el mismo pedido");
   const obs=[...new Set(group.map(x=>x.observations).filter(x=>x!==null))];if(obs.length>1)throw Error("Observaciones distintas para el mismo pedido");
   const [order]=groupDeliveryOrders(group.map(x=>x.order));if(!order)throw Error("Pedido vacío");
   const ck=contactKey(first),possibleDuplicate=seen.has(ck);seen.add(ck);
   orders.push({rowKey:key,delivery:first,contents:{orderRef:order.orderRef,packageCount:order.packageCount,products:order.products,sourceRows:order.sourceRows,...(direct?{observations:obs[0]??null,supplier:group[0].supplier}:{})},possibleDuplicate});
  }catch(e){for(const x of group)issues.push({line:x.order.sourceRow,message:e instanceof Error?e.message:"Pedido requiere revisión"})}
 }
 return {orders,issues,ignoredHeaders};
}
export function reviewOwnFleetOrderSpreadsheet(text:string,existing:readonly Delivery[]=[],direct=false){
 const {records}=readDeliverySpreadsheetRecords(text);
 return reviewOwnFleetOrderRows(records,existing,direct);
}
