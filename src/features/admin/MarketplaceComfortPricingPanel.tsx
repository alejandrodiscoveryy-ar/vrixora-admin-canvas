import { useEffect, useId, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { CarFront } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { getSupabaseClient } from "@/lib/supabase";
import {
  COMFORT_TARIFF_KEYS,
  canEnableComfort,
  emptyComfortTariff,
  parseComfortTariff,
  type ComfortTariffDraft,
  type ComfortTariffKey,
} from "@/lib/marketplace-comfort";

const labels: Record<ComfortTariffKey, string> = {
  base_price_usd: "Precio base",
  minimum_price_usd: "Precio mínimo",
  per_km_price_usd: "Por kilómetro",
  per_extra_passenger_price_usd: "Pasajero adicional",
  per_stop_price_usd: "Parada adicional",
};
type Settings = {
  enabled: boolean;
  ready: boolean;
  runtime_certified: boolean;
  tariff_configured: boolean;
  tariff_active: boolean;
  eligible_count: number;
  tariff: Partial<Record<ComfortTariffKey, number | string>> | null;
};
type Action = "tariff" | "enable" | "disable";

export default function MarketplaceComfortPricingPanel({
  projectId,
  canManage,
  exchangeRate,
}: {
  projectId: string;
  canManage: boolean;
  exchangeRate: number;
}) {
  const id = useId();
  const cache = useQueryClient();
  const [open, setOpen] = useState(false);
  const [draft, setDraft] = useState<ComfortTariffDraft>(emptyComfortTariff);
  const [action, setAction] = useState<Action | null>(null);
  const queryKey = ["marketplace-comfort-settings", projectId];
  const settings = useQuery({
    queryKey,
    enabled: open,
    retry: false,
    queryFn: async (): Promise<Settings> => {
      const { data, error } = await getSupabaseClient().rpc(
        "admin_get_marketplace_comfort_settings",
        {
          target_project_id: projectId,
        },
      );
      if (error) throw error;
      if (
        !data ||
        typeof data.enabled !== "boolean" ||
        typeof data.ready !== "boolean" ||
        typeof data.tariff_active !== "boolean" ||
        typeof data.tariff_configured !== "boolean" ||
        typeof data.runtime_certified !== "boolean" ||
        typeof data.eligible_count !== "number" ||
        !Number.isInteger(data.eligible_count) ||
        data.eligible_count < 0
      ) {
        throw new Error("No se pudo confirmar el estado de Confort");
      }
      return data as Settings;
    },
  });
  useEffect(() => {
    if (!open || !settings.isSuccess) return;
    const initial = emptyComfortTariff();
    // Only the separate tariff on record may be prefilled. Never copy Auto.
    if (settings.data.tariff_configured && settings.data.tariff) {
      for (const key of COMFORT_TARIFF_KEYS) {
        const value = settings.data.tariff[key];
        if (value != null) initial[key] = String(value);
      }
    }
    setDraft(initial);
    setAction(null);
  }, [open, settings.isSuccess, settings.data]);

  const parsed = parseComfortTariff(draft);
  const usable = canManage && settings.isSuccess && !settings.isFetching;
  const mutation = useMutation({
    mutationFn: async (requested: Action) => {
      if (!usable) throw new Error("No hay estado autorizado y confirmado");
      if (requested === "tariff") {
        if (!parsed || settings.data.enabled)
          throw new Error("Desactiva Confort antes de guardar una tarifa");
        const { error } = await getSupabaseClient().rpc(
          "admin_publish_marketplace_comfort_tariff",
          {
            target_project_id: projectId,
            target_base_price_usd: parsed.base_price_usd,
            target_minimum_price_usd: parsed.minimum_price_usd,
            target_per_km_price_usd: parsed.per_km_price_usd,
            target_per_extra_passenger_price_usd: parsed.per_extra_passenger_price_usd,
            target_per_stop_price_usd: parsed.per_stop_price_usd,
          },
        );
        if (error) throw error;
      } else {
        if (requested === "enable" ? !canEnableComfort(settings.data) : !settings.data.enabled) {
          throw new Error("Las condiciones de publicación no se cumplen");
        }
        const { error } = await getSupabaseClient().rpc("admin_set_marketplace_comfort_enabled", {
          target_project_id: projectId,
          target_enabled: requested === "enable",
        });
        if (error) throw error;
      }
    },
    onSuccess: async () => {
      setAction(null);
      await Promise.all([
        cache.invalidateQueries({ queryKey }),
        cache.invalidateQueries({ queryKey: ["marketplace-pricing-tariffs", projectId] }),
        cache.invalidateQueries({ queryKey: ["marketplace-modality-visibility", projectId] }),
      ]);
    },
  });
  const disabled = !usable || mutation.isPending;
  const active = settings.data?.enabled === true;
  const canPublish = !disabled && !active && parsed !== null;
  const canToggle = !disabled && !!settings.data && (active || canEnableComfort(settings.data));

  return (
    <section
      aria-label="Tarifa independiente Auto Confort"
      className="space-y-3 rounded-[var(--radius-card)] border border-amber-500/25 bg-card p-3 sm:p-4"
    >
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex min-w-0 items-center gap-3">
          <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl border border-amber-500/25 bg-amber-500/10 text-amber-600 dark:text-amber-300">
            <CarFront aria-hidden="true" className="h-5 w-5" />
          </span>
          <div>
            <h4 className="text-sm font-semibold text-foreground">Auto Confort</h4>
            <p className="text-xs text-muted-foreground">
              Pasajeros · tarifa comercial independiente de Auto.
            </p>
          </div>
        </div>
        <Button
          type="button"
          size="sm"
          variant="outline"
          className="min-h-11"
          aria-expanded={open}
          aria-controls={id}
          disabled={mutation.isPending}
          onClick={() => {
            setOpen(!open);
            setAction(null);
            mutation.reset();
          }}
        >
          {open ? "Cerrar configuración" : "Configurar Confort"}
        </Button>
      </div>
      {open ? (
        <div id={id} className="space-y-3 border-t pt-3">
          {settings.isPending || settings.isFetching ? (
            <p role="status" className="text-sm">
              Consultando condiciones de publicación…
            </p>
          ) : null}
          {settings.isError ? (
            <div role="alert" className="space-y-2 text-sm">
              No se pudo consultar Confort. La edición y la publicación están bloqueadas.
              <Button
                variant="outline"
                type="button"
                size="sm"
                onClick={() => void settings.refetch()}
              >
                Reintentar
              </Button>
            </div>
          ) : null}
          {settings.isSuccess ? (
            <>
              <div className="grid gap-2 sm:grid-cols-3">
                <div className="rounded-xl border p-2.5">
                  <p className="text-xs text-muted-foreground">Control de publicación</p>
                  <p className="text-sm font-semibold">{active ? "Activado" : "Desactivado"}</p>
                </div>
                <div className="rounded-xl border p-2.5">
                  <p className="text-xs text-muted-foreground">Tarifa comercial independiente</p>
                  <p className="text-sm font-semibold">
                    {settings.data.tariff_active
                      ? "Vigente"
                      : settings.data.tariff_configured
                        ? "Configurada · pendiente de activación"
                        : "Sin configurar"}
                  </p>
                </div>
                <div className="rounded-xl border p-2.5">
                  <p className="text-xs text-muted-foreground">Automóviles elegibles</p>
                  <p className="text-sm font-semibold tabular-nums">
                    {settings.data.eligible_count}
                  </p>
                </div>
              </div>
              <p className="text-xs text-muted-foreground">
                Confort solo puede aparecer en Cliente cuando el servidor confirma todos los
                requisitos. Los autos se homologan en Conductores → ficha del vehículo.
                {!settings.data.runtime_certified
                  ? " La publicación continúa bloqueada hasta certificar cotización, despacho y aceptación por el servidor."
                  : ""}
                {active ? " Para cambiar la tarifa, desactiva primero Confort." : ""}
              </p>
              <fieldset
                className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3"
                disabled={disabled || active || action !== null}
              >
                <legend className="text-xs font-semibold">Borrador de tarifa (USD)</legend>
                {COMFORT_TARIFF_KEYS.map((key) => (
                  <div key={key} className="min-w-0 space-y-1">
                    <Label htmlFor={id + key}>{labels[key]}</Label>
                    <Input
                      id={id + key}
                      className="min-h-11 tabular-nums"
                      inputMode="decimal"
                      value={draft[key]}
                      onChange={(event) =>
                        setDraft((previous) => ({ ...previous, [key]: event.target.value }))
                      }
                    />
                    {parsed && Number.isFinite(exchangeRate) && exchangeRate > 0 ? (
                      <p className="text-xs text-muted-foreground">
                        ≈{" "}
                        {(parsed[key] * exchangeRate).toLocaleString("es-CU", {
                          maximumFractionDigits: 2,
                        })}{" "}
                        CUP
                      </p>
                    ) : null}
                  </div>
                ))}
              </fieldset>
              <p className="text-xs text-muted-foreground">
                No se asignan importes por defecto. Introduce los cinco valores autorizados; mínimo
                y kilómetro deben ser positivos. Editar aquí no guarda ni publica nada hasta
                confirmar. Guardar la tarifa no habilita el servicio.
              </p>
              {mutation.isError ? (
                <p role="alert" className="text-sm text-destructive">
                  No se pudo ejecutar el cambio. Actualiza el estado del servidor antes de
                  reintentar.
                </p>
              ) : null}
              {canManage ? (
                action ? (
                  <div
                    className="space-y-2 rounded-xl border p-3"
                    role="group"
                    aria-label="Confirmar configuración Confort"
                  >
                    <p className="text-sm">
                      {action === "tariff"
                        ? "¿Confirmas guardar los importes comerciales autorizados de Confort como tarifa independiente? Auto no cambia y Confort permanece desactivado."
                        : action === "enable"
                          ? "¿Confirmas habilitar Confort para clientes? Solo los automóviles homologados podrán recibir sus carreras."
                          : "¿Confirmas desactivar Confort para nuevas solicitudes? No cambia Auto ni elimina la tarifa y las homologaciones."}
                    </p>
                    <div className="flex flex-wrap gap-2">
                      <Button
                        type="button"
                        disabled={action === "tariff" ? !canPublish : !canToggle}
                        variant={action === "disable" ? "destructive" : "default"}
                        onClick={() => mutation.mutate(action)}
                      >
                        {mutation.isPending ? "Procesando…" : "Confirmar"}
                      </Button>
                      <Button
                        type="button"
                        variant="outline"
                        disabled={mutation.isPending}
                        onClick={() => setAction(null)}
                      >
                        Volver
                      </Button>
                    </div>
                  </div>
                ) : (
                  <div className="flex flex-wrap gap-2">
                    <Button
                      type="button"
                      disabled={!canPublish}
                      onClick={() => setAction("tariff")}
                    >
                      Revisar tarifa aprobada
                    </Button>
                    <Button
                      type="button"
                      variant={active ? "destructive" : "outline"}
                      disabled={!canToggle}
                      onClick={() => setAction(active ? "disable" : "enable")}
                    >
                      {active ? "Desactivar Confort" : "Habilitar Confort"}
                    </Button>
                  </div>
                )
              ) : (
                <p className="text-xs text-muted-foreground">
                  Solo lectura: se necesita el permiso de gestión de precios para modificar Confort.
                </p>
              )}
            </>
          ) : null}
        </div>
      ) : null}
    </section>
  );
}
