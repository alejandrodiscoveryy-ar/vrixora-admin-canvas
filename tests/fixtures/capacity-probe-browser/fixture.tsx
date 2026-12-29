import React from "react";
import { createRoot } from "react-dom/client";
import CapacityProbePanel from "@/features/admin/CapacityProbePanel";
import { PROBE_PROJECT } from "@/lib/tuktuk-bounded-read-probe";
import "@/styles.css";
createRoot(document.getElementById("root")!).render(
  <main className="mx-auto min-w-0 max-w-[1228px] p-3">
    <CapacityProbePanel projectId={PROBE_PROJECT} />
  </main>,
);
