import { useEffect, useRef, useState } from "react";
import { RotateCcw } from "lucide-react";
import { Button } from "@/components/ui/button";
import demoDocument from "./empresas-pilot/demo.html?raw";

const embeddedDocument = demoDocument.replace("<body>", '<body data-embedded="true">');
/**
 * Isolated review only: opaque origin and deny-by-default CSP remain intact.
 * Parent/child communication is limited to bounded visual height and a scroll-to-section signal.
 */
export default function EmpresasPilotSection() {
  const [revision, setRevision] = useState(0);
  const [height, setHeight] = useState(600);
  const frame = useRef<HTMLIFrameElement>(null);
  useEffect(() => {
    const measure = (event: MessageEvent) => {
      if (event.source !== frame.current?.contentWindow || event.origin !== "null") return;
      if (event.data?.kind === "TUKTUK_EMPRESAS_SHOW_TOP") {
        frame.current?.scrollIntoView({ block: "start", behavior: "auto" });
        return;
      }
      if (event.data?.kind !== "TUKTUK_EMPRESAS_HEIGHT" ||
          typeof event.data.height !== "number" || !Number.isFinite(event.data.height) ||
          event.data.height < 1 || event.data.height > 150000) return;
      setHeight(Math.max(180, Math.ceil(event.data.height) + 2));
    };
    window.addEventListener("message", measure);
    return () => window.removeEventListener("message", measure);
  }, []);
  function reset() {
    setHeight(600);
    setRevision((n) => n + 1);
  }
  return (
    <section className="min-w-0" aria-label="Empresas · piloto de logística">
      <iframe
        ref={frame}
        key={revision}
        title="TukTuk Empresas - demostración interactiva"
        sandbox="allow-scripts allow-forms allow-downloads"
        referrerPolicy="no-referrer"
        srcDoc={embeddedDocument}
        scrolling="no"
        onLoad={() => frame.current?.contentWindow?.postMessage({kind: "TUKTUK_EMPRESAS_MEASURE"}, "*")}
        className="block w-full scroll-mt-14 border-0 bg-transparent"
        style={{ height }}
      />
      <div className="flex justify-end">
        <Button type="button" variant="ghost" size="sm" onClick={reset}>
          <RotateCcw className="size-4" /> Reiniciar demostración
        </Button>
      </div>
    </section>
  );
}
