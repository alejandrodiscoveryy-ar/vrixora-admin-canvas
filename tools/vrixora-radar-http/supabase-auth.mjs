// Dormant request-local adapter; no listener, env reads, or grant source is installed.
const origin = 'https://vvxvnywzgtqhlaqpxyqh.supabase.co';
const issuer = origin + '/auth/v1';
const uuid = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const rpcName = 'admin_get_marketplace_dispatch_outcome';

function parseCandidate(token) {
  if (typeof token !== 'string' || token.length > 8185 || !/^[\w-]+\.[\w-]+\.[\w-]+$/.test(token)) return null;
  try {
    const c = JSON.parse(Buffer.from(token.split('.')[1], 'base64url').toString('utf8'));
    return c?.iss === issuer && c.aud === 'authenticated' && c.role === 'authenticated'
      && typeof c.sub === 'string' && uuid.test(c.sub) && Number.isSafeInteger(c.exp)
      && c.exp > Date.now() / 1000 ? c : null;
  } catch { return null; }
}

export function createVrixoraRadarAuthenticator({ projectId, publishableKey, hasGrant, fetchImpl = globalThis.fetch } = {}) {
  const project = typeof projectId === 'string' && uuid.test(projectId) ? projectId.toLowerCase() : null;
  const configured = project && typeof publishableKey === 'string' &&
    /^sb_publishable_[\w-]{16,160}$/.test(publishableKey) && typeof hasGrant === 'function' && typeof fetchImpl === 'function';
  return async function authenticate(token, signal) {
    const claims = configured && parseCandidate(token);
    if (!claims) return null;
    const bounded = signal ? AbortSignal.any([signal, AbortSignal.timeout(5000)]) : AbortSignal.timeout(5000);
    const request = (path, data) => fetchImpl(new URL(path, origin), {
      method: data === undefined ? 'GET' : 'POST', redirect:'error', signal:bounded,
      headers:{apikey:publishableKey, Authorization:'Bearer '+token, Accept:'application/json',
        ...(data === undefined ? {} : {'Content-Type':'application/json'})},
      ...(data === undefined ? {} : {body:JSON.stringify(data)}),
    });
    // Decoded claims are only a preflight; the fixed Auth origin validates the caller token.
    const identity = await request('/auth/v1/user');
    if ([400,401,403].includes(identity.status)) return null;
    if (!identity.ok) throw new Error('AUTH_UNAVAILABLE');
    const user = await identity.json();
    if (user?.id !== claims.sub || user?.role !== 'authenticated') return null;

    const denied = {id:claims.sub,role:'authenticated',projectId:project,capabilities:[]};
    // Independent trusted store. Signed role claims and marketplace.view alone do not grant access.
    if (await hasGrant({operatorId:claims.sub,projectId:project,capability:'radar.read'}, bounded) !== true) return denied;
    const permissions = await request('/rest/v1/rpc/get_my_project_permissions',{target_project_id:project});
    const response = await permissions.json().catch(()=>null);
    if ([401,403].includes(permissions.status) || response?.code === '42501') return denied;
    if (!permissions.ok || !Array.isArray(response)) throw new Error('PERMISSIONS_UNAVAILABLE');
    if (!response.some(x=>x?.permission_code === 'marketplace.view')) return denied;
    return {...denied,capabilities:['radar.read'],rpc:async (name,args)=>{
      // Rebuild parameters, not arbitrary paths, RPC names or forwarded input.
      if (name !== rpcName || args?.target_project_id !== project ||
          typeof args?.target_job_id !== 'string' || !uuid.test(args.target_job_id)) {
        return {data:null,error:{code:'42501'}};
      }
      const result = await request('/rest/v1/rpc/'+rpcName,{
        target_project_id:project,target_job_id:args.target_job_id.toLowerCase(),
      });
      const value = await result.json().catch(()=>null);
      return result.ok ? {data:value,error:null} : {
        data:null,error:{code:[401,403].includes(result.status) || value?.code === '42501' ? '42501' : 'UPSTREAM'},
      };
    }};
  };
}
