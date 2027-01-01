import {randomUUID} from 'node:crypto';
// No service-role, raw SQL, browser session, generic REST, or automatic retries.
// The canonical authenticated server RPCs retain all RLS, permission, audit and ledger checks.
const ORIGIN = 'https://vvxvnywzgtqhlaqpxyqh.supabase.co';
export const PROJECT_ID = 'dfb41cea-a812-46f2-b511-7a60bd3d78af';
const PROJECT_REF = 'vvxvnywzgtqhlaqpxyqh';
export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const READ_RPCS = new Set([
  'tuktuk_company_contract_history','tuktuk_company_manual_days_v1','admin_get_marketplace_driver_360','admin_get_marketplace_driver_financial_360','marketplace_server_time_v1',
  'admin_lookup_marketplace_care_customer', 'admin_marketplace_care_attested_confirmation_ready',
  'admin_marketplace_care_manual_price_ready', 'admin_get_marketplace_comfort_settings',
  'list_marketplace_published_modalities_v2', 'admin_list_marketplace_whatsapp_quotes',
  'admin_get_marketplace_job_detail', 'admin_marketplace_dispatch_references_ready',
  'admin_lookup_marketplace_dispatch_reference',
  'admin_marketplace_scheduled_assignments_ready', 'admin_list_marketplace_scheduled_assignments',
  'admin_list_marketplace_scheduled_drivers', 'admin_get_marketplace_overview',
  'admin_get_marketplace_job_radar_analysis', 'admin_tuktuk_company_profile_v2',
]);
const DELEGATED_RPC = Object.freeze({
  admin_tuktuk_company_profile_v2:'company-profile',tuktuk_company_contract_history:'company-contract-history',tuktuk_company_manual_days_v1:'company-journals',
  admin_tuktuk_company_profile_rename_v2:'company-rename',admin_tuktuk_company_profile_contact_v2:'company-contact',admin_tuktuk_company_contract_terms_v2:'company-contract-terms',admin_tuktuk_company_manual_terms_v2:'company-manual-terms',tuktuk_company_manual_adjust_assignment_v1:'company-adjust-journal',tuktuk_company_manual_record_v1:'company-record-journal',admin_get_marketplace_driver_360:'driver-summary',admin_get_marketplace_driver_financial_360:'driver-wallet',
});
const WRITE_RPCS = new Set([
  'admin_tuktuk_company_profile_rename_v2','admin_tuktuk_company_profile_contact_v2','admin_tuktuk_company_contract_terms_v2','admin_tuktuk_company_manual_terms_v2','tuktuk_company_manual_adjust_assignment_v1','tuktuk_company_manual_record_v1','admin_create_marketplace_scheduled_assignment','admin_record_marketplace_scheduled_customer_confirmation',
  'admin_get_marketplace_dispatch_reference', 'admin_register_marketplace_care_customer', 'admin_prepare_marketplace_whatsapp_quote',
  'admin_prepare_marketplace_care_manual_quote', 'admin_prepare_marketplace_care_corrected_quote',
  'admin_mark_marketplace_whatsapp_quote_sent', 'admin_confirm_marketplace_care_quote_attested',
  'admin_publish_marketplace_whatsapp_accepted_job', 'admin_publish_marketplace_care_manual_job',
]);
export class OpsError extends Error {
  constructor(code, { uncertain = false, requestKey = undefined } = {}) {
    super(code);
    this.name = 'OpsError'; this.code = code; this.uncertain = uncertain;
    if (requestKey) this.requestKey = requestKey;
  }
}
function readClaims(token) {
  try {
    const pieces = token.split('.');
    if (pieces.length !== 3 || pieces.some(p => !/^[A-Za-z0-9_-]+$/.test(p))) throw Error();
    return JSON.parse(Buffer.from(pieces[1], 'base64url').toString('utf8'));
  } catch { throw new OpsError('INVALID_CREDENTIAL_FORMAT'); }
}
function validateConfig({ actorId, projectId, accessToken, publishableKey }) {
  if (!UUID.test(actorId ?? '') || projectId !== PROJECT_ID) throw new OpsError('IDENTITY_OR_PROJECT_NOT_CONFIGURED');
  if (typeof accessToken !== 'string' || accessToken.length > 8192 || typeof publishableKey !== 'string' || publishableKey.length > 8192) throw new OpsError('CREDENTIALS_NOT_CONFIGURED');
  const user = readClaims(accessToken);
  // Claims are an early rejection only. The Auth server verifies the credential.
  if (user.role !== 'authenticated' || user.sub !== actorId || user.iss !== `${ORIGIN}/auth/v1`) throw new OpsError('DELEGATED_AUTHENTICATED_SESSION_REQUIRED');
  if (!/^sb_publishable_[A-Za-z0-9_-]+$/.test(publishableKey)) {
    const key = readClaims(publishableKey);
    if (key.role !== 'anon' || key.ref !== PROJECT_REF) throw new OpsError('PUBLISHABLE_KEY_REQUIRED');
  }
}

