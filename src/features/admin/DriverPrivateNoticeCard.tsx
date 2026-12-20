import { useState } from "react";
import { useMutation, useQuery } from "@tanstack/react-query";
import { SectionCard } from "@/components/admin/SectionCard";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { Label } from "@/components/ui/label";
import { getSupabaseClient } from "@/lib/supabase";

type Option = { id: string; name: string };
type Mode = "individual" | "category" | "modality";
type Preview = { id: string; recipients: Option[]; title: string; body: string };

const categories: Option[] = [
  { id: "verified", name: "Con identidad verificada" },
  { id: "unverified", name: "Sin identidad verificada" },
];
const selectClass = "min-h-10 w-full rounded-md border border-border bg-background px-3 text-sm";

async function rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await getSupabaseClient().rpc(name, args);
  if (error) throw new Error(error.message);
  return data as T;
}

function noticeError(error: Error) {
  if (/AUDIENCE_CHANGED|PREVIEW_EXPIRED|PREVIEW_NOT_FOUND/.test(error.message)) {
    return "La vista previa venció o cambió el público. Revísalo de nuevo antes de enviar.";
  }
  if (/NO_RECIPIENTS_OR_LIMIT/.test(error.message)) {
    return "El filtro no tiene destinatarios o supera el máximo de 1.000. Reduce el alcance.";
  }
  return "No se pudo completar la operación. No se confirmó ningún envío nuevo.";
}

export default function DriverPrivateNoticeCard({ projectId }: { projectId: string }) {
  const [mode, setMode] = useState<Mode>("individual");
  const [target, setTarget] = useState("");
  const [title, setTitle] = useState("");
  const [body, setBody] = useState("");
  const [preview, setPreview] = useState<Preview>();
  const [error, setError] = useState("");
  const [queued, setQueued] = useState<number>();
  const query = useQuery({
    queryKey: ["driver-notice-options", projectId],
    queryFn: () => rpc<{ drivers: Option[]; modalities: Option[]; releaseMode: 'off' | 'pilot' | 'rollout' }>(
      "admin_driver_notice_options", { target_project_id: projectId },
    ),
    retry: false,
  });
  const review = useMutation({
    mutationFn: () => rpc<Preview>("admin_preview_driver_notice", {
      target_project_id: projectId, target_mode: mode, target_value: target,
      notice_title: title, notice_body: body,
    }),
    onSuccess: setPreview,
    onError: (err) => setError(noticeError(err)),
  });
  const send = useMutation({
    mutationFn: (id: string) => rpc<{ queued_users: number }>("admin_send_driver_notice", {
      target_project_id: projectId, target_preview_id: id,
    }),
    onSuccess: (result) => {
      setQueued(result.queued_users);
      setPreview(undefined);
    },
    onError: (err) => {
      setError(noticeError(err));
      if (/AUDIENCE_CHANGED|PREVIEW_EXPIRED|PREVIEW_NOT_FOUND/.test(err.message)) {
        setPreview(undefined);
      }
    },
  });

  const options = mode === "category" ? categories
    : mode === "modality" ? query.data?.modalities ?? []
      : query.data?.drivers ?? [];
  const busy = review.isPending || send.isPending;

  function resetReview() {
    setPreview(undefined);
    setError("");
    setQueued(undefined);
  }

  return (
    <SectionCard title="Avisos privados para conductores"
      description="Envía a una cuenta, una categoría de verificación o una modalidad en Android. Revisa la lista antes de confirmar."
      appearance="premium" density="compact">
      {!query.data ? (
        <div className="space-y-2">
          <p role={query.isError ? "alert" : "status"} className="text-sm text-text-secondary">
            {query.isError ? "No se pudieron cargar los destinatarios." : "Cargando destinatarios…"}
          </p>
          {query.isError && <Button type="button" variant="outline" onClick={() => void query.refetch()}>Reintentar</Button>}
        </div>
      ) : query.data.releaseMode === "off" ? (
        <p className="text-sm text-text-secondary">Los envíos están desactivados.</p>
      ) : (
        <div className="space-y-3">
          {query.data.releaseMode === "pilot" && <p className="text-sm text-text-secondary">Prueba limitada a la cuenta autorizada.</p>}
          <div className="grid gap-3 sm:grid-cols-2">
            <div className="space-y-1.5">
              <Label htmlFor="driver-notice-mode">Tipo de destinatario</Label>
              <select id="driver-notice-mode" value={mode} className={selectClass} disabled={busy}
                onChange={(event) => {
                  setMode(event.target.value as Mode);
                  setTarget("");
                  resetReview();
                }}>
                <option value="individual">Un conductor</option>
                {query.data.releaseMode === "rollout" && <>
                  <option value="category">Categoría de verificación</option>
                  <option value="modality">Modalidad de vehículo</option>
                </>}
              </select>
            </div>
            <div className="space-y-1.5">
              <Label htmlFor="driver-notice-target">Destinatario o grupo</Label>
              <select id="driver-notice-target" value={target} className={selectClass} disabled={busy}
                onChange={(event) => { setTarget(event.target.value); resetReview(); }}>
                <option value="">Selecciona una opción</option>
                {options.map((option) => <option key={option.id} value={option.id}>
                  {option.name}{mode === "individual" ? ` · ${option.id.slice(0, 8)}` : ""}
                </option>)}
              </select>
            </div>
          </div>
          <div className="space-y-1.5">
            <Label htmlFor="driver-notice-title">Título</Label>
            <Input id="driver-notice-title" value={title} maxLength={80} disabled={busy}
              onChange={(event) => { setTitle(event.target.value); resetReview(); }} />
          </div>
          <div className="space-y-1.5">
            <Label htmlFor="driver-notice-body">Mensaje</Label>
            <Textarea id="driver-notice-body" value={body} maxLength={500} disabled={busy}
              onChange={(event) => { setBody(event.target.value); resetReview(); }} />
          </div>
          <Button type="button" variant="outline"
            disabled={busy || !target || !title.trim() || !body.trim()}
            onClick={() => { resetReview(); review.mutate(); }}>
            {review.isPending ? "Comprobando…" : "Revisar destinatarios"}
          </Button>
          {preview && (
            <section aria-label="Vista previa del aviso" className="space-y-2 rounded-lg border border-border p-3">
              <h3 className="font-semibold">{preview.recipients.length} destinatarios</h3>
              <p className="break-words text-sm">{preview.title}</p>
              <p className="whitespace-pre-wrap break-words text-sm text-text-secondary">{preview.body}</p>
              <ul className="max-h-44 space-y-1 overflow-auto text-sm" tabIndex={0} aria-label="Lista exacta de destinatarios">
                {preview.recipients.map((recipient) => <li key={recipient.id}>
                  {recipient.name} · {recipient.id.slice(0, 8)}
                </li>)}
              </ul>
              <Button type="button" disabled={busy}
                onClick={() => { setError(""); send.mutate(preview.id); }}>
                {send.isPending ? "Añadiendo a la cola…" : `Confirmar envío a ${preview.recipients.length}`}
              </Button>
            </section>
          )}
          {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
          {queued !== undefined && <p role="status" className="text-sm">
            {queued} avisos en cola. La entrega al dispositivo todavía no está confirmada.
          </p>}
        </div>
      )}
    </SectionCard>
  );
}
