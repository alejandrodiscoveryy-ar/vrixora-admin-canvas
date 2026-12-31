import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { getSupabaseClient } from "@/lib/supabase";
import { toast } from "sonner";

type Mode = "off" | "pilot" | "enabled";
type Policy = { mode: Mode; revision: number };
const labels: Record<Mode,string> = {off:"Desactivadas",pilot:"Prueba privada",enabled:"Activas"};
const valid=(v:unknown):v is Policy=>!!v && typeof v==="object" &&
  "mode" in v && typeof v.mode==="string" && Object.hasOwn(labels,v.mode) &&
  "revision" in v && typeof v.revision==="number" && Number.isSafeInteger(v.revision) && v.revision>=0;
async function readPolicy(projectId:string,actorId:string) {
  const client=getSupabaseClient();
  const {data:session}=await client.auth.getSession();
  if(session.session?.user.id!==actorId)return null;
  const {data,error}=await client.rpc("admin_get_open_scheduled_android_policy",{p_project_id:projectId});
  if(error)throw error;
  const {data:after}=await client.auth.getSession();
  return after.session?.user.id===actorId&&valid(data)?data:null;
}
export default function MarketplaceAndroidOpenReservationsControl({projectId,actorId}:{projectId:string;actorId:string}) {
  const client=useQueryClient();
  const key=["open-scheduled-android-policy",projectId,actorId] as const;
  const policy=useQuery({queryKey:key,queryFn:()=>readPolicy(projectId,actorId),retry:false,staleTime:0,gcTime:0});
  const [editing,setEditing]=useState(false);
  const [next,setNext]=useState<Mode>("off");
  const [reason,setReason]=useState("");
  const [validated,setValidated]=useState(false);
  const save=useMutation({
    mutationFn:async({mode,revision,reason}:{mode:Mode;revision:number;reason:string})=>{
      const supabase=getSupabaseClient();
      const {data:session}=await supabase.auth.getSession();
      if(session.session?.user.id!==actorId)throw new Error("La sesión cambió");
      const {data,error}=await supabase.rpc("admin_set_open_scheduled_android_policy",{
        p_project_id:projectId,p_mode:mode,p_expected_revision:revision,p_reason:reason,
      });
      if(error)throw error;
      if(!valid(data)||data.mode!==mode)throw new Error("No se confirmó el cambio");
      return data;
    },
    onSuccess:async(data)=>{client.setQueryData(key,data);setEditing(false);setReason("");setValidated(false);
      await client.invalidateQueries({queryKey:key});toast.success("Reservas abiertas Android: "+labels[data.mode]);},
    onError:()=>{void client.invalidateQueries({queryKey:key});toast.error("No se confirmó el cambio. Revisa el estado antes de reintentar.");},
  });
  if(!policy.data || policy.isError)return null;
  const current=policy.data;
  return <section className="rounded-xl border border-border/60 px-3 py-2 text-sm admin-graphite-panel" aria-label="Reservas abiertas Android">
    <div className="flex flex-wrap items-center justify-between gap-2"><div className="flex items-center gap-2">
      <span className="font-medium">Reservas abiertas · Android</span><span className="text-xs text-muted-foreground">{labels[current.mode]}</span>
    </div><Button type="button" size="sm" variant="outline" disabled={save.isPending} onClick={()=>{
      setNext(current.mode);setReason("");setValidated(false);setEditing(!editing);
    }}>{editing?"Cerrar":"Configurar"}</Button></div>
    {editing?<div className="mt-2 grid gap-2">
      <Label htmlFor="open-android-mode">Disponibilidad</Label>
      <select id="open-android-mode" className="w-full rounded-md border border-input bg-background p-2" value={next}
        onChange={e=>{setNext(e.target.value as Mode);setValidated(false);}} disabled={save.isPending}>
        <option value="off">Desactivadas</option><option value="pilot">Prueba privada (conductores piloto autorizados)</option>
        <option value="enabled" disabled={current.mode==="off"}>Activas (conductores compatibles)</option></select>
      <p className="text-xs text-muted-foreground">No modifica reservas directas, WebApp, comisiones ni avisos. En prueba, solo las cuentas piloto ya autorizadas. Desactivar no cancela reservas aceptadas.</p>
      {next==="enabled"&&current.mode!=="enabled"?<label className="flex gap-2 text-xs"><input type="checkbox" checked={validated}
        onChange={e=>setValidated(e.target.checked)}/>Confirmo que la misma compilación Android superó la prueba privada.</label>:null}
      <Label htmlFor="open-android-reason">Motivo del cambio</Label>
      <Input id="open-android-reason" maxLength={240} value={reason} onChange={e=>setReason(e.target.value)} disabled={save.isPending}/>
      <Button type="button" size="sm" disabled={save.isPending||policy.isFetching||next===current.mode||reason.trim().length<3||
        (next==="enabled"&&!validated)} onClick={()=>save.mutate({mode:next,revision:current.revision,reason:reason.trim()})}>
        {save.isPending?"Guardando…":"Guardar cambio"}</Button>
    </div>:null}
  </section>;
}
