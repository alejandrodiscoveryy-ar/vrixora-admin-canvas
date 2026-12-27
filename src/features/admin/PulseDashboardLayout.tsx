import type { ReactNode, CSSProperties } from "react";
import { Activity, BarChart3, Banknote } from "lucide-react";
import { premiumSurface } from "@/components/admin/density";
import { cn } from "@/lib/utils";

const BLOCKS = {
  operation: {
    id: "pulse-now-heading", title: "Operación ahora",
    accent: "var(--module-resumen)", symbol: "border-[var(--module-resumen-border)] bg-[var(--module-resumen-surface)] text-[var(--module-resumen-foreground)]",
    Icon: Activity,
  },
  activity: {
    id: "pulse-activity-heading", title: "Actividad del negocio",
    accent: "var(--module-planes)", symbol: "border-[var(--module-planes-border)] bg-[var(--module-planes-surface)] text-[var(--module-planes-foreground)]",
    Icon: BarChart3,
  },
  finance: {
    id: "pulse-finance-heading", title: "Resultado económico",
    accent: "var(--semantic-success)", symbol: "border-[var(--semantic-success-border)] bg-[var(--semantic-success-surface)] text-[var(--semantic-success-foreground)]",
    Icon: Banknote,
  },
} as const;

export const PULSE_KPI_GRID = "grid min-w-0 grid-cols-1 gap-2 @[280px]/block:grid-cols-2 @[600px]/block:grid-cols-4";

/** Three executive regions: a wide operational group, a narrower period group,
 * then full-width finance. Actual container width accounts for the sidebar. */
export function PulseDashboardLayout({ children }: { children: ReactNode }) {
  return <div className="@container/dashboard min-w-0">
    <div data-pulse-dashboard className="grid min-w-0 grid-cols-1 items-start gap-3 @[1000px]/dashboard:grid-cols-[minmax(0,1.65fr)_minmax(0,1fr)]">
      {children}
    </div>
  </div>;
}

export function PulseBlock({ kind, context, actions, children }: {
  kind: keyof typeof BLOCKS;
  context: ReactNode;
  actions?: ReactNode;
  children: ReactNode;
}) {
  const { id, title, accent, symbol, Icon } = BLOCKS[kind];
  return (
    <section data-pulse-block={kind} aria-labelledby={id}
      className={cn("@container/block relative min-w-0 space-y-2 overflow-hidden rounded-[var(--radius-card)] border border-l-2 p-3", premiumSurface,
        "border-l-[var(--pulse-block-accent)]",
        kind === "finance" && "@[1000px]/dashboard:col-span-2")}
      style={{ "--pulse-block-accent": accent } as CSSProperties}>
      <header className="flex min-w-0 flex-wrap items-center justify-between gap-2">
        <div className="flex min-w-0 items-center gap-2">
          <span aria-hidden="true" className={cn("flex size-8 shrink-0 items-center justify-center rounded-[var(--radius-control)] border", symbol)}>
            <Icon className="size-4" />
          </span>
          <div className="min-w-0">
            <h3 id={id} className="text-[15px] font-semibold leading-tight text-text-primary">{title}</h3>
            <p className="text-xs leading-tight text-text-secondary">{context}</p>
          </div>
        </div>
        {actions}
      </header>
      {children}
    </section>
  );
}
