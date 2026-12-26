import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import Vehicle from "@/features/admin/MarketplaceVehicleComfortReview";
import Pricing from "@/features/admin/MarketplaceComfortPricingPanel";
import "@/styles.css";

const params = new URLSearchParams(window.location.search);
const canManage = params.get("role") !== "read";
const evidence = params.get("evidence") !== "missing";
if (params.get("theme") === "dark") document.documentElement.classList.add("dark");
createRoot(document.getElementById("root")!).render(
  <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
    <main className="mx-auto max-w-4xl space-y-5 p-3">
      <h1>Fixture aislada · controles de Confort</h1>
      <Vehicle projectId="fixture" vehicleId="car-1" canManage={canManage}
        brand="Auto de prueba" model="Modelo visual" year={evidence ? 2020 : null} photoUrl={evidence ? "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='320' height='200'%3E%3Crect width='320' height='200' fill='gray'/%3E%3C/svg%3E" : null}
        photoAssetId={evidence ? "00000000-0000-4000-8000-000000000123" : null}
        driverUserId="00000000-0000-4000-8000-000000000124" />
      <Pricing projectId="fixture" canManage={canManage} exchangeRate={400} />
    </main>
  </QueryClientProvider>
);
