import { getSupabaseClient } from "@/lib/supabase";
import { readScheduledAssignmentReadiness } from "@/lib/marketplace-scheduled-readiness.mjs";

export type DispatchEntityKind = "quote" | "open_offer" | "assignment" | "job" | "request";
export type DispatchReferenceMatch = {
  reference: string;
  entity_kind: DispatchEntityKind;
  entity_id: string;
  job_id: string | null;
};

export const dispatchReferencesBuildEnabled =
  import.meta.env.VITE_ENABLE_MARKETPLACE_DISPATCH_REFERENCES === "true";
const REFERENCE = /^TUK-[2-9A-HJ-NP-Z]{5}$/;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const isDispatchReference = (value: unknown): value is string =>
  typeof value === "string" && REFERENCE.test(value);

/** Accept exactly the displayed code or the driver's reply; never query partial matches. */
export function normalizeDispatchReference(value: string): string | null {
  const normalized = value.trim().toUpperCase().replace(/^YO\s+/, "");
  const candidate = normalized.startsWith("TUK-") ? normalized : "TUK-" + normalized;
  return isDispatchReference(candidate) ? candidate : null;
}

export async function readDispatchReferenceReadiness(projectId: string, actorId?: string | null): Promise<boolean> {
  if (!dispatchReferencesBuildEnabled) return false;
  const client = getSupabaseClient();
  const initial = await client.auth.getSession();
  const actor = actorId ?? initial.data.session?.user.id;
  if (initial.error || !actor || initial.data.session?.user.id !== actor) return false;
  return readScheduledAssignmentReadiness({
    actorId: actor,
    getSession: () => client.auth.getSession(),
    checkReady: async () => {
      const { data, error } = await client.rpc("admin_marketplace_dispatch_references_ready", { target_project_id: projectId });
      if (error) throw error;
      return data === true;
    },
  });
}

export async function readDispatchReference(projectId: string, kind: DispatchEntityKind, id: string): Promise<string | null> {
  if (!dispatchReferencesBuildEnabled || !UUID.test(id)) return null;
  const client = getSupabaseClient();
  const before = await client.auth.getSession();
  const actor = before.data.session?.user.id;
  if (before.error || !actor) return null;
  const { data, error } = await client.rpc("admin_get_marketplace_dispatch_reference", {
    target_project_id: projectId, target_entity_kind: kind, target_entity_id: id,
  });
  if (error) throw error;
  const after = await client.auth.getSession();
  if (after.error || after.data.session?.user.id !== actor) return null;
  if (data === null) return null;
  if (!isDispatchReference(data)) throw new Error("DISPATCH_REFERENCE_INVALID");
  return data;
}

export async function lookupDispatchReference(projectId: string, raw: string): Promise<DispatchReferenceMatch | null> {
  const reference = normalizeDispatchReference(raw);
  if (!reference || !await readDispatchReferenceReadiness(projectId)) return null;
  const client = getSupabaseClient();
  const before = await client.auth.getSession();
  const actor = before.data.session?.user.id;
  if (before.error || !actor) return null;
  const { data, error } = await client.rpc("admin_lookup_marketplace_dispatch_reference", {
    target_project_id: projectId, target_reference: reference,
  });
  if (error) throw error;
  const after = await client.auth.getSession();
  if (after.error || after.data.session?.user.id !== actor || data == null) return null;
  if (!data || typeof data !== "object") throw new Error("DISPATCH_REFERENCE_INVALID");
  const row = data as Record<string, unknown>;
  if (row.reference !== reference || !["quote","open_offer","assignment","job","request"].includes(String(row.entity_kind))
      || typeof row.entity_id !== "string" || !UUID.test(row.entity_id)
      || (row.job_id != null && (typeof row.job_id !== "string" || !UUID.test(row.job_id)))) {
    throw new Error("DISPATCH_REFERENCE_INVALID");
  }
  return { reference, entity_kind: row.entity_kind as DispatchEntityKind, entity_id: row.entity_id,
    job_id: typeof row.job_id === "string" ? row.job_id : null };
}
