import { useQuery } from "@tanstack/react-query";
import { getSupabaseClient } from "@/lib/supabase";

type Valuation={rate:number;source:"elTOQUE";updated_at:string};
type DirectSummary={valuation_fx:Valuation|null;currency:"USD";journal_count:number;delivered_confirmed:number;generated_usd_cents:number;collected_usd_cents:number|null;pending_confirmation_usd_cents:number;unrecorded_collection_journals:number;unconfirmed_journals:number;recorded_collection_journals:number};
type Topups={confirmed_net:number|null;pending_amount:number}|null|undefined;
type Marketplace={generated:number;collected:number;pending_credit:number}|null|undefined;
const finite=(v:unknown):v is number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=0;
export function parseDirectCommissionSummary(raw:unknown):DirectSummary{
 if(!raw||typeof raw!=="object")throw Error("COMPANY_COMMISSION_SUMMARY");
 const r=raw as Record<string,unknown>;
 const fields=["journal_count","delivered_confirmed","generated_usd_cents","pending_confirmation_usd_cents","unrecorded_collection_journals","unconfirmed_journals","recorded_collection_journals"];
 if(r.currency!=="USD"||!fields.every(k=>finite(r[k]))||(r.collected_usd_cents!==null&&!finite(r.collected_usd_cents))||Number(r.generated_usd_cents)!==Number(r.collected_usd_cents??0)+Number(r.pending_confirmation_usd_cents))throw Error("COMPANY_COMMISSION_SUMMARY");
 const fx=r.valuation_fx;
 if(fx!==null&&(!fx||typeof fx!=="object"||!("rate" in fx)||typeof fx.rate!=="number"||!Number.isFinite(fx.rate)||fx.rate<=0||fx.rate>100000||!("source" in fx)||fx.source!=="elTOQUE"||!("updated_at" in fx)||typeof fx.updated_at!=="string"||!Number.isFinite(Date.parse(fx.updated_at))))throw Error("COMPANY_COMMISSION_FX");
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
export default function AgencyCommissionCollections({projectId,marketplace,topups}:{projectId:string;marketplace:Marketplace;topups:Topups}){
 const q=useQuery({queryKey:["company-commission-summary-v1",projectId],queryFn:async()=>{const {data,error}=await getSupabaseClient().rpc("admin_get_company_commission_summary_v1",{target_project_id:projectId});if(error)throw error;return parseDirectCommissionSummary(data)},staleTime:300_000,refetchOnWindowFocus:true,retry:1});
 const direct=q.isError?null:q.data;
 const fx=direct?.valuation_fx;
 const havanaDay=(d:Date)=>new Intl.DateTimeFormat("en-CA",{timeZone:"America/Havana",year:"numeric",month:"2-digit",day:"2-digit"}).format(d);
 const rate=fx&&Date.parse(fx.updated_at)<=Date.now()&&havanaDay(new Date(fx.updated_at))===havanaDay(new Date())?fx.rate:null;
 const cupDirect=rate!=null&&direct?.collected_usd_cents!=null?Math.round(direct.collected_usd_cents*rate)/100:null;
 const totalCup=marketplace?.collected!=null&&cupDirect!=null?marketplace.collected+cupDirect:null;
 const comparable=topups?.confirmed_net!=null&&marketplace?.collected!=null?Math.max(topups.confirmed_net,marketplace.collected):null;
 const cashSources=[{label:"Recargas confirmadas",value:topups?.confirmed_net,color:"var(--module-planes)"},{label:"Comisiones reales de carreras",value:marketplace?.collected,color:"var(--semantic-success)"}];
 return <section className="mt-3 min-w-0 space-y-2" aria-label="Ingresos reales por comisiones de la agencia">
  <h4 className="text-[13px] font-semibold text-text-primary">Ingresos reales de la agencia · comisiones</h4>
  <div className="rounded-lg border border-border-subtle bg-surface-1 p-3"><h5 className="text-xs font-semibold text-text-secondary">Total cobrado · equivalente CUP</h5><p className="text-2xl font-semibold tabular-nums text-text-primary">{money(totalCup,"CUP")}</p><p className="text-xs text-text-secondary">{totalCup==null?"Sin valoración disponible: falta confirmar un importe o la tasa vigente.":money(marketplace?.collected,"CUP")+" + "+money(cupDirect,"CUP")+" (equivalente de "+money(direct!.collected_usd_cents!/100,"USD")+")"}</p>{rate!=null&&fx&&<p className="text-xs text-text-secondary">Valoración a tasa {fx.source}: 1 USD = {money(rate,"CUP")} · {new Intl.DateTimeFormat("es-CU",{timeZone:"America/Havana",dateStyle:"short",timeStyle:"short"}).format(new Date(fx.updated_at))} (La Habana). No modifica el cobro original.</p>}</div>
  <div className="grid gap-2 sm:grid-cols-2">
   <CollectionRow name="Comisiones de carreras" currency="CUP" generated={marketplace?.generated} collected={marketplace?.collected} pending={marketplace?.pending_credit} description="Cobro real por carreras, excluye saldo promocional."/>
   <CollectionRow name="Comisiones por contratación directa" currency="USD" generated={direct==null?null:direct.generated_usd_cents/100} collected={direct?.collected_usd_cents==null?null:direct.collected_usd_cents/100} pending={direct==null?null:direct.pending_confirmation_usd_cents/100} description={q.isError?"No se pudo confirmar el registro empresarial.":q.isPending?"Consultando cobros empresariales…":direct?.unrecorded_collection_journals?direct.unrecorded_collection_journals+" jornadas sin cobro registrado; no equivale a deuda confirmada.":"Cobro manual de la empresa; sin descuento al conductor."}/>
  </div>
  <section className="rounded-lg border border-border-subtle bg-surface-1 p-3" aria-label="Recargas recibidas · saldo aportado"><div className="flex flex-wrap items-center justify-between gap-3"><div><h5 className="text-xs font-semibold text-text-secondary">Recargas recibidas · saldo aportado</h5><p className="mt-1 text-xl font-semibold tabular-nums">{money(topups?.confirmed_net,"CUP")}</p></div><div className="text-xs"><span className="block text-text-secondary">Por verificar (no recibido)</span><strong className="tabular-nums">{money(topups?.pending_amount,"CUP")}</strong></div></div>{comparable!=null&&comparable>0&&<div className="mt-3 space-y-2" aria-label="Comparación de recargas y comisiones de carreras en CUP">{cashSources.map(x=><div key={x.label}><div className="flex justify-between gap-2 text-xs"><span>{x.label}</span><strong className="tabular-nums">{money(x.value,"CUP")}</strong></div><div className="mt-1 h-2 rounded-full bg-surface-2 overflow-hidden"><div className="h-full rounded-full" style={{width:(x.value??0)/comparable*100+"%",background:x.color}}/></div></div>)}</div>}<p className="mt-2 text-xs text-text-secondary">Dinero aportado a billeteras. No es ingreso por comisión y no se suma al total de comisiones para evitar doble conteo.</p></section>
  <p className="text-xs text-text-secondary">Totales acumulados por moneda. Las barras comparan lo cobrado con lo generado en cada moneda; el equivalente CUP es una valoración a la tasa vigente, no una conversión contable histórica.</p>
 </section>
}
