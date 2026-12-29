import type { ReactNode } from "react";
import { BriefcaseBusiness, Filter, Loader2, Trash2 } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { FilterSelect } from "@/features/admin/MarketplaceListPrimitives";
import { cn } from "@/lib/utils";

type Option = { value: string; label: string };

export function MarketplaceJobsToolbar({
  total, loading, published, active, incidents, reference,
  status, service, statusOptions, serviceOptions, onStatusChange, onServiceChange,
  onDeleteTests, deleting = false,
}: {
  total: number; loading: boolean; published: number | null; active: number | null;
  incidents: number | null; reference?: ReactNode;
  status: string; service: string; statusOptions: Option[]; serviceOptions: Option[];
  onStatusChange: (value: string) => void; onServiceChange: (value: string) => void;
  onDeleteTests?: () => void; deleting?: boolean;
}) {
  const filters = Number(Boolean(status)) + Number(Boolean(service));
  return (
    <div data-testid="jobs-compact-toolbar" className="mb-2 flex min-h-11 min-w-0 items-center justify-between gap-1.5 border-b border-border-subtle pb-1.5">
      <span aria-live="polite" className="flex min-w-0 items-center gap-1.5 text-xs font-semibold text-foreground sm:text-sm">
        <BriefcaseBusiness aria-hidden="true" className="size-4 shrink-0 text-emerald-300"/>
        <span className="truncate">{loading ? "Consultando…" : `${total} ${total === 1 ? "trabajo" : "trabajos"}`}</span>
        {(active ?? 0) > 0 && <span title={`${active} activos`} aria-label={`${active} activos`} className="shrink-0 rounded-full bg-cyan-500/10 px-1.5 text-[10px] text-cyan-200">{active}</span>}
        {(incidents ?? 0) > 0 && <span title={`${incidents} incidencias`} aria-label={`${incidents} incidencias`} className="shrink-0 rounded-full bg-rose-500/10 px-1.5 text-[10px] text-rose-200">{incidents}</span>}
      </span>
      <div className="flex shrink-0 items-center gap-1">
        {reference}
        <Popover>
          <PopoverTrigger asChild>
            <Button type="button" variant="outline" size="sm" aria-label="Filtros de trabajos" title="Filtros y resumen de trabajos"
              className={cn("relative min-h-11 min-w-11 gap-1.5 px-2 sm:min-h-9 sm:min-w-9", filters > 0 && "border-cyan-400/40 text-cyan-200")}>
              <Filter className="size-4" aria-hidden="true" /><span className="hidden sm:inline">Filtros</span>
              {filters > 0 && <span className="absolute -right-0.5 -top-0.5 grid size-4 place-items-center rounded-full bg-primary text-[10px] font-semibold text-primary-foreground" aria-label={`${filters} filtros activos`}>{filters}</span>}
            </Button>
          </PopoverTrigger>
          <PopoverContent align="end" collisionPadding={12} className="w-72 max-w-[calc(100vw-1.5rem)] space-y-3 p-3">
            <section aria-label="Filtros y resumen de trabajos" className="space-y-3">
              <div className="grid grid-cols-3 gap-1.5 text-center text-[10px] text-muted-foreground">
                {[
                  ["Publicados", published],
                  ["Activos", active],
                  ["Incidencias", incidents],
                ].map(([name, count]) => (
                  <div key={name} className="min-w-0 rounded-md bg-surface-2 px-1 py-1.5">
                    <span className="block truncate">{name}</span>
                    <strong className="block text-sm tabular-nums text-foreground">{count ?? "—"}</strong>
                  </div>
                ))}
              </div>
              <FilterSelect appearance="premium" labelText="Estado" value={status} onChange={onStatusChange}>
                <option value="">Todos los estados</option>
                {statusOptions.map((item) => <option key={item.value} value={item.value}>{item.label}</option>)}
              </FilterSelect>
              <FilterSelect appearance="premium" labelText="Servicio" value={service} onChange={onServiceChange}>
                <option value="">Todos los servicios</option>
                {serviceOptions.map((item) => <option key={item.value} value={item.value}>{item.label}</option>)}
              </FilterSelect>
              {filters > 0 && <Button type="button" variant="ghost" size="sm" className="min-h-11" onClick={() => { onStatusChange(""); onServiceChange(""); }}>Limpiar filtros</Button>}
              {onDeleteTests && (
                <div className="border-t border-border-subtle pt-2">
                  <Button type="button" size="sm" variant="outline" className="min-h-11 w-full border-rose-400/30 text-rose-300 hover:text-rose-200" disabled={deleting} onClick={onDeleteTests}>
                    {deleting ? <Loader2 className="mr-1.5 size-4 animate-spin" /> : <Trash2 className="mr-1.5 size-4" />}
                    Borrar pruebas
                  </Button>
                </div>
              )}
            </section>
          </PopoverContent>
        </Popover>
      </div>
    </div>
  );
}
