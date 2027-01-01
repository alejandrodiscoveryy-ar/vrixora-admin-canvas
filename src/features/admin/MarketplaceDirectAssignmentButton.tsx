import { useEffect, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { UserRoundCheck } from "lucide-react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { getSupabaseClient } from "@/lib/supabase";
import type { MarketplaceJob } from "@/lib/services/types";

type Candidate = { driver_id: string; vehicle_id: string; display_name: string; vehicle_label: string };
const label = (candidate: Candidate) => `${candidate.display_name} · ${candidate.vehicle_label || candidate.vehicle_id}`;
const ERRORS: Record<string, string> = {
  JOB_NOT_AVAILABLE: "La carrera dejó de estar disponible. Actualiza Operaciones; no se creó otra.",
  DIRECT_ASSIGNMENT_JOB_NOT_ELIGIBLE: "La carrera ya no es elegible o cambió su precio.",
  VEHICLE_ASSIGNMENT_NOT_AVAILABLE: "El vehículo ya no está disponible.",
  VEHICLE_INCOMPATIBLE_WITH_SERVICE_REQUEST: "El vehículo no es compatible con este servicio.",
  INSUFFICIENT_MARKETPLACE_WALLET_BALANCE: "El saldo del conductor no cubre la comisión.",
  DIRECT_ASSIGNMENT_DRIVER_NOT_ELIGIBLE: "El conductor dejó de cumplir los requisitos de trabajo o saldo.",
  MARKETPLACE_DEBT_PENDING: "El conductor tiene deuda pendiente.",
  DIRECT_ASSIGNMENT_DRIVER_CONFIRMATION_REQUIRED: "Registra el acuerdo real del conductor antes de asignar.",
};
function message(error: unknown) {
  const raw = (error as { message?: string } | null)?.message || "Error";
  return Object.entries(ERRORS).find(([key]) => raw.includes(key))?.[1] ?? "No se pudo asignar. Consulta Operaciones antes de reintentar.";
}

export default function MarketplaceDirectAssignmentButton({
  projectId, job, canManage,
}: { projectId: string; job: MarketplaceJob; canManage: boolean }) {
  const eligible = canManage && job.status === "published" && job.serviceCode === "passenger"
    && !job.isTest && !job.scheduledFor && !job.driverUserId && !job.vehicleId;
  const [open, setOpen] = useState(false);
  const [selection, setSelection] = useState("");
  const [channel, setChannel] = useState("phone");
  const [evidence, setEvidence] = useState("");
  const [confirmed, setConfirmed] = useState(false);
  const [key, setKey] = useState("");
  const [submitted, setSubmitted] = useState(false);
  const cache = useQueryClient();
  const ready = useQuery({
    queryKey: ["marketplace-direct-assignment-ready-v1", projectId],
    enabled: eligible, staleTime: 300_000, retry: false,
    queryFn: async () => {
      const { data, error } = await getSupabaseClient().rpc("admin_marketplace_direct_assignment_ready_v1", { target_project_id: projectId });
      if (error) throw error;
      return data === true;
    },
  });
  const candidates = useQuery<Candidate[]>({
    queryKey: ["marketplace-direct-assignment-drivers-v1", projectId, job.jobId],
    enabled: open && eligible && ready.data === true, staleTime: 0, retry: false,
    queryFn: async () => {
      const { data, error } = await getSupabaseClient().rpc("admin_list_marketplace_direct_assignment_drivers_v1", {
        target_project_id: projectId, target_job_id: job.jobId,
      });
      if (error) throw error;
      if (!Array.isArray(data)) throw new Error("Invalid candidate list");
      return data as Candidate[];
    },
  });
  const selected = candidates.data?.find((x) => JSON.stringify([x.driver_id, x.vehicle_id]) === selection);
  const refresh = () => {
    [
      "marketplace-jobs", "marketplace-job-detail", "marketplace-overview", "marketplace-drivers",
      "marketplace-wallets", "marketplace-operational-map-live", "marketplace-direct-assignment-drivers-v1",
    ].forEach((prefix) => void cache.invalidateQueries({ queryKey: [prefix] }));
  };
  const assignment = useMutation({
    mutationFn: async () => {
      if (!eligible || !ready.data || !selected || !confirmed || evidence.trim().length < 12 || !key) {
        throw new Error("DIRECT_ASSIGNMENT_DRIVER_CONFIRMATION_REQUIRED");
      }
      setSubmitted(true);
      const { data, error } = await getSupabaseClient().rpc("admin_assign_marketplace_job_attested_v1", {
        target_project_id: projectId,
        target_job_id: job.jobId,
        target_driver_user_id: selected.driver_id,
        target_vehicle_id: selected.vehicle_id,
        target_expected_price: job.finalPrice,
        target_confirmation_channel: channel,
        target_confirmation_evidence: evidence.trim(),
        target_driver_confirmed: confirmed,
        target_idempotency_key: key,
      });
      if (error) throw error;
      const result = data as { job_id?: string; status?: string; driver_user_id?: string; vehicle_id?: string; final_price?: number | string } | null;
      if (result?.job_id !== job.jobId || result.driver_user_id !== selected.driver_id
          || result.vehicle_id !== selected.vehicle_id || Number(result.final_price) !== job.finalPrice || result.status !== "accepted") {
        throw new Error("DIRECT_ASSIGNMENT_RESULT_CHANGED");
      }
      return result;
    },
    onSuccess: () => {
      toast.success("Carrera asignada al conductor confirmado. Radar cerrado; consulta Trabajos.");
      setOpen(false);
      refresh();
    },
    onError: () => refresh(),
  });
  useEffect(() => {
    if (!eligible) setOpen(false);
  }, [eligible]);
  function openAssignment() {
    setSelection(""); setChannel("phone"); setEvidence(""); setConfirmed(false);
    setKey(crypto.randomUUID()); setSubmitted(false); assignment.reset(); setOpen(true);
  }
  if (!eligible || ready.data !== true) return null;
  return (
    <>
      <Button variant="outline" size="sm" className="w-full max-sm:min-h-11" onClick={openAssignment}>
        <UserRoundCheck className="mr-2 h-4 w-4 shrink-0" aria-hidden="true" />
        Asignar conductor
      </Button>
      <Dialog open={open} onOpenChange={(next) => { if (!assignment.isPending) setOpen(next); }}>
        <DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-md">
          <DialogHeader>
            <DialogTitle>Asignar esta carrera</DialogTitle>
            <DialogDescription>Solo si el conductor ya confirmó por llamada, WhatsApp o en persona. Se conserva la misma carrera y se detiene el radar. No es una reserva nueva.</DialogDescription>
          </DialogHeader>
          <div className="space-y-3">
            <div className="rounded-xl border border-border bg-muted/30 p-3 text-sm">
              <p className="break-words">{job.originText} → {job.destinationText}</p>
              <p className="mt-1 font-semibold tabular-nums">{job.finalPrice.toLocaleString("es-CU")} {job.currency}</p>
            </div>
            <div className="space-y-1">
              <Label htmlFor="direct-assignment-driver">Conductor y vehículo compatible</Label>
              <select id="direct-assignment-driver" className="min-h-11 w-full rounded-md border border-input bg-background px-3 text-sm"
                value={selection} disabled={submitted || candidates.isLoading || candidates.isError}
                onChange={(event) => { setSelection(event.target.value); setConfirmed(false); }}>
                <option value="">Selecciona un conductor</option>
                {candidates.data?.map((x) => <option key={JSON.stringify([x.driver_id,x.vehicle_id])}
                  value={JSON.stringify([x.driver_id,x.vehicle_id])}>{label(x)}</option>)}
              </select>
              {candidates.isLoading && <p role="status" className="text-sm text-muted-foreground">Comprobando disponibilidad y requisitos…</p>}
              {candidates.isError && <p role="alert" className="text-sm text-destructive">{message(candidates.error)}</p>}
              {candidates.data?.length === 0 && <p role="status" className="text-sm text-muted-foreground">No hay conductores compatibles y disponibles.</p>}
              <Button type="button" size="sm" variant="ghost" disabled={submitted || candidates.isFetching}
                onClick={() => void candidates.refetch()}>Actualizar lista</Button>
            </div>
            <div className="space-y-1">
              <Label htmlFor="direct-assignment-channel">Canal de aceptación del conductor</Label>
              <select id="direct-assignment-channel" className="min-h-11 w-full rounded-md border border-input bg-background px-3 text-sm"
                value={channel} disabled={submitted} onChange={(event) => { setChannel(event.target.value); setConfirmed(false); }}>
                <option value="phone">Llamada</option><option value="whatsapp">WhatsApp</option><option value="in_person">En persona</option>
              </select>
            </div>
            <div className="space-y-1">
              <Label htmlFor="direct-assignment-evidence">Constancia del acuerdo (12–240 caracteres)</Label>
              <Textarea id="direct-assignment-evidence" rows={3} maxLength={240} disabled={submitted}
                placeholder="Qué confirmó el conductor; evita incluir teléfonos u otros datos privados."
                value={evidence} onChange={(event) => { setEvidence(event.target.value); setConfirmed(false); }} />
            </div>
            <div className="flex items-start gap-2 rounded-lg border border-border p-3">
              <Checkbox id="direct-assignment-confirm" checked={confirmed} disabled={submitted || !selected}
                onCheckedChange={(checked) => setConfirmed(checked === true)} />
              <Label htmlFor="direct-assignment-confirm" className="text-sm leading-relaxed">
                Confirmo que este conductor aceptó el recorrido, el importe y la comisión aplicable. Queda registrado mi usuario como administrador; no se simula una aceptación desde su teléfono.
              </Label>
            </div>
            {assignment.isError && <p role="alert" className="text-sm text-destructive">{message(assignment.error)} Si la conexión falló, revisa el estado antes de repetir el mismo intento.</p>}
            <Button className="min-h-11 w-full" disabled={!selected || candidates.isFetching || !confirmed || evidence.trim().length < 12 || assignment.isPending}
              onClick={() => assignment.mutate()}>
              {assignment.isPending ? "Asignando…" : submitted ? "Reintentar mismo registro" : "Asignar ahora"}
            </Button>
          </div>
        </DialogContent>
      </Dialog>
    </>
  );
}
