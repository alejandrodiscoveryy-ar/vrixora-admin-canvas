import MarketplaceServiceShareButton from "@/features/admin/MarketplaceServiceShareButton";
import { MarketplaceDispatchReference } from "@/features/admin/MarketplaceDispatchReference";
import DriverVerifiedBadge from "@/features/admin/DriverVerifiedBadge";
import AdminWhatsAppOpenChooser from "@/features/admin/AdminWhatsAppOpenChooser";
import { driverWhatsAppLinks } from "@/lib/driver-whatsapp";
import MarketplaceDriverConsistencyPanel from "@/features/admin/MarketplaceDriverConsistencyPanel";
import { useDriverVerifications } from "@/hooks/useDriverVerifications";
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { getSupabaseClient } from "@/lib/supabase";
import { effectiveHavanaTimeZone } from "@/lib/havana-official-time";
import { toast } from "sonner";
import { createPortal } from "react-dom";
import mapboxgl, { type CircleLayerSpecification } from "mapbox-gl";
import "mapbox-gl/dist/mapbox-gl.css";
import { loadOperationalLocalMapStyle } from "./operational-local-map-style";
import { marketplaceRoutePaint, marketplaceRouteStyle } from "@/lib/marketplace-route-style";

if (typeof window !== "undefined") {
  mapboxgl.prewarm();
}
import {
  AlertTriangle,
  Copy,
  Clock3,
  ChevronDown,
  MapPin,
  MessageCircle,
  Package,
  Maximize2,
  Minimize2,
  Navigation,
  PanelRightClose,
  PanelRightOpen,
  RefreshCw,
  Route,
  SlidersHorizontal,
  UserRound,
  Users,
  Trophy,
} from "lucide-react";
import { Button } from "@/components/ui/button";
import { supabaseServices } from "@/lib/services";
import {
  getMarketplaceOperationalDriverAvatars,
  getMarketplaceOperationalMap,
  getMarketplaceJobNotificationRecipients,
  getMarketplaceOperationalMapConfig,
  getMarketplaceOperationalRoutes,
  getMarketplaceOperationalStaticMap,
  type MarketplaceOperationalDriver,
  type MarketplaceOperationalJob,
} from "@/lib/marketplace-map";

const MAP_SOURCE_POINTS = "tuktuk-live-points";
const MAP_SOURCE_ROUTES = "tuktuk-live-routes";
const MAP_LAYERS = {
  routes: "tuktuk-live-routes-trip-layer",
  routesSelected: "tuktuk-live-routes-trip-selected-layer",
  routesPickup: "tuktuk-live-routes-pickup-layer",
  routesPickupSelected: "tuktuk-live-routes-pickup-selected-layer",
  driversFresh: "tuktuk-live-drivers-fresh-layer",
  driversStale: "tuktuk-live-drivers-stale-layer",
  incidents: "tuktuk-live-incidents-layer",
} as const;

type LayerKey = "drivers" | "pickups" | "destinations" | "routes" | "incidents";
type LayerState = Record<LayerKey, boolean>;

type Coordinate = [number, number];

const defaultLayers: LayerState = {
  drivers: true,
  pickups: true,
  destinations: true,
  routes: true,
  incidents: true,
};

const statusLabel = (status: string | null) =>
  ({
    published: "Buscando conductor",
    expired: "Vencida · sin conductor",
    accepted: "Aceptado",
    en_route: "En camino",
    pickup: "Recogida",
    in_progress: "En curso",
    completed: "Completado",
    incident: "Incidencia",
  })[status ?? ""] ??
  status ??
  "—";

const vehicleCategoryLabel = (code: string | null) =>
  ({
    motorcycle: "Moto",
    bicitaxi: "Bicitaxi",
    tricycle: "Triciclo",
    light_car: "Auto",
    van: "Furgoneta",
    truck: "Camion",
    other: "Otro",
  })[code ?? ""] ??
  code ??
  "Modalidad s/d";

type OperationalPinKind = "driver" | "customer" | "destination";
// A clear difference between service, availability and old GPS is crucial in dispatch.
type DriverPinState = "available" | "busy" | "stale" | "offline" | "historic" | "unavailable";
function driverPinState(driver: MarketplaceOperationalDriver): DriverPinState {
  // Business state first: grey always means Descansando. A driver with
  // Trabajando enabled stays orange without fresh GPS, even after 24 hours.
  // GPS age is a separate signal, not a reason to call a working driver off.
  if (driver.activeJobId) return "busy";
  if (!driver.acceptingJobs)
    return hasHistoricalDriverCoordinate(driver) ? "historic" : "unavailable";
  if (!driver.locationFresh) {
    // GPS only: an Android driver may continue transmitting positions while
    // app heartbeats pause in background. Never use that heartbeat to infer GPS.
    const age = mapPositionAgeMs(driver.capturedAt);
    return age == null || age > 15 * 60_000 ? "offline" : "stale";
  }
  if (driver.isAvailable) return "available";
  // Still Trabajando: not eligible for new work, but not Descansando.
  return "offline";
}
const driverPinStateLabel: Record<DriverPinState, string> = {
  available: "Trabajando · GPS reciente",
  busy: "En servicio",
  stale: "Trabajando · GPS atrasado (5–15 min)",
  offline: "Trabajando · GPS sin actualizar (>15 min)",
  historic: "Descansando · última ubicación histórica (>24 h)",
  unavailable: "Descansando",
};
type MapViewMode = "operations" | "coverage";
type CoverageFilter = "all" | "available" | "busy" | "stale" | "resting";
type OperationalAgendaTab = "drivers" | "consistency" | "services" | "clients";

function operationalPinIconSvg(
  kind: OperationalPinKind,
  vehicleCategoryCode: string | null = null,
) {
  if (kind === "customer") {
    return `
      <circle cx="24" cy="18.2" r="4" fill="#1e293b"/>
      <path
        d="M16.7 30c.8-5 3.4-7.4 7.3-7.4s6.5 2.4 7.3 7.4H16.7Z"
        fill="#1e293b"
      />
    `;
  }

  if (kind === "destination") {
    return `
      <path
        d="M18.8 31V14.2"
        fill="none"
        stroke="#1e293b"
        stroke-width="2"
        stroke-linecap="round"
      />
      <path
        d="M20 14.8h11v8H20z"
        fill="#ffffff"
        stroke="#1e293b"
        stroke-width="1.2"
        stroke-linejoin="round"
      />
      <path d="M20 14.8h5.5v4H20z" fill="#1e293b"/>
      <path d="M25.5 18.8H31v4h-5.5z" fill="#1e293b"/>
    `;
  }

  // One deterministic 24x24 glyph system for the map, legend and agenda.
  return `<g transform="translate(14.64 11.64) scale(.78)" color="#ffffff">${vehicleModeGlyph(vehicleCategoryCode)}</g>`;
}

// Material Design Icons by Pictogrammers (Apache-2.0); see public/licenses/mdi.txt.
// Motorbike and fallback package use MDI; other compact silhouettes are TukTuk-specific.
function vehicleModeGlyph(vehicleCategoryCode: string | null) {
  const filled = (d: string) => `<path fill="currentColor" fill-rule="evenodd" d="${d}"/>`;
  // mdi:motorbike (d826a15ebb1c1e9f5d6a9be18a4afaa8208544d7)
  if (vehicleCategoryCode === "motorcycle") return filled("M17.42,10L13.41,6H9V8H12.59L14.59,10H6.5C4,10 2,12 2,14.5C2,17 4,19 6.5,19C8.72,19 10.56,17.38 10.92,15.27L13.04,14C13,14.17 13,14.33 13,14.5C13,17 15,19 17.5,19C20,19 22,17 22,14.5C22,12 20,10 17.5,10M8.84,15.26C8.5,16.27 7.58,17 6.47,17C5.09,17 3.97,15.88 3.97,14.5C3.97,13.12 5.09,12 6.47,12C7.59,12 8.5,12.74 8.84,13.75H6V15.25L8.84,15.26M17.47,17C16.09,17 14.97,15.88 14.97,14.5C14.97,13.12 16.09,12 17.47,12A2.5,2.5 0 0,1 19.97,14.5A2.5,2.5 0 0,1 17.47,17Z");
  // Compact square silhouettes approved for small UI badges.
  if (vehicleCategoryCode === "tricycle") return filled("M5 4H16L21 11V18H20V21H16V18H8V21H4V18H3V7Q3 4 5 4ZM5 7V12H10V7ZM12 7V12H18L15 7Z");
  if (vehicleCategoryCode === "light_car") return filled("M5 5H19L22 12V19H19V21H16V19H8V21H5V19H2V12ZM6 7L4.5 11H19.5L18 7ZM5 14V16H8V14ZM16 14V16H19V14Z");
  if (vehicleCategoryCode === "van") return filled("M3 5H17L22 11V18H20A3 3 0 0 1 14 18H9A3 3 0 0 1 3 18H1V7ZM4 7V11H8V7ZM10 7V11H14V7ZM16 7V11H19.5L16.5 7ZM6 16A2 2 0 1 0 6 20A2 2 0 0 0 6 16ZM17 16A2 2 0 1 0 17 20A2 2 0 0 0 17 16Z");
  if (vehicleCategoryCode === "truck") return filled("M2 4H14V8H19L23 13V18H21A3.5 3.5 0 0 1 14 18H10A3.5 3.5 0 0 1 3 18H1V5ZM16 10V13H20L18 10ZM6.5 16A2 2 0 1 0 6.5 20A2 2 0 0 0 6.5 16ZM17.5 16A2 2 0 1 0 17.5 20A2 2 0 0 0 17.5 16Z");
  if (vehicleCategoryCode === "bicitaxi") {
    // Compact Cuban pedicab: bicycle front, passenger canopy, two wheels in profile.
    return `<g fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">
      <path d="M11 7V4H19L21 7Z" fill="currentColor"/>
      <path d="M13 7V15H20V7M13 12H20"/>
      <circle cx="5" cy="18" r="3.2"/>
      <circle cx="18.5" cy="18" r="3.2"/>
      <path d="M5 18L8 10L12 18H5M8 10L7 7H9M12 18H18.5M10 10H13M12 18V21H14"/>
    </g>`;
  }
  return filled("M21,16.5C21,16.88 20.79,17.21 20.47,17.38L12.57,21.82C12.41,21.94 12.21,22 12,22C11.79,22 11.59,21.94 11.43,21.82L3.53,17.38C3.21,17.21 3,16.88 3,16.5V7.5C3,7.12 3.21,6.79 3.53,6.62L11.43,2.18C11.59,2.06 11.79,2 12,2C12.21,2 12.41,2.06 12.57,2.18L20.47,6.62C20.79,6.79 21,7.12 21,7.5V16.5M12,4.15L10.11,5.22L16,8.61L17.96,7.5L12,4.15M6.04,7.5L12,10.85L13.96,9.75L8.08,6.35L6.04,7.5M5,15.91L11,19.29V12.58L5,9.21V15.91M19,15.91V9.21L13,12.58V19.29L19,15.91Z");
}

