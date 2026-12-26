import { useMemo, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { BookOpen, Search } from "lucide-react";
import { useSupabaseAuth } from "@/lib/supabase-auth";
import { getSupabaseClient } from "@/lib/supabase";
import { Input } from "@/components/ui/input";

type Manual = { version: string; updated_at: string; markdown: string };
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
  const [search, setSearch] = useState("");
  const { data, isPending, isError, refetch } = useQuery({
    queryKey: ["tuktuk-manual", projectId, user?.id],
    enabled: Boolean(user?.id),
    gcTime: 0, staleTime: 0, retry: false,
    queryFn: async () => {
      const response = await getSupabaseClient().rpc("admin_get_tuktuk_manual_v1", { target_project_id: projectId });
      if (response.error) throw response.error;
      const value = response.data as Manual | null;
      if (!value || typeof value.markdown !== "string" || !value.version || !value.updated_at) throw new Error("Manual not available");
      return value;
    },
  });
  const all = useMemo(() => chapters(data?.markdown ?? ""), [data?.markdown]);
  const query = normalized(search.trim());
  const filtered = all.map((chapter, index) => ({ ...chapter, index })).filter(chapter =>
    !query || normalized(chapter.title + "\n" + chapter.lines.join("\n")).includes(query));
  if (!user) return null;
  if (isPending) return <p role="status">Cargando manual…</p>;
  if (isError || !data) return <div role="alert" className="rounded-xl border p-5">Manual no disponible o acceso no autorizado. <button type="button" className="underline" onClick={() => void refetch()}>Volver a comprobar</button></div>;
  return (
    <section className="space-y-5">
      <header className="rounded-2xl border bg-card p-5">
        <div className="flex items-center gap-3"><BookOpen aria-hidden="true" className="h-6 w-6" /><h1 className="text-xl font-semibold">Manual de procedimientos</h1></div>
        <p className="mt-2 text-sm text-muted-foreground">Vrixora Solutions · TukTuk · Uso interno</p>
        <p className="mt-1 text-sm">Versión {data.version} · {data.updated_at}</p>
      </header>
      <div className="flex items-center gap-2"><Search aria-hidden="true" className="h-5 w-5" /><Input aria-label="Buscar en el manual" placeholder="Buscar recargas, reservas, WhatsApp…" value={search} onChange={event => setSearch(event.target.value)} /></div>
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
    </section>
  );
}
