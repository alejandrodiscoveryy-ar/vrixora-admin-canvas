// Dormant contract: not mounted by Admin, Supabase or any production server.
const uuid = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const outcomes = new Set(['enqueued', 'already_enqueued', 'not_yet_eligible', 'no_eligible_candidates']);
const reply = (status, payload, headers = {}) => Response.json(payload, {
  status, headers: {'Cache-Control':'no-store', ...headers},
});

export function createRadarReadHandler({ projectId, authenticate } = {}) {
  // A trusted authenticator must verify the request bearer against the issuer/audience
  // and return request-scoped project capabilities and an RPC bound to that user's JWT.
  // No credentials are read, cached or accepted from the query string.
  const boundProject = typeof projectId === 'string' && uuid.test(projectId)
    ? projectId.toLowerCase() : null;
  return async function handle(request) {
    if (!boundProject || typeof authenticate !== 'function') return reply(503,{error:'RADAR_DISABLED'});
    if (request.method !== 'GET') return reply(405,{error:'METHOD_NOT_ALLOWED'},{Allow:'GET'});
    if (request.url.length > 512) return reply(400,{error:'INVALID_REQUEST'});
    const url = new URL(request.url);
    const ids = url.searchParams.getAll('job_id');
    if (ids.length !== 1 || [...url.searchParams.keys()].length !== 1 || !uuid.test(ids[0])) {
      return reply(400,{error:'INVALID_REQUEST'});
    }
    const bearer = request.headers.get('authorization') ?? '';
    if (bearer.length > 8192 || !/^Bearer [\w.-]+$/i.test(bearer)) {
      return reply(401,{error:'AUTH_REQUIRED'},{'WWW-Authenticate':'Bearer'});
    }
    let operator;
    try { operator = await authenticate(bearer.slice(7), request.signal); }
    catch { return reply(503,{error:'AUTH_UNAVAILABLE'}); }
    if (!operator || operator.role !== 'authenticated' || typeof operator.id !== 'string' || !uuid.test(operator.id)) {
      return reply(401,{error:'AUTH_REQUIRED'},{'WWW-Authenticate':'Bearer'});
    }
    if (operator.projectId !== boundProject || !Array.isArray(operator.capabilities)
        || !operator.capabilities.includes('radar.read') || typeof operator.rpc !== 'function') {
      return reply(403,{error:'RADAR_FORBIDDEN'});
    }
    try {
      // This existing RPC additionally enforces marketplace.view server-side and
      // binds the job and publication trace to this project. No guessed existence status.
      const { data, error } = await operator.rpc('admin_get_marketplace_dispatch_outcome', {
        target_project_id: boundProject, target_job_id: ids[0].toLowerCase(),
      }, request.signal);
      if (error?.code === '42501') return reply(403,{error:'RADAR_FORBIDDEN'});
      if (error || !data || typeof data !== 'object' || Array.isArray(data)) return reply(502,{error:'RADAR_UNAVAILABLE'});
      const outcome = outcomes.has(data.outcome) ? data.outcome : null;
      const evaluatedAt = outcome && typeof data.evaluated_at === 'string'
        && /^\d{4}-\d{2}-\d{2}T/.test(data.evaluated_at) && Number.isFinite(Date.parse(data.evaluated_at))
        ? new Date(data.evaluated_at).toISOString() : null;
      return reply(200,{outcome,evaluated_at:evaluatedAt});
    } catch {
      return reply(502,{error:'RADAR_UNAVAILABLE'});
    }
  };
}
