import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import { isIP } from 'node:net';
import { webcrypto } from 'node:crypto';
import { createContext, SourceTextModule, SyntheticModule } from 'node:vm';
import { test } from 'node:test';

// Execute real gateway handlers and HMAC route tokens. Every external
// dependency is synthetic; RPC assertions check dispatch/argument boundaries,
// not the SQL implementation itself (which has separate database fixtures).
const pointA = { lat: 23.1, lon: -82.3 };
const pointB = { lat: 23.2, lon: -82.4 };
const verifiedSession = { target_session_id: 'fixture-session', target_session_token: 'fixture-token' };
const standardCategories = ['motorcycle', 'bicitaxi', 'tricycle', 'light_car'];
const makeRows = (comfort) => [
  ...standardCategories.map((code) => ({ service_code: 'passenger', vehicle_category_code: code })),
  ...(comfort ? [{ service_code: 'passenger', vehicle_category_code: 'comfort' }] : []),
  { service_code: 'courier', vehicle_category_code: 'light_car' },
  { service_code: 'cargo', vehicle_category_code: 'light_car' },
];
const normalPrice = (category) => category === 'comfort' ? 3200 : category === 'light_car' ? 2400 : 1600;
const plain = (v) => JSON.parse(JSON.stringify(v));
const ok = (data) => ({ data, error: null });
const denied = (message) => ({ data: null, error: { message } });

