import React from "react";
import "@/styles.css";
import {createRoot} from "react-dom/client";
import {QueryClient,QueryClientProvider} from "@tanstack/react-query";
import {DataToolbar} from "@/components/admin/DataToolbar";
import {FilterToolbar} from "@/components/admin/FilterToolbar";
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
 return <main style={{padding:16,maxWidth:480}}>
 <h1>Administración · Trabajos (fixture)</h1>
 <div data-testid="operations-toolbar" className="flex flex-wrap items-center gap-2"><span>25 trabajos</span><MarketplaceDispatchReferenceSearch projectId={project} onOpenJob={setOpened} onPending={match=>setOpened(match.entity_id)} /></div>
 <DataToolbar appearance="premium" density="compact" searchValue={dataSearch} onSearchChange={setDataSearch} searchPlaceholder="Buscar clientes" resultCount={7}/>
 <FilterToolbar appearance="premium" density="compact" searchValue={filterSearch} onSearchChange={setFilterSearch} searchPlaceholder="Buscar pagos"><button type="button">Estado</button></FilterToolbar>
 <p data-testid="opened-record">{opened}</p>
 <section aria-label="Carrera seleccionada"><MarketplaceDispatchReference projectId={project} kind="job" id={job}/><MarketplaceServiceShareButton projectId={project} jobId={job}/></section>
 <section aria-label="Oferta abierta"><MarketplaceDispatchReference projectId={project} kind="open_offer" id={offer}/><MarketplaceServiceShareButton projectId={project} offerId={offer}/></section>
 </main>;
}
createRoot(document.getElementById("root")!).render(<QueryClientProvider client={client}><Fixture/></QueryClientProvider>);