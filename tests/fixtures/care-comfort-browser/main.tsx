import React from "react";
import "@/styles.css";
import { createRoot } from "react-dom/client";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { Toaster } from "sonner";
import MarketplaceCustomerCareWorkspace from "@/features/admin/MarketplaceCustomerCareWorkspace";
const q = new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } });
createRoot(document.getElementById("root")!).render(
  <QueryClientProvider client={q}>
    <MarketplaceCustomerCareWorkspace projectId="00000000-0000-4000-8000-000000000001"
      canManageContact={false} canViewCustomers canManageMarketplace canRegisterCustomers
      onOpenCustomer={() => {}} onOpenJob={() => {}} />
    <Toaster />
  </QueryClientProvider>,
);
