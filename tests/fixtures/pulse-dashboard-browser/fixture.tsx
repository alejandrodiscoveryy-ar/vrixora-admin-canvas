import React, { useState } from "react";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { createRootRoute, createRoute, createRouter, RouterProvider, createMemoryHistory, Outlet, useRouterState } from "@tanstack/react-router";
import MarketplacePulseDecisions, { PulseMetricLink } from "@/features/admin/MarketplacePulseDecisions";
import { readPulseDestinationFilters, usePulseRouteFilter } from "@/lib/marketplace-pulse-navigation";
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
  validateSearch: (s: Record<string, unknown>) => s,
  component: () => {
    const [selectedDriver, setSelectedDriver] = useState("");
    const location = useRouterState({select:s=>s.location});
    const search = location.search as Record<string, unknown>;
    const df = readPulseDestinationFilters(String(search.vista ?? "resumen"), search);
    const [jobFilter] = usePulseRouteFilter(location.href, df.jobs, "");
    const [driverFilter] = usePulseRouteFilter(location.href, df.drivers, "");
    const [walletFilter] = usePulseRouteFilter(location.href, df.wallets, "has_available");
    const [incidentFilter] = usePulseRouteFilter(location.href, df.incidents, "open");
    const [customerSort] = usePulseRouteFilter(location.href, df.customers, "points_desc");
    return <main className="mx-auto min-w-0 p-3" style={{maxWidth:"1228px"}}>
      <h2 className="mb-3 text-xl font-semibold">Pulso operativo</h2>
      <MarketplacePulseDecisions projectId="fixture-project" overview={overview as any} overviewError={false}
        canPayments={!limited} canManagePayments={!limited} canAnalytics={!limited} canCustomers={!limited} canCommercial={!limited}
        operationExtras={<>
          <MarketplaceFleetPulse projectId="fixture-project" enabled onOpenDriver={setSelectedDriver} />
          <section aria-label="Perfiles y promociones" className="border-t border-border-default pt-2">
            <h4>Perfiles y promociones</h4>
            <div className={PULSE_KPI_GRID}>
              {([
                ["Perfiles registrados", overview.driversTotal, "all"], ["Perfiles habilitados", overview.driversActive, "active"],
                ["En promoción", overview.driversTrialActive, "active"], ["Activos post-promoción", overview.driversPostTrialActive, "active"],
              ] as const).map(([label,value,filter]) =>
                <PulseMetricLink key={label} projectId="fixture-project" vista="conductores" label={label} estadoConductor={filter} destinationLabel={filter==="active"?"conductores activos":"conductores"}>
                  <MetricCard label={label} value={value} density="compact" appearance="premium" layout="pulse" />
                </PulseMetricLink>)}
            </div>
          </section>
        </>}
      />
      <output data-testid="selected-driver" className="sr-only">{selectedDriver}</output>
      <output data-testid="destination-filters" className="sr-only">{JSON.stringify({jobFilter,driverFilter,walletFilter,incidentFilter,customerSort})}</output>
    </main>;
  },
});
const router = createRouter({
  routeTree: route.addChildren([pulseRoute]),
  history: createMemoryHistory({ initialEntries: ["/admin/proyectos/fixture-project/trabajos?vista=resumen"] }),
});
Object.assign(window, { __pulseFixture: { calls, getSearch: () => router.state.location.search, getPath: () => router.state.location.pathname } });
createRoot(document.getElementById("root")!).render(<QueryClientProvider client={client}><RouterProvider router={router} /></QueryClientProvider>);
