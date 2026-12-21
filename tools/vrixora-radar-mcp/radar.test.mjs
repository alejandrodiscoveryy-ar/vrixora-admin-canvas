import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { InMemoryTransport } from '@modelcontextprotocol/sdk/inMemory.js';
import { makeReader, makeServer } from './radar.mjs';

const p = 'aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const j = 'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const args = { proyecto_id: p, carrera_id: j };
const jwt = (body) => 'eyJ0eXAiOiJKV1QifQ.' + Buffer.from(JSON.stringify(body)).toString('base64url') + '.fake';
const key = 'sb_publishable_ONLY_FOR_LOCAL_TESTS';
const token = jwt({ role: 'authenticated', sub: p, exp: 4102444800 });
const bodies = [
  { status: 'yes', evaluation_count: 2, total_offers_enqueued: 0, impacts: [{ driver_user_id: 'privado' }] },
  { outcome: 'no_eligible_candidates', evaluated_at: '2026-12-10T10:00:00Z' },
  [],
];

function fixture(responses = bodies) {
  const called = [];
  const reader = makeReader({ accessToken: token, publishableKey: key, fetchImpl: async (url, options) => {
    const reply = responses[called.length];
    called.push({ url: String(url), options });
    return reply instanceof Response ? reply : Response.json(reply);
  } });
  return { called, reader };
}
async function connect(t, reader) {
  const endpoints = InMemoryTransport.createLinkedPair();
  const server = makeServer(reader);
  const client = new Client({ name: 'vrixora-test', version: '1' });
  await server.connect(endpoints[0]);
  await client.connect(endpoints[1]);
  t.after(async () => { await client.close(); await server.close(); });
  return client;
}
const invoke = (client, a = args) => client.callTool({ name: 'diagnosticar_radar_carrera', arguments: a });

test('MCP descubre una sola herramienta de lectura y devuelve diagnóstico sin datos personales', async (t) => {
  const { reader, called } = fixture();
  const client = await connect(t, reader);
  const { tools } = await client.listTools();
  assert.deepEqual(tools.map(tool => tool.name), ['diagnosticar_radar_carrera']);
  assert.equal(tools[0].annotations.readOnlyHint, true);
  const r = await invoke(client);
  assert.equal(r.structuredContent.resultado_ultima_evaluacion.codigo, 'no_eligible_candidates');
  assert.equal(r.structuredContent.avisos.destinatarios, 0);
  assert.equal(r.structuredContent.radar.evaluaciones_registradas, 2);
  assert.equal(r.structuredContent.ficha_vrixora, 'https://admin.vrixora.com/admin/proyectos/' + p + '/trabajos?vista=trabajos&carrera=' + j);
  assert.doesNotMatch(JSON.stringify(r), /privado|fake|ONLY_FOR_LOCAL_TESTS/);
  assert.equal(called.length, 3);
  for (const call of called) {
    assert.match(call.url, /^https:\/\/vvxvnywzgtqhlaqpxyqh.supabase.co\/rest\/v1\/rpc\/admin_get_marketplace_/);
    assert.equal(call.options.redirect, 'error');
    assert.deepEqual(JSON.parse(call.options.body), { target_project_id: p, target_job_id: j });
    assert.equal(call.options.headers.Authorization, 'Bearer ' + token);
  }
});
test('no infiere motivo; distingue simulados, fallidos, abiertos y despachados', async (t) => {
  const { reader } = fixture([bodies[0], {}, [
    { is_test_recipient: true, notification_count: 77 },
    { is_test_recipient: false, delivery_status: 'sent', notification_count: 3, first_opened_at: '2026-12-10T08:00:00Z', driver_display_name: 'dato sensible' },
    { is_test_recipient: false, delivery_status: 'failed', notification_count: 1 },
  ]]);
  const r = await invoke(await connect(t, reader));
  assert.match(r.structuredContent.resultado_ultima_evaluacion.motivo, /Motivo no registrado/);
  assert.deepEqual(r.structuredContent.avisos, { destinatarios: 2, avisos_registrados: 4, despachados: 1, con_error: 1,
    pendientes: 0, abiertos: 1, estado_desconocido: 0, simulados: 1 });
  assert.doesNotMatch(JSON.stringify(r), /dato sensible/);
});
test('permiso denegado: no lee ni expone detalles posteriores', async (t) => {
  const { reader, called } = fixture([Response.json({ code: '42501', message: 'sensible' }, { status: 400 })]);
  const r = await invoke(await connect(t, reader));
  assert.equal(r.isError, true);
  assert.match(r.content[0].text, /sin permiso/);
  assert.doesNotMatch(r.content[0].text, /sensible/);
  assert.equal(called.length, 1);
});
test('UUID inválido se rechaza antes de llamar al backend', async (t) => {
  const { reader, called } = fixture();
  const r = await invoke(await connect(t, reader), { ...args, carrera_id: '../otro' });
  assert.equal(r.isError, true);
  assert.equal(called.length, 0);
});
test('rechaza claves privadas y sesiones vencidas al iniciar', () => {
  assert.throws(() => makeReader({ accessToken: token, publishableKey: 'sb_secret_not_allowed' }), /clave publicable/);
  for (const accessToken of [undefined, jwt({ role: 'service_role', sub: p, exp: 4102444800 }), jwt({ role: 'authenticated', sub: p, exp: 1 })])
    assert.throws(() => makeReader({ accessToken, publishableKey: key }), /sesión de usuario/);
});

test('el proceso real stdio arranca y expone la herramienta', async (t) => {
  const { StdioClientTransport } = await import('@modelcontextprotocol/sdk/client/stdio.js');
  const { fileURLToPath } = await import('node:url');
  const transport = new StdioClientTransport({
    command: process.execPath,
    args: [fileURLToPath(new URL('./start.mjs', import.meta.url))],
    env: { VRIXORA_USER_ACCESS_TOKEN: token, VRIXORA_SUPABASE_PUBLISHABLE_KEY: key },
    stderr: 'pipe',
  });
  const client = new Client({ name: 'stdio-probe', version: '1' });
  t.after(() => client.close());
  await client.connect(transport);
  assert.equal((await client.listTools()).tools[0].name, 'diagnosticar_radar_carrera');
});
