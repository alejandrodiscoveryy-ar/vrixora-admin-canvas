import { createClient } from "https://esm.sh/@supabase/supabase-js@2.110.8";
import { gatewayClientIp } from "../_shared/gateway-client-ip.ts";
import { gatewayJson } from "../_shared/gateway-json.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};
const reply = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
type Point = { lat: number; lon: number };
type RouteWaypoint = Point & { label: string };
const MAX_WAYPOINTS = 20;

// Stop labels are optional for legacy clients, but coordinates must always be
// finite numeric values and the order must stay exactly as selected.
export function routeWaypoints(value: unknown): RouteWaypoint[] {
  if (value === undefined) return [];
  if (!Array.isArray(value) || value.length > MAX_WAYPOINTS) {
    throw Error("ROUTE_WAYPOINTS_INVALID");
  }
  return value.map((item) => {
    if (!item || typeof item.lat !== "number" || typeof item.lon !== "number" ||
        typeof item.label !== "string") throw Error("ROUTE_WAYPOINT_INVALID");
    const label = item.label.trim();
    if (!label || label.length > 240 || /[\r\n\u0000-\u001f]/.test(label)) {
      throw Error("ROUTE_WAYPOINT_INVALID");
    }
    return { ...point(item), label };
  });
}
function sameWaypoints(a: RouteWaypoint[], b: RouteWaypoint[]) {
  return a.length === b.length && a.every((p, i) =>
    p.lat === b[i].lat && p.lon === b[i].lon && p.label === b[i].label
  );
}
function requireWaypointCount(count: unknown, stops: RouteWaypoint[]) {
  if (count !== stops.length) throw Error("ROUTE_WAYPOINT_COUNT_MISMATCH");
}

