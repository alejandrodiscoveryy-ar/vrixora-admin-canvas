import { createClient } from "https://esm.sh/@supabase/supabase-js@2.110.8";
import { createSignedUrlsByPath } from "../_shared/create-signed-urls-batched.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const reply = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

type Capability = "map_visual" | "geocoding" | "routing";
type OperationalPointKind = "driver" | "customer" | "destination";
type OperationalPoint = {
  kind: OperationalPointKind;
  lat: number;
  lon: number;
};

type OperationalRouteSegment = "pickup" | "trip";

type OperationalRouteCandidate = {
  jobId: string;
  segment: OperationalRouteSegment;
  origin: { lat: number; lon: number };
  destination: { lat: number; lon: number };
};

type OperationalRouteRender = {
  jobId: string;
  segment: OperationalRouteSegment;
  polyline: string;
  distanceKm: number | null;
  durationSeconds: number | null;
};

function normalizeCapability(value: unknown): Capability {
  if (value === "map_visual" || value === "geocoding" || value === "routing") return value;
  throw new Error("MAP_CAPABILITY_INVALID");
}

async function getCredential(
  serviceClient: ReturnType<typeof createClient>,
  projectId: string,
  providerCode: string,
  kind: "public" | "server",
) {
  const { data, error } = await serviceClient.rpc("get_marketplace_map_provider_secret_service", {
    target_project_id: projectId,
    target_provider_code: providerCode,
    target_secret_kind: kind,
  });
  if (error) throw error;
  if (typeof data === "string" && data.trim()) return data.trim();
  return null;
}

async function recordHealth(
  serviceClient: ReturnType<typeof createClient>,
  args: {
    projectId: string;
    providerCode: string;
    capability: Capability;
    status: "ok" | "warning" | "error";
    httpStatus?: number | null;
    latencyMs?: number | null;
    errorCode?: string | null;
    checkedBy?: string | null;
    metadata?: Record<string, unknown>;
  },
) {
  const requestedCheckedAt = new Date().toISOString();

  const { data, error } = await serviceClient.rpc("record_marketplace_map_health_check_service", {
    target_project_id: args.projectId,
    target_provider_code: args.providerCode,
    target_capability: args.capability,
    target_status: args.status,
    target_http_status: args.httpStatus ?? null,
    target_latency_ms: args.latencyMs ?? null,
    target_error_code: args.errorCode ?? null,
    target_checked_by: args.checkedBy ?? null,
    target_metadata: args.metadata ?? {},
    target_checked_at: requestedCheckedAt,
  });

  if (error) throw error;
  return typeof data === "string" && data ? data : requestedCheckedAt;
}

async function testMapbox(capability: Capability, token: string) {
  let url: string;

  if (capability === "geocoding") {
    const params = new URLSearchParams({
      q: "Habana",
      country: "CU",
      language: "es",
      limit: "1",
      access_token: token,
    });
    url = `https://api.mapbox.com/search/geocode/v6/forward?${params}`;
  } else if (capability === "routing") {
    const params = new URLSearchParams({
      overview: "false",
      access_token: token,
    });
    url = `https://api.mapbox.com/directions/v5/mapbox/driving/-82.3666,23.1136;-82.3537,23.1367?${params}`;
  } else {
    url = `https://api.mapbox.com/styles/v1/mapbox/dark-v11/tiles/256/0/0/0?access_token=${encodeURIComponent(token)}`;
  }

  const started = performance.now();
  const response = await fetch(url, { signal: AbortSignal.timeout(10000) });
  const latencyMs = Math.round(performance.now() - started);

  return {
    ok: response.ok,
    httpStatus: response.status,
    latencyMs,
  };
}

function asRecord(value: unknown): Record<string, unknown> {
  return value && typeof value === "object" ? (value as Record<string, unknown>) : {};
}

function validCoordinate(value: unknown, min: number, max: number) {
  const parsed = Number(value);
  return Number.isFinite(parsed) && parsed >= min && parsed <= max ? parsed : null;
}

function operationalPointsFromData(value: unknown): OperationalPoint[] {
  const root = asRecord(value);
  const points: OperationalPoint[] = [];

  const drivers = Array.isArray(root.drivers) ? root.drivers : [];
  for (const item of drivers) {
    const row = asRecord(item);
    if (row.location_fresh !== true) continue;

    const lat = validCoordinate(row.latitude, -90, 90);
    const lon = validCoordinate(row.longitude, -180, 180);
    if (lat == null || lon == null) continue;

    points.push({ kind: "driver", lat, lon });
  }

  const jobs = Array.isArray(root.jobs) ? root.jobs : [];
  for (const item of jobs) {
    const row = asRecord(item);

    const originLat = validCoordinate(row.origin_lat, -90, 90);
    const originLon = validCoordinate(row.origin_lon, -180, 180);
    if (originLat != null && originLon != null) {
      points.push({ kind: "customer", lat: originLat, lon: originLon });
    }

    const destinationLat = validCoordinate(row.destination_lat, -90, 90);
    const destinationLon = validCoordinate(row.destination_lon, -180, 180);
    if (destinationLat != null && destinationLon != null) {
      points.push({
        kind: "destination",
        lat: destinationLat,
        lon: destinationLon,
      });
    }
  }

  return points.slice(0, 50);
}

function operationalRoutesFromData(
  value: unknown,
  routeJobId: string | null = null,
): OperationalRouteCandidate[] {
  const root = asRecord(value);
  const jobs = Array.isArray(root.jobs) ? root.jobs : [];
  const drivers = Array.isArray(root.drivers) ? root.drivers : [];
  const routes: OperationalRouteCandidate[] = [];
  const pickupStatuses = new Set(["accepted", "en_route", "pickup"]);

  for (const item of jobs) {
    const row = asRecord(item);
    const jobId = String(row.job_id ?? "");
    const status = String(row.status ?? "");
    const assignedDriverUserId = String(row.driver_user_id ?? "");
    const assignedVehicleId = String(row.vehicle_id ?? "");

    if (routeJobId && jobId !== routeJobId) continue;

    const originLat = validCoordinate(row.origin_lat, -90, 90);
    const originLon = validCoordinate(row.origin_lon, -180, 180);
    const destinationLat = validCoordinate(row.destination_lat, -90, 90);
    const destinationLon = validCoordinate(row.destination_lon, -180, 180);

    if (originLat == null || originLon == null) continue;

    if (pickupStatuses.has(status) && assignedDriverUserId) {
      const assignedDriver = drivers.map(asRecord).find((driver) => {
        if (String(driver.driver_user_id ?? "") !== assignedDriverUserId) {
          return false;
        }

        if (assignedVehicleId && String(driver.vehicle_id ?? "") !== assignedVehicleId) {
          return false;
        }

        return true;
      });

      if (assignedDriver) {
        const locationFresh = assignedDriver.location_fresh === true;

        const driverLat = validCoordinate(
          locationFresh ? assignedDriver.latitude : assignedDriver.last_latitude,
          -90,
          90,
        );

        const driverLon = validCoordinate(
          locationFresh ? assignedDriver.longitude : assignedDriver.last_longitude,
          -180,
          180,
        );

        if (driverLat != null && driverLon != null) {
          routes.push({
            jobId,
            segment: "pickup",
            origin: { lat: driverLat, lon: driverLon },
            destination: { lat: originLat, lon: originLon },
          });
        }
      }
    }

    if (destinationLat != null && destinationLon != null) {
      routes.push({
        jobId,
        segment: "trip",
        origin: { lat: originLat, lon: originLon },
        destination: {
          lat: destinationLat,
          lon: destinationLon,
        },
      });
    }
  }

  return routes.slice(0, routeJobId ? 2 : 16);
}

