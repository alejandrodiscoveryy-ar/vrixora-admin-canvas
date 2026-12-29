import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { Copy, Search } from "lucide-react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { useSupabaseAuth } from "@/lib/supabase-auth";
import {
  dispatchReferencesBuildEnabled, readDispatchReferenceReadiness, readDispatchReference,
  lookupDispatchReference, normalizeDispatchReference, type DispatchEntityKind,
  type DispatchReferenceMatch,
} from "@/lib/marketplace-dispatch-reference";

export function useDispatchReferenceReady(projectId: string, enabled = true) {
  const { user, loading } = useSupabaseAuth();
  const actor = user?.id ?? null;
  const authorized = enabled && dispatchReferencesBuildEnabled && !loading && !!actor;
  const ready = useQuery({
    queryKey: ["marketplace-dispatch-reference-ready", projectId, actor],
    queryFn: () => readDispatchReferenceReadiness(projectId, actor),
    enabled: authorized, retry: false, staleTime: 30_000, gcTime: 30_000,
    refetchOnWindowFocus: true,
  });
  return authorized && ready.data === true && !ready.isError;
}

/** Only mounted for the selected record or a small pending list, not fleet-wide polling. */
export function MarketplaceDispatchReference({ projectId, kind, id, enabled = true }: {
  projectId: string; kind: DispatchEntityKind; id: string; enabled?: boolean;
}) {
  const { user } = useSupabaseAuth();
  const ready = useDispatchReferenceReady(projectId, enabled);
  const reference = useQuery({
    queryKey: ["marketplace-dispatch-reference", projectId, user?.id, kind, id],
    queryFn: () => readDispatchReference(projectId, kind, id),
    enabled: ready && !!id, retry: false, staleTime: 60_000, gcTime: 60_000,
    refetchOnWindowFocus: false,
  });
  if (!ready) return null;
  if (reference.isLoading) return <span className="text-[11px] text-muted-foreground">Consultando referencia de servicio…</span>;
  if (reference.isError || !reference.data) return <span className="text-[11px] text-amber-200" role="status">Referencia de servicio no disponible</span>;
  return <span data-testid="dispatch-reference" className="inline-flex max-w-full items-center gap-1.5 rounded-lg border border-cyan-400/25 bg-cyan-500/[0.08] px-2 py-1 text-xs font-semibold text-cyan-100">
    <span>Servicio <strong className="font-mono tracking-wide">{reference.data}</strong></span>
    <button type="button" aria-label="Copiar referencia del servicio" className="rounded p-1 hover:bg-cyan-400/15"
      onClick={async (event) => {
        event.stopPropagation();
        try { await navigator.clipboard.writeText(reference.data!); toast.success("Referencia copiada."); }
        catch { toast.error("No se pudo copiar. Selecciona el código y cópialo."); }
      }}><Copy className="h-3.5 w-3.5" /></button>
  </span>;
}

const kindLabels: Record<DispatchEntityKind, string> = {
  quote: "Cotización", open_offer: "Oferta programada", assignment: "Reserva", request: "Solicitud", job: "Carrera",
};

export function MarketplaceDispatchReferenceSearch({ projectId, enabled = true, compact = false, onOpenJob, onPending }: {
  projectId: string; enabled?: boolean; compact?: boolean; onOpenJob: (jobId: string) => void;
  onPending?: (match: DispatchReferenceMatch) => void;
}) {
  const ready = useDispatchReferenceReady(projectId, enabled);
  const [open, setOpen] = useState(false);
  const [value, setValue] = useState("");
  const [result, setResult] = useState<DispatchReferenceMatch | null>(null);
  const [failure, setFailure] = useState("");
  const [busy, setBusy] = useState(false);
  if (!ready) return null;
  const code = normalizeDispatchReference(value);
  const run = async () => {
    if (!code || busy) return;
    setBusy(true); setFailure(""); setResult(null);
    try {
      const match = await lookupDispatchReference(projectId, code);
      if (!match) { setFailure("No se encontró una referencia de servicio en este proyecto."); return; }
      setResult(match);
    } catch { setFailure("No se pudo verificar la referencia. Reintenta."); }
    finally { setBusy(false); }
  };
  return <Popover open={open} onOpenChange={setOpen}>
    <PopoverTrigger asChild>
      <Button type="button" variant="outline" size="sm" aria-label="Buscar referencia de servicio" title="Buscar referencia de servicio" className={compact ? "min-h-11 min-w-11 shrink-0 gap-1.5 px-2 sm:min-h-9 sm:min-w-9" : "min-h-11 shrink-0 gap-1.5 px-2.5 sm:min-h-9"}>
        <Search className="size-4" aria-hidden="true" /> <span className={compact ? "hidden sm:inline" : undefined}>Referencia</span>
      </Button>
    </PopoverTrigger>
    <PopoverContent align="end" collisionPadding={12} className="w-72 max-w-[calc(100vw-1.5rem)] space-y-2 p-3">
      <section aria-label="Buscar referencia de servicio" className="space-y-2">
        <label htmlFor="dispatch-reference-search" className="text-sm font-semibold">Buscar por referencia de servicio</label>
        <form className="flex items-center gap-1.5" onSubmit={(event) => { event.preventDefault(); void run(); }}>
          <Input id="dispatch-reference-search" className="min-w-0 flex-1 font-mono" autoComplete="off"
            placeholder="Ej. YO TUK-ABCDE" value={value} disabled={busy} maxLength={24}
            onChange={(event) => { setValue(event.target.value); setResult(null); setFailure(""); }} />
          <Button type="submit" variant="outline" disabled={!code || busy} className="min-h-11 shrink-0 px-2" aria-label="Buscar"><Search className="size-4" aria-hidden="true"/></Button>
        </form>
        {failure ? <p role="alert" className="text-xs text-amber-200">{failure}</p> : null}
        {result ? <div className="flex flex-wrap items-center justify-between gap-2 text-xs">
          <span><strong className="font-mono text-cyan-100">{result.reference}</strong> · {kindLabels[result.entity_kind]}{result.job_id ? " con carrera" : " aún sin carrera vinculada"}</span>
          {result.job_id ? <Button type="button" size="sm" onClick={() => { setOpen(false); onOpenJob(result.job_id!); }}>Ver carrera</Button>
            : onPending ? <Button type="button" size="sm" variant="outline" onClick={() => { setOpen(false); onPending(result); }}>Ver en Atención al cliente</Button> : null}
        </div> : null}
        <p className="text-[11px] text-muted-foreground">El código identifica el servicio; no acepta carreras ni sustituye la validación del conductor.</p>
      </section>
    </PopoverContent>
  </Popover>;
}