async function harness({ comfortCatalog = true, comfortPrice = 'valid' } = {}) {
  const calls = { rpc: [], provider: 0, creates: [], publications: [], acceptedCreates: 0, acceptedPublications: 0 };
  const owner = (params) => params.target_session_id === verifiedSession.target_session_id &&
    params.target_session_token === verifiedSession.target_session_token;
  const db = {
    from(table) {
      assert.ok(['projects', 'marketplace_customer_abuse_settings'].includes(table), 'no private table reads');
      const data = table === 'projects' ? { id: 'fixture-project' } : { captcha_required: false };
      const query = {
        select() { return query; }, eq() { return query; },
        single: async () => ok(data), maybeSingle: async () => ok(data),
      };
      return query;
    },
    async rpc(name, input) {
      const params = plain(input ?? {});
      calls.rpc.push({ name, params });
      if (name === 'get_marketplace_map_provider_secret_service') {
        assert.equal(params.target_project_id, 'fixture-project');
        return ok('synthetic-provider-token');
      }
      if (name === 'marketplace_customer_gateway_rate_limit') {
        assert.match(params.target_derived_identity, /^[0-9a-f]{64}$/);
        return ok(true);
      }
      if (name === 'list_marketplace_published_modalities' ||
          name === 'list_marketplace_published_modalities_v2') {
        assert.equal(params.target_project_slug, 'tuktuk-control');
        return ok(makeRows(name.endsWith('_v2') && comfortCatalog));
      }
      if (name === 'preview_marketplace_customer_quote_v3') {
        const category = params.target_vehicle_category_code;
        if (category === 'comfort' && comfortPrice !== 'valid') {
          if (comfortPrice === 'rpc-error') return denied('COMFORT_NOT_AVAILABLE');
          if (comfortPrice === 'exception') throw new Error('COMFORT_NOT_AVAILABLE');
          return ok(comfortPrice);
        }
        return ok({
          recommended_price: normalPrice(category),
          currency: 'CUP',
          pricing_vehicle_category_code: category,
          pricing_breakdown:{vehicle_category_code:category},
        });
      }
      if (name === 'marketplace_route_waypoints_ready') return ok(true);
      if (name === 'create_marketplace_customer_request' ||
          name === 'create_marketplace_customer_request_v2' ||
          name === 'create_marketplace_customer_request_promo_v1' ||
          name === 'create_marketplace_customer_request_ally_v1') {
        calls.creates.push({ name, params });
        if (!owner(params)) return denied('CUSTOMER_SESSION_NOT_FOUND');
        calls.acceptedCreates++;
        return ok([{ job_id: 'fixture-job', recommended_price: normalPrice(params.target_vehicle_category_code), currency: 'CUP' }]);
      }
      if (name === 'publish_marketplace_customer_job_v2' ||
          name === 'publish_marketplace_customer_job_v3') {
        calls.publications.push({ name, params });
        if (!owner(params) || !['fixture-comfort-draft', 'fixture-auto', 'fixture-comfort-published'].includes(params.target_job_id)) {
          return denied('CUSTOMER_JOB_FORBIDDEN');
        }
        // Model the stored-job boundary the SQL fixture must separately prove.
        if (name.endsWith('_v2') && params.target_job_id === 'fixture-comfort-draft') {
          return denied('COMFORT_CLIENT_VERSION_REQUIRED');
        }
        calls.acceptedPublications++;
        return ok([{ job_id: params.target_job_id, status: 'published' }]);
      }
      throw new Error('Unexpected RPC: ' + name);
    },
  };
  const env = {
    SUPABASE_URL: 'https://isolated.invalid', SUPABASE_SERVICE_ROLE_KEY: 'synthetic-key',
    MARKETPLACE_RATE_LIMIT_SECRET: 'synthetic-rate-secret',
    MARKETPLACE_ROUTE_SIGNING_SECRET: 'synthetic-route-secret',
  };
  let customerHandler;
  const context = createContext({
    Request, Response, Headers, URL, URLSearchParams, TextEncoder, TextDecoder, Error, AbortSignal,
    crypto: webcrypto, btoa, atob,
    Deno: { env: { get: (key) => env[key] }, serve: (handler) => { customerHandler = handler; } },
    fetch: async (url) => {
      assert.equal(new URL(url).hostname, 'api.mapbox.com', 'no external network');
      assert.match(new URL(url).pathname, /^\/directions\//);
      calls.provider++;
      return Response.json({ routes: [{ distance: 4200, duration: 800,
        geometry: { coordinates: [[pointA.lon, pointA.lat], [pointB.lon, pointB.lat]] } }] });
    },
  });
  const modules = new Map();
  const sdk = new SyntheticModule(['createClient'], function () {
    this.setExport('createClient', () => db);
  }, { context });
  const net = new SyntheticModule(['isIP'], function () { this.setExport('isIP', isIP); }, { context });
  async function load(url) {
    if (modules.has(url.href)) return modules.get(url.href);
    const source = await readFile(url, 'utf8');
    const module = new SourceTextModule(stripTypeScriptTypes(source), {
      context, identifier: url.href, initializeImportMeta(meta) { meta.main = false; },
    });
    modules.set(url.href, module);
    await module.link((specifier, parent) => {
      if (specifier === 'https://esm.sh/@supabase/supabase-js@2.110.8') return sdk;
      if (specifier === 'node:net') return net;
      assert.ok(specifier.startsWith('.'), 'Unexpected dependency: ' + specifier);
      return load(new URL(specifier, parent.identifier));
    });
    return module;
  }
  const customer = await load(new URL('../../supabase/functions/marketplace-customer-gateway/index.ts', import.meta.url));
  const map = await load(new URL('../../supabase/functions/marketplace-map-gateway/index.ts', import.meta.url));
  await customer.evaluate();
  await map.evaluate();
  async function invoke(kind, body) {
    const response = await (kind === 'map' ? map.namespace.handleRequest : customerHandler)(
      new Request('https://isolated.invalid', {
        method: 'POST', headers: { 'content-type': 'application/json', 'cf-connecting-ip': '203.0.113.42' },
        body: JSON.stringify(body),
      }),
    );
    return { status: response.status, body: await response.json() };
  }
  const quote = (category = 'light_car', marker = true, extra = {}, routeToken) => invoke('map', {
    operation: routeToken ? 'price_quote' : 'route_quote',
    comfort_client_capable: marker, origin: pointA, destination: pointB,
    ...(routeToken ? { route_token: routeToken } : {}),
    pricing: { service_code: 'passenger', passenger_count: 2, vehicle_category_code: category, ...extra },
  });
  return { calls, invoke, quote };
}

function creation(routeToken, { marker = true, category = 'comfort', extra = {}, origin = pointA } = {}) {
  return {
    operation: 'create_request', comfort_client_capable: marker,
    origin, destination: pointB, route_token: routeToken,
    params: {
      ...verifiedSession, target_service_code: 'passenger', target_vehicle_category_code: category,
      target_passenger_count: 2, target_origin_text: 'Origen sintético', target_destination_text: 'Destino sintético',
      target_details: { estimated_distance_km: 999, route_duration_seconds: 999999, distance_source: 'caller' },
      target_idempotency_key: 'fixture-idempotency', ...extra,
    },
  };
}

function publish(marker, jobId = 'fixture-comfort-draft', session = verifiedSession) {
  return {
    operation: 'publish', comfort_client_capable: marker,
    params: {
      ...session, target_job_id: jobId, target_final_price: 3200,
      target_price_warning_acknowledged: true, target_idempotency_key: 'fixture-publish',
    },
  };
}

test('initial ordinary WebApp quote includes a distinct available Comfort comparison, then selected Comfort reprices using signed route', async () => {
  const h = await harness();
  const initial = await h.quote('light_car');
  assert.equal(initial.status, 200);
  assert.equal(initial.body.data.prices.passenger.recommended_price, 2400);
  assert.deepEqual(initial.body.data.prices.passenger_by_category.comfort, {
    recommended_price: 3200, currency: 'CUP', pricing_vehicle_category_code: 'comfort', pricing_breakdown:{vehicle_category_code:'comfort'},
  });
  assert.ok(h.calls.rpc.some((c) => c.name === 'list_marketplace_published_modalities_v2'));
  const comfort = await h.quote('comfort', true, {}, initial.body.data.route_token);
  assert.equal(comfort.status, 200);
  assert.equal(comfort.body.data.prices.passenger.recommended_price, 3200);
  assert.equal(comfort.body.data.prices.passenger_by_category.light_car.recommended_price, 2400);
  assert.equal(h.calls.provider, 1, 'price quote verifies token, no new provider route');
});

test('optional Comfort comparison fails closed without breaking ordinary Auto; selected Comfort rejects the same failures', async () => {
  const invalid = [
    'rpc-error', 'exception',
    { currency: 'USD', pricing_vehicle_category_code: 'comfort', recommended_price: 3200 },
    { currency: 'CUP', pricing_vehicle_category_code: 'light_car', recommended_price: 3200 },
    { currency: 'CUP', pricing_vehicle_category_code: 'comfort', recommended_price: 'NaN' },
    { currency: 'CUP', pricing_vehicle_category_code: 'comfort', recommended_price: 0 },
    { currency: 'CUP', pricing_vehicle_category_code: 'comfort', recommended_price: true },
    { currency: 'CUP', pricing_vehicle_category_code: 'comfort', recommended_price: 3200, pricing_breakdown:{vehicle_category_code:'light_car'} },
  ];
  for (const comfortPrice of invalid) {
    const h = await harness({ comfortPrice });
    const ordinary = await h.quote();
    assert.equal(ordinary.status, 200);
    assert.equal(ordinary.body.data.prices.passenger.recommended_price, 2400);
    assert.equal('comfort' in ordinary.body.data.prices.passenger_by_category, false);
    const selected = await h.quote('comfort');
    assert.equal(selected.status, 400);
    assert.equal(selected.body.error, 'COMFORT_NOT_AVAILABLE');
  }
});

test('legacy, invalid marker and disabled catalog cannot quote Comfort; scheduled and non-passenger reject without comfort quote RPC', async () => {
  for (const marker of [undefined, false, 'true', 1, null]) {
    const h = await harness();
    const ordinary = await h.quote('light_car', marker === undefined ? null : marker);
    assert.equal(ordinary.status, 200);
    assert.equal('comfort' in ordinary.body.data.prices.passenger_by_category, false);
    const selected = await h.quote('comfort', marker === undefined ? null : marker);
    assert.equal(selected.body.error, 'COMFORT_CLIENT_VERSION_REQUIRED');
    assert.ok(!h.calls.rpc.some((c) => c.name === 'list_marketplace_published_modalities_v2'));
  }
  const absent = await harness({ comfortCatalog: false });
  assert.equal((await absent.quote('comfort')).body.error, 'COMFORT_NOT_AVAILABLE');
  const h = await harness();
  const scheduled = { scheduled_for: '2027-01-01T15:00:00Z' };
  const q = await h.quote('light_car', true, scheduled);
  assert.equal(q.status, 200);
  assert.equal('comfort' in q.body.data.prices.passenger_by_category, false);
  assert.equal((await h.quote('comfort', true, scheduled)).body.error, 'COMFORT_SCHEDULED_UNAVAILABLE');
  assert.equal((await h.quote('comfort', true, { service_code: 'courier' })).body.error, 'COMFORT_NOT_AVAILABLE');
  assert.equal(h.calls.rpc.filter((c) => c.params.target_vehicle_category_code === 'comfort').length, 0);
});

test('signed Comfort creation forwards exact session, alias, verified distance, stops and idempotency; tampering and missing session do not create', async () => {
  const h = await harness();
  const quote = await h.quote();
  const token = quote.body.data.route_token;
  const created = await h.invoke('map', creation(token));
  assert.equal(created.status, 200);
  assert.equal(h.calls.acceptedCreates, 1);
  const { name, params } = h.calls.creates[0];
  assert.equal(name, 'create_marketplace_customer_request_v2');
  assert.equal(params.target_vehicle_category_code, 'comfort');
  assert.equal(params.target_idempotency_key, 'fixture-idempotency');
  assert.equal(params.target_passenger_count, 2);
  assert.equal(params.target_session_token, verifiedSession.target_session_token);
  assert.equal(params.target_details.estimated_distance_km, 4.2);
  assert.equal(params.target_details.route_duration_seconds, 800);
  assert.equal(params.target_details.distance_source, 'provider');
  assert.deepEqual(params.target_details.route_origin, pointA);
  assert.deepEqual(params.target_details.route_destination, pointB);
  assert.equal('comfort_client_capable' in params, false, 'capability is gateway routing, not SQL credential');
  assert.equal((await h.invoke('map', creation(token + '0'))).body.error, 'ROUTE_TOKEN_INVALID');
  assert.equal((await h.invoke('map', creation(token, { origin: { lat: 23.3, lon: -82.4 } }))).body.error, 'ROUTE_TOKEN_POINTS_MISMATCH');
  assert.equal(h.calls.creates.length, 1);
  const unauthorized = await h.invoke('map', creation(token, { extra: { target_session_token: 'foreign' } }));
  assert.equal(unauthorized.body.error, 'CUSTOMER_SESSION_NOT_FOUND');
  assert.equal(unauthorized.status, 200, 'existing session recovery envelope');
  assert.equal(h.calls.acceptedCreates, 1);
});

test('Comfort creation rejects legacy, future, personal Impulsa, ally, wrong service and direct unsigned path before any create RPC', async () => {
  const h = await harness();
  const token = (await h.quote()).body.data.route_token;
  const cases = [
    [{ marker: false }, 'COMFORT_CLIENT_VERSION_REQUIRED'],
    [{ marker: 'true' }, 'COMFORT_CLIENT_VERSION_REQUIRED'],
    [{ extra: { target_scheduled_for: '2027-01-01T15:00:00Z' } }, 'COMFORT_SCHEDULED_UNAVAILABLE'],
    [{ extra: { target_promo_code: 'a'.repeat(32) } }, 'COMFORT_PROMO_UNAVAILABLE'],
    [{ extra: { target_ally_slug: 'fixture-ally' } }, 'COMFORT_PROMO_UNAVAILABLE'],
    [{ extra: { target_service_code: 'cargo' } }, 'COMFORT_NOT_AVAILABLE'],
  ];
  for (const [options, expected] of cases) {
    const denied = await h.invoke('map', creation(token, options));
    assert.equal(denied.status, 400);
    assert.equal(denied.body.error, expected);
  }
  for (const service of ['passenger', 'cargo', 'courier']) {
    for (const marker of [false, true, 'true']) {
      const denied = await h.invoke('customer', {
        operation: 'create_request', comfort_client_capable: marker,
        params: {...verifiedSession, target_service_code: service, target_vehicle_category_code: 'comfort'},
      });
      assert.equal(denied.status, 400);
      const expected = marker !== true ? 'COMFORT_CLIENT_VERSION_REQUIRED' :
        service === 'passenger' ? 'PASSENGER_ROUTE_VERIFICATION_REQUIRED' : 'COMFORT_NOT_AVAILABLE';
      assert.equal(denied.body.error, expected);
    }
  }
  assert.equal(h.calls.creates.length, 0);
});

test('ordinary Auto creation still uses existing personal and ally wrappers with attribution, not an accidental Confort downgrade', async () => {
  const h = await harness();
  const token = (await h.quote('light_car', false)).body.data.route_token;
  for (const [referral, expected] of [
    [{ target_promo_code: 'a'.repeat(32) }, 'create_marketplace_customer_request_promo_v1'],
    [{ target_ally_slug: 'fixture-ally' }, 'create_marketplace_customer_request_ally_v1'],
  ]) {
    const created = await h.invoke('map', creation(token, { marker: false, category: 'light_car', extra: referral }));
    assert.equal(created.status, 200);
    const actual = h.calls.creates.at(-1);
    assert.equal(actual.name, expected);
    assert.equal(actual.params.target_vehicle_category_code, 'light_car');
    for (const key of Object.keys(referral)) assert.equal(actual.params[key], referral[key]);
  }
  assert.equal(h.calls.acceptedCreates, 2);
});

test('publication dispatch requires an exact WebApp capability marker for v3 and passes unchanged session, stored job and final price', async () => {
  const h = await harness();
  for (const marker of [undefined, false, null, 'true', 1]) {
    const result = await h.invoke('customer', publish(marker));
    assert.equal(result.status, 400);
    assert.equal(result.body.error, 'COMFORT_CLIENT_VERSION_REQUIRED');
    assert.equal(h.calls.publications.at(-1).name, 'publish_marketplace_customer_job_v2');
  }
  const capable = await h.invoke('customer', publish(true));
  assert.equal(capable.status, 200);
  assert.equal(h.calls.publications.at(-1).name, 'publish_marketplace_customer_job_v3');
  assert.deepEqual(h.calls.publications.at(-1).params, publish(true).params);
  const foreign = await h.invoke('customer', publish(true, 'fixture-comfort-draft', {
    ...verifiedSession, target_session_token: 'foreign',
  }));
  assert.equal(foreign.body.error, 'CUSTOMER_JOB_FORBIDDEN');
  assert.equal(h.calls.acceptedPublications, 1);
  assert.equal((await h.invoke('customer', publish(undefined, 'fixture-auto'))).status, 200);
  assert.equal((await h.invoke('customer', publish(undefined, 'fixture-comfort-published'))).status, 200);
  assert.equal(h.calls.publications.at(-1).name, 'publish_marketplace_customer_job_v2');
});