async function operationalRoutePolyline(
  route: OperationalRouteCandidate,
  token: string,
): Promise<OperationalRouteRender | null> {
  const params = new URLSearchParams({
    geometries: "polyline",
    overview: "full",
    alternatives: "false",
    steps: "false",
    access_token: token,
  });

  const url = `https://api.mapbox.com/directions/v5/mapbox/driving/${route.origin.lon},${route.origin.lat};${route.destination.lon},${route.destination.lat}?${params}`;

  const response = await fetch(url, { signal: AbortSignal.timeout(10000) });
  if (!response.ok) throw new Error(`UPSTREAM_HTTP_${response.status}`);

  const data = await response.json();
  const firstRoute = data?.routes?.[0];
  const geometry = firstRoute?.geometry;

  if (typeof geometry !== "string" || !geometry.trim()) return null;

  const distanceMeters = Number(firstRoute?.distance);
  const durationSeconds = Number(firstRoute?.duration);

  return {
    jobId: route.jobId,
    segment: route.segment,
    polyline: geometry.trim(),
    distanceKm: Number.isFinite(distanceMeters) ? distanceMeters / 1000 : null,
    durationSeconds: Number.isFinite(durationSeconds) ? Math.round(durationSeconds) : null,
  };
}
function toBase64(bytes: Uint8Array) {
  let binary = "";
  const chunkSize = 0x8000;

  for (let offset = 0; offset < bytes.length; offset += chunkSize) {
    const chunk = bytes.subarray(offset, Math.min(offset + chunkSize, bytes.length));
    binary += String.fromCharCode(...chunk);
  }

  return btoa(binary);
}

async function resolveOperationalMapCredential(
  serviceClient: ReturnType<typeof createClient>,
  projectId: string,
) {
  const managedPublic = await getCredential(serviceClient, projectId, "mapbox", "public");
  if (managedPublic) return managedPublic;

  const envPublic = Deno.env.get("MAPBOX_PUBLIC_TOKEN")?.trim() || null;
  if (envPublic) return envPublic;

  const managedServer = await getCredential(serviceClient, projectId, "mapbox", "server");
  if (managedServer) return managedServer;

  return Deno.env.get("MAPBOX_SERVER_TOKEN")?.trim() || null;
}

async function resolveOperationalPublicCredential(
  serviceClient: ReturnType<typeof createClient>,
  projectId: string,
) {
  const managedPublic = await getCredential(serviceClient, projectId, "mapbox", "public");
  if (managedPublic) return managedPublic;

  const envPublic = Deno.env.get("MAPBOX_PUBLIC_TOKEN")?.trim() || null;
  if (envPublic) return envPublic;

  return null;
}

async function resolveOperationalRoutingCredential(
  serviceClient: ReturnType<typeof createClient>,
  projectId: string,
) {
  const managedServer = await getCredential(serviceClient, projectId, "mapbox", "server");
  if (managedServer) return managedServer;

  const envServer = Deno.env.get("MAPBOX_SERVER_TOKEN")?.trim() || null;
  if (envServer) return envServer;

  const managedPublic = await getCredential(serviceClient, projectId, "mapbox", "public");
  if (managedPublic) return managedPublic;

  return Deno.env.get("MAPBOX_PUBLIC_TOKEN")?.trim() || null;
}

