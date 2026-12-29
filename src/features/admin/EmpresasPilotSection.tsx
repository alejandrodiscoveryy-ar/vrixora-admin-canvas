import { useState } from "react";
import { RotateCcw } from "lucide-react";
import { Button } from "@/components/ui/button";
import demoDocument from "./empresas-pilot/demo.html?raw";

/**
 * Isolated review only. The embedded document has an opaque origin and
 * a deny-by-default CSP; it contains fictional orders, not operational APIs.
 */
export default function EmpresasPilotSection() {
  const [revision, setRevision] = useState(0);
  return (
    <section className="min-w-0 space-y-2" aria-label="Empresas · piloto de logística">
      <iframe
        key={revision}
        title="TukTuk Empresas - demostración interactiva"
        sandbox="allow-scripts allow-forms allow-downloads"
        referrerPolicy="no-referrer"
        srcDoc={demoDocument}
        className="block min-h-[65dvh] w-full rounded-xl border border-border/60 bg-[#101012]"
        style={{ height: "calc(100dvh - 124px)" }}
      />
      <div className="flex justify-end">
        <Button type="button" variant="ghost" size="sm" onClick={() => setRevision((n) => n + 1)}>
          <RotateCcw className="size-4" /> Reiniciar demostración
        </Button>
      </div>
    </section>
  );
}
