import type { ReactNode } from "react";
import { useId, useState } from "react";
import { Filter, Search, X } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { cn } from "@/lib/utils";
import { premiumControlSurface, type AdminAppearance } from "./density";

const triggerClass = "relative min-h-11 min-w-11 shrink-0 gap-1.5 px-2 sm:min-h-9 sm:min-w-9";
const panelClass = "w-72 max-w-[calc(100vw-1.5rem)] max-h-[var(--radix-popover-content-available-height)] overflow-y-auto p-3 space-y-2";

/** The list remains the main content; controls share one compact row. */
export function CompactListToolbar({summary, controls, actions, className}: {
  summary?: ReactNode; controls?: ReactNode; actions?: ReactNode; className?: string;
}) {
  return <div data-testid="admin-compact-list-toolbar" className={cn("admin-compact-list-toolbar flex min-h-11 min-w-0 items-center justify-between gap-1.5 border-b border-border-subtle pb-1.5", className)}>
    {summary !== undefined ? <div aria-live="polite" className="min-w-0 flex-1 truncate text-xs font-semibold text-foreground sm:text-sm">{summary}</div> : <span className="min-w-0 flex-1" aria-hidden="true"/>}
    <div className="flex shrink-0 items-center gap-1">{controls}{actions}</div>
  </div>;
}

export function CompactSearchPopover({value, onChange, label, placeholder = label, appearance = "standard"}: {
  value: string; onChange: (value: string) => void; label: string; placeholder?: string; appearance?: AdminAppearance;
}) {
  const [open, setOpen] = useState(false);
  const id = useId();
  return <Popover open={open} onOpenChange={setOpen}>
    <PopoverTrigger asChild>
      <Button type="button" variant="outline" size="sm" aria-label={label} title={label}
        data-search-active={Boolean(value.trim())}
        className={cn(triggerClass, appearance === "premium" && premiumControlSurface, value.trim() && "border-cyan-400/40 text-cyan-200")}>
        <Search aria-hidden="true" className="size-4"/><span className="admin-compact-control-label">Buscar</span>
        {value.trim() && <span className="absolute right-1 top-1 size-1.5 rounded-full bg-primary" aria-label="Búsqueda activa"/>}
      </Button>
    </PopoverTrigger>
    <PopoverContent align="end" collisionPadding={12} className={panelClass}>
      <section aria-label="Buscar registros" className="space-y-2">
        <label htmlFor={id} className="block text-sm font-medium">{label}</label>
        <div className="flex items-center gap-1.5">
          <Input id={id} aria-label={label} value={value} onChange={e=>onChange(e.target.value)} placeholder={placeholder}
            className={cn("min-h-11 min-w-0 flex-1", appearance === "premium" && premiumControlSurface)} autoComplete="off"
            onKeyDown={e=>{if(e.key==="Enter"){e.preventDefault();setOpen(false);}}}/>
          {value && <Button type="button" variant="ghost" size="icon" className="min-h-11 shrink-0" aria-label="Limpiar búsqueda" onClick={()=>onChange("")}><X className="size-4"/></Button>}
        </div>
      </section>
    </PopoverContent>
  </Popover>;
}

export function CompactFiltersPopover({children, activeCount = 0, onClear, appearance = "standard", label = "Filtros", alwaysClear = false}: {
  children?: ReactNode; activeCount?: number; onClear?: () => void; appearance?: AdminAppearance; label?: string; alwaysClear?: boolean;
}) {
  return <Popover>
    <PopoverTrigger asChild>
      <Button type="button" variant="outline" size="sm" aria-label={label} title={label}
        data-filter-count={activeCount}
        className={cn(triggerClass, appearance === "premium" && premiumControlSurface, activeCount > 0 && "border-cyan-400/40 text-cyan-200")}>
        <Filter aria-hidden="true" className="size-4"/><span className="admin-compact-control-label">Filtros</span>
        {activeCount > 0 && <span className="absolute -right-0.5 -top-0.5 grid min-w-4 place-items-center rounded-full bg-primary px-0.5 text-[10px] font-semibold text-primary-foreground" aria-label={`${activeCount} filtros activos`}>{activeCount}</span>}
      </Button>
    </PopoverTrigger>
    <PopoverContent align="end" collisionPadding={12} className={panelClass}>
      <section aria-label={label} className="space-y-2">
        <h3 className="text-sm font-semibold">{label}</h3>
        <div className="grid min-w-0 gap-2 [&>*]:min-w-0">{children}</div>
        {onClear && (alwaysClear || activeCount > 0) && <Button type="button" variant="ghost" size="sm" className="min-h-11" onClick={onClear}>Limpiar filtros</Button>}
      </section>
    </PopoverContent>
  </Popover>;
}
