import { MarketplaceDispatchReference } from "@/features/admin/MarketplaceDispatchReference";
import { useEffect, useRef, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { CalendarClock, RefreshCw, ShieldCheck } from "lucide-react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { effectiveHavanaTimeZone, formatHavanaLocalInput } from "@/lib/havana-official-time";
import {
  MAX_RESERVATION_DURATION_MINUTES,
  MIN_RESERVATION_DURATION_MINUTES,
  scheduledDurationMinutes,
  scheduledPickupIso,
  scheduledPriceCUP,
} from "@/lib/marketplace-scheduled-assignment";
import { getSupabaseClient } from "@/lib/supabase";
import { useMarketplaceServerClock } from "@/lib/use-marketplace-server-clock";

type Location = { text: string; lat: number; lon: number };
type Driver = { id: string; display_name: string };
type Status = "pending" | "accepted" | "rejected" | "expired" | "cancelled";
type Reservation = {
  id: string;
  status: Status;
  customer_display_name: string;
  driver_display_name: string;
  market_job_id?: string | null;
  commercial_mode?: boolean;
  route_verified?: boolean;
  customer_confirmed?: boolean;
  driver_id: string;
  vehicle_code: string;
  reassigned_from_id?: string | null;
  reassigned_to_id?: string | null;
  origin_text: string;
  destination_text: string;
  pickup_at: string;
  duration_minutes: number;
  price_cup: number;
};

const statusLabels: Record<Status, string> = {
  pending: "Pendiente del conductor",
  accepted: "Confirmada por el conductor",
  rejected: "Rechazada por el conductor",
  expired: "Vencida sin confirmación",
  cancelled: "Cancelada",
};
const statusStyle: Record<Status, string> = {
  pending: "border-amber-400/30 bg-amber-500/10",
  accepted: "border-emerald-400/30 bg-emerald-500/10",
  rejected: "border-rose-400/30 bg-rose-500/10",
  expired: "border-border/80 bg-muted",
  cancelled: "border-border/80 bg-muted",
};

const labels: Record<string, string> = {
  SCHEDULED_ASSIGNMENT_INVALID_PRICE: "Introduce un importe entero entre 1 y 100.000 CUP.",
  SCHEDULED_ASSIGNMENT_INVALID_DURATION: "La duración debe ser de 5 a 720 minutos.",
  SCHEDULED_ASSIGNMENT_INVALID_ROUTE: "Comprueba los puntos de origen y destino en el mapa.",
  SCHEDULED_ASSIGNMENT_CUSTOMER_NOT_FOUND: "No se encontró la ficha del cliente en este proyecto.",
  SCHEDULED_ASSIGNMENT_DRIVER_INELIGIBLE:
    "El conductor no está habilitado para esta modalidad. Actualiza la lista y elige otro.",
  SCHEDULED_ASSIGNMENT_DRIVER_OVERLAP: "El conductor ya tiene una reserva en ese horario.",
  SCHEDULED_ASSIGNMENT_CUSTOMER_OVERLAP: "El cliente ya tiene una reserva en ese horario.",
  SCHEDULED_ASSIGNMENT_INVALID_PICKUP:
    "Selecciona una recogida futura en Cuba con hasta 180 días de antelación.",
  SCHEDULED_ASSIGNMENT_IDEMPOTENCY_CONFLICT:
    "La solicitud ya se usó con otros datos. Revisa los datos e inténtalo de nuevo.",
  SCHEDULED_ASSIGNMENT_NOT_FOUND: "No se encontró la reserva. Actualiza la lista.",
  SCHEDULED_ASSIGNMENT_NOT_PENDING: "La reserva ya cambió de estado. Actualiza la lista.",
  SCHEDULED_ASSIGNMENT_NOT_REASSIGNABLE:
    "Esta reserva ya no está disponible para reasignar. Actualiza la lista.",
  SCHEDULED_ASSIGNMENT_NOT_CANCELLABLE:
    "La reserva cambió y ya no se puede cancelar desde esta vista.",
  PERMISSION_DENIED: "Tu rol no permite gestionar reservas.",
};

function errorLabel(error: unknown) {
  const code =
    typeof error === "object" && error !== null && "message" in error ? String(error.message) : "";
  return (
    Object.entries(labels).find(([key]) => code.includes(key))?.[1] ??
    "No se pudo completar la operación. Actualiza la lista y vuelve a intentarlo."
  );
}

async function rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await getSupabaseClient().rpc(name, args);
  if (error) throw error;
  return data as T;
}