function operationalPinSvg({
  kind,
  key,
  selected = false,
  stale = false,
  legend = false,
  vehicleCategoryCode = null,
  driverState = "unavailable",
}: {
  kind: OperationalPinKind;
  key: string;
  selected?: boolean;
  stale?: boolean;
  legend?: boolean;
  vehicleCategoryCode?: string | null;
  driverState?: DriverPinState;
}) {
  const colors =
    kind === "driver"
      ? driverState === "historic" || driverState === "unavailable"
        ? ["#cbd5e1", "#64748b", "#475569", "#334155"]
        : stale || driverState === "stale" || driverState === "offline"
        ? ["#fed7aa", "#f97316", "#ea580c", "#9a3412"]
        : driverState === "available"
          ? ["#bae6fd", "#0284c7", "#0369a1", "#075985"]
          : driverState === "busy"
            ? ["#bafcd7", "#22c55e", "#15803d", "#166534"]
            : ["#e2e8f0", "#64748b", "#475569", "#334155"]
      : kind === "customer"
        ? ["#9bf2b7", "#22c55e", "#15803d", "#14532d"]
        : ["#fecaca", "#ef4444", "#b91c1c", "#7f1d1d"];

  const safeKey = key.replace(/[^a-zA-Z0-9_-]/g, "").slice(-30) || "marker";

  const bodyId = `pin-body-${kind}-${safeKey}`;
  const innerId = `pin-inner-${kind}-${safeKey}`;
  const innerShadowId = `pin-inner-shadow-${kind}-${safeKey}`;

  const [top, middle, bottom, edge] = colors;

  const compactDriverPin = kind === "driver";
  const selectedShadow = compactDriverPin
    ? selected ? "drop-shadow(0 0 3px rgba(255,255,255,0.65)) drop-shadow(0 3px 2px rgba(0,0,0,0.4))" : "drop-shadow(0 3px 2px rgba(0,0,0,0.4))"
    : selected ? "drop-shadow(0 0 5px rgba(255,255,255,0.68)) drop-shadow(0 9px 8px rgba(0,0,0,0.45))" : "drop-shadow(0 9px 7px rgba(0,0,0,0.42))";

  const markerOpacity = kind === "driver" && (driverState === "historic" || driverState === "unavailable")
    ? "0.76"
    : kind === "driver" && stale ? "0.90" : "1";

  // El marcador seleccionado gana relevancia; la leyenda mantiene su tamaÃ±o.
  // Crop the driver silhouette around the existing 24x24 glyph. Keep its
  // rendered scale (~0.72), so only the surrounding status pin shrinks.
  const pinWidth = compactDriverPin ? (legend ? 32 : selected ? 26 : 23) : legend ? 48 : selected ? 38 : 32;
  const pinHeight = compactDriverPin ? (legend ? 36 : selected ? 29 : 26) : legend ? 60 : selected ? 48 : 40;
  const pinViewBox = compactDriverPin ? "8 5 32 36" : "0 0 48 60";

  return `
    <svg
      width="${pinWidth}"
      height="${pinHeight}"
      viewBox="${pinViewBox}"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
      style="overflow:visible;filter:${selectedShadow};opacity:${markerOpacity}"
    >
      <defs>
        <linearGradient
          id="${bodyId}"
          x1="9"
          y1="${compactDriverPin ? 6 : 3}"
          x2="38"
          y2="${compactDriverPin ? 40 : 54}"
          gradientUnits="userSpaceOnUse"
        >
          <stop offset="0" stop-color="${top}"/>
          <stop offset="0.18" stop-color="${middle}"/>
          <stop offset="0.63" stop-color="${middle}"/>
          <stop offset="1" stop-color="${bottom}"/>
        </linearGradient>

        <radialGradient id="${innerId}" cx="32%" cy="24%" r="82%">
          <stop offset="0" stop-color="#ffffff"/>
          <stop offset="0.48" stop-color="#f8fafc"/>
          <stop offset="0.78" stop-color="#e2e8f0"/>
          <stop offset="1" stop-color="#b8c3cf"/>
        </radialGradient>

        <filter
          id="${innerShadowId}"
          x="-30%"
          y="-30%"
          width="160%"
          height="160%"
        >
          <feDropShadow
            dx="0"
            dy="1.2"
            stdDeviation="1.2"
            flood-color="#020617"
            flood-opacity="0.48"
          />
        </filter>
      </defs>

      <ellipse
        cx="24"
        cy="${compactDriverPin ? 39.8 : 57.1}"
        rx="${compactDriverPin ? 5.5 : 10.2}"
        ry="${compactDriverPin ? 1.2 : 2.5}"
        fill="#020617"
        opacity="0.32"
      />

      <path
        d="${compactDriverPin ? "M24 6C15.7 6 9 12.7 9 21c0 9.5 8.1 15.7 15 19 6.9-3.3 15-9.5 15-19C39 12.7 32.3 6 24 6Z" : "M24 2.2C12.35 2.2 3 11.45 3 23c0 15.9 21 34.8 21 34.8S45 38.9 45 23C45 11.45 35.65 2.2 24 2.2Z"}"
        fill="url(#${bodyId})"
        stroke="${selected ? "#ffffff" : edge}"
        stroke-width="${selected ? "2.5" : "1.7"}"
        stroke-linejoin="round"
      />

      <path
        d="${compactDriverPin ? "M13 29c3 5 7 8 11 10 4-2 8-5 11-10-3 3-7 5-11 5s-8-2-11-5Z" : "M7 29.1C11.5 42 24 54.5 24 54.5S36.5 42 41 29.1c-4.6 5.8-10.3 8.7-17 8.7S11.6 34.9 7 29.1Z"}"
        fill="#020617"
        opacity="0.15"
      />

      ${!compactDriverPin ? `<path
        d="M8.7 20.1C10.7 10.8 18.5 5.9 28.4 6.9c-7.1 1.2-12.5 5.3-15.4 11.7-1.2 2.5-4.8 3.5-4.3 1.5Z"
        fill="#ffffff"
        opacity="0.38"
      />` : ""}

      <circle
        cx="24"
        cy="22"
        r="13.1"
        fill="#020617"
        opacity="0.31"
      />

      <circle
        cx="24"
        cy="21"
        r="11.5"
        fill="${kind === "driver" ? ((driverState === "historic" || driverState === "unavailable") ? "#64748b" : (driverState === "stale" || driverState === "offline") ? "#ea580c" : driverState === "available" ? "#0284c7" : driverState === "busy" ? "#16a34a" : vehicleModeColor(vehicleCategoryCode)) : `url(#${innerId})`}"
        stroke="#ffffff"
        stroke-width="1.4"
        stroke-opacity="0.96"
        filter="url(#${innerShadowId})"
      />

      ${kind !== "driver" ? `<path
        d="M17.2 17.5c1.7-3.2 4.5-4.8 8.3-4.8"
        fill="none"
        stroke="#ffffff"
        stroke-width="1.25"
        stroke-linecap="round"
        opacity="0.72"
      />` : ""}

      <g>
        ${operationalPinIconSvg(kind, vehicleCategoryCode)}
      </g>
    </svg>
  `;
}

function OperationalPinLegend({
  kind,
  stale = false,
  vehicleCategoryCode = null,
  driverState = "unavailable",
}: {
  kind: OperationalPinKind;
  stale?: boolean;
  vehicleCategoryCode?: string | null;
  driverState?: DriverPinState;
}) {
  const markup = operationalPinSvg({
    kind,
    key: `legend-${kind}-${stale ? "stale" : "fresh"}`,
    stale,
    legend: true,
    vehicleCategoryCode,
    driverState,
  });

  return (
    <span
      className="relative inline-flex h-7 w-7 shrink-0 items-center justify-center overflow-visible"
      aria-hidden="true"
    >
      <span
        className="pointer-events-none absolute block"
        style={{
          width: kind === "driver" ? 32 : 48,
          height: kind === "driver" ? 36 : 60,
          left: "50%",
          top: "50%",
          transform: kind === "driver" ? "translate(-50%, -50%) scale(0.62)" : "translate(-50%, -50%) scale(0.38)",
        }}
        dangerouslySetInnerHTML={{ __html: markup }}
      />
    </span>
  );
}

// Modality colors are separate from driver availability / GPS state.
function vehicleModeColor(code: string | null): string {
  switch (code) {
    case "motorcycle": return "#7c3aed";
    case "tricycle": return "#c2410c";
    case "bicitaxi": return "#4d7c0f";
    case "light_car": return "#0369a1";
    case "van": return "#4338ca";
    case "truck": return "#475569";
    default: return "#475569";
  }
}

function VehicleModeIcon({
  code,
  className = "h-6 w-6",
}: {
  code: string | null;
  className?: string;
}) {
  return (
    <span
      className={`inline-flex shrink-0 items-center justify-center rounded-md text-white ${className}`}
      style={{ backgroundColor: `${vehicleModeColor(code)}38`, boxShadow: `inset 0 0 0 1px ${vehicleModeColor(code)}66` }}
      title={vehicleCategoryLabel(code)}
      role="img"
      aria-label={vehicleCategoryLabel(code)}
    >
      <svg viewBox="0 0 24 24" className="h-3/4 w-3/4" aria-hidden="true"
        dangerouslySetInnerHTML={{ __html: vehicleModeGlyph(code) }} />
    </span>
  );
}

function VehicleModeBadge({ code }: { code: string | null }) {
  return (
    <span
      className="inline-flex items-center gap-1.5 rounded-lg border border-white/10 bg-white/5 px-1.5 py-1 text-[10px] font-semibold text-slate-200"
      title={`Modalidad: ${vehicleCategoryLabel(code)}`}
    >
      <VehicleModeIcon code={code} className="h-5 w-5" />
      {vehicleCategoryLabel(code)}
    </span>
  );
}
const driverInitials = (name: string | null) => {
  const parts = String(name ?? "Conductor")
    .trim()
    .split(/\s+/)
    .filter(Boolean);
  if (!parts.length) return "C";
  return parts
    .slice(0, 2)
    .map((part) => part[0]?.toUpperCase() ?? "")
    .join("");
};

function DriverAvatar({
  name,
  url,
  fallbackUrl,
}: {
  name: string | null;
  url: string | null;
  fallbackUrl: string | null;
}) {
  const [failedUrls, setFailedUrls] = useState<Set<string>>(() => new Set());
  // Prefer an uploaded portrait, then Google, then initials.
  // Updated signed URLs are retried even if an earlier one expired.
  const imageUrl = url && !failedUrls.has(url)
    ? url
    : fallbackUrl && !failedUrls.has(fallbackUrl)
      ? fallbackUrl
      : null;

  return (
    <div className="relative h-7 w-7 shrink-0 overflow-hidden rounded-full border border-border/70 bg-background shadow-sm">
      <div className="flex h-full w-full items-center justify-center text-xs font-bold text-foreground">
        {driverInitials(name)}
      </div>
      {imageUrl ? (
        <img
          key={imageUrl}
          src={imageUrl}
          alt=""
          className="absolute inset-0 h-full w-full object-cover"
          referrerPolicy="no-referrer"
          onError={() => setFailedUrls((previous) => new Set(previous).add(imageUrl))}
        />
      ) : null}
    </div>
  );
}

const formatTime = (value: string | null) => {
  if (!value) return "Sin señal";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "Sin señal";
  return new Intl.DateTimeFormat("es", {
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  }).format(date);
};

const formatDistance = (value: number | null) =>
  value == null
    ? "Distancia s/d"
    : `${value.toLocaleString("es", { maximumFractionDigits: 1 })} km`;

const formatDuration = (value: number | null) => {
  if (value == null || !Number.isFinite(value)) return "Tiempo s/d";
  const totalMinutes = Math.max(1, Math.round(value / 60));
  const hours = Math.floor(totalMinutes / 60);
  const minutes = totalMinutes % 60;

  if (!hours) return `${totalMinutes} min`;
  if (!minutes) return `${hours} h`;
  return `${hours} h ${minutes} min`;
};

const workingDurationLabel = (workingSince: string | null | undefined, serverTime: string) => {
  if (!workingSince) return null;
  const start = Date.parse(workingSince);
  const server = Date.parse(serverTime);
  if (!Number.isFinite(start) || !Number.isFinite(server) || start > server) return null;
  const minutes = Math.floor((server - start) / 60000);
  if (minutes < 1) return "<1 min";
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  return hours ? `${hours} h${rest ? ` ${rest} min` : ""}` : `${minutes} min`;
};

const workingStartLabel = (workingSince: string | null | undefined) => {
  if (!workingSince) return null;
  const start = new Date(workingSince);
  if (!Number.isFinite(start.getTime())) return null;
  return new Intl.DateTimeFormat("es-CU", {
    timeZone: effectiveHavanaTimeZone(start),
    dateStyle: "short",
    timeStyle: "short",
  }).format(start);
};

const workingStartTimeLabel = (workingSince: string | null | undefined) => {
  if (!workingSince) return null;
  const start = new Date(workingSince);
  if (!Number.isFinite(start.getTime())) return null;
  return new Intl.DateTimeFormat("es-CU", {
    timeZone: effectiveHavanaTimeZone(start),
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).format(start);
};

const MAP_LAST_POSITION_MAX_AGE_MS = 24 * 60 * 60 * 1000;

// No map marker can imply a current driver position from a days-old GPS fix.
// Preserve the historical location in the backend and the driver's details.
const mapPositionAgeMs = (capturedAt: string | null, nowMs = Date.now()) => {
  if (!capturedAt) return null;
  const captured = Date.parse(capturedAt);
  return Number.isFinite(captured) ? nowMs - captured : null;
};

const signalAgeLabel = (capturedAt: string | null, serverTime: string) => {
  if (!capturedAt) return "Sin ubicación registrada";
  const captured = new Date(capturedAt).getTime();
  const server = new Date(serverTime).getTime();
  if (!Number.isFinite(captured)) return "Fecha GPS no válida";
  const now = Number.isFinite(server) ? Math.max(Date.now(), server) : Date.now();
  const seconds = Math.max(0, Math.round((now - captured) / 1000));
  if (seconds >= 24 * 60 * 60) {
    const days = Math.floor(seconds / (24 * 60 * 60));
    return `GPS histórico · hace ${days} ${days === 1 ? "día" : "días"} · No representa la ubicación actual`;
  }
  if (seconds < 60) return `Señal hace ${seconds} s`;
  const minutes = Math.round(seconds / 60);
  if (minutes < 60) return `Señal hace ${minutes} min`;
  return `GPS sin actualizar · hace ${Math.floor(minutes / 60)} h`;
};

const validCoordinate = (value: number | null, min: number, max: number) =>
  value != null && Number.isFinite(value) && value >= min && value <= max ? value : null;

function driverCoordinate(driver: MarketplaceOperationalDriver): Coordinate | null {
  // Always use the latest accepted fix, including when the driver is resting.
  // Old coordinates remain consultable but are never presented as live GPS.
  const lon = validCoordinate(
    driver.locationFresh ? driver.longitude : driver.lastLongitude,
    -180,
    180,
  );
  const lat = validCoordinate(
    driver.locationFresh ? driver.latitude : driver.lastLatitude,
    -90,
    90,
  );
  return lon == null || lat == null ? null : [lon, lat];
}

function focusedJobDriver(job: MarketplaceOperationalJob, drivers: MarketplaceOperationalDriver[]): MarketplaceOperationalDriver | null {
  if (!job.driverUserId || !job.vehicleId) return null;
  return drivers.find((driver) => {
    const age = mapPositionAgeMs(driver.capturedAt);
    const limit = Math.min(300, driver.freshnessSeconds);
    return driver.driverUserId === job.driverUserId && driver.vehicleId === job.vehicleId &&
      driver.locationFresh && age != null && age >= 0 && Number.isFinite(limit) && limit > 0 && age <= limit * 1000 &&
      validCoordinate(driver.latitude, -90, 90) != null && validCoordinate(driver.longitude, -180, 180) != null &&
      driver.lastLocationSource !== "coverage" && driver.lastLocationSource !== "retained_gps";
  }) ?? null;
}

function hasHistoricalDriverCoordinate(driver: MarketplaceOperationalDriver): boolean {
  const age = mapPositionAgeMs(driver.capturedAt);
  return age != null && age > MAP_LAST_POSITION_MAX_AGE_MS && driverCoordinate(driver) != null;
}

function decodePolyline(encoded: string): Coordinate[] {
  const coordinates: Coordinate[] = [];
  let index = 0;
  let lat = 0;
  let lon = 0;

  while (index < encoded.length) {
    let result = 0;
    let shift = 0;
    let byte = 0;
    do {
      byte = encoded.charCodeAt(index++) - 63;
      result |= (byte & 0x1f) << shift;
      shift += 5;
    } while (byte >= 0x20 && index <= encoded.length);
    lat += result & 1 ? ~(result >> 1) : result >> 1;

    result = 0;
    shift = 0;
    do {
      byte = encoded.charCodeAt(index++) - 63;
      result |= (byte & 0x1f) << shift;
      shift += 5;
    } while (byte >= 0x20 && index <= encoded.length);
    lon += result & 1 ? ~(result >> 1) : result >> 1;

    coordinates.push([lon / 1e5, lat / 1e5]);
  }

  return coordinates;
}

function jobCoordinate(job: MarketplaceOperationalJob, kind: "origin" | "destination") {
  const lat = validCoordinate(kind === "origin" ? job.originLat : job.destinationLat, -90, 90);
  const lon = validCoordinate(kind === "origin" ? job.originLon : job.destinationLon, -180, 180);
  return lon == null || lat == null ? null : ([lon, lat] satisfies Coordinate);
}

function coordinatesAlmostEqual(first: Coordinate, second: Coordinate, tolerance = 0.000005) {
  return Math.abs(first[0] - second[0]) <= tolerance && Math.abs(first[1] - second[1]) <= tolerance;
}

// A geographic frame can be usable while nonessential tiles, glyphs or
// application sources are still loading. Never require global map idle.
function isGeographicSource(source: unknown) {
  return typeof source === "string" && source.length > 0 && source !== MAP_SOURCE_POINTS && source !== MAP_SOURCE_ROUTES && source !== "havana-oadbl-roads";
}
function hasGeographicFrame(map: mapboxgl.Map) {
  try { return map.queryRenderedFeatures().some(feature => isGeographicSource(feature.source ?? (feature.layer as { source?: string } | undefined)?.source)); }
  catch { return false; }
}
type SourceProgress = { sourceId?: string; sourceDataType?: string; coord?: unknown };
function hasGeographicTile(event: SourceProgress) {
  return event.sourceDataType === "content" && Boolean(event.coord) && isGeographicSource(event.sourceId);
}

function addOperationalLayers(map: mapboxgl.Map) {
  if (!map.getSource(MAP_SOURCE_ROUTES)) {
    map.addSource(MAP_SOURCE_ROUTES, {
      type: "geojson",
      data: { type: "FeatureCollection", features: [] },
    });
  }

  if (!map.getSource(MAP_SOURCE_POINTS)) {
    map.addSource(MAP_SOURCE_POINTS, {
      type: "geojson",
      data: { type: "FeatureCollection", features: [] },
    });
  }

  if (!map.getLayer(MAP_LAYERS.routesPickup)) {
    map.addLayer({
      id: MAP_LAYERS.routesPickup,
      type: "line",
      source: MAP_SOURCE_ROUTES,
      filter: ["all", ["!=", ["get", "selected"], true], ["==", ["get", "segment"], "pickup"]],
      layout: {
        "line-cap": "round",
        "line-join": "round",
      },
      paint: {
        ...marketplaceRoutePaint("pickup", false),
        "line-dasharray": [2.2, 1.7],
      },
    });
  }

  if (!map.getLayer(MAP_LAYERS.routesPickupSelected)) {
    map.addLayer({
      id: MAP_LAYERS.routesPickupSelected,
      type: "line",
      source: MAP_SOURCE_ROUTES,
      filter: ["all", ["==", ["get", "selected"], true], ["==", ["get", "segment"], "pickup"]],
      layout: {
        "line-cap": "round",
        "line-join": "round",
      },
      paint: {
        ...marketplaceRoutePaint("pickup", true),
        "line-dasharray": [2.2, 1.6],
      },
    });
  }

  if (!map.getLayer(MAP_LAYERS.routes)) {
    map.addLayer({
      id: MAP_LAYERS.routes,
      type: "line",
      source: MAP_SOURCE_ROUTES,
      filter: ["all", ["!=", ["get", "selected"], true], ["==", ["get", "segment"], "trip"]],
      layout: {
        "line-cap": "round",
        "line-join": "round",
      },
      paint: marketplaceRoutePaint("trip", false),
    });
  }

  if (!map.getLayer(MAP_LAYERS.routesSelected)) {
    map.addLayer({
      id: MAP_LAYERS.routesSelected,
      type: "line",
      source: MAP_SOURCE_ROUTES,
      filter: ["all", ["==", ["get", "selected"], true], ["==", ["get", "segment"], "trip"]],
      layout: {
        "line-cap": "round",
        "line-join": "round",
      },
      paint: marketplaceRoutePaint("trip", true),
    });
  }

  const pointLayer = (
    id: string,
    kind: string,
    color: string,
    radius: number,
    extraPaint: NonNullable<CircleLayerSpecification["paint"]> = {},
  ) => {
    if (map.getLayer(id)) return;
    map.addLayer({
      id,
      type: "circle",
      source: MAP_SOURCE_POINTS,
      filter: ["==", ["get", "kind"], kind],
      paint: {
        "circle-color": color,
        "circle-radius": radius,
        "circle-stroke-color": "#0f172a",
        "circle-stroke-width": 2,
        ...extraPaint,
      },
    });
  };

  pointLayer(MAP_LAYERS.driversStale, "driver_stale", "#f59e0b", 6, {
    "circle-opacity": 0.65,
    "circle-stroke-color": "#fde68a",
  });

  pointLayer(MAP_LAYERS.driversFresh, "driver_fresh", "#0284c7", 7, {
    "circle-stroke-color": "#bae6fd",
    "circle-stroke-width": 3,
  });

  pointLayer(MAP_LAYERS.incidents, "incident", "#ef4444", 12, {
    "circle-opacity": 0.35,
    "circle-stroke-color": "#fecaca",
    "circle-stroke-width": 3,
  });
}

function setLayerVisibility(map: mapboxgl.Map, id: string, visible: boolean) {
  if (map.getLayer(id)) {
    map.setLayoutProperty(id, "visibility", visible ? "visible" : "none");
  }
}

export default function MarketplaceOperationalMap({
  projectId,
  isVisible,
  canViewCustomers = false,
  canManageMarketplace = false,
  onOpenDriver,
  onOpenCustomer,
  onOpenJob,
}: {
  projectId: string;
  isVisible: boolean;
  canViewCustomers?: boolean;
  canManageMarketplace?: boolean;
  onOpenDriver?: (driverUserId: string) => void;
  onOpenCustomer?: (customerId: string) => void;
  onOpenJob?: (jobId: string) => void;
}) {
  const [layers, setLayers] = useState<LayerState>(defaultLayers);
  // V3: conservar Operaciones como vista inicial; Cobertura es opcional.
  const [mapViewMode, setMapViewMode] = useState<MapViewMode>("operations");
  // Operaciones alterna jornadas abiertas y toda la flota; Cobertura conserva sus propios filtros.
  const [showAllFleetInOperations, setShowAllFleetInOperations] = useState(false);
  // El móvil prioriza el mapa; las capas siguen accesibles con un toque.
  const [mobileFiltersOpen, setMobileFiltersOpen] = useState(false);
  const [coverageFilter, setCoverageFilter] = useState<CoverageFilter>("all");
  const [expanded, setExpanded] = useState(false);
  const [desktopToolbarTarget, setDesktopToolbarTarget] = useState<HTMLElement | null>(null);
  // Agenda de cristal: sin pestaña activa se muestra la leyenda.
  const [agendaTab, setAgendaTab] = useState<OperationalAgendaTab | null>(null);
  const [agendaCollapsed, setAgendaCollapsed] = useState(true);
  const panelOpen = !agendaCollapsed;
  const [selectedJobId, setSelectedJobId] = useState<string | null>(null);
  const [focusedJobId, setFocusedJobId] = useState<string | null>(null);
  const [customerDetailsJobId, setCustomerDetailsJobId] = useState<string | null>(null);
  const [mapLoaded, setMapLoaded] = useState(false);
  const [mapVisualReady, setMapVisualReady] = useState(false);
  const [mapInitNonce, setMapInitNonce] = useState(0);
  const [mapLoadError, setMapLoadError] = useState(false);
  const [localMode, setLocalMode] = useState(false);
  const [remoteRestored, setRemoteRestored] = useState(false);
  const [retryingRemote, setRetryingRemote] = useState(false);
  const [networkOnline, setNetworkOnline] = useState(() => typeof navigator === "undefined" || navigator.onLine);
  const [styleEpoch, setStyleEpoch] = useState(0);
  const remoteRetryCleanup = useRef<(() => void) | null>(null);
  const automaticRetryUsed = useRef(false);
  const [mapViewportHeight, setMapViewportHeight] = useState<number | null>(null);
  const [driverListMode, setDriverListMode] = useState<"working" | "resting">("working");
  const [expandedDriverId, setExpandedDriverId] = useState<string | null>(null);
  const mapNodeRef = useRef<HTMLDivElement | null>(null);
  const localRoadCanvasRef = useRef<HTMLCanvasElement | null>(null);
  const localRoadRedraw = useRef<(() => void) | null>(null);
  const localRouteFeatures = useRef<{geometry:{coordinates:Coordinate[]};properties:{segment:"pickup"|"trip";selected:boolean}}[]>([]);
  const mapViewportRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<mapboxgl.Map | null>(null);
  const driverMarkersRef = useRef<Map<string, mapboxgl.Marker>>(new Map());
  const jobMarkersRef = useRef<Map<string, mapboxgl.Marker>>(new Map());
  const jobHoverPopupRef = useRef<mapboxgl.Popup | null>(null);
  const coverageClusterMarkersRef = useRef<mapboxgl.Marker[]>([]);
  const lastFocusedJobIdRef = useRef<string | null>(null);
  const fittedRouteJobIdRef = useRef<string | null>(null);
  const fleetCameraRef = useRef<{center: mapboxgl.LngLat; zoom: number; bearing: number; pitch: number} | null>(null);
  const featureSignatureRef = useRef({ points: "", routes: "" });

  // Move the desktop toolbar only when the map is active and the header has room.
  // Narrow windows and fullscreen keep their own in-map toolbar.
  useEffect(() => {
    if (!isVisible || expanded) {
      setDesktopToolbarTarget(null);
      return;
    }
    const slot = document.getElementById("vrixora-admin-map-toolbar-slot");
    if (!slot) return;
    const measure = () => setDesktopToolbarTarget(slot.clientWidth >= 560 ? slot : null);
    const observer = new ResizeObserver(measure);
    observer.observe(slot);
    measure();
    return () => observer.disconnect();
  }, [isVisible, expanded]);

  const operational = useQuery({
    queryKey: ["marketplace-operational-map-live", projectId],
    queryFn: () => getMarketplaceOperationalMap(projectId),
    // La pestaña Mapa conserva su estado al ocultarse, pero deja de consultar datos.
    // Al regresar, enabled=true reanuda la sincronizacion sin reiniciar Mapbox.
    enabled: isVisible,
    staleTime: 5_000,
    refetchInterval: (query) => query.state.status === "error" ? 120_000 : ((query.state.data?.summary.activeJobs ?? 0) > 0 ? 5_000 : 30_000),
    retry: 1,
    refetchIntervalInBackground: false,
  });

  const queryClient = useQueryClient();
  const republishJob = useMutation({
    mutationFn: async ({ jobId, key }: { jobId: string; key: string }) => {
      const { data, error } = await getSupabaseClient().rpc("admin_republish_marketplace_job", {
        target_project_id: projectId,
        target_job_id: jobId,
        target_idempotency_key: key,
      });
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      toast.success("Carrera republicada. Buscando conductor nuevamente.");
      await Promise.all([
        operational.refetch(),
        queryClient.invalidateQueries({ queryKey: ["marketplace-jobs", projectId] }),
        queryClient.invalidateQueries({ queryKey: ["marketplace-overview", projectId] }),
        queryClient.invalidateQueries({ queryKey: ["marketplace-job-detail", projectId] }),
        queryClient.invalidateQueries({ queryKey: ["marketplace-job-notification-recipients", projectId] }),
      ]);
    },
    onError: (error: unknown) => {
      const message = String((error as { message?: string })?.message ?? error);
      toast.error(message.includes("JOB_REPUBLISH_COOLDOWN")
        ? "Esta carrera se publicó hace menos de un minuto."
        : message.includes("JOB_NOT_REPUBLISHABLE")
          ? "La carrera ya no puede republicarse. Comprueba su estado."
          : message.includes("JOB_SCHEDULE_PAST")
            ? "La hora programada ya pasó. Crea una nueva solicitud."
            : "No se pudo republicar la carrera. Actualiza e inténtalo de nuevo.");
      void operational.refetch();
    },
  });

  const operationalReady = Boolean(operational.data);

  const mapConfig = useQuery({
    queryKey: ["marketplace-operational-map-config", projectId],
    queryFn: () => getMarketplaceOperationalMapConfig(projectId),
    staleTime: 15 * 60_000,
    retry: 1,
  });

  const localStyle = useQuery({
    queryKey: ["operational-local-havana-style"],
    queryFn: loadOperationalLocalMapStyle,
    enabled: isVisible && localMode && operationalReady,
    staleTime: Infinity,
    retry: 1,
  });
  // A config revalidation updates its timestamp even if the style/token are
  // unchanged. Do not destroy a working map solely for that timestamp.
  const remoteConfig = useMemo(() => !localMode && mapConfig.data ? { accessToken: mapConfig.data.accessToken, mapStyle: mapConfig.data.mapStyle } : null,
    [localMode, mapConfig.data?.accessToken, mapConfig.data?.mapStyle]);
  const selectedLocalStyle = localMode ? localStyle.data : undefined;
  const showLocal = localMode && !remoteRestored;
  useEffect(() => { const sync = () => setNetworkOnline(navigator.onLine); window.addEventListener("online",sync);window.addEventListener("offline",sync);return()=>{window.removeEventListener("online",sync);window.removeEventListener("offline",sync);}; }, []);
  const mapUnavailable = !mapVisualReady && localMode && (mapLoadError || localStyle.isError);
  useEffect(() => {
    if (mapConfig.isError && !mapConfig.isFetching && operationalReady && !localMode) setLocalMode(true);
  }, [mapConfig.isError, mapConfig.isFetching, operationalReady, localMode]);
  const retryInteractiveMap = useCallback(() => {
    setMapLoadError(false);
    setLocalMode(false);
    setRemoteRestored(false);
    if (mapConfig.isError || !mapConfig.data) void mapConfig.refetch();
    setMapInitNonce((value) => value + 1);
  }, [mapConfig.isError, mapConfig.data, mapConfig.refetch]);

  // Retry only when the fallback itself failed. A functioning local map must
  // not disappear because the device briefly reconnects to a flaky provider.
  useEffect(() => {
    if (!isVisible || !mapUnavailable) return;
    window.addEventListener("online", retryInteractiveMap);
    return () => window.removeEventListener("online", retryInteractiveMap);
  }, [isVisible, mapUnavailable, retryInteractiveMap]);

  // Restore the approved style on the SAME map: no new map session, no blank
  // canvas, no changes to camera or DOM markers while the network catches up.
  const tryApprovedStyle = useCallback(async () => {
    const map = mapRef.current, local = selectedLocalStyle;
    if (!showLocal || !mapLoaded || !local || !map || remoteRetryCleanup.current || !navigator.onLine) return;
    const canvas = map.getCanvas();
    let ended = false, watchdog = 0, styleReady = false, geographicTile = false;
    const detach = () => {
      if (ended) return;
      ended = true; window.clearTimeout(watchdog);
      map.off("idle", checkReady); map.off("render", checkReady);
      map.off("style.load", retryStyleReady); map.off("sourcedata", retrySourceProgress);
      remoteRetryCleanup.current = null;
    };
    const finish = (success: boolean) => {
      if (ended) return;
      detach();
      if (mapRef.current !== map) return;
      if (success) {
        canvas.style.opacity = "1"; setRemoteRestored(true); setStyleEpoch(e => e + 1);
      } else {
        // Keep the local Canvas and live DOM markers visible even if the
        // renderer needs time to restore the local style.
        try { map.setStyle(local, { diff: false }); } catch { /* canvas still available */ }
        canvas.style.opacity = "0";
      }
      setRetryingRemote(false);
    };
    const retryStyleReady = () => { styleReady = true; };
    const retrySourceProgress = (event: SourceProgress) => { if (hasGeographicTile(event)) geographicTile = true; };
    const checkReady = () => {
      if (ended || mapRef.current !== map || !styleReady) return;
      // A real rendered geographic feature or a rendered frame with a loaded
      // geographic tile suffices. Other pending tiles must not hide a usable map.
      if (geographicTile || hasGeographicFrame(map)) finish(true);
    };
    remoteRetryCleanup.current = detach;
    setRetryingRemote(true);
    automaticRetryUsed.current = true;
    watchdog = window.setTimeout(() => finish(false), 30_000);
    let config = mapConfig.data;
    if (!config) {
      const result = await mapConfig.refetch();
      config = result.data;
    }
    if (ended || mapRef.current !== map) return;
    if (!config) { detach(); setRetryingRemote(false); return; }
    canvas.style.opacity = "0";
    mapboxgl.accessToken = config.accessToken;
    const url = config.mapStyle.startsWith("mapbox://styles/") ? config.mapStyle : `mapbox://styles/${config.mapStyle}`;
    try {
      map.on("style.load", retryStyleReady); map.on("sourcedata", retrySourceProgress);
      map.on("idle", checkReady); map.on("render", checkReady);
      map.setStyle(url, { diff: false });

    } catch { finish(false); }
  }, [showLocal, mapLoaded, selectedLocalStyle, mapConfig.data, mapConfig.refetch]);

  useEffect(() => {
    if (!isVisible || !showLocal || !mapLoaded || automaticRetryUsed.current) return;
    const run = () => { if (navigator.onLine && !automaticRetryUsed.current) void tryApprovedStyle(); };
    const timer = window.setTimeout(run, 15_000);
    window.addEventListener("online", run);
    return () => { window.clearTimeout(timer); window.removeEventListener("online", run); };
  }, [isVisible, showLocal, mapLoaded, tryApprovedStyle]);

  const driverAvatars = useQuery({
    queryKey: ["marketplace-operational-driver-avatars", projectId],
    queryFn: () => getMarketplaceOperationalDriverAvatars(projectId),
    enabled: isVisible,
    // Storage URLs last 15 minutes. Reuse them until shortly before expiry
    // instead of re-signing the complete authorised roster every 7 minutes.
    staleTime: 13 * 60_000,
    refetchInterval: 14 * 60_000,
    refetchIntervalInBackground: false,
    retry: 1,
  });

  // Reuse the same verified-identity contract as Driver 360 and the directory.
  // The hook batches IDs, refreshes only while visible and never guesses status.
  const operationalDriverIds = useMemo(
    () => (operational.data?.drivers ?? []).map((driver) => driver.driverUserId),
    [operational.data?.drivers],
  );
  const driverVerifications = useDriverVerifications(projectId, operationalDriverIds, isVisible);

  const filteredDrivers = useMemo(() => {
    const filtered = (operational.data?.drivers ?? []).filter((driver) =>
      driverListMode === "working"
        ? driver.acceptingJobs || Boolean(driver.activeJobId)
        : !driver.acceptingJobs && !driver.activeJobId,
    );
    const lastSignalTime = (driver: MarketplaceOperationalDriver) => {
      const timestamp = driver.capturedAt ? Date.parse(driver.capturedAt) : NaN;
      return Number.isFinite(timestamp) ? timestamp : -1;
    };

    return filtered.sort((a, b) => {
      if (driverListMode === "working") {
        // Primero disponibles con ubicacion actual; no presentar senales antiguas como vigentes.
        const priority = (driver: MarketplaceOperationalDriver) =>
          driverPinState(driver) === "available" ? 0 : driver.locationFresh ? 1 : 2;
        const difference = priority(a) - priority(b);
        if (difference !== 0) return difference;
      }

      // Dentro de cada grupo, mas reciente primero. Sin senal, al final.
      const recency = lastSignalTime(b) - lastSignalTime(a);
      if (recency !== 0) return recency;
      return (
        (a.driverDisplayName ?? "").localeCompare(b.driverDisplayName ?? "", "es") ||
        a.driverUserId.localeCompare(b.driverUserId)
      );
    });
  }, [driverListMode, operational.data?.drivers]);

  const staleWorkingDriversWithLocation = useMemo(
    () =>
      (operational.data?.drivers ?? []).filter(
        (driver) =>
          (driver.acceptingJobs || Boolean(driver.activeJobId)) &&
          !driver.locationFresh &&
          driverCoordinate(driver) != null,
      ).length,
    [operational.data?.drivers],
  );

  const coverageDrivers = useMemo(() => {
    const all = operational.data?.drivers ?? [];
    return all.filter((driver) => {
      if (coverageFilter === "available") return driverPinState(driver) === "available";
      if (coverageFilter === "busy") return Boolean(driver.activeJobId);
      if (coverageFilter === "stale") return !driver.locationFresh;
      if (coverageFilter === "resting") return !driver.acceptingJobs && !driver.activeJobId;
      return true;
    });
  }, [operational.data?.drivers, coverageFilter]);
  const coverageDriverIds = useMemo(
    () => new Set(coverageDrivers.map((driver) => driver.driverUserId)),
    [coverageDrivers],
  );

  // Cambios GPS no deben crear nuevas consultas/caches de geometria de Mapbox cada 5 s.
  const routeKey = useMemo(() => {
    const jobs = operational.data?.jobs ?? [];
    return jobs
      .map((job) =>
        [
          job.jobId,
          job.status,
          job.driverUserId ?? "x",
          job.vehicleId ?? "x",
          job.originLat ?? "x",
          job.originLon ?? "x",
          job.destinationLat ?? "x",
          job.destinationLon ?? "x",
        ].join(":"),
      )
      .sort()
      .join("|");
  }, [operational.data?.jobs]);

  const routes = useQuery({
    queryKey: ["marketplace-operational-routes-live", projectId, routeKey],
    queryFn: () => getMarketplaceOperationalRoutes(projectId),
    // Primero mostrar el mapa. Rutas en segundo plano, sin competir con los tiles.
    enabled: isVisible && Boolean(routeKey) && mapLoaded && mapViewMode === "operations" && layers.routes,
    staleTime: 25_000,
    refetchInterval: 30_000,
    refetchIntervalInBackground: false,
    retry: 1,
  });

  const staticFallback = useQuery({
    queryKey: ["marketplace-operational-map-static-fallback", projectId, routeKey, layers.routes],
    queryFn: () => getMarketplaceOperationalStaticMap(projectId, { showRoutes: layers.routes }),
    enabled: isVisible && !focusedJobId && Boolean(operational.data && mapUnavailable),
    staleTime: 20_000,
    retry: 1,
    refetchOnWindowFocus: false,
    refetchOnReconnect: false,
  });

  // Canvas underlay uses the same local road geometry and exact SDK projection.
  // On devices where WebGL initializes but its basemap frame is not composited,
  // the geographic reference remains visible behind the live DOM markers.
  useEffect(() => {
    const canvas = localRoadCanvasRef.current, map = mapRef.current;
    if (!showLocal || !mapLoaded || !selectedLocalStyle || !canvas || !map || typeof map.getBounds !== "function") return;
    const source = selectedLocalStyle.sources["havana-oadbl-roads"] as { data?: { features?: { geometry: { coordinates: number[][][] } }[] } };
    const groups = source.data?.features ?? [];
    const ctx = canvas.getContext("2d");
    if (!ctx) return;
    let frame = 0;
    const draw = () => {
      window.cancelAnimationFrame(frame);
      frame = window.requestAnimationFrame(() => {
        const width = canvas.clientWidth, height = canvas.clientHeight;
        if (!width || !height) return;
        const ratio = Math.min(window.devicePixelRatio || 1, 1.5);
        const w = Math.round(width * ratio), h = Math.round(height * ratio);
        if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
        ctx.setTransform(ratio,0,0,ratio,0,0);
        ctx.fillStyle = "#192731"; ctx.fillRect(0,0,width,height);
        const bounds = map.getBounds(); if (!bounds) return;
        const west = bounds.getWest(), east = bounds.getEast(), south = bounds.getSouth(), north = bounds.getNorth();
        ctx.beginPath();
        for (const group of groups) for (const line of group.geometry.coordinates) {
          const [a,b] = line;
          if ((a[0]<west&&b[0]<west)||(a[0]>east&&b[0]>east)||(a[1]<south&&b[1]<south)||(a[1]>north&&b[1]>north)) continue;
          const p = map.project([a[0],a[1]]), q = map.project([b[0],b[1]]);
          ctx.moveTo(p.x,p.y);ctx.lineTo(q.x,q.y);
        }
        ctx.strokeStyle = "#647784";ctx.lineWidth = Math.min(2.5, Math.max(.45, (map.getZoom()-8)*.24));ctx.stroke();
        // Same server route geometry, filters, segment colors and selection as WebGL.
        for (const route of localRouteFeatures.current) {
          ctx.beginPath();route.geometry.coordinates.forEach((point,index)=>{const p=map.project(point);if(index)ctx.lineTo(p.x,p.y);else ctx.moveTo(p.x,p.y);});
          ctx.strokeStyle=marketplaceRouteStyle[route.properties.segment];ctx.lineWidth=route.properties.selected?marketplaceRouteStyle.activeWidth:marketplaceRouteStyle.inactiveWidth;ctx.stroke();
        }
      });
    };
    localRoadRedraw.current=draw;map.on("move", draw);map.on("resize", draw);draw();
    return () => {localRoadRedraw.current=null;window.cancelAnimationFrame(frame); map.off("move",draw);map.off("resize",draw);};
  }, [showLocal, mapLoaded, selectedLocalStyle]);

  const selectedJob = useMemo(
    () => operational.data?.jobs.find((job) => job.jobId === selectedJobId) ?? null,
    [operational.data?.jobs, selectedJobId],
  );

  const focusedJob = useMemo(
    () => operational.data?.jobs.find((job) => job.jobId === focusedJobId) ?? null,
    [operational.data?.jobs, focusedJobId],
  );
  const focusedDriver = useMemo(() => focusedJob
    ? focusedJobDriver(focusedJob, operational.data?.drivers ?? [])
    : null, [operational.data?.drivers, focusedJob]);
  const mapJobs = useMemo(() => focusedJobId
    ? (focusedJob ? [focusedJob] : [])
    : operational.data?.jobs ?? [], [focusedJobId, focusedJob, operational.data?.jobs]);
  const enterServiceFocus = useCallback((jobId: string) => {
    const map = mapRef.current;
    if (!focusedJobId && map && mapLoaded) {
      fleetCameraRef.current = {center: map.getCenter(), zoom: map.getZoom(), bearing: map.getBearing(), pitch: map.getPitch()};
    }
    if (jobId !== focusedJobId) fittedRouteJobIdRef.current = null;
    setFocusedJobId(jobId);
    setLayers((current) => ({ ...current, drivers: true, pickups: true, destinations: true, routes: true }));
    setMapViewMode("operations");
    jobHoverPopupRef.current?.remove();
  }, [focusedJobId, mapLoaded]);
  const clearServiceFocus = useCallback(() => {
    setFocusedJobId(null);
    setCustomerDetailsJobId(null);
    lastFocusedJobIdRef.current = null;
    fittedRouteJobIdRef.current = null;
    jobHoverPopupRef.current?.remove();
    if (fleetCameraRef.current && mapRef.current) mapRef.current.jumpTo(fleetCameraRef.current);
    fleetCameraRef.current = null;
  }, []);
  useEffect(() => {
    if (focusedJobId && operational.data && !focusedJob) clearServiceFocus();
  }, [focusedJobId, focusedJob, operational.data, clearServiceFocus]);

  const customerDetailsJob = useMemo(
    () => operational.data?.jobs.find((job) => job.jobId === customerDetailsJobId) ?? null,
    [operational.data?.jobs, customerDetailsJobId],
  );

  // Indicadores locales de flota: misma categoría no equivale a elegibilidad del radar.
  const selectedJobFleet = useMemo(() => {
    if (!selectedJob?.vehicleCategoryCode || !operational.data) return null;
    const working = operational.data.drivers.filter((driver) => driver.acceptingJobs);
    const sameCategory = working.filter((driver) =>
      driver.isAvailable && !driver.activeJobId &&
      driver.vehicleCategoryCode === selectedJob.vehicleCategoryCode
    );
    return {
      working: new Set(working.map((driver) => driver.driverUserId)).size,
      sameCategory: new Set(sameCategory.map((driver) => driver.driverUserId)).size,
      fresh: new Set(sameCategory.filter((driver) => driver.locationFresh).map((driver) => driver.driverUserId)).size,
    };
  }, [operational.data, selectedJob]);

  // Los destinatarios se consultan aparte para no ralentizar el mapa.
  const jobRecipients = useQuery({
    queryKey: ["marketplace-job-notification-recipients", projectId, selectedJobId],
    queryFn: () => getMarketplaceJobNotificationRecipients(projectId, selectedJobId!),
    enabled: isVisible && Boolean(panelOpen && agendaTab === "services" && selectedJob && customerDetailsJobId === selectedJobId),
    staleTime: 5_000,
    refetchInterval: (query) => selectedJob?.status !== "published" ? false : query.state.status === "error" ? 60_000 : 5_000,
    refetchIntervalInBackground: false,
    retry: 1,
  });

  const selectedCustomer = useQuery({
    queryKey: ["marketplace-map-customer-360", projectId, customerDetailsJob?.customerId],
    queryFn: () =>
      supabaseServices.marketplace.getCustomer360(projectId, customerDetailsJob!.customerId!),
    enabled: isVisible && canViewCustomers && Boolean(customerDetailsJob?.customerId),
    staleTime: 60_000,
    retry: 1,
  });

  useEffect(() => {
    if (!selectedJobId && operational.data?.jobs.length) {
      setSelectedJobId(operational.data.jobs[0].jobId);
    } else if (
      selectedJobId &&
      operational.data &&
      !operational.data.jobs.some((job) => job.jobId === selectedJobId)
    ) {
      setSelectedJobId(operational.data.jobs[0]?.jobId ?? null);
    }
  }, [operational.data, selectedJobId]);

  useEffect(() => {
    if (!expanded) return;
    const previous = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    document.body.classList.add("marketplace-map-fullscreen");
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") setExpanded(false);
    };
    window.addEventListener("keydown", onKeyDown);
    return () => {
      document.body.style.overflow = previous;
      document.body.classList.remove("marketplace-map-fullscreen");
      window.removeEventListener("keydown", onKeyDown);
    };
  }, [expanded]);

  useLayoutEffect(() => {
    if (expanded) {
      setMapViewportHeight(null);
      return;
    }

    const viewport = mapViewportRef.current;
    if (!viewport) return;

    let frame = 0;
    const visualViewport = window.visualViewport;

    const measure = () => {
      window.cancelAnimationFrame(frame);

      frame = window.requestAnimationFrame(() => {
        const current = mapViewportRef.current;
        if (!current) return;

        const visibleHeight = visualViewport?.height ?? window.innerHeight;
        const visibleTop = visualViewport?.offsetTop ?? 0;
        const mapTop = current.getBoundingClientRect().top - visibleTop;
        const available = Math.floor(visibleHeight - Math.max(mapTop, 0) - 12);
        const nextHeight = Math.max(320, available);

        setMapViewportHeight((previous) => (previous === nextHeight ? previous : nextHeight));
      });
    };

    const toolbar = viewport.previousElementSibling;
    const observer = new ResizeObserver(measure);

    if (toolbar instanceof HTMLElement) {
      observer.observe(toolbar);
    }

    window.addEventListener("resize", measure);
    visualViewport?.addEventListener("resize", measure);

    measure();

    return () => {
      observer.disconnect();
      window.removeEventListener("resize", measure);
      visualViewport?.removeEventListener("resize", measure);
      window.cancelAnimationFrame(frame);
    };
  }, [expanded, panelOpen, operationalReady, desktopToolbarTarget]);

  useEffect(() => {
    const node = mapNodeRef.current;
    const config = remoteConfig;
    const local = selectedLocalStyle;

    if (!node || (!config && !local) || mapRef.current) return;

    let disposed = false;
    let map: mapboxgl.Map | null = null;
    let initFrame = 0;
    let settleFrame = 0;
    let resizeFrame = 0;
    let initTimer = 0;
    let watchdog = 0;
    let ready = false;
    let initializationFailed = false;

    const settleMap = () => {
      if (disposed || !map || mapRef.current !== map) {
        return;
      }

      window.cancelAnimationFrame(resizeFrame);

      resizeFrame = window.requestAnimationFrame(() => {
        if (disposed || !map || mapRef.current !== map) {
          return;
        }

        map.resize();
        map.triggerRepaint();

        window.requestAnimationFrame(() => {
          if (!disposed && map && mapRef.current === map) {
            map.resize();
            map.triggerRepaint();
          }
        });
      });
    };

    let stylePrepared = false;
    let styleNeedsSync = false;
    let someStyleProgress = false;
    let geographicTile = false;
    let firstRenderArmed = false;

    const prepareStyle = () => {
      if (disposed || !map || mapRef.current !== map) {
        return;
      }

      someStyleProgress = true;
      if (!stylePrepared || !map.getSource(MAP_SOURCE_POINTS)) {
        addOperationalLayers(map);
        if (stylePrepared) { styleNeedsSync = true; featureSignatureRef.current = { points: "", routes: "" }; }
        stylePrepared = true;
      }
      // The operational DOM markers need a prepared camera/style, not every tile.
      if (!local) setMapLoaded(true);
      settleMap();
    };

    const markReady = () => {
      if (disposed || !map || mapRef.current !== map) return;
      if (ready) {
        if (styleNeedsSync && map.getSource(MAP_SOURCE_POINTS)) { styleNeedsSync = false; setStyleEpoch(value => value + 1); }
        return;
      }
      if (!stylePrepared) return;
      if (local ? !map.isStyleLoaded() : !(geographicTile || hasGeographicFrame(map))) return;
      ready = true;
      setMapLoadError(false);
      setMapVisualReady(true);
      setMapLoaded(true);
      setStyleEpoch(value => value + 1);
      window.clearTimeout(watchdog);
      settleMap();
    };

    const revealOnFirstRender = () => {
      if (ready || firstRenderArmed || disposed || !map || mapRef.current !== map) {
        return;
      }

      prepareStyle();
      firstRenderArmed = true;
      map.once("render", markReady);
      map.triggerRepaint();
    };

    // Mapbox provider errors may include complete request URLs and access tokens.
    // Do not store, stringify, render or log them. A tile error is not fatal;
    // the readiness watchdog handles genuine startup failures.
    const captureMapError = () => undefined;
    const captureStyleProgress = (event: { dataType?: string }) => { if (event.dataType === "style") someStyleProgress = true; };
    const captureSourceProgress = (event: SourceProgress) => { if (hasGeographicTile(event)) geographicTile = true; };

    const initialize = () => {
      if (disposed || initializationFailed || mapRef.current) {
        return;
      }

      const current = mapNodeRef.current;

      if (!current || current !== node) {
        return;
      }

      const bounds = current.getBoundingClientRect();

      if (bounds.width < 64 || bounds.height < 64) {
        window.clearTimeout(initTimer);
        initTimer = window.setTimeout(initialize, 60);
        return;
      }

      if (config) mapboxgl.accessToken = config.accessToken;
      const mapStyleUrl = local ?? (config!.mapStyle.startsWith("mapbox://styles/")
        ? config!.mapStyle
        : `mapbox://styles/${config!.mapStyle}`);

      try {
        map = new mapboxgl.Map({
          container: current,
          style: mapStyleUrl,
          center: [-82.3666, 23.1136],
          zoom: 11,
          attributionControl: false,
        });
      } catch {
        // A synchronous WebGL/SDK failure must also preserve the agenda and retry.
        initializationFailed = true;
        if (local) setMapLoadError(true);
        else setLocalMode(true);
        return;
      }

      mapRef.current = map;

      setMapLoaded(false);
      setMapVisualReady(false);
      setMapLoadError(false);

      map.addControl(new mapboxgl.NavigationControl({ showCompass: true }), "bottom-left");

      map.addControl(new mapboxgl.AttributionControl({ compact: true }), "bottom-left");

      map.on("style.load", prepareStyle);
      map.on("styledata", captureStyleProgress);
      map.on("sourcedata", captureSourceProgress);
      map.on("render", markReady);
      map.on("load", revealOnFirstRender);
      map.on("idle", markReady);
      map.on("error", captureMapError);

      if (map.isStyleLoaded()) {
        revealOnFirstRender();
      } else {
        settleMap();
      }

      const failStartup = () => {
        if (disposed || !map || mapRef.current !== map || ready) return;
        markReady(); if (ready) return;
        map.resize(); map.triggerRepaint();
        if (!local) setLocalMode(true);
        else setMapLoadError(true);
      };
      watchdog = window.setTimeout(() => {
        if (disposed || !map || mapRef.current !== map || ready) return;
        // A slow device with actual style progress deserves a bounded extra
        // interval rather than abandoning the approved style at eight seconds.
        if (!local && someStyleProgress) watchdog = window.setTimeout(failStartup, 8_000);
        else failStartup();
      }, local ? 15_000 : 12_000);
    };

    const observer = new ResizeObserver(() => {
      if (!mapRef.current) {
        initialize();
        return;
      }

      if (mapRef.current === map) {
        settleMap();
      }
    });

    observer.observe(node);

    initFrame = window.requestAnimationFrame(() => {
      settleFrame = window.requestAnimationFrame(initialize);
    });

    return () => {
      disposed = true;
      remoteRetryCleanup.current?.();
      setRetryingRemote(false);

      observer.disconnect();

      window.cancelAnimationFrame(initFrame);
      window.cancelAnimationFrame(settleFrame);
      window.cancelAnimationFrame(resizeFrame);

      window.clearTimeout(initTimer);
      window.clearTimeout(watchdog);

      setMapLoaded(false);
      setMapVisualReady(false);
      lastFocusedJobIdRef.current = null;
      featureSignatureRef.current = { points: "", routes: "" };

      for (const marker of driverMarkersRef.current.values()) {
        marker.remove();
      }
      driverMarkersRef.current.clear();

      for (const marker of jobMarkersRef.current.values()) {
        marker.remove();
      }
      jobMarkersRef.current.clear();

      jobHoverPopupRef.current?.remove();
      jobHoverPopupRef.current = null;
      for (const marker of coverageClusterMarkersRef.current) marker.remove();
      coverageClusterMarkersRef.current = [];

      if (map) {
        map.off("style.load", prepareStyle);
        map.off("styledata", captureStyleProgress);
        map.off("sourcedata", captureSourceProgress);
        map.off("render", markReady);
        map.off("load", revealOnFirstRender);
        map.off("idle", markReady);
        map.off("error", captureMapError);

        if (mapRef.current === map) {
          map.remove();
          mapRef.current = null;
        }
      }
    };
  }, [remoteConfig, selectedLocalStyle, mapInitNonce, operationalReady]);
  useEffect(() => {
    const map = mapRef.current;
    const node = mapNodeRef.current;
    if (!map || !node) return;

    let frame = 0;

    const resize = () => {
      window.cancelAnimationFrame(frame);

      frame = window.requestAnimationFrame(() => {
        map.resize();

        window.requestAnimationFrame(() => {
          if (mapRef.current === map) {
            map.resize();
          }
        });
      });
    };

    const observer = new ResizeObserver(resize);
    observer.observe(node);

    if (node.parentElement) {
      observer.observe(node.parentElement);
    }

    const settleFast = window.setTimeout(resize, 80);
    const settleLayout = window.setTimeout(resize, 240);
    const settleMap = window.setTimeout(resize, 520);

    window.addEventListener("resize", resize);

    if (mapLoaded) {
      map.once("idle", resize);
    }

    resize();

    return () => {
      observer.disconnect();
      window.removeEventListener("resize", resize);
      window.clearTimeout(settleFast);
      window.clearTimeout(settleLayout);
      window.clearTimeout(settleMap);
      window.cancelAnimationFrame(frame);

      if (mapRef.current === map) {
        map.off("idle", resize);
      }
    };
  }, [expanded, panelOpen, mapLoaded]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map || !mapLoaded) return;

    const markers = driverMarkersRef.current;
    const visible = new Set<string>();

    if (layers.drivers || mapViewMode === "coverage") {
      for (const driver of operational.data?.drivers ?? []) {
        if (focusedJobId && driver !== focusedDriver) continue;
        if (!focusedJobId && mapViewMode === "operations" && !showAllFleetInOperations && !driver.acceptingJobs && !driver.activeJobId) continue;
        if (mapViewMode === "coverage" && !coverageDriverIds.has(driver.driverUserId)) continue;

        const coordinate = driverCoordinate(driver);
        if (!coordinate) continue;

        visible.add(driver.driverUserId);
        let marker = markers.get(driver.driverUserId);

        if (!marker) {
          const element = document.createElement("div");
          element.style.display = "flex";
          element.style.flexDirection = "column";
          element.style.alignItems = "center";
          element.style.gap = "3px";
          element.style.pointerEvents = "auto";
          element.style.userSelect = "none";

          const pin = document.createElement("div");
          pin.dataset.role = "driver-pin";
          pin.style.width = "30px";
          pin.style.height = "32px";
          pin.style.display = "flex";
          pin.style.alignItems = "flex-end";
          pin.style.justifyContent = "center";

          element.append(pin);

          marker = new mapboxgl.Marker({
            element,
            anchor: "bottom",
          })
            .setLngLat(coordinate)
            .addTo(map);

          markers.set(driver.driverUserId, marker);
        }

        const previousPosition = marker.getLngLat();
        if (previousPosition.lng !== coordinate[0] || previousPosition.lat !== coordinate[1]) {
          marker.setLngLat(coordinate);
        }

        const element = marker.getElement();
        // En servicio > disponible > GPS antiguo. GPS histórico no implica presencia.
        element.style.zIndex = driverPinState(driver) === "historic" || driverPinState(driver) === "unavailable" ? "2"
          : driver.activeJobId ? "30" : !driver.acceptingJobs ? "5"
          : !driver.locationFresh ? "10" : driverPinState(driver) === "available" ? "20" : "15";
        const pin = element.querySelector<HTMLElement>('[data-role="driver-pin"]');

        if (!pin) continue;

        // El DOM de los pines se conserva cuando solo llegan datos iguales del sondeo.
        const visualKey = [
          driver.activeJobId ? "busy" : "idle",
          driver.locationFresh ? "fresh" : "stale",
          driverPinState(driver),
          driver.vehicleCategoryCode ?? "",
        ].join(":");
        if (pin.dataset.visualKey !== visualKey) {
          pin.innerHTML = operationalPinSvg({
            kind: "driver",
            key: driver.driverUserId,
            selected: Boolean(driver.activeJobId),
            stale: driverPinState(driver) === "stale",
            driverState: driverPinState(driver),
            vehicleCategoryCode: driver.vehicleCategoryCode,
          });
          pin.dataset.visualKey = visualKey;
        }

        element.setAttribute("role", "img");
        element.setAttribute(
          "aria-label",
          `${vehicleCategoryLabel(driver.vehicleCategoryCode)} - ${
            driver.driverDisplayName ?? "Conductor"
          } - ${driverPinStateLabel[driverPinState(driver)]}`,
        );

        element.title = `${driver.driverDisplayName ?? "Conductor"} - ${vehicleCategoryLabel(
          driver.vehicleCategoryCode,
        )} - ${driverPinStateLabel[driverPinState(driver)]} - ${driver.capturedAt ? new Intl.DateTimeFormat("es-CU", {
          timeZone: effectiveHavanaTimeZone(new Date(driver.capturedAt)), dateStyle: "medium", timeStyle: "short",
        }).format(new Date(driver.capturedAt)) + " (Cuba)" : "Sin fecha GPS"}${
          driver.lastLocationSource === "retained_gps"
            ? " · Último GPS confirmado, guardado para Admin (NO en vivo)"
            : driver.lastLocationSource === "coverage" ||
              (!driver.lastLocationSource && !driver.locationFresh && (driver.lastAccuracyM ?? 0) >= 1000)
              ? " · Posición aproximada de cobertura (NO ubicación precisa)"
              : ""
        }`;

        element.style.cursor =
          driver.activeJobId || mapViewMode === "coverage" || showAllFleetInOperations ? "pointer" : "default";

        element.onclick = driver.activeJobId
          ? (event) => {
              event.stopPropagation();
              setSelectedJobId(driver.activeJobId);
              enterServiceFocus(driver.activeJobId);
              setCustomerDetailsJobId(driver.activeJobId);
              setAgendaTab("services");
              setAgendaCollapsed(false);
            }
          : mapViewMode === "coverage" || showAllFleetInOperations
            ? (event) => {
                event.stopPropagation();
                setAgendaTab("drivers");
                setDriverListMode(driver.acceptingJobs ? "working" : "resting");
                setExpandedDriverId(driver.driverUserId);
                setAgendaCollapsed(false);
              }
            : null;
      }
    }

    for (const [driverUserId, marker] of markers.entries()) {
      if (!visible.has(driverUserId)) {
        marker.remove();
        markers.delete(driverUserId);
      }
    }
  }, [operational.data?.drivers, layers.drivers, mapLoaded, mapViewMode, coverageDriverIds, showAllFleetInOperations, focusedJobId, focusedDriver, enterServiceFocus]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map || !mapLoaded) return;
    const markers = driverMarkersRef.current;
    const clearClusters = () => {
      for (const marker of coverageClusterMarkersRef.current) marker.remove();
      coverageClusterMarkersRef.current = [];
    };

    const regroup = () => {
      clearClusters();
      for (const marker of markers.values()) {
        marker.getElement().style.visibility = "visible";
      }
      if (mapViewMode !== "coverage") return;

      // Cuadricula en pixeles de pantalla. La agrupacion se recalcula al mover el mapa.
      const zoom = map.getZoom();
      const cell = zoom < 11 ? 64 : 76;
      const buckets = new Map<string, Array<{ id: string; point: Coordinate }>>();
      for (const driver of coverageDrivers) {
        const point = driverCoordinate(driver);
        if (!point || !markers.has(driver.driverUserId)) continue;
        // Agrupar solo posiciones antiguas; mantener visibles las actuales.
        if (driver.locationFresh) continue;
        const projected = map.project(point);
        const key =
          zoom >= 14.5
            ? driver.driverUserId
            : `${Math.floor(projected.x / cell)}:${Math.floor(projected.y / cell)}`;
        const members = buckets.get(key) ?? [];
        members.push({ id: driver.driverUserId, point });
        buckets.set(key, members);
      }

      for (const members of buckets.values()) {
        if (members.length === 1) continue;
        for (const item of members) {
          const marker = markers.get(item.id);
          if (marker) marker.getElement().style.visibility = "hidden";
        }
        const center: Coordinate = [
          members.reduce((sum, item) => sum + item.point[0], 0) / members.length,
          members.reduce((sum, item) => sum + item.point[1], 0) / members.length,
        ];
        const bubble = document.createElement("button");
        bubble.type = "button";
        bubble.textContent = String(members.length);
        bubble.title = `${members.length} conductores en esta zona. Acercar mapa`;
        bubble.setAttribute("aria-label", bubble.title);
        bubble.style.cssText =
          "width:46px;height:46px;min-width:46px;min-height:46px;border-radius:50%;border:3px solid #67e8f9;background:#075985;color:white;box-shadow:0 4px 18px #020617bb;display:grid;place-items:center;font-size:15px;font-weight:800;cursor:pointer";
        bubble.style.zIndex = "12";
        bubble.onclick = (event) => {
          event.stopPropagation();
          const bounds = new mapboxgl.LngLatBounds();
          for (const item of members) bounds.extend(item.point);
          map.fitBounds(bounds, { padding: 110, duration: 450, maxZoom: 15 });
        };
        const cluster = new mapboxgl.Marker({ element: bubble, anchor: "center" })
          .setLngLat(center)
          .addTo(map);
        coverageClusterMarkersRef.current.push(cluster);
      }
    };

    regroup();
    map.on("moveend", regroup);
    return () => {
      map.off("moveend", regroup);
      clearClusters();
      for (const marker of markers.values()) marker.getElement().style.visibility = "visible";
    };
  }, [coverageDrivers, mapViewMode, mapLoaded]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map || !mapLoaded) return;

    const markers = jobMarkersRef.current;
    const visible = new Set<string>();

    const renderMarker = (
      job: MarketplaceOperationalJob,
      kind: "pickup" | "destination",
      coordinate: Coordinate | null,
    ) => {
      const layerVisible =
        mapViewMode === "operations" && (kind === "pickup" ? layers.pickups : layers.destinations);

      if (!layerVisible || !coordinate) return;

      const key = `${job.jobId}:${kind}`;
      visible.add(key);

      let marker = markers.get(key);

      if (!marker) {
        const element = document.createElement("div");

        element.style.display = "flex";
        element.style.flexDirection = "column";
        element.style.alignItems = "center";
        element.style.gap = "4px";
        element.style.pointerEvents = "auto";
        element.style.cursor = "pointer";
        element.style.userSelect = "none";

        const bubble = document.createElement("div");
        bubble.dataset.role = "bubble";
        bubble.style.width = "48px";
        bubble.style.height = "60px";
        bubble.style.display = "flex";
        bubble.style.alignItems = "flex-end";
        bubble.style.justifyContent = "center";

        element.append(bubble);

        marker = new mapboxgl.Marker({
          element,
          anchor: "bottom",
        })
          .setLngLat(coordinate)
          .addTo(map);

        markers.set(key, marker);
      }

      const previousPosition = marker.getLngLat();
      if (previousPosition.lng !== coordinate[0] || previousPosition.lat !== coordinate[1]) {
        marker.setLngLat(coordinate);
      }

      const element = marker.getElement();

      const bubble = element.querySelector<HTMLElement>('[data-role="bubble"]');

      if (!bubble) return;

      const isPickup = kind === "pickup";
      const selected = job.jobId === selectedJobId;

      if (bubble.dataset.selected !== String(selected)) {
        bubble.innerHTML = operationalPinSvg({
          kind: isPickup ? "customer" : "destination",
          key,
          selected,
        });
        bubble.dataset.selected = String(selected);
      }

      element.onclick = (event) => {
        event.stopPropagation();
        setSelectedJobId(job.jobId);
        enterServiceFocus(job.jobId);
        setCustomerDetailsJobId(job.jobId);
        setAgendaTab("services");
        setAgendaCollapsed(false);
      };

      element.onmouseenter = () => {
        const popup =
          jobHoverPopupRef.current ??
          new mapboxgl.Popup({
            closeButton: false,
            closeOnClick: false,
            offset: 28,
          });

        jobHoverPopupRef.current = popup;

        const content = document.createElement("div");
        content.style.minWidth = "150px";
        content.style.maxWidth = "270px";

        const title = document.createElement("div");
        title.textContent = isPickup ? job.customerDisplayName || "Cliente" : "Destino";
        title.style.fontSize = "12px";
        title.style.fontWeight = "800";
        title.style.color = "#f8fafc";

        const detail = document.createElement("div");
        detail.textContent = isPickup ? job.originText : job.destinationText;
        detail.style.marginTop = "4px";
        detail.style.fontSize = "10px";
        detail.style.lineHeight = "1.35";
        detail.style.color = "#cbd5e1";

        content.append(title, detail);

        popup.setLngLat(coordinate).setDOMContent(content).addTo(map);

        const popupContent = popup.getElement().querySelector(".mapboxgl-popup-content");

        if (popupContent instanceof HTMLElement) {
          popupContent.style.background = "rgba(15,23,42,0.97)";
          popupContent.style.border = "1px solid rgba(148,163,184,0.30)";
          popupContent.style.borderRadius = "12px";
          popupContent.style.padding = "10px 12px";
          popupContent.style.boxShadow = "0 14px 32px rgba(0,0,0,0.40)";
        }
      };

      element.onmouseleave = () => {
        jobHoverPopupRef.current?.remove();
      };
    };

    for (const job of mapJobs) {
      renderMarker(job, "pickup", jobCoordinate(job, "origin"));

      renderMarker(job, "destination", jobCoordinate(job, "destination"));
    }

    for (const [key, marker] of markers.entries()) {
      if (!visible.has(key)) {
        marker.remove();
        markers.delete(key);
      }
    }
  }, [
    mapJobs,
    enterServiceFocus,
    layers.pickups,
    layers.destinations,
    mapLoaded,
    selectedJobId,
    mapViewMode,
  ]);
  const pointFeatures = useMemo(() => {
    const data = operational.data;
    if (!data) return [];
    const features: Array<Record<string, unknown>> = [];

    for (const job of mapJobs) {
      const origin = jobCoordinate(job, "origin");
      const destination = jobCoordinate(job, "destination");
      if (origin) {
        features.push({
          type: "Feature",
          geometry: { type: "Point", coordinates: origin },
          properties: {
            kind: "pickup",
            jobId: job.jobId,
            label: job.customerDisplayName || "Cliente",
            selected: job.jobId === selectedJobId,
          },
        });
        if (job.status === "incident") {
          features.push({
            type: "Feature",
            geometry: { type: "Point", coordinates: origin },
            properties: { kind: "incident", jobId: job.jobId },
          });
        }
      }
      if (destination) {
        features.push({
          type: "Feature",
          geometry: { type: "Point", coordinates: destination },
          properties: {
            kind: "destination",
            jobId: job.jobId,
            label: "Destino",
            selected: job.jobId === selectedJobId,
          },
        });
      }
    }

    return features;
  }, [operational.data, mapJobs, selectedJobId]);

  // Evitar decodificar polilineas de Mapbox con cada actualizacion del GPS.
  const decodedRoutes = useMemo(
    () =>
      (routes.data ?? []).map((route) => ({
        ...route,
        coordinates: decodePolyline(route.polyline),
      })),
    [routes.data],
  );

  const routeFeatures = useMemo(() => {
    const jobs = mapJobs;
    const drivers = operational.data?.drivers ?? [];

    const activeJobIds = new Set(jobs.map((job) => job.jobId));

    return decodedRoutes.flatMap((route) => {
      if (!activeJobIds.has(route.jobId)) return [];

      const job = jobs.find((item) => item.jobId === route.jobId);
      if (!job) return [];

      const coordinates = route.coordinates;
      if (coordinates.length < 2) return [];

      let startAnchor: Coordinate | null = null;
      let endAnchor: Coordinate | null = null;

      if (route.segment === "pickup") {
        const driver = drivers.find(
          (item) =>
            item.driverUserId === job.driverUserId &&
            (!job.vehicleId || item.vehicleId === job.vehicleId),
        );

        startAnchor = driver ? driverCoordinate(driver) : null;
        endAnchor = jobCoordinate(job, "origin");
      } else {
        startAnchor = jobCoordinate(job, "origin");
        endAnchor = jobCoordinate(job, "destination");
      }

      // In focused mode display only provider geometry, never fabricate a GPS trail or straight connector.
      if (focusedJobId && route.segment === "pickup" && !focusedDriver) return [];
      const anchoredCoordinates = [...coordinates];

      if (!focusedJobId && startAnchor && !coordinatesAlmostEqual(startAnchor, anchoredCoordinates[0])) {
        anchoredCoordinates.unshift(startAnchor);
      }

      if (
        !focusedJobId && endAnchor &&
        !coordinatesAlmostEqual(endAnchor, anchoredCoordinates[anchoredCoordinates.length - 1])
      ) {
        anchoredCoordinates.push(endAnchor);
      }

      return [
        {
          type: "Feature",
          geometry: {
            type: "LineString",
            coordinates: anchoredCoordinates,
          },
          properties: {
            jobId: route.jobId,
            segment: route.segment,
            selected: route.jobId === selectedJobId,
          },
        },
      ];
    });
  }, [operational.data?.drivers, mapJobs, decodedRoutes, selectedJobId, focusedJobId, focusedDriver]);
  useEffect(() => {
    localRouteFeatures.current = mapViewMode === "operations" && layers.routes ? routeFeatures : [];
    localRoadRedraw.current?.();
  }, [routeFeatures, mapViewMode, layers.routes]);


  useEffect(() => {
    const map = mapRef.current;
    if (!map || !mapLoaded || !map.getSource(MAP_SOURCE_POINTS)) return;
    addOperationalLayers(map);

    const pointsSource = map.getSource(MAP_SOURCE_POINTS) as mapboxgl.GeoJSONSource | undefined;
    const pointsData = { type: "FeatureCollection", features: pointFeatures };
    const pointsSignature = JSON.stringify(pointsData);
    if (pointsSource && featureSignatureRef.current.points !== pointsSignature) {
      pointsSource.setData(pointsData as never);
      featureSignatureRef.current.points = pointsSignature;
    }

    const routeSource = map.getSource(MAP_SOURCE_ROUTES) as mapboxgl.GeoJSONSource | undefined;
    const routesData = { type: "FeatureCollection", features: routeFeatures };
    const routesSignature = JSON.stringify(routesData);
    if (routeSource && featureSignatureRef.current.routes !== routesSignature) {
      routeSource.setData(routesData as never);
      featureSignatureRef.current.routes = routesSignature;
    }
  }, [pointFeatures, routeFeatures, mapConfig.data, mapLoaded, styleEpoch]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map || !mapLoaded || !map.getSource(MAP_SOURCE_POINTS)) return;
    setLayerVisibility(
      map,
      MAP_LAYERS.driversFresh,
      mapViewMode === "operations" && layers.drivers,
    );
    setLayerVisibility(
      map,
      MAP_LAYERS.driversStale,
      false,
    );
    setLayerVisibility(map, MAP_LAYERS.routesPickup, mapViewMode === "operations" && layers.routes);
    setLayerVisibility(
      map,
      MAP_LAYERS.routesPickupSelected,
      mapViewMode === "operations" && layers.routes,
    );
    setLayerVisibility(map, MAP_LAYERS.routes, mapViewMode === "operations" && layers.routes);
    setLayerVisibility(
      map,
      MAP_LAYERS.routesSelected,
      mapViewMode === "operations" && layers.routes,
    );
    setLayerVisibility(map, MAP_LAYERS.incidents, mapViewMode === "operations" && layers.incidents);
  }, [layers, mapLoaded, mapViewMode, styleEpoch]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map || !mapLoaded || !map.getSource(MAP_SOURCE_POINTS)) return;

    const interactiveLayers = [MAP_LAYERS.incidents];

    const selectPoint = (event: mapboxgl.MapLayerMouseEvent) => {
      const rawJobId = event.features?.[0]?.properties?.jobId;
      const jobId = rawJobId == null ? "" : String(rawJobId);

      if (jobId) {
        setSelectedJobId(jobId);
        enterServiceFocus(jobId);
        setCustomerDetailsJobId(jobId);
        setAgendaTab("services");
        setAgendaCollapsed(false);
      }
    };

    const showPointer = () => {
      map.getCanvas().style.cursor = "pointer";
    };

    const clearPointer = () => {
      map.getCanvas().style.cursor = "";
    };

    for (const layer of interactiveLayers) {
      map.on("click", layer, selectPoint);
      map.on("mouseenter", layer, showPointer);
      map.on("mouseleave", layer, clearPointer);
    }

    return () => {
      for (const layer of interactiveLayers) {
        map.off("click", layer, selectPoint);
        map.off("mouseenter", layer, showPointer);
        map.off("mouseleave", layer, clearPointer);
      }
    };
  }, [mapLoaded, enterServiceFocus]);

  const focusJob = useCallback(
    (job: MarketplaceOperationalJob | null) => {
      const map = mapRef.current;
      if (!job) return;
      enterServiceFocus(job.jobId);
      if (!map) return;

      // No devolver el mapa al centro en cada actualizacion periodica de datos.
      lastFocusedJobIdRef.current = job.jobId;
      const bounds = new mapboxgl.LngLatBounds();
      const origin = jobCoordinate(job, "origin");
      const destination = jobCoordinate(job, "destination");
      if (origin) bounds.extend(origin);
      if (destination) bounds.extend(destination);

      const driver = focusedJobDriver(job, operational.data?.drivers ?? []);
      const driverPoint = driver ? driverCoordinate(driver) : null;
      if (driverPoint) bounds.extend(driverPoint);

      const jobRoutes = routes.data?.filter((item) => item.jobId === job.jobId && (item.segment !== "pickup" || driverPoint)) ?? [];

      if (jobRoutes.length) fittedRouteJobIdRef.current = job.jobId;
      for (const route of jobRoutes) {
        for (const coordinate of decodePolyline(route.polyline)) {
          bounds.extend(coordinate);
        }
      }

      if (!bounds.isEmpty()) {
        map.fitBounds(bounds, {
          padding: {
            top: expanded ? 70 : 50,
            bottom: expanded ? 70 : 50,
            left: expanded ? 70 : 50,
            right: panelOpen && map.getContainer().clientWidth >= 900 ? 440 : expanded ? 70 : 50,
          },
          maxZoom: 15,
          duration: 550,
        });
      }
    },
    [expanded, panelOpen, operational.data?.drivers, routes.data, enterServiceFocus],
  );

  useEffect(() => {
    if (!mapLoaded || !focusedJob) return;
    const routeArrived = fittedRouteJobIdRef.current !== focusedJob.jobId &&
      (routes.data ?? []).some((route) => route.jobId === focusedJob.jobId && (route.segment === "trip" || focusedDriver));
    if (lastFocusedJobIdRef.current === focusedJob.jobId && !routeArrived) return;
    focusJob(focusedJob);
  }, [focusedJob, focusJob, mapLoaded, routes.data, focusedDriver]);

  if (operational.isLoading) {
    return (
      <div className="flex min-h-[420px] items-center justify-center rounded-[26px] border border-border/60 bg-background/35">
        <RefreshCw className="h-5 w-5 animate-spin text-muted-foreground" />
      </div>
    );
  }

  if (operational.isError || !operational.data) {
    return (
      <div className="rounded-[26px] border border-rose-500/20 bg-rose-500/[0.04] p-6">
        <p className="font-semibold text-foreground">Mapa operativo aún no disponible</p>
        <p className="mt-2 text-sm text-muted-foreground">
          No pudimos recuperar la operación geográfica. Los demás módulos de Administración no se
          ven afectados.
        </p>
      </div>
    );
  }

  const data = operational.data;
  const operationalJobs = data.jobs;
  const incidentCount = operationalJobs.filter((job) => job.status === "incident").length;
  const prioritizedJobs = [...operationalJobs].sort(
    (a, b) => Number(b.status === "incident") - Number(a.status === "incident"),
  );
  // Solo clientes vinculados a servicios activos. Nunca inventar un directorio general.
  const customerJobs = [
    ...new Map(
      operationalJobs.map((job) => [job.customerId || `service:${job.jobId}`, job] as const),
    ).values(),
  ];
  const liveAt = formatTime(data.serverTime);
  const rootClass = expanded
    ? "fixed inset-0 z-[100] overflow-hidden bg-background p-3 sm:p-4"
    : "";

  const customer = selectedCustomer.data?.customer ?? null;
  const customerPhone = customer?.whatsappPhone ?? null;
  const customerWhatsApp = driverWhatsAppLinks(customerPhone);

  const selectedDriver = selectedJob?.driverUserId
    ? (data.drivers.find(
        (driver) =>
          driver.driverUserId === selectedJob.driverUserId &&
          (!selectedJob.vehicleId || driver.vehicleId === selectedJob.vehicleId),
      ) ?? null)
    : null;

  const selectedDriverPoint = selectedDriver ? driverCoordinate(selectedDriver) : null;

  const selectedPickupRoute = selectedJob
    ? (routes.data?.find(
        (route) => route.jobId === selectedJob.jobId && route.segment === "pickup",
      ) ?? null)
    : null;

  const selectedTripRoute = selectedJob
    ? (routes.data?.find(
        (route) => route.jobId === selectedJob.jobId && route.segment === "trip",
      ) ?? null)
    : null;

  const selectedPhase = !selectedJob
    ? null
    : selectedJob.status === "published"
      ? "Esperando que un conductor tome el servicio"
      : ["accepted", "en_route", "pickup"].includes(selectedJob.status)
        ? selectedDriverPoint
          ? "Conductor en ruta hacia el cliente"
          : "Conductor asignado · esperando ubicación GPS"
        : selectedJob.status === "in_progress"
          ? "Cliente recogido · viaje hacia el destino"
          : selectedJob.status === "incident"
            ? "Servicio con incidencia activa"
            : statusLabel(selectedJob.status);

  const layerButton = (key: LayerKey, label: string, dotClass: string, activeClass: string) => {
    const active = layers[key] && (key !== "drivers" || !showAllFleetInOperations);
    return (
    <button
      type="button"
      aria-pressed={active}
      onClick={() => {
        if (key === "drivers") {
          setShowAllFleetInOperations(false);
          setLayers((current) => ({ ...current, drivers: showAllFleetInOperations || !current.drivers }));
        } else {
          setLayers((current) => ({ ...current, [key]: !current[key] }));
        }
      }}
      className={`inline-flex shrink-0 items-center gap-2 rounded-full border px-3.5 py-2 text-[11px] font-semibold backdrop-blur-xl transition-all duration-200 ${
        active
          ? `${activeClass} shadow-[0_12px_30px_-18px_rgba(0,0,0,0.9)]`
          : "border-white/10 bg-background/25 text-muted-foreground opacity-65 hover:bg-background/40 hover:opacity-90"
      }`}
    >
      <span className={`h-2.5 w-2.5 rounded-full shadow-sm ${dotClass}`} />
      {label}
    </button>
    );
  };

  const desktopToolbar = (
    <div className={desktopToolbarTarget ? "flex w-full min-w-0 items-center justify-between gap-2" : "hidden flex-wrap items-center justify-between gap-2 border-b border-border/55 px-3 py-1.5 sm:flex xl:flex-nowrap"}>
            <div className="flex min-w-0 flex-wrap items-center gap-1.5 xl:flex-nowrap">
              <span className="inline-flex items-center gap-2 rounded-full border border-emerald-500/20 bg-emerald-500/[0.07] px-3 py-1.5 text-[11px] font-semibold text-emerald-300">
                <span className="h-2 w-2 animate-pulse rounded-full bg-emerald-400" />
                EN VIVO · {liveAt}
              </span>

              <span className="inline-flex items-center gap-1.5 rounded-full border border-orange-500/20 bg-orange-500/[0.06] px-2.5 py-1.5 text-[10px] text-orange-200">
                Trabajando
                <strong className="text-foreground">{data.summary.workingDrivers}</strong>
              </span>

              <span className="inline-flex items-center gap-1.5 rounded-full border border-emerald-500/20 bg-emerald-500/[0.06] px-2.5 py-1.5 text-[10px] text-emerald-200">
                Con señal
                <strong className="text-foreground">{data.summary.driversWithFreshLocation}</strong>
              </span>

              <span className="inline-flex items-center gap-1.5 rounded-full border border-cyan-500/20 bg-cyan-500/[0.06] px-2.5 py-1.5 text-[10px] text-cyan-200">
                Servicios
                <strong className="text-foreground">{data.summary.activeJobs}</strong>
              </span>

              <span className={desktopToolbarTarget ? "hidden" : "hidden text-[10px] text-muted-foreground 2xl:inline"}>
                {data.summary.activeJobs ? "Actualización cada 5 s" : "Actualización cada 30 s"}
              </span>
            </div>

            <div className="flex shrink-0 flex-wrap items-center gap-1.5 xl:flex-nowrap">
              <Button
                size="sm"
                variant="outline"
                aria-pressed={panelOpen}
                aria-label={panelOpen ? "Ocultar agenda" : "Mostrar agenda"}
                title={panelOpen ? "Ocultar agenda" : "Mostrar agenda"}
                className={desktopToolbarTarget ? "h-8 w-8 px-0" : ""}
                onClick={() => setAgendaCollapsed((collapsed) => !collapsed)}
              >
                {panelOpen ? (
                  <PanelRightClose className={desktopToolbarTarget ? "h-4 w-4" : "mr-2 h-3.5 w-3.5"} />
                ) : (
                  <PanelRightOpen className={desktopToolbarTarget ? "h-4 w-4" : "mr-2 h-3.5 w-3.5"} />
                )}
                {!desktopToolbarTarget && (panelOpen ? "Ocultar agenda" : "Mostrar agenda")}
              </Button>

              <Button
                size="sm"
                variant="outline"
                aria-label="Actualizar mapa"
                title="Actualizar mapa"
                className={desktopToolbarTarget ? "h-8 w-8 px-0" : ""}
                disabled={operational.isFetching}
                onClick={() => void operational.refetch()}
              >
                <RefreshCw
                  className={`${desktopToolbarTarget ? "h-4 w-4" : "mr-2 h-3.5 w-3.5"} ${operational.isFetching ? "animate-spin" : ""}`}
                />
                {!desktopToolbarTarget && "Actualizar"}
              </Button>

              <Button size="sm" variant="outline" aria-label={expanded ? "Salir de pantalla completa" : "Pantalla completa"} title={expanded ? "Salir de pantalla completa" : "Pantalla completa"} aria-pressed={expanded} className={desktopToolbarTarget ? "h-8 w-8 px-0" : ""} onClick={() => setExpanded((value) => !value)}>
                {expanded ? (
                  <Minimize2 className={desktopToolbarTarget ? "h-4 w-4" : "mr-2 h-3.5 w-3.5"} />
                ) : (
                  <Maximize2 className={desktopToolbarTarget ? "h-4 w-4" : "mr-2 h-3.5 w-3.5"} />
                )}
                {!desktopToolbarTarget && (expanded ? "Salir de pantalla completa" : "Pantalla completa")}
              </Button>
            </div>
          </div>
  );

  return (
    <div className={rootClass}>
      <div className={expanded ? "h-full min-w-0" : "min-w-0"}>
        <section
          className={`flex min-h-0 flex-col overflow-hidden rounded-[26px] border border-border/60 bg-background/35 ${
            expanded ? "h-full" : "self-start"
          }`}
        >
          {/* Barra compacta móvil: un renglón en lugar de tres. En escritorio se conserva el panel completo. */}
          <div className="flex min-w-0 items-center justify-between gap-1 border-b border-border/55 px-2 py-1.5 sm:hidden">
            <div className="flex min-w-0 items-center gap-1.5 whitespace-nowrap text-[10px] tabular-nums">
              <span className="inline-flex items-center gap-1 text-emerald-300" aria-label={`En vivo, ${liveAt}`} title={`En vivo · ${liveAt}`}>
                <span className="h-1.5 w-1.5 rounded-full bg-emerald-400" />
                Vivo
              </span>
              <span className="rounded-full bg-orange-500/10 px-1.5 py-1 text-orange-200" title="Conductores trabajando">
                Trab. <strong className="text-foreground">{data.summary.workingDrivers}</strong>
              </span>
              <span className="rounded-full bg-emerald-500/10 px-1.5 py-1 text-emerald-200" title="Conductores con GPS reciente">
                GPS <strong className="text-foreground">{data.summary.driversWithFreshLocation}</strong>
              </span>
              <span className="hidden rounded-full bg-cyan-500/10 px-1.5 py-1 text-cyan-200 min-[370px]:inline-flex" title="Servicios activos">
                Serv. <strong className="ml-1 text-foreground">{data.summary.activeJobs}</strong>
              </span>
            </div>
            <div className="flex shrink-0 items-center gap-1">
              <button
                type="button"
                className="inline-flex h-8 w-8 items-center justify-center rounded-lg border border-border/70 bg-background/50 text-foreground"
                aria-label={panelOpen ? "Ocultar agenda" : "Mostrar agenda"}
                title={panelOpen ? "Ocultar agenda" : "Mostrar agenda"}
                aria-pressed={panelOpen}
                onClick={() => setAgendaCollapsed((collapsed) => !collapsed)}
              >
                {panelOpen ? <PanelRightClose className="h-4 w-4" /> : <PanelRightOpen className="h-4 w-4" />}
              </button>
              <button
                type="button"
                className="inline-flex h-8 w-8 items-center justify-center rounded-lg border border-border/70 bg-background/50 text-foreground disabled:opacity-40"
                aria-label="Actualizar mapa"
                title="Actualizar mapa"
                disabled={operational.isFetching}
                onClick={() => void operational.refetch()}
              >
                <RefreshCw className={`h-4 w-4 ${operational.isFetching ? "animate-spin" : ""}`} />
              </button>
              <button
                type="button"
                className="inline-flex h-8 w-8 items-center justify-center rounded-lg border border-border/70 bg-background/50 text-foreground"
                aria-label={expanded ? "Salir de pantalla completa" : "Pantalla completa"}
                title={expanded ? "Salir de pantalla completa" : "Pantalla completa"}
                aria-pressed={expanded}
                onClick={() => setExpanded((value) => !value)}
              >
                {expanded ? <Minimize2 className="h-4 w-4" /> : <Maximize2 className="h-4 w-4" />}
              </button>
            </div>
          </div>

          {desktopToolbarTarget && isVisible && !expanded ? createPortal(desktopToolbar, desktopToolbarTarget) : desktopToolbar}

          <div
            ref={mapViewportRef}
            style={
              !expanded && mapViewportHeight != null
                ? { height: `${mapViewportHeight}px` }
                : undefined
            }
            className={`relative overflow-hidden bg-muted/15 ${
              expanded ? "min-h-0 flex-1" : "min-h-[320px] flex-none"
            }`}
          >
            <div className="absolute left-2 top-2 z-20 flex w-fit max-w-[calc(100%-4.25rem)] flex-col items-start gap-1.5 sm:left-3 sm:top-3 sm:max-w-[calc(100%-5rem)] sm:gap-2">
              <div className="flex w-full items-center gap-1 sm:w-auto">
                <div
                  className="flex shrink-0 items-center gap-1 rounded-xl border border-white/20 bg-slate-950/85 p-0.5 shadow-lg backdrop-blur-xl sm:rounded-2xl sm:p-1"
                  role="group"
                  aria-label="Modo del mapa"
                >
                {(
                  [
                    ["operations", "Operaciones"],
                    ["coverage", "Cobertura"],
                  ] as const
                ).map(([mode, label]) => (
                  <button
                    key={mode}
                    type="button"
                    aria-pressed={mapViewMode === mode}
                    onClick={() => { if (mode === "coverage") clearServiceFocus(); setMapViewMode(mode); }}
                    className={`rounded-lg px-2.5 py-1.5 text-[11px] font-semibold transition-colors sm:rounded-xl sm:px-3.5 sm:py-2 sm:text-xs ${mapViewMode === mode ? "bg-cyan-600 text-white" : "text-slate-200 hover:bg-white/10"}`}
                  >
                    {label}
                  </button>
                ))}
                </div>
                <button
                  type="button"
                  aria-label={mobileFiltersOpen ? "Ocultar filtros del mapa" : "Mostrar filtros del mapa"}
                  aria-controls="tuktuk-map-mobile-filters"
                  aria-expanded={mobileFiltersOpen}
                  onClick={() => setMobileFiltersOpen((open) => !open)}
                  className="inline-flex shrink-0 items-center gap-1 rounded-xl border border-white/20 bg-slate-950/85 px-2.5 py-2 text-[11px] font-semibold text-slate-100 shadow-lg backdrop-blur-xl sm:hidden"
                >
                  <SlidersHorizontal className="h-3.5 w-3.5" />
                  Capas
                </button>
              </div>
              {mapViewMode === "operations" ? (
                <div id="tuktuk-map-mobile-filters" className={`${mobileFiltersOpen ? "flex" : "hidden"} w-fit max-w-full flex-nowrap gap-2 overflow-x-auto overscroll-x-contain rounded-[20px] border border-white/10 bg-background/65 p-2 shadow-lg backdrop-blur-xl [scrollbar-width:thin] sm:flex`}>
                  {layerButton(
                    "drivers",
                    "Conductores",
                    "bg-orange-500",
                    "border-orange-400/30 bg-orange-500/20 text-orange-100",
                  )}
                  <button
                    type="button"
                    aria-pressed={!focusedJobId && layers.drivers && showAllFleetInOperations}
                    title="Muestra toda la flota con ubicación conocida en Operaciones, sin cambiar los filtros de Cobertura."
                    onClick={() => {
                      if (focusedJobId) { clearServiceFocus(); setShowAllFleetInOperations(true); }
                      else setShowAllFleetInOperations((current) => !current);
                      setLayers((current) => ({ ...current, drivers: true }));
                    }}
                    className={`inline-flex shrink-0 items-center gap-2 rounded-full border px-3 py-2 text-[11px] font-semibold transition-colors ${!focusedJobId && layers.drivers && showAllFleetInOperations ? "border-sky-400/60 bg-sky-500/25 text-sky-100" : "border-white/10 bg-background/25 text-muted-foreground hover:bg-background/40"}`}
                  >
                    <span className="h-2.5 w-2.5 rounded-full bg-sky-400" />
                    Toda la flota
                    <span className="rounded-full bg-sky-400/15 px-1.5 py-0.5 tabular-nums text-sky-100">
                      {operational.data?.drivers.length ?? 0}
                    </span>
                  </button>
                  {layerButton(
                    "pickups",
                    "Clientes",
                    "bg-emerald-500",
                    "border-emerald-400/30 bg-emerald-500/20 text-emerald-100",
                  )}
                  {layerButton(
                    "destinations",
                    "Destinos",
                    "bg-red-500",
                    "border-red-400/30 bg-red-500/20 text-red-100",
                  )}
                  {layerButton(
                    "routes",
                    "Rutas",
                    "bg-cyan-600",
                    "border-sky-400/30 bg-sky-500/20 text-sky-100",
                  )}
                  {layerButton(
                    "incidents",
                    "Incidencias",
                    "bg-red-500",
                    "border-red-400/30 bg-red-500/20 text-red-100",
                  )}
                </div>
              ) : (
                <div
                  id="tuktuk-map-mobile-filters"
                  className={`${mobileFiltersOpen ? "flex" : "hidden"} w-fit max-w-full flex-nowrap items-center gap-1.5 overflow-x-auto overscroll-x-contain rounded-[20px] border border-white/10 bg-slate-950/75 p-2 shadow-lg backdrop-blur-xl [scrollbar-width:thin] sm:flex`}
                  role="group"
                  aria-label="Filtros de cobertura"
                >
                  {(
                    [
                      ["all", "Todos"],
                      ["available", "Disponibles"],
                      ["busy", "En servicio"],
                      ["stale", "Sin señal"],
                      ["resting", "Descansando"],
                    ] as const
                  ).map(([filter, label]) => (
                    <button
                      key={filter}
                      type="button"
                      aria-pressed={coverageFilter === filter}
                      onClick={() => setCoverageFilter(filter)}
                      className={`shrink-0 rounded-xl border px-2.5 py-1.5 text-[11px] font-semibold ${coverageFilter === filter ? "border-cyan-400/60 bg-cyan-500/20 text-cyan-100" : "border-white/10 bg-white/5 text-slate-200 hover:bg-white/10"}`}
                    >
                      {label}
                    </button>
                  ))}
                </div>
              )}
              {focusedJobId ? (
                <button type="button" title="Salir del servicio seleccionado y mostrar toda la flota"
                  className="inline-flex min-h-9 w-fit items-center gap-1 rounded-lg border border-cyan-400/40 bg-slate-950/85 px-3 py-1.5 text-xs font-semibold text-cyan-100 shadow-lg focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-cyan-400"
                  onClick={() => { clearServiceFocus(); setShowAllFleetInOperations(true); setLayers((current) => ({...current, drivers: true})); }}>
                  Volver a la flota
                </button>
              ) : null}
              {!focusedJobId && mapViewMode === "operations" &&
              layers.drivers &&
              staleWorkingDriversWithLocation > 0 &&
              !(operational.data?.drivers ?? []).some(
                (driver) =>
                  (driver.acceptingJobs || Boolean(driver.activeJobId)) &&
                  driver.locationFresh &&
                  driverCoordinate(driver) != null,
              ) ? (
                <p
                  role="status"
                  className="max-w-md rounded-xl border border-amber-400/30 bg-slate-950/85 px-3 py-2 text-[11px] text-amber-100 shadow-lg backdrop-blur-xl"
                >
                  Sin GPS reciente para conductores Trabajando. Se muestran {staleWorkingDriversWithLocation} últimas posiciones en naranja; no representan ubicación actual.
                </p>
              ) : null}
            </div>

            {showLocal && selectedLocalStyle ? <canvas data-testid="radar-local-road-underlay" ref={localRoadCanvasRef} className="absolute inset-0 h-full w-full pointer-events-none" aria-hidden="true" /> : null}
            {(remoteConfig || selectedLocalStyle) ? (
              <div ref={mapNodeRef} className="absolute inset-0 h-full w-full" />
             ) : (mapConfig.isLoading || localMode && !mapUnavailable && !selectedLocalStyle) ? (
              <div className="flex h-full min-h-[420px] items-center justify-center">
                <RefreshCw className="h-5 w-5 animate-spin text-muted-foreground" />
              </div>
            ) : null}

            {showLocal && !mapUnavailable ? (
              <div role="status" className="absolute bottom-3 left-14 right-14 z-10 max-w-sm rounded-xl border border-white/15 bg-slate-950/90 px-3 py-2 text-xs text-white shadow-lg">
                {mapLoaded ? "Mapa local de La Habana · posiciones según GPS recibido · © OpenStreetMap" : "Cargando mapa local de La Habana…"}
                {mapLoaded && <button type="button" disabled={retryingRemote || !networkOnline} className="ml-2 underline text-cyan-200" onClick={() => void tryApprovedStyle()}>{retryingRemote ? "Recuperando mapa habitual…" : !networkOnline ? "Sin conexión" : "Volver al mapa habitual"}</button>}
              </div>
            ) : null}
            {!localMode && !mapVisualReady && remoteConfig && !mapUnavailable ? (
              <div role="status" className="absolute bottom-3 left-14 right-14 z-10 max-w-sm rounded-xl bg-slate-950/90 px-3 py-2 text-xs text-white">Conectando mapa…</div>
            ) : null}
            {mapUnavailable ? (
              <div className="absolute inset-0 z-10 flex min-w-0 items-center justify-center overflow-hidden px-4 text-center">
                {staticFallback.data && !focusedJobId ? (
                  <img
                    src={staticFallback.data.dataUrl}
                    alt="Vista estática general del mapa operativo de TukTuk"
                    className="absolute inset-0 h-full w-full object-cover"
                  />
                ) : (
                  <div className="absolute inset-0 bg-background/90 backdrop-blur-sm" />
                )}
                <div role="status" className={`relative w-full min-w-0 max-w-xs rounded-xl border border-amber-400/20 bg-background/95 px-3 py-2 shadow-lg ${staticFallback.data && !focusedJobId ? "mt-auto mb-4" : ""}`}>
                  <MapPin className="mx-auto h-7 w-7 text-amber-300" />
                  <p className="mt-2 text-sm font-semibold text-foreground">Mapa interactivo no disponible</p>
                  <p className="mt-1 break-words text-xs leading-relaxed text-muted-foreground">
                    {focusedJobId
                      ? "El mapa estático general no se muestra al enfocar un servicio. Los detalles siguen disponibles en la agenda."
                      : staticFallback.data
                        ? "Vista estática general de respaldo. No refleja los filtros ni las posiciones en tiempo real."
                        : staticFallback.isFetching
                          ? "Intentando cargar una vista estática de respaldo. Los datos operativos siguen disponibles en la agenda."
                          : "No se pudo cargar el mapa. Los datos operativos siguen disponibles en la agenda."}
                  </p>
                  <Button size="sm" variant="outline" className="pointer-events-auto mt-3 max-w-full" onClick={retryInteractiveMap}>
                    <RefreshCw className="mr-2 h-3.5 w-3.5" />
                    Reintentar mapa
                  </Button>
                </div>
              </div>
            ) : null}
            <div
              className="pointer-events-none absolute inset-y-3 right-3 z-30 flex min-h-0 items-stretch"
              style={{ width: panelOpen ? (agendaTab === "drivers" ? "min(342px, calc(100% - 24px))" : "min(420px, calc(100% - 24px))") : "44px" }}
            >
              {panelOpen ? (
                <aside
                  aria-label="Agenda operativa de cristal"
                  className="pointer-events-auto flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden rounded-l-[22px] border border-r-0 border-white/20 bg-slate-950/[0.82] shadow-[0_18px_55px_rgba(0,0,0,0.38)] backdrop-blur-[5px]"
                >
                  {agendaTab === null ? (
                    <section
                      className="min-h-0 flex-1 overflow-y-auto overscroll-contain p-4"
                      aria-label="Leyenda del mapa"
                    >
                      <div className="flex items-center gap-2 border-b border-white/10 pb-3">
                        <MapPin className="h-4 w-4 text-cyan-300" />
                        <h4 className="text-sm font-semibold text-foreground">Leyenda del mapa</h4>
                      </div>
                      <p className="mt-3 text-xs leading-relaxed text-slate-300">
                        Selecciona una pestaña para consultar la operación. Los símbolos y rutas
                        siguen visibles sobre el mapa.
                      </p>
                      <div className="mt-3 space-y-2.5 text-xs text-muted-foreground">
                        <div className="flex items-center gap-2">
                          <OperationalPinLegend
                            kind="driver"
                            vehicleCategoryCode="tricycle"
                            driverState="available"
                          />
                          <span>Conductor disponible (azul)</span>
                        </div>
                        <div className="flex items-center gap-2">
                          <OperationalPinLegend
                            kind="driver"
                            vehicleCategoryCode="tricycle"
                            driverState="busy"
                          />
                          <span>Conductor en servicio (verde)</span>
                        </div>
                        <div className="flex items-center gap-2">
                          <OperationalPinLegend
                            kind="driver"
                            stale
                            vehicleCategoryCode="tricycle"
                          />
                          <span>Naranja: Trabajando sin GPS reciente · Gris: Descansando</span>
                        </div>
                        <div className="flex items-center gap-2">
                          <OperationalPinLegend kind="customer" />
                          <span>Cliente</span>
                        </div>
                        <div className="flex items-center gap-2">
                          <OperationalPinLegend kind="destination" />
                          <span>Destino</span>
                        </div>
                        <div className="flex items-center gap-2">
                          <span className="w-7 border-t-2 border-dashed border-cyan-400" />
                          <span>Chofer → cliente</span>
                        </div>
                        <div className="flex items-center gap-2">
                          <span className="w-7 border-t-2 border-yellow-400" />
                          <span>Cliente → destino</span>
                        </div>
                        <div className="flex items-center gap-2">
                          <span className="h-2.5 w-2.5 rounded-full bg-red-500" />
                          <span>Incidencia</span>
                        </div>
                      </div>
                    </section>
                  ) : null}
                  {agendaTab === "drivers" ? (
                    <section
                      aria-label="Conductores"
                      className={`flex min-h-0 flex-1 flex-col overflow-hidden`}
                    >
                      <div className="flex shrink-0 items-center justify-between gap-2 border-b border-white/10 px-3 py-2.5">
                        <div className="flex min-w-0 items-center gap-2">
                          <Users className="h-4 w-4 text-orange-300" />
                          <h4 className="text-xs font-semibold text-foreground">Conductores</h4>
                          <span className="rounded-full bg-orange-400/10 px-2 py-0.5 text-[11px] font-bold tabular-nums text-orange-200">
                            {data.drivers.length}
                          </span>
                        </div>
                        <button
                          type="button"
                          onClick={() => setAgendaTab(null)}
                          aria-label="Volver a la leyenda desde Conductores"
                          className="rounded-lg border border-white/10 px-2 py-1 text-[11px] text-slate-200 hover:bg-white/10"
                        >
                          Leyenda
                        </button>
                      </div>
                      <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-2 pb-2 [scrollbar-color:rgba(148,163,184,0.4)_transparent] [scrollbar-width:thin]">
                        <div className="sticky top-0 z-20 grid grid-cols-2 gap-1 bg-slate-950/95 py-2">
                          <button
                            type="button"
                            aria-pressed={driverListMode === "working"}
                            onClick={() => { setDriverListMode("working"); setExpandedDriverId(null); }}
                            className={`flex min-w-0 items-center justify-between gap-1 rounded-lg border px-2 py-1.5 text-[11px] font-medium transition ${driverListMode === "working" ? "border-emerald-400/45 bg-emerald-500/15 text-emerald-200" : "border-white/10 text-slate-300 hover:bg-white/5"}`}
                          >
                            <span className="truncate">Trabajando</span>
                            <strong className="shrink-0 tabular-nums text-foreground">{data.summary.workingDrivers}</strong>
                          </button>
                          <button
                            type="button"
                            aria-pressed={driverListMode === "resting"}
                            onClick={() => { setDriverListMode("resting"); setExpandedDriverId(null); }}
                            className={`flex min-w-0 items-center justify-between gap-1 rounded-lg border px-2 py-1.5 text-[11px] font-medium transition ${driverListMode === "resting" ? "border-slate-400/40 bg-slate-500/20 text-slate-100" : "border-white/10 text-slate-300 hover:bg-white/5"}`}
                          >
                            <span className="truncate">Descansando</span>
                            <strong className="shrink-0 tabular-nums text-foreground">{data.summary.inactiveDrivers}</strong>
                          </button>
                        </div>
                        <div className="divide-y divide-white/10 overflow-hidden rounded-lg border border-white/10 bg-background/25">
                          {filteredDrivers.length ? (
                            filteredDrivers.map((driver) => {
                              const hasLastPosition = driverCoordinate(driver) != null;
                              const rowExpanded = expandedDriverId === driver.driverUserId;
                              const pinState = driverPinState(driver);
                              const stateLabel = driver.activeJobId
                                ? "En servicio"
                                : !driver.acceptingJobs
                                  ? "Descansando"
                                  : !driver.locationFresh
                                    ? "Trabajando · GPS sin actualizar"
                                    : driver.isAvailable ? "Trabajando · disponible" : "Trabajando · no disponible";
                              const stateColor = pinState === "busy" ? "bg-emerald-400" : pinState === "available" ? "bg-sky-400" : pinState === "stale" || pinState === "offline" ? "bg-orange-500" : "bg-slate-400";
                              const verified = !driverVerifications.isError && driverVerifications.data?.[driver.driverUserId]?.verified === true;
                              const working = driver.acceptingJobs || Boolean(driver.activeJobId);
                              const duration = working ? workingDurationLabel(driver.workingSince, data.serverTime) : null;
                              const started = working ? workingStartLabel(driver.workingSince) : null;
                              const startTime = working && duration ? workingStartTimeLabel(driver.workingSince) : null;
                              const capturedDate = driver.capturedAt ? new Date(driver.capturedAt) : null;
                              const lastSignal = capturedDate && Number.isFinite(capturedDate.getTime())
                                ? new Intl.DateTimeFormat("es-CU", { timeZone: effectiveHavanaTimeZone(capturedDate), dateStyle: "short", timeStyle: "medium" }).format(capturedDate)
                                : "Sin ubicación registrada";
                              return (
                                <div key={driver.driverUserId} className={rowExpanded ? "bg-cyan-500/[0.05]" : ""}>
                                  <button
                                    type="button"
                                    aria-expanded={rowExpanded}
                                    aria-controls={`operational-driver-detail-${driver.driverUserId}`}
                                    title={`${driver.driverDisplayName || "Conductor"}${verified ? " · Verificado" : ""} · ${stateLabel}`}
                                    onClick={() => setExpandedDriverId((current) => current === driver.driverUserId ? null : driver.driverUserId)}
                                    className="flex min-h-10 w-full min-w-0 items-center gap-1.5 px-2 py-1 text-left transition hover:bg-white/5 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-cyan-400"
                                  >
                                    <DriverAvatar
                                       name={driver.driverDisplayName}
                                       url={driverAvatars.data?.[driver.driverUserId]?.avatarUrl ?? null}
                                       fallbackUrl={driverAvatars.data?.[driver.driverUserId]?.googleAvatarUrl ?? null}
                                     />
                                    <span className="min-w-0 flex-1">
                                      <span className="flex min-w-0 items-center gap-1">
                                        <span className="min-w-0 truncate text-[12px] font-semibold leading-tight text-foreground">{driver.driverDisplayName || "Conductor"}</span>
                                        {verified && <DriverVerifiedBadge iconOnly />}
                                      </span>
                                      {working && (
                                        <span className="block truncate text-[10px] leading-tight tabular-nums text-muted-foreground"
                                          title={started ? `Inicio: ${started} · hora de Cuba` : "Inicio de jornada no registrado"}>
                                          {startTime ? `Desde ${startTime}` : "Sin inicio registrado"}
                                        </span>
                                      )}
                                    </span>
                                    {working && (
                                      <span className="flex shrink-0 items-center gap-0.5 whitespace-nowrap text-[11px] tabular-nums text-muted-foreground"
                                        title={duration && started ? `Jornada: ${duration} · Desde ${started} (Cuba)` : "Inicio de jornada no registrado"}
                                        aria-label={duration ? `Tiempo trabajando: ${duration}` : "Inicio de jornada no registrado"}>
                                        <Clock3 className="h-3 w-3 shrink-0" aria-hidden="true" />
                                        {duration ?? "—"}
                                      </span>
                                    )}
                                    {/* Exactly the same state + vehicle marker as on the map.
                                        A separate modality icon and tiny GPS dot made a grey/
                                        amber map pin appear inconsistent with this row. */}
                                    <span className="inline-flex h-7 w-7 shrink-0 items-center justify-center"
                                      role="img" aria-label={`${vehicleCategoryLabel(driver.vehicleCategoryCode)} · ${driverPinStateLabel[pinState]}`}
                                      title={`${stateLabel} · ${driverPinStateLabel[pinState]}`}>
                                      <OperationalPinLegend kind="driver" vehicleCategoryCode={driver.vehicleCategoryCode}
                                        driverState={pinState} stale={pinState === "stale"} />
                                    </span>
                                    <ChevronDown className={`h-3.5 w-3.5 shrink-0 text-slate-400 transition-transform ${rowExpanded ? "rotate-180" : ""}`} />
                                  </button>
                                  {rowExpanded ? (
                                    <div id={`operational-driver-detail-${driver.driverUserId}`} className="space-y-1.5 border-t border-white/5 px-2 pb-2 pt-1.5 pl-10 text-[11px]">
                                      <p className="break-words font-medium text-slate-200">{vehicleCategoryLabel(driver.vehicleCategoryCode)} · {driver.vehicleName || driver.vehicleId}</p>
                                      <p className="flex items-center gap-1.5 text-slate-200"><span className={`h-2 w-2 shrink-0 rounded-full ${stateColor}`} />{stateLabel}{driver.activeJobId ? ` · ${statusLabel(driver.activeJobStatus)}` : ""}</p>
                                      {working && (
                                        <div className="space-y-0.5 text-muted-foreground">
                                          <p className="flex items-center gap-1"><Clock3 className="h-3 w-3" aria-hidden="true" />Jornada: <strong className="tabular-nums text-foreground">{duration ?? "Sin inicio registrado"}</strong></p>
                                          {started && <p className="tabular-nums">Desde {started} · hora de Cuba</p>}
                                        </div>
                                      )}
                                      <div className={hasHistoricalDriverCoordinate(driver) ? "text-amber-200" : "text-slate-400"}>
                                        <p>{signalAgeLabel(driver.capturedAt, data.serverTime)}</p>
                                        <p className="tabular-nums">{lastSignal}</p>
                                        {driver.lastLocationSource === "retained_gps" ? (
                                          <p className="text-sky-200">Último GPS confirmado, conservado al descansar; no es ubicación en vivo.</p>
                                        ) : driver.lastLocationSource === "coverage" ? (
                                          <p className="text-amber-200">Zona aproximada de cobertura, no confirma dónde estuvo el conductor.</p>
                                        ) : null}
                                      </div>
                                      <div className="flex flex-wrap gap-1">
                                        <button
                                          type="button"
                                          disabled={!hasLastPosition}
                                          title={hasLastPosition
                                            ? "Ver la última ubicación GPS registrada. Consulta su fecha: puede ser histórica."
                                            : "No hay ubicación GPS registrada"}
                                          className="rounded-md border border-orange-400/25 px-2 py-1 text-orange-200 enabled:hover:bg-orange-400/10 disabled:opacity-40"
                                          onClick={() => {
                                            const coordinate = driverCoordinate(driver);
                                            const liveMap = mapRef.current;
                                            if (coordinate && liveMap) {
                                              setLayers((current) => ({ ...current, drivers: true }));
                                              if (!driver.acceptingJobs && !driver.activeJobId) {
                                                if (mapViewMode === "operations") setShowAllFleetInOperations(true);
                                                else setCoverageFilter("resting");
                                              } else if (mapViewMode === "coverage") setCoverageFilter("all");
                                              liveMap.easeTo({ center: coordinate, zoom: Math.max(13, liveMap.getZoom()), duration: 450 });
                                            }
                                          }}
                                        >Ver en mapa</button>
                                        {onOpenDriver ? (
                                          <button type="button" className="rounded-md border border-cyan-400/25 px-2 py-1 text-cyan-200 hover:bg-cyan-400/10" onClick={() => { setExpanded(false); onOpenDriver(driver.driverUserId); }}>Ficha 360</button>
                                        ) : null}
                                      </div>
                                    </div>
                                  ) : null}
                                </div>
                              );
                            })
                          ) : (
                            <p className="px-2 py-3 text-xs text-muted-foreground">
                              {driverListMode === "working" ? "No hay conductores trabajando." : "No hay conductores descansando."}
                            </p>
                          )}
                        </div>
                      </div>
                    </section>
                  ) : null}
                  {agendaTab === "consistency" ? (
                    <MarketplaceDriverConsistencyPanel
                      projectId={projectId}
                      enabled={isVisible && panelOpen}
                      drivers={operational.data?.drivers ?? []}
                      avatars={driverAvatars.data ?? {}}
                      isVerified={(driverUserId) => !driverVerifications.isError && driverVerifications.data?.[driverUserId]?.verified === true}
                      onOpenDriver={onOpenDriver ? (driverUserId) => { setExpanded(false); onOpenDriver(driverUserId); } : undefined}
                      onFocusDriver={(driverUserId) => {
                        const driver = operational.data?.drivers.find((item) => item.driverUserId === driverUserId);
                        if (!driver) return;
                        const coordinate = driverCoordinate(driver);
                        if (!coordinate) return;
                        setLayers((current) => ({ ...current, drivers: true }));
                        if (mapViewMode === "operations") setShowAllFleetInOperations(true);
                        else setCoverageFilter("all");
                        const liveMap = mapRef.current;
                        if (liveMap) liveMap.easeTo({ center: coordinate, zoom: Math.max(13, liveMap.getZoom()), duration: 450 });
                      }}
                    />
                  ) : null}
                  {agendaTab === "services" ? (
                    <section
                      aria-label="Servicios activos"
                      className={`flex min-h-0 flex-1 flex-col overflow-hidden`}
                    >
                      <div className="flex shrink-0 items-center justify-between gap-2 border-b border-white/10 px-3 py-2.5">
                        <div className="flex min-w-0 items-center gap-2">
                          <Route className="h-4 w-4 text-yellow-300" />
                          <h4 className="text-xs font-semibold text-foreground">
                            Servicios activos
                          </h4>
                          <span className="rounded-full bg-cyan-400/10 px-2 py-0.5 text-[11px] font-bold tabular-nums text-cyan-200">
                            {data.summary.activeJobs}
                          </span>
                        </div>
                        <button
                          type="button"
                          onClick={() => setAgendaTab(null)}
                          aria-label="Volver a la leyenda desde Servicios"
                          className="rounded-lg border border-white/10 px-2 py-1 text-[11px] text-slate-200 hover:bg-white/10"
                        >
                          Leyenda
                        </button>
                      </div>
                      <div className="min-h-0 flex-1 space-y-2 overflow-y-auto overscroll-contain px-2.5 pb-3 [scrollbar-color:rgba(148,163,184,0.4)_transparent] [scrollbar-width:thin]">
                        {incidentCount > 0 ? (
                          <div
                            className="flex items-center gap-2 rounded-xl border border-red-400/40 bg-red-500/15 px-3 py-2 text-xs font-semibold text-red-200"
                            role="status"
                          >
                            <AlertTriangle className="h-4 w-4 shrink-0" />
                            {incidentCount}{" "}
                            {incidentCount === 1 ? "incidencia requiere" : "incidencias requieren"}{" "}
                            atención
                          </div>
                        ) : null}
                        <div className="mt-3 space-y-2">
                          {operationalJobs.length ? (
                            prioritizedJobs.map((job) => {
                              const selected = job.jobId === selectedJobId;
                              return (
                                <div
                                  key={job.jobId}
                                  className={`min-w-0 overflow-hidden rounded-2xl border transition ${
                                    selected
                                      ? "border-cyan-400/45 bg-cyan-500/[0.08] shadow-sm"
                                      : "border-white/10 bg-background/20 shadow-[0_10px_30px_-24px_rgba(0,0,0,0.9)] backdrop-blur-md hover:border-cyan-400/30 hover:bg-background/55"
                                  }`}
                                >
                                  <button
                                    type="button"
                                    aria-label={`Desplegar o plegar servicio de ${job.customerDisplayName || "Cliente"}`}
                                    aria-expanded={selected && customerDetailsJobId === job.jobId}
                                    aria-controls={`map-service-details-${job.jobId}`}
                                    onClick={() => {
                                      const opening = customerDetailsJobId !== job.jobId;
                                      setSelectedJobId(job.jobId);
                                      setCustomerDetailsJobId(opening ? job.jobId : null);
                                      if (opening) focusJob(job);
                                    }}
                                    className="block w-full min-w-0 rounded-t-2xl p-3 pb-2 text-left focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-cyan-400/70"
                                  >
                                    <div className="flex items-center justify-between gap-2">
                                      <span
                                        className={`rounded-full border px-2 py-1 text-[10px] font-semibold ${
                                          job.status === "incident"
                                            ? "border-red-500/25 bg-red-500/[0.08] text-red-300"
                                            : job.status === "expired"
                                              ? "border-amber-400/30 bg-amber-500/10 text-amber-200"
                                              : "border-cyan-500/20 bg-cyan-500/[0.07] text-cyan-300"
                                        }`}
                                      >
                                        {statusLabel(job.status)}
                                      </span>
                                      <div className="flex items-center gap-1.5">
                                        <span className="text-[10px] uppercase tracking-[0.1em] text-muted-foreground">
                                          {job.serviceCode}
                                        </span>
                                        <VehicleModeBadge code={job.vehicleCategoryCode} />
                                      </div>
                                    </div>
                                    <p className="mt-2 text-sm font-semibold text-foreground">
                                      {job.customerDisplayName || "Cliente"}
                                    </p>
                                    <p className="mt-1 line-clamp-2 text-xs text-muted-foreground">
                                      {job.originText} → {job.destinationText}
                                    </p>
                                    <div className="mt-2 flex flex-wrap gap-2">
                                      <span className="rounded-lg border border-cyan-500/20 bg-cyan-500/[0.055] px-2.5 py-1 text-[11px] font-medium text-cyan-200">
                                        {formatDistance(job.estimatedDistanceKm)}
                                      </span>
                                      <span className="rounded-lg border border-violet-500/20 bg-violet-500/[0.055] px-2.5 py-1 text-[11px] font-medium text-violet-200">
                                        {formatDuration(job.routeDurationSeconds)}
                                      </span>
                                    </div>
                                    {job.driverDisplayName ? (
                                      <p className="mt-2 flex items-center gap-1.5 text-xs text-muted-foreground">
                                        <Navigation className="h-3.5 w-3.5 text-orange-300" />
                                        {job.driverDisplayName}
                                      </p>
                                    ) : null}
                                  </button>
                                  <div className="flex flex-wrap items-center gap-1.5 border-t border-white/10 px-3 py-2">
                                    <button
                                      type="button"
                                      aria-label={`Ver en mapa y consultar detalles del servicio de ${job.customerDisplayName || "Cliente"}`}
                                      onClick={() => {
                                        const opening = customerDetailsJobId !== job.jobId;
                                        setSelectedJobId(job.jobId);
                                        setCustomerDetailsJobId(opening ? job.jobId : null);
                                        if (opening) focusJob(job);
                                      }}
                                      className="inline-flex min-h-10 flex-1 basis-[8rem] items-center justify-center rounded-lg border border-cyan-400/20 px-2 py-1.5 text-center text-[10px] font-medium leading-tight text-cyan-200 hover:bg-cyan-500/10 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-cyan-400/70"
                                    >
                                      Ver en mapa y detalles
                                    </button>
                                    {canManageMarketplace && !job.driverUserId &&
                                      ["published", "expired"].includes(job.status) ? (
                                      <Button
                                        type="button"
                                        size="sm"
                                        variant="outline"
                                        className="h-auto min-h-10 flex-1 basis-[8rem] justify-center whitespace-normal rounded-lg border-cyan-400/40 bg-cyan-500/15 px-2 py-1.5 text-center text-[10px] leading-tight text-cyan-100 hover:bg-cyan-500/25"
                                        disabled={republishJob.isPending}
                                        onClick={() => {
                                          if (!window.confirm("¿El cliente sigue necesitando el servicio? Republicar renueva la vigencia y vuelve a buscar conductores, sin cambiar el precio.")) return;
                                          republishJob.mutate({ jobId: job.jobId, key: crypto.randomUUID() });
                                        }}
                                      >
                                        <RefreshCw className={`mr-1 h-3.5 w-3.5 shrink-0 ${republishJob.isPending && republishJob.variables?.jobId === job.jobId ? "animate-spin" : ""}`} />
                                        {republishJob.isPending && republishJob.variables?.jobId === job.jobId
                                          ? "Republicando…"
                                          : "Republicar carrera"}
                                      </Button>
                                    ) : null}
                                  </div>
                                  {selectedJob && selectedJob.jobId === job.jobId && customerDetailsJobId === job.jobId ? (
                                    <section id={`map-service-details-${job.jobId}`} className="mx-2 mb-2 rounded-[20px] border border-violet-500/20 bg-gradient-to-br from-violet-500/[0.08] via-background/22 to-cyan-500/[0.03] p-3 shadow-[0_14px_34px_-26px_rgba(0,0,0,0.9)] backdrop-blur-xl">
                                      <div className="mb-2 flex justify-end">
                                        <button
                                          type="button"
                                          onClick={() => setCustomerDetailsJobId(null)}
                                          aria-label="Plegar ficha del servicio"
                                          className="rounded-lg border border-white/15 bg-background/45 px-2.5 py-1.5 text-[11px] font-medium text-slate-200 transition hover:border-cyan-400/40 hover:text-white"
                                        >
                                          Plegar ficha
                                        </button>
                                      </div>
                                      <div className="flex items-start justify-between gap-3">
                                        <div className="flex min-w-0 items-start gap-2.5">
                                          <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl border border-violet-400/25 bg-violet-500/10 text-violet-200">
                                            <UserRound className="h-4 w-4" />
                                          </div>

                                          <div className="min-w-0">
                                            <p className="text-[9px] font-semibold uppercase tracking-[0.14em] text-violet-300">
                                              Cliente del servicio
                                            </p>

                                            <h4 className="mt-0.5 truncate text-sm font-semibold text-foreground">
                                              {customer?.displayName ||
                                                selectedJob.customerDisplayName ||
                                                "Cliente"}
                                            </h4>

                                            <p className="mt-1 text-xs text-muted-foreground">
                                              {selectedCustomer.isLoading
                                                ? "Consultando contacto…"
                                                : customerPhone || "Contacto no disponible"}
                                            </p>
                                          </div>
                                        </div>

                                        <span
                                          className={`shrink-0 rounded-full border px-2 py-1 text-[9px] font-semibold ${
                                            selectedJob.status === "incident"
                                              ? "border-red-500/25 bg-red-500/[0.08] text-red-300"
                                              : "border-cyan-500/20 bg-cyan-500/[0.07] text-cyan-300"
                                          }`}
                                        >
                                          {statusLabel(selectedJob.status)}
                                        </span>
                                      </div>

                                      <div className="mt-3 rounded-xl border border-white/10 bg-background/40 p-2.5">
                                        <div className="flex items-start gap-2">
                                          <MapPin className="mt-0.5 h-3.5 w-3.5 shrink-0 text-emerald-300" />
                                          <p className="text-xs leading-relaxed text-muted-foreground">
                                            {selectedJob.originText}
                                          </p>
                                        </div>

                                        <div className="mt-1.5 flex items-start gap-2">
                                          <MapPin className="mt-0.5 h-3.5 w-3.5 shrink-0 text-red-400" />
                                          <p className="text-xs leading-relaxed text-muted-foreground">
                                            {selectedJob.destinationText}
                                          </p>
                                        </div>

                                        <div className="mt-2 flex flex-wrap gap-1.5">
                                          <span className="rounded-lg border border-cyan-500/20 bg-cyan-500/[0.055] px-2 py-1 text-[10px] font-medium text-cyan-200">
                                            {formatDistance(selectedJob.estimatedDistanceKm)}
                                          </span>

                                          <span className="rounded-lg border border-violet-500/20 bg-violet-500/[0.055] px-2 py-1 text-[10px] font-medium text-violet-200">
                                            {formatDuration(selectedJob.routeDurationSeconds)}
                                          </span>

                                          <VehicleModeBadge code={selectedJob.vehicleCategoryCode} />
                                        </div>
                                      </div>

                                      {canManageMarketplace && canViewCustomers ? <MarketplaceDispatchReference projectId={projectId} kind="job" id={selectedJob.jobId} /> : null}
                                      {canManageMarketplace && !selectedJob.driverUserId && selectedJob.status === "published" ? (
                                        <div className="mt-2.5 rounded-xl border border-emerald-500/20 bg-emerald-500/[0.04] p-2">
                                          <MarketplaceServiceShareButton key={selectedJob.jobId} projectId={projectId} jobId={selectedJob.jobId} />
                                          <p className="mt-1.5 text-[10px] leading-relaxed text-muted-foreground">Comparte este servicio con el grupo de conductores.</p>
                                        </div>
                                      ) : null}

                                      <div className="mt-2.5 rounded-xl border border-orange-500/15 bg-orange-500/[0.04] px-3 py-2">
                                        <p className="text-[9px] font-semibold uppercase tracking-[0.12em] text-orange-300">
                                          Conductor
                                        </p>

                                        <p className="mt-1 truncate text-xs font-medium text-foreground">
                                          {selectedJob.driverDisplayName || "Pendiente de asignación"}
                                          {selectedJob.vehicleName ? ` · ${selectedJob.vehicleName}` : ""}
                                        </p>

                                        <p className="mt-1 text-[10px] text-muted-foreground">
                                          {selectedJob.driverUserId
                                            ? selectedDriverPoint
                                              ? selectedDriver?.locationFresh
                                                ? "Ubicación en vivo"
                                                : "Mostrando última ubicación conocida"
                                              : "Sin ubicación disponible del conductor"
                                            : "Todavía sin conductor asignado"}
                                        </p>
                                      </div>

                                      {selectedJob.status === "published" && selectedJobFleet ? (
                                        <div className="mt-2.5 rounded-xl border border-cyan-500/20 bg-cyan-500/[0.035] px-3 py-2.5" aria-label="Disponibilidad de la flota para esta solicitud">
                                          <p className="text-[10px] font-semibold uppercase tracking-[0.1em] text-cyan-300">Disponibilidad de flota</p>
                                          <div className="mt-2 grid grid-cols-3 gap-2 text-center">
                                            <div><strong className="block text-base tabular-nums text-foreground">{selectedJobFleet.working}</strong><span className="text-[10px] text-muted-foreground">En trabajo</span></div>
                                            <div><strong className="block text-base tabular-nums text-foreground">{selectedJobFleet.sameCategory}</strong><span className="text-[10px] text-muted-foreground">Misma categoría</span></div>
                                            <div><strong className={`block text-base tabular-nums ${selectedJobFleet.fresh === 0 ? "text-amber-300" : "text-foreground"}`}>{selectedJobFleet.fresh}</strong><span className="text-[10px] text-muted-foreground">GPS reciente</span></div>
                                          </div>
                                          <p className="mt-2 text-[10px] text-muted-foreground">Misma categoría: disponibles sin servicio activo; el radar aplica requisitos adicionales.</p>
                                        </div>
                                      ) : null}

                                      <div className="mt-2.5 rounded-xl border border-cyan-500/20 bg-cyan-500/[0.035] px-3 py-2.5">
                                        <div className="flex items-center justify-between gap-2">
                                          <p className="text-[10px] font-semibold uppercase tracking-[0.1em] text-cyan-300">
                                            Conductores notificados
                                          </p>
                                          {jobRecipients.data ? (
                                            <span className="rounded-full border border-cyan-400/20 px-2 py-0.5 text-[10px] font-semibold text-cyan-200">
                                              {jobRecipients.data.length}
                                            </span>
                                          ) : null}
                                        </div>
                                        {jobRecipients.isError ? (
                                          <p className="mt-2 text-[11px] text-amber-300">No se pudo consultar el registro de notificaciones.</p>
                                        ) : jobRecipients.isPending ? (
                                          <p className="mt-2 text-[11px] text-muted-foreground">Consultando destinatarios…</p>
                                        ) : jobRecipients.data.length === 0 ? (
                                          <p className="mt-2 text-[11px] text-muted-foreground">Aún no hay notificaciones registradas para esta carrera.</p>
                                        ) : (
                                          <ul className="mt-2 max-h-44 space-y-1.5 overflow-y-auto pr-1">
                                            {jobRecipients.data.map((recipient) => (
                                              <li key={recipient.driverUserId} className="flex items-center justify-between gap-2 rounded-lg border border-white/10 bg-background/35 px-2.5 py-2">
                                                <span className="min-w-0 truncate text-[11px] font-medium text-foreground">
                                                  {recipient.driverDisplayName}
                                                  {selectedJob.driverUserId === recipient.driverUserId ? (
                                                    <strong className="ml-1.5 font-semibold text-emerald-300">(Aceptó)</strong>
                                                  ) : null}
                                                </span>
                                                <span className="shrink-0 text-[10px] font-medium text-cyan-200">
                                                  {recipient.isTestRecipient ? "Simulado" : recipient.deliveryStatus === "sent" ? "Despachada" : recipient.deliveryStatus === "failed" ? "Error" : recipient.deliveryStatus === "processing" ? "Procesando" : "En cola"}
                                                  {recipient.distanceKm != null ? " · " + recipient.distanceKm.toFixed(2) + " km" : ""}
                                                </span>
                                              </li>
                                            ))}
                                          </ul>
                                        )}
                                        {!jobRecipients.isError && jobRecipients.data ? (
                                          <div className="mt-2 flex flex-wrap gap-x-3 gap-y-1 text-[11px] text-muted-foreground">
                                            <span>Envíos: <strong className="text-foreground">{jobRecipients.data.reduce((sum, recipient) => sum + (recipient.isTestRecipient ? 0 : recipient.notificationCount), 0)}</strong></span>
                                            <span>Abiertos: <strong className="text-foreground">{jobRecipients.data.filter((recipient) => !recipient.isTestRecipient && recipient.firstOpenedAt != null).length}</strong></span>
                                          </div>
                                        ) : null}
                                        <p className="mt-2 text-[10px] leading-relaxed text-muted-foreground">
                                          «Despachada» indica procesamiento por el sistema push, no confirma recepción en el teléfono.
                                        </p>
                                      </div>

                                      {selectedPhase ? (
                                        <div className="mt-2.5 flex items-center gap-2 rounded-xl border border-white/10 bg-background/35 px-3 py-2">
                                          <Clock3 className="h-3.5 w-3.5 shrink-0 text-violet-300" />
                                          <span className="text-[11px] font-medium text-foreground">
                                            {selectedPhase}
                                          </span>
                                        </div>
                                      ) : null}

                                      <div className="mt-2.5 grid grid-cols-2 gap-2">
                                        <div className="rounded-xl border border-cyan-500/20 bg-cyan-500/[0.05] p-2.5">
                                          <p className="text-[9px] font-semibold uppercase tracking-[0.1em] text-orange-300">
                                            Chofer → cliente
                                          </p>

                                          <p className="mt-1 text-[11px] font-medium text-foreground">
                                            {selectedPickupRoute
                                              ? `${formatDistance(selectedPickupRoute.distanceKm)} · ${formatDuration(
                                                  selectedPickupRoute.durationSeconds,
                                                )}`
                                              : selectedJob.driverUserId
                                                ? "Pendiente de GPS"
                                                : "Pendiente de conductor"}
                                          </p>
                                        </div>

                                        <div className="rounded-xl border border-emerald-500/20 bg-emerald-500/[0.05] p-2.5">
                                          <p className="text-[9px] font-semibold uppercase tracking-[0.1em] text-yellow-300">
                                            Cliente → destino
                                          </p>

                                          <p className="mt-1 text-[11px] font-medium text-foreground">
                                            {selectedTripRoute
                                              ? `${formatDistance(selectedTripRoute.distanceKm)} · ${formatDuration(
                                                  selectedTripRoute.durationSeconds,
                                                )}`
                                              : `${formatDistance(selectedJob.estimatedDistanceKm)} · ${formatDuration(
                                                  selectedJob.routeDurationSeconds,
                                                )}`}
                                          </p>
                                        </div>
                                      </div>

                                      <div className="mt-3 grid grid-cols-2 gap-1.5">
                                        {customerWhatsApp ? (
                                          <AdminWhatsAppOpenChooser links={customerWhatsApp}
                                            driverName={customer?.displayName ?? "cliente"} inviteToGroup={false}
                                            buttonClassName="inline-flex min-h-9 items-center justify-center gap-2 rounded-md border border-border-default px-3 text-xs font-semibold text-emerald-300 hover:bg-emerald-500/10" />
                                        ) : (
                                          <Button size="sm" variant="outline" disabled>
                                            <MessageCircle className="mr-1.5 h-3.5 w-3.5" />WhatsApp
                                          </Button>
                                        )}

                                        <Button
                                          size="sm"
                                          variant="outline"
                                          disabled={!customerPhone}
                                          onClick={() => {
                                            if (customerPhone && navigator.clipboard) {
                                              void navigator.clipboard.writeText(customerPhone);
                                            }
                                          }}
                                        >
                                          <Copy className="mr-1.5 h-3.5 w-3.5" />
                                          Copiar
                                        </Button>

                                        <Button
                                          size="sm"
                                          variant="outline"
                                          disabled={
                                            !canViewCustomers || !selectedJob.customerId || !onOpenCustomer
                                          }
                                          onClick={() => {
                                            if (selectedJob.customerId) {
                                              setExpanded(false);
                                              onOpenCustomer?.(selectedJob.customerId);
                                            }
                                          }}
                                        >
                                          Cliente 360
                                        </Button>

                                        <Button
                                          size="sm"
                                          variant="outline"
                                          disabled={!onOpenJob}
                                          onClick={() => {
                                            setExpanded(false);
                                            onOpenJob?.(selectedJob.jobId);
                                          }}
                                        >
                                          Ver servicio
                                        </Button>
                                      </div>
                                    </section>
                                  ) : null}
                                </div>
                              );
                            })
                          ) : (
                            <p className="rounded-2xl border border-dashed border-border/55 p-4 text-sm text-muted-foreground">
                              No hay servicios activos ahora.
                            </p>
                          )}
                        </div>
                        {selectedJob?.status === "incident" ? (
                          <section className="rounded-[24px] border border-red-500/25 bg-red-500/[0.05] p-4">
                            <div className="flex items-center gap-2 text-red-300">
                              <AlertTriangle className="h-4 w-4" />
                              <h4 className="font-semibold">Incidencia activa</h4>
                            </div>
                            <p className="mt-2 text-xs leading-relaxed text-muted-foreground">
                              El servicio seleccionado tiene una incidencia sin resolver y permanece
                              visible en el centro de operaciones.
                            </p>
                          </section>
                        ) : null}
                      </div>
                    </section>
                  ) : null}
                  {agendaTab === "clients" ? (
                    <section
                      aria-label="Clientes de servicios activos"
                      className="flex min-h-0 flex-1 flex-col overflow-hidden"
                    >
                      <div className="flex shrink-0 items-center justify-between gap-2 border-b border-white/10 px-3 py-2.5">
                        <div className="flex items-center gap-2">
                          <UserRound className="h-4 w-4 text-emerald-300" />
                          <h4 className="text-xs font-semibold text-foreground">Clientes</h4>
                          <span className="rounded-full bg-emerald-400/10 px-2 py-0.5 text-[11px] font-bold tabular-nums text-emerald-200">
                            {customerJobs.length}
                          </span>
                        </div>
                        <button
                          type="button"
                          onClick={() => setAgendaTab(null)}
                          aria-label="Volver a la leyenda desde Clientes"
                          className="rounded-lg border border-white/10 px-2 py-1 text-[11px] text-slate-200 hover:bg-white/10"
                        >
                          Leyenda
                        </button>
                      </div>
                      <div className="min-h-0 flex-1 space-y-2 overflow-y-auto overscroll-contain p-3 [scrollbar-color:rgba(148,163,184,0.4)_transparent] [scrollbar-width:thin]">
                        <p className="text-[11px] text-slate-300">
                          Clientes vinculados a servicios activos, no directorio general.
                        </p>
                        {customerJobs.length ? (
                          customerJobs.map((job) => (
                            <div
                              key={job.customerId || job.jobId}
                              className="relative rounded-xl border border-white/15 bg-white/[0.035] p-3 transition-colors hover:border-emerald-400/35 hover:bg-white/[0.06]"
                            >
                              {canViewCustomers && job.customerId && onOpenCustomer ? (
                                <button
                                  type="button"
                                  aria-label={`Abrir ficha 360 de ${job.customerDisplayName || "Cliente"}`}
                                  onClick={() => {
                                    setExpanded(false);
                                    onOpenCustomer(job.customerId!);
                                  }}
                                  className="absolute inset-0 z-10 cursor-pointer rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400"
                                />
                              ) : null}
                              <div className="flex items-start gap-2">
                                <UserRound className="mt-0.5 h-4 w-4 shrink-0 text-emerald-300" />
                                <div className="min-w-0 flex-1">
                                  <p className="truncate text-sm font-semibold text-foreground">
                                    {job.customerDisplayName || "Cliente"}
                                  </p>
                                  <p className="mt-1 text-[11px] text-slate-300">
                                    {job.serviceCode} · {statusLabel(job.status)}
                                  </p>
                                  <p className="mt-1 line-clamp-2 text-[11px] text-slate-300">
                                    {job.originText} → {job.destinationText}
                                  </p>
                                </div>
                              </div>
                              <div className="relative z-20 mt-2 flex flex-wrap gap-2">
                                <button
                                  type="button"
                                  className="rounded-lg border border-cyan-400/25 px-2.5 py-1.5 text-xs font-semibold text-cyan-200 hover:bg-cyan-500/10"
                                  onClick={() => {
                                    setSelectedJobId(job.jobId);
                                    setCustomerDetailsJobId(job.jobId);
                                    setAgendaTab("services");
                                    focusJob(job);
                                  }}
                                >
                                  Ver servicio
                                </button>
                                <button
                                  type="button"
                                  className="rounded-lg border border-emerald-400/25 px-2.5 py-1.5 text-xs font-semibold text-emerald-200 enabled:hover:bg-emerald-500/10 disabled:cursor-not-allowed disabled:opacity-40"
                                  disabled={!canViewCustomers || !job.customerId || !onOpenCustomer}
                                  onClick={() => {
                                    if (job.customerId) {
                                      setExpanded(false);
                                      onOpenCustomer?.(job.customerId);
                                    }
                                  }}
                                >
                                  Cliente 360
                                </button>
                              </div>
                            </div>
                          ))
                        ) : (
                          <p className="rounded-xl border border-dashed border-white/15 p-4 text-xs text-slate-300">
                            No hay clientes vinculados a servicios activos.
                          </p>
                        )}
                      </div>
                    </section>
                  ) : null}
                </aside>
              ) : null}
              <nav
                aria-label="Pestañas laterales de la agenda"
                className="pointer-events-auto flex w-11 shrink-0 flex-col items-stretch gap-1 overflow-y-auto rounded-r-xl bg-slate-950/70 py-3 [scrollbar-width:none]"
              >
                {[
                  {
                    id: "drivers" as const,
                    title: "Conductores",
                    icon: <Users className="h-4 w-4" />,
                  },
                  {
                    id: "consistency" as const,
                    title: "Constantes",
                    icon: <Trophy className="h-4 w-4" />,
                  },
                  {
                    id: "services" as const,
                    title: "Servicios",
                    icon: <Route className="h-4 w-4" />,
                  },
                  {
                    id: "clients" as const,
                    title: "Clientes",
                    icon: <UserRound className="h-4 w-4" />,
                  },
                ].map((tab) => (
                  <button
                    key={tab.id}
                    type="button"
                    aria-pressed={panelOpen && agendaTab === tab.id}
                    aria-label={`Abrir ${tab.title} en la agenda`}
                    title={tab.title}
                    onClick={() => {
                      const current = agendaTab === tab.id && panelOpen;
                      setAgendaCollapsed(false);
                      setAgendaTab(current ? null : tab.id);
                    }}
                    className={`relative flex min-h-[76px] shrink-0 flex-col items-center justify-center gap-1 rounded-r-lg border border-l-0 px-1.5 py-2 text-slate-100 transition-colors ${panelOpen && agendaTab === tab.id ? "border-cyan-300/55 bg-cyan-800/80 text-white shadow-sm" : "border-white/15 bg-slate-800/95 hover:bg-slate-700"}`}
                  >
                    {tab.icon}
                    <span className="[writing-mode:vertical-rl] text-[11px] font-semibold tracking-[0.04em]">
                      {tab.title}
                    </span>
                    {tab.id === "services" && incidentCount > 0 ? (
                      <span
                        className="rounded-full bg-red-600 px-1.5 py-0.5 text-[10px] font-bold text-white"
                        aria-label={`${incidentCount} incidencias activas`}
                      >
                        {incidentCount}
                      </span>
                    ) : null}
                  </button>
                ))}
              </nav>
            </div>
          </div>
        </section>
      </div>
    </div>
  );
}