async function operationalStaticMap(
  serviceClient: ReturnType<typeof createClient>,
  projectId: string,
  points: OperationalPoint[],
  routes: OperationalRouteCandidate[],
  showRoutes: boolean,
  mapStyle: string,
) {
  const token = await resolveOperationalMapCredential(serviceClient, projectId);
  if (!token) throw new Error("MAPBOX_CREDENTIAL_MISSING");

  const color = {
    driver: "f97316",
    customer: "22c55e",
    destination: "22d3ee",
  } satisfies Record<OperationalPointKind, string>;

  const pointOverlays = points.map(
    (point) => `pin-s+${color[point.kind]}(${point.lon.toFixed(6)},${point.lat.toFixed(6)})`,
  );

  const routeOverlays: string[] = [];
  const renderedRoutes: OperationalRouteRender[] = [];

  if (showRoutes && routes.length) {
    const routingToken = await resolveOperationalRoutingCredential(serviceClient, projectId);

    if (routingToken) {
      const results = await Promise.all(
        routes.map(async (route) => {
          try {
            return await operationalRoutePolyline(route, routingToken);
          } catch {
            return null;
          }
        }),
      );

      for (const result of results) {
        if (!result) continue;

        // Static fallback uses the same travel/approach colors as the vector map.
        const routeColor = result.segment === "pickup" ? "28C7FF" : "FFD54A";
        const routeOverlay = `path-3+${routeColor}-0.95(${encodeURIComponent(result.polyline)})`;
        const candidate = [...routeOverlays, routeOverlay, ...pointOverlays].join(",");

        if (candidate.length > 6500) break;

        routeOverlays.push(routeOverlay);
        renderedRoutes.push(result);
      }
    }
  }

  const overlay = [...routeOverlays, ...pointOverlays].join(",");
  const camera = overlay ? `${overlay}/auto` : "-82.3666,23.1136,11";
  const params = new URLSearchParams({ access_token: token });
  if (overlay) {
    params.set("padding", "60");
  }

  const url = `https://api.mapbox.com/styles/v1/${mapStyle}/static/${camera}/1100x660?${params}`;

  const started = performance.now();
  const response = await fetch(url, { signal: AbortSignal.timeout(12000) });
  const latencyMs = Math.round(performance.now() - started);

  if (!response.ok) {
    throw new Error(`UPSTREAM_HTTP_${response.status}`);
  }

  const bytes = new Uint8Array(await response.arrayBuffer());
  const contentType = response.headers.get("content-type") || "image/png";

  try {
    await serviceClient.rpc("record_marketplace_map_usage_event", {
      target_project_id: projectId,
      target_provider_code: "mapbox",
      target_capability: "map_visual",
      target_operation: "operational_static_map",
      target_units: 1,
      target_success: true,
      target_fallback_used: false,
      target_latency_ms: latencyMs,
      target_error_code: null,
      target_correlation_id: null,
      target_metadata: {
        source: "marketplace-map-admin-gateway",
        points: points.length,
        routes: routeOverlays.length,
        show_routes: showRoutes,
        map_style: mapStyle,
      },
    });

    if (routeOverlays.length) {
      await serviceClient.rpc("record_marketplace_map_usage_event", {
        target_project_id: projectId,
        target_provider_code: "mapbox",
        target_capability: "routing",
        target_operation: "operational_route_overlay",
        target_units: routeOverlays.length,
        target_success: true,
        target_fallback_used: false,
        target_latency_ms: null,
        target_error_code: null,
        target_correlation_id: null,
        target_metadata: {
          source: "marketplace-map-admin-gateway",
          routes: routeOverlays.length,
        },
      });
    }
  } catch {
    // El mapa no falla por un problema secundario de telemetria.
  }

  return {
    dataUrl: `data:${contentType};base64,${toBase64(bytes)}`,
    routeCount: routeOverlays.length,
    renderedRoutes,
  };
}
Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (request.method !== "POST") return reply({ ok: false, error: "METHOD_NOT_ALLOWED" }, 405);

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

    if (!supabaseUrl || !anonKey || !serviceRoleKey) {
      throw new Error("MAP_ADMIN_CONFIGURATION_MISSING");
    }

    const authorization = request.headers.get("Authorization") ?? "";
    if (!authorization.startsWith("Bearer ")) throw new Error("AUTH_REQUIRED");

    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authorization } },
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const serviceClient = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const body = await request.json();
    const operation = String(body?.operation ?? "");

    if (
      ![
        "test_provider",
        "operational_static_map",
        "operational_map_config",
        "operational_route_geometry",
        "operational_driver_avatars",
        "driver_directory_media",
        "driver_document_signed_url",
        "test_lab_create_v3",
        "care_route_verify_v1",
        "care_route_verify_v2",
        "care_scheduled_route_verify_v1",
        "care_open_scheduled_route_verify_v1",
      ].includes(operation)
    ) {
      throw new Error("MAP_ADMIN_OPERATION_INVALID");
    }

    const delegatedRequestId = body?.delegated_request_id;
    const delegatedReference = body?.delegated_authorization_reference;
    const delegated = delegatedRequestId != null || delegatedReference != null;
    if (delegated && (!["care_route_verify_v2","care_scheduled_route_verify_v1"].includes(operation)
      || typeof delegatedRequestId !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(delegatedRequestId)
      || typeof delegatedReference !== "string" || delegatedReference.trim().length < 5 || delegatedReference.length > 240))
      throw new Error("DELEGATED_ROUTE_ARGUMENTS_INVALID");

    const projectId = String(body?.project_id ?? "").trim();
    if (!/^[0-9a-f-]{36}$/i.test(projectId)) throw new Error("PROJECT_ID_INVALID");

    if (operation === "driver_document_signed_url") {
      const driverUserId = String(body?.driver_user_id ?? "").trim();
      const assetId = String(body?.asset_id ?? "").trim();
      if (!/^[0-9a-f-]{36}$/i.test(driverUserId) || !/^[0-9a-f-]{36}$/i.test(assetId)) {
        throw new Error("DRIVER_DOCUMENT_INPUT_INVALID");
      }
      // Authenticated RPC enforces marketplace.manage on the project. No arbitrary paths from clients.
      const { data: management, error: managementError } = await userClient.rpc(
        "admin_get_marketplace_driver_management_v1",
        { target_project_id: projectId, target_driver_user_id: driverUserId },
      );
      if (managementError) throw managementError;
      const assetList = Array.isArray(asRecord(management).document_assets)
        ? (asRecord(management).document_assets as Array<Record<string, unknown>>)
        : [];
      const permitted = assetList.some((item) => String(item.id ?? "") === assetId);
      if (!permitted) throw new Error("DRIVER_DOCUMENT_NOT_AUTHORIZED");
      const { data: asset, error: assetError } = await serviceClient
        .from("media_assets")
        .select("id,owner_user_id,project_id,asset_kind,storage_bucket,storage_path,status")
        .eq("id", assetId)
        .eq("project_id", projectId)
        .eq("owner_user_id", driverUserId)
        .eq("status", "available")
        .single();
      if (assetError || !asset) throw new Error("DRIVER_DOCUMENT_NOT_FOUND");
      const bucket = String(asset.storage_bucket);
      const kind = String(asset.asset_kind);
      if (
        kind === "identity_front" || kind === "identity_back"
          ? bucket !== "marketplace-identity"
          : !(["driver_photo", "vehicle_photo"].includes(kind) && bucket === "marketplace-media")
      ) {
        throw new Error("DRIVER_DOCUMENT_KIND_INVALID");
      }
      const { data: signed, error: signError } = await serviceClient.storage
        .from(bucket)
        .createSignedUrl(asset.storage_path, 90);
      if (signError || !signed?.signedUrl) throw new Error("DRIVER_DOCUMENT_SIGN_FAILED");
      const { error: auditError } = await userClient.rpc(
        "admin_log_marketplace_driver_document_access_v1",
        {
          target_project_id: projectId,
          target_driver_user_id: driverUserId,
          target_asset_id: assetId,
        },
      );
      if (auditError) throw auditError;
      return reply({ ok: true, data: { signed_url: signed.signedUrl, expires_in_seconds: 90 } });
    }
    if (operation === "driver_directory_media") {
      const requested = body?.driver_user_ids;
      if (!Array.isArray(requested) || requested.length === 0 || requested.length > 25) {
        throw new Error("DRIVER_MEDIA_REQUEST_INVALID");
      }
      const driverIds = Array.from(
        new Set(requested.map((id: unknown) => String(id ?? "").trim())),
      );
      if (driverIds.some((id) => !/^[0-9a-f-]{36}$/i.test(id))) {
        throw new Error("DRIVER_MEDIA_ID_INVALID");
      }

      // Finance lists can retain wallets for accounts without a driver profile.
      // For portraits only, the permission-checked RPC may safely return the
      // matching project drivers; omitted IDs never receive media or signed URLs.
      const portraitsOnly = body?.portraits_only === true;
      // Never trust arbitrary client-supplied asset paths or use the service role before the check.
      const { data: mediaRows, error: mediaError } = await userClient.rpc("admin_get_marketplace_driver_media_batch_v1", {
        target_project_id: projectId, target_driver_user_ids: driverIds, include_vehicles: !portraitsOnly,
      });
      if (mediaError) throw mediaError;
      const details = (Array.isArray(mediaRows) ? mediaRows : []).map((item: unknown) => {
        const root = asRecord(item);
        return {
          driverUserId: String(root.driver_user_id),
          driver: asRecord(root.driver),
          account: asRecord(root.account),
          vehicles: (Array.isArray(root.vehicles) ? root.vehicles : []).map((entry: unknown) => asRecord(entry)),
        };
      });
      if (details.some((entry) => !driverIds.includes(entry.driverUserId)) ||
          (!portraitsOnly && details.length !== driverIds.length)) {
        throw new Error("MARKETPLACE_DRIVER_NOT_FOUND");
      }

      const mediaIds = Array.from(
        new Set(
          details.flatMap((entry) =>
            [
              entry.driver.photo_asset_id,
              ...entry.vehicles.map((vehicle) => vehicle.main_photo_asset_id),
            ].filter((id): id is string => typeof id === "string" && /^[0-9a-f-]{36}$/i.test(id)),
          ),
        ),
      );
      let assets: Array<{ id: string; storage_bucket: string; storage_path: string }> = [];
      if (mediaIds.length) {
        const { data, error } = await serviceClient
          .from("media_assets")
          .select("id,storage_bucket,storage_path")
          .eq("project_id", projectId)
          .eq("status", "available")
          .eq("storage_bucket", "marketplace-media")
          .in("id", mediaIds);
        if (error) throw error;
        assets = data ?? [];
      }

      const signedByPath = await createSignedUrlsByPath(
        serviceClient.storage.from("marketplace-media"),
        assets.map((asset) => asset.storage_path),
        900,
      );
      const signedById = new Map(
        assets.map((asset) => [asset.id, signedByPath.get(asset.storage_path) ?? null]),
      );
      const drivers = details.map((entry) => {
        const uploaded = signedById.get(String(entry.driver.photo_asset_id ?? "")) ?? null;
        const google =
          typeof entry.account.avatar_url === "string" && entry.account.avatar_url.trim()
            ? entry.account.avatar_url.trim()
            : null;
        return {
          driver_user_id: entry.driverUserId,
          avatar_url: uploaded ?? google,
          google_avatar_url: google,
          avatar_source: uploaded ? "driver_photo" : google ? "google" : null,
          vehicles: entry.vehicles.map((vehicle) => {
            const assetId = String(vehicle.main_photo_asset_id ?? "");
            const photoUrl = signedById.get(assetId) ?? null;
            return {
              vehicle_id: String(vehicle.id ?? ""),
              photo_url: photoUrl,
              // Keep ID bound to the exact permission-checked signed image.
              photo_asset_id: photoUrl ? assetId : null,
            };
          }),
        };
      });
      const payload = { drivers, expires_at: new Date(Date.now() + 900_000).toISOString() };
      return reply({ ...payload, data: payload });
    }
    if (operation === "operational_driver_avatars") {
      // Both RPCs explicitly require marketplace.view for target_project_id.
      // driver_profiles intentionally denies direct SELECT to service_role:
      // never bypass its permission model to load profile photos.
      const { data: operationalData, error: operationalError } = await userClient.rpc(
        "admin_get_marketplace_operational_map",
        { target_project_id: projectId },
      );
      if (operationalError) throw operationalError;

      const operationalRoot = asRecord(operationalData);
      const operationalDrivers = Array.isArray(operationalRoot.drivers)
        ? operationalRoot.drivers
        : [];

      // The history tab can include drivers not currently present on the
      // operational map. Include their authorised IDs so they get photos too.
      const { data: consistencyData, error: consistencyError } = await userClient.rpc(
        "admin_get_marketplace_driver_consistency",
        { target_project_id: projectId, target_days: 30 },
      );
      const historyRoot = asRecord(consistencyData);
      const historicalDrivers = !consistencyError && Array.isArray(historyRoot.items)
        ? historyRoot.items
        : [];
      const driverIds = Array.from(new Set(
        [...operationalDrivers, ...historicalDrivers]
          .map((item) => String(asRecord(item).driver_user_id ?? ""))
          .filter((value) => /^[0-9a-f-]{36}$/i.test(value)),
      ));

      if (!driverIds.length) {
        const payload = {
          drivers: [],
          expires_at: new Date(Date.now() + 15 * 60 * 1000).toISOString(),
        };
        return reply({ ...payload, data: payload });
      }

      // Retrieve only portrait metadata in permission-checked batches, never full Driver 360 records.
      const driverDetails: Array<{
        driverUserId: string;
        account: Record<string, unknown>;
        driver: Record<string, unknown>;
      }> = [];
      for (let offset = 0; offset < driverIds.length; offset += 24) {
        const { data: mediaRows, error: mediaError } = await userClient.rpc("admin_get_marketplace_driver_media_batch_v1", {
          target_project_id: projectId, target_driver_user_ids: driverIds.slice(offset, offset + 24), include_vehicles: false,
        });
        if (mediaError) throw mediaError;
        for (const item of Array.isArray(mediaRows) ? mediaRows : []) {
          const root = asRecord(item);
          driverDetails.push({ driverUserId: String(root.driver_user_id), account: asRecord(root.account), driver: asRecord(root.driver) });
        }
      }

      const photoAssetIds = Array.from(
        new Set(
          driverDetails
            .map((item) => String(item.driver.photo_asset_id ?? ""))
            .filter((value) => /^[0-9a-f-]{36}$/i.test(value)),
        ),
      );

      let mediaAssets: Array<{ id: string; storage_bucket: string; storage_path: string }> = [];
      if (photoAssetIds.length) {
        const { data, error } = await serviceClient
          .from("media_assets")
          .select("id,storage_bucket,storage_path")
          .eq("project_id", projectId)
          .eq("status", "available")
          .eq("storage_bucket", "marketplace-media")
          .in("id", photoAssetIds);
        if (error) throw error;
        mediaAssets = data ?? [];
      }

      const detailByUserId = new Map(driverDetails.map((item) => [item.driverUserId, item]));
      const assetById = new Map(mediaAssets.map((row) => [String(row.id), row]));
      const signedByPath = await createSignedUrlsByPath(
        serviceClient.storage.from("marketplace-media"),
        mediaAssets.map((asset) => asset.storage_path),
        900,
      );

      const drivers = driverIds.map((driverUserId) => {
        const detail = detailByUserId.get(driverUserId);
        const photoAssetId = String(detail?.driver.photo_asset_id ?? "");
        const asset = assetById.get(photoAssetId);
        const uploadedPhotoUrl = asset?.storage_bucket === "marketplace-media"
          ? signedByPath.get(asset.storage_path) ?? null
          : null;

        const googleAvatar =
          typeof detail?.account.avatar_url === "string" && detail.account.avatar_url.trim()
            ? detail.account.avatar_url.trim()
            : null;

        return {
          driver_user_id: driverUserId,
          avatar_url: uploadedPhotoUrl ?? googleAvatar,
          google_avatar_url: googleAvatar,
          avatar_source: uploadedPhotoUrl ? "driver_photo" : googleAvatar ? "google" : null,
        };
      });
      const payload = {
        drivers,
        expires_at: new Date(Date.now() + 15 * 60 * 1000).toISOString(),
      };
      return reply({ ...payload, data: payload });
    }

    if (operation === "operational_map_config") {
      const { error: operationalError } = await userClient.rpc(
        "admin_get_marketplace_operational_map",
        { target_project_id: projectId },
      );
      if (operationalError) throw operationalError;

      const { data: mapSettings, error: mapSettingsError } = await userClient.rpc(
        "admin_get_marketplace_map_settings",
        { target_project_id: projectId },
      );
      if (mapSettingsError) throw mapSettingsError;

      const mapVisualSetting = Array.isArray(mapSettings?.settings)
        ? mapSettings.settings.find((item: any) => item?.capability === "map_visual")
        : null;

      const configuredStyle = String(mapVisualSetting?.config?.style ?? "")
        .trim()
        .replace(/^mapbox:\/\/styles\//, "");

      const mapStyle = /^[A-Za-z0-9_-]+\/[A-Za-z0-9_-]+$/.test(configuredStyle)
        ? configuredStyle
        : "mapbox/dark-v11";

      const publicToken = await resolveOperationalPublicCredential(serviceClient, projectId);
      if (!publicToken) throw new Error("MAP_PUBLIC_CREDENTIAL_MISSING");
      if (!publicToken.startsWith("pk.")) {
        throw new Error("MAP_PUBLIC_CREDENTIAL_UNSAFE");
      }

      const payload = {
        access_token: publicToken,
        map_style: mapStyle,
        generated_at: new Date().toISOString(),
      };

      return reply({ ...payload, data: payload });
    }

    if (operation === "operational_route_geometry") {
      const { data: operationalData, error: operationalError } = await userClient.rpc(
        "admin_get_marketplace_operational_map",
        { target_project_id: projectId },
      );
      if (operationalError) throw operationalError;

      const routeJobId = String(body?.route_job_id ?? "").trim();
      if (routeJobId && !/^[0-9a-f-]{36}$/i.test(routeJobId)) {
        throw new Error("ROUTE_JOB_ID_INVALID");
      }

      const routeCandidates = operationalRoutesFromData(operationalData, routeJobId || null);
      if (routeJobId && routeCandidates.length === 0) {
        throw new Error("ROUTE_JOB_NOT_FOUND");
      }

      const routingToken = await resolveOperationalRoutingCredential(serviceClient, projectId);
      if (!routingToken) throw new Error("MAPBOX_ROUTING_CREDENTIAL_MISSING");

      const results = await Promise.all(
        routeCandidates.map(async (route) => {
          try {
            return await operationalRoutePolyline(route, routingToken);
          } catch {
            return null;
          }
        }),
      );

      const renderedRoutes = results.filter(
        (route): route is OperationalRouteRender => route != null,
      );

      try {
        if (renderedRoutes.length) {
          await serviceClient.rpc("record_marketplace_map_usage_event", {
            target_project_id: projectId,
            target_provider_code: "mapbox",
            target_capability: "routing",
            target_operation: "operational_route_geometry",
            target_units: renderedRoutes.length,
            target_success: true,
            target_fallback_used: false,
            target_latency_ms: null,
            target_error_code: null,
            target_correlation_id: null,
            target_metadata: {
              source: "marketplace-map-admin-gateway",
              routes: renderedRoutes.length,
            },
          });
        }
      } catch {
        // La respuesta operativa no falla por un problema secundario de telemetria.
      }

      const payload = {
        routes: renderedRoutes.map((route) => ({
          job_id: route.jobId,
          segment: route.segment,
          polyline: route.polyline,
          distance_km: route.distanceKm,
          duration_seconds: route.durationSeconds,
        })),
        generated_at: new Date().toISOString(),
      };

      return reply({ ...payload, data: payload });
    }


    if (operation === "care_open_scheduled_route_verify_v1") {
      const { data: authData, error: authError } = await userClient.auth.getUser();
      if (authError || !authData?.user?.id) throw new Error("CARE_AUTH_REQUIRED");
      const { data: ready, error: readyError } = await userClient.rpc(
        "admin_marketplace_open_scheduled_ready", { p_project_id: projectId },
      );
      if (readyError || ready !== true) throw new Error("OPEN_SCHEDULED_DISABLED");

      const readPoint = (raw: unknown) => {
        const row = asRecord(raw);
        const label = typeof row.label === "string" ? row.label.trim() : "";
        const lat = typeof row.lat === "number" ? row.lat : NaN;
        const lon = typeof row.lon === "number" ? row.lon : NaN;
        if (!label || label.length > 240 || !Number.isFinite(lat) || !Number.isFinite(lon)
          || lat < 18 || lat > 24.5 || lon < -85.5 || lon > -73)
          throw new Error("OPEN_SCHEDULED_ROUTE_INVALID");
        return { lat, lon, label };
      };
      const origin = readPoint(body?.origin);
      const destination = readPoint(body?.destination);
      if (!Array.isArray(body?.waypoints) || body.waypoints.length > 20)
        throw new Error("OPEN_SCHEDULED_ROUTE_INVALID");
      const stops = body.waypoints.map(readPoint);
      const points = [origin, ...stops, destination];
      if (origin.lat === destination.lat && origin.lon === destination.lon
        || points.some((point, index) => index > 0
          && point.lat === points[index-1].lat && point.lon === points[index-1].lon))
        throw new Error("OPEN_SCHEDULED_ROUTE_INVALID");
      const pickup = typeof body?.pickup_at === "string" ? body.pickup_at : "";
      const pickupMs = Date.parse(pickup);
      const passengers = Number(body?.passenger_count);
      const category = String(body?.vehicle_code ?? "");
      if (!Number.isFinite(pickupMs) || pickupMs <= Date.now() + 120_000
        || pickupMs > Date.now() + 180*86400_000
        || !Number.isInteger(passengers) || passengers < 1 || passengers > 8
        || !["motorcycle","bicitaxi","tricycle","light_car"].includes(category))
        throw new Error("OPEN_SCHEDULED_FIELDS_INVALID");
      const credential = await resolveOperationalRoutingCredential(serviceClient, projectId);
      if (!credential) throw new Error("MAPBOX_ROUTING_CREDENTIAL_MISSING");
      const coords = points.map(point => point.lon + "," + point.lat).join(";");
      const params = new URLSearchParams({ overview:"false", steps:"false", access_token:credential });
      const upstream = await fetch(
        `https://api.mapbox.com/directions/v5/mapbox/driving/${coords}?${params}`,
        { signal: AbortSignal.timeout(10000) },
      );
      if (!upstream.ok) throw new Error("OPEN_SCHEDULED_ROUTE_PROVIDER_UNAVAILABLE");
      const route = (await upstream.json())?.routes?.[0];
      const meters = Math.round(Number(route?.distance));
      const seconds = Math.round(Number(route?.duration));
      if (!Number.isSafeInteger(meters) || meters < 1 || meters > 500000
        || !Number.isSafeInteger(seconds) || seconds < 1 || seconds > 86400)
        throw new Error("OPEN_SCHEDULED_ROUTE_INVALID");
      const { data: proof, error: proofError } = await serviceClient.rpc(
        "service_record_marketplace_open_scheduled_route", {
          p_project_id:projectId,p_actor:authData.user.id,p_pickup_at:new Date(pickupMs).toISOString(),
          p_vehicle_code:category,p_passenger_count:passengers,p_origin:origin,p_destination:destination,
          p_waypoints:stops,p_distance_m:meters,p_duration_seconds:seconds,
        },
      );
      if (proofError || !proof?.route_proof_id) throw proofError ?? new Error("OPEN_SCHEDULED_ROUTE_PROOF_FAILED");
      return reply({ data: proof });
    }

    if (operation === "care_scheduled_route_verify_v1") {
      const reservationId = String(body?.reservation_id ?? "");
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(reservationId))
        throw new Error("SCHEDULED_ASSIGNMENT_ID_INVALID");

      const { data: actor, error: authError } = await userClient.auth.getUser();
      if (authError || !actor?.user?.id) throw new Error("CARE_AUTH_REQUIRED");

      // Read the immutable saved geometry through the caller's permissions.
      // Do not accept caller-provided points, distance, duration, or fare.
      const { data: points, error: routeError } = delegated
        ? await userClient.rpc("vrixora_delegated_transport_call_v1", {
          p_project: projectId, p_action: "reservation-proof-points", p_request: delegatedRequestId,
          p_args: { p_reservation_id: reservationId }, p_authorization_ref: delegatedReference,
        })
        : await userClient.rpc("admin_marketplace_scheduled_route_points",
          { p_project_id: projectId, p_reservation_id: reservationId });
      if (routeError || !points) throw routeError ?? new Error("SCHEDULED_ROUTE_NOT_FOUND");
      if (points.verified_route_id)
        return reply({ data: { verified_route_id: points.verified_route_id } });

      const origin = points.origin_lng + "," + points.origin_lat;
      const destination = points.destination_lng + "," + points.destination_lat;
      const credential = await resolveOperationalRoutingCredential(serviceClient, projectId);
      if (!credential) throw new Error("MAPBOX_ROUTING_CREDENTIAL_MISSING");

      const params = new URLSearchParams({
        overview: "false", steps: "false", access_token: credential,
      });
      const upstream = await fetch(
        `https://api.mapbox.com/directions/v5/mapbox/driving/${origin};${destination}?${params}`,
        { signal: AbortSignal.timeout(10000) },
      );
      if (!upstream.ok) throw new Error("SCHEDULED_ROUTE_PROVIDER_UNAVAILABLE");
      const source = (await upstream.json())?.routes?.[0];
      const meters = Math.round(Number(source?.distance));
      const seconds = Math.round(Number(source?.duration));
      if (!Number.isSafeInteger(meters) || meters < 1 || meters > 500000 ||
          !Number.isSafeInteger(seconds) || seconds < 1 || seconds > 86400)
        throw new Error("SCHEDULED_ROUTE_PROVIDER_INVALID");

      // Service-only receipt, for later atomic acceptance. No quote call.
      const { data: proof, error: proofError } = await serviceClient.rpc(
        delegated ? "service_record_vrixora_delegated_scheduled_route_v1" : "service_record_marketplace_scheduled_route",
        {
          p_project_id: projectId, p_reservation_id: reservationId,
          p_actor: actor.user.id, ...(delegated ? { p_request_id: delegatedRequestId } : {}),
          p_origin_lat: points.origin_lat,
          p_origin_lng: points.origin_lng, p_destination_lat: points.destination_lat,
          p_destination_lng: points.destination_lng, p_distance_m: meters,
          p_duration_seconds: seconds,
        },
      );
      if (proofError || typeof proof !== "string")
        throw proofError ?? new Error("SCHEDULED_ROUTE_PROOF_STORE_FAILED");
      return reply({ data: { verified_route_id: proof } });
    }

    if (operation === "care_route_verify_v1" || operation === "care_route_verify_v2") {
      const careV2 = operation === "care_route_verify_v2";
      const { data: authData, error: authError } =
        await userClient.auth.getUser();

      if (authError || !authData?.user?.id)
        throw new Error("CARE_AUTH_REQUIRED");

      if (!delegated) {
        const { data: allowed, error: permissionError } = await userClient.rpc(
          "admin_assert_marketplace_care_publish_access", { target_project_id: projectId },
        );
        if (permissionError || allowed !== true) throw new Error("CARE_PERMISSION_DENIED");
        if (careV2) {
          const { data: ready, error: readinessError } = await userClient.rpc(
            "admin_marketplace_care_attested_confirmation_ready", { target_project_id: projectId },
          );
          if (readinessError || ready !== true) throw new Error("CARE_IMMEDIATE_V2_DISABLED");
        }
      }

      const readPoint = (raw: any) => {
        const lat = Number(raw?.lat);
        const lon = Number(raw?.lon);
        if (!Number.isFinite(lat) || !Number.isFinite(lon) ||
            lat < 18 || lat > 24.5 ||
            lon < -85.5 || lon > -73)
          throw new Error("CARE_COORDINATES_INVALID");
        return { lat, lon };
      };

      const origin = readPoint(body?.target_origin_point);
      const destination = readPoint(body?.target_destination_point);

      if (origin.lat === destination.lat &&
          origin.lon === destination.lon)
        throw new Error("CARE_ROUTE_INVALID");

      const serviceCode =
        String(body?.target_service_code ?? "").trim();
      const vehicleCode =
        String(body?.target_vehicle_category_code ?? "").trim();

      const comfort = vehicleCode === "comfort";
      if (!["passenger","courier","cargo"].includes(serviceCode) ||
          (!["motorcycle","bicitaxi","tricycle","light_car"].includes(vehicleCode)
            && !(comfort && careV2 && serviceCode === "passenger")))
        throw new Error("CARE_SERVICE_INVALID");

      const requestedPassengers = body?.target_passenger_count;
      if (careV2 && ((serviceCode === "passenger" &&
        (typeof requestedPassengers !== "number" || !Number.isInteger(requestedPassengers) || requestedPassengers < 1 || requestedPassengers > 64)) ||
        (serviceCode !== "passenger" && requestedPassengers != null)))
        throw new Error("CARE_PASSENGER_COUNT_INVALID");
      const passengers = serviceCode === "passenger" ? (careV2 ? requestedPassengers as number : 1) : null;
      if (delegated) {
        if (!careV2 || serviceCode !== "passenger" || comfort
          || !["motorcycle","bicitaxi","tricycle","light_car"].includes(vehicleCode))
          throw new Error("DELEGATED_CARE_MODALITY_UNAVAILABLE");
        // The ticket is scoped to this authenticated actor, exact route and
        // short expiry. Its insert guard rechecks grant/revocation after Mapbox.
        const { data: ticket, error: ticketError } = await userClient.rpc(
          "vrixora_delegated_transport_call_v1", {
            p_project: projectId, p_action: "care-proof-ticket", p_request: delegatedRequestId,
            p_args: {target_origin_point:origin,target_destination_point:destination,target_vehicle_category_code:vehicleCode,target_passenger_count:passengers},
            p_authorization_ref: delegatedReference,
          }
        );
        if (ticketError || ticket?.proof_ticket !== delegatedRequestId) throw new Error("DELEGATED_CARE_TICKET_DENIED");
      }
      if (comfort) {
        const { data: settings, error: settingsError } = await userClient.rpc(
          "admin_get_marketplace_comfort_settings", { target_project_id: projectId },
        );
        const { data: modalities, error: catalogError } = await userClient.rpc(
          "list_marketplace_published_modalities_v2", { target_project_slug: "tuktuk-control" },
        );
        if (settingsError || catalogError || settings?.enabled !== true || settings?.ready !== true
            || settings?.runtime_certified !== true || settings?.tariff_active !== true
            || !Number.isInteger(settings?.eligible_count) || settings.eligible_count <= 0
            || !Array.isArray(modalities) || !modalities.some((row: any) =>
              row?.service_code === "passenger" && row?.vehicle_category_code === "comfort"))
          throw new Error("CARE_COMFORT_UNAVAILABLE");
      }
      const cargoWeight = serviceCode === "cargo"
        ? Number(body?.target_cargo_weight_kg) : null;

      if (serviceCode === "cargo" &&
          (!Number.isFinite(cargoWeight) ||
           cargoWeight! <= 0 || cargoWeight! > 10000))
        throw new Error("CARE_CARGO_WEIGHT_INVALID");

      const mapbox =
        await resolveOperationalRoutingCredential(
          serviceClient, projectId
        );

      if (!mapbox)
        throw new Error("MAPBOX_ROUTING_CREDENTIAL_MISSING");

      const coords =
        `${origin.lon},${origin.lat};${destination.lon},${destination.lat}`;

      const params = new URLSearchParams({
        geometries: "geojson",
        overview: "false",
        steps: "false",
        access_token: mapbox,
      });

      const upstream = await fetch(
        `https://api.mapbox.com/directions/v5/mapbox/driving/${coords}?${params}`,
        { signal: AbortSignal.timeout(10000) },
      );

      if (!upstream.ok)
        throw new Error(`CARE_MAPBOX_HTTP_${upstream.status}`);

      const routeData = await upstream.json();
      const first = routeData?.routes?.[0];

      const km = Number(first?.distance) / 1000;
      const duration = Math.round(Number(first?.duration));

      if (!Number.isFinite(km) || km <= 0 || km > 500 ||
          !Number.isFinite(duration) ||
          duration <= 0 || duration > 86400)
        throw new Error("CARE_ROUTE_NOT_FOUND");

      const { data: quoted, error: quoteError } =
        await serviceClient.rpc(
          "preview_marketplace_customer_quote_v3",
          {
            target_service_code: serviceCode,
            target_vehicle_category_code: vehicleCode,
            target_passenger_count: passengers,
            target_distance_km: km,
            target_stop_count: 0,
            target_destination_lat: destination.lat,
            target_destination_lon: destination.lon,
            target_scheduled_for: null,
          }
        );

      if (quoteError) throw quoteError;

      if (comfort && (quoted?.currency !== "CUP"
          || quoted?.pricing_vehicle_category_code !== "comfort"
          || quoted?.pricing_breakdown?.vehicle_category_code !== "comfort"))
        throw new Error("CARE_COMFORT_PRICE_MISMATCH");
      const price = Number(quoted?.recommended_price);

      if (!Number.isFinite(price) || price <= 0 || price > 100000)
        throw new Error("CARE_PRICE_UNAVAILABLE");

      const { data: stored, error: storeError } = await serviceClient
        .from("marketplace_admin_care_verified_routes")
        .insert({
          project_id: projectId,
          actor_user_id: authData.user.id,
          service_code: serviceCode,
          vehicle_category_code: vehicleCode,
          origin_point: origin,
          destination_point: destination,
          distance_km: km,
          duration_seconds: duration,
          recommended_price: price,
          cargo_weight_kg: cargoWeight,
          ...(careV2 ? { care_immediate_v2: true, passenger_count: passengers } : {}),
          ...(delegated ? { delegated_request_id: delegatedRequestId } : {}),
        })
        .select("id")
        .single();

      if (storeError || !stored?.id)
        throw storeError ??
          new Error("CARE_ROUTE_PROOF_STORE_FAILED");

      return reply({
        data: {
          verified_route_id: stored.id,
          distance_km: km,
          duration_seconds: duration,
          recommended_price: price,
          ...(careV2 ? { passenger_count: passengers, care_immediate_v2: true } : {}),
          ...(comfort ? { vehicle_category_code: "comfort", currency: "CUP" } : {}),
        },
      });
    }

    if (operation === "test_lab_create_v3") {
      // Reutilizamos exactamente el gateway administrativo autenticado; nada se publica
      // antes de verificar Mapbox y el RPC transaccional del laboratorio.
      const { data: audience, error: audienceError } = await userClient.rpc(
        "admin_get_marketplace_test_audience",
        { target_project_id: projectId },
      );
      if (audienceError) throw audienceError;
      const requested = body?.target_driver_user_ids;
      if (!Array.isArray(requested) || requested.length < 1 || requested.length > 30) {
        throw new Error("TEST_LAB_V3_RECIPIENTS_INVALID");
      }
      const drivers = Array.from(new Set(requested.map((v: unknown) => String(v ?? "").trim())));
      const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
      if (drivers.some((v) => !uuidPattern.test(v)))
        throw new Error("TEST_LAB_V3_DRIVER_ID_INVALID");
      const authorizedIds = new Set(
        (Array.isArray(audience) ? audience : []).map((row: any) =>
          String(row?.driver_user_id ?? ""),
        ),
      );
      if (drivers.some((v) => !authorizedIds.has(v)))
        throw new Error("TEST_LAB_V3_RECIPIENT_UNAUTHORIZED");

      const point = (raw: any) => {
        const lat = Number(raw?.lat),
          lon = Number(raw?.lon);
        if (
          !Number.isFinite(lat) ||
          !Number.isFinite(lon) ||
          lat < 18 ||
          lat > 24.5 ||
          lon < -85.5 ||
          lon > -73
        ) {
          throw new Error("TEST_LAB_V3_COORDINATES_INVALID");
        }
        return { lat, lon };
      };
      const origin = point(body?.target_origin_point);
      const destination = point(body?.target_destination_point);
      const serviceCode = String(body?.target_service_code ?? "");
      const vehicleCategory = String(body?.target_vehicle_category_code ?? "").trim() || null;
      const originText = String(body?.target_origin_text ?? "").trim();
      const destinationText = String(body?.target_destination_text ?? "").trim();
      const priceMode = String(body?.target_price_mode ?? "auto");
      const expectedPrice = Number(body?.target_expected_price);
      const key = String(body?.target_idempotency_key ?? "");
      if (
        !uuidPattern.test(key) ||
        !["passenger", "cargo", "courier", "tourism"].includes(serviceCode) ||
        !["auto", "manual"].includes(priceMode) ||
        !originText ||
        !destinationText ||
        originText.length > 180 ||
        destinationText.length > 180 ||
        !Number.isFinite(expectedPrice) ||
        expectedPrice <= 0 ||
        expectedPrice > 100000 ||
        (origin.lat === destination.lat && origin.lon === destination.lon)
      ) {
        throw new Error("TEST_LAB_V3_INPUT_INVALID");
      }
      const mapbox = await resolveOperationalRoutingCredential(serviceClient, projectId);
      if (!mapbox) throw new Error("MAPBOX_ROUTING_CREDENTIAL_MISSING");
      const coords = `${origin.lon},${origin.lat};${destination.lon},${destination.lat}`;
      const params = new URLSearchParams({
        geometries: "geojson",
        overview: "full",
        steps: "false",
        access_token: mapbox,
      });
      const upstream = await fetch(
        `https://api.mapbox.com/directions/v5/mapbox/driving/${coords}?${params}`,
        { signal: AbortSignal.timeout(10000) },
      );
      if (!upstream.ok) throw new Error(`TEST_LAB_MAPBOX_HTTP_${upstream.status}`);
      const data = await upstream.json();
      const first = data?.routes?.[0];
      const distanceKm = Number(first?.distance) / 1000;
      const durationSeconds = Math.round(Number(first?.duration));
      if (
        !Number.isFinite(distanceKm) ||
        distanceKm <= 0 ||
        distanceKm > 5000 ||
        !Number.isFinite(durationSeconds) ||
        durationSeconds <= 0
      ) {
        throw new Error("TEST_LAB_V3_NO_VALID_ROUTE");
      }
      const { data: created, error: createError } = await userClient.rpc(
        "admin_create_marketplace_test_job_v3",
        {
          target_project_id: projectId,
          target_idempotency_key: key,
          target_driver_user_ids: drivers,
          target_service_code: serviceCode,
          target_vehicle_category_code: vehicleCategory,
          target_origin_text: originText,
          target_destination_text: destinationText,
          target_origin_point: origin,
          target_destination_point: destination,
          target_distance_km: distanceKm,
          target_route_duration_seconds: durationSeconds,
          target_price_mode: priceMode,
          target_expected_price: expectedPrice,
          target_notes: typeof body?.target_notes === "string" ? body.target_notes : null,
          target_force_wallet_commission: body?.target_force_wallet_commission === true,
        },
      );
      if (createError) throw createError;
      const payload = {
        ...asRecord(created),
        mapbox_distance_km: distanceKm,
        mapbox_duration_seconds: durationSeconds,
      };
      return reply({ ...payload, data: payload });
    }

    if (operation === "operational_static_map") {
      const { data: operationalData, error: operationalError } = await userClient.rpc(
        "admin_get_marketplace_operational_map",
        { target_project_id: projectId },
      );

      if (operationalError) throw operationalError;

      const { data: mapSettings, error: mapSettingsError } = await userClient.rpc(
        "admin_get_marketplace_map_settings",
        { target_project_id: projectId },
      );
      if (mapSettingsError) throw mapSettingsError;

      const mapVisualSetting = Array.isArray(mapSettings?.settings)
        ? mapSettings.settings.find((item: any) => item?.capability === "map_visual")
        : null;

      const configuredStyle = String(mapVisualSetting?.config?.style ?? "")
        .trim()
        .replace(/^mapbox:\/\/styles\//, "");

      const mapStyle = /^[A-Za-z0-9_-]+\/[A-Za-z0-9_-]+$/.test(configuredStyle)
        ? configuredStyle
        : "mapbox/dark-v11";

      const routeJobId = String(body?.route_job_id ?? "").trim();

      if (routeJobId && !/^[0-9a-f-]{36}$/i.test(routeJobId)) {
        throw new Error("ROUTE_JOB_ID_INVALID");
      }

      const showRoutes = body?.show_routes !== false;
      const routeCandidates = operationalRoutesFromData(operationalData, routeJobId || null);

      if (routeJobId && routeCandidates.length === 0) {
        throw new Error("ROUTE_JOB_NOT_FOUND");
      }

      const points = operationalPointsFromData(operationalData);
      const rendered = await operationalStaticMap(
        serviceClient,
        projectId,
        points,
        showRoutes ? routeCandidates : [],
        showRoutes,
        mapStyle,
      );

      const selectedRoute = routeJobId
        ? (rendered.renderedRoutes.find(
            (route) => route.jobId === routeJobId && route.segment === "trip",
          ) ??
          rendered.renderedRoutes.find((route) => route.jobId === routeJobId) ??
          null)
        : null;

      const payload = {
        data_url: rendered.dataUrl,
        point_count: points.length,
        route_count: rendered.routeCount,
        map_style: mapStyle,
        route_job_id: selectedRoute?.jobId ?? null,
        route_distance_km: selectedRoute?.distanceKm ?? null,
        route_duration_seconds: selectedRoute?.durationSeconds ?? null,
        generated_at: new Date().toISOString(),
      };

      return reply({ ...payload, data: payload });
    }
    const providerCode = String(body?.provider_code ?? "").trim();
    const capability = normalizeCapability(body?.capability);

    if (!/^[a-z][a-z0-9_]*$/.test(providerCode)) {
      throw new Error("MAP_PROVIDER_CODE_INVALID");
    }

    const { data: settings, error: settingsError } = await userClient.rpc(
      "admin_get_marketplace_map_settings",
      { target_project_id: projectId },
    );
    if (settingsError) throw settingsError;
    if (settings?.can_manage !== true) throw new Error("ACCESS_DENIED");

    const provider = Array.isArray(settings?.providers)
      ? settings.providers.find((item: any) => item?.code === providerCode)
      : null;

    if (!provider) throw new Error("MAP_PROVIDER_NOT_FOUND");
    if (provider.integrated !== true) throw new Error("MAP_PROVIDER_NOT_INTEGRATED");
    if (providerCode !== "mapbox") throw new Error("MAP_PROVIDER_ADAPTER_NOT_IMPLEMENTED");

    const { data: authData } = await userClient.auth.getUser();
    const checkedBy = authData?.user?.id ?? null;

    let credential: string | null = null;
    let credentialSource = "none";

    if (capability === "map_visual") {
      credential = await getCredential(serviceClient, projectId, providerCode, "public");
      if (credential) {
        credentialSource = "vault_public";
      } else {
        credential = Deno.env.get("MAPBOX_PUBLIC_TOKEN")?.trim() || null;
        if (credential) credentialSource = "edge_env_public";
      }
    } else {
      credential = await getCredential(serviceClient, projectId, providerCode, "server");
      if (credential) {
        credentialSource = "vault_server";
      } else {
        credential = Deno.env.get("MAPBOX_SERVER_TOKEN")?.trim() || null;
        if (credential) credentialSource = "edge_env_server";
      }
    }

    if (!credential) {
      const connection = Array.isArray(settings?.connections)
        ? settings.connections.find((item: any) => item?.provider_code === providerCode)
        : null;
      const errorCode =
        capability === "map_visual" && connection?.public_credential_mode === "client_build"
          ? "MAP_PUBLIC_CREDENTIAL_CLIENT_BUILD_UNTESTABLE"
          : capability === "map_visual"
            ? "MAP_PUBLIC_CREDENTIAL_NOT_MANAGED"
            : "MAP_SERVER_CREDENTIAL_MISSING";

      const checkedAt = await recordHealth(serviceClient, {
        projectId,
        providerCode,
        capability,
        status: "warning",
        errorCode,
        checkedBy,
        metadata: {
          credential_source: "none",
          configured_mode:
            capability === "map_visual"
              ? (connection?.public_credential_mode ?? "none")
              : (connection?.server_credential_mode ?? "none"),
        },
      });

      const payload = {
        ok: false,
        provider_code: providerCode,
        capability,
        status: "warning",
        error_code: errorCode,
        checked_at: checkedAt,
      };

      return reply({ ...payload, data: payload });
    }

    const result = await testMapbox(capability, credential);
    const status = result.ok ? "ok" : "error";
    const errorCode = result.ok ? null : `UPSTREAM_HTTP_${result.httpStatus}`;

    const checkedAt = await recordHealth(serviceClient, {
      projectId,
      providerCode,
      capability,
      status,
      httpStatus: result.httpStatus,
      latencyMs: result.latencyMs,
      errorCode,
      checkedBy,
      metadata: { credential_source: credentialSource },
    });

    await serviceClient.rpc("record_marketplace_map_usage_event", {
      target_project_id: projectId,
      target_provider_code: providerCode,
      target_capability: capability,
      target_operation: "health_check_" + capability,
      target_units: 1,
      target_success: result.ok,
      target_fallback_used: false,
      target_latency_ms: result.latencyMs,
      target_error_code: errorCode,
      target_correlation_id: null,
      target_metadata: { source: "marketplace-map-admin-gateway" },
    });

    const payload = {
      ok: result.ok,
      provider_code: providerCode,
      capability,
      status,
      http_status: result.httpStatus,
      latency_ms: result.latencyMs,
      error_code: errorCode,
      checked_at: checkedAt,
    };

    return reply({ ...payload, data: payload }, result.ok ? 200 : 502);
  } catch (error) {
    const message = error instanceof Error ? error.message : "MAP_ADMIN_FAILED";
    const status =
      message === "AUTH_REQUIRED" || message === "ACCESS_DENIED"
        ? 403
        : message.includes("INVALID") ||
            message.includes("NOT_FOUND") ||
            message.includes("NOT_INTEGRATED")
          ? 400
          : 500;
    return reply({ ok: false, error: message }, status);
  }
});
