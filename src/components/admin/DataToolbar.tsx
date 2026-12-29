import { cn } from "@/lib/utils";
import { CompactListToolbar, CompactSearchPopover, CompactFiltersPopover } from "./CompactListToolbar";
import { compactToolbarControls, compactToolbarSurface, embeddedToolbarSurface, type AdminAppearance, type AdminDensity } from "./density";

export function DataToolbar({
  searchValue,
  onSearchChange,
  searchPlaceholder = "Buscar registros...",
  resultCount,
  activeFilterCount = 0,
  filters,
  actions,
  onReset,
  className,
  density = "comfortable",
  embedded = false,
  appearance = "standard",
}: {
  searchValue?: string;
  onSearchChange?: (value: string) => void;
  searchPlaceholder?: string;
  resultCount?: number;
  activeFilterCount?: number;
  filters?: React.ReactNode;
  actions?: React.ReactNode;
  onReset?: () => void;
  className?: string;
  density?: AdminDensity;
  embedded?: boolean;
  appearance?: AdminAppearance;
}) {
  return (
    <div
      data-density={density}
      className={cn(
        density === "compact"
          ? cn(compactToolbarSurface, compactToolbarControls)
          : "rounded-[var(--radius-card)] border border-border-subtle bg-surface-1 p-3 shadow-[var(--shadow-xs)] sm:p-4",
        embedded && embeddedToolbarSurface,
        className,
      )}
    >
      <CompactListToolbar
        summary={resultCount !== undefined ? `${resultCount} ${resultCount === 1 ? "resultado" : "resultados"}` : undefined}
        controls={<>
          {onSearchChange && <CompactSearchPopover value={searchValue ?? ""} onChange={onSearchChange} label={searchPlaceholder} appearance={appearance}/>}
          {(filters || (onReset && activeFilterCount > 0)) && <CompactFiltersPopover appearance={appearance} activeCount={activeFilterCount} onClear={onReset} alwaysClear>{filters}</CompactFiltersPopover>}
        </>}
        actions={actions}
      />
    </div>
  );
}