/** @param {{actorId:string,projectId:string,accessToken:string,publishableKey:string}} config @param {typeof fetch} fetchImpl */
export function createTransport(config, fetchImpl = fetch) {
  validateConfig(config);
  const { actorId, projectId, accessToken, publishableKey, transportMode='canonical' } = config;
  if(!['canonical','delegated-v1'].includes(transportMode))throw new OpsError('INVALID_TRANSPORT_MODE');
  const headers = Object.freeze({ apikey: publishableKey, Authorization: `Bearer ${accessToken}`, 'Content-Type':'application/json', Accept:'application/json' });
  async function request(path, method, body, { write = false, requestKey } = {}) {
    let response;
    try {
      response = await fetchImpl(`${ORIGIN}${path}`, { method, headers, redirect:'error', signal: AbortSignal.timeout(20_000), ...(body === undefined ? {} : {body:JSON.stringify(body)}) });
    } catch { throw new OpsError(write ? 'WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST' : 'NETWORK_UNAVAILABLE', {uncertain:write, requestKey}); }
    if (!response.ok) {
      // Only an explicit PostgREST machine rejection indicates a rejected transaction.
      // Proxy errors and timeouts are unknown, never suitable for blind retries.
      let err;
      try { err = await response.json(); } catch { /* no raw response logs */ }
      const sqlCode = err && typeof err.code === 'string' && /^[0-9A-Z]{5}$/.test(err.code);
      const safeMessage = typeof err?.message === 'string' && /^[A-Z][A-Z0-9_]{2,100}$/.test(err.message) ? err.message : null;
      const rejected = response.status >= 400 && response.status < 500 && response.status !== 408 && sqlCode;
      if (write && !rejected) throw new OpsError('WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST',{uncertain:true,requestKey});
      throw new OpsError(safeMessage ?? (response.status === 401 || response.status === 403 ? 'PERMISSION_OR_SESSION_DENIED' : 'SERVER_REJECTED'));
    }
    try { return await response.json(); }
    catch { throw new OpsError(write ? 'WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST' : 'INVALID_SERVER_RESPONSE',{uncertain:write,requestKey}); }
  }
  async function verifyActor() {
    const user = await request('/auth/v1/user','GET');
    if (user?.id !== actorId || user?.role !== 'authenticated') throw new OpsError('SESSION_IDENTITY_MISMATCH');
    return actorId;
  }
  // Internal transport; no generic RPC method on SDK or CLI. Project binding is injected here.
  async function rpc(name,args={},requestKey,authorizationReference) {
    const write=WRITE_RPCS.has(name);
    if (!write && !READ_RPCS.has(name)) throw new OpsError('OPERATION_NOT_ALLOWLISTED');
    if (Object.hasOwn(args,'target_project_id') || Object.hasOwn(args,'p_project_id') || Object.hasOwn(args,'p_project') || Object.hasOwn(args,'target_project_slug')) throw new OpsError('PROJECT_OVERRIDE_FORBIDDEN');
    if(transportMode==='delegated-v1'){
      const action=DELEGATED_RPC[name];if(!action)throw new OpsError('DELEGATED_ACTION_NOT_AVAILABLE');
      // Gateway's audit receipt key is separate from business idempotency key.
      // Never retry ambiguous requests or fall back to canonical/admin session.
      const receipt=randomUUID();
      return request('/rest/v1/rpc/vrixora_delegated_operator_call_v1','POST',{p_project:projectId,p_action:action,p_request:receipt,p_args:args,...(write?{p_authorization_ref:authorizationReference}: {})},{write,requestKey:requestKey??receipt});
    }
    const project = ['marketplace_server_time_v1','tuktuk_company_contract_history'].includes(name)?{} : name.includes('marketplace_scheduled_') ? {p_project_id:projectId} : name.includes('tuktuk_company_') ? {p_project:projectId} : name === 'list_marketplace_published_modalities_v2' ? {target_project_slug:'tuktuk-control'} : {target_project_id:projectId};
    return request(`/rest/v1/rpc/${name}`,'POST',{...project,...args},{write,requestKey});
  }
  async function gateway(operation,args) {
    if(transportMode==='delegated-v1')throw new OpsError('DELEGATED_MAP_NOT_AVAILABLE');
    if (!['geocode','route_quote','care_route_verify_v2','care_scheduled_route_verify_v1'].includes(operation)) throw new OpsError('GATEWAY_OPERATION_NOT_ALLOWLISTED');
    if (Object.hasOwn(args,'operation') || Object.hasOwn(args,'project_id')) throw new OpsError('GATEWAY_OVERRIDE_FORBIDDEN');
    const admin=operation==='care_route_verify_v2'||operation==='care_scheduled_route_verify_v1';
    // Verification may persist a short-lived server proof, but never creates a service or modifies business records.
    const result=await request(`/functions/v1/${admin?'marketplace-map-admin-gateway':'marketplace-map-gateway'}`,'POST',{operation,...(admin?{project_id:projectId}:{}),...args},{write:operation==='care_scheduled_route_verify_v1'});
    if (result?.error || !result || !Object.hasOwn(result,'data')) throw new OpsError(operation==='care_scheduled_route_verify_v1'?'WRITE_OUTCOME_UNKNOWN_RECONCILE_FIRST':'MAP_GATEWAY_REJECTED',{uncertain:operation==='care_scheduled_route_verify_v1'});
    return result.data;
  }
  return Object.freeze({verifyActor,rpc,gateway});
}
