import { useEffect, useMemo, useRef, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  Clock3,
  FlaskConical,
  Radar,
  Route,
  MapPin,
  Search,
  Send,
  ShieldCheck,
  Trash2,
  Users,
} from "lucide-react";
import { Button } from "@/components/ui/button";
import { Switch } from "@/components/ui/switch";
import { getSupabaseClient } from "@/lib/supabase";
import { supabaseServices } from "@/lib/services";
import MarketplaceTestRouteMap, { type TestPoint } from "./MarketplaceTestRouteMap";
import MarketplaceTestRadarToggle from "./MarketplaceTestRadarToggle";
import MarketplaceRadarPointProbe from "./MarketplaceRadarPointProbe";
import "./MarketplaceTestCenterPremium.css";

interface TestQuote {
  key: string;
  distanceKm: number;
  durationSeconds: number;
  routePoints: Array<{ lat: number; lon: number }>;
  recommendedPrice: number | null;
  exchangeRate: number | null;
}
type GeocodeSuggestion = TestPoint;
interface AudienceDriver {
  driver_user_id: string;
  display_name: string;
  status: string;
}
interface TestHistoryEntry {
  job_id: string;
  created_at: string;
  status: string;
  service_code: string;
  origin_text: string;
  destination_text: string;
  final_price: number;
  recipient_count: number;
  destination_mode: string;
  accepted_driver_user_id: string | null;
  recipients: Array<{ driver_user_id: string; display_name: string }>;
  notification_status: Array<{
    driver_user_id: string;
    delivery_status: string;
    attempt_count: number;
  }>;
  deleted: boolean;
}
const names: Record<string, string> = {
  passenger: "Pasajeros",
  cargo: "Carga",
  courier: "Mensajería",
  tourism: "Turismo",
  light_car: "Auto ligero",
  bicitaxi: "Bicitaxi",
  tricycle: "Triciclo",
  bicycle: "Bicicleta",
  motorcycle: "Motocicleta",
  van: "Furgoneta",
  truck: "Camión",
  other: "Otro",
  individual: "Individual",
  group: "Grupo",
  published: "Publicada",
  accepted: "Aceptada",
  en_route: "En camino",
  pickup: "Recogida",
  in_progress: "En curso",
  completed: "Completada",
  settled: "Liquidada",
  expired: "Expirada",
  incident: "Incidencia",
};
function labelFor(value: string) {
  return names[value] ?? value;
}
function errorMessage(value: unknown) {
  return value instanceof Error ? value.message : "No se pudo completar la operación.";
}

async function rpcJson<T>(name: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await getSupabaseClient().rpc(name, args);
  if (error) throw new Error(error.message);
  return data as T;
}

