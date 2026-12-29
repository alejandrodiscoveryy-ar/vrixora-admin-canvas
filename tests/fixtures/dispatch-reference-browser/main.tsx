import React from "react";
import "@/styles.css";
import {createRoot} from "react-dom/client";
import {QueryClient,QueryClientProvider} from "@tanstack/react-query";
import {DataToolbar} from "@/components/admin/DataToolbar";
import {Select,SelectContent,SelectItem,SelectTrigger,SelectValue} from "@/components/ui/select";
import {FilterToolbar} from "@/components/admin/FilterToolbar";
import {MarketplaceJobsToolbar} from "@/features/admin/MarketplaceJobsToolbar";
import MarketplaceServiceShareButton from "@/features/admin/MarketplaceServiceShareButton";
import {MarketplaceDispatchReference,MarketplaceDispatchReferenceSearch} from "@/features/admin/MarketplaceDispatchReference";
const project="10000000-0000-0000-0000-000000000001";
const job="50000000-0000-0000-0000-000000000002";
const offer="70000000-0000-0000-0000-000000000002";
const client=new QueryClient({defaultOptions:{queries:{retry:false}}});
function Fixture(){
 const [opened,setOpened]=React.useState("");
 const [dataSearch,setDataSearch]=React.useState("");
 const [filterSearch,setFilterSearch]=React.useState("");
 const [status,setStatus]=React.useState("");
 const [service,setService]=React.useState("");
 const [deleteRequests,setDeleteRequests]=React.useState(0);
 const [paymentFilter,setPaymentFilter]=React.useState("all");
 return <main style={{padding:16,maxWidth:480}}>
 <h1>Administración · Trabajos (fixture)</h1>
 <MarketplaceJobsToolbar total={25} loading={false} published={0} active={0} incidents={0}
   reference={<MarketplaceDispatchReferenceSearch compact projectId={project} onOpenJob={setOpened} onPending={match=>setOpened(match.entity_id)} />}
   status={status} service={service} statusOptions={[{value:"published",label:"Publicado"}]} serviceOptions={[{value:"passenger",label:"Pasajeros"}]}
   onStatusChange={setStatus} onServiceChange={setService} onDeleteTests={()=>setDeleteRequests(n=>n+1)}/>
 <p data-testid="filter-values">{status}|{service}|{deleteRequests}</p>
 <div data-testid="data-toolbar-fixture"><DataToolbar appearance="premium" density="compact" searchValue={dataSearch} onSearchChange={setDataSearch} searchPlaceholder="Buscar clientes" resultCount={7}/></div>
 <div data-testid="filter-toolbar-fixture"><FilterToolbar appearance="premium" density="compact" searchValue={filterSearch} onSearchChange={setFilterSearch} searchPlaceholder="Buscar pagos" activeFilterCount={Number(paymentFilter!=="all")} resultCount={9} showReset onReset={()=>{setFilterSearch("");setPaymentFilter("all");}}>
  <Select value={paymentFilter} onValueChange={setPaymentFilter}><SelectTrigger aria-label="Estado del pago"><SelectValue/></SelectTrigger><SelectContent><SelectItem value="all">Todos</SelectItem><SelectItem value="paid">Pagados</SelectItem></SelectContent></Select>
 </FilterToolbar></div><p data-testid="payment-filter-value">{paymentFilter}</p>
 <p data-testid="opened-record">{opened}</p>
 <section aria-label="Carrera seleccionada"><MarketplaceDispatchReference projectId={project} kind="job" id={job}/><MarketplaceServiceShareButton projectId={project} jobId={job}/></section>
 <section aria-label="Oferta abierta"><MarketplaceDispatchReference projectId={project} kind="open_offer" id={offer}/><MarketplaceServiceShareButton projectId={project} offerId={offer}/></section>
 </main>;
}
createRoot(document.getElementById("root")!).render(<QueryClientProvider client={client}><Fixture/></QueryClientProvider>);