import { cn } from "@/lib/utils";
import { CompactListToolbar, CompactSearchPopover, CompactFiltersPopover } from "./CompactListToolbar";
import { compactToolbarControls, compactToolbarSurface, embeddedToolbarSurface, premiumSurface, type AdminAppearance, type AdminDensity } from "./density";

export interface FilterToolbarProps {
  searchValue?: string;
  onSearchChange?: (value: string) => void;
  searchPlaceholder?: string;
  children?: React.ReactNode;
  actions?: React.ReactNode;
  onReset?: () => void;
  showReset?: boolean;
  activeFilterCount?: number;
  resultCount?: number;
  className?: string;
  density?: AdminDensity;
  embedded?: boolean;
  appearance?: AdminAppearance;
}

export function FilterToolbar({
  searchValue,
  onSearchChange,
  searchPlaceholder = "Buscar registros...",
  children,
  actions,
  onReset,
  showReset = false,
  activeFilterCount = 0,
  resultCount,
  className,
  density = "comfortable",
  embedded = false,
  appearance = "standard",
}: FilterToolbarProps) {
  return (
    <div
      data-density={density}
      data-appearance={appearance === "premium" ? "premium" : undefined}
      className={cn(
        density === "compact"
          ? cn(compactToolbarSurface, compactToolbarControls)
          : "rounded-[var(--radius-card)] border border-border-subtle bg-surface-1 p-2 shadow-[var(--shadow-xs)]",
        appearance === "premium" && !embedded && premiumSurface,
        embedded && embeddedToolbarSurface,
        className,
      )}
    >
      <CompactListToolbar
        summary={resultCount !== undefined ? `${resultCount} ${resultCount === 1 ? "resultado" : "resultados"}` : undefined}
        controls={<>
          {onSearchChange !== undefined && <CompactSearchPopover value={searchValue ?? ""} onChange={onSearchChange} label={searchPlaceholder} appearance={appearance}/>}
          {(children || (showReset && onReset)) && <CompactFiltersPopover appearance={appearance} activeCount={activeFilterCount} onClear={showReset ? onReset : undefined} alwaysClear={showReset}>{children}</CompactFiltersPopover>}
        </>}
        actions={actions}
      />
    </div>
  );
}
