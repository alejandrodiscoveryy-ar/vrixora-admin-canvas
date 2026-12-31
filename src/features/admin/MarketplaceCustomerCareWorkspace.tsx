import { type KeyboardEvent, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import {
  ArrowRight, CalendarClock, CheckCircle2, Clock3, Headphones, History, MapPin,
  MessageCircle, Navigation, Phone, Plus, Route, Send, ShieldCheck, UserRound, Users,
} from "lucide-react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { getSupabaseClient } from "@/lib/supabase";
import { useSupabaseAuth } from "@/lib/supabase-auth";
import { readScheduledAssignmentReadiness } from "@/lib/marketplace-scheduled-readiness.mjs";
import AdminWhatsAppOpenChooser from "@/features/admin/AdminWhatsAppOpenChooser";
import { driverWhatsAppLinks } from "@/lib/driver-whatsapp";
import { getMarketplaceOperationalMap } from "@/lib/marketplace-map";
import MarketplaceScheduledAssignmentPanel from "@/features/admin/MarketplaceScheduledAssignmentPanel";
import MarketplaceOpenScheduledOffersPanel from "@/features/admin/MarketplaceOpenScheduledOffersPanel";
import MarketplaceAndroidOpenReservationsControl from "@/features/admin/MarketplaceAndroidOpenReservationsControl";
import { MarketplaceDispatchReference } from "@/features/admin/MarketplaceDispatchReference";
import type { DispatchReferenceMatch } from "@/lib/marketplace-dispatch-reference";
import MarketplaceLiteContactCard from "@/features/admin/MarketplaceLiteContactCard";
import MarketplaceTestRouteMap, { type TestPoint } from "@/features/admin/MarketplaceTestRouteMap";
import { interpretManualWhatsAppMessage } from "@/lib/marketplace-whatsapp-manual.mjs";
import { isPublishedCareComfort, isExactComfortPrice, isExactComfortProof } from "@/lib/marketplace-care-comfort.mjs";

type Stop = "origin" | "destination";
type ServiceCode = "passenger" | "courier" | "cargo";
type VehicleCode = "motorcycle" | "bicitaxi" | "tricycle" | "light_car" | "comfort";
type ConfirmationChannel = "phone" | "whatsapp" | "in_person";
type Customer = { id: string; display_name: string; whatsapp_phone: string; created_at?: string };
type CustomerReply = { found: boolean; phone: string; created?: boolean; customer?: Customer };
type Quote = {
  key: string;
  distanceKm: number;
  durationSeconds: number;
  recommendedPrice: number;
  routePoints: Array<{ lat: number; lon: number }>;
};
type WhatsAppQuote = {
  id: string;
  request_key: string;
  customer_id: string;
  customer_name?: string;
  whatsapp_phone?: string;
  origin_text: string;
  destination_text: string;
  origin_point: { lat: number; lon: number };
  destination_point: { lat: number; lon: number };
  service_code: ServiceCode;
  vehicle_category_code: VehicleCode;
  expected_price: number;
  price_mode?: "platform" | "manual";
  platform_price?: number | null;
  manual_reason?: string | null;
  notes: string | null;
  cargo_weight_kg: number | null;
  passenger_count?: number | null;
  confirmation_channel?: ConfirmationChannel | null;
  confirmation_evidence?: string | null;
  acceptance_facts?: unknown;
  care_immediate_v2?: boolean | null;
  status: "quoted" | "sent" | "accepted" | "published" | "superseded";
  quote_expires_at: string;
};
type Published = {
  job_id: string;
  customer_id: string;
  status: string;
  final_price: number;
  expires_at: string;
  repeated: boolean;
};

const CONFIRMATION_CHANNELS: Record<ConfirmationChannel, string> = {
  phone: "Llamada", whatsapp: "WhatsApp", in_person: "En persona",
};

function savedPassengerCount(saved: WhatsAppQuote): number | null {
  return saved.service_code === "passenger" ? saved.passenger_count ?? 1 : null;
}

const SERVICES: Array<{ value: ServiceCode; label: string }> = [
  { value: "passenger", label: "Pasajeros" },
  { value: "courier", label: "Mensajería" },
  { value: "cargo", label: "Carga" },
];
const VEHICLES: Array<{ value: VehicleCode; label: string }> = [
  { value: "motorcycle", label: "Moto" },
  { value: "bicitaxi", label: "Bicitaxi" },
  { value: "tricycle", label: "Triciclo" },
  { value: "light_car", label: "Auto" },
];
const COMFORT_OPTION = { value: "comfort" as const, label: "Auto Confort" };
function vehicleLabel(code: VehicleCode): string {
  return code === "comfort" ? COMFORT_OPTION.label : VEHICLES.find((item) => item.value === code)?.label ?? code;
}

function phoneE164(value: string): string {
  let phone = value.trim().replace(/[\s()-]/g, "");
  if (/^5\d{7}$/.test(phone)) phone = `+53${phone}`;
  else if (/^535\d{7}$/.test(phone)) phone = `+${phone}`;
  return phone;
}
function validPhone(value: string) { return /^\+[1-9]\d{7,14}$/.test(value); }
function parsePoint(value: unknown): TestPoint | null {
  if (!value || typeof value !== "object") return null;
  const item = value as Record<string, unknown>;
  const lat = Number(item.lat);
  const lon = Number(item.lon);
  if (!Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180) return null;
  return { lat, lon, label: typeof item.label === "string" && item.label.trim() ? item.label.trim() : `${lat.toFixed(5)}, ${lon.toFixed(5)}` };
}
function message(error: unknown): string {
  const code = error instanceof Error ? error.message
    : typeof error === "object" && error !== null && "message" in error
      ? String((error as { message?: unknown }).message ?? "") : "";
  if (!code) return "No fue posible completar la operación.";
  const labels: Record<string, string> = {
    CUSTOMER_PHONE_INVALID: "Introduce un teléfono válido. Por ejemplo, +535XXXXXXX.",
    CUSTOMER_NAME_INVALID: "Introduce el nombre completo del cliente.",
    CARE_CUSTOMER_NOT_FOUND: "La ficha cambió. Busca nuevamente el teléfono.",
    CARE_PRICE_CHANGED: "La tarifa cambió. Actualiza la ruta antes de publicar.",
    CARE_PASSENGER_COUNT_CHANGED: "La cantidad de pasajeros no coincide con la verificación. Actualiza la cotización.",
    CARE_PASSENGER_COUNT_INVALID: "Indica una cantidad de pasajeros válida.",
    CARE_COMFORT_UNAVAILABLE: "Auto Confort no está disponible para esta solicitud. No se utilizará Auto estándar.",
    CARE_COMFORT_PRICE_MISMATCH: "La tarifa verificada no corresponde a Auto Confort. No se publicará la solicitud.",
    CARE_COMFORT_AUTO_PRICING_ONLY: "Auto Confort usa exclusivamente su tarifa oficial independiente.",
    CARE_COMFORT_PROOF_MISMATCH: "La ruta verificada no corresponde a Auto Confort y sus pasajeros.",
    CARE_MANUAL_ADMIN_REQUIRED: "Solo un administrador o propietario puede fijar un precio manual.",
    CARE_MANUAL_PRICE_INVALID: "Indica un importe entre 1 y 100.000 CUP, sin centavos.",
    CARE_MANUAL_REASON_REQUIRED: "Indica el motivo del precio manual.",
    CARE_MANUAL_PRICE_REQUIRES_ADMIN_PUBLICATION: "Esta cotización requiere publicar mediante la opción de precio manual.",
    CARE_IDEMPOTENCY_REUSED: "La solicitud cambió. Pulsa Nueva solicitud y vuelve a intentarlo.",
    PERMISSION_DENIED: "No tienes permisos para esta operación.",
    SMART_PRICING_TARIFF_NOT_CONFIGURED: "No hay una tarifa activa para esa modalidad.",
    WHATSAPP_QUOTE_ROUTE_OR_PRICE_CHANGED: "La ruta o tarifa cambió. Debes enviar una cotización nueva y obtener otra aceptación.",
    WHATSAPP_QUOTE_EXPIRED: "La cotización venció. Prepara y envía otra cotización.",
    WHATSAPP_QUOTE_NOT_ACCEPTED: "Debes registrar primero la aceptación del cliente.",
    WHATSAPP_QUOTE_MUST_BE_SENT_FIRST: "Registra primero que enviaste la cotización por WhatsApp.",
    WHATSAPP_QUOTE_IDEMPOTENCY_CONFLICT: "La solicitud cambió. Prepara una cotización nueva.",
    CARE_BARE_ACCEPTANCE_REQUIRES_WHATSAPP_SENT: "Para registrar solo ACEPTO, marca el envío real por WhatsApp y verifica la respuesta del mismo contacto. En otra vía, describe lo que confirmó el cliente.",
    CARE_BARE_ACCEPTANCE_USE_ATTESTED: "Recarga Atención al cliente y utiliza la confirmación auditada para registrar ACEPTO.",
    CARE_BARE_ACCEPTANCE_RETRY_TRANSACTION: "No se pudo verificar de forma inequívoca la cotización. Reintenta registrar la respuesta real.",
    CARE_BARE_ACCEPTANCE_AMBIGUOUS: "Hay más de una cotización vigente para este cliente. Comprueba cuál aceptó y registra los datos de la respuesta (ruta, cantidad e importe).",
    WHATSAPP_QUOTE_ACCEPTANCE_REQUIRED: "Copia la respuesta con la que el cliente acepta el importe.",
  };
  return Object.entries(labels).find(([key]) => code.includes(key))?.[1] ?? code;
}
async function rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await getSupabaseClient().rpc(name, args);
  if (error) throw error;
  return data as T;
}

