import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { z } from 'zod';

const SUPABASE_ORIGIN = 'https://vvxvnywzgtqhlaqpxyqh.supabase.co';
const ADMIN_ORIGIN = 'https://admin.vrixora.com';
const UUID = z.string().regex(/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i);
const RPCS = Object.freeze({
  analysis: 'admin_get_marketplace_job_radar_analysis',
  outcome: 'admin_get_marketplace_dispatch_outcome',
  recipients: 'admin_get_marketplace_job_notification_recipients',
});
const outcomeLabels = new Map([
  ['enqueued', 'El radar puso avisos en cola en la evaluación registrada.'],
  ['already_enqueued', 'Ya había avisos en cola en la evaluación registrada.'],
  ['not_yet_eligible', 'Había candidatos, pero todavía no eran elegibles en esa evaluación.'],
  ['no_eligible_candidates', 'No hubo candidatos elegibles en esa evaluación.'],
]);
const nonnegative = (value) => Number.isSafeInteger(value) && value >= 0 ? value : null;
const safeTime = (value) =>
  typeof value === 'string' && /^\d{4}-\d\d-\d\dT/.test(value) &&
  Number.isFinite(Date.parse(value)) ? new Date(value).toISOString() : null;
const isRecord = (value) => value !== null && typeof value === 'object' && !Array.isArray(value);
function claims(raw) {
  if (typeof raw !== 'string' || raw.length > 8192 || !/^[\w-]+\.[\w-]+\.[\w-]+$/.test(raw)) return null;
  try { return JSON.parse(Buffer.from(raw.split('.')[1], 'base64url').toString('utf8')); }
  catch { return null; }
}

export function makeReader({ accessToken, publishableKey, fetchImpl = globalThis.fetch }) {
  // These checks reject wrong kinds of secrets. Supabase still verifies the token signature,
  // expiry and the current project permission server-side in every RPC.
  const user = claims(accessToken);
  if (!user || user.role !== 'authenticated' || !UUID.safeParse(user.sub).success ||
      !Number.isSafeInteger(user.exp) || user.exp <= Date.now() / 1000) {
    throw new Error('Hace falta una sesión de usuario de Vrixora vigente.');
  }
  const oldKey = claims(publishableKey);
  if (!(typeof publishableKey === 'string' && /^sb_publishable_[\w-]{16,160}$/.test(publishableKey)) &&
      !(oldKey?.role === 'anon' && oldKey?.ref === 'vvxvnywzgtqhlaqpxyqh')) {
    throw new Error('Configura únicamente la clave publicable del proyecto.');
  }

  async function rpc(name, args) {
    const response = await fetchImpl(new URL('/rest/v1/rpc/' + name, SUPABASE_ORIGIN), {
      method: 'POST',
      headers: { apikey: publishableKey, Authorization: 'Bearer ' + accessToken,
        'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify(args),
      redirect: 'error',
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) {
      if (response.status === 401 || response.status === 403 ||
          (await response.json().catch(() => null))?.code === '42501') {
        throw new Error('Sesión vencida o sin permiso de lectura para ese proyecto.');
      }
      if (response.status === 404) throw new Error('Carrera no disponible en ese proyecto.');
      throw new Error('Vrixora no pudo completar la consulta de solo lectura.');
    }
    return response.json();
  }

  return async function readRadar({ proyecto_id, carrera_id }) {
    const projectId = UUID.parse(proyecto_id).toLowerCase();
    const jobId = UUID.parse(carrera_id).toLowerCase();
    const args = { target_project_id: projectId, target_job_id: jobId };
    const analysis = await rpc(RPCS.analysis, args);
    if (!isRecord(analysis) || !['yes', 'no', 'unrecorded'].includes(analysis.status)) {
      throw new Error('No se pudo verificar el análisis de esta carrera.');
    }
    const [outcome, recipients] = await Promise.all([
      rpc(RPCS.outcome, args), rpc(RPCS.recipients, args),
    ]);
    if (!isRecord(outcome) || !Array.isArray(recipients) ||
        recipients.some((r) => !isRecord(r) || typeof r.is_test_recipient !== 'boolean')) {
      throw new Error('El registro de avisos no se pudo interpretar.');
    }
    const counts = { destinatarios: 0, avisos_registrados: 0, despachados: 0, con_error: 0,
      pendientes: 0, abiertos: 0, estado_desconocido: 0, simulados: 0 };
    for (const r of recipients) {
      if (r.is_test_recipient) { counts.simulados++; continue; }
      counts.destinatarios++;
      counts.avisos_registrados += nonnegative(r.notification_count) ?? 0;
      if (r.delivery_status === 'sent') counts.despachados++;
      else if (r.delivery_status === 'failed') counts.con_error++;
      else if (r.delivery_status === 'pending' || r.delivery_status === 'processing') counts.pendientes++;
      else counts.estado_desconocido++;
      if (safeTime(r.first_opened_at)) counts.abiertos++;
    }
    const reason = outcomeLabels.get(outcome.outcome);
    const url = new URL('/admin/proyectos/' + projectId + '/trabajos', ADMIN_ORIGIN);
    url.searchParams.set('vista', 'trabajos');
    url.searchParams.set('carrera', jobId);
    return {
      carrera_id: jobId, ficha_vrixora: url.href,
      radar: { estado: { yes: 'usado', no: 'no_usado', unrecorded: 'sin_registro' }[analysis.status],
        evaluaciones_registradas: nonnegative(analysis.evaluation_count),
        ofertas_encoladas_segun_radar: nonnegative(analysis.total_offers_enqueued) },
      resultado_ultima_evaluacion: { codigo: reason ? outcome.outcome : null,
        motivo: reason ?? 'Motivo no registrado para la publicación actual.',
        fecha: reason ? safeTime(outcome.evaluated_at) : null },
      avisos: counts,
      nota: 'El estado de despacho no demuestra recepción en el teléfono; las aperturas son registros separados. No atribuyas una causa que el radar no registró.',
    };
  };
}

export function makeServer(reader) {
  const server = new McpServer({ name: 'vrixora-radar', version: '0.1.0' });
  server.registerTool('diagnosticar_radar_carrera', {
    title: 'Consultar el radar de una carrera',
    description: 'Lee la evidencia del radar y los totales de avisos de una carrera, sin modificarla. Pide los UUID de proyecto y carrera si no los tienes. No inventa motivos.',
    inputSchema: z.object({ proyecto_id: UUID, carrera_id: UUID }).strict(),
    annotations: { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false },
  }, async (input) => {
    try {
      const result = await reader(input);
      return { structuredContent: result, content: [{ type: 'text', text: JSON.stringify(result) }] };
    } catch (error) {
      const safe = ['Sesión vencida o sin permiso de lectura para ese proyecto.',
        'Carrera no disponible en ese proyecto.', 'Vrixora no pudo completar la consulta de solo lectura.',
        'No se pudo verificar el análisis de esta carrera.', 'El registro de avisos no se pudo interpretar.'];
      const message = safe.includes(error?.message) ? error.message : 'No se pudo contactar a Vrixora para leer el radar.';
      return { isError: true, content: [{ type: 'text', text: message }] };
    }
  });
  return server;
}
