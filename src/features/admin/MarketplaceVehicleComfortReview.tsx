import { useEffect, useId, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ShieldCheck } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { cn } from "@/lib/utils";
import { premiumControlSurface, premiumHeaderSurface } from "@/components/admin/density";
import { getSupabaseClient } from "@/lib/supabase";
import {
  COMFORT_CHECK_KEYS,
  comfortChecksComplete,
  emptyComfortChecks,
  type ComfortCheck,
  type ComfortChecks,
} from "@/lib/marketplace-comfort";

const labels: Record<ComfortCheck, string> = {
  photo_reviewed: "Foto real del automóvil revisada",
  model_year_reviewed: "Marca, modelo y año revisados; aspecto moderno",
  visually_good_condition: "Buen estado visual aparente",
};
type Review = ComfortChecks & {
  approved: boolean;
  review_approved: boolean;
  evidence_type: string | null;
  brand?: string | null;
  model?: string | null;
  year?: number | null;
  photo_asset_id?: string | null;
  reviewed_at: string | null;
  reason: string | null;
};

export default function MarketplaceVehicleComfortReview({
  projectId,
  vehicleId,
  canManage,
  brand,
  model,
  year,
  photoUrl,
  photoAssetId,
  driverUserId,
}: {
  projectId: string;
  vehicleId: string;
  canManage: boolean;
  brand: string | null;
  model: string | null;
  year: number | null;
  photoUrl: string | null;
  photoAssetId: string | null;
  driverUserId: string;
}) {
  const id = useId();
  const cache = useQueryClient();
  const [open, setOpen] = useState(false);
  const [checks, setChecks] = useState<ComfortChecks>(emptyComfortChecks);
  const [reason, setReason] = useState("");
  const [confirmation, setConfirmation] = useState<"approve" | "revoke" | null>(null);
  const [loadedPhotoToken, setLoadedPhotoToken] = useState<string | null>(null);
  const photoToken = photoUrl && photoAssetId ? photoAssetId + ":" + photoUrl : null;
  const queryKey = ["marketplace-vehicle-comfort-review", projectId, vehicleId];
  const hasReviewEvidence = Boolean(
    brand?.trim() &&
    model?.trim() &&
    year != null &&
    year > 0 &&
    photoToken &&
    loadedPhotoToken === photoToken &&
    photoAssetId &&
    driverUserId,
  );
  const review = useQuery({
    queryKey,
    enabled: open && canManage,
    retry: false,
    queryFn: async (): Promise<Review> => {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_get_marketplace_vehicle_comfort",
        {
          target_project_id: projectId,
          target_vehicle_id: vehicleId,
        },
      );
      if (error) throw error;
      if (!data || typeof data.approved !== "boolean" || typeof data.review_approved !== "boolean")
        throw new Error("Revisión no disponible");
      return data as Review;
    },
  });
  useEffect(() => {
    if (!open || !review.isSuccess) return;
    // Require fresh checks for a new approval or reinstatement. Saved status is shown separately.
    setChecks(emptyComfortChecks());
    setReason("");
    setConfirmation(null);
  }, [
    open,
    review.data,
    review.isSuccess,
    brand,
    model,
    year,
    photoAssetId,
    driverUserId,
    photoUrl,
  ]);

  const mutation = useMutation({
    mutationFn: async (approved: boolean) => {
      if (
        !canManage ||
        !review.isSuccess ||
        review.isFetching ||
        reason.trim().length < 5 ||
        reason.trim().length > 240 ||
        (approved
          ? !hasReviewEvidence || !comfortChecksComplete(checks) || review.data.approved
          : !review.data.review_approved)
      ) {
        throw new Error("Confirma los datos antes de continuar");
      }
      const { error } = await getSupabaseClient().rpc("admin_set_marketplace_vehicle_comfort", {
        target_project_id: projectId,
        target_vehicle_id: vehicleId,
        target_approved: approved,
        target_checks: {
          evidence_type: "visual_review",
          ...(approved
            ? {
                ...checks,
                expected_brand: brand,
                expected_model: model,
                expected_year: year,
                expected_photo_asset_id: photoAssetId,
                expected_owner_user_id: driverUserId,
              }
            : emptyComfortChecks()),
        },
        target_reason: reason.trim(),
      });
      if (error) throw error;
    },
    onSuccess: async () => {
      setConfirmation(null);
      await Promise.all([
        cache.invalidateQueries({ queryKey }),
        cache.invalidateQueries({ queryKey: ["marketplace-comfort-settings", projectId] }),
      ]);
    },
  });
  const valid =
    canManage &&
    review.isSuccess &&
    !review.isFetching &&
    !mutation.isPending &&
    reason.trim().length >= 5 &&
    reason.trim().length <= 240;
  const approved = review.data?.approved === true;
  const staleApproval = review.data?.review_approved === true && !approved;
  const staleError =
    mutation.isError &&
    String((mutation.error as { message?: unknown } | null)?.message ?? mutation.error).includes(
      "COMFORT_VISUAL_REVIEW_STALE",
    );
  const refreshEvidence = async () => {
    setConfirmation(null);
    setChecks(emptyComfortChecks());
    setReason("");
    setLoadedPhotoToken(null);
    mutation.reset();
    await Promise.all([
      cache.invalidateQueries({ queryKey: ["marketplace-driver-360", projectId, driverUserId] }),
      cache.invalidateQueries({
        queryKey: ["marketplace-driver-360-media", projectId, driverUserId],
      }),
      cache.invalidateQueries({ queryKey }),
    ]);
    // Reopening the review remounts the image even if its signed URL is unchanged.
    setOpen(false);
  };

  if (!canManage) return null;
  return (
    <section aria-label="Homologación de Auto Confort" className="sm:col-span-2 min-w-0">
      <Button
        type="button"
        variant="outline"
        size="sm"
        className="min-h-11 gap-2"
        aria-expanded={open}
        aria-controls={id}
        disabled={mutation.isPending}
        onClick={() => {
          setOpen(!open);
          setLoadedPhotoToken(null);
          setConfirmation(null);
          mutation.reset();
        }}
      >
        <ShieldCheck aria-hidden="true" className="h-4 w-4 text-amber-600 dark:text-amber-300" />
        Homologación Confort
      </Button>
      {open ? (
        <div
          id={id}
          className={cn(
            "mt-2 space-y-3 rounded-[var(--radius-card)] border p-3",
            premiumHeaderSurface,
          )}
        >
          <p className="text-sm font-semibold">Auto Confort · revisión de este automóvil</p>
          <p className="text-xs text-muted-foreground">
            Revisión visual administrativa inicial, sin solicitud del conductor. No equivale a una
            inspección técnica, ni certifica climatización, cinturones o historial. No modifica la
            categoría física Auto ni sus servicios normales.
          </p>
          {review.isPending || review.isFetching ? (
            <p role="status" className="text-sm">
              Consultando revisión…
            </p>
          ) : null}
          {review.isError ? (
            <div role="alert" className="space-y-2 text-sm text-muted-foreground">
              No se pudo consultar Confort; no es posible realizar cambios.
              <Button
                type="button"
                variant="outline"
                size="sm"
                onClick={() => void review.refetch()}
              >
                Reintentar
              </Button>
            </div>
          ) : null}
          {review.isSuccess ? (
            <>
              <div className="space-y-1">
                <p className="text-sm font-semibold">
                  {approved
                    ? "Homologación visual aprobada"
                    : staleApproval
                      ? "Homologación desactualizada"
                      : "Sin homologación aprobada"}
                </p>
                <p className="text-xs text-muted-foreground">
                  Vehículo actual:{" "}
                  {[brand, model, year].filter(Boolean).join(" · ") || "Datos pendientes"}
                </p>
                {approved && review.data.evidence_type === "visual_review" ? (
                  <p className="text-xs text-muted-foreground">
                    Evidencia registrada: revisión visual de foto, marca, modelo y año.
                  </p>
                ) : null}
                {staleApproval ? (
                  <p role="alert" className="text-sm text-muted-foreground">
                    La evidencia registrada ya no coincide con el vehículo actual. Revisa de nuevo o
                    revoca la homologación anterior.
                  </p>
                ) : null}
                {!approved && !hasReviewEvidence ? (
                  <p role="alert" className="text-sm text-muted-foreground">
                    Completa o verifica marca, modelo, año y foto visible antes de homologar. Si la
                    foto no incluye una referencia comprobada, actualiza la ficha; no es posible
                    homologar sin ella.
                  </p>
                ) : null}
                {review.data.reviewed_at ? (
                  <p className="text-xs text-muted-foreground">
                    Última revisión:{" "}
                    {new Date(review.data.reviewed_at).toLocaleString("es-CU", {
                      timeZone: "America/Havana",
                    })}
                  </p>
                ) : null}
                {review.data.reason ? (
                  <p className="break-words text-xs text-muted-foreground">
                    Motivo registrado: {review.data.reason}
                  </p>
                ) : null}
              </div>
              {!approved && photoUrl && photoToken ? (
                <img
                  key={photoToken}
                  src={photoUrl}
                  alt="Foto vinculada a la revisión visual Confort"
                  className="max-h-64 w-full rounded-lg border object-contain sm:max-w-sm"
                  onLoad={() => setLoadedPhotoToken(photoToken)}
                  onError={() => setLoadedPhotoToken(null)}
                />
              ) : null}
              {!approved ? (
                <fieldset
                  disabled={mutation.isPending || confirmation !== null}
                  className="grid gap-1.5 sm:grid-cols-2"
                >
                  <legend className="text-xs font-medium">
                    Revisa la foto de este automóvil y sus datos en la ficha
                  </legend>
                  {COMFORT_CHECK_KEYS.map((key) => (
                    <label key={key} className="flex min-h-11 items-center gap-2 text-sm">
                      <input
                        type="checkbox"
                        className="h-4 w-4 accent-primary"
                        checked={checks[key]}
                        onChange={(event) =>
                          setChecks((previous) => ({ ...previous, [key]: event.target.checked }))
                        }
                      />
                      {labels[key]}
                    </label>
                  ))}
                </fieldset>
              ) : (
                <ul className="grid gap-1 text-xs text-muted-foreground sm:grid-cols-2">
                  {COMFORT_CHECK_KEYS.map((key) => (
                    <li key={key}>
                      {labels[key]}: {review.data[key] === true ? "Sí" : "No consta"}
                    </li>
                  ))}
                </ul>
              )}
              <Label htmlFor={id + "-reason"}>
                Motivo de{" "}
                {approved
                  ? "revocación"
                  : staleApproval
                    ? "homologación o revocación"
                    : "homologación"}{" "}
                (5–240 caracteres)
              </Label>
              <textarea
                id={id + "-reason"}
                value={reason}
                maxLength={240}
                rows={2}
                disabled={mutation.isPending || confirmation !== null}
                className={cn(
                  "block w-full rounded-lg border px-3 py-2 text-sm",
                  premiumControlSurface,
                )}
                onChange={(event) => setReason(event.target.value)}
              />
              {mutation.isError ? (
                <div role="alert" className="space-y-2 text-sm text-destructive">
                  <p>
                    {staleError
                      ? "Cambió la foto, el propietario o algún dato del vehículo. Actualiza la ficha y vuelve a revisar toda la evidencia antes de homologarlo."
                      : "No se pudo guardar la revisión. Consulta de nuevo el estado antes de reintentar."}
                  </p>
                  {staleError ? (
                    <Button
                      type="button"
                      variant="outline"
                      size="sm"
                      onClick={() => void refreshEvidence()}
                    >
                      Actualizar ficha y revisar nuevamente
                    </Button>
                  ) : null}
                </div>
              ) : null}
              {confirmation ? (
                <div
                  className="space-y-2 rounded-xl border p-3"
                  role="group"
                  aria-label="Confirmar cambio"
                >
                  <p className="text-sm">
                    ¿Confirmas{" "}
                    {confirmation === "approve" ? "homologar" : "revocar la homologación de"} este
                    automóvil para Confort? El cambio y el motivo quedarán auditados.
                  </p>
                  <div className="flex flex-wrap gap-2">
                    <Button
                      type="button"
                      disabled={
                        !valid ||
                        staleError ||
                        (confirmation === "approve" &&
                          (!hasReviewEvidence || !comfortChecksComplete(checks)))
                      }
                      variant={confirmation === "revoke" ? "destructive" : "default"}
                      onClick={() => mutation.mutate(confirmation === "approve")}
                    >
                      {mutation.isPending ? "Guardando…" : "Confirmar cambio"}
                    </Button>
                    <Button
                      type="button"
                      variant="outline"
                      disabled={mutation.isPending}
                      onClick={() => setConfirmation(null)}
                    >
                      Volver
                    </Button>
                  </div>
                </div>
              ) : (
                <div className="flex flex-wrap gap-2">
                  <Button
                    type="button"
                    variant={approved ? "destructive" : "default"}
                    disabled={
                      !valid ||
                      (!approved && (!hasReviewEvidence || !comfortChecksComplete(checks)))
                    }
                    onClick={() => setConfirmation(approved ? "revoke" : "approve")}
                  >
                    {approved ? "Revocar homologación" : "Revisar y homologar"}
                  </Button>
                  {staleApproval ? (
                    <Button
                      type="button"
                      variant="destructive"
                      disabled={!valid}
                      onClick={() => setConfirmation("revoke")}
                    >
                      Revocar homologación anterior
                    </Button>
                  ) : null}
                </div>
              )}
            </>
          ) : null}
        </div>
      ) : null}
    </section>
  );
}
