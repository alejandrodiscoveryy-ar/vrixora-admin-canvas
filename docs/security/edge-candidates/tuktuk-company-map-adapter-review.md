# Empresas map adapter — isolated source candidate (not deployed)

This is a fail-closed **source-only** boundary. The files live under docs/security and cannot
be discovered as Supabase Edge Functions. No production clients, credentials, geocoder calls,
route calls, database migration, driver assignment, job, payment or notification are invoked.
The handler defaults disabled. Tests inject only synthetic addresses/points/provider responses.

## Existing infrastructure mapping

* Authentication: current Supabase Auth server `auth.getUser(jwt)`, confirmed email, non-anonymous.
  Route input uses a JWT-context client (not service role), calling
  `tuktuk_company_route_input(p_company,p_order,p_plan)`. Existing candidate SQL verifies
  membership and original immutable draft actor. Company users get no Admin map permission.
* Project: compare returned project UUID with the existing `projects.slug=tuktuk-control`
  configuration before provider lookup. Resolve only enabled Mapbox route and geocode settings
  for that exact project. Use existing `get_marketplace_map_provider_secret_service` with
  project UUID, provider mapbox, kind server. Unlike customer gateway's legacy fallbacks,
  fail closed without managed server credential; no public token fallback.
* Fixed provider endpoints match marketplace-map-gateway: Mapbox geocode v6 forward (Spanish,
  CU, Havana bbox, max 8 candidates) and directions v5 mapbox/driving (GeoJSON, full, no alternatives).
  Provider port cannot choose any host from user input; no redirects or retries; response cap 2 MB.
* Existing rate RPC is `marketplace_customer_gateway_rate_limit(target_operation,target_derived_identity)`
  with categories read/request and HMAC via existing MARKETPLACE_RATE_LIMIT_SECRET. For Companies,
  bind trusted authenticated user plus company/project identity and enforce all three durable
  budgets; do not rely on browser IP/XFF or process-local counters. The `reserveQuota` port must
  atomically reserve each operation (one plan admission + one before each upstream call), with no
  refund after upstream error. **Not yet wired:** existing rate function's shared-project
  consumption semantics and atomic multi-scope hard budget have to be demonstrated. A simple
  client-side count or new per-tenant quota that bypasses global limits is insufficient.
* **No extra cost:** Mapbox permanent geocode entitlement is essential when persisting
  coordinates/labels. The current public search gateway does not demonstrate permanent storage
  entitlement. `persistedGeocodeAuthorized` / `existingBudgetAuthorized` must reflect verified
  existing contractual entitlement and hard no-incremental-spend budget, not permissive booleans.
  Do not buy a new Mapbox service, turn on billed permanent geocoding, or call real provider
  during this candidate. If existing license/budget cannot support permanent exact address results,
  stop and use an approved already-licensed alternative after separate verification.
* Exact-only initial pilot: provider full address must match normalized stored address and
  have exact confidence + address feature + in-bbox point. If provider gives multiple matches,
  approximate address, unknown street or ambiguous Havana address, stop with generic error.
  Future operator-assisted selection needs opaque server-stored scoped candidate IDs; direct
  browser coordinates never establish provenance. This conservative exact policy will reject
  common Havana addresses until real staging provider response formats are verified.
* Service RPCs record geocodes, ask the SQL-generated exact route bundle, and record route proof.
  The handler rechecks full unique parcel coverage, exact saved coordinates, snapped waypoints
  within 300m and leg/geometry limits before proof write. SQL still enforces final capacity,
  windows, expiry and immutable route order. `capacityReference` must return only an existing
  active compatible vehicle's private capacity record without assignment/reservation or customer
  disclosure; SQL checks compatibility and physical dimensions, not actual assignment availability.
* Request caps: 1024 bytes, 20 parcels, 8 routes, 21 stops each, 5000 geometry points per route,
  29 provider calls max (deduplicated address cache), serial calls, 10 seconds/call and 45 seconds
  total. All ports must honor AbortSignal. Auth SDK getUser may not cancel its internal request;
  deadline still prevents continuation. Rate/cost reservation is consumed, even on failure.
  No browser CORS or public endpoint until an audited deployment config exists.
* Response is only proof_id; separate member-scoped proof-view RPC displays sanitized geometry.
  No raw provider data, addresses, secret credentials, private capacity reference, financial
  details, or caller-authorized route proof. Verified quote and acceptance SQL are separate.

## Activation blockers (explicit)

1. Audit current map settings and provider capabilities against actual existing schema (read-only),
   exact project and managed server credential. No token reading/output in client.
2. Establish existing permanent-storage entitlement and no incremental cost, durable actor/company/
   project quota, bounded upstream response and timeout behavior; fail closed if unproven.
3. Wire and test actual production-equivalent Auth/RPC and capacity lookup in disposable/staging
   (new paid infrastructure not authorized). No live records or operational actions in tests.
4. Confirm realistic Havana exact address provider output through authorized staging; add opaque
   scoped ambiguity resolution if needed. Verified route candidate currently orders known parcels
   within existing lots, not proof of global optimal clustering; no actual assignments.
5. Verify PostgreSQL 17 and genuine provider legs/geometry behavior, auth revocation and quota
   under concurrency; only then seek activation per parent safety gate. No migrations or deployments
   are included in this PR.

Synthetic tests: `node --test docs/security/edge-candidates/tuktuk-company-map-adapter-candidate.test.mjs`.
