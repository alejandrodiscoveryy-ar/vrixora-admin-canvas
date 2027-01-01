import { useQuery } from "@tanstack/react-query";
import { getSupabaseClient } from "@/lib/supabase";

type DirectSummary={currency:"USD";journal_count:number;delivered_confirmed:number;generated_usd_cents:number;collected_usd_cents:number|null;pending_confirmation_usd_cents:number;unrecorded_collection_journals:number;unconfirmed_journals:number;recorded_collection_journals:number};
type Marketplace={generated:number;collected:number;pending_credit:number}|null|undefined;
const finite=(v:unknown):v is number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=0;
export function parseDirectCommissionSummary(raw:unknown):DirectSummary{
 if(!raw||typeof raw!=="object")throw Error("COMPANY_COMMISSION_SUMMARY");
 const r=raw as Record<string,unknown>;
 const fields=["journal_count","delivered_confirmed","generated_usd_cents","pending_confirmation_usd_cents","unrecorded_collection_journals","unconfirmed_journals","recorded_collection_journals"];
 if(r.currency!=="USD"||!fields.every(k=>finite(r[k]))||(r.collected_usd_cents!==null&&!finite(r.collected_usd_cents))||Number(r.generated_usd_cents)!==Number(r.collected_usd_cents??0)+Number(r.pending_confirmation_usd_cents))throw Error("COMPANY_COMMISSION_SUMMARY");
 return r as DirectSummary;
}
const money=(n:number|null|undefined,c:string)=>n==null?"—":new Intl.NumberFormat("es-ES",{minimumFractionDigits:2,maximumFractionDigits:2}).format(n)+" "+c;
function CollectionRow({name,currency,generated,collected,pending,description}:{name:string;currency:string;generated:number|null|undefined;collected:number|null|undefined;pending:number|null|undefined;description:string}){
 const ratio=generated!=null&&generated>0&&collected!=null?Math.max(0,Math.min(100,100*collected/generated)):null;
 return <section className="min-w-0 rounded-lg border border-border-subtle bg-surface-1 p-3" aria-label={name}>
  <div className="flex flex-wrap items-start justify-between gap-2"><div className="min-w-0"><h5 className="text-xs font-semibold text-text-secondary">{name}</h5><p className="mt-1 text-xl font-semibold tabular-nums text-text-primary">{money(collected,currency)}</p><p className="text-xs text-text-secondary">Cobrado · dinero real registrado</p></div><span className="rounded border border-border-subtle px-2 py-1 text-xs font-semibold">{currency}</span></div>
  <div className="mt-3 h-2 rounded-full bg-surface-2 overflow-hidden" aria-hidden="true">{ratio!==null&&<div className="h-full rounded-full bg-[var(--semantic-success)]" style={{width:ratio+"%"}}/>}</div>
  <div className="mt-2 grid grid-cols-2 gap-2 text-xs"><div><span className="block text-text-secondary">Generadas</span><strong className="tabular-nums">{money(generated,currency)}</strong></div><div><span className="block text-text-secondary">{currency==="USD"?"Pendientes de confirmar cobro":"Crédito pendiente"}</span><strong className="tabular-nums">{money(pending,currency)}</strong></div></div>
  <p className="mt-2 text-xs text-text-secondary">{description}</p>
 </section>;
}
export default function AgencyCommissionCollections({projectId,marketplace}:{projectId:string;marketplace:Marketplace}){
 const q=useQuery({queryKey:["company-commission-summary-v1",projectId],queryFn:async()=>{const {data,error}=await getSupabaseClient().rpc("admin_get_company_commission_summary_v1",{target_project_id:projectId});if(error)throw error;return parseDirectCommissionSummary(data)},staleTime:300_000,refetchOnWindowFocus:true,retry:1});
 const direct=q.isError?null:q.data;
 return <section className="mt-3 min-w-0 space-y-2" aria-label="Ingresos reales por comisiones de la agencia">
  <h4 className="text-[13px] font-semibold text-text-primary">Ingresos reales de la agencia · comisiones</h4>
  <div className="grid gap-2 sm:grid-cols-2">
   <CollectionRow name="Comisiones de carreras" currency="CUP" generated={marketplace?.generated} collected={marketplace?.collected} pending={marketplace?.pending_credit} description="Cobro real por carreras, excluye saldo promocional."/>
   <CollectionRow name="Comisiones por contratación directa" currency="USD" generated={direct==null?null:direct.generated_usd_cents/100} collected={direct?.collected_usd_cents==null?null:direct.collected_usd_cents/100} pending={direct==null?null:direct.pending_confirmation_usd_cents/100} description={q.isError?"No se pudo confirmar el registro empresarial.":q.isPending?"Consultando cobros empresariales…":direct?.unrecorded_collection_journals?direct.unrecorded_collection_journals+" jornadas sin cobro registrado; no equivale a deuda confirmada.":"Cobro manual de la empresa; sin descuento al conductor."}/>
  </div>
  <p className="text-xs text-text-secondary">Totales acumulados por moneda. Las barras comparan lo cobrado con lo generado en cada moneda; no se suman ni convierten CUP y USD sin tasa histórica registrada.</p>
 </section>
}