const bytes = new TextEncoder();
export function point(value: any): Point {
  const lat = Number(value?.lat), lon = Number(value?.lon);
  if (
    !Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 ||
    Math.abs(lon) > 180
  ) throw Error("POINT_INVALID");
  return { lat, lon };
}
async function sign(value: string, secret: string) {
  const key = await crypto.subtle.importKey(
    "raw",
    bytes.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  return [
    ...new Uint8Array(
      await crypto.subtle.sign("HMAC", key, bytes.encode(value)),
    ),
  ].map((b) => b.toString(16).padStart(2, "0")).join("");
}
function sameSignature(a: string, b: string) {
  if (!/^[0-9a-f]{64}$/.test(a) || a.length !== b.length) return false;
  let result = 0;
  for (let i = 0; i < a.length; i++) {
    result |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return result === 0;
}
async function provider(path: string, params: URLSearchParams, token: string) {
  params.set("access_token", token);
  const response = await fetch(`https://api.mapbox.com/${path}?${params}`, {
    signal: AbortSignal.timeout(10000),
  });
  if (!response.ok) throw Error(`MAPBOX_UPSTREAM_${response.status}`);
  return response.json();
}
export async function directions(
  origin: Point, destination: Point, token: string, stops: RouteWaypoint[] = [],
) {
  const coordinates = [origin, ...stops, destination]
    .map((p) => `${p.lon},${p.lat}`).join(";");
  const path = `directions/v5/mapbox/driving/${coordinates}`;
  const result = await provider(
    path,
    new URLSearchParams({ geometries: "geojson", overview: "full" }),
    token,
  );
  return parseDirections(result);
}
export function parseDirections(result: any) {
  const route = result.routes?.[0];
  if (!route || !Array.isArray(route.geometry?.coordinates)) {
    throw Error("ROUTE_NOT_FOUND");
  }
  return {
    distance_km: route.distance / 1000,
    duration_seconds: Math.round(route.duration),
    route_points: route.geometry.coordinates.map((coordinate: number[]) => ({
      lat: coordinate[1],
      lon: coordinate[0],
    })),
  };
}
export async function routeToken(
  origin: Point,
  destination: Point,
  route: any,
  secret: string,
  stops: RouteWaypoint[] = [],
) {
  const now = Date.now();
  const payload = {
    version: stops.length ? 2 : 1,
    origin,
    destination,
    ...(stops.length ? { route_waypoints: stops } : {}),
    distance_km: route.distance_km,
    duration_seconds: route.duration_seconds,
    verified_at: now,
    expires_at: now + 900000,
  };
  // UTF-8 allows Spanish place labels. Version 1 stays byte-compatible.
  const value = btoa(String.fromCharCode(...bytes.encode(JSON.stringify(payload))));
  return `${value}.${await sign(value, secret)}`;
}
export async function verifiedRoute(
  token: unknown,
  origin: Point,
  destination: Point,
  secret: string,
  expectedStops: RouteWaypoint[] = [],
) {
  if (typeof token !== "string" || token.length > 32768) {
    throw Error("ROUTE_TOKEN_INVALID");
  }
  const parts = token.split(".");
  if (
    parts.length !== 2 || !sameSignature(parts[1], await sign(parts[0], secret))
  ) throw Error("ROUTE_TOKEN_INVALID");
  let payload: any;
  try {
    payload = JSON.parse(new TextDecoder().decode(
      Uint8Array.from(atob(parts[0]), (character) => character.charCodeAt(0)),
    ));
  } catch {
    throw Error("ROUTE_TOKEN_INVALID");
  }
  const from = point(payload.origin), to = point(payload.destination);
  if (
    ![1, 2].includes(payload.version) || !Number.isSafeInteger(payload.verified_at) ||
    payload.verified_at > Date.now() ||
    !Number.isSafeInteger(payload.expires_at) ||
    payload.expires_at <= Date.now() ||
    payload.expires_at !== payload.verified_at + 900000
  ) throw Error("ROUTE_TOKEN_EXPIRED");
  if (
    from.lat !== origin.lat || from.lon !== origin.lon ||
    to.lat !== destination.lat || to.lon !== destination.lon
  ) throw Error("ROUTE_TOKEN_POINTS_MISMATCH");
  if (
    !Number.isFinite(payload.distance_km) || payload.distance_km <= 0 ||
    payload.distance_km > 5000 || !Number.isFinite(payload.duration_seconds) ||
    payload.duration_seconds <= 0
  ) throw Error("ROUTE_TOKEN_INVALID");
  const stops = routeWaypoints(payload.route_waypoints);
  if ((payload.version === 2) !== (stops.length > 0) ||
      !sameWaypoints(stops, expectedStops)) {
    throw Error("ROUTE_TOKEN_WAYPOINTS_MISMATCH");
  }
  return { ...payload, route_waypoints: stops };
}

async function managedCredential(
  serviceClient: ReturnType<typeof createClient>,
  projectId: string,
  kind: "public" | "server",
) {
  try {
    const { data, error } = await serviceClient.rpc(
      "get_marketplace_map_provider_secret_service",
      {
        target_project_id: projectId,
        target_provider_code: "mapbox",
        target_secret_kind: kind,
      },
    );
    if (error) return null;
    return typeof data === "string" && data.trim() ? data.trim() : null;
  } catch {
    return null;
  }
}

async function resolveMapboxCredential(
  serviceClient: ReturnType<typeof createClient>,
  projectId: string,
) {
  const managedServer = await managedCredential(
    serviceClient,
    projectId,
    "server",
  );
  if (managedServer) return managedServer;

  const managedPublic = await managedCredential(
    serviceClient,
    projectId,
    "public",
  );
  if (managedPublic) return managedPublic;

  return Deno.env.get("MAPBOX_SERVER_TOKEN")?.trim() ||
    Deno.env.get("MAPBOX_PUBLIC_TOKEN")?.trim() ||
    null;
}

export async function handleRequest(request: Request): Promise<Response> {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: cors });
  }
  if (request.method !== "POST") {
    return reply({ error: "METHOD_NOT_ALLOWED" }, 405);
  }
  let requestOperation: string | null = null;
  try {
    const clientIp = gatewayClientIp(request.headers);
    const url = Deno.env.get("SUPABASE_URL"),
      key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const secret = Deno.env.get("MARKETPLACE_ROUTE_SIGNING_SECRET");
    const rateSecret = Deno.env.get("MARKETPLACE_RATE_LIMIT_SECRET");
    if (!url || !key || !secret || !rateSecret) {
      throw Error("MAP_GATEWAY_CONFIGURATION_MISSING");
    }
    const body = await gatewayJson(request), operation = body?.operation;
    requestOperation = typeof operation === "string" ? operation : null;
    if (
      ![
        "geocode",
        "reverse_geocode",
        "route_quote",
        "price_quote",
        "create_request",
        "driver_route",
        "customer_tracking_route",
      ].includes(operation)
    ) throw Error("MAP_OPERATION_INVALID");
    const db = createClient(url, key, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const projectSlug = Deno.env.get("MARKETPLACE_PROJECT_SLUG")?.trim() ||
      "tuktuk-control";
    const { data: project, error: projectError } = await db
      .from("projects")
      .select("id")
      .eq("slug", projectSlug)
      .maybeSingle();
    if (projectError || !project?.id) {
      throw Error("MAP_PROJECT_CONFIGURATION_MISSING");
    }
    const mapbox = await resolveMapboxCredential(db, project.id);
    if (!mapbox) throw Error("MAPBOX_CREDENTIAL_MISSING");
    const category =
      operation === "create_request" || operation === "route_quote" ||
        operation === "driver_route"
        ? "request"
        : "read";
    const identity = await sign(
      `${operation === "customer_tracking_route" ? "tracking-route" : category}:${clientIp}`,
      rateSecret,
    );
    const { error: limitError } = await db.rpc(
      "marketplace_customer_gateway_rate_limit",
      { target_operation: category, target_derived_identity: identity },
    );
    if (limitError) throw limitError;
    if (operation === "customer_tracking_route") {
      // Exact GPS and target come from the server, never from browser coordinates.
      if (projectSlug !== "tuktuk-control" ||
          typeof body.target_session_id !== "string" ||
          typeof body.target_session_token !== "string" ||
          typeof body.target_job_id !== "string") throw Error("AUTHENTICATION_REQUIRED");
      const { data: snapshot, error } = await db.rpc(
        "get_marketplace_customer_tracking_snapshot", {
          target_session_id: body.target_session_id,
          target_session_token: body.target_session_token,
          target_job_id: body.target_job_id,
        });
      if (error || !snapshot) throw Error("CUSTOMER_TRACKING_FORBIDDEN");
      const stage = snapshot.status === "in_progress" ? "destination" :
        ["accepted", "en_route"].includes(snapshot.status) ? "pickup" : null;
      const gps = snapshot.driver_location;
      const target = stage === "pickup" ? snapshot.route_origin : snapshot.route_destination;
      if (!stage || !gps || !target) return reply({ data: { stage, route_points: [] } });
      const age = Date.now() - Date.parse(String(gps.captured_at));
      if (!Number.isFinite(age) || age < -15000 || age > 60000 ||
          gps.accuracy_m == null || Number(gps.accuracy_m) < 0 || Number(gps.accuracy_m) > 50) {
        return reply({ data: { stage, route_points: [] } });
      }
      const origin = point({ lat: gps.latitude, lon: gps.longitude });
      const destination = point(target);
      const route = await directions(origin, destination, mapbox);
      return new Response(JSON.stringify({ data: { stage, ...route } }), {
        headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" },
      });
    }
    if (operation === "geocode") {
      const query = String(body.query ?? "").trim();
      if (query.length < 3 || query.length > 160) {
        throw Error("SEARCH_QUERY_INVALID");
      }
      const normalized = query.normalize("NFD").replace(/[\u0300-\u036f]/g, "")
        .toLowerCase().replace(/[^a-z0-9\s]/g, " ").replace(/\s+/g, " ").trim();
      const incoming = body.proximity;
      const nearLat = Number(incoming?.lat);
      const nearLon = Number(incoming?.lon);
      const inHavanaBox = Number.isFinite(nearLat) && Number.isFinite(nearLon) &&
        nearLat >= 22.7 && nearLat <= 23.35 && nearLon >= -82.75 && nearLon <= -81.95;
      const lat = inHavanaBox ? nearLat : 23.1136;
      const lon = inHavanaBox ? nearLon : -82.3666;
      // El catalogo es opcional durante despliegues escalonados: el servicio
      // anterior continua funcionando hasta que el esquema y los POI se activen.
      const [catalogResponse, mapboxResponse] = await Promise.allSettled([
        db.rpc("search_marketplace_havana_places", {
          target_query: normalized,
          target_lat: lat,
          target_lon: lon,
          target_limit: 12,
        }),
        provider(
          "search/geocode/v6/forward",
          new URLSearchParams({
            q: query,
            language: "es",
            country: "CU",
            limit: "8",
            bbox: "-82.75,22.7,-81.95,23.35",
            proximity: `${lon},${lat}`,
          }),
          mapbox,
        ),
      ]);
      const rawCatalog = catalogResponse.status === "fulfilled" &&
          !catalogResponse.value.error && Array.isArray(catalogResponse.value.data)
        ? catalogResponse.value.data : [];
      const osm = rawCatalog.map((item: any) => ({
        label: item.name,
        category: item.category,
        distance_km: item.distance_km,
        source: "openstreetmap",
        lat: Number(item.lat),
        lon: Number(item.lon),
      }));
      const features = mapboxResponse.status === "fulfilled"
        ? mapboxResponse.value.features ?? [] : [];
      const addresses = features.map((feature: any) => ({
        label: feature.properties?.full_address || feature.properties?.name || "Ubicación",
        category: "Dirección",
        source: "mapbox",
        lat: feature.geometry?.coordinates?.[1],
        lon: feature.geometry?.coordinates?.[0],
      }));
      if (mapboxResponse.status === "rejected" &&
          (catalogResponse.status === "rejected" || catalogResponse.value.error)) {
        throw Error("SEARCH_PROVIDERS_UNAVAILABLE");
      }
      const candidates = [...osm, ...addresses].filter((item: any) =>
        Number.isFinite(item.lat) && Number.isFinite(item.lon) &&
        item.lat >= 22.7 && item.lat <= 23.35 &&
        item.lon >= -82.75 && item.lon <= -81.95
      );
      const seen = new Set<string>();
      const unique = candidates.filter((item: any) => {
        const key = `${String(item.label).normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim()}:${Math.round(item.lat * 1000)}:${Math.round(item.lon * 1000)}`;
        if (seen.has(key)) return false;
        seen.add(key);
        return true;
      });
      return reply({ data: unique.slice(0, 14) });
    }
    if (operation === "reverse_geocode") {
      const selected = point(body.point);
      const result = await provider(
        "search/geocode/v6/reverse",
        new URLSearchParams({
          longitude: String(selected.lon),
          latitude: String(selected.lat),
          language: "es",
          limit: "1",
        }),
        mapbox,
      );
      const feature = result.features?.[0];
      const properties = feature?.properties ?? {};
      const label = properties.full_address ||
        [properties.name, properties.place_formatted].filter(Boolean).join(
          ", ",
        ) ||
        properties.name ||
        "Ubicación seleccionada";
      return reply({ data: { ...selected, label } });
    }
    if (operation === "driver_route") {
      const authorization = request.headers.get("authorization")?.trim() ?? "";

      const match = authorization.match(/^Bearer\s+(.+)$/i);

      if (!match) {
        throw Error("AUTHENTICATION_REQUIRED");
      }

      const {
        data: { user },
        error: authError,
      } = await db.auth.getUser(match[1]);

      if (authError || !user) {
        throw Error("AUTHENTICATION_REQUIRED");
      }

      const jobId = String(body.job_id ?? "").trim();
      const stage = String(body.stage ?? "").trim();

      if (
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
          .test(jobId)
      ) {
        throw Error("JOB_ID_INVALID");
      }

      if (!["pickup", "destination"].includes(stage)) {
        throw Error("DRIVER_ROUTE_STAGE_INVALID");
      }

      const callerApiKey = request.headers.get("apikey")?.trim() ?? "";

      if (!callerApiKey) {
        throw Error("AUTHENTICATION_REQUIRED");
      }

      const userDb = createClient(url, callerApiKey, {
        global: {
          headers: {
            Authorization: authorization,
          },
        },
        auth: {
          persistSession: false,
          autoRefreshToken: false,
        },
      });

      const { data: driverJobs, error: driverJobsError } = await userDb.rpc(
        "list_my_marketplace_jobs_with_details",
        {
          target_scope: "active",
          target_limit: 100,
        },
      );

      if (driverJobsError || !Array.isArray(driverJobs)) {
        throw Error("DRIVER_JOB_FORBIDDEN");
      }

      const job = driverJobs.find((item: any) =>
        String(item?.job_id ?? "") === jobId
      );

      if (!job) {
        throw Error("DRIVER_JOB_FORBIDDEN");
      }

      if (
        !["accepted", "en_route", "pickup", "in_progress"].includes(
          String(job.status),
        )
      ) {
        throw Error("JOB_NOT_ACTIVE");
      }

      let pickup: Point;
      let routeDestination: Point;

      try {
        pickup = point({
          lat: job.origin_lat,
          lon: job.origin_lon,
        });

        routeDestination = point({
          lat: job.destination_lat,
          lon: job.destination_lon,
        });
      } catch {
        throw Error("JOB_COORDINATES_MISSING");
      }

      let routeOrigin: Point;

      if (stage === "pickup") {
        try {
          routeOrigin = point(body.origin);
        } catch {
          throw Error("DRIVER_LOCATION_INVALID");
        }
      } else {
        routeOrigin = pickup;
      }

      const target = stage === "pickup" ? pickup : routeDestination;

      // The already authorized, assigned-only job details supply the planned
      // itinerary. Travel to pickup is always direct.
      const stops = stage === "destination"
        ? routeWaypoints(job.route_waypoints)
        : [];
      const route = await directions(
        routeOrigin,
        target,
        mapbox,
        stops,
      );

      return reply({
        data: route,
      });
    }

    const comfortCapable = body.comfort_client_capable === true;
    const { data: publishedRows, error: publishedError } = await db.rpc(
      comfortCapable ? "list_marketplace_published_modalities_v2" : "list_marketplace_published_modalities", { target_project_slug: projectSlug });
    if (publishedError || !Array.isArray(publishedRows)) {
      throw Error("MODALITY_CATALOG_UNAVAILABLE");
    }
    const allowed = (service: string, category: string) =>
      publishedRows.some((row: any) => row.service_code === service && row.vehicle_category_code === category);
    const serviceAllowed = (service: string) =>
      publishedRows.some((row: any) => row.service_code === service);
    const origin = point(body.origin), destination = point(body.destination);
    const requireWaypointReadiness = async () => {
      const { data, error } = await db.rpc("marketplace_route_waypoints_ready");
      if (error || data !== true) throw Error("ROUTE_WAYPOINTS_UNAVAILABLE");
    };
    if (operation === "route_quote" || operation === "price_quote") {
      const extras = body.pricing ?? {};
      const stops = routeWaypoints(extras.route_waypoints);
      if (extras.route_waypoints !== undefined) {
        requireWaypointCount(extras.stop_count, stops);
      }
      if (operation === "route_quote" && stops.length) await requireWaypointReadiness();
      const route = operation === "route_quote"
        ? await directions(origin, destination, mapbox, stops)
        : await verifiedRoute(body.route_token, origin, destination, secret, stops);
      const prices: Record<string, unknown> = {};
      const vehicleCategory = String(extras.vehicle_category_code ?? "").trim();
      const currentService = String(extras.service_code ?? "").trim();
      const wantsComfort = vehicleCategory === "comfort";
      const passengerCategories: string[] = [
        "motorcycle",
        "bicitaxi",
        "tricycle",
        "light_car",
      ];
      if (wantsComfort) {
        if (!comfortCapable) throw Error("COMFORT_CLIENT_VERSION_REQUIRED");
        if (extras.scheduled_for != null) throw Error("COMFORT_SCHEDULED_UNAVAILABLE");
        if (currentService !== "passenger" ||
            !allowed("passenger", "comfort")) throw Error("COMFORT_NOT_AVAILABLE");
      }
      // The compatible WebApp starts with an ordinary selected vehicle. Give
      // it the independent Confort comparison only when the catalogue allows
      // it; otherwise the card cannot appear until after an impossible tap.
      if (comfortCapable && currentService === "passenger" &&
          extras.scheduled_for == null && allowed("passenger", "comfort")) {
        passengerCategories.push("comfort");
      }
      const passengerByCategory: Record<string, unknown> = {};

      for (const categoryCode of passengerCategories) {
        if (!allowed("passenger", categoryCode)) continue;
        try {
          const { data, error } = await db.rpc(
            "preview_marketplace_customer_quote_v3",
            {
              target_service_code: "passenger",
              target_vehicle_category_code: categoryCode,
              target_passenger_count: extras.passenger_count ?? 1,
              target_distance_km: route.distance_km,
              target_stop_count: extras.stop_count ?? 0,
              target_destination_lat: destination.lat,
              target_destination_lon: destination.lon,
              target_scheduled_for: extras.scheduled_for ?? null,
            },
          );
          if (error) throw error;
          if (categoryCode === "comfort") {
            const amount = data?.recommended_price;
            if (data?.currency !== "CUP" ||
                data?.pricing_vehicle_category_code !== "comfort" ||
                data?.pricing_breakdown?.vehicle_category_code !== "comfort" ||
                (typeof amount !== "number" &&
                  (typeof amount !== "string" || !/^\d+(?:\.\d+)?$/.test(amount))) ||
                !Number.isFinite(Number(amount)) || Number(amount) <= 0) {
              throw Error("COMFORT_NOT_AVAILABLE");
            }
          }
          passengerByCategory[categoryCode] = data;
        } catch (error) {
          // The optional comparison must never break an ordinary quote if the
          // tier was revoked, capacity is insufficient or the tariff failed.
          // A selected Confort request must still fail closed.
          if (categoryCode === "comfort" && !wantsComfort) continue;
          throw error;
        }
      }

      prices.passenger_by_category = passengerByCategory;
      if (passengerCategories.includes(vehicleCategory as any) && allowed("passenger",vehicleCategory)) {
        prices.passenger = passengerByCategory[vehicleCategory];
      } else {
        prices.passenger = null;
      }

      const cargoCategories = ["light_car", "bicitaxi", "tricycle", "motorcycle", "van", "truck", "other"];
      for (const code of ["courier", "cargo"]) {
        if (!serviceAllowed(code)) { prices[code] = null; continue; }
        if (currentService === code) {
          if (!allowed(code, vehicleCategory)) { prices[code] = null; continue; }
          const { data, error } = await db.rpc("preview_marketplace_customer_quote_v3", {
            target_service_code: code,
            target_vehicle_category_code: vehicleCategory,
            target_passenger_count: null,
            target_distance_km: route.distance_km,
            target_stop_count: extras.stop_count ?? 0,
            target_destination_lat: destination.lat,
            target_destination_lon: destination.lon,
            target_scheduled_for: extras.scheduled_for ?? null,
          });
          if (error) throw error;
          prices[code] = data;
        } else if (!currentService && cargoCategories.every((category) => allowed(code, category))) {
          // Compatibilidad con webapps anteriores, solo si ninguna ficha esta oculta.
          const { data, error } = await db.rpc("preview_marketplace_customer_quote", {
            target_service_code: code,
            target_passenger_count: null,
            target_cargo_weight_kg: extras.cargo_weight_kg ?? null,
            target_cargo_volume_m3: extras.cargo_volume_m3 ?? null,
            target_distance_km: route.distance_km,
            target_stop_count: extras.stop_count ?? 0,
            target_load_help: extras.load_help === true,
            target_unload_help: extras.unload_help === true,
            target_urgent: extras.urgent === true,
          });
          if (error) throw error;
          prices[code] = data;
        } else {
          prices[code] = null;
        }
      }
      return reply({
        data: {
          ...route,
          route_points: "route_points" in route ? route.route_points : [],
          route_waypoints: stops,
          route_token: operation === "route_quote"
            ? await routeToken(origin, destination, route, secret, stops)
            : body.route_token,
          prices,
        },
      });
    }
    if (!body.params || typeof body.params !== "object") {
      throw Error("REQUEST_PARAMS_INVALID");
    }
    const stops = routeWaypoints(body.params.target_details?.route_waypoints);
    if (body.params.target_details?.route_waypoints !== undefined) {
      requireWaypointCount(body.params.target_details?.stop_count, stops);
    }
    const verified = await verifiedRoute(
      body.route_token,
      origin,
      destination,
      secret,
      stops,
    );
    if (stops.length) await requireWaypointReadiness();
    const params: Record<string, any> = {
      ...body.params,
      target_details: {
        ...(body.params.target_details ?? {}),
        estimated_distance_km: verified.distance_km,
        distance_source: "provider",
        route_provider: "mapbox",
        route_mode: "driving",
        route_duration_seconds: verified.duration_seconds,
        route_origin: origin,
        route_destination: destination,
        ...(verified.version === 2 ? {
          route_waypoints: verified.route_waypoints,
          stop_count: verified.route_waypoints.length,
        } : {}),
        route_verified_at: new Date(verified.verified_at).toISOString(),
      },
    };
    const serviceCode = String(params.target_service_code ?? "").trim();
    const vehicleCategory = String(params.target_vehicle_category_code ?? "").trim();
    let requestRpc = "create_marketplace_customer_request";
    if (vehicleCategory === "comfort") {
      if (!comfortCapable) throw Error("COMFORT_CLIENT_VERSION_REQUIRED");
      if (params.target_scheduled_for != null) throw Error("COMFORT_SCHEDULED_UNAVAILABLE");
      if (params.target_promo_code || params.target_ally_slug) throw Error("COMFORT_PROMO_UNAVAILABLE");
      if (serviceCode !== "passenger" || !allowed(serviceCode,vehicleCategory)) throw Error("COMFORT_NOT_AVAILABLE");
    }
    if (!serviceAllowed(serviceCode)) throw Error("MODALITY_NOT_PUBLISHED");
    if (serviceCode === "passenger") {
      if (!["motorcycle", "bicitaxi", "tricycle", "light_car", "comfort"].includes(vehicleCategory)) {
        throw Error("PASSENGER_VEHICLE_CATEGORY_REQUIRED");
      }
      if (!allowed(serviceCode, vehicleCategory)) throw Error("MODALITY_NOT_PUBLISHED");
      requestRpc = "create_marketplace_customer_request_v2";
    } else if (serviceCode === "cargo" || serviceCode === "courier") {
      if (vehicleCategory) {
        if (!allowed(serviceCode, vehicleCategory)) throw Error("MODALITY_NOT_PUBLISHED");
        requestRpc = "create_marketplace_customer_request_v2";
      } else {
        // Clientes antiguos sin categoria: bloquear si hay modalidades ocultas.
        const known = ["light_car", "bicitaxi", "tricycle", "motorcycle", "van", "truck", "other"];
        if (!known.every((category) => allowed(serviceCode, category))) {
          throw Error("VEHICLE_CATEGORY_REQUIRED");
        }
        delete params.target_vehicle_category_code;
      }
    }
    // Promo attribution is accepted only through the verified route / v2 path.
    // The SQL wrapper resolves the opaque code, checks category and service,
    // and atomically records attribution with existing request idempotency.
    const promoCode = params.target_promo_code;
    const allySlug = params.target_ally_slug;
    delete params.target_promo_code;
    delete params.target_ally_slug;
    if (promoCode != null && (typeof promoCode !== "string" || !/^[0-9a-f]{32}$/.test(promoCode))) {
      throw Error("PROMO_CODE_INVALID");
    }
    if (allySlug != null && (typeof allySlug !== "string" ||
      !/^[a-z0-9][a-z0-9-]{1,23}$/.test(allySlug) || allySlug.endsWith("-"))) {
      throw Error("ALLY_SLUG_INVALID");
    }
    if (requestRpc === "create_marketplace_customer_request_v2" && promoCode) {
      // Personal Impulsa profile wins if both campaign types appear.
      requestRpc = "create_marketplace_customer_request_promo_v1";
      params.target_promo_code = promoCode;
    } else if (requestRpc === "create_marketplace_customer_request_v2" && allySlug) {
      // Transactional wrapper: same verified price, session and idempotency as v2.
      requestRpc = "create_marketplace_customer_request_ally_v1";
      params.target_ally_slug = allySlug;
    }
    const { data, error } = await db.rpc(requestRpc, params);
    // PostgREST returns error objects, not always Error instances.
    // Preserve the existing V8 recovery envelope for this exact error only.
    // Do not create a job or bypass session authentication.
    if (error?.message === "CUSTOMER_SESSION_NOT_FOUND") {
      return reply({ error: "CUSTOMER_SESSION_NOT_FOUND" }, 200);
    }
    if (error) throw error;
    return reply({ data });
  } catch (error) {
    const message = error instanceof Error
      ? error.message
      : error && typeof error === "object" && "message" in error && typeof error.message === "string" && /^COMFORT_[A-Z_]+$/.test(error.message) ? error.message : "MAP_GATEWAY_FAILED";

    // TUKTUK Cliente V8: structured domain error for an unknown session.
    // The client rejects the JSON error, starts a NEW verified session,
    // and requires another explicit tap before any job can be created.
    // Keep all other operations and HTTP error statuses unchanged.
    if (requestOperation === "create_request" &&
        message === "CUSTOMER_SESSION_NOT_FOUND") {
      return reply({ error: message }, 200);
    }

    const status = message === "GATEWAY_CLIENT_IP_UNAVAILABLE"
      ? 503
      : message === "GATEWAY_REQUEST_TOO_LARGE"
      ? 413
      : message === "AUTHENTICATION_REQUIRED"
      ? 401
      : message === "DRIVER_JOB_FORBIDDEN" || message === "CUSTOMER_TRACKING_FORBIDDEN"
      ? 403
      : message === "JOB_NOT_ACTIVE"
      ? 409
      : message === "JOB_COORDINATES_MISSING" ||
          message === "DRIVER_LOCATION_INVALID"
      ? 422
      : 400;

    return reply({ error: message }, status);
  }
}

if (import.meta.main) Deno.serve(handleRequest);