export default function MarketplaceCustomerCareWorkspace({
  projectId, canManageContact, canViewCustomers, canManageMarketplace, canRegisterCustomers,
  onOpenCustomer, onOpenJob, dispatchReferenceTarget, onDispatchReferenceHandled,
}: {
  projectId: string;
  canManageContact: boolean;
  canViewCustomers: boolean;
  canManageMarketplace: boolean;
  canRegisterCustomers: boolean;
  onOpenCustomer: (customerId: string) => void;
  onOpenJob: (jobId: string) => void;
  dispatchReferenceTarget?: DispatchReferenceMatch | null;
  onDispatchReferenceHandled?: () => void;
}) {
  const queryClient = useQueryClient();
  const { user, loading: authLoading } = useSupabaseAuth();
  const schedulingActorId = user?.id ?? null;
  const [clientPhone, setClientPhone] = useState("");
  const [clientName, setClientName] = useState("");
  const [registered, setRegistered] = useState<Customer | null>(null);
  const [service, setService] = useState<ServiceCode>("passenger");
  const [vehicle, setVehicle] = useState<VehicleCode>("tricycle");
  const [preferredContact, setPreferredContact] = useState("phone");
  const [notes, setNotes] = useState("");
  const [cargoWeight, setCargoWeight] = useState("");
  const [passengers, setPassengers] = useState("");
  const [origin, setOrigin] = useState("");
  const [destination, setDestination] = useState("");
  const [originPoint, setOriginPoint] = useState<TestPoint | null>(null);
  const [destinationPoint, setDestinationPoint] = useState<TestPoint | null>(null);
  const [picking, setPicking] = useState<Stop | null>("origin");
  const [suggestions, setSuggestions] = useState<Record<Stop, TestPoint[]>>({ origin: [], destination: [] });
  const [quote, setQuote] = useState<Quote | null>(null);
  const [quoteLoading, setQuoteLoading] = useState(false);
  const [quoteError, setQuoteError] = useState<string | null>(null);
  const [published, setPublished] = useState<Published | null>(null);
  const [requestKey, setRequestKey] = useState<string>(() => crypto.randomUUID());
  const currentRequestKey = useRef(requestKey);
  const [scheduledModeSelected, setScheduledModeSelected] = useState(false);
  const [openScheduledModeSelected, setOpenScheduledModeSelected] = useState(false);
  const mayConfigureScheduling = import.meta.env.VITE_ENABLE_SCHEDULED_ASSIGNMENTS === "true"
    && canManageMarketplace && canViewCustomers && !authLoading && !!schedulingActorId;
  const schedulingReadiness = useQuery({
    queryKey: ["care-scheduled-assignments-ready", projectId, schedulingActorId],
    queryFn: () => readScheduledAssignmentReadiness({
      actorId: schedulingActorId,
      getSession: () => getSupabaseClient().auth.getSession(),
      checkReady: () => rpc<boolean>("admin_marketplace_scheduled_assignments_ready", { p_project_id: projectId }),
    }),
    enabled: mayConfigureScheduling,
    placeholderData: undefined,
    retry: false,
    staleTime: 0,
    gcTime: 0,
    refetchOnWindowFocus: false,
  });
  const maySchedule = mayConfigureScheduling && schedulingReadiness.data === true && !schedulingReadiness.isError;
  const privateScheduledMode = maySchedule && scheduledModeSelected;
  const mayConfigureOpenScheduling = import.meta.env.VITE_ENABLE_OPEN_SCHEDULED_OFFERS === "true"
    && canManageMarketplace && canViewCustomers && !authLoading && !!schedulingActorId;
  const openSchedulingReadiness = useQuery({
    queryKey: ["care-open-scheduled-ready", projectId, schedulingActorId],
    queryFn: () => readScheduledAssignmentReadiness({
      actorId:schedulingActorId,
      getSession:()=>getSupabaseClient().auth.getSession(),
      checkReady:()=>rpc<boolean>("admin_marketplace_open_scheduled_ready",{p_project_id:projectId}),
    }),
    enabled:mayConfigureOpenScheduling,retry:false,staleTime:0,gcTime:0,refetchOnWindowFocus:false,
  });
  const mayOpenScheduling = mayConfigureOpenScheduling && openSchedulingReadiness.data===true && !openSchedulingReadiness.isError;
  const openScheduledMode = mayOpenScheduling && openScheduledModeSelected;
  // If open-readiness is lost, preserve future mode (never fallback to live)
  // until the operator explicitly returns to the ordinary request.
  const scheduledMode = privateScheduledMode || openScheduledModeSelected;
  useEffect(() => {
    setScheduledModeSelected(false); setOpenScheduledModeSelected(false);
  }, [projectId, schedulingActorId]);
  // A fresh request can retain the explicitly disabled legacy flow. Once v2
  // was available for this request, any lost/uncertain gate fails closed until
  // the operator explicitly starts a different request.
  const immediatePassengersFlag = import.meta.env.VITE_ENABLE_CARE_IMMEDIATE_PASSENGERS === "true";
  const mayConfigureImmediatePassengers = immediatePassengersFlag
    && canManageMarketplace && canViewCustomers && !authLoading && !!schedulingActorId;
  const checkImmediateReadiness = async () => {
    const actor = schedulingActorId;
    const before = await getSupabaseClient().auth.getSession();
    if (!actor || before.error || before.data.session?.user?.id !== actor)
      throw new Error("No se confirmó la sesión de Asistencia.");
    const ready = await rpc<boolean>("admin_marketplace_care_attested_confirmation_ready", { target_project_id: projectId });
    const after = await getSupabaseClient().auth.getSession();
    if (after.error || after.data.session?.user?.id !== actor || typeof ready !== "boolean")
      throw new Error("No se confirmó el acceso de Asistencia.");
    return ready;
  };
  const immediateReadiness = useQuery({
    queryKey: ["care-immediate-passengers-ready", projectId, schedulingActorId],
    queryFn: checkImmediateReadiness,
    enabled: mayConfigureImmediatePassengers,
    placeholderData: undefined,
    retry: false,
    staleTime: 0,
    gcTime: 0,
    refetchOnWindowFocus: true,
  });
  const immediatePassengersEnabled = mayConfigureImmediatePassengers
    && immediateReadiness.data === true && !immediateReadiness.isError;
  const [immediateV2Started, setImmediateV2Started] = useState(false);
  useEffect(() => {
    if (immediatePassengersEnabled) setImmediateV2Started(true);
  }, [immediatePassengersEnabled]);
  const explicitLegacyReady = immediatePassengersFlag && immediateReadiness.data === false
    && !immediateReadiness.isError && !immediateV2Started;
  const [careTab, setCareTab] = useState<"requests" | "lite-settings">("requests");
  const [whatsappMode, setWhatsappMode] = useState(false);
  useEffect(() => {
    if (!dispatchReferenceTarget) return;
    setCareTab("requests");
    if (dispatchReferenceTarget.entity_kind === "quote") {
      setScheduledModeSelected(false); setOpenScheduledModeSelected(false); setWhatsappMode(true);
    } else if (dispatchReferenceTarget.entity_kind === "open_offer" && mayOpenScheduling) {
      setScheduledModeSelected(false); setOpenScheduledModeSelected(true);
    } else if (dispatchReferenceTarget.entity_kind === "assignment" && maySchedule) {
      setOpenScheduledModeSelected(false); setScheduledModeSelected(true);
    }
  }, [dispatchReferenceTarget, mayOpenScheduling, maySchedule]);
  const [priceMode, setPriceMode] = useState<"platform" | "manual">("platform");
  const [manualPrice, setManualPrice] = useState("");
  const [manualReason, setManualReason] = useState("");
  const manualPriceReadiness = useQuery({
    queryKey: ["care-manual-price-ready", projectId, schedulingActorId],
    queryFn: () => rpc<boolean>("admin_marketplace_care_manual_price_ready", { target_project_id: projectId }),
    enabled: canManageMarketplace && canViewCustomers && !authLoading && !!schedulingActorId,
    retry: false,
    staleTime: 0,
    gcTime: 0,
  });
  const maySetManualPrice = manualPriceReadiness.data === true && !manualPriceReadiness.isError;
  const manualPriceMode = priceMode === "manual";
  const validManualPrice = /^[1-9][0-9]{0,5}$/.test(manualPrice) && Number(manualPrice) <= 100000;
  const validPriceMode = !manualPriceMode || (vehicle !== "comfort" && maySetManualPrice && validManualPrice && manualReason.trim().length >= 3 && manualReason.trim().length <= 240);
  const [whatsappRawMessage, setWhatsappRawMessage] = useState("");
  const [whatsappQuote, setWhatsappQuote] = useState<WhatsAppQuote | null>(null);
  const [legacyQuoteRecovery, setLegacyQuoteRecovery] = useState(false);
  const [priorQuoteId, setPriorQuoteId] = useState<string | null>(null);
  const useImmediateV2 = immediatePassengersEnabled && !legacyQuoteRecovery;
  const immediateFeatureAvailable = !immediatePassengersFlag || immediatePassengersEnabled
    || explicitLegacyReady || (legacyQuoteRecovery && !immediateReadiness.isError && immediateReadiness.data === false);
  const mayConfigureComfort = useImmediateV2 && service === "passenger"
    && mayConfigureImmediatePassengers && !scheduledModeSelected && !openScheduledModeSelected;
  const checkComfortReadiness = async () => {
    const actor = schedulingActorId;
    const before = await getSupabaseClient().auth.getSession();
    if (!actor || before.error || before.data.session?.user?.id !== actor) return false;
    const [settings, modalities] = await Promise.all([
      rpc<unknown>("admin_get_marketplace_comfort_settings", { target_project_id: projectId }),
      rpc<unknown>("list_marketplace_published_modalities_v2", { target_project_slug: "tuktuk-control" }),
    ]);
    const after = await getSupabaseClient().auth.getSession();
    return !after.error && after.data.session?.user?.id === actor && isPublishedCareComfort(settings, modalities);
  };
  const comfortReadiness = useQuery({
    queryKey: ["care-comfort-ready", projectId, schedulingActorId],
    queryFn: checkComfortReadiness,
    enabled: immediatePassengersEnabled && mayConfigureImmediatePassengers,
    placeholderData: undefined,
    retry: false, staleTime: 0, gcTime: 0, refetchOnWindowFocus: true,
  });
  const comfortGateReady = immediatePassengersEnabled && comfortReadiness.data === true
    && !comfortReadiness.isError && !comfortReadiness.isFetching;
  const comfortAvailable = mayConfigureComfort && comfortGateReady;
  const isComfort = vehicle === "comfort";
  // Preserve an explicitly requested Confort even if a readiness check fails.
  // Block every action until the operator intentionally chooses another vehicle.
  const validComfort = !isComfort || (comfortAvailable && !manualPriceMode);
  const [whatsappOpened, setWhatsappOpened] = useState(false);
  const [acceptanceExcerpt, setAcceptanceExcerpt] = useState("");
  const [acceptanceReviewed, setAcceptanceReviewed] = useState(false);
  const [confirmationChannel, setConfirmationChannel] = useState<ConfirmationChannel>("phone");
  const [confirmationEvidence, setConfirmationEvidence] = useState("");
  const [confirmedFacts, setConfirmedFacts] = useState(false);
  const [quoteRefresh, setQuoteRefresh] = useState(0);
  const pointVersion = useRef({ origin: 0, destination: 0 });

  // Las pestañas cambian solo el panel visible: la solicitud en curso sigue montada.
  const onCareTabKeyDown = (event: KeyboardEvent<HTMLButtonElement>) => {
    if (!canManageContact || !["ArrowLeft", "ArrowRight", "Home", "End"].includes(event.key)) return;
    event.preventDefault();
    const next = event.key === "Home" ? "requests"
      : event.key === "End" ? "lite-settings"
      : careTab === "requests" ? "lite-settings" : "requests";
    setCareTab(next);
    document.getElementById(next === "requests" ? "care-requests-tab" : "care-lite-settings-tab")?.focus();
  };
  useEffect(() => {
    if (!canManageContact && careTab !== "requests") setCareTab("requests");
  }, [canManageContact, careTab]);

  const normalizedPhone = useMemo(() => phoneE164(clientPhone), [clientPhone]);
  const live = useQuery({
    queryKey: ["marketplace-operational-map-live", projectId],
    queryFn: () => getMarketplaceOperationalMap(projectId),
    refetchInterval: 30_000,
    refetchIntervalInBackground: false,
  });
  const lookup = useQuery({
    queryKey: ["care-customer-lookup", projectId, normalizedPhone],
    queryFn: async () => {
      await new Promise<void>((resolve) => window.setTimeout(resolve, 420));
      return rpc<CustomerReply>("admin_lookup_marketplace_care_customer", {
        target_project_id: projectId, target_phone: normalizedPhone,
      });
    },
    enabled: validPhone(normalizedPhone) && canViewCustomers,
    retry: 1,
    staleTime: 15_000,
  });
  // No usar datos de un teléfono anterior ni sobreescribir una ficha existente.
  const foundCustomer = lookup.data?.phone === normalizedPhone && lookup.data.found
    ? lookup.data.customer ?? null : null;
  const customer = foundCustomer ?? (registered?.whatsapp_phone === normalizedPhone ? registered : null);
  const customerName = customer?.display_name ?? clientName;
  const canRegister = canRegisterCustomers && !customer && validPhone(normalizedPhone) && clientName.trim().length >= 2;

  const invalidateRequest = (preservePreviousQuote = true) => {
    if (!preservePreviousQuote) {
      setPriorQuoteId(null);
      if (immediateReadiness.data === false && !immediateReadiness.isError) setImmediateV2Started(false);
    }
    else if (whatsappQuote && (immediatePassengersEnabled || whatsappQuote.care_immediate_v2 === true)
      && ["quoted", "sent", "accepted"].includes(whatsappQuote.status))
      setPriorQuoteId(whatsappQuote.id);
    setLegacyQuoteRecovery(false);
    setPublished(null);
    setWhatsappQuote(null);
    setWhatsappOpened(false);
    setAcceptanceExcerpt("");
    setAcceptanceReviewed(false);
    setConfirmationEvidence(""); setConfirmedFacts(false);
    const nextKey = crypto.randomUUID();
    currentRequestKey.current = nextKey;
    setRequestKey(nextKey);
  };
  const onPhone = (value: string) => {
    setClientPhone(value); setRegistered(null); setClientName(""); invalidateRequest(false);
  };
  const register = useMutation({
    mutationFn: () => rpc<CustomerReply>("admin_register_marketplace_care_customer", {
      target_project_id: projectId, target_phone: normalizedPhone, target_display_name: clientName.trim(),
    }),
    onSuccess: async (data) => {
      if (!data.customer) throw new Error("No se recuperó la ficha del cliente.");
      setRegistered(data.customer);
      queryClient.setQueryData(["care-customer-lookup", projectId, data.phone], data);
      await queryClient.invalidateQueries({ queryKey: ["marketplace-customers", projectId] });
      toast.success(data.created ? "Cliente registrado en Clientes." : "Cliente existente identificado.");
    },
    onError: (error) => toast.error(message(error)),
  });

  const setStop = useCallback((kind: Stop, point: TestPoint | null) => {
    pointVersion.current[kind] += 1;
    setSuggestions((value) => ({ ...value, [kind]: [] }));
    if (kind === "origin") {
      setOriginPoint(point); setOrigin(point?.label ?? "");
      setPicking(point ? (destinationPoint ? null : "destination") : "origin");
    } else {
      setDestinationPoint(point); setDestination(point?.label ?? "");
      setPicking(point ? null : "destination");
    }
    invalidateRequest();
  }, [destinationPoint, whatsappQuote, immediatePassengersEnabled]);
  const editStop = (kind: Stop, value: string) => {
    pointVersion.current[kind] += 1;
    if (kind === "origin") { setOrigin(value); setOriginPoint(null); }
    else { setDestination(value); setDestinationPoint(null); }
    setSuggestions((prev) => ({ ...prev, [kind]: [] }));
    invalidateRequest();
  };
  const reset = () => {
    setClientPhone(""); setClientName(""); setRegistered(null);
    setService("passenger"); setVehicle("tricycle"); setPreferredContact("phone");
    setNotes(""); setCargoWeight(""); setPassengers(""); setOrigin(""); setDestination("");
    setOriginPoint(null); setDestinationPoint(null); setPicking("origin");
    setSuggestions({ origin: [], destination: [] }); setQuote(null); setQuoteError(null);
    setWhatsappRawMessage(""); setConfirmationChannel("phone");
    setPriceMode("platform"); setManualPrice(""); setManualReason("");
    pointVersion.current.origin += 1; pointVersion.current.destination += 1;
    invalidateRequest(false);
  };
  const prepareNextSegment = () => {
    setPriceMode("platform"); setManualPrice(""); setManualReason("");
    setNotes(""); setPassengers(""); setOrigin(""); setDestination("");
    setOriginPoint(null); setDestinationPoint(null); setPicking("origin");
    setSuggestions({ origin: [], destination: [] });
    pointVersion.current.origin += 1; pointVersion.current.destination += 1;
    invalidateRequest(false);
    document.getElementById("care-origin")?.focus();
  };
  useEffect(() => {
    const terms: Array<{ kind: Stop; text: string; point: TestPoint | null }> = [
      { kind: "origin", text: origin, point: originPoint },
      { kind: "destination", text: destination, point: destinationPoint },
    ];
    const cleanups: Array<() => void> = [];
    for (const { kind, text, point } of terms) {
      if (point || text.trim().length < 3) continue;
      let cancelled = false;
      const version = pointVersion.current[kind];
      const timer = window.setTimeout(() => {
        void getSupabaseClient().functions.invoke("marketplace-map-gateway", {
          body: { operation: "geocode", query: text.trim() },
        }).then(({ data, error }) => {
          if (cancelled || pointVersion.current[kind] !== version) return;
          const rows = !error && Array.isArray(data?.data) ? data.data : [];
          setSuggestions((current) => ({ ...current,
            [kind]: rows.map(parsePoint).filter((p: TestPoint | null): p is TestPoint => p !== null).slice(0, 5),
          }));
        }).catch(() => { if (!cancelled) setSuggestions((current) => ({ ...current, [kind]: [] })); });
      }, 420);
      cleanups.push(() => { cancelled = true; window.clearTimeout(timer); });
    }
    return () => cleanups.forEach((cleanup) => cleanup());
  }, [origin, destination, originPoint, destinationPoint]);

  const pickFromMap = async (kind: Stop, lat: number, lon: number) => {
    const point = { lat, lon, label: `Punto ${lat.toFixed(5)}, ${lon.toFixed(5)}` };
    setStop(kind, point);
    const version = pointVersion.current[kind];
    try {
      const { data, error } = await getSupabaseClient().functions.invoke("marketplace-map-gateway", {
        body: { operation: "reverse_geocode", point: { lat, lon } },
      });
      if (error || version !== pointVersion.current[kind]) return;
      const label = typeof data?.data?.label === "string" ? data.data.label.trim() : "";
      if (label) {
        const updated = { ...point, label };
        if (kind === "origin") { setOriginPoint(updated); setOrigin(label); }
        else { setDestinationPoint(updated); setDestination(label); }
      }
    } catch { /* Conservar el marcador si el geocodificador no responde. */ }
  };
  const passengerCount = service === "passenger" && /^[1-9][0-9]?$/.test(passengers)
    && Number(passengers) <= 64 ? Number(passengers) : null;
  const validPassengers = !useImmediateV2 || service !== "passenger" || passengerCount !== null;
  const routeKey = `${originPoint?.lat ?? ""},${originPoint?.lon ?? ""}|${destinationPoint?.lat ?? ""},${destinationPoint?.lon ?? ""}|${service}|${vehicle}${useImmediateV2 ? `|v2|passengers:${passengerCount ?? ""}` : ""}`;
  useEffect(() => {
    setQuote(null); setQuoteError(null);
    if (scheduledMode || !immediateFeatureAvailable || !validPassengers || !validComfort || !originPoint || !destinationPoint) { setQuoteLoading(false); return; }
    let cancelled = false;
    setQuoteLoading(true);
    const timer = window.setTimeout(() => {
      void getSupabaseClient().functions.invoke("marketplace-map-gateway", {
        body: {
          operation: "route_quote",
          ...(isComfort ? { comfort_client_capable: true } : {}),
          origin: { lat: originPoint.lat, lon: originPoint.lon },
          destination: { lat: destinationPoint.lat, lon: destinationPoint.lon },
          pricing: { service_code: service, vehicle_category_code: vehicle, passenger_count: useImmediateV2 ? passengerCount : 1, cargo_weight_kg: service === "cargo" ? Number(cargoWeight) || null : null, stop_count: 0 },
        },
      }).then(({ data, error }) => {
        if (cancelled) return;
        if (error || data?.error) throw new Error("No se pudo calcular la ruta.");
        const root = data?.data;
        const km = Number(root?.distance_km);
        const seconds = Number(root?.duration_seconds);
        const priced = service === "passenger" ? root?.prices?.passenger_by_category?.[vehicle] : root?.prices?.[service];
        if (isComfort && !isExactComfortPrice(priced)) throw new Error("CARE_COMFORT_PRICE_MISMATCH");
        const price = Number(priced?.recommended_price);
        if (![km, seconds, price].every(Number.isFinite) || km <= 0 || seconds <= 0 || price <= 0) {
          throw new Error("La ruta o tarifa no está disponible para esa modalidad.");
        }
        const points: unknown[] = Array.isArray(root?.route_points) ? root.route_points : [];
        setQuote({ key: routeKey, distanceKm: km, durationSeconds: seconds, recommendedPrice: price,
          routePoints: points.map(parsePoint).filter((p: TestPoint | null): p is TestPoint => p !== null).map(({ lat, lon }) => ({ lat, lon })),
        });
      }).catch((err: unknown) => { if (!cancelled) setQuoteError(message(err)); })
        .finally(() => { if (!cancelled) setQuoteLoading(false); });
    }, 400);
    return () => { cancelled = true; window.clearTimeout(timer); };
  }, [originPoint, destinationPoint, service, vehicle, routeKey, cargoWeight, quoteRefresh, scheduledMode, useImmediateV2, immediateFeatureAvailable, passengerCount, validPassengers, validComfort, isComfort]);
  const validQuote = immediateFeatureAvailable && validPassengers && validComfort && quote?.key === routeKey ? quote : null;
  const requiresAcceptedQuote = whatsappMode || immediatePassengersEnabled;
  const effectivePrice = manualPriceMode ? (validManualPrice ? Number(manualPrice) : null) : validQuote?.recommendedPrice ?? null;
  const weight = Number(cargoWeight);
  const validCargo = service !== "cargo" || (Number.isFinite(weight) && weight > 0 && weight <= 10000);
  const pendingWhatsAppQuotes = useQuery({
    queryKey: ["care-whatsapp-pending-quotes", projectId],
    queryFn: () => rpc<WhatsAppQuote[]>("admin_list_marketplace_whatsapp_quotes", {
      target_project_id: projectId,
    }),
    enabled: !scheduledMode && requiresAcceptedQuote && canManageMarketplace && canViewCustomers,
    staleTime: 15_000,
  });
  const quoteMatchesCurrent = !!(whatsappQuote && customer && validQuote
    && originPoint && destinationPoint
    && whatsappQuote.request_key === requestKey
    && whatsappQuote.customer_id === customer.id
    && whatsappQuote.service_code === service
    && whatsappQuote.vehicle_category_code === vehicle
    && (whatsappQuote.care_immediate_v2 !== true || immediatePassengersEnabled)
    && (!immediatePassengersFlag || ((whatsappQuote.care_immediate_v2 === true) === useImmediateV2))
    && (!immediatePassengersEnabled || savedPassengerCount(whatsappQuote) === passengerCount)
    && whatsappQuote.origin_text === origin.trim()
    && whatsappQuote.destination_text === destination.trim()
    && (whatsappQuote.notes ?? "") === notes.trim()
    && (whatsappQuote.cargo_weight_kg ?? null) === (service === "cargo" ? weight : null)
    && (whatsappQuote.price_mode ?? "platform") === priceMode
    && (manualPriceMode
      ? Number(whatsappQuote.expected_price) === effectivePrice
        && Number(whatsappQuote.platform_price).toFixed(2) === validQuote.recommendedPrice.toFixed(2)
        && whatsappQuote.manual_reason === manualReason.trim()
      : Number(whatsappQuote.expected_price).toFixed(2) === validQuote.recommendedPrice.toFixed(2))
    && Number(whatsappQuote.origin_point.lat) === originPoint.lat
    && Number(whatsappQuote.origin_point.lon) === originPoint.lon
    && Number(whatsappQuote.destination_point.lat) === destinationPoint.lat
    && Number(whatsappQuote.destination_point.lon) === destinationPoint.lon
    && new Date(whatsappQuote.quote_expires_at).getTime() > Date.now());
  const acceptedWhatsAppQuote = quoteMatchesCurrent && whatsappQuote?.status === "accepted";
  const canPrepareWhatsAppQuote = !scheduledMode && immediateFeatureAvailable && validPassengers && requiresAcceptedQuote && canManageMarketplace && !!customer
    && !!originPoint && !!destinationPoint && !!validQuote && !quoteLoading && validCargo
    && validPriceMode && !whatsappQuote && !published;
  const canPublish = !scheduledMode && immediateFeatureAvailable && validPassengers && canManageMarketplace && !!customer && !!originPoint && !!destinationPoint &&
    !!validQuote && !quoteLoading && validCargo && validPriceMode && !published && !priorQuoteId &&
    (!manualPriceMode || (requiresAcceptedQuote && acceptedWhatsAppQuote)) &&
    (!requiresAcceptedQuote || acceptedWhatsAppQuote);
  const quoteWhatsAppText = whatsappQuote
    ? [
      "TUKTUK | Cotización de servicio",
      "Origen: " + whatsappQuote.origin_text,
      "Destino: " + whatsappQuote.destination_text,
      "Servicio: " + (SERVICES.find((item) => item.value === whatsappQuote.service_code)?.label ?? whatsappQuote.service_code),
      "Vehículo: " + vehicleLabel(whatsappQuote.vehicle_category_code),
      ...(useImmediateV2 && whatsappQuote.service_code === "passenger" ? ["Pasajeros: " + savedPassengerCount(whatsappQuote)] : []),
      "Precio total: " + Number(whatsappQuote.expected_price).toLocaleString("es-CU", { maximumFractionDigits: 2 }) + " CUP",
      ...(!useImmediateV2 ? ["Referencia: " + whatsappQuote.id.slice(0, 8).toUpperCase()] : []),
      "Válida hasta: " + new Intl.DateTimeFormat("es-CU", { timeZone: "America/Havana", dateStyle: "short", timeStyle: "short" }).format(new Date(whatsappQuote.quote_expires_at)) + " (hora de Cuba).",
      ...(useImmediateV2 ? [
        "Confirma este servicio respondiendo ACEPTO a este mensaje.",
        "Si recibiste varias cotizaciones, indica también la ruta y el importe que aceptas.",
      ] : ["Confirma este importe respondiendo ACEPTO y la referencia indicada."]),
      "La carrera solo se enviará a los conductores después de tu aceptación.",
    ].join("\n")
    : "";
  const quoteWhatsAppLink = validPhone(normalizedPhone) && whatsappQuote
    ? driverWhatsAppLinks(normalizedPhone, quoteWhatsAppText)
    : null;
  const missingWhatsAppFields = [
    !validPhone(normalizedPhone) ? "teléfono del cliente" : null,
    validPhone(normalizedPhone) && !customer ? "identificar o registrar al cliente" : null,
    !originPoint ? "ubicación exacta de recogida" : null,
    !destinationPoint ? "ubicación exacta de destino" : null,
    !validCargo ? "peso de la carga" : null,
    !validPassengers ? "cantidad de pasajeros" : null,
    !validQuote ? "calcular tarifa" : null,
  ].filter((value): value is string => value !== null);
  const customerQuestions = missingWhatsAppFields.filter((part) => part !== "calcular tarifa" && part !== "identificar o registrar al cliente");
  const whatsappQuestion = customerQuestions.length
    ? "Hola, para preparar tu solicitud de TUKTUK necesitamos confirmar: "
      + customerQuestions.join(", ") + ". ¿Puedes facilitarnos estos datos? Gracias."
    : "";
  const whatsappQuestionLink = validPhone(normalizedPhone) && whatsappQuestion
    ? driverWhatsAppLinks(normalizedPhone, whatsappQuestion)
    : null;
  const recoverWhatsAppQuote = (saved: WhatsAppQuote) => {
    if (!saved.whatsapp_phone) return false;
    if (saved.vehicle_category_code === "comfort" && (
      !comfortGateReady || saved.care_immediate_v2 !== true || saved.service_code !== "passenger"
      || saved.price_mode === "manual" || !Number.isInteger(saved.passenger_count)
      || Number(saved.passenger_count) < 1 || Number(saved.passenger_count) > 64
    )) {
      toast.error("La cotización Auto Confort no está disponible en el flujo certificado. No se recuperará como Auto estándar.");
      return false;
    }
    if (priorQuoteId && saved.id === priorQuoteId) {
      toast.error("Estás corrigiendo esta referencia. Completa la nueva cotización antes de recuperar la anterior.");
      return false;
    }
    if (saved.care_immediate_v2 === true && !immediatePassengersEnabled) {
      toast.error("La cotización requiere la verificación de solicitudes inmediatas; no se abrirá en modo anterior.");
      return false;
    }
    if (saved.vehicle_category_code === "comfort") { setScheduledModeSelected(false); setOpenScheduledModeSelected(false); }
    setWhatsappMode(true);
    setPriceMode(saved.price_mode === "manual" ? "manual" : "platform");
    setManualPrice(saved.price_mode === "manual" ? String(saved.expected_price) : "");
    setManualReason(saved.manual_reason ?? "");
    setClientPhone(saved.whatsapp_phone);
    setClientName(""); setRegistered(null);
    setService(saved.service_code); setVehicle(saved.vehicle_category_code);
    setPreferredContact("whatsapp");
    setOrigin(saved.origin_text); setDestination(saved.destination_text);
    setOriginPoint(parsePoint(saved.origin_point)); setDestinationPoint(parsePoint(saved.destination_point));
    setCargoWeight(saved.cargo_weight_kg == null ? "" : String(saved.cargo_weight_kg));
    setPassengers(saved.service_code === "passenger" ? String(savedPassengerCount(saved)) : "");
    setNotes(saved.notes ?? "");
    setSuggestions({ origin: [], destination: [] });
    pointVersion.current.origin += 1; pointVersion.current.destination += 1;
    setQuote(null); setQuoteError(null); setPublished(null);
    setWhatsappQuote(saved); currentRequestKey.current = saved.request_key; setRequestKey(saved.request_key);
    setLegacyQuoteRecovery(saved.care_immediate_v2 !== true); setPriorQuoteId(null);
    setWhatsappOpened(false); setAcceptanceExcerpt(""); setAcceptanceReviewed(false);
    setConfirmationChannel(saved.confirmation_channel ?? "whatsapp");
    setConfirmationEvidence(""); setConfirmedFacts(false);
    return true;
  };
  useEffect(() => {
    if (dispatchReferenceTarget?.entity_kind !== "quote") return;
    const saved = pendingWhatsAppQuotes.data?.find((item) => item.id === dispatchReferenceTarget.entity_id);
    // V2 recovery cannot downgrade to the legacy one-passenger flow or reopen
    // the old quote while an atomic correction is in progress.
    if (saved && saved.whatsapp_phone && saved.id !== priorQuoteId
      && (saved.care_immediate_v2 !== true || immediatePassengersEnabled)) {
      if (recoverWhatsAppQuote(saved)) onDispatchReferenceHandled?.();
    }
    // The target and authoritative response define this one explicit recovery.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [dispatchReferenceTarget, pendingWhatsAppQuotes.data, immediatePassengersEnabled, priorQuoteId, comfortGateReady]);
  const extractWhatsAppMessage = () => {
    const parsed = interpretManualWhatsAppMessage(whatsappRawMessage);
    if (!whatsappRawMessage.trim()) return toast.error("Pega primero el mensaje del cliente.");
    if (parsed.clientPhone) onPhone(parsed.clientPhone);
    if (parsed.clientName) setClientName(parsed.clientName);
    if (parsed.notes) setNotes(parsed.notes);
    if (parsed.origin) editStop("origin", parsed.origin);
    if (parsed.destination) editStop("destination", parsed.destination);
    if (parsed.service) setService(parsed.service);
    if (parsed.vehicle) setVehicle(parsed.vehicle);
    if (parsed.vehicle === "comfort" && !comfortAvailable) {
      toast.warning("El mensaje solicita Auto Confort. Comprueba su disponibilidad; no se cambiará a Auto estándar.");
    }
    setPreferredContact("whatsapp");
    invalidateRequest(!parsed.clientPhone);
    toast.info(parsed.hints.length
      ? "Datos detectados. Comprueba lo que falta y selecciona ambos puntos exactos en el mapa."
      : "Revisa los datos y confirma ambos puntos exactos en el mapa.");
  };
  const requireImmediateGate = async () => {
    if (isComfort) {
      if (manualPriceMode) throw new Error("CARE_COMFORT_AUTO_PRICING_ONLY");
      if (!mayConfigureComfort || !(await checkComfortReadiness())) throw new Error("CARE_COMFORT_UNAVAILABLE");
      if (!(await checkImmediateReadiness())) throw new Error("CARE_COMFORT_UNAVAILABLE");
      return; // Confort never falls through to any legacy capability.
    }
    if (!immediatePassengersFlag) return;
    const ready = await checkImmediateReadiness();
    if (useImmediateV2 && ready) return;
    if (!useImmediateV2 && legacyQuoteRecovery) return; // exact existing v1 quote
    if (!useImmediateV2 && !ready && explicitLegacyReady) return; // fresh, explicitly dormant/unsupported
    throw new Error("Acceso a la confirmación de solicitudes cambió. No se realizará la acción; revisa los datos.");
  };
  const verifyWhatsAppRoute = async () => {
    if (!customer || !originPoint || !destinationPoint || !validQuote || !validCargo || !validPassengers)
      throw new Error("Completa los datos y calcula la tarifa antes de preparar la cotización.");
    await requireImmediateGate();
    const { data: verified, error } = await getSupabaseClient().functions.invoke(
      "marketplace-map-admin-gateway",
      { body: {
        operation: useImmediateV2 ? "care_route_verify_v2" : "care_route_verify_v1",
        project_id: projectId,
        target_service_code: service,
        target_vehicle_category_code: vehicle,
        target_origin_point: { lat: originPoint.lat, lon: originPoint.lon },
        target_destination_point: { lat: destinationPoint.lat, lon: destinationPoint.lon },
        target_cargo_weight_kg: service === "cargo" ? weight : null,
        ...(useImmediateV2 ? { target_passenger_count: passengerCount } : {}),
      } }
    );
    if (error || verified?.error) throw error ?? new Error(String(verified?.error));
    const routeId = verified?.data?.verified_route_id;
    const verifiedPrice = Number(verified?.data?.recommended_price);
    if (typeof routeId !== "string" || !/^[0-9a-f-]{36}$/i.test(routeId)
      || !Number.isFinite(verifiedPrice) || verifiedPrice <= 0)
      throw new Error("CARE_ROUTE_VERIFICATION_FAILED");
    if (useImmediateV2 && verified?.data?.passenger_count !== passengerCount)
      throw new Error("CARE_PASSENGER_COUNT_CHANGED");
    if (isComfort && !isExactComfortProof(verified?.data, passengerCount))
      throw new Error("CARE_COMFORT_PROOF_MISMATCH");
    if (Math.round(verifiedPrice * 100) !== Math.round(validQuote.recommendedPrice * 100))
      throw new Error("CARE_PRICE_CHANGED");
    return { routeId, verifiedPrice };
  };
  const prepareWhatsAppQuote = useMutation({
    mutationFn: async () => {
      if (!canPrepareWhatsAppQuote || !customer) throw new Error("Completa la solicitud antes de cotizar.");
      const { routeId, verifiedPrice } = await verifyWhatsAppRoute();
      if (currentRequestKey.current !== requestKey) throw new Error("Se modificó la solicitud. Prepara la cotización actual.");
      const quoteArgs = {
        target_project_id: projectId,
        target_customer_id: customer.id,
        target_request_key: requestKey,
        target_verified_route_id: routeId,
        target_expected_price: verifiedPrice,
        target_origin_text: origin.trim(),
        target_destination_text: destination.trim(),
        target_notes: notes.trim() || null,
      };
      // A replacement is prepared and its previous reference superseded in
      // ONE transaction. An unsuccessful replacement cannot become an orphan
      // quote that could later be independently accepted.
      const saved = priorQuoteId
        ? await rpc<WhatsAppQuote>("admin_prepare_marketplace_care_corrected_quote", {
          ...quoteArgs,
          target_old_quote_id: priorQuoteId,
          target_price_mode: priceMode,
          target_manual_price: manualPriceMode ? Number(manualPrice) : null,
          target_manual_reason: manualPriceMode ? manualReason.trim() : null,
          target_reason: "Corrección de los datos de la solicitud por el operador",
        })
        : await rpc<WhatsAppQuote>(manualPriceMode ? "admin_prepare_marketplace_care_manual_quote" : "admin_prepare_marketplace_whatsapp_quote", {
          ...quoteArgs,
          ...(manualPriceMode ? { target_manual_price: Number(manualPrice), target_manual_reason: manualReason.trim() } : {}),
        });
      if (currentRequestKey.current !== requestKey || saved.request_key !== requestKey)
        throw new Error("La cotización ya no coincide con la solicitud actual.");
      if (useImmediateV2 && (saved.care_immediate_v2 !== true || saved.passenger_count !== passengerCount))
        throw new Error("CARE_PASSENGER_COUNT_CHANGED");
      if (isComfort && (saved.vehicle_category_code !== "comfort" || saved.service_code !== "passenger"
          || saved.price_mode === "manual" || Number(saved.expected_price) !== verifiedPrice))
        throw new Error("CARE_COMFORT_PROOF_MISMATCH");
      return saved;
    },
    onSuccess: (saved) => {
      if (currentRequestKey.current !== saved.request_key) return;
      setPriorQuoteId(null);
      setWhatsappQuote(saved); setWhatsappOpened(false);
      setConfirmationChannel(whatsappMode ? "whatsapp" : "phone");
      setConfirmationEvidence(""); setConfirmedFacts(false);
      void queryClient.invalidateQueries({ queryKey: ["care-whatsapp-pending-quotes", projectId] });
      // The saved quote and next step are displayed inline; do not cover the confirmation controls.
    },
    onError: (error) => {
      toast.error(priorQuoteId ? `No se pudo sustituir la cotización anterior. Reintenta preparar: ${message(error)}` : message(error));
      if (String(error).includes("PRICE_CHANGED") || String(error).includes("QUOTE_ROUTE") || String(error).includes("PASSENGER_COUNT_CHANGED")) {
        setQuoteRefresh((current) => current + 1);
      }
    },
  });
  const markWhatsAppQuoteSent = useMutation({
    mutationFn: async () => {
      if (!whatsappQuote || !quoteMatchesCurrent || priorQuoteId || whatsappQuote.status !== "quoted") throw new Error("Cotización no vigente.");
      await requireImmediateGate();
      if (currentRequestKey.current !== requestKey) throw new Error("La solicitud cambió.");
      return rpc<WhatsAppQuote>("admin_mark_marketplace_whatsapp_quote_sent", {
        target_project_id: projectId, target_quote_id: whatsappQuote.id,
      });
    },
    onSuccess: (saved) => {
      if (currentRequestKey.current !== saved.request_key) return;
      setWhatsappQuote(saved);
      void queryClient.invalidateQueries({ queryKey: ["care-whatsapp-pending-quotes", projectId] });
      toast.success("Envío marcado por el operador. Pendiente de respuesta del cliente.");
    },
    onError: (err) => toast.error(message(err)),
  });
  const confirmWhatsAppQuote = useMutation({
    mutationFn: async () => {
      if (useImmediateV2 || !whatsappQuote || !quoteMatchesCurrent || priorQuoteId || whatsappQuote.status !== "sent" || !acceptanceReviewed)
        throw new Error("Revisa la respuesta y la cotización vigente.");
      await requireImmediateGate();
      if (currentRequestKey.current !== requestKey) throw new Error("La solicitud cambió.");
      return rpc<WhatsAppQuote>("admin_confirm_marketplace_whatsapp_quote", {
        target_project_id: projectId,
        target_quote_id: whatsappQuote.id,
        target_acceptance_excerpt: acceptanceExcerpt.trim(),
      });
    },
    onSuccess: (saved) => {
      if (currentRequestKey.current !== saved.request_key) return;
      setWhatsappQuote(saved); setAcceptanceReviewed(false);
      void queryClient.invalidateQueries({ queryKey: ["care-whatsapp-pending-quotes", projectId] });
      toast.success("Aceptación registrada. Ya puedes publicar la carrera.");
    },
    onError: (err) => toast.error(message(err)),
  });
  const validConfirmationEvidence = confirmationEvidence.trim().length >= 5 && confirmationEvidence.trim().length <= 240;
  // This client-side hint never substitutes the server’s same-contact ambiguity check.
  const bareConfirmation = confirmationEvidence.toUpperCase().replace(/[^\p{L}\p{N}]/gu, "") === "ACEPTO";
  const bareConfirmationNeedsSent = bareConfirmation && (confirmationChannel !== "whatsapp" || whatsappQuote?.status !== "sent");
  const canAttest = useImmediateV2 && !!whatsappQuote && quoteMatchesCurrent && !priorQuoteId
    && (whatsappQuote.status === "quoted" || whatsappQuote.status === "sent")
    && confirmedFacts && validConfirmationEvidence && !bareConfirmationNeedsSent;
  const confirmAttestedQuote = useMutation({
    mutationFn: async () => {
      if (!canAttest || !whatsappQuote) throw new Error("Confirma los datos y documenta la aceptación real del cliente.");
      await requireImmediateGate();
      if (currentRequestKey.current !== requestKey) throw new Error("La solicitud cambió.");
      return rpc<WhatsAppQuote>("admin_confirm_marketplace_care_quote_attested", {
        target_project_id: projectId,
        target_quote_id: whatsappQuote.id,
        target_confirmation_channel: confirmationChannel,
        target_confirmation_evidence: confirmationEvidence.trim(),
        target_confirmed_facts: confirmedFacts,
      });
    },
    onSuccess: (saved) => {
      if (currentRequestKey.current !== saved.request_key) return;
      setWhatsappQuote(saved); setConfirmedFacts(false); setConfirmationEvidence("");
      void queryClient.invalidateQueries({ queryKey: ["care-whatsapp-pending-quotes", projectId] });
      // The accepted state is already shown inline above the publication control.
    },
    onError: (err) => toast.error(message(err)),
  });
  const publish = useMutation({
    mutationFn: async () => {
      if (!customer || !originPoint || !destinationPoint || !validQuote || !canPublish) throw new Error("Completa y verifica los datos antes de publicar.");
      await requireImmediateGate();

      const { data: verified, error: verifiedError } =
        await getSupabaseClient().functions.invoke(
          "marketplace-map-admin-gateway",
          { body: {
            operation: useImmediateV2 ? "care_route_verify_v2" : "care_route_verify_v1",
            project_id: projectId,
            target_service_code: service,
            target_vehicle_category_code: vehicle,
            target_origin_point: {
              lat: originPoint.lat,
              lon: originPoint.lon,
            },
            target_destination_point: {
              lat: destinationPoint.lat,
              lon: destinationPoint.lon,
            },
            target_cargo_weight_kg:
              service === "cargo" ? weight : null,
            ...(useImmediateV2 ? { target_passenger_count: passengerCount } : {}),
          } },
        );

      if (verifiedError || verified?.error)
        throw verifiedError ??
          new Error(String(verified.error));

      const proofId = verified?.data?.verified_route_id;
      const serverDistance = Number(verified?.data?.distance_km);
      const serverDuration = Number(verified?.data?.duration_seconds);
      const verifiedPrice = Number(verified?.data?.recommended_price);

      if (typeof proofId !== "string" ||
          !/^[0-9a-f-]{36}$/i.test(proofId) ||
          !Number.isFinite(serverDistance) ||
          serverDistance <= 0 ||
          !Number.isFinite(serverDuration) ||
          serverDuration <= 0 ||
          !Number.isFinite(verifiedPrice) ||
          verifiedPrice <= 0)
        throw new Error("CARE_ROUTE_VERIFICATION_FAILED");

      if (useImmediateV2 && verified?.data?.passenger_count !== passengerCount)
        throw new Error("CARE_PASSENGER_COUNT_CHANGED");
      if (isComfort && !isExactComfortProof(verified?.data, passengerCount))
        throw new Error("CARE_COMFORT_PROOF_MISMATCH");
      if (currentRequestKey.current !== requestKey) throw new Error("La solicitud cambió antes de publicar.");
      if (Math.round(verifiedPrice * 100) !==
          Math.round(validQuote.recommendedPrice * 100))
        throw new Error("CARE_PRICE_CHANGED");

      if (requiresAcceptedQuote) {
        if (!acceptedWhatsAppQuote || !whatsappQuote || !quoteMatchesCurrent)
          throw new Error("WHATSAPP_QUOTE_NOT_ACCEPTED");
        return rpc<Published>(manualPriceMode ? "admin_publish_marketplace_care_manual_job" : "admin_publish_marketplace_whatsapp_accepted_job", {
          target_project_id: projectId,
          target_quote_id: whatsappQuote.id,
          target_verified_route_id: proofId,
        });
      }

      if (isComfort) throw new Error("CARE_COMFORT_UNAVAILABLE");
      return rpc<Published>("admin_publish_marketplace_care_job", {
        target_verified_route_id: proofId,
        target_project_id: projectId,
        target_customer_id: customer.id,
        target_idempotency_key: requestKey,
        target_service_code: service,
        target_vehicle_category_code: vehicle,
        target_origin_text: origin.trim(),
        target_destination_text: destination.trim(),
        target_origin_point: { lat: originPoint.lat, lon: originPoint.lon },
        target_destination_point: { lat: destinationPoint.lat, lon: destinationPoint.lon },
        target_distance_km: serverDistance,
        target_route_duration_seconds: serverDuration,
        target_expected_price: verifiedPrice,
        target_notes: notes.trim() || null,
        target_cargo_weight_kg: service === "cargo" ? weight : null,
        target_contact_preference: preferredContact,
      });
    },
    onSuccess: async (data) => {
      setPublished(data);
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: ["marketplace-jobs", projectId] }),
        queryClient.invalidateQueries({ queryKey: ["marketplace-customers", projectId] }),
        queryClient.invalidateQueries({ queryKey: ["marketplace-operational-map-live", projectId] }),
        queryClient.invalidateQueries({ queryKey: ["care-whatsapp-pending-quotes", projectId] }),
      ]);
      toast.success(data.repeated ? "Esta carrera ya estaba publicada." : "Carrera real publicada y enviada al despacho.");
    },
    onError: (err) => {
      // Publication errors stay beside the action; a floating toast must not block retry.
      if (String(err).includes("CARE_PRICE_CHANGED")
        || String(err).includes("WHATSAPP_QUOTE_ROUTE_OR_PRICE_CHANGED")
        || String(err).includes("PASSENGER_COUNT_CHANGED")) {
        invalidateRequest();
        setQuoteRefresh((current) => current + 1);
      }
    },
  });
  const confirmPublish = () => {
    if (!customer || !validQuote || !canPublish || publish.isPending) return;
    const ok = window.confirm(`¿Publicar carrera REAL para ${customer.display_name} (${customer.whatsapp_phone})?\n\n${origin} → ${destination}${useImmediateV2 && service === "passenger" ? `\n${passengerCount} pasajeros` : ""}\n${effectivePrice?.toLocaleString("es-CU")} CUP${manualPriceMode ? " (precio manual aceptado)" : ""}\n\n${requiresAcceptedQuote ? "Aceptación del precio registrada por el operador. " : ""}Los conductores disponibles podrán recibirla.`);
    if (ok) publish.mutate();
  };
  const stopField = (kind: Stop, value: string) => (
    <div className="space-y-1.5">
      <div className="flex items-center justify-between gap-2">
        <Label htmlFor={`care-${kind}`}>{kind === "origin" ? "Origen de recogida" : "Destino"}</Label>
        <Button type="button" size="sm" variant={picking === kind ? "default" : "outline"}
          onClick={() => setPicking(kind)} className="h-11 gap-1 text-xs sm:h-8"><MapPin className="h-3.5 w-3.5" /> Mapa</Button>
      </div>
      <Input id={`care-${kind}`} value={value} autoComplete="off" maxLength={240}
        className="h-11 border-teal-300/20 bg-background/80 text-sm shadow-inner placeholder:text-muted-foreground/75 focus-visible:ring-teal-400/40 admin-graphite-control"
        placeholder={kind === "origin" ? "Escribe o marca dónde recoger" : "Escribe o marca el destino"}
        onChange={(event) => editStop(kind, event.target.value)} />
      {suggestions[kind].length > 0 && (
        <div className="relative z-20 overflow-hidden rounded-xl border border-cyan-400/20 bg-background shadow-lg admin-graphite-inset">
          {suggestions[kind].map((point, index) => (
            <button key={`${kind}-${index}-${point.lat}-${point.lon}`} type="button"
              className="flex w-full items-center gap-2 border-b border-border/45 px-3 py-2.5 text-left text-sm last:border-0 hover:bg-cyan-400/[0.08]"
              onClick={() => setStop(kind, point)}><MapPin className="h-3.5 w-3.5 shrink-0 text-cyan-300" /><span>{point.label}</span></button>
          ))}
        </div>
      )}
    </div>
  );

  return (
    <div className="min-w-0 space-y-3 sm:space-y-4" data-testid="customer-care-workspace">
      {dispatchReferenceTarget ? <div className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-cyan-400/25 p-3 text-xs" role="status">
        <span>Referencia buscada: <strong className="font-mono text-cyan-100">{dispatchReferenceTarget.reference}</strong>{dispatchReferenceTarget.entity_kind === "open_offer" && !mayOpenScheduling ? " · Ofertas programadas no disponibles" : dispatchReferenceTarget.entity_kind === "assignment" && !maySchedule ? " · Reservas privadas no disponibles" : ""}</span>
        <Button type="button" variant="ghost" size="sm" onClick={onDispatchReferenceHandled}>Cerrar búsqueda</Button>
      </div> : null}
      <header className="relative isolate overflow-hidden rounded-[22px] border border-cyan-400/30 bg-gradient-to-br from-cyan-500/[0.15] via-background to-emerald-500/[0.065] px-4 py-4 shadow-[0_24px_58px_-37px_rgba(6,182,212,0.45)] ring-1 ring-inset ring-white/[0.035] sm:rounded-[26px] sm:px-5 sm:py-5 admin-graphite-header">
        <Headphones aria-hidden="true" className="pointer-events-none absolute -right-5 -top-10 h-28 w-28 text-cyan-300/[0.055] sm:right-12 sm:top-[-3.5rem] sm:h-44 sm:w-44" />
        <div className="relative z-10 flex flex-col items-start justify-between gap-3 sm:flex-row sm:items-center sm:gap-4">
          <div className="flex items-center gap-3">
            <span className="flex h-11 w-11 items-center justify-center rounded-2xl border border-cyan-400/30 bg-cyan-400/10 text-cyan-300"><Headphones className="h-5 w-5" /></span>
            <div><p className="text-[10px] font-bold uppercase tracking-[0.17em] text-cyan-300">Trabajos · Centro operativo</p>
              <h2 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">Atención al cliente</h2>
              <p className="hidden text-sm leading-relaxed text-muted-foreground sm:block">Recibe la solicitud, prepara la ruta, cotiza y publica tras la aceptación del cliente.</p>
            </div>
          </div>
          {careTab === "requests" ? (
            <div className="flex w-full flex-wrap gap-2 sm:w-auto sm:justify-end">
              {maySchedule ? (
                <Button type="button" size="sm" variant={privateScheduledMode ? "default" : "outline"}
                  aria-pressed={privateScheduledMode} disabled={isComfort && !privateScheduledMode} onClick={() => {
                    if (isComfort && !privateScheduledMode) return;
                    setOpenScheduledModeSelected(false);
                    setScheduledModeSelected(!privateScheduledMode);
                  }} className="min-h-11 gap-2 sm:min-h-8">
                  <CalendarClock aria-hidden="true" className="size-4" />
                  {privateScheduledMode ? "Volver a solicitud habitual" : "Programar y asignar"}
                </Button>
              ) : null}
              {mayOpenScheduling || openScheduledModeSelected ? (
                <Button type="button" size="sm" variant={openScheduledModeSelected ? "default" : "outline"}
                  aria-pressed={openScheduledModeSelected} disabled={isComfort && !openScheduledModeSelected} onClick={() => {
                    if (isComfort && !openScheduledModeSelected) return;
                    setScheduledModeSelected(false);
                    setOpenScheduledModeSelected(!openScheduledModeSelected);
                  }} className="min-h-11 gap-2 sm:min-h-8">
                  <CalendarClock aria-hidden="true" className="size-4"/>
                  {openScheduledModeSelected ? "Volver a solicitud habitual" : "Programar y ofrecer"}
                </Button>
              ) : null}
              {!scheduledMode ? <Button size="sm" variant="outline" onClick={reset} className="min-h-11 gap-2 sm:min-h-8"><Plus className="h-4 w-4" /> Nueva solicitud</Button> : null}
            </div>
          ) : null}
        </div>
      </header>
      {mayConfigureOpenScheduling && careTab === "requests" ? <MarketplaceAndroidOpenReservationsControl key={projectId+":"+schedulingActorId} projectId={projectId} actorId={schedulingActorId!} /> : null}
      <div role="tablist" aria-label="Secciones de Atención al cliente"
        className="flex flex-col gap-1.5 rounded-xl border border-cyan-400/15 bg-gradient-to-r from-cyan-500/[0.055] via-background to-background p-1.5 shadow-[inset_0_1px_0_rgba(255,255,255,0.045)] sm:flex-row sm:flex-wrap admin-graphite-panel">
        <button type="button" id="care-requests-tab" role="tab" aria-controls="care-requests-panel"
          aria-selected={careTab === "requests"} tabIndex={careTab === "requests" ? 0 : -1}
          onClick={() => setCareTab("requests")} onKeyDown={onCareTabKeyDown}
          data-nav-tone="comercial" className="admin-subnav-tab w-full sm:w-auto">
          <span className="admin-nav-icon" aria-hidden="true"><Headphones /></span>
          <span>Solicitudes y carreras</span>
        </button>
        {canManageContact ? (
          <button type="button" id="care-lite-settings-tab" role="tab" aria-controls="care-lite-settings-panel"
            aria-selected={careTab === "lite-settings"} tabIndex={careTab === "lite-settings" ? 0 : -1}
            onClick={() => setCareTab("lite-settings")} onKeyDown={onCareTabKeyDown}
            data-nav-tone="finanzas" className="admin-subnav-tab w-full sm:w-auto">
            <span className="admin-nav-icon" aria-hidden="true"><MessageCircle /></span>
            <span>Configuración WhatsApp Lite</span>
          </button>
        ) : null}
      </div>
      <div id="care-requests-panel" role="tabpanel" aria-labelledby="care-requests-tab" tabIndex={0}
        className={careTab === "requests" ? "grid min-w-0 grid-cols-1 items-start gap-3 sm:gap-4 xl:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]" : "hidden"}>
        <div className="min-w-0 space-y-3 sm:space-y-4">
          {!scheduledMode ? <section className="relative isolate overflow-hidden rounded-[22px] border border-emerald-400/25 bg-gradient-to-br from-emerald-500/[0.11] via-background to-background p-4 shadow-[0_16px_45px_-33px_rgba(16,185,129,0.55)] ring-1 ring-inset ring-white/[0.025] sm:p-3 admin-graphite-panel" aria-label="Recepción asistida desde WhatsApp">
            <MessageCircle aria-hidden="true" className="pointer-events-none absolute -right-3 bottom-0 h-24 w-24 text-emerald-300/[0.06] sm:h-32 sm:w-32" />
            <div className="relative z-10">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div className="flex items-center gap-2">
                <MessageCircle className="h-5 w-5 text-emerald-300" />
                <div>
                  <p className="text-xs font-bold uppercase tracking-wide text-emerald-300">01 · Recibir solicitud</p>
                  <h3 className="text-lg font-semibold tracking-tight text-foreground">WhatsApp asistido</h3>
                </div>
              </div>
              <Button type="button" variant={whatsappMode ? "default" : "outline"} size="sm"
                onClick={() => { reset(); setWhatsappMode(!whatsappMode); }}>
                {whatsappMode ? "Volver a solicitud habitual" : "Iniciar desde WhatsApp"}
              </Button>
            </div>
            {whatsappMode ? (
              <div className="mt-3 space-y-3">
                <p className="text-sm leading-relaxed text-muted-foreground">
                  Copia el mensaje del cliente. La extracción es local y orientativa: no se sincroniza WhatsApp ni se usa IA externa.
                  Comprueba siempre los datos y selecciona las ubicaciones exactas en el mapa.
                </p>
                <Label htmlFor="care-whatsapp-message">Mensaje recibido</Label>
                <Textarea id="care-whatsapp-message" rows={3} maxLength={2000} value={whatsappRawMessage} className="border-emerald-400/20 bg-background/85 text-sm leading-relaxed shadow-inner focus-visible:ring-emerald-400/40 admin-graphite-control"
                  placeholder="Ej.: Necesito un triciclo desde Alamar hasta el Capitolio"
                  onChange={(event) => setWhatsappRawMessage(event.target.value)} />
                <div className="flex flex-wrap items-center gap-2">
                  <Button type="button" size="sm" onClick={extractWhatsAppMessage} disabled={!whatsappRawMessage.trim()}>
                    Extraer datos del mensaje
                  </Button>
                  <span className="text-[11px] text-muted-foreground">No se guardará el mensaje completo.</span>
                </div>
                {missingWhatsAppFields.length > 0 ? (
                  <div className="rounded-xl border border-amber-400/20 bg-amber-500/[0.05] p-3">
                    <p className="text-xs font-semibold text-amber-200">Datos pendientes</p>
                    <p className="mt-1 text-xs text-muted-foreground">{missingWhatsAppFields.join(" · ")}</p>
                    {whatsappQuestionLink ? (
                      <AdminWhatsAppOpenChooser links={whatsappQuestionLink}
                        driverName={customer?.display_name || clientName.trim() || "cliente"}
                        inviteToGroup={false} buttonLabel="Preguntar datos al cliente por WhatsApp"
                        buttonClassName="mt-2 inline-flex min-h-11 items-center gap-2 rounded-lg border border-emerald-400/30 px-3 text-xs font-semibold text-emerald-200 hover:bg-emerald-500/10" />
                    ) : null}
                  </div>
                ) : null}
                {pendingWhatsAppQuotes.data?.length ? (
                  <details className="rounded-xl border border-border/50 bg-background/35 px-3 py-2 admin-graphite-inset">
                    <summary className="cursor-pointer text-xs font-semibold text-foreground">
                      Solicitudes en espera ({pendingWhatsAppQuotes.data.length})
                    </summary>
                    <div className="mt-2 space-y-2">
                    {pendingWhatsAppQuotes.data.slice(0, 8).map((saved) => (
                      <button type="button" key={saved.id} onClick={() => recoverWhatsAppQuote(saved)}
                        className="flex w-full min-w-0 flex-wrap items-center justify-between gap-2 rounded-lg border border-border/50 bg-background/45 px-3 py-2 text-left text-xs hover:border-emerald-400/40 admin-graphite-inset">
                        <span className="min-w-0 truncate">{saved.customer_name || saved.whatsapp_phone || "Cliente"} · {saved.origin_text} → {saved.destination_text}{immediatePassengersEnabled && saved.service_code === "passenger" ? ` · ${savedPassengerCount(saved)} pasajeros` : ""}</span>
                        <span className="shrink-0 font-semibold text-emerald-200">{saved.status === "accepted" ? "Aceptada" : saved.status === "sent" ? "Esperando" : "Sin enviar"}</span>
                      </button>
                    ))}
                    </div>
                  </details>
                ) : null}
                {pendingWhatsAppQuotes.isError ? (
                  <p role="alert" className="text-xs text-amber-200">
                    No se pudieron cargar cotizaciones pendientes. Comprueba que esté aplicada la migración de WhatsApp asistido.
                  </p>
                ) : null}
              </div>
            ) : (
              <>
              <p className="mt-2 text-sm leading-relaxed text-muted-foreground">Elige «Iniciar desde WhatsApp» para importar una petición recibida o continúa con una solicitud manual.</p>
              {immediatePassengersEnabled && pendingWhatsAppQuotes.data?.length ? (
                <details className="mt-2 rounded-xl border border-border/50 bg-background/35 px-3 py-2">
                  <summary className="cursor-pointer text-xs font-semibold">Solicitudes en espera ({pendingWhatsAppQuotes.data.length})</summary>
                  <div className="mt-2 space-y-2">
                    {pendingWhatsAppQuotes.data.slice(0,8).map((saved) => (
                      <button type="button" key={saved.id} onClick={() => recoverWhatsAppQuote(saved)}
                        className="flex w-full flex-wrap items-center justify-between gap-2 rounded-lg border border-border/50 px-3 py-2 text-left text-xs hover:border-emerald-400/40">
                        <span className="min-w-0 truncate">{saved.customer_name || saved.whatsapp_phone || "Cliente"} · {saved.origin_text} → {saved.destination_text}{saved.service_code === "passenger" ? ` · ${savedPassengerCount(saved)} pasajeros` : ""}</span>
                        <span className="shrink-0 text-emerald-200">{saved.status === "accepted" ? "Aceptada" : "Pendiente"}</span>
                      </button>
                    ))}
                  </div>
                </details>
              ) : null}
              </>
            )}
            </div>
          </section> : null}
          <section className="relative isolate overflow-hidden rounded-[22px] border border-violet-400/25 bg-gradient-to-br from-violet-500/[0.11] via-background to-background p-4 shadow-[0_16px_45px_-33px_rgba(167,139,250,0.5)] ring-1 ring-inset ring-white/[0.025] sm:p-3 admin-graphite-panel" aria-label="Identificación del cliente">
            <UserRound aria-hidden="true" className="pointer-events-none absolute -right-2 bottom-3 h-24 w-24 text-violet-300/[0.055] sm:h-32 sm:w-32" />
            <div className="relative z-10 space-y-3">
              <div className="mb-3 flex items-center gap-3"><span className="rounded-xl border border-violet-400/30 bg-violet-400/10 p-2 text-violet-200"><UserRound className="h-5 w-5" /></span>
                <div><p className="text-xs font-bold uppercase tracking-wide text-violet-300">{scheduledMode ? "01 · Identificar cliente" : "02 · Identificar cliente"}</p><h3 className="text-lg font-semibold tracking-tight text-foreground">Buscar cliente por teléfono</h3></div>
              </div>
              <div className="space-y-1.5"><Label htmlFor="care-client-phone">Teléfono del cliente</Label>
                <Input id="care-client-phone" type="tel" inputMode="tel" autoComplete="off" placeholder="+535XXXXXXX" value={clientPhone} maxLength={22} className="h-11 border-violet-300/20 bg-background/80 text-sm shadow-inner placeholder:text-muted-foreground/75 focus-visible:ring-violet-400/40 admin-graphite-control" onChange={(e) => onPhone(e.target.value)} />
                <p className="text-sm leading-relaxed text-muted-foreground">Se acepta +53, 53 o número cubano de 8 dígitos que empiece por 5.</p>
              </div>
              {validPhone(normalizedPhone) && canViewCustomers && lookup.isFetching ? <p className="text-xs text-cyan-200">Buscando en Clientes…</p> : null}
              {lookup.isError && validPhone(normalizedPhone) ? <p role="alert" className="text-xs text-rose-300">{message(lookup.error)}</p> : null}
              {customer ? (
                <div className="rounded-xl border border-emerald-400/25 bg-emerald-500/[0.08] p-3">
                  <p className="flex items-center gap-2 text-sm font-semibold text-emerald-200"><CheckCircle2 className="h-4 w-4" /> Cliente identificado</p>
                  <p className="mt-1 text-sm">{customer.display_name}</p><p className="text-xs text-muted-foreground">{customer.whatsapp_phone}</p>
                  <div className="mt-2 flex flex-wrap gap-3">
                    <button type="button" className="inline-flex gap-1 text-xs font-semibold text-violet-200 underline-offset-2 hover:underline"
                      onClick={() => onOpenCustomer(customer.id)}><History className="h-3.5 w-3.5" /> Abrir ficha 360</button>
                    <a className="inline-flex gap-1 text-xs font-semibold text-violet-200 underline-offset-2 hover:underline"
                      href={`/admin/proyectos/${encodeURIComponent(projectId)}/trabajos?vista=clientes`}>Ir a Clientes</a>
                  </div>
                </div>
              ) : validPhone(normalizedPhone) && lookup.isSuccess && lookup.data?.found === false ? (
                <div className="space-y-2 rounded-xl border border-violet-400/20 bg-background/65 p-3 admin-graphite-inset">
                  <p className="text-sm font-semibold">Teléfono sin ficha registrada</p>
                  {scheduledMode ? <p className="text-xs text-muted-foreground">Para programar, identifica una ficha existente. Esta opción no registra clientes.</p> : <>
                  <Label htmlFor="care-new-name">Nombre del cliente</Label>
                  <Input id="care-new-name" maxLength={100} placeholder="Nombre y apellido" value={clientName} className="h-11 border-violet-300/20 bg-background/80 text-sm shadow-inner focus-visible:ring-violet-400/40 admin-graphite-control" onChange={(e) => { setClientName(e.target.value); invalidateRequest(); }} />
                  <Button type="button" size="sm" disabled={!canRegister || register.isPending} onClick={() => register.mutate()}>
                    {register.isPending ? "Registrando…" : "Registrar en Clientes"}
                  </Button>
                  {!canRegisterCustomers ? <p className="text-xs text-muted-foreground">Tu rol requiere permiso de gestión de Clientes para registrar.</p> : null}
                  </>}
                </div>
              ) : <p className="text-sm leading-relaxed text-muted-foreground">Introduce un teléfono válido para recuperar la ficha 360 sin duplicados.</p>}
            </div>
          </section>
          <section className="relative isolate overflow-hidden rounded-[22px] border border-teal-400/25 bg-gradient-to-br from-teal-500/[0.10] via-background to-background p-4 shadow-[0_16px_45px_-33px_rgba(45,212,191,0.5)] ring-1 ring-inset ring-white/[0.025] sm:p-3 admin-graphite-panel" aria-label="Formulario de solicitud manual">
            <Route aria-hidden="true" className="pointer-events-none absolute -right-2 top-8 h-24 w-24 -rotate-12 text-teal-300/[0.055] sm:h-36 sm:w-36" />
            <div className="relative z-10 mb-4 flex items-center gap-2"><Route className="h-4 w-4 text-teal-300" /><h3 className="text-lg font-semibold tracking-tight text-foreground">{scheduledMode ? "02 · Ruta y vehículo" : "03 · Ruta y vehículo"}</h3></div>
            <div className="relative z-10 space-y-4">
              <div className="grid gap-3 sm:grid-cols-2">
                <div className="space-y-1.5"><Label htmlFor="care-service">Servicio</Label>
                  <select id="care-service" disabled={scheduledMode} value={scheduledMode ? "passenger" : service} onChange={(e) => { setService(e.target.value as ServiceCode); invalidateRequest(); }} className="flex h-11 w-full rounded-xl border border-teal-300/20 bg-background/80 px-3 text-sm font-medium text-foreground shadow-inner focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-teal-400/40 admin-graphite-control admin-graphite-control">
                    {SERVICES.map((item) => <option key={item.value} value={item.value}>{item.label}</option>)}
                  </select>
                </div>
                <div className="space-y-1.5"><Label htmlFor="care-vehicle">Vehículo</Label>
                  <select id="care-vehicle" value={vehicle} onChange={(e) => { setVehicle(e.target.value as VehicleCode); invalidateRequest(); }} className="flex h-11 w-full rounded-xl border border-teal-300/20 bg-background/80 px-3 text-sm font-medium text-foreground shadow-inner focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-teal-400/40 admin-graphite-control admin-graphite-control">
                    {VEHICLES.map((item) => <option key={item.value} value={item.value}>{item.label}</option>)}
                    {(comfortAvailable || isComfort) ? <option value={COMFORT_OPTION.value} disabled={!comfortAvailable}>{COMFORT_OPTION.label}{!comfortAvailable ? " · no disponible" : ""}</option> : null}
                  </select>
                </div>
              </div>
              {isComfort ? (
                <p role={validComfort ? "status" : "alert"} className="rounded-lg border border-amber-500/25 p-2 text-xs text-muted-foreground">
                  {validComfort ? "Auto Confort: tarifa oficial independiente. Solo carrera inmediata; se ofrecerá a automóviles homologados."
                    : manualPriceMode ? "Auto Confort requiere seleccionar el precio calculado por la plataforma."
                    : "Auto Confort no está disponible para esta solicitud. Revisa la disponibilidad o elige explícitamente otro vehículo; no se usará Auto estándar automáticamente."}
                </p>
              ) : null}
              {!scheduledMode && immediatePassengersEnabled && service === "passenger" ? (
                <div className="space-y-1.5"><Label htmlFor="care-passengers">Cantidad de pasajeros</Label>
                  <Input id="care-passengers" type="number" min={1} max={64} step={1} inputMode="numeric"
                    value={passengers} required aria-invalid={!validPassengers}
                    disabled={publish.isPending || prepareWhatsAppQuote.isPending || confirmAttestedQuote.isPending || markWhatsAppQuoteSent.isPending || confirmWhatsAppQuote.isPending}
                    className="h-11 border-teal-300/20 bg-background/80 text-sm shadow-inner admin-graphite-control"
                    onChange={(event) => { setPassengers(event.target.value); invalidateRequest(); }} placeholder="Ej. 3" />
                  {legacyQuoteRecovery ? <p className="text-xs text-muted-foreground">Cotización anterior. Cambiar este dato prepara una nueva cotización, que requiere confirmación.</p>
                    : <p className="text-xs text-muted-foreground">Indica el total real, de 1 a 64. Solo se considerarán vehículos con las plazas registradas suficientes.</p>}
                  {!validPassengers ? <p role="alert" className="text-xs text-amber-200">Indica una cantidad entera de pasajeros (1–64).</p> : null}
                </div>
              ) : null}
              {!scheduledMode && service === "cargo" ? <div className="space-y-1.5"><Label htmlFor="care-weight">Peso de la carga (kg)</Label>
                <Input id="care-weight" type="number" min="0.1" max="10000" step="0.1" value={cargoWeight} className="h-11 border-teal-300/20 bg-background/80 text-sm shadow-inner admin-graphite-control" onChange={(e) => { setCargoWeight(e.target.value); invalidateRequest(); }} />
              </div> : null}
              {stopField("origin", origin)}
              {stopField("destination", destination)}
              {!scheduledMode && !whatsappMode ? (
              <div className="space-y-1.5"><Label htmlFor="care-contact">Contacto preferido</Label>
                <select id="care-contact" value={preferredContact} onChange={(e) => { setPreferredContact(e.target.value); invalidateRequest(); }} className="flex h-11 w-full rounded-xl border border-teal-300/20 bg-background/80 px-3 text-sm font-medium text-foreground shadow-inner focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-teal-400/40 admin-graphite-control admin-graphite-control">
                  <option value="phone">Llamada</option><option value="whatsapp">WhatsApp</option><option value="sms">SMS</option>
                </select>
              </div>
              ) : null}
              <div className="space-y-1.5"><Label htmlFor="care-notes">Indicaciones al conductor</Label>
                <Textarea id="care-notes" rows={3} maxLength={500} placeholder="Referencia o instrucciones de recogida" value={notes} className="border-teal-300/20 bg-background/80 text-sm leading-relaxed shadow-inner placeholder:text-muted-foreground/75 focus-visible:ring-teal-400/40" onChange={(e) => { setNotes(e.target.value); invalidateRequest(); }} />
              </div>
            </div>
          </section>
        </div>
        <aside className="min-w-0 space-y-3 xl:sticky xl:top-4" aria-label="Mapa y resumen de la carrera">
          <section className="relative overflow-hidden rounded-[22px] border border-cyan-400/25 bg-gradient-to-b from-cyan-500/[0.07] via-background to-background p-3 shadow-[0_20px_48px_-33px_rgba(34,211,238,0.42)] ring-1 ring-inset ring-white/[0.025] sm:p-4 admin-graphite-panel">
            <div className="mb-3 flex flex-wrap items-center justify-between gap-2"><div className="flex items-center gap-2"><Navigation className="h-5 w-5 text-cyan-300" /><h3 className="text-lg font-semibold tracking-tight text-foreground">Mapa del servicio</h3></div>
              <span className="rounded-full border border-cyan-400/20 bg-cyan-400/[0.075] px-3 py-1 text-[11px] text-cyan-100">Origen → destino</span>
            </div>
            <MarketplaceTestRouteMap projectId={projectId} origin={originPoint} destination={destinationPoint}
              route={scheduledMode ? [] : validQuote?.routePoints ?? []} picking={picking} heightClassName="h-[285px] w-full sm:h-[350px] lg:h-[440px]"
              ariaLabel="Mapa interactivo de solicitud para cliente" onPick={(kind, lat, lon) => { void pickFromMap(kind, lat, lon); }} />
            <div className="mt-3 flex flex-wrap gap-2">
              <Button type="button" size="sm" variant={picking === "origin" ? "default" : "outline"} onClick={() => setPicking("origin")} className="gap-1"><MapPin className="h-4 w-4" /> Origen</Button>
              <Button type="button" size="sm" variant={picking === "destination" ? "default" : "outline"} onClick={() => setPicking("destination")} className="gap-1"><MapPin className="h-4 w-4" /> Destino</Button>
              <Button type="button" size="sm" variant="outline" onClick={() => { setStop("origin",null); setStop("destination",null); }} className="gap-1"><Route className="h-4 w-4" /> Limpiar ruta</Button>
            </div>
            <p className="mt-2 text-sm leading-relaxed text-muted-foreground">Marca el origen y el destino o elige las direcciones exactas en el mapa.</p>
            <details className="mt-3 rounded-xl border border-border/45 bg-background/40 p-3 admin-graphite-inset">
              <summary className="cursor-pointer text-xs font-semibold text-muted-foreground">Estado de la flota</summary>
            <div className="mt-3 grid grid-cols-1 gap-2 text-xs sm:grid-cols-3">
              <div className="rounded-xl border border-border/60 bg-background/55 p-2 admin-graphite-inset"><span className="block text-muted-foreground">Trabajando</span><strong>{live.data?.summary.workingDrivers ?? "—"}</strong></div>
              <div className="rounded-xl border border-border/60 bg-background/55 p-2 admin-graphite-inset"><span className="block text-muted-foreground">GPS reciente</span><strong>{live.data?.summary.driversWithFreshLocation ?? "—"}</strong></div>
              <div className="rounded-xl border border-border/60 bg-background/55 p-2 admin-graphite-inset"><span className="block text-muted-foreground">Activas</span><strong>{live.data?.summary.activeJobs ?? "—"}</strong></div>
            </div>
            </details>

          </section>
          {maySchedule && !isComfort ? (
            <MarketplaceScheduledAssignmentPanel
              active={privateScheduledMode && careTab === "requests"}
              projectId={projectId} customer={customer}
              origin={originPoint ? { ...originPoint, text: origin } : null}
              destination={destinationPoint ? { ...destinationPoint, text: destination } : null}
              vehicleCode={vehicle} vehicleLabel={VEHICLES.find((item) => item.value === vehicle)?.label ?? vehicle}
              notes={notes} onNextSegment={prepareNextSegment} onOpenJob={onOpenJob}
              focusAssignmentId={dispatchReferenceTarget?.entity_kind === "assignment" ? dispatchReferenceTarget.entity_id : undefined} />
          ) : null}
          {mayOpenScheduling && !isComfort ? <MarketplaceOpenScheduledOffersPanel
            key={projectId+":"+schedulingActorId}
            active={openScheduledMode && careTab==="requests"}
            projectId={projectId} customer={customer}
            origin={originPoint ? {...originPoint,text:origin} : null}
            destination={destinationPoint ? {...destinationPoint,text:destination} : null}
            vehicleCode={vehicle} notes={notes}
            onNextSegment={prepareNextSegment} onOpenJob={onOpenJob}
            focusOfferId={dispatchReferenceTarget?.entity_kind === "open_offer" ? dispatchReferenceTarget.entity_id : undefined}/> : null}
          {openScheduledModeSelected && !mayOpenScheduling ? <p role="alert" className="text-xs text-amber-200">No hay acceso a ofertas futuras. No se enviará una carrera inmediata; vuelve a solicitud habitual explícitamente.</p> : null}
          {!scheduledMode ? <section className="relative isolate overflow-hidden rounded-[22px] border border-emerald-400/25 bg-gradient-to-br from-emerald-500/[0.09] via-background to-background p-4 shadow-[0_18px_46px_-33px_rgba(16,185,129,0.42)] ring-1 ring-inset ring-white/[0.025] sm:p-3 admin-graphite-panel">
            <ShieldCheck aria-hidden="true" className="pointer-events-none absolute -right-2 top-3 h-24 w-24 text-emerald-300/[0.05] sm:h-32 sm:w-32" />
            <div className="relative z-10 mb-3 flex items-center gap-2"><ShieldCheck className="h-5 w-5 text-emerald-300" /><h3 className="text-lg font-semibold tracking-tight text-foreground">Cotización del recorrido</h3></div>
            <div className="grid gap-2 sm:grid-cols-3">
              <div className="relative z-10 min-w-0 rounded-xl border border-emerald-400/15 bg-background/85 p-3 shadow-[inset_0_1px_3px_rgba(0,0,0,0.18)] admin-graphite-inset"><span className="block text-xs text-muted-foreground">Distancia</span><strong className="block text-lg font-semibold tabular-nums text-foreground">{validQuote ? `${validQuote.distanceKm.toFixed(2)} km` : "—"}</strong></div>
              <div className="relative z-10 min-w-0 rounded-xl border border-emerald-400/15 bg-background/85 p-3 shadow-[inset_0_1px_3px_rgba(0,0,0,0.18)] admin-graphite-inset"><span className="block text-xs text-muted-foreground">Tiempo</span><strong className="block text-lg font-semibold tabular-nums text-foreground">{validQuote ? `${Math.ceil(validQuote.durationSeconds / 60)} min` : "—"}</strong></div>
              <div className="relative z-10 min-w-0 rounded-xl border border-emerald-400/15 bg-background/85 p-3 shadow-[inset_0_1px_3px_rgba(0,0,0,0.18)] admin-graphite-inset"><span className="block text-xs text-muted-foreground">Tarifa de plataforma</span><strong className="block text-lg font-semibold tabular-nums text-foreground">{validQuote ? `${validQuote.recommendedPrice.toLocaleString("es-CU")} CUP` : "—"}</strong></div>
            </div>
            {immediatePassengersFlag && !immediateFeatureAvailable ? <p role="alert" className="mt-2 text-xs text-amber-200">No está disponible la verificación de solicitudes inmediatas. No se podrá cotizar ni publicar hasta recuperar el acceso.</p> : null}
            {immediatePassengersEnabled && service === "passenger" ? <p className="relative z-10 mt-2 text-xs text-muted-foreground">Pasajeros: <strong>{passengerCount ?? "Por confirmar"}</strong></p> : null}
            {quoteLoading ? <p className="mt-2 flex items-center gap-1 text-xs text-cyan-200"><Clock3 className="h-3.5 w-3.5" /> Calculando recorrido…</p> : null}
            {quoteError ? <p role="alert" className="mt-2 text-xs text-amber-200">{quoteError}</p> : null}
            <div className="relative z-10 mt-3 flex min-w-0 flex-wrap items-center gap-2 break-words text-sm text-muted-foreground"><Phone className="h-3.5 w-3.5" /> {customerName.trim() || "Sin identificar"} · {normalizedPhone || "Sin teléfono"}</div>
            <p className="relative z-10 mt-2 text-xs leading-relaxed text-muted-foreground">El servidor vuelve a verificar la ruta y la tarifa de plataforma antes de publicar. Esta modalidad publica una carrera inmediata; para una recogida futura utiliza «Programar y asignar» o «Programar y ofrecer» cuando estén disponibles.</p>
            {maySetManualPrice ? (
              <fieldset className="relative z-10 mt-3 space-y-2 rounded-xl border border-emerald-400/25 bg-background/65 p-3">
                <legend className="px-1 text-xs font-semibold text-foreground">Importe de esta carrera</legend>
                <label className="flex items-center gap-2 text-sm">
                  <input type="radio" name="care-price-mode" checked={!manualPriceMode}
                    disabled={!!published || publish.isPending || prepareWhatsAppQuote.isPending}
                    onChange={() => { setPriceMode("platform"); invalidateRequest(); }} /> Precio calculado por la plataforma
                </label>
                <label className="flex items-center gap-2 text-sm">
                  <input type="radio" name="care-price-mode" checked={manualPriceMode}
                    disabled={isComfort || !!published || publish.isPending || prepareWhatsAppQuote.isPending}
                    onChange={() => { setPriceMode("manual"); if (!immediatePassengersEnabled) { setWhatsappMode(true); setPreferredContact("whatsapp"); } invalidateRequest(); }} /> Precio manual autorizado
                </label>
                {manualPriceMode ? (
                  <div className="space-y-2">
                    <Label htmlFor="care-manual-price">Precio total (CUP sin centavos)</Label>
                    <Input id="care-manual-price" inputMode="numeric" value={manualPrice} maxLength={6}
                      disabled={!!published || publish.isPending || prepareWhatsAppQuote.isPending}
                      onChange={(e) => { setManualPrice(e.target.value); invalidateRequest(); }} placeholder="2500" />
                    <Label htmlFor="care-manual-reason">Motivo del precio manual (privado)</Label>
                    <Textarea id="care-manual-reason" value={manualReason} rows={2} maxLength={240}
                      disabled={!!published || publish.isPending || prepareWhatsAppQuote.isPending}
                      onChange={(e) => { setManualReason(e.target.value); invalidateRequest(); }} />
                    <p className="text-xs text-muted-foreground">No cambia las tarifas de la plataforma. {useImmediateV2 ? "Confirma con el cliente este importe y registra su aceptación real antes de publicar." : "Debes enviar al cliente este importe y registrar su aceptación antes de publicar."}</p>
                    {effectivePrice !== null ? <p className="text-sm font-semibold text-emerald-200">Importe a cobrar: {effectivePrice.toLocaleString("es-CU")} CUP</p> : null}
                  </div>
                ) : null}
              </fieldset>
            ) : manualPriceMode ? <p role="alert" className="text-xs text-amber-200">El precio manual requiere acceso de administrador. No se publicará esta cotización.</p> : null}
            {requiresAcceptedQuote ? (
              <div className="mt-4 space-y-3 border-t border-border/50 pt-3">
                <h4 className="flex items-center gap-2 text-base font-semibold text-foreground"><Send className="h-4 w-4 text-emerald-300" /> 04 · Cotizar, aceptar y publicar</h4>
                {!whatsappQuote ? (
                  <div className="space-y-2">
                    <p className="text-xs text-muted-foreground">El servidor verifica la tarifa de plataforma y guarda el importe {useImmediateV2 ? "y los datos de esta cotización." : "de esta cotización."}</p>
                    {priorQuoteId ? <p className="text-xs text-amber-200">Se sustituirá la referencia anterior {priorQuoteId.slice(0,8).toUpperCase()}. La nueva cotización requiere aceptación real.</p> : null}
                    <Button type="button" onClick={() => prepareWhatsAppQuote.mutate()}
                      disabled={!canPrepareWhatsAppQuote || prepareWhatsAppQuote.isPending} className="w-full">
                      {prepareWhatsAppQuote.isPending ? "Verificando tarifa…" : useImmediateV2 ? "Preparar cotización" : "Preparar cotización para WhatsApp"}
                    </Button>
                  </div>
                ) : (
                  <div className="space-y-3 rounded-xl border border-emerald-400/25 bg-emerald-500/[0.05] p-3">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <strong className="text-xs">Referencia privada de cotización {whatsappQuote.id.slice(0, 8).toUpperCase()}</strong>
                      <span className="text-[11px] text-emerald-200">
                        {whatsappQuote.status === "quoted" ? (useImmediateV2 ? "Pendiente de confirmación" : "Pendiente de envío") :
                          whatsappQuote.status === "sent" ? "Esperando al cliente" :
                          whatsappQuote.status === "accepted" ? "Aceptada por el cliente" : whatsappQuote.status === "superseded" ? "Sustituida" : "Publicada"}
                      </span>
                    </div>
                    <MarketplaceDispatchReference projectId={projectId} kind="quote" id={whatsappQuote.id} enabled={canManageMarketplace && canViewCustomers} />
                    <p className="text-xs">Importe informado: <strong>{Number(whatsappQuote.expected_price).toLocaleString("es-CU")} CUP</strong></p>
                    {immediatePassengersEnabled && whatsappQuote.service_code === "passenger" ? <p className="text-xs">Pasajeros: <strong>{savedPassengerCount(whatsappQuote)}</strong></p> : null}
                    {!quoteMatchesCurrent ? (
                      <p role="alert" className="text-xs text-amber-200">Los datos, el precio o la vigencia no coinciden. Prepara una cotización nueva.</p>
                    ) : null}
                    {(whatsappMode || useImmediateV2) ? <Textarea rows={6} readOnly value={quoteWhatsAppText} aria-label="Texto de cotización para enviar al cliente" className="text-xs" /> : null}
                    {(whatsappMode || useImmediateV2) && quoteWhatsAppLink && quoteMatchesCurrent ? (
                      <AdminWhatsAppOpenChooser links={quoteWhatsAppLink}
                        driverName={customer?.display_name ?? "cliente"}
                        inviteToGroup={false} buttonLabel="Abrir WhatsApp con cotización"
                        onChoose={() => setWhatsappOpened(true)}
                        buttonClassName="inline-flex min-h-11 w-full items-center justify-center gap-2 rounded-lg border border-emerald-400/35 bg-emerald-500/10 px-3 py-2 text-xs font-semibold text-emerald-200 hover:bg-emerald-500/20" />
                    ) : null}
                    {(whatsappMode || useImmediateV2) && whatsappQuote.status === "quoted" && quoteMatchesCurrent ? (
                      <div className="space-y-2">
                        <p className="text-[11px] text-muted-foreground">
                          {whatsappOpened ? "WhatsApp se abrió. El envío aún no está confirmado." : "Abrir WhatsApp no envía el mensaje automáticamente."}
                        </p>
                        <Button type="button" variant="outline" className="w-full"
                          disabled={markWhatsAppQuoteSent.isPending || confirmAttestedQuote.isPending || !!priorQuoteId}
                          onClick={() => {
                            if (window.confirm("¿Enviaste realmente esta cotización al cliente por WhatsApp?"))
                              markWhatsAppQuoteSent.mutate();
                          }}>He enviado la cotización</Button>
                      </div>
                    ) : null}
                    {!useImmediateV2 && whatsappMode && whatsappQuote.status === "sent" && quoteMatchesCurrent ? (
                      <div className="space-y-2">
                        <Label htmlFor="care-whatsapp-acceptance">Respuesta de aceptación recibida en WhatsApp</Label>
                        <Textarea id="care-whatsapp-acceptance" rows={2} maxLength={240} value={acceptanceExcerpt}
                          onChange={(event) => { setAcceptanceExcerpt(event.target.value); setAcceptanceReviewed(false); }}
                          placeholder="Copia la respuesta del cliente, por ejemplo: Acepto la cotización ABCD1234" />
                        <label className="flex items-start gap-2 text-xs text-muted-foreground">
                          <input type="checkbox" checked={acceptanceReviewed}
                            onChange={(event) => setAcceptanceReviewed(event.target.checked)} className="mt-0.5" />
                          He revisado personalmente que esta respuesta corresponde al cliente, a esta cotización y al precio indicado.
                        </label>
                        <Button type="button" className="w-full"
                          disabled={!acceptanceReviewed || acceptanceExcerpt.trim().length < 2 || confirmWhatsAppQuote.isPending || confirmAttestedQuote.isPending || !!priorQuoteId}
                          onClick={() => confirmWhatsAppQuote.mutate()}>
                          Registrar aceptación del cliente
                        </Button>
                      </div>
                    ) : null}
                    {useImmediateV2 && quoteMatchesCurrent && (whatsappQuote.status === "quoted" || whatsappQuote.status === "sent") ? (
                      <fieldset className="space-y-3 rounded-xl border border-cyan-400/20 bg-background/65 p-3">
                        <legend className="px-1 text-xs font-semibold">Confirmación del cliente por el operador</legend>
                        <p className="text-xs text-muted-foreground">Registra solo una conversación real. Si enviaste una sola cotización vigente y el cliente respondió «ACEPTO» desde su contacto, copia esa respuesta. Si hay varias cotizaciones o una corrección, comprueba cuál aceptó y describe la ruta, cantidad e importe confirmados. No necesitas un código.</p>
                        <Label htmlFor="care-confirmation-channel">Vía de confirmación</Label>
                        <select id="care-confirmation-channel" value={confirmationChannel}
                          onChange={(event) => { setConfirmationChannel(event.target.value as ConfirmationChannel); setConfirmedFacts(false); }}
                          className="flex h-11 w-full rounded-xl border border-teal-300/20 bg-background/80 px-3 text-sm">
                          {Object.entries(CONFIRMATION_CHANNELS).map(([value,label]) => <option key={value} value={value}>{label}</option>)}
                        </select>
                        <Label htmlFor="care-confirmation-evidence">Evidencia real (nota privada del operador)</Label>
                        <Textarea id="care-confirmation-evidence" rows={3} maxLength={240} value={confirmationEvidence}
                          onChange={(event) => { setConfirmationEvidence(event.target.value); setConfirmedFacts(false); }}
                          placeholder={confirmationChannel === "whatsapp" ? "ACEPTO (solo una cotización enviada y vigente), o describe la respuesta exacta que identifica esta oferta." : "Resume qué confirmó realmente el cliente, incluida la corrección si la hubo."} />
                        {bareConfirmationNeedsSent ? <p role="status" className="text-xs text-amber-200">Si solo anotaste ACEPTO, primero marca el envío real por WhatsApp y comprueba la respuesta del cliente. Para otra vía, describe lo que confirmó.</p> : null}
                        <div className="rounded-lg border border-border/50 bg-background/70 p-2 text-xs">
                          <p><strong>Ruta:</strong> {whatsappQuote.origin_text} → {whatsappQuote.destination_text}</p>
                          <p><strong>Vehículo:</strong> {vehicleLabel(whatsappQuote.vehicle_category_code)}</p>
                          {whatsappQuote.service_code === "passenger" ? <p><strong>Pasajeros:</strong> {savedPassengerCount(whatsappQuote)}</p> : null}
                          <p><strong>Precio total:</strong> {Number(whatsappQuote.expected_price).toLocaleString("es-CU")} CUP</p>
                        </div>
                        <label className="flex items-start gap-2 text-xs text-muted-foreground">
                          <input type="checkbox" id="care-confirmed-facts" checked={confirmedFacts}
                            onChange={(event) => setConfirmedFacts(event.target.checked)} className="mt-0.5" />
                          Confirmo que el cliente aceptó realmente esta ruta, {whatsappQuote.service_code === "passenger" ? "esta cantidad de pasajeros y " : ""}el precio total indicado. Si fue por WhatsApp, comprobé el contacto y cuál cotización aceptó.
                        </label>
                        <Button type="button" variant="outline" className="w-full"
                          disabled={!canAttest || confirmAttestedQuote.isPending || markWhatsAppQuoteSent.isPending || confirmWhatsAppQuote.isPending}
                          onClick={() => confirmAttestedQuote.mutate()}>
                          {confirmAttestedQuote.isPending ? "Registrando…" : "Registrar confirmación del cliente"}
                        </Button>
                      </fieldset>
                    ) : null}
                    {whatsappQuote.status === "accepted" && quoteMatchesCurrent ? (
                      <div className="flex items-start gap-2 text-xs text-emerald-200">
                        <CheckCircle2 className="mt-0.5 h-4 w-4 shrink-0" /> <span>Aceptación registrada. Puedes publicar la carrera con su importe aceptado.{whatsappQuote.confirmation_channel ? <><br/>Vía: {CONFIRMATION_CHANNELS[whatsappQuote.confirmation_channel]}{whatsappQuote.confirmation_evidence ? <><br/>Nota privada: {whatsappQuote.confirmation_evidence}</> : null}</> : null}</span>
                      </div>
                    ) : null}
                    <Button type="button" variant="ghost" size="sm" className="w-full text-xs"
                      onClick={() => { invalidateRequest(); setQuoteRefresh((current) => current + 1); }}>
                      Preparar una cotización nueva
                    </Button>
                  </div>
                )}
              </div>
            ) : null}
            <div className="mt-4 border-t border-border/50 pt-4" aria-label="Confirmar publicación de la carrera">
              {published ? (
                <div className="space-y-2 rounded-xl border border-emerald-400/30 bg-emerald-500/[0.08] p-3">
                  <p className="flex items-center gap-2 text-sm font-semibold text-emerald-200"><CheckCircle2 className="h-4 w-4" /> Carrera publicada correctamente</p>
                  <MarketplaceDispatchReference projectId={projectId} kind="job" id={published.job_id} enabled={canManageMarketplace && canViewCustomers} />
                  <p className="break-all text-xs">ID: {published.job_id}</p>
                  {isComfort ? <p className="text-xs text-muted-foreground">Auto Confort · estado de publicación recibido del servidor: {published.status}. Esto no confirma por sí solo la asignación de conductor.</p> : null}
                  <div className="flex flex-wrap gap-3">
                    <button type="button" onClick={() => onOpenJob(published.job_id)} className="inline-flex gap-1 text-xs font-semibold text-emerald-200 underline-offset-2 hover:underline">Ver detalle de carrera <ArrowRight className="h-3.5 w-3.5" /></button>
                    <a href={`/admin/proyectos/${encodeURIComponent(projectId)}/trabajos?vista=trabajos`} className="inline-flex gap-1 text-xs font-semibold text-emerald-200 underline-offset-2 hover:underline">Abrir Operaciones</a>
                  </div>
                  <p className="text-xs text-muted-foreground">Comprueba la asignación en el detalle antes de confirmar un conductor al cliente. Para atender otro cliente, pulsa Nueva solicitud.</p>
                </div>
              ) : (
                <>
                  {publish.isError ? <p role="alert" className="mb-2 rounded-lg border border-rose-400/30 bg-rose-500/10 p-2 text-xs text-rose-200">{message(publish.error)}</p> : null}
                  <Button type="button" disabled={!canPublish || publish.isPending} onClick={confirmPublish} className="w-full gap-2">
                    <ArrowRight className="h-4 w-4" /> {publish.isPending ? "Publicando…" : "Publicar carrera real"}
                  </Button>
                  <p className="text-center text-xs text-muted-foreground">{!immediateFeatureAvailable ? "Verificación no disponible; no se publicará" : !customer ? "Identifica o registra primero al cliente" : !validPassengers ? "Indica la cantidad de pasajeros" : !validQuote ? "Selecciona origen y destino y espera la tarifa" : !validCargo ? "Indica el peso de la carga" : !canManageMarketplace ? "Tu rol no puede publicar carreras" : manualPriceMode && !validPriceMode ? "Completa el importe manual y su motivo" : requiresAcceptedQuote && !acceptedWhatsAppQuote ? (useImmediateV2 ? "Registra la confirmación real del cliente antes de publicar" : "WhatsApp: primero envía el precio y registra la aceptación del cliente") : "Se solicitará confirmación antes de publicar en la plataforma"}</p>
                </>
              )}

            </div>
          </section> : null}
          {!scheduledMode ? <div className="flex items-center gap-2 px-1 text-xs text-emerald-200/80"><CheckCircle2 className="h-3.5 w-3.5" /> Las carreras se vinculan a Clientes y al despacho real.</div> : null}
        </aside>
      </div>
      {canManageContact ? (
        <section id="care-lite-settings-panel" role="tabpanel" aria-labelledby="care-lite-settings-tab" tabIndex={0}
          className={careTab === "lite-settings" ? "relative overflow-hidden rounded-[22px] border border-cyan-400/25 bg-gradient-to-br from-cyan-500/[0.075] via-background to-background p-3 shadow-[0_18px_46px_-33px_rgba(34,211,238,0.4)] sm:p-5" : "hidden"}>
          <div className="mb-4 space-y-1">
            <h3 className="text-lg font-semibold">Configuración del canal WhatsApp Lite</h3>
            <p className="text-xs text-muted-foreground">
              Administra el teléfono y los horarios del canal. Esto no modifica las carreras ni las cotizaciones.
            </p>
          </div>
          <MarketplaceLiteContactCard projectId={projectId} />
        </section>
      ) : null}
    </div>
  );
}