export default function MarketplaceTestCenterV2({
  projectId,
  canManage,
  canManagePayments,
  onOpenJob,
}: {
  projectId: string;
  canManage: boolean;
  canManagePayments: boolean;
  onOpenJob: (id: string) => void;
}) {
  const qc = useQueryClient();
  const [enabled, setEnabled] = useState(false);
  const [selectedIds, setSelectedIds] = useState<string[]>([]);
  const [forceRealCommission, setForceRealCommission] = useState(false);
  const [recipientMode, setRecipientMode] = useState<"individual" | "group" | "broadcast_all" | "broadcast_category" | "cycle_all" | "cycle_category">("cycle_all");
  const [individualId, setIndividualId] = useState("");
  const [serviceCode, setServiceCode] = useState("passenger");
  const [vehicleCategory, setVehicleCategory] = useState("tricycle");
  const [origin, setOrigin] = useState("");
  const [destination, setDestination] = useState("");
  const [price, setPrice] = useState("200");
  const [priceMode, setPriceMode] = useState<"auto" | "manual">("auto");
  const [originPoint, setOriginPoint] = useState<TestPoint | null>(null);
  const [destinationPoint, setDestinationPoint] = useState<TestPoint | null>(null);
  const [picking, setPicking] = useState<"origin" | "destination" | null>("origin");
  const [routeRetry, setRouteRetry] = useState(0);
  const reverseGeocodeVersion = useRef({ origin: 0, destination: 0 });
  const [originSuggestions, setOriginSuggestions] = useState<GeocodeSuggestion[]>([]);
  const [destinationSuggestions, setDestinationSuggestions] = useState<GeocodeSuggestion[]>([]);
  const [routeQuote, setRouteQuote] = useState<TestQuote | null>(null);
  const [routeLoading, setRouteLoading] = useState(false);
  const [routeError, setRouteError] = useState<string | null>(null);
  const [notes, setNotes] = useState("");
  const [requestKey, setRequestKey] = useState(() => crypto.randomUUID());
  const [successJobId, setSuccessJobId] = useState<string | null>(null);
  const [successCampaignCount, setSuccessCampaignCount] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);
  // El laboratorio permanece compacto por defecto. No se altera la semántica V2.
  const [driversOpen, setDriversOpen] = useState(false);
  const [driverSearch, setDriverSearch] = useState("");
  const [historyOpen, setHistoryOpen] = useState(false);
  const [activeTool, setActiveTool] = useState<"rides" | "radar">("rides");
  const [historyPage, setHistoryPage] = useState(0);
  const [historyCursors, setHistoryCursors] = useState<
    Array<{ createdAt: string; jobId: string } | null>
  >([null]);
  const [historyFilter, setHistoryFilter] = useState("all");
  const [expandedJobs, setExpandedJobs] = useState<string[]>([]);

  const current = useQuery({
    queryKey: ["marketplace-test-mode", projectId],
    queryFn: () => supabaseServices.marketplace.testMode(projectId),
  });
  const drivers = useQuery({
    queryKey: ["marketplace-test-mode-drivers", projectId],
    queryFn: () => supabaseServices.marketplace.listDrivers(projectId, { limit: 200 }),
  });
  const audience = useQuery({
    queryKey: ["marketplace-test-audience", projectId],
    queryFn: () =>
      rpcJson<AudienceDriver[]>("admin_get_marketplace_test_audience", {
        target_project_id: projectId,
      }),
  });
  const history = useQuery({
    queryKey: [
      "marketplace-test-history-v3",
      projectId,
      historyPage,
      historyFilter,
      historyCursors[historyPage],
    ],
    queryFn: () =>
      rpcJson<{
        items: TestHistoryEntry[];
        has_more: boolean;
        next_created_at: string | null;
        next_job_id: string | null;
      }>("admin_list_marketplace_test_jobs_v3", {
        target_project_id: projectId,
        target_limit: 10,
        target_cursor_created_at: historyCursors[historyPage]?.createdAt ?? null,
        target_cursor_job_id: historyCursors[historyPage]?.jobId ?? null,
        target_status: historyFilter === "all" ? null : historyFilter,
      }),
    enabled: historyOpen,
  });
  useEffect(() => {
    if (!current.data || !audience.data) return;
    setEnabled(current.data.enabled);
    const ids = audience.data.map((item) => item.driver_user_id);
    if (ids.length === 0 && current.data.targetDriverUserId)
      ids.push(current.data.targetDriverUserId);
    setSelectedIds(ids);
  }, [current.data, audience.data]);
  useEffect(() => {
    if (!selectedIds.includes(individualId)) setIndividualId(selectedIds[0] ?? "");
  }, [selectedIds, individualId]);
  const eligible = useMemo(
    () =>
      (drivers.data?.items ?? []).filter(
        (driver) =>
          driver.status === "active" && Boolean(driver.activatedAt) && !driver.suspendedAt,
      ),
    [drivers.data],
  );
  const selected = eligible.filter((driver) => selectedIds.includes(driver.userId));
  const visibleDrivers = eligible.filter((driver) =>
    driver.displayName.toLocaleLowerCase("es").includes(driverSearch.toLocaleLowerCase("es")),
  );
  const historyVisible = history.data?.items ?? [];
  const completeCount = (history.data?.items ?? []).filter((job) =>
    ["settled", "completed"].includes(job.status),
  ).length;
  const pointKey = (point: TestPoint | null) =>
    point ? `${point.lat.toFixed(6)},${point.lon.toFixed(6)}` : "-";
  const routeKey = `${pointKey(originPoint)}|${pointKey(destinationPoint)}|${serviceCode}|${vehicleCategory}`;
  const validQuote = routeQuote?.key === routeKey ? routeQuote : null;
  const selectedPrice =
    priceMode === "auto" ? (validQuote?.recommendedPrice ?? NaN) : Number(price);
  const canUseAuto =
    serviceCode !== "tourism" &&
    (serviceCode !== "passenger" ||
      ["motorcycle", "tricycle", "bicitaxi", "light_car"].includes(vehicleCategory));

  // Reutiliza los servicios Mapbox oficiales del cliente, nunca sus credenciales secretas.
  useEffect(() => {
    let cancelled = false;
    if (originPoint || origin.trim().length < 3) {
      setOriginSuggestions([]);
      return;
    }
    const timer = window.setTimeout(() => {
      void getSupabaseClient()
        .functions.invoke("marketplace-map-gateway", {
          body: { operation: "geocode", query: origin.trim() },
        })
        .then(({ data, error }) => {
          if (cancelled) return;
          if (error) {
            setOriginSuggestions([]);
            return;
          }
          const rows = Array.isArray(data?.data) ? data.data : [];
          setOriginSuggestions(
            rows
              .filter((p: GeocodeSuggestion) => Number.isFinite(p.lat) && Number.isFinite(p.lon))
              .slice(0, 6),
          );
        })
        .catch(() => {
          if (!cancelled) setOriginSuggestions([]);
        });
    }, 420);
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
  }, [origin, originPoint]);
  useEffect(() => {
    let cancelled = false;
    if (destinationPoint || destination.trim().length < 3) {
      setDestinationSuggestions([]);
      return;
    }
    const timer = window.setTimeout(() => {
      void getSupabaseClient()
        .functions.invoke("marketplace-map-gateway", {
          body: { operation: "geocode", query: destination.trim() },
        })
        .then(({ data, error }) => {
          if (cancelled) return;
          if (error) {
            setDestinationSuggestions([]);
            return;
          }
          const rows = Array.isArray(data?.data) ? data.data : [];
          setDestinationSuggestions(
            rows
              .filter((p: GeocodeSuggestion) => Number.isFinite(p.lat) && Number.isFinite(p.lon))
              .slice(0, 6),
          );
        })
        .catch(() => {
          if (!cancelled) setDestinationSuggestions([]);
        });
    }, 420);
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
  }, [destination, destinationPoint]);
  async function pickFromMap(kind: "origin" | "destination", lat: number, lon: number) {
    // El punto se coloca inmediatamente: nunca esperamos a la geocodificación inversa.
    const version = ++reverseGeocodeVersion.current[kind];
    const fallback = `Punto ${lat.toFixed(5)}, ${lon.toFixed(5)}`;
    const point = { lat, lon, label: fallback };
    if (kind === "origin") {
      setOriginPoint(point);
      setOrigin(fallback);
      setPicking(destinationPoint ? null : "destination");
    } else {
      setDestinationPoint(point);
      setDestination(fallback);
      setPicking(null);
    }
    try {
      const { data, error } = await getSupabaseClient().functions.invoke(
        "marketplace-map-gateway",
        { body: { operation: "reverse_geocode", point: { lat, lon } } },
      );
      // Descartar respuestas de selecciones anteriores o textos ya modificados.
      if (reverseGeocodeVersion.current[kind] !== version) return;
      const label = !error && typeof data?.data?.label === "string" ? data.data.label : null;
      if (!label) return;
      if (kind === "origin") setOrigin(label);
      else setDestination(label);
    } catch {
      // El marcador y la ruta siguen siendo válidos aunque no haya nombre de calle.
    }
  }
  // Una sola cotización por combinación de puntos/servicio, con pausa breve para arrastres.
  // Se descartan las respuestas antiguas y el gateway Admin verifica el precio al enviar.
  useEffect(() => {
    setRouteQuote(null);
    setRouteError(null);
    if (!originPoint || !destinationPoint) {
      setRouteLoading(false);
      return;
    }
    if (!canUseAuto && priceMode === "auto") {
      setRouteLoading(false);
      setRouteError(
        "Esta combinación no tiene tarifa oficial automática. Usa Precio manual en Opciones avanzadas.",
      );
      return;
    }
    let cancelled = false;
    const key = routeKey;
    setRouteLoading(true);
    const timer = window.setTimeout(() => {
      void (async () => {
        try {
          const { data, error } = await getSupabaseClient().functions.invoke(
            "marketplace-map-gateway",
            {
              body: {
                operation: "route_quote",
                origin: { lat: originPoint.lat, lon: originPoint.lon },
                destination: { lat: destinationPoint.lat, lon: destinationPoint.lon },
                pricing: {
                  vehicle_category_code: vehicleCategory,
                  passenger_count: 1,
                  stop_count: 0,
                },
              },
            },
          );
          if (cancelled) return;
          if (error) throw error;
          if (data?.error) throw Error(String(data.error));
          const root = data?.data;
          const priced =
            serviceCode === "passenger"
              ? root?.prices?.passenger_by_category?.[vehicleCategory]
              : root?.prices?.[serviceCode];
          const suggested = Number(priced?.recommended_price);
          const distance = Number(root?.distance_km);
          const duration = Number(root?.duration_seconds);
          if (
            !Number.isFinite(distance) ||
            distance <= 0 ||
            !Number.isFinite(duration) ||
            duration <= 0
          )
            throw Error("ROUTE_QUOTE_INVALID");
          setRouteQuote({
            key,
            distanceKm: distance,
            durationSeconds: duration,
            routePoints: Array.isArray(root?.route_points) ? root.route_points : [],
            recommendedPrice: Number.isFinite(suggested) && suggested > 0 ? suggested : null,
            exchangeRate: Number.isFinite(Number(priced?.exchange_rate_snapshot))
              ? Number(priced.exchange_rate_snapshot)
              : null,
          });
        } catch (reason) {
          if (!cancelled) setRouteError(errorMessage(reason));
        } finally {
          if (!cancelled) setRouteLoading(false);
        }
      })();
    }, 350);
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
  }, [
    originPoint,
    destinationPoint,
    serviceCode,
    vehicleCategory,
    priceMode,
    canUseAuto,
    routeKey,
    routeRetry,
  ]);

  const activeCount = (history.data?.items ?? []).filter((job) =>
    ["published", "accepted", "en_route", "pickup", "in_progress"].includes(job.status),
  ).length;
  const cycleMode = recipientMode === "cycle_all" || recipientMode === "cycle_category";
  const legacyRecipientMode = recipientMode === "group" || recipientMode === "broadcast_all" || recipientMode === "broadcast_category";
  const broadcastMode = cycleMode || recipientMode === "broadcast_all" || recipientMode === "broadcast_category";
  const chooseRecipientMode = (mode: typeof recipientMode) => {
    setRecipientMode(mode);
    setError(null);
    if (mode !== "individual" && mode !== "group") setForceRealCommission(false);
    if ((mode === "cycle_all" || mode === "broadcast_all") && !vehicleCategory) setVehicleCategory("tricycle");
  };
  const allowed = recipientMode === "group" ? selectedIds : individualId ? [individualId] : [];
  const configured = current.data?.enabled && audience.data != null;
  const dirty =
    enabled !== Boolean(current.data?.enabled) ||
    [...selectedIds].sort().join() !==
      [
        ...(audience.data?.map((d) => d.driver_user_id) ??
          (current.data?.targetDriverUserId ? [current.data.targetDriverUserId] : [])),
      ]
        .sort()
        .join();

  const save = useMutation({
    mutationFn: async () => {
      if (enabled && selectedIds.length === 0) throw new Error("Selecciona al menos un conductor.");
      if (selectedIds.length > 30) throw new Error("El máximo es de 30 conductores.");
      if (selectedIds.length > 0) {
        await rpcJson("admin_set_marketplace_test_audience", {
          target_project_id: projectId,
          target_driver_user_ids: selectedIds,
        });
      }
      return supabaseServices.marketplace.setTestMode(projectId, {
        enabled,
        targetDriverUserId: enabled ? (selectedIds[0] ?? null) : null,
        forceWalletCommission: false,
      });
    },
    onSuccess: () => {
      setError(null);
      void qc.invalidateQueries({ queryKey: ["marketplace-test-audience", projectId] });
      void qc.invalidateQueries({ queryKey: ["marketplace-test-mode", projectId] });
    },
    onError: (reason) => setError(errorMessage(reason)),
  });
  const send = useMutation({
    mutationFn: async () => {
      if (successJobId) throw new Error("Pulsa Nueva prueba antes de enviar otra carrera.");
      if (!current.data?.enabled) throw new Error("Activa primero el modo de prueba.");
      if (!broadcastMode && (!configured || dirty))
        throw new Error("Guarda primero el grupo de conductores y el modo de prueba.");
      if (!broadcastMode && allowed.length < 1)
        throw new Error("Selecciona el destinatario de esta carrera.");
      if (broadcastMode && forceRealCommission)
        throw new Error("La difusion general no permite comisiones reales.");
      if ((recipientMode === "broadcast_category" || recipientMode === "cycle_category") && !vehicleCategory)
        throw new Error("Selecciona una modalidad para la difusion.");
      if (!originPoint || !destinationPoint || !validQuote)
        throw new Error("Calcula primero un recorrido real en el mapa.");
      if (priceMode === "auto" && (!canUseAuto || validQuote.recommendedPrice == null))
        throw new Error(
          "No existe cotización automática válida. Selecciona precio manual o revisa las tarifas.",
        );
      if (!Number.isFinite(selectedPrice) || selectedPrice <= 0 || selectedPrice > 100000)
        throw new Error("El importe debe ser mayor que cero y no superar 100.000 CUP.");
      if (forceRealCommission && !canManagePayments)
        throw new Error("No tienes permiso financiero para probar una comisión real.");
      const testScope = cycleMode
        ? (recipientMode === "cycle_all" ? "una carrera INDIVIDUAL para CADA conductor Trabajando" : "una carrera INDIVIDUAL para CADA conductor Trabajando de esta modalidad")
        : broadcastMode
          ? (recipientMode === "broadcast_all" ? "UNA carrera compartida para TODOS los conductores Trabajando" : "UNA carrera compartida para los conductores Trabajando de esta modalidad")
          : `UNA carrera para ${allowed.length} conductor(es)`;
      if (
        !window.confirm(
          `Crear ${testScope}, por ${selectedPrice} CUP. ${forceRealCommission ? "ATENCIÓN: se aplicará una comisión REAL al conductor que acepte." : "Sin cobrar comisión real."} ¿Enviar?`,
        )
      )
        return null;
      if (
        forceRealCommission &&
        !window.confirm(
          "CONFIRMACIÓN FINANCIERA: este ensayo puede reservar y cobrar saldo real del conductor. ¿Confirmas expresamente?",
        )
      )
        return null;
      if (cycleMode) {
        const created = await rpcJson<{ campaign_id: string; job_id: string; recipient_count: number; replayed: boolean }>(
          "admin_create_marketplace_parallel_test_v1",
          {
            target_project_id: projectId,
            target_idempotency_key: requestKey,
            target_vehicle_category_code: recipientMode === "cycle_category" ? vehicleCategory : null,
            target_service_code: serviceCode,
            target_origin_text: origin.trim(),
            target_destination_text: destination.trim(),
            target_origin_point: { lat: originPoint.lat, lon: originPoint.lon },
            target_destination_point: { lat: destinationPoint.lat, lon: destinationPoint.lon },
            target_distance_km: validQuote.distanceKm,
            target_route_duration_seconds: Math.ceil(validQuote.durationSeconds),
            target_expected_price: selectedPrice,
            target_notes: notes.trim() || null,
          },
        );
        if (!created || typeof created.job_id !== "string" || created.recipient_count < 1)
          throw new Error("TEST_PARALLEL_RESPONSE_INVALID");
        return created;
      }
      if (broadcastMode) {
        const created = await rpcJson<{ job_id: string; replayed: boolean; recipient_count: number }>(
          "admin_create_marketplace_test_broadcast_v1",
          {
            target_project_id: projectId,
            target_idempotency_key: requestKey,
            target_vehicle_category_code: recipientMode === "broadcast_category" ? vehicleCategory : null,
            target_service_code: serviceCode,
            target_origin_text: origin.trim(),
            target_destination_text: destination.trim(),
            target_origin_point: { lat: originPoint.lat, lon: originPoint.lon },
            target_destination_point: { lat: destinationPoint.lat, lon: destinationPoint.lon },
            target_distance_km: validQuote.distanceKm,
            target_route_duration_seconds: Math.ceil(validQuote.durationSeconds),
            target_expected_price: selectedPrice,
            target_notes: notes.trim() || null,
          },
        );
        if (!created || typeof created.job_id !== "string")
          throw new Error("TEST_BROADCAST_RESPONSE_INVALID");
        return created;
      }
      const { data, error: gatewayError } = await getSupabaseClient().functions.invoke(
        "marketplace-map-admin-gateway",
        {
          body: {
            operation: "test_lab_create_v3",
            project_id: projectId,
            target_idempotency_key: requestKey,
            target_driver_user_ids: allowed,
            target_service_code: serviceCode,
            target_vehicle_category_code: vehicleCategory || null,
            target_origin_text: origin.trim(),
            target_destination_text: destination.trim(),
            target_origin_point: { lat: originPoint.lat, lon: originPoint.lon },
            target_destination_point: { lat: destinationPoint.lat, lon: destinationPoint.lon },
            target_price_mode: priceMode,
            target_expected_price: selectedPrice,
            target_notes: notes.trim() || null,
            target_force_wallet_commission: forceRealCommission,
          },
        },
      );
      if (gatewayError) throw gatewayError;
      if (data?.error) throw new Error(String(data.error));
      const created = data?.data ?? data;
      if (!created || typeof created.job_id !== "string")
        throw Error("TEST_LAB_V3_RESPONSE_INVALID");
      return created as { job_id: string; replayed: boolean };
    },
    onSuccess: (result) => {
      if (!result) return;
      setError(null);
      setSuccessJobId(result.job_id);
      setSuccessCampaignCount(cycleMode && "recipient_count" in result && typeof result.recipient_count === "number" ? result.recipient_count : null);
      setRequestKey(crypto.randomUUID());
      void qc.invalidateQueries({ queryKey: ["marketplace-test-history-v3", projectId] });
      void qc.invalidateQueries({ queryKey: ["marketplace-jobs", projectId] });
    },
    onError: (reason) => setError(errorMessage(reason)),
  });
  const clean = useMutation({
    mutationFn: async () => {
      const why = window.prompt(
        "Motivo para eliminar todas las carreras de prueba:",
        "Limpieza de pruebas",
      );
      if (!why?.trim()) return false;
      if (
        !window.confirm(
          "Se ocultarán TODAS las carreras de PRUEBA. Las carreras reales se conservarán. ¿Continuar?",
        )
      )
        return false;
      await supabaseServices.marketplace.deleteAllTestJobs(projectId, why.trim());
      return true;
    },
    onSuccess: (yes) => {
      if (yes) {
        void qc.invalidateQueries({ queryKey: ["marketplace-test-history-v3", projectId] });
        void qc.invalidateQueries({ queryKey: ["marketplace-jobs", projectId] });
      }
    },
    onError: (reason) => setError(errorMessage(reason)),
  });

  const loading = current.isPending || drivers.isPending || audience.isPending;
  return (
    <section className="tt-lab-v4 min-w-0 space-y-3 xl:col-span-2" aria-label="Centro de pruebas">
      <div className="tt-lab-v4-header relative overflow-hidden rounded-2xl border border-violet-400/20 bg-gradient-to-r from-violet-500/[0.08] via-background/80 to-cyan-500/[0.055] px-4 py-3 sm:px-5 admin-graphite-panel">
        <div className="relative flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-3">
            <span className="flex h-10 w-10 items-center justify-center rounded-xl border border-violet-400/25 bg-violet-400/10">
              <FlaskConical className="h-5 w-5 text-violet-200" />
            </span>
            <div>
              <h3 className="text-base font-semibold tracking-tight text-foreground">
                Centro de pruebas
              </h3>
              <p className="text-xs text-muted-foreground">
                Simulación controlada · sin comisiones por defecto
              </p>
            </div>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            {activeTool === "rides" ? <button
              type="button"
              aria-expanded={driversOpen}
              aria-controls="test-drivers-settings"
              onClick={() => setDriversOpen((v) => !v)}
              disabled={broadcastMode}
              className="inline-flex min-h-10 items-center gap-2 rounded-xl border border-cyan-400/20 bg-background/55 px-3 py-2 text-xs font-semibold text-cyan-200 admin-graphite-control"
            >
              <Users className="h-4 w-4" />
              {broadcastMode ? "Destinatarios" : "Conductores del grupo"}: {broadcastMode ? "Trabajando" : `${selectedIds.length} seleccionados`}
              {driversOpen ? (
                <ChevronDown className="h-4 w-4" />
              ) : (
                <ChevronRight className="h-4 w-4" />
              )}
            </button> : null}
            <label className="flex items-center gap-3 rounded-xl border border-border/50 bg-background/55 px-3 py-2 text-sm font-medium text-foreground admin-graphite-inset">
              {enabled ? "Activado" : "Desactivado"}
              <Switch
                checked={enabled}
                disabled={!canManage || loading || save.isPending}
                onCheckedChange={setEnabled}
                aria-label="Activar modo de prueba"
              />
            </label>
          </div>
        </div>
      </div>
      <div role="tablist" aria-label="Herramientas del centro de pruebas" className="grid min-w-0 grid-cols-1 gap-2 sm:grid-cols-2">
        <button type="button" id="test-tool-rides-tab" role="tab"
          aria-selected={activeTool === "rides"} aria-controls="test-center-rides"
          onClick={() => setActiveTool("rides")}
          className={"min-w-0 rounded-2xl border px-4 py-3 text-left transition-all focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-cyan-400/60 " +
            (activeTool === "rides"
              ? "border-violet-400/45 bg-gradient-to-r from-violet-400/[0.13] to-background/85 shadow-[inset_0_-2px_rgba(167,139,250,0.75)]"
              : "border-border/60 bg-background/40 hover:border-violet-400/30 hover:bg-violet-400/[0.04]")}>
          <span className="flex items-start gap-3">
            <span className={"grid size-10 shrink-0 place-items-center rounded-xl border " +
              (activeTool === "rides" ? "border-violet-400/35 bg-violet-400/15 text-violet-200" : "border-border/55 bg-background/45 text-text-secondary")}>
              <Route className="size-5" aria-hidden="true"/>
            </span>
            <span className="min-w-0">
              <span className="block text-[10px] font-bold uppercase tracking-[0.12em] text-violet-300">01 · Carrera</span>
              <strong className="mt-0.5 block text-sm text-foreground">Crear carrera de prueba</strong>
              <span className="mt-1 block text-xs leading-relaxed text-text-secondary">Elegir recorrido, destinatarios y comprobar una solicitud simulada.</span>
            </span>
          </span>
        </button>
        <button type="button" id="test-tool-radar-tab" role="tab"
          aria-selected={activeTool === "radar"} aria-controls="test-center-radar"
          onClick={() => setActiveTool("radar")}
          className={"min-w-0 rounded-2xl border px-4 py-3 text-left transition-all focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-cyan-400/60 " +
            (activeTool === "radar"
              ? "border-cyan-400/45 bg-gradient-to-r from-cyan-400/[0.12] to-background/85 shadow-[inset_0_-2px_rgba(34,211,238,0.65)]"
              : "border-border/60 bg-background/40 hover:border-cyan-400/30 hover:bg-cyan-400/[0.04]")}>
          <span className="flex items-start gap-3">
            <span className={"grid size-10 shrink-0 place-items-center rounded-xl border " +
              (activeTool === "radar" ? "border-cyan-400/35 bg-cyan-400/15 text-cyan-200" : "border-border/55 bg-background/45 text-text-secondary")}>
              <Radar className="size-5" aria-hidden="true"/>
            </span>
            <span className="min-w-0">
              <span className="block text-[10px] font-bold uppercase tracking-[0.12em] text-cyan-300">02 · Cobertura</span>
              <strong className="mt-0.5 block text-sm text-foreground">Probar radar y avisos</strong>
              <span className="mt-1 block text-xs leading-relaxed text-text-secondary">Tocar un punto, ver conductores por rango y enviar avisos de prueba.</span>
            </span>
          </span>
        </button>
      </div>
      <div id="test-center-radar" role="tabpanel" aria-labelledby="test-tool-radar-tab"
        hidden={activeTool !== "radar"} className="min-w-0">
        {activeTool === "radar" ? <MarketplaceRadarPointProbe projectId={projectId} canManage={canManage} /> : null}
      </div>
      <div id="test-center-rides" role="tabpanel" aria-labelledby="test-tool-rides-tab"
        hidden={activeTool !== "rides"} className="min-w-0 space-y-3">
      <MarketplaceTestRadarToggle projectId={projectId} canManage={canManage} />
      {error ? (
        <p
          role="alert"
          className="rounded-xl border border-rose-400/30 bg-rose-400/10 p-3 text-sm text-rose-200"
        >
          {error}
        </p>
      ) : null}
      {loading ? (
        <p className="py-6 text-center text-sm text-muted-foreground">Cargando configuración…</p>
      ) : null}
      {current.isError || drivers.isError || audience.isError ? (
        <p role="alert" className="text-sm text-rose-200">
          No se pudo consultar el centro de pruebas.{" "}
          {errorMessage(current.error ?? drivers.error ?? audience.error)}
        </p>
      ) : null}
      {!loading && !current.isError && !drivers.isError && !audience.isError ? (
        <>
          <div className="tt-lab-v4-workspace grid min-w-0 gap-3">
            {!broadcastMode && (driversOpen || dirty || !configured) && (
              <section
                id="test-drivers-settings"
                className="tt-lab-v4-drivers min-w-0 rounded-2xl border border-border/60 bg-background/45 p-4 admin-graphite-inset"
              >
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <h4 className="flex items-center gap-2 text-sm font-semibold text-foreground">
                    <Users className="h-4 w-4 text-cyan-300" />
                    Conductores autorizados
                  </h4>
                  <button
                    type="button"
                    aria-expanded={driversOpen}
                    aria-controls="test-driver-chooser"
                    onClick={() => setDriversOpen((v) => !v)}
                    className="inline-flex items-center gap-2 rounded-xl border border-cyan-400/20 bg-cyan-400/[0.045] px-3 py-2 text-xs font-semibold text-cyan-200"
                  >
                    {selectedIds.length} seleccionados{" "}
                    {driversOpen ? (
                      <ChevronDown className="h-4 w-4" />
                    ) : (
                      <ChevronRight className="h-4 w-4" />
                    )}
                  </button>
                </div>
                <p className="mt-2 text-xs text-muted-foreground">
                  Selecciona uno o varios conductores. El grupo se guarda antes de enviar.
                </p>
                {!driversOpen && (
                  <div className="mt-3 flex flex-wrap gap-1.5">
                    {selected.length ? (
                      selected.slice(0, 3).map((d) => (
                        <span
                          key={d.userId}
                          className="rounded-lg border border-border/55 bg-muted/20 px-2.5 py-1.5 text-xs text-foreground"
                        >
                          {d.displayName}
                        </span>
                      ))
                    ) : (
                      <span className="text-xs text-muted-foreground">Sin selección</span>
                    )}
                    {selected.length > 3 && (
                      <span className="text-xs text-muted-foreground">
                        +{selected.length - 3} más
                      </span>
                    )}
                  </div>
                )}
                {driversOpen && (
                  <div id="test-driver-chooser" className="mt-3">
                    <label className="admin-compact-search relative block">
                      <Search className="absolute left-3 top-3 h-4 w-4 text-muted-foreground" />
                      <span className="sr-only">Buscar conductor</span>
                      <input
                        value={driverSearch}
                        onChange={(e) => setDriverSearch(e.target.value)}
                        placeholder="Buscar conductor…"
                        className="h-10 w-full rounded-xl border border-border/60 bg-background pl-9 pr-3 text-sm text-foreground admin-graphite-control"
                      />
                    </label>
                    <div className="mt-2 max-h-64 space-y-1.5 overflow-y-auto pr-1">
                      {visibleDrivers.map((driver) => (
                        <label
                          key={driver.userId}
                          className="flex cursor-pointer items-center gap-3 rounded-lg border border-border/50 px-3 py-2 text-sm hover:bg-muted/20"
                        >
                          <input
                            type="checkbox"
                            className="h-4 w-4 accent-cyan-400"
                            disabled={!canManage}
                            checked={selectedIds.includes(driver.userId)}
                            onChange={(event) =>
                              setSelectedIds((ids) =>
                                event.target.checked
                                  ? [...ids, driver.userId]
                                  : ids.filter((id) => id !== driver.userId),
                              )
                            }
                          />
                          <span className="min-w-0 flex-1 break-words text-foreground">
                            {driver.displayName}
                          </span>
                          <span className="text-[11px] text-muted-foreground">
                            {driver.isAvailable ? "Disponible" : "No disponible"}
                          </span>
                        </label>
                      ))}
                      {!visibleDrivers.length ? (
                        <p className="text-xs text-muted-foreground">
                          No hay conductores que coincidan.
                        </p>
                      ) : null}
                    </div>
                  </div>
                )}
                <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
                  <p className="text-xs text-amber-200">
                    Los cargos reales sólo se habilitan por carrera y con doble confirmación.
                  </p>
                  {(dirty || !configured) && (
                    <Button
                      size="sm"
                      disabled={
                        !canManage || save.isPending || (enabled && selectedIds.length === 0)
                      }
                      onClick={() => save.mutate()}
                    >
                      <ShieldCheck className="mr-1.5 h-4 w-4" />
                      {save.isPending ? "Guardando…" : "Guardar configuración"}
                    </Button>
                  )}
                </div>
              </section>
            )}
            <section className="tt-lab-v4-create min-w-0 rounded-2xl border border-border/60 bg-background/45 p-4 admin-graphite-inset">
              <h4 className="text-sm font-semibold text-foreground">Crear carrera de prueba</h4>
              <p className="mt-1 text-xs text-muted-foreground">
                Marca el origen y después el destino en el mapa; la ruta y la tarifa se calculan
                solas. Si no se acepta en 5 minutos, la oferta vence. Si se acepta a tiempo, puede completarse normalmente.
              </p>
              <div className="tt-lab-v5-controls min-w-0">
                <div className="tt-lab-v4-fields mt-3 grid gap-2.5 sm:grid-cols-2">
                  <div className="min-w-0 space-y-1">
                    <label className="block space-y-1 text-xs text-muted-foreground">
                      Destinatarios
                      <select
                        value={legacyRecipientMode ? "advanced" : recipientMode}
                        onChange={(e) => chooseRecipientMode(e.target.value as typeof recipientMode)}
                        className="h-10 w-full rounded-lg border border-border bg-background px-2.5 text-sm text-foreground admin-graphite-control"
                      >
                        {legacyRecipientMode && <option value="advanced" disabled>Modo avanzado seleccionado</option>}
                        <option value="individual">Un conductor</option>
                        <option value="cycle_all">Todos los que están Trabajando</option>
                        <option value="cycle_category">Por modalidad</option>
                      </select>
                    </label>
                    {cycleMode && (
                      <p className="text-[11px] text-cyan-200">
                        Cada conductor recibe su propia carrera. Si está ocupado, debe finalizar la anterior para aceptarla.
                      </p>
                    )}
                    <details className="rounded-lg border border-border/40 bg-background/30 admin-graphite-inset">
                      <summary className="cursor-pointer px-2.5 py-2 text-[11px] font-medium text-muted-foreground">
                        Opciones avanzadas de destinatarios
                      </summary>
                      <div className="border-t border-border/40 p-2.5">
                        <label className="block space-y-1 text-xs text-muted-foreground">
                          Envío tradicional
                          <select
                            value={legacyRecipientMode ? recipientMode : ""}
                            onChange={(e) => chooseRecipientMode(e.target.value as typeof recipientMode)}
                            className="h-10 w-full rounded-lg border border-border bg-background px-2.5 text-sm text-foreground admin-graphite-control"
                          >
                            <option value="" disabled>Seleccionar modo tradicional</option>
                            <option value="group">Todo el grupo autorizado</option>
                            <option value="broadcast_all">Una carrera compartida - todos</option>
                            <option value="broadcast_category">Una carrera compartida - por modalidad</option>
                          </select>
                        </label>
                      </div>
                    </details>
                  </div>
                  {recipientMode === "individual" ? (
                    selected.length === 1 ? (
                      <div
                        className="flex h-10 items-center self-end rounded-lg border border-border/60 px-3 text-sm text-foreground"
                        title="Conductor autorizado seleccionado automáticamente"
                      >
                        {selected[0].displayName}
                      </div>
                    ) : (
                      <label className="space-y-1 text-xs text-muted-foreground">
                        Conductor
                        <select
                          value={individualId}
                          onChange={(e) => setIndividualId(e.target.value)}
                          className="h-10 w-full rounded-lg border border-border bg-background px-2.5 text-sm text-foreground admin-graphite-control"
                        >
                          <option value="">Seleccionar…</option>
                          {selected.map((d) => (
                            <option key={d.userId} value={d.userId}>
                              {d.displayName}
                            </option>
                          ))}
                        </select>
                      </label>
                    )
                  ) : (
                    <div className="self-end rounded-lg border border-cyan-400/20 px-3 py-3 text-xs text-cyan-200">
                      {recipientMode === "group" ? `${allowed.length} conductores del grupo` : cycleMode ? "Una carrera independiente por conductor" : recipientMode === "broadcast_all" ? "TODOS los conductores Trabajando" : `Trabajando · ${labelFor(vehicleCategory)}`}
                    </div>
                  )}
                  <label className="space-y-1 text-xs text-muted-foreground">
                    Servicio
                    <select
                      value={serviceCode}
                      onChange={(e) => setServiceCode(e.target.value)}
                      className="h-10 w-full rounded-lg border border-border bg-background px-2.5 text-sm text-foreground admin-graphite-control"
                    >
                      {["passenger", "cargo", "courier", "tourism"].map((s) => (
                        <option key={s} value={s}>
                          {labelFor(s)}
                        </option>
                      ))}
                    </select>
                  </label>
                  <label className="space-y-1 text-xs text-muted-foreground">
                    {recipientMode === "broadcast_category" || recipientMode === "cycle_category" ? "Modalidad destinataria" : recipientMode === "broadcast_all" || recipientMode === "cycle_all" ? "Modalidad de referencia de tarifa (no filtra)" : "Tipo de vehículo (opcional)"}
                    <select
                      value={vehicleCategory}
                      onChange={(e) => setVehicleCategory(e.target.value)}
                      className="h-10 w-full rounded-lg border border-border bg-background px-2.5 text-sm text-foreground admin-graphite-control"
                    >
                      <option value="">Cualquier compatible</option>
                      {[
                        "motorcycle",
                        "tricycle",
                        "light_car",
                        "bicitaxi",
                        "bicycle",
                        "van",
                        "truck",
                        "other",
                      ].map((s) => (
                        <option key={s} value={s}>
                          {labelFor(s)}
                        </option>
                      ))}
                    </select>
                  </label>
                  <div className="relative space-y-1 text-xs text-muted-foreground">
                    <span>Origen</span>
                    <div className="flex gap-1.5">
                      <input
                        value={origin}
                        onChange={(e) => {
                          reverseGeocodeVersion.current.origin++;
                          setOrigin(e.target.value);
                          setOriginPoint(null);
                          setPicking("origin");
                        }}
                        maxLength={180}
                        placeholder="Calle y número de recogida"
                        className="h-10 min-w-0 flex-1 rounded-lg border border-border bg-background px-3 text-sm text-foreground admin-graphite-control"
                      />
                      <Button
                        type="button"
                        size="sm"
                        variant={picking === "origin" ? "default" : "outline"}
                        className="h-10 px-3"
                        onClick={() => setPicking(picking === "origin" ? null : "origin")}
                        title="Marcar origen en el mapa"
                      >
                        <MapPin className="h-4 w-4" />
                      </Button>
                    </div>
                    {originSuggestions.length > 0 && (
                      <div className="relative z-10 rounded-lg border border-border bg-background p-1 shadow-xl admin-graphite-inset">
                        {originSuggestions.map((item, i) => (
                          <button
                            key={`${i}-${item.lat}`}
                            type="button"
                            onClick={() => {
                              reverseGeocodeVersion.current.origin++;
                              setOriginPoint(item);
                              setOrigin(item.label);
                              setOriginSuggestions([]);
                              setPicking(destinationPoint ? null : "destination");
                            }}
                            className="block w-full rounded-lg px-2 py-2 text-left text-xs text-foreground hover:bg-muted/40"
                          >
                            {item.label}
                          </button>
                        ))}
                      </div>
                    )}
                    {originPoint && (
                      <p className="text-[11px] text-emerald-300">
                        Ubicación geográfica confirmada
                      </p>
                    )}
                  </div>
                  <div className="relative space-y-1 text-xs text-muted-foreground">
                    <span>Destino</span>
                    <div className="flex gap-1.5">
                      <input
                        value={destination}
                        onChange={(e) => {
                          reverseGeocodeVersion.current.destination++;
                          setDestination(e.target.value);
                          setDestinationPoint(null);
                          setPicking("destination");
                        }}
                        maxLength={180}
                        placeholder="Calle y número de llegada"
                        className="h-10 min-w-0 flex-1 rounded-lg border border-border bg-background px-3 text-sm text-foreground admin-graphite-control"
                      />
                      <Button
                        type="button"
                        size="sm"
                        variant={picking === "destination" ? "default" : "outline"}
                        className="h-10 px-3"
                        onClick={() => setPicking(picking === "destination" ? null : "destination")}
                        title="Marcar destino en el mapa"
                      >
                        <MapPin className="h-4 w-4" />
                      </Button>
                    </div>
                    {destinationSuggestions.length > 0 && (
                      <div className="relative z-10 rounded-lg border border-border bg-background p-1 shadow-xl admin-graphite-inset">
                        {destinationSuggestions.map((item, i) => (
                          <button
                            key={`${i}-${item.lat}`}
                            type="button"
                            onClick={() => {
                              reverseGeocodeVersion.current.destination++;
                              setDestinationPoint(item);
                              setDestination(item.label);
                              setDestinationSuggestions([]);
                              setPicking(null);
                            }}
                            className="block w-full rounded-lg px-2 py-2 text-left text-xs text-foreground hover:bg-muted/40"
                          >
                            {item.label}
                          </button>
                        ))}
                      </div>
                    )}
                    {destinationPoint && (
                      <p className="text-[11px] text-emerald-300">
                        Ubicación geográfica confirmada
                      </p>
                    )}
                  </div>
                </div>
                <div className="tt-lab-v5-summary space-y-2">
                  <div
                    className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-border/50 bg-muted/[0.08] p-3"
                    aria-live="polite"
                  >
                    <div className="flex flex-wrap items-center gap-x-5 gap-y-2 text-xs text-muted-foreground">
                      <span>
                        Distancia{" "}
                        <strong className="ml-1 text-sm text-foreground">
                          {validQuote ? `${validQuote.distanceKm.toFixed(2)} km` : "—"}
                        </strong>
                      </span>
                      <span>
                        Tiempo{" "}
                        <strong className="ml-1 text-sm text-foreground">
                          {validQuote ? `${Math.ceil(validQuote.durationSeconds / 60)} min` : "—"}
                        </strong>
                      </span>
                      <span>
                        Precio{" "}
                        <strong className="ml-1 text-lg font-semibold text-cyan-100">
                          {validQuote && Number.isFinite(selectedPrice)
                            ? `${selectedPrice.toLocaleString("es-CU")} CUP`
                            : "—"}
                        </strong>
                      </span>
                      <span>
                        {priceMode === "auto" ? "Tarifa oficial" : "Precio manual de prueba"}
                      </span>
                    </div>
                    {routeLoading && (
                      <span role="status" className="text-xs font-semibold text-cyan-200">
                        Calculando ruta y tarifa…
                      </span>
                    )}
                    {routeError && originPoint && destinationPoint && canUseAuto && (
                      <Button
                        type="button"
                        size="sm"
                        variant="outline"
                        onClick={() => setRouteRetry((v) => v + 1)}
                      >
                        Reintentar
                      </Button>
                    )}
                    {!originPoint && (
                      <span className="text-xs text-cyan-200">1. Marca el origen</span>
                    )}
                    {originPoint && !destinationPoint && (
                      <span className="text-xs text-cyan-200">2. Marca el destino</span>
                    )}
                  </div>
                  {routeError && (
                    <p
                      role="alert"
                      className="rounded-lg border border-rose-400/20 bg-rose-400/10 px-3 py-2 text-xs text-rose-200"
                    >
                      {routeError}
                    </p>
                  )}
                  {validQuote && priceMode === "auto" && (
                    <p className="text-[11px] text-muted-foreground">
                      Precio del mismo motor que utiliza Cliente. El servidor lo volverá a calcular
                      al enviar.
                    </p>
                  )}
                </div>
                {!successJobId && (
                  <div className="tt-lab-v4-actions mt-3 flex flex-wrap items-center justify-between gap-2">
                    <p className="text-[11px] text-muted-foreground">
                      {broadcastMode
                        ? (cycleMode ? "Cada conductor recibe su propia carrera de PRUEBA; sin comisiones reales." : "Difusión de PRUEBA a todos los Trabajando, sin cobro real.")
                        : dirty
                          ? "Guarda los cambios del grupo antes del envío."
                          : forceRealCommission
                            ? "Ensayo financiero con doble confirmación."
                            : "Prueba georreferenciada · sin comisión real."}
                    </p>
                    <Button
                      disabled={
                        !canManage ||
                        !current.data?.enabled ||
                        (!broadcastMode && (!configured || dirty || allowed.length === 0)) ||
                        send.isPending ||
                        Boolean(successJobId) ||
                        routeLoading ||
                        !validQuote ||
                        (priceMode === "auto" && validQuote.recommendedPrice == null)
                      }
                      onClick={() => send.mutate()}
                    >
                      <Send className="mr-1.5 h-4 w-4" />
                      {send.isPending ? "Enviando…" : "Enviar carrera de prueba"}
                    </Button>
                  </div>
                )}
                {successJobId ? (
                  <div className="tt-lab-v4-success mt-3 flex flex-wrap items-center gap-3">
                    <button
                      type="button"
                      onClick={() => onOpenJob(successJobId)}
                      className="flex items-center gap-2 text-xs text-emerald-300 underline"
                    >
                      <CheckCircle2 className="h-4 w-4" /> {successCampaignCount ? `${successCampaignCount} carreras individuales creadas. Ver una.` : "Carrera creada. Ver detalle."}
                    </button>
                    <Button
                      type="button"
                      size="sm"
                      variant="outline"
                      onClick={() => {
                        reverseGeocodeVersion.current.origin++;
                        reverseGeocodeVersion.current.destination++;
                        setOrigin("");
                        setDestination("");
                        setOriginPoint(null);
                        setDestinationPoint(null);
                        setOriginSuggestions([]);
                        setDestinationSuggestions([]);
                        setRouteQuote(null);
                        setRouteError(null);
                        setPicking("origin");
                        setSuccessJobId(null);
                        setSuccessCampaignCount(null);
                        setNotes("");
                        setPriceMode("auto");
                        setForceRealCommission(false);
                      }}
                    >
                      Nueva prueba
                    </Button>
                  </div>
                ) : null}
                <details className="tt-lab-v4-advanced mt-3 rounded-xl border border-border/55 bg-background/40 admin-graphite-inset">
                  <summary className="cursor-pointer px-3 py-3 text-xs font-semibold text-muted-foreground">
                    Opciones avanzadas · precio manual, observaciones y comisión
                  </summary>
                  <div className="grid gap-3 border-t border-border/40 p-3 sm:grid-cols-2">
                    <label className="space-y-1 text-xs text-muted-foreground">
                      <span>Precio de carrera</span>
                      <select
                        value={priceMode}
                        onChange={(e) => setPriceMode(e.target.value as "auto" | "manual")}
                        className="h-10 w-full rounded-lg border border-border bg-background px-3 text-sm text-foreground admin-graphite-control"
                      >
                        <option value="auto">Automático · tarifa oficial</option>
                        <option value="manual">Manual · solo prueba</option>
                      </select>
                    </label>
                    {priceMode === "manual" ? (
                      <label className="space-y-1 text-xs text-muted-foreground">
                        <span>Importe manual (CUP)</span>
                        <input
                          type="number"
                          min="1"
                          max="100000"
                          step="1"
                          value={price}
                          onChange={(e) => setPrice(e.target.value)}
                          className="h-10 w-full rounded-lg border border-border bg-background px-3 text-sm text-foreground admin-graphite-control"
                        />
                      </label>
                    ) : (
                      <p className="self-center text-xs text-muted-foreground">
                        El importe oficial se muestra en el resumen del recorrido.
                      </p>
                    )}
                    <label className="space-y-1 text-xs text-muted-foreground">
                      <span>Observaciones (opcional)</span>
                      <input
                        value={notes}
                        onChange={(e) => setNotes(e.target.value)}
                        maxLength={1000}
                        placeholder="Añadir nota de prueba"
                        className="h-10 w-full rounded-lg border border-border bg-background px-3 text-sm text-foreground admin-graphite-control"
                      />
                    </label>
                    <label className="tt-lab-v4-risk flex items-center justify-between gap-3 rounded-lg border border-amber-400/15 px-3 py-2 text-xs text-amber-200">
                      <span>Comisión real (puede afectar el saldo del conductor)</span>
                      <Switch
                        checked={forceRealCommission}
                        disabled={!canManage || !canManagePayments || broadcastMode}
                        onCheckedChange={setForceRealCommission}
                        aria-label="Probar comisión real"
                      />
                    </label>
                  </div>
                </details>
              </div>
              <div className="tt-lab-v4-route mt-3 space-y-2">
                <MarketplaceTestRouteMap
                  projectId={projectId}
                  origin={originPoint}
                  destination={destinationPoint}
                  route={validQuote?.routePoints ?? []}
                  picking={picking}
                  onPick={(kind, lat, lon) => {
                    void pickFromMap(kind, lat, lon);
                  }}
                />
              </div>
            </section>
          </div>
          <section
            className="tt-lab-v4-history min-w-0 rounded-2xl border border-border/60 bg-background/45 p-4 admin-graphite-inset"
            aria-label="Historial de pruebas"
          >
            <div className="flex flex-wrap items-center justify-between gap-3">
              <button
                type="button"
                aria-expanded={historyOpen}
                aria-controls="test-history-list"
                onClick={() => setHistoryOpen((v) => !v)}
                className="inline-flex min-h-10 items-center gap-2 text-sm font-semibold text-foreground"
              >
                <Clock3 className="h-4 w-4 text-violet-300" />
                Historial de pruebas{" "}
                {historyOpen ? (
                  <ChevronDown className="h-4 w-4" />
                ) : (
                  <ChevronRight className="h-4 w-4" />
                )}
              </button>
              <span className="text-xs text-muted-foreground">
                {historyOpen ? `En esta página: ${activeCount} activas · ${completeCount} terminadas` : "Consultar carreras de prueba anteriores"}
              </span>
            </div>
            {historyOpen && (
              <div id="test-history-list" className="mt-3">
                <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
                  <label className="flex items-center gap-2 text-xs text-muted-foreground">
                    Estado
                    <select
                      value={historyFilter}
                      onChange={(e) => {
                        setHistoryFilter(e.target.value);
                        setHistoryCursors([null]);
                        setHistoryPage(0);
                      }}
                      className="h-9 rounded-lg border border-border bg-background px-3 text-sm text-foreground admin-graphite-control"
                    >
                      <option value="all">Todos</option>
                      <option value="published">Publicadas</option>
                      <option value="accepted">Aceptadas</option>
                      <option value="settled">Liquidadas</option>
                      <option value="completed">Completadas</option>
                      <option value="expired">Expiradas</option>
                    </select>
                  </label>
                  <div className="flex flex-wrap gap-2">
                    <Button
                      variant="outline"
                      size="sm"
                      onClick={() => void history.refetch()}
                      disabled={history.isFetching}
                    >
                      Actualizar
                    </Button>
                    {canManage && (
                      <Button
                        variant="outline"
                        size="sm"
                        className="border-rose-400/30 text-rose-300 hover:text-rose-200"
                        disabled={clean.isPending}
                        onClick={() => clean.mutate()}
                      >
                        <Trash2 className="mr-1.5 h-3.5 w-3.5" />
                        Limpiar pruebas
                      </Button>
                    )}
                  </div>
                </div>
                {history.isLoading && (
                  <p className="py-4 text-sm text-muted-foreground">Consultando historial…</p>
                )}
                {history.isError && (
                  <p role="alert" className="py-4 text-sm text-rose-200">
                    {errorMessage(history.error)}
                  </p>
                )}
                {history.isSuccess && historyVisible.length === 0 && (
                  <p className="py-4 text-sm text-muted-foreground">
                    No hay carreras con ese filtro.
                  </p>
                )}
                <div className="space-y-1.5">
                  {historyVisible.map((job) => {
                    const expanded = expandedJobs.includes(job.job_id);
                    return (
                      <div
                        key={job.job_id}
                        className="overflow-hidden rounded-xl border border-border/55 bg-background/55 admin-graphite-inset"
                      >
                        <button
                          type="button"
                          aria-expanded={expanded}
                          onClick={() =>
                            setExpandedJobs((all) =>
                              expanded
                                ? all.filter((id) => id !== job.job_id)
                                : [...all, job.job_id],
                            )
                          }
                          className="flex w-full flex-wrap items-center gap-x-4 gap-y-2 px-3 py-3 text-left hover:bg-muted/20 focus-visible:outline focus-visible:outline-2 focus-visible:outline-cyan-400"
                        >
                          <span className="min-w-[95px] text-xs text-muted-foreground">
                            {new Date(job.created_at).toLocaleString("es", {
                              day: "2-digit",
                              month: "2-digit",
                              hour: "2-digit",
                              minute: "2-digit",
                            })}
                          </span>
                          <span
                            className="min-w-0 flex-1 basis-40 truncate text-sm font-medium text-foreground"
                            title={`${job.origin_text} → ${job.destination_text}`}
                          >
                            {job.origin_text} → {job.destination_text}
                          </span>
                          <span className="text-sm font-semibold tabular-nums text-foreground">
                            {Number(job.final_price).toLocaleString("es")} CUP
                          </span>
                          <span className="rounded-lg border border-cyan-400/15 bg-cyan-400/[0.04] px-2 py-1 text-xs text-cyan-200">
                            {job.deleted ? "Eliminada" : labelFor(job.status)}
                          </span>
                          {expanded ? (
                            <ChevronDown className="h-4 w-4 text-muted-foreground" />
                          ) : (
                            <ChevronRight className="h-4 w-4 text-muted-foreground" />
                          )}
                        </button>
                        {expanded && (
                          <div className="grid gap-2 border-t border-border/50 px-3 py-3 text-xs text-muted-foreground sm:grid-cols-2">
                            <p>
                              <strong className="text-foreground">Servicio:</strong>{" "}
                              {labelFor(job.service_code)}
                            </p>
                            <p>
                              <strong className="text-foreground">Destinatarios:</strong>{" "}
                              {job.recipient_count} ({labelFor(job.destination_mode)})
                            </p>
                            <p className="sm:col-span-2">
                              <strong className="text-foreground">Conductores:</strong>{" "}
                              {job.recipients.map((r) => r.display_name).join(", ") ||
                                "No disponibles"}
                            </p>
                            <p>
                              <strong className="text-foreground">Avisos en servidor:</strong>{" "}
                              {job.notification_status.length}
                            </p>
                            <p>
                              <strong className="text-foreground">Estado de envío:</strong>{" "}
                              {job.notification_status.map((n) => n.delivery_status).join(", ") ||
                                "Sin registro"}
                            </p>
                            <div className="sm:col-span-2">
                              <Button
                                type="button"
                                variant="outline"
                                size="sm"
                                onClick={() => onOpenJob(job.job_id)}
                              >
                                Ver carrera completa
                              </Button>
                            </div>
                          </div>
                        )}
                      </div>
                    );
                  })}
                </div>
                <div className="mt-3 flex flex-wrap items-center justify-between gap-3 border-t border-border/40 pt-3 text-xs text-muted-foreground">
                  <span>
                    {historyVisible.length
                      ? `Página ${historyPage + 1} · ${historyVisible.length} operaciones`
                      : "Sin resultados"}
                  </span>
                  <div className="flex gap-2">
                    <Button
                      variant="outline"
                      size="sm"
                      disabled={historyPage === 0}
                      onClick={() => setHistoryPage((p) => Math.max(0, p - 1))}
                    >
                      Anterior
                    </Button>
                    <Button
                      variant="outline"
                      size="sm"
                      disabled={
                        !history.data?.has_more ||
                        !history.data?.next_created_at ||
                        !history.data?.next_job_id
                      }
                      onClick={() => {
                        if (!history.data?.next_created_at || !history.data?.next_job_id) return;
                        setHistoryCursors((list) => [
                          ...list.slice(0, historyPage + 1),
                          {
                            createdAt: history.data.next_created_at!,
                            jobId: history.data.next_job_id!,
                          },
                        ]);
                        setHistoryPage((p) => p + 1);
                      }}
                    >
                      Siguiente
                    </Button>
                  </div>
                </div>
              </div>
            )}
          </section>
        </>
      ) : null}
      </div>
    </section>
  );
}
