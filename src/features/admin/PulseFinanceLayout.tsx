import type { ReactNode } from "react";

/** Keep the two accounting concepts visibly separate without reserving half a
 * desktop row for a single small recharge number. Container width, not viewport
 * width, accounts for the expanded Admin sidebar and narrow desktop windows. */
export default function PulseFinanceLayout({ commissions, topups, topupNote }: {
  commissions: ReactNode;
  topups: ReactNode;
  topupNote: ReactNode;
}) {
  return (
    <div className="@container/finance min-w-0" data-pulse-finance-layout>
      <div className="grid min-w-0 items-start gap-2 @[850px]/finance:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]">
        <section aria-label="Comisiones de carreras" className="min-w-0 space-y-1.5">
          <h4 className="flex items-center gap-1.5 text-[13px] font-semibold text-text-primary before:size-1.5 before:rounded-full before:bg-[var(--semantic-success)]">Ingresos por comisión</h4>
          <div data-finance-commissions className="grid min-w-0 grid-cols-1 gap-1.5 @[300px]/finance:grid-cols-2 @[550px]/finance:grid-cols-3">
            {commissions}
          </div>
        </section>
        <section aria-label="Recargas de billetera" className="min-w-0 space-y-1.5">
          <h4 className="flex flex-wrap items-center gap-1.5 text-[13px] font-semibold text-text-primary before:size-1.5 before:rounded-full before:bg-[var(--module-planes)]">Recargas de billetera <span className="text-xs font-normal text-text-secondary">· saldo aportado</span></h4>
          <div data-finance-topups className="grid min-w-0 grid-cols-1 gap-1.5 @[300px]/finance:grid-cols-2 @[550px]/finance:grid-cols-3 @[850px]/finance:grid-cols-2">
            {topups}
            <div className="col-span-full self-center text-xs leading-tight text-text-secondary @[550px]/finance:col-span-1 @[850px]/finance:col-span-full">
              {topupNote}
            </div>
          </div>
        </section>
      </div>
    </div>
  );
}
