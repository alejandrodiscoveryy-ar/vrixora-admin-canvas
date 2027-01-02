import { CompactListToolbar, CompactSearchPopover } from "@/components/admin/CompactListToolbar";
import { useMemo, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { BookOpen } from "lucide-react";
import { useSupabaseAuth } from "@/lib/supabase-auth";
import { CompanyProcedureManual } from "@/features/empresas-candidate/CompanyProcedureManual";
import { getSupabaseClient } from "@/lib/supabase";

const MANUAL_KEYS = ["administracion", "cliente", "conductor"] as const;
type ManualKey = typeof MANUAL_KEYS[number];
const MANUAL_LABELS: Record<ManualKey, string> = { administracion: "Administración", cliente: "Cliente", conductor: "Conductor" };
type Version = { version: string; updated_at: string; published_at: string };
type CatalogEntry = { manual_key: ManualKey; versions: Version[] };
type Manual = { manual_key: ManualKey; version: string; updated_at: string; markdown: string };
type Chapter = { title: string; lines: string[] };

function normalized(text: string) {
  return text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
}

function chapters(markdown: string): Chapter[] {
  const result: Chapter[] = [{ title: "Presentación", lines: [] }];
  for (const line of markdown.split("\n")) {
    if (line.startsWith("## ")) result.push({ title: line.slice(3), lines: [] });
    else if (!line.startsWith("# ")) result[result.length - 1].lines.push(line);
  }
  return result;
}

function clean(value: string) {
  return value.replace(/\*\*/g, "").replace(/`/g, "");
}

export default function TuktukManualSection({ projectId }: { projectId: string }) {
  const { user } = useSupabaseAuth();
  const [companyManual,setCompanyManual]=useState(false);
  const [activeKey, setActiveKey] = useState<ManualKey>("administracion");
  const [searchByKey, setSearchByKey] = useState<Partial<Record<ManualKey, string>>>({});
  const [versionByKey, setVersionByKey] = useState<Partial<Record<ManualKey, string>>>({});
  const catalog = useQuery({
    queryKey: ["tuktuk-manual-catalog", projectId, user?.id],
    enabled: Boolean(user?.id),
    gcTime: 0, staleTime: 0, retry: false,
    queryFn: async () => {
      const response = await getSupabaseClient().rpc("admin_list_tuktuk_manuals_v2", { target_project_id: projectId });
      if (response.error) throw response.error;
      if (!Array.isArray(response.data)) throw new Error("Manual catalog not available");
      const entries = response.data as CatalogEntry[];
      if (entries.length !== MANUAL_KEYS.length || MANUAL_KEYS.some(key => !entries.some(entry => entry.manual_key === key && Array.isArray(entry.versions)))) throw new Error("Invalid manual catalog");
      return entries;
    },
  });
  const versions = catalog.data?.find(entry => entry.manual_key === activeKey)?.versions ?? [];
  const latestVersion = versions[0]?.version;
  const chosen = versionByKey[activeKey];
  const activeVersion = versions.some(version => version.version === chosen) ? chosen : latestVersion;
  const search = searchByKey[activeKey] ?? "";
  const manual = useQuery({
    queryKey: ["tuktuk-manual", projectId, user?.id, activeKey, activeVersion],
    enabled: Boolean(user?.id && !catalog.isError && activeVersion),
    gcTime: 0, staleTime: 0, retry: false,
    queryFn: async () => {
      const response = await getSupabaseClient().rpc("admin_get_tuktuk_manual_v2", { target_project_id: projectId, target_manual_key: activeKey, target_version: activeVersion });
      if (response.error) throw response.error;
      const value = response.data as Manual | null;
      if (!value || typeof value.markdown !== "string" || value.manual_key !== activeKey || value.version !== activeVersion || !value.updated_at) throw new Error("Manual not available");
      return value;
    },
  });
  const all = useMemo(() => chapters(manual.data?.markdown ?? ""), [manual.data?.markdown]);
  const query = normalized(search.trim());
  const filtered = all.map((chapter, index) => ({ ...chapter, index })).filter(chapter =>
    !query || normalized(chapter.title + "\n" + chapter.lines.join("\n")).includes(query));
  if (!user) return null;
  if (catalog.isPending) return <p role="status">Cargando manuales…</p>;
  if (catalog.isError || !catalog.data) return <div role="alert" className="rounded-xl border p-5">Catálogo no disponible o acceso no autorizado. <button type="button" className="underline" onClick={() => void catalog.refetch()}>Volver a comprobar</button></div>;
  return (
    <section className="space-y-5">
      <header className="rounded-2xl border bg-card p-5">
        <div className="flex items-center gap-3"><BookOpen aria-hidden="true" className="h-6 w-6" /><h1 className="text-xl font-semibold">Manual de procedimientos</h1></div>
        <p className="mt-2 text-sm text-muted-foreground">Base de conocimiento interna · Vrixora Solutions · TukTuk</p>
        <nav aria-label="Manuales de TukTuk" className="mt-4 flex flex-wrap gap-2">
          {MANUAL_KEYS.map(key => <button type="button" key={key} aria-pressed={!companyManual&&activeKey === key} className={!companyManual&&activeKey === key ? "rounded-lg bg-primary px-4 py-2 text-primary-foreground" : "rounded-lg border px-4 py-2"} onClick={() => {setCompanyManual(false);setActiveKey(key)}}>{MANUAL_LABELS[key]}</button>)}
          <button type="button" aria-pressed={companyManual} className={companyManual?"rounded-lg bg-primary px-4 py-2 text-primary-foreground":"rounded-lg border px-4 py-2"} onClick={()=>setCompanyManual(true)}>Empresas</button>
        </nav>
        <button type="button" className="mt-4 text-sm text-primary underline" onClick={() => {
          setCompanyManual(false);
          setActiveKey("administracion");
          setVersionByKey(previous => ({ ...previous, administracion: undefined }));
          setSearchByKey(previous => ({ ...previous, administracion: "Procedimiento transversal de WhatsApp" }));
        }}>Consultar procedimiento transversal de WhatsApp</button>
      </header>
      {companyManual?<CompanyProcedureManual expanded reviewPilot={import.meta.env.VITE_EMPRESAS_REVIEW_PILOT_ENABLED==="true"}/>:<>
      <section className="rounded-xl border bg-card p-4 space-y-3">
        <h2 className="text-lg font-semibold">{MANUAL_LABELS[activeKey]}</h2>
        {versions.length > 0 ? <div className="flex flex-wrap items-center gap-3">
          <label htmlFor="manual-version" className="text-sm font-medium">Historial de versiones</label>
          <select id="manual-version" aria-label="Historial de versiones" className="min-w-0 w-full max-w-full rounded-lg border bg-background px-3 py-2 text-sm sm:w-auto" value={activeVersion} onChange={event => setVersionByKey(previous => ({ ...previous, [activeKey]: event.target.value }))}>
            {versions.map((version, index) => <option key={version.version} value={version.version}>Versión {version.version} · {version.updated_at}{index === 0 ? " (vigente)" : " (histórica)"}</option>)}
          </select>
          {manual.data && <p className="text-sm">Versión {manual.data.version} · {manual.data.updated_at}</p>}
        </div> : <p role="status">Este manual aún no tiene una versión publicada.</p>}
      </section>
      {activeVersion && manual.isPending && <p role="status">Cargando manual…</p>}
      {activeVersion && manual.isError && <div role="alert" className="rounded-xl border p-5">Manual no disponible o acceso no autorizado. <button type="button" className="underline" onClick={() => void manual.refetch()}>Volver a comprobar</button></div>}
      {manual.data && !manual.isError && <>
        <CompactListToolbar summary={`${filtered.length} capítulos`} controls={<CompactSearchPopover label="Buscar en el manual" placeholder="Buscar en este manual…" value={search} onChange={value=>setSearchByKey(previous=>({...previous,[activeKey]:value}))}/>}/>
        <div className="grid gap-5 lg:grid-cols-[minmax(14rem,1fr)_minmax(0,3fr)]">
          <nav aria-label="Índice del manual" className="rounded-xl border bg-card p-4 lg:self-start">
            <h2 className="font-semibold">Índice</h2>
            {filtered.map(chapter => <a className="mt-2 block text-sm text-primary hover:underline" href={"#manual-capitulo-" + chapter.index} key={chapter.index}>{chapter.title}</a>)}
          </nav>
          <article className="min-w-0 space-y-5">
            {filtered.length === 0 && <p role="status">No se encontraron capítulos.</p>}
            {filtered.map(chapter => <section key={chapter.index} id={"manual-capitulo-" + chapter.index} className="scroll-mt-24 space-y-3 rounded-xl border bg-card p-5 break-words">
              <h2 className="text-lg font-semibold">{chapter.title}</h2>
              {chapter.lines.filter(line => line.trim()).map((line, i) => line.startsWith("### ") ?
                <h3 key={i} className="mt-4 font-semibold">{clean(line.slice(4))}</h3> :
                <p key={i} className="whitespace-pre-wrap text-sm leading-relaxed">{clean(line)}</p>)}
            </section>)}
          </article>
        </div>
      </>}
      </>}
    </section>
  );
}