function cubaPickup(value: string) {
  const date = new Date(value);
  if (!Number.isFinite(date.getTime())) return "Hora no disponible";
  return new Intl.DateTimeFormat("es-CU", {
    timeZone: effectiveHavanaTimeZone(date),
    dateStyle: "medium",
    timeStyle: "short",
  }).format(date);
}

const cup = (value: number) =>
  `${new Intl.NumberFormat("es-CU", { maximumFractionDigits: 0 }).format(value)} CUP`;

export default function MarketplaceScheduledAssignmentPanel({
  active,
  projectId,
  customer,
  origin,
  destination,
  vehicleCode,
  vehicleLabel,
  notes,
  onNextSegment,
  onOpenJob,
  focusAssignmentId,
}: {
  active: boolean;
  projectId: string;
  customer: { id: string; display_name: string } | null;
  origin: Location | null;
  destination: Location | null;
  vehicleCode: string;
  vehicleLabel: string;
  notes: string;
  onNextSegment: () => void;
  onOpenJob: (jobId: string) => void;
  focusAssignmentId?: string;
}) {
  const queryClient = useQueryClient();
  const clock = useMarketplaceServerClock(active);
  const [pickup, setPickup] = useState("");
  const [price, setPrice] = useState("");
  const [duration, setDuration] = useState("30");
  const [driverId, setDriverId] = useState("");
  const [reassignItem, setReassignItem] = useState<Reservation | null>(null);
  const [reassignPickup, setReassignPickup] = useState("");
  const [reassignDriverId, setReassignDriverId] = useState("");
  const [reassignedIds, setReassignedIds] = useState<string[]>([]);
  const [confirmationId, setConfirmationId] = useState<string | null>(null);
  const [confirmationChannel, setConfirmationChannel] = useState("phone");
  const [saved, setSaved] = useState<{ fingerprint: string; id: string } | null>(null);
  const request = useRef(new Map<string, string>());
  const focusedAssignment = useRef<string | null>(null);
  const listKey = ["care-scheduled-assignments", projectId] as const;
  const drivers = useQuery({
    queryKey: ["care-scheduled-drivers", projectId, vehicleCode],
    queryFn: () =>
      rpc<Driver[]>("admin_list_marketplace_scheduled_drivers", {
        p_project_id: projectId,
        p_vehicle_code: vehicleCode,
      }),
    enabled: active,
    retry: false,
    staleTime: 30_000,
  });
  const reservations = useQuery({
    queryKey: listKey,
    queryFn: () =>
      rpc<Reservation[]>("admin_list_marketplace_scheduled_assignments", {
        p_project_id: projectId,
      }),
    enabled: active,
    retry: false,
    refetchInterval: active ? 30_000 : false,
    refetchIntervalInBackground: false,
  });
  useEffect(() => {
    if (!active || !focusAssignmentId) { focusedAssignment.current = null; return; }
    if (focusedAssignment.current === focusAssignmentId || !reservations.data?.some((item) => item.id === focusAssignmentId)) return;
    focusedAssignment.current = focusAssignmentId;
    document.getElementById("dispatch-assignment-"+focusAssignmentId)?.scrollIntoView({block:"center"});
  }, [active, focusAssignmentId, reservations.data]);
  const reassignVehicle = reassignItem?.vehicle_code ?? null;
  const reassignmentDrivers = useQuery({
    queryKey: ["care-scheduled-drivers", projectId, reassignVehicle],
    queryFn: () =>
      rpc<Driver[]>("admin_list_marketplace_scheduled_drivers", {
        p_project_id: projectId,
        p_vehicle_code: reassignVehicle,
      }),
    enabled: active && !!reassignVehicle,
    retry: false,
    staleTime: 30_000,
  });
  const alternatives = (reassignmentDrivers.data ?? []).filter(
    (driver) => driver.id !== reassignItem?.driver_id,
  );
  const replacement = alternatives.find((driver) => driver.id === reassignDriverId);
  const reassignmentIso = scheduledPickupIso(reassignPickup, clock.now);
  const selectedDriver = drivers.data?.find((item) => item.id === driverId);
  const iso = scheduledPickupIso(pickup, clock.now);
  const priceNumber = scheduledPriceCUP(price);
  const minutes = scheduledDurationMinutes(duration);
  const routeReady =
    !!origin &&
    !!destination &&
    origin.text.trim().length > 0 &&
    destination.text.trim().length > 0 &&
    (origin.lat !== destination.lat || origin.lon !== destination.lon);
  const payload =
    customer &&
    routeReady &&
    origin &&
    destination &&
    selectedDriver &&
    !drivers.isError &&
    iso &&
    priceNumber !== null &&
    minutes !== null
      ? {
          p_project_id: projectId,
          p_customer_id: customer.id,
          p_driver_id: selectedDriver.id,
          p_origin_text: origin.text.trim(),
          p_origin_lat: origin.lat,
          p_origin_lng: origin.lon,
          p_destination_text: destination.text.trim(),
          p_destination_lat: destination.lat,
          p_destination_lng: destination.lon,
          p_vehicle_code: vehicleCode,
          p_pickup_at: iso,
          p_duration_minutes: minutes,
          p_price_cup: priceNumber,
          p_notes: notes.trim() || null,
        }
      : null;
  const fingerprint = payload ? JSON.stringify(payload) : "";
  const alreadySaved = saved?.fingerprint === fingerprint;
  const create = useMutation({
    mutationFn: ({ args, key }: { args: NonNullable<typeof payload>; key: string }) =>
      rpc<{ id: string; status: Status }>("admin_create_marketplace_scheduled_assignment", {
        ...args,
        p_idempotency_key: key,
      }),
    onSuccess: (data, variables) => {
      if (!data?.id) {
        toast.error("No se recibió la referencia; puedes reintentar sin duplicar la reserva.");
        return;
      }
      setSaved({ id: data.id, fingerprint: JSON.stringify(variables.args) });
      void queryClient.invalidateQueries({ queryKey: listKey });
      toast.success("Reserva guardada para el conductor seleccionado.");
    },
    onError: (error) => toast.error(errorLabel(error)),
  });
  const verifyRoute = useMutation({
    mutationFn: async (reservationId: string) => {
      const { data, error } = await getSupabaseClient().functions.invoke(
        "marketplace-map-admin-gateway",
        {
          body: {
            operation: "care_scheduled_route_verify_v1",
            project_id: projectId,
            reservation_id: reservationId,
          },
        },
      );
      if (error || !data?.data?.verified_route_id)
        throw error ?? new Error("SCHEDULED_ROUTE_PROOF_STORE_FAILED");
    },
    onSuccess: () => {
      void queryClient.invalidateQueries({ queryKey: listKey });
      toast.success("Ruta verificada. El precio acordado no cambió.");
    },
    onError: () =>
      toast.error("No se pudo verificar la ruta. Revisa el mapa y vuelve a intentarlo."),
  });
  const recordCustomer = useMutation({
    mutationFn: (reservation: Reservation) =>
      rpc("admin_record_marketplace_scheduled_customer_confirmation", {
        p_project_id: projectId,
        p_reservation_id: reservation.id,
        p_price_cup: reservation.price_cup,
        p_pickup_at: reservation.pickup_at,
        p_channel: confirmationChannel,
      }),
    onSuccess: () => {
      setConfirmationId(null);
      void queryClient.invalidateQueries({ queryKey: listKey });
      toast.success("Confirmación registrada. No se envió ningún mensaje.");
    },
    onError: () => toast.error("No se pudo registrar la confirmación. Actualiza la reserva."),
  });

  const cancel = useMutation({
    mutationFn: (id: string) =>
      rpc<{ id: string; status: Status }>("admin_cancel_marketplace_scheduled_assignment", {
        p_project_id: projectId,
        p_assignment_id: id,
      }),
    onSuccess: () => {
      void queryClient.invalidateQueries({ queryKey: listKey });
      toast.success("Reserva cancelada.");
    },
    onError: (error) => {
      void queryClient.invalidateQueries({ queryKey: listKey });
      toast.error(errorLabel(error));
    },
  });

  const reassign = useMutation({
    mutationFn: ({
      id,
      driver,
      timestamp,
      key,
    }: {
      id: string;
      driver: string;
      timestamp: string;
      key: string;
    }) =>
      rpc<{ id: string; status: Status }>("admin_reassign_marketplace_scheduled_assignment", {
        p_project_id: projectId,
        p_assignment_id: id,
        p_new_driver_id: driver,
        p_pickup_at: timestamp,
        p_idempotency_key: key,
      }),
    onSuccess: (data, { id }) => {
      if (!data?.id) {
        toast.error("No se recibió la referencia; intenta de nuevo sin duplicar la reserva.");
        return;
      }
      setReassignedIds((current) => [...current, id]);
      setReassignItem(null);
      void queryClient.invalidateQueries({ queryKey: listKey });
      toast.success("Reserva reasignada. Espera la confirmación del nuevo conductor.");
    },
    onError: (error) => {
      void queryClient.invalidateQueries({ queryKey: listKey });
      toast.error(errorLabel(error));
    },
  });
  const openReassign = (item: Reservation) => {
    const oldTime = new Date(item.pickup_at);
    const now = clock.current();
    setReassignPickup(now !== null && oldTime.getTime() > now ? formatHavanaLocalInput(oldTime) : "");
    setReassignDriverId("");
    setReassignItem(item);
  };
  const confirmReassign = () => {
    if (
      !active ||
      !reassignItem ||
      !replacement ||
      !reassignmentIso ||
      reassign.isPending ||
      reassignmentDrivers.isError
    )
      return;
    if (scheduledPickupIso(reassignPickup, clock.current()) !== reassignmentIso) {
      return toast.error("Selecciona una recogida futura válida en Cuba.");
    }
    if (
      !window.confirm(
        `¿Reasignar solo a ${replacement.display_name}?\n\n${cubaPickup(reassignmentIso)} (hora de Cuba) · ${cup(reassignItem.price_cup)}\nNo se avisará a la flota.`,
      )
    )
      return;
    if (scheduledPickupIso(reassignPickup, clock.current()) !== reassignmentIso) {
      return toast.error("La hora de recogida cambió o no se pudo comprobar. Actualiza la hora del servidor.");
    }
    const keyFingerprint = JSON.stringify([
      "reassign",
      projectId,
      reassignItem.id,
      replacement.id,
      reassignmentIso,
    ]);
    const key = request.current.get(keyFingerprint) ?? crypto.randomUUID();
    request.current.set(keyFingerprint, key);
    reassign.mutate({
      id: reassignItem.id,
      driver: replacement.id,
      timestamp: reassignmentIso,
      key,
    });
  };

  const confirm = () => {
    if (
      !active ||
      !payload ||
      !iso ||
      !selectedDriver ||
      !customer ||
      alreadySaved ||
      create.isPending
    )
      return;
    if (scheduledPickupIso(pickup, clock.current()) !== iso) return toast.error("La recogida debe ser futura según la hora del servidor.");
    const ok = window.confirm(
      `¿Programar este tramo para ${customer.display_name}?\n\n${payload.p_origin_text} → ${payload.p_destination_text}\n${cubaPickup(iso)} (hora de Cuba)\n${vehicleLabel} · ${cup(payload.p_price_cup)}\nConductor: ${selectedDriver.display_name}\n\nSolo ese conductor verá la reserva. No se publicará en el radar.`,
    );
    if (!ok) return;
    if (scheduledPickupIso(pickup, clock.current()) !== iso) {
      return toast.error("La recogida ya no es futura o la hora del servidor no está disponible.");
    }
    const key = request.current.get(fingerprint) ?? crypto.randomUUID();
    request.current.set(fingerprint, key);
    create.mutate({ args: payload, key });
  };

  return (
    <section
      hidden={!active}
      aria-labelledby="care-scheduled-title"
      className="admin-graphite-panel space-y-4 rounded-[22px] border border-border/60 p-3 sm:p-4"
    >
      <header className="space-y-1">
        <h3
          id="care-scheduled-title"
          className="flex items-center gap-2 text-lg font-semibold text-foreground"
        >
          <CalendarClock aria-hidden="true" className="size-5 text-primary" /> 03 · Programar y
          asignar
        </h3>
        <p className="text-sm text-muted-foreground">
          Una reserva por tramo. Solo la verá el conductor elegido.
        </p>
      </header>
      <div className="grid gap-3 sm:grid-cols-2">
        <div className="min-w-0 space-y-1.5">
          <Label htmlFor="care-scheduled-pickup">Recogida (hora de Cuba)</Label>
          <Input
            id="care-scheduled-pickup"
            type="datetime-local"
            value={pickup}
            aria-invalid={clock.now !== null && pickup !== "" && !iso}
            onChange={(event) => setPickup(event.target.value)}
            className="admin-graphite-control h-11 min-w-0"
          />
        </div>
        <div className="min-w-0 space-y-1.5">
          <Label htmlFor="care-scheduled-price">Precio del tramo (CUP)</Label>
          <Input
            id="care-scheduled-price"
            type="text"
            inputMode="numeric"
            maxLength={6}
            value={price}
            aria-invalid={price !== "" && priceNumber === null}
            placeholder="Importe acordado"
            onChange={(event) => setPrice(event.target.value)}
            className="admin-graphite-control h-11 min-w-0"
          />
        </div>
        <div className="min-w-0 space-y-1.5">
          <Label htmlFor="care-scheduled-duration">Duración estimada (min)</Label>
          <Input
            id="care-scheduled-duration"
            type="number"
            min={MIN_RESERVATION_DURATION_MINUTES}
            max={MAX_RESERVATION_DURATION_MINUTES}
            step={1}
            value={duration}
            aria-invalid={duration !== "" && minutes === null}
            onChange={(event) => setDuration(event.target.value)}
            className="admin-graphite-control h-11 min-w-0"
          />
        </div>
        <div className="min-w-0 space-y-1.5">
          <Label htmlFor="care-scheduled-driver">Conductor · {vehicleLabel}</Label>
          <select
            id="care-scheduled-driver"
            value={selectedDriver?.id ?? ""}
            onChange={(event) => setDriverId(event.target.value)}
            className="admin-graphite-control h-11 w-full min-w-0 rounded-xl border border-border px-3 text-sm"
            disabled={drivers.isPending || drivers.isError || !drivers.data?.length}
          >
            <option value="">Selecciona un conductor</option>
            {(drivers.data ?? []).map((driver) => (
              <option key={driver.id} value={driver.id}>
                {driver.display_name}
              </option>
            ))}
          </select>
        </div>
      </div>
      <div className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
        {drivers.isPending ? (
          <span role="status">Cargando conductores…</span>
        ) : drivers.isError ? (
          <span role="alert">No se pudieron cargar los conductores.</span>
        ) : !drivers.data?.length ? (
          <span>No hay conductores habilitados para esta modalidad.</span>
        ) : null}
        <Button
          type="button"
          size="sm"
          variant="ghost"
          disabled={drivers.isFetching}
          className="min-h-11 gap-1 sm:min-h-8"
          onClick={() => void drivers.refetch()}
        >
          <RefreshCw aria-hidden="true" className="size-3.5" /> Actualizar conductores
        </Button>
      </div>
      {!customer ? (
        <p className="text-xs text-muted-foreground">
          Identifica un cliente existente por teléfono. Esta opción no crea fichas.
        </p>
      ) : null}
      {!routeReady ? (
        <p className="text-xs text-muted-foreground">Marca la recogida y el destino en el mapa.</p>
      ) : null}
      {clock.now === null ? (
        <div role={clock.syncing ? "status" : "alert"} className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
          <span>{clock.syncing ? "Comprobando la hora de Cuba con el servidor…" : "No se pudo comprobar la hora del servidor. Actualízala para programar."}</span>
          <Button type="button" size="sm" variant="ghost" onClick={clock.refresh}>Actualizar hora</Button>
        </div>
      ) : (
        <p className="text-xs text-muted-foreground">Hora de Cuba verificada: {formatHavanaLocalInput(new Date(clock.now)).replace("T", " · ")}</p>
      )}
      {clock.now !== null && pickup && !iso ? (
        <p role="alert" className="text-xs text-muted-foreground">
          Elige una recogida futura, hasta 180 días, en hora de Cuba.
        </p>
      ) : null}
      {price && priceNumber === null ? (
        <p role="alert" className="text-xs text-muted-foreground">
          Escribe un importe entero entre 1 y 100.000 CUP.
        </p>
      ) : null}
      {duration && minutes === null ? (
        <p role="alert" className="text-xs text-muted-foreground">
          Indica entre 5 y 720 minutos.
        </p>
      ) : null}
      <div className="space-y-2">
        <Button
          type="button"
          onClick={confirm}
          disabled={!payload || alreadySaved || create.isPending}
          className="min-h-11 w-full gap-2"
        >
          <ShieldCheck aria-hidden="true" className="size-4" />{" "}
          {create.isPending ? "Guardando reserva…" : "Guardar reserva para el conductor"}
        </Button>
        {alreadySaved ? (
          <div className="space-y-2" role="status">
            <p className="break-words text-xs">Reserva guardada. Revisa su estado abajo.</p>
            <Button
              type="button"
              size="sm"
              variant="outline"
              className="min-h-11 sm:min-h-8"
              onClick={() => {
                setPickup("");
                setPrice("");
                setDuration("30");
                setDriverId("");
                setSaved(null);
                onNextSegment();
              }}
            >
              Preparar otro tramo
            </Button>
          </div>
        ) : null}
      </div>

      <div
        aria-labelledby="care-scheduled-list"
        className="space-y-2 border-t border-border/60 pt-3"
      >
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h4 id="care-scheduled-list" className="font-semibold text-foreground">
            Reservas y confirmaciones
          </h4>
          <Button
            type="button"
            size="sm"
            variant="ghost"
            onClick={() => void reservations.refetch()}
            disabled={reservations.isFetching}
            className="min-h-11 gap-1 sm:min-h-8"
          >
            <RefreshCw aria-hidden="true" className="size-3.5" /> Actualizar reservas
          </Button>
        </div>
        {reservations.isPending ? (
          <p role="status" className="text-sm text-muted-foreground">
            Cargando reservas…
          </p>
        ) : null}
        {reservations.isError ? (
          <p role="alert" className="text-sm text-muted-foreground">
            No se pudieron cargar las reservas. Intenta actualizarlas.
          </p>
        ) : null}
        {reservations.isSuccess && !reservations.data?.length ? (
          <p className="text-sm text-muted-foreground">Todavía no hay reservas.</p>
        ) : null}
        {!!reservations.data?.length && (
          <ul className="divide-y divide-border/60">
            {reservations.data.map((item,index) => (
              <li key={item.id} id={"dispatch-assignment-"+item.id} className={"space-y-1 py-2.5 text-sm "+(focusAssignmentId===item.id?"rounded-lg ring-2 ring-cyan-400/40":"")}>
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <strong className="min-w-0 break-words">
                    {cubaPickup(item.pickup_at)} · {cup(item.price_cup)}
                  </strong>
                  <span
                    className={`rounded-full border px-2 py-1 text-xs font-medium ${statusStyle[item.status] ?? "border-border/80 bg-muted"}`}
                  >
                    {statusLabels[item.status] ?? "Estado no disponible"}
                  </span>
                </div>
                <p className="break-words">
                  {item.origin_text} → {item.destination_text}
                </p>
                {(index<12 || item.id===focusAssignmentId || item.id===saved?.id) ? <MarketplaceDispatchReference projectId={projectId} kind="assignment" id={item.id} /> : null}
                <p className="break-words text-xs text-muted-foreground">
                  {item.customer_display_name} · {item.driver_display_name}
                </p>
                {item.status === "pending" && item.commercial_mode ? (
                  <div className="space-y-2">
                    <div className="flex flex-wrap gap-2">
                      {item.route_verified ? (
                        <span>Ruta verificada</span>
                      ) : (
                        <Button
                          type="button"
                          size="sm"
                          variant="outline"
                          disabled={verifyRoute.isPending}
                          onClick={() => verifyRoute.mutate(item.id)}
                        >
                          Verificar ruta
                        </Button>
                      )}
                      {item.customer_confirmed ? (
                        <span>Cliente confirmó precio y hora</span>
                      ) : (
                        <Button
                          type="button"
                          size="sm"
                          variant="outline"
                          disabled={recordCustomer.isPending}
                          onClick={() => {
                            setConfirmationChannel("phone");
                            setConfirmationId(item.id);
                          }}
                        >
                          Registrar confirmación del cliente
                        </Button>
                      )}
                    </div>
                    {confirmationId === item.id && !item.customer_confirmed ? (
                      <div className="space-y-2 rounded-md border border-border/60 p-2">
                        <p>
                          Registra esto solo si el cliente ya aceptó {cup(item.price_cup)}
                          {" y la recogida de "}
                          {cubaPickup(item.pickup_at)}.
                        </p>
                        <Label htmlFor={`care-confirmation-channel-${item.id}`}>
                          Canal de confirmación
                        </Label>
                        <select
                          id={`care-confirmation-channel-${item.id}`}
                          value={confirmationChannel}
                          onChange={(event) => setConfirmationChannel(event.target.value)}
                        >
                          <option value="phone">Llamada</option>
                          <option value="whatsapp">WhatsApp</option>
                          <option value="sms">SMS</option>
                          <option value="in_person">En persona</option>
                        </select>
                        <div className="flex flex-wrap gap-2">
                          <Button
                            type="button"
                            size="sm"
                            disabled={recordCustomer.isPending}
                            onClick={() => recordCustomer.mutate(item)}
                          >
                            Sí, el cliente aceptó
                          </Button>
                          <Button
                            type="button"
                            size="sm"
                            variant="ghost"
                            disabled={recordCustomer.isPending}
                            onClick={() => setConfirmationId(null)}
                          >
                            Volver
                          </Button>
                        </div>
                      </div>
                    ) : null}
                  </div>
                ) : null}
                {item.status === "accepted" && item.market_job_id ? (
                  <div className="space-y-1">
                    <Button
                      type="button"
                      size="sm"
                      variant="outline"
                      className="min-h-11 sm:min-h-8"
                      onClick={() => {
                        if (item.market_job_id) onOpenJob(item.market_job_id);
                      }}
                    >
                      Ver carrera
                    </Button>
                    <p className="text-xs text-muted-foreground">
                      Desde la carrera puedes usar el flujo habitual de contacto con el cliente.
                    </p>
                  </div>
                ) : item.status === "accepted" ? (
                  <p className="text-xs text-muted-foreground">
                    El conductor confirmó la reserva. Todavía no hay una carrera vinculada.
                  </p>
                ) : null}
                {item.status === "rejected" ? (
                  <p className="text-xs text-muted-foreground">No se envió a la flota.</p>
                ) : null}
                {item.reassigned_to_id || reassignedIds.includes(item.id) ? (
                  <p className="text-xs text-muted-foreground">
                    Tiene una reasignación en el historial.
                  </p>
                ) : (item.status === "rejected" || item.status === "expired") &&
                  reassignItem?.id !== item.id ? (
                  <Button
                    type="button"
                    size="sm"
                    variant="outline"
                    className="min-h-11 sm:min-h-8"
                    disabled={reassign.isPending}
                    onClick={() => openReassign(item)}
                  >
                    Reasignar a otro conductor
                  </Button>
                ) : null}
                {reassignItem?.id === item.id && !item.reassigned_to_id ? (
                  <div className="admin-graphite-inset mt-2 space-y-2 rounded-xl border border-border/70 p-3">
                    <p className="text-xs text-muted-foreground">
                      Se conservan la ruta, la duración y el precio. Solo la verá el nuevo
                      conductor.
                    </p>
                    <div className="grid gap-3 sm:grid-cols-2">
                      <div className="min-w-0 space-y-1">
                        <Label htmlFor="care-reassign-pickup">Recogida (hora de Cuba)</Label>
                        <Input
                          id="care-reassign-pickup"
                          type="datetime-local"
                          value={reassignPickup}
                          aria-invalid={clock.now !== null && reassignPickup !== "" && !reassignmentIso}
                          disabled={reassign.isPending}
                          onChange={(event) => setReassignPickup(event.target.value)}
                          className="admin-graphite-control h-11 min-w-0"
                        />
                      </div>
                      <div className="min-w-0 space-y-1">
                        <Label htmlFor="care-reassign-driver">Nuevo conductor</Label>
                        <select
                          id="care-reassign-driver"
                          value={replacement?.id ?? ""}
                          onChange={(event) => setReassignDriverId(event.target.value)}
                          className="admin-graphite-control h-11 w-full min-w-0 rounded-xl border border-border px-3 text-sm"
                          disabled={
                            reassign.isPending ||
                            reassignmentDrivers.isError ||
                            !alternatives.length
                          }
                        >
                          <option value="">Selecciona un conductor</option>
                          {alternatives.map((driver) => (
                            <option key={driver.id} value={driver.id}>
                              {driver.display_name}
                            </option>
                          ))}
                        </select>
                      </div>
                    </div>
                    {reassignmentDrivers.isPending ? (
                      <p role="status" className="text-xs text-muted-foreground">
                        Buscando conductores…
                      </p>
                    ) : null}
                    {reassignmentDrivers.isSuccess && !alternatives.length ? (
                      <p className="text-xs text-muted-foreground">
                        No hay otro conductor habilitado para esta modalidad.
                      </p>
                    ) : null}
                    {reassignmentDrivers.isError ? (
                      <p role="alert" className="text-xs text-muted-foreground">
                        No se pudieron cargar los conductores.
                      </p>
                    ) : null}
                    <div className="flex flex-wrap gap-2">
                      <Button
                        type="button"
                        size="sm"
                        className="min-h-11 sm:min-h-8"
                        disabled={
                          !reassignmentIso ||
                          !replacement ||
                          reassignmentDrivers.isError ||
                          reassign.isPending
                        }
                        onClick={confirmReassign}
                      >
                        {reassign.isPending ? "Reasignando…" : "Confirmar reasignación"}
                      </Button>
                      <Button
                        type="button"
                        size="sm"
                        variant="ghost"
                        className="min-h-11 sm:min-h-8"
                        disabled={reassign.isPending}
                        onClick={() => setReassignItem(null)}
                      >
                        Volver
                      </Button>
                      {reassignmentDrivers.isError ? (
                        <Button
                          type="button"
                          size="sm"
                          variant="ghost"
                          className="min-h-11 sm:min-h-8"
                          onClick={() => void reassignmentDrivers.refetch()}
                        >
                          Reintentar
                        </Button>
                      ) : null}
                    </div>
                  </div>
                ) : null}
                {(item.status === "pending" || item.status === "accepted") &&
                !item.market_job_id &&
                clock.now !== null && Date.parse(item.pickup_at) > clock.now ? (
                  <Button
                    type="button"
                    size="sm"
                    variant="ghost"
                    className="min-h-11 sm:min-h-8"
                    disabled={cancel.isPending}
                    onClick={() => {
                      if (
                        window.confirm(
                          `¿Cancelar la reserva de ${cubaPickup(item.pickup_at)} para ${item.customer_display_name}?`,
                        )
                      ) {
                        cancel.mutate(item.id);
                      }
                    }}
                  >
                    Cancelar reserva
                  </Button>
                ) : null}
              </li>
            ))}
          </ul>
        )}
      </div>
    </section>
  );
}
