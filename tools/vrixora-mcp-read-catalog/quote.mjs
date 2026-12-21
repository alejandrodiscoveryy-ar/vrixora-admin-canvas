// Isolated read-only prototype. No transport, production credentials, or writes.
const STATUSES = new Set(['quoted','sent','accepted','published']);
const REF = /^[0-9A-F]{8}$/;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const quoteTool = Object.freeze({
  name: 'vrixora_asistencia_cotizacion',
  description: 'Consulta una cotización que figure en la lista de Asistencia activa. No modifica ninguna operación.',
  inputSchema: {type:'object', properties:{reference:{type:'string',pattern:'^[0-9A-Fa-f]{8}$'}},required:['reference'],additionalProperties:false},
  annotations: {readOnlyHint:true, destructiveHint:false, idempotentHint:true, openWorldHint:false},
});
// principal and readPending are trusted server inputs, never tool arguments.
// The adapter must call the existing project-scoped RPC as the authenticated user.
// It must attest project scope after the backend authorization check, not by copying the request.
export async function readQuote({args, principal, readPending}) {
  if (!principal || typeof principal.accountId !== 'string' || !principal.accountId
      || !UUID.test(principal.projectId ?? '')
      || !Array.isArray(principal.scopes) || !principal.scopes.includes('asistencia.read')) return {result:'forbidden'};
  if (!args || Object.keys(args).length!==1 || typeof args.reference!=='string') return {result:'invalid_reference'};
  const reference=args.reference.trim().toUpperCase();
  if (!REF.test(reference)) return {result:'invalid_reference'};
  let response;
  try {
    response=await readPending({projectId:principal.projectId,accountId:principal.accountId});
  } catch { return {result:'unavailable'}; }
  if (response?.projectId!==principal.projectId || !Array.isArray(response?.rows)) return {result:'unavailable'};
  const matched=response.rows.filter(row=>typeof row?.id==='string' && UUID.test(row.id) && row.id.slice(0,8).toUpperCase()===reference);
  if (matched.length===0) return {result:'not_in_active_list'};
  if (matched.length!==1) return {result:'ambiguous_reference'};
  const {status,expected_price,quote_expires_at}=matched[0];
  const price=typeof expected_price==='number' || (typeof expected_price==='string' && /^\d+(\.\d{1,2})?$/.test(expected_price)) ? Number(expected_price) : NaN;
  if (!STATUSES.has(status) || !Number.isFinite(price) || price<=0
      || typeof quote_expires_at!=='string' || !Number.isFinite(Date.parse(quote_expires_at))) return {result:'unavailable'};
  return {result:'found',reference,status,amount:price,currency:'CUP',expiresAt:new Date(quote_expires_at).toISOString()};
}
