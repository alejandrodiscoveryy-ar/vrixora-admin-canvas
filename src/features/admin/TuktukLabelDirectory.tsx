import { CompactListToolbar, CompactSearchPopover, CompactFiltersPopover } from "@/components/admin/CompactListToolbar";
import { useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { RefreshCw, Tags } from "lucide-react";
import { ModuleHeader } from "@/components/admin/ModuleHeader";
import { SectionCard } from "@/components/admin/SectionCard";
import { EmptyState } from "@/components/admin/EmptyState";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { getSupabaseClient } from "@/lib/supabase";
import { useSupabaseAuth } from "@/lib/supabase-auth";
import { toast } from "sonner";

const LABELS = ["Conductores", "Cliente", "Verificado", "Pagado", "Foto", "Incidencia", "Salió", "Suspendido"] as const;
type Label = (typeof LABELS)[number];
const MANUAL = ["Cliente", "Foto", "Incidencia", "Salió"] as const;
const STATUS: Record<string, string> = {
  conflicto: "Identidad en revisión", sin_numero: "Sin número", sin_revisar: "Sin cotejar",
  pendiente: "Diferencia pendiente", sincronizado: "Coincidía al cotejar",
};
const GROUPS = { billetera: "TukTuk Billetera", verificados: "TukTuk Verificados", conductor: "TukTuk Conductor", avisos: "Avisos" } as const;
type GroupCode = keyof typeof GROUPS;
const GROUP_STATUS: Record<string,string> = { bloqueado: "Identidad en revisión", no_aplica: "No aplica", duplicado: "Grupo duplicado", foto_pendiente: "Foto pendiente", pendiente: "Traslado o cobertura pendiente", sin_cotejar: "Cotejo incompleto", sincronizado: "Grupos alineados al cotejar" };
type GroupObservation = { member: boolean; checked_at: string };
type Contact = {
  subject_key: string; phone: string | null; display_name: string; driver: boolean; customer: boolean;
  labels: Label[]; manual_labels: Label[]; whatsapp_labels: Label[] | null;
  checked_at: string | null; revision: string | null; sync_state: string;
  expected_group?: GroupCode | null; group_observations?: Partial<Record<GroupCode,GroupObservation>>;
  group_sync_state?: string; groups_checked_at?: string | null;
};
const PAGE_SIZE = 25;
const OFFER_GROUPS = ["billetera","verificados","conductor"] as const;
function GroupCoverage({contact}: {contact: Contact}) {
  const observations = contact.group_observations ?? {};
  const known = (Object.keys(GROUPS) as GroupCode[]).filter(g=>observations[g] !== undefined);
  const present = known.filter(g=>observations[g]?.member === true);
  const absent = known.filter(g=>observations[g]?.member === false);
  return <div className="mt-2 space-y-1 rounded-md border border-border-subtle p-2 text-xs">
    <p className="font-medium text-text-primary">Grupo de ofertas: {contact.expected_group?GROUPS[contact.expected_group]:"No elegible"}</p>
    <p className="font-medium">{GROUP_STATUS[contact.group_sync_state??"sin_cotejar"]??"Cotejo incompleto"}</p>
    <div className="flex flex-wrap items-center gap-1 text-text-secondary" aria-label="Grupos observados en WhatsApp">
      WhatsApp: {!known.length?"sin cotejo":present.length?present.map(g=><span key={g} title={new Date(observations[g]!.checked_at).toLocaleString("es-CU")}><Pill label={GROUPS[g]}/></span>):"ningún grupo confirmado presente"}
    </div>
    {absent.length>0 && <p className="text-text-secondary">Ausencia comprobada: {absent.map(g=>GROUPS[g]).join(", ")}</p>}
    {known.length<Object.keys(GROUPS).length && <p className="text-text-secondary">Sin verificar: {(Object.keys(GROUPS) as GroupCode[]).filter(g=>!observations[g]).map(g=>GROUPS[g]).join(", ")}</p>}
    {contact.groups_checked_at && <p className="text-text-secondary">Cotejo más antiguo: <time dateTime={contact.groups_checked_at}>{new Date(contact.groups_checked_at).toLocaleString("es-CU")}</time></p>}
  </div>;
}
function normalize(value: string) {
  return value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
}
function Pill({label}: {label: string}) {
  return <span className="inline-flex rounded-full border border-border-default bg-surface-2 px-2 py-0.5 text-xs font-medium text-text-primary">{label}</span>;
}
export default function TuktukLabelDirectory({projectId}: {projectId: string}) {
  const { user } = useSupabaseAuth();
  const queryClient = useQueryClient();
  const key = ["tuktuk-active-labels", projectId, user?.id];
  const directory = useQuery({
    queryKey: key, enabled: Boolean(user?.id), gcTime: 0, staleTime: 30_000, retry: false,
    refetchOnWindowFocus: false,
    queryFn: async () => {
      const {data,error} = await getSupabaseClient().rpc("admin_get_tuktuk_label_directory_v1",{pid:projectId});
      if(error) throw error;
      if(!Array.isArray(data)) throw new Error("Acceso no autorizado");
      return data as Contact[];
    },
  });
  const [search,setSearch] = useState("");
  const [selected,setSelected] = useState<Label[]>([]);
  const [sync,setSync] = useState("");
  const [offerGroup,setOfferGroup] = useState("");
  const [groupState,setGroupState] = useState("");
  const [page,setPage] = useState(0);
  const [editing,setEditing] = useState<Contact|null>(null);
  const [manual,setManual] = useState<Label[]>([]);
  const [reason,setReason] = useState("");
  const filtered = useMemo(() => (directory.data ?? []).filter(c =>
    (!search || normalize(c.display_name).includes(normalize(search)) || (c.phone ?? "").includes(search.replace(/\D/g,"") || "impossible"))
    && selected.every(label => c.labels.includes(label))
    && (!sync || c.sync_state===sync)
    && (!offerGroup || c.expected_group===offerGroup)
    && (!groupState || (c.group_sync_state??"sin_cotejar")===groupState)
  ), [directory.data,search,selected,sync,offerGroup,groupState]);
  const maxPage=Math.max(0,Math.ceil(filtered.length/PAGE_SIZE)-1);
  const currentPage=Math.min(page,maxPage);
  const mutation = useMutation({
    mutationFn: async () => {
      if(!editing?.phone || editing.sync_state==="conflicto" || reason.trim().length<5) throw new Error("Revisión requerida");
      const {error} = await getSupabaseClient().rpc("admin_set_tuktuk_label_contact_v1",{
        pid:projectId, sk:editing.subject_key,tel:editing.phone,manual,expected_revision:editing.revision,why:reason.trim(),
      });
      if(error) throw error;
    },
    onSuccess: async () => {
      toast.success("Etiquetas guardadas; cotejo de WhatsApp pendiente si cambiaron.");
      setEditing(null);
      await queryClient.invalidateQueries({queryKey:key});
    },
    onError: () => toast.error("No se guardaron los cambios. Actualiza el directorio y revisa la identidad."),
  });
  if(!user) return null;
  return <section className="min-w-0 space-y-3">
    <ModuleHeader title="Etiquetas activas" description="Directorio de Vrixora · cotejo por número con WhatsApp Web" icon={Tags} module="clientes" density="compact" appearance="premium"
      actions={<Button variant="outline" type="button" disabled={directory.isFetching} onClick={()=>void directory.refetch()}><RefreshCw className="h-4 w-4" aria-hidden="true"/> Actualizar</Button>}/>
    {directory.isPending ? <p role="status" className="p-3 text-sm">Cargando directorio…</p> :
     directory.isError ? <div role="alert"><EmptyState title="Directorio no disponible" description="No se pudo consultar la información o tu rol no tiene acceso." density="compact" appearance="premium" action={<Button onClick={()=>void directory.refetch()}>Reintentar</Button>}/></div> :
    <>
      <CompactListToolbar summary={`${filtered.length} contactos`} controls={<>
        <CompactSearchPopover appearance="premium" label="Buscar por nombre o número" placeholder="Nombre o número" value={search} onChange={v=>{setSearch(v);setPage(0);}}/>
        <CompactFiltersPopover appearance="premium" label="Filtros de etiquetas" activeCount={selected.length+Number(Boolean(sync))+Number(Boolean(offerGroup))+Number(Boolean(groupState))}
          onClear={()=>{setSelected([]);setSearch("");setSync("");setOfferGroup("");setGroupState("");setPage(0);}} alwaysClear>
        <div className="flex flex-wrap gap-2" aria-label="Filtros de etiquetas">
          {LABELS.map(label => <Button key={label} variant={selected.includes(label)?"default":"outline"} size="sm" aria-pressed={selected.includes(label)}
            onClick={()=>{setSelected(prev=>prev.includes(label)?prev.filter(x=>x!==label):[...prev,label]);setPage(0);}}>
            {label} <span className="tabular-nums text-xs">{directory.data?.filter(r=>r.labels.includes(label)).length ?? 0}</span>
          </Button>)}
        </div>
          <select className="min-h-11 min-w-0 max-w-full w-full rounded-lg border border-border-default bg-surface-1 px-3 text-sm" aria-label="Estado del cotejo de WhatsApp" value={sync} onChange={e=>{setSync(e.target.value);setPage(0);}}>
            <option value="">Todos los estados</option>
            {Object.entries(STATUS).map(([value,label])=><option key={value} value={value}>{label}</option>)}
          </select>
        <div className="mt-2 flex flex-wrap gap-2" aria-label="Escalones de ofertas">
          {OFFER_GROUPS.map(g=><Button key={g} size="sm" variant={offerGroup===g?"default":"outline"} aria-pressed={offerGroup===g} onClick={()=>{setOfferGroup(offerGroup===g?"":g);setPage(0);}}>{GROUPS[g]} <span className="tabular-nums text-xs">{directory.data?.filter(c=>c.expected_group===g).length??0}</span></Button>)}
          <select className="min-h-11 min-w-0 max-w-full w-full rounded-lg border border-border-default bg-surface-1 px-3 text-sm" aria-label="Estado de los grupos de WhatsApp" value={groupState} onChange={e=>{setGroupState(e.target.value);setPage(0);}}>
            <option value="">Todos los estados de grupo</option>
            {Object.entries(GROUP_STATUS).map(([value,label])=><option key={value} value={value}>{label}</option>)}
          </select>
        </div>
        <p className="mt-2 text-xs text-text-secondary">Pagado tiene prioridad sobre Verificado (Impulsa activo). Avisos es el único canal común; General no forma parte del cotejo. WhatsApp se coteja periódicamente; la fecha indica la última comprobación real, no una conexión en tiempo real.</p>
        </CompactFiltersPopover>
      </>}/>
      <SectionCard density="compact" appearance="premium" title="Directorio" description="Las etiquetas automáticas reflejan el estado actual de la plataforma.">
        {filtered.length===0 ? <EmptyState title="Sin coincidencias" description="Ajusta los filtros." density="compact"/> :
          <ul className="divide-y divide-border-subtle">
            {filtered.slice(currentPage*PAGE_SIZE,(currentPage+1)*PAGE_SIZE).map(c=>
              <li key={c.subject_key+":"+c.phone} className="flex flex-col gap-2 py-3 sm:flex-row sm:items-start sm:justify-between">
                <div className="min-w-0">
                  <p className="break-words text-sm font-semibold">{c.display_name}</p>
                  <p className="text-xs text-text-secondary">{c.phone? "+"+c.phone:"Sin teléfono registrado"}</p>
                  <div className="mt-2 flex flex-wrap gap-1" aria-label="Etiquetas Vrixora">
                    {c.labels.length?c.labels.map(label=><Pill key={label} label={label}/>):<span className="text-xs text-text-secondary">Sin etiquetas activas</span>}
                  </div>
                  <div className="mt-1 flex flex-wrap items-center gap-1 text-xs text-text-secondary">
                    WhatsApp: {c.whatsapp_labels===null?"sin cotejo":c.whatsapp_labels.length?c.whatsapp_labels.map(label=><Pill key={label} label={label}/>):"sin etiquetas"}
                  </div>
                  {c.driver && <GroupCoverage contact={c}/>}
                </div>
                <div className="flex flex-wrap items-center gap-2 sm:flex-col sm:items-end">
                  <span className="text-xs font-medium">{STATUS[c.sync_state]??"Estado desconocido"}</span>
                  {c.checked_at && <time dateTime={c.checked_at} className="text-xs text-text-secondary">{new Date(c.checked_at).toLocaleString("es-CU")}</time>}
                  <Button size="sm" variant="outline" disabled={!c.phone || c.sync_state==="conflicto"} aria-label={`Gestionar etiquetas de ${c.display_name}`}
                    onClick={()=>{setEditing(c);setManual(c.manual_labels);setReason("");}}>Gestionar</Button>
                </div>
              </li>)}
          </ul>}
        {maxPage>0 && <div className="flex items-center justify-between gap-2 pt-3"><Button variant="outline" disabled={currentPage===0} onClick={()=>setPage(currentPage-1)}>Anterior</Button><span className="text-xs">Página {currentPage+1} de {maxPage+1}</span><Button variant="outline" disabled={currentPage===maxPage} onClick={()=>setPage(currentPage+1)}>Siguiente</Button></div>}
      </SectionCard>
    </>}
    <Dialog open={Boolean(editing)} onOpenChange={open=>{if(!open && !mutation.isPending)setEditing(null);}}>
      <DialogContent>
        <DialogHeader><DialogTitle>Gestionar etiquetas</DialogTitle><DialogDescription>{editing?.display_name} · +{editing?.phone}</DialogDescription></DialogHeader>
        <p className="text-sm text-text-secondary">Las etiquetas automáticas no se pueden cambiar aquí. Marca o resuelve solo incidencias y hechos comprobados; Foto por archivo ausente e Incidencia de carrera abierta seguirán vigentes hasta resolverse en origen.</p>
        <div className="flex flex-wrap gap-2">
          {MANUAL.filter(label=>editing?.driver || (label!=="Foto" && label!=="Salió")).map(label=><Button key={label} variant={manual.includes(label)?"default":"outline"} aria-pressed={manual.includes(label)} onClick={()=>setManual(prev=>prev.includes(label)?prev.filter(x=>x!==label):[...prev,label])}>{label}</Button>)}
        </div>
        <label className="text-sm font-medium" htmlFor="label-reason">Motivo del cambio comprobado</label>
        <Input id="label-reason" value={reason} maxLength={300} onChange={e=>setReason(e.target.value)} placeholder="Ej. Foto de rostro verificada"/>
        <Button disabled={mutation.isPending || reason.trim().length<5} onClick={()=>mutation.mutate()}>{mutation.isPending?"Guardando…":"Guardar etiquetas"}</Button>
      </DialogContent>
    </Dialog>
  </section>;
}
