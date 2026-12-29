import { useState } from "react";
import { Building2, RotateCcw, ShieldCheck } from "lucide-react";
import { Button } from "@/components/ui/button";
import demoDocument from "./empresas-pilot/demo.html?raw";

/**
 * Isolated review only. The embedded document has an opaque origin and
 * a deny-by-default CSP; it contains fictional orders, not operational APIs.
 */
export default function EmpresasPilotSection() {
  const [revision, setRevision] = useState(0);
  return (
    <section className="min-w-0 space-y-3" aria-label="Empresas · piloto de logística">
      <div className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-border/60 bg-card px-3 py-2">
        <div className="min-w-0">
          <h1 className="flex items-center gap-2 text-lg font-semibold"><Building2 className="size-5 text-primary" />Empresas</h1>
          <p className="flex items-center gap-1.5 text-xs text-muted-foreground"><ShieldCheck className="size-3.5" />Piloto de distribución · sin servicios, pagos ni datos reales</p>
        </div>
        <Button type="button" variant="outline" size="sm" onClick={() => setRevision((n) => n + 1)}>
          <RotateCcw className="size-4" /> Reiniciar demostración
        </Button>
      </div>
      <iframe
        key={revision}
        title="TukTuk Empresas - demostración interactiva"
        sandbox="allow-scripts allow-forms allow-downloads"
        referrerPolicy="no-referrer"
        srcDoc={demoDocument}
        className="block min-h-[65dvh] w-full rounded-xl border border-border/60 bg-[#101012]"
        style={{ height: "calc(100dvh - 170px)" }}
      />
    </section>
  );
}
