import React, { useState } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { createRootRoute, createRoute, createRouter, RouterProvider, createMemoryHistory, Outlet } from "@tanstack/react-router";
import MarketplacePulseDecisions from "@/features/admin/MarketplacePulseDecisions";
import MarketplaceFleetPulse from "@/features/admin/MarketplaceFleetPulse";
import { MetricCard } from "@/components/admin/MetricCard";
import { PULSE_KPI_GRID } from "@/features/admin/PulseDashboardLayout";
import { calls } from "./stub";
import "@/styles.css";

const limited = new URLSearchParams(location.search).has("limited");
const overview = { driversTotal: 25, driversActive: 20, driversTrialActive: 8, driversPostTrialActive: 12, jobsPublished: 3, jobsActive: 2, jobsIncidentOpen: 1 };
const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
const route = createRootRoute({ component: Outlet });
const pulseRoute = createRoute({
  getParentRoute: () => route,
  path: "/admin/proyectos/$id/$section",
  validateSearch: (s: Record<string, unknown>) => ({ vista: s.vista ?? "resumen", estadoRecarga: s.estadoRecarga }),
  component: () => {
    const [selectedDriver, setSelectedDriver] = useState("");
    return <main className="mx-auto min-w-0 p-3" style={{maxWidth:"1228px"}}>
      <h2 className="mb-3 text-xl font-semibold">Pulso operativo</h2>
      <MarketplacePulseDecisions projectId="fixture-project" overview={overview as any} overviewError={false}
        canPayments={!limited} canManagePayments={!limited} canAnalytics={!limited} canCustomers={!limited}
        operationExtras={<>
          <MarketplaceFleetPulse projectId="fixture-project" enabled onOpenDriver={setSelectedDriver} />
          <details className="group border-t border-border-default pt-2">
            <summary>Ver más: perfiles y promociones</summary>
            <div className={PULSE_KPI_GRID}>
              {[
                ["Conductores", overview.driversTotal], ["Activos", overview.driversActive],
                ["En promoción", overview.driversTrialActive], ["Post-promoción activos", overview.driversPostTrialActive],
              ].map(([label,value]) => <MetricCard key={String(label)} label={String(label)} value={value} density="compact" appearance="premium" layout="pulse" />)}
            </div>
          </details>
        </>}
      />
      <output data-testid="selected-driver" className="sr-only">{selectedDriver}</output>
    </main>;
  },
});
const router = createRouter({
  routeTree: route.addChildren([pulseRoute]),
  history: createMemoryHistory({ initialEntries: ["/admin/proyectos/fixture-project/trabajos?vista=resumen"] }),
});
Object.assign(window, { __pulseFixture: { calls, getSearch: () => router.state.location.search } });
createRoot(document.getElementById("root")!).render(<QueryClientProvider client={client}><RouterProvider router={router} /></QueryClientProvider>);
