import { useEffect, useRef, useState } from "react";

/** Transport-neutral adapter: every method must recheck the exact authenticated actor
 * and tenant before and after the RPC, and parse the returned canonical snapshot. */
export type DraftScope = Readonly<{ companyId: string; actorId: string }>;
export type ServerDraftSnapshot<T> = Readonly<{
  draftId: string; companyId: string; revision: number; state: "open" | "submitted";
  value: T; submittedIntakeId: string | null;
}>;
export type DraftMutation = Readonly<{
  action: "upsert" | "upsert_many" | "delete" | "clear" | "preference"; payload: unknown;
}>;
export type DraftItem = Readonly<{delivery:unknown;contents:unknown}>;
/** Conservative UTF-8 envelope below the server's 500k JSONB cap. A large
 * import stays atomic within each ≤50-item CAS; no partial chunk mutation. */
export function splitDraftItems(items: readonly DraftItem[]): DraftItem[][] {
  if(items.length>500)throw Error("DRAFT_IMPORT_LIMIT");
  const chunks:DraftItem[][]=[];let chunk:DraftItem[]=[];
  const bytes=(v:DraftItem[])=>new TextEncoder().encode(JSON.stringify({items:v})).byteLength;
  for(const item of structuredClone(items)) {
    if(bytes([item])>350000)throw Error("DRAFT_IMPORT_SIZE");
    if(chunk.length&&(chunk.length>=50||bytes([...chunk,item])>350000)){chunks.push(chunk);chunk=[];}
    chunk.push(item);
  }
  if(chunk.length)chunks.push(chunk);
  return chunks;
}
export type DraftCAS = Readonly<{ draftId: string; expectedRevision: number; key: string }>;
export type ServerDraftAPI<T> = {
  open(scope: DraftScope, key: string): Promise<ServerDraftSnapshot<T>>;
  read(scope: DraftScope, draftId: string): Promise<ServerDraftSnapshot<T>>;
  apply(scope: DraftScope, request: DraftCAS & DraftMutation): Promise<ServerDraftSnapshot<T>>;
  submit(scope: DraftScope, request: DraftCAS): Promise<ServerDraftSnapshot<T>>;
};
export class DraftConflictError extends Error {
  constructor() { super("DRAFT_CONFLICT"); this.name = "DraftConflictError"; }
}
export class DraftAccessError extends Error {
  constructor() { super("DRAFT_ACCESS"); this.name = "DraftAccessError"; }
}
export type DraftStatus = "disabled" | "loading" | "clean" | "saving" | "conflict" | "error";
type Request =
  | { kind: "open"; key: string; previous?: string }
  | { kind: "read"; draftId: string }
  | ({ kind: "apply"; mutation: DraftMutation } & DraftCAS)
  | ({ kind: "submit" } & DraftCAS);
type DraftRecord<T> = {
  scope: DraftScope; epoch: number; status: Exclude<DraftStatus, "disabled">;
  snapshot: ServerDraftSnapshot<T> | null; pending: Request | null;
};
type Options<T> = {
  enabled: boolean; companyId?: string | null; actorId?: string | null;
  api?: ServerDraftAPI<T>; restore: (value: T) => void;
};
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const validId = (v: unknown): v is string => typeof v === "string" && uuid.test(v);
const sameScope = (a: DraftScope, b: DraftScope) => a.companyId === b.companyId && a.actorId === b.actorId;

/** No local storage, no polling or auto-save of partial inputs. The parent calls
 * apply for each completed package or preference. On an ambiguous error the same
 * immutable request can be retried explicitly; a different payload must never
 * reuse its ID. A conflict requires an explicit fresh read before more writes. */
export function useCompanyIntakeServerDraft<T>(options: Options<T>) {
  const latest = useRef(options); latest.current = options;
  const scope = options.enabled && options.api && validId(options.companyId) && validId(options.actorId)
    ? { companyId: options.companyId, actorId: options.actorId } : null;
  const scopeKey = scope ? scope.companyId + ":" + scope.actorId : "";
  const active = useRef<{ key: string; epoch: number }>({ key: scopeKey, epoch: 0 });
  // Fail closed on the very first render of another tenant/actor, before effects.
  if (active.current.key !== scopeKey) active.current = { key: scopeKey, epoch: active.current.epoch + 1 };
  const [record, setRecord] = useState<DraftRecord<T> | null>(null);
  const current = useRef<DraftRecord<T> | null>(null);
  const mounted = useRef(false);
  const lock = useRef<{ epoch: number } | null>(null);
  const attempt = useRef(0);
  const openAttempt = useRef<{ epoch: number; key: string } | null>(null);
  const live = (epoch: number, captured: DraftScope) =>
    mounted.current && active.current.epoch === epoch && latest.current.enabled &&
    latest.current.api !== undefined && latest.current.actorId === captured.actorId &&
    latest.current.companyId === captured.companyId;

  const publish = (next: Omit<DraftRecord<T>,"epoch">, epoch: number) => {
    if (!live(epoch, next.scope)) return false;
    const scoped={...next,epoch}; current.current = scoped; setRecord(scoped); return true;
  };
  const validate = (data: ServerDraftSnapshot<T>, s: DraftScope, req: Request) => {
    if (!data || !validId(data.draftId) || data.companyId !== s.companyId ||
        !Number.isSafeInteger(data.revision) || data.revision < 0 ||
        !["open", "submitted"].includes(data.state) ||
        (data.state === "submitted" ? !validId(data.submittedIntakeId) : data.submittedIntakeId !== null)) {
      throw Error("DRAFT_RESPONSE");
    }
    if (req.kind !== "open" && data.draftId !== req.draftId) throw Error("DRAFT_SCOPE");
    if (req.kind === "open" && req.previous === data.draftId) throw Error("DRAFT_NEXT");
    if (req.kind === "apply" && (data.revision !== req.expectedRevision + 1 || data.state !== "open"))
      throw new DraftConflictError();
    if (req.kind === "submit" && (data.revision !== req.expectedRevision + 1 || data.state !== "submitted"))
      throw new DraftConflictError();
    return data;
  };

  async function call(s: DraftScope, epoch: number, req: Request, before: ServerDraftSnapshot<T> | null) {
    if (!live(epoch, s)) return false;
    const api = latest.current.api!;
    const serial=++attempt.current;
    const stillCurrent=()=>attempt.current===serial&&live(epoch,s);
    publish({ scope: s, status: req.kind === "open" || req.kind === "read" ? "loading" : "saving", snapshot: before, pending: req }, epoch);
    try {
      const result = req.kind === "open" ? await api.open(s, req.key)
        : req.kind === "read" ? await api.read(s, req.draftId)
        : req.kind === "apply" ? await api.apply(s, { draftId: req.draftId, expectedRevision: req.expectedRevision, key: req.key, ...req.mutation })
        : await api.submit(s, { draftId: req.draftId, expectedRevision: req.expectedRevision, key: req.key });
      if (!stillCurrent()) return false;
      const data = validate(result, s, req);
      if(before&&data.draftId===before.draftId&&data.revision<before.revision)throw new DraftConflictError();
      // Never restore values from an obsolete actor or tenant. The form should
      // itself be keyed by actor+tenant and hide this state while loading.
      latest.current.restore(data.value);
      return publish({ scope: s, status: "clean", snapshot: data, pending: null }, epoch);
    } catch (error) {
      if (!stillCurrent()) return false;
      const conflict = error instanceof DraftConflictError;
      const denied = error instanceof DraftAccessError;
      publish({scope:s,status:conflict?"conflict":"error",snapshot:denied?null:before,pending:conflict||denied?null:req},epoch);
      return false;
    }
  }

  useEffect(() => {
    mounted.current = true;
    const epoch = active.current.epoch;
    // React StrictMode may replay effects; retain the same open request for that
    // scope to prevent a duplicate server draft. In-flight work is invalidated.
    if (!scope) {
      current.current = null; setRecord(null); lock.current = null;
      return () => { mounted.current = false; };
    }
    if (openAttempt.current?.epoch !== epoch) openAttempt.current = { epoch, key: crypto.randomUUID() };
    const req: Request = {kind:"open",key:openAttempt.current.key};
    current.current = {scope,epoch,status:"loading",snapshot:null,pending:req}; setRecord(current.current);
    const token = {epoch}; lock.current = token;
    void call(scope,epoch,req,null).finally(() => { if(lock.current===token){lock.current=null;if(live(epoch,scope))setRecord(r=>r?{...r}:r);} });
    return () => {
      mounted.current = false; attempt.current++;
      if(lock.current===token)lock.current=null;
    };
    // Scope changes only. API/restore may have fresh identities on every render;
    // all calls capture the current adapter and recheck scope on completion.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [scopeKey]);

  function acquire(allowed: DraftStatus[]) {
    if (!scope || !live(active.current.epoch,scope)) return null;
    const r=current.current; if(!r||r.epoch!==active.current.epoch||!sameScope(r.scope,scope)||!allowed.includes(r.status)||lock.current) return null;
    const token={epoch:active.current.epoch}; lock.current=token;
    return {s:scope,epoch:token.epoch,token,r,release:()=>{if(lock.current===token){lock.current=null;if(live(token.epoch,scope))setRecord(r=>r?{...r}:r);}}};
  }
  async function applyMany(mutations: readonly DraftMutation[]) {
    const total=mutations.length; let applied=0;
    const ctx=acquire(["clean"]);
    if(!ctx)return {applied,total};
    try {
      // Take an immutable copy before any awaited request. Every new mutation
      // has its own key; the uncertain item is retained for exact manual retry.
      const immutable=structuredClone(mutations);
      for(const mutation of immutable) {
        if(!live(ctx.epoch,ctx.s))break;
        const r=current.current; const before=r?.snapshot;
        if(!r||r.status!=="clean"||!before||before.state!=="open")break;
        const ok=await call(ctx.s,ctx.epoch,{kind:"apply",draftId:before.draftId,
          expectedRevision:before.revision,key:crypto.randomUUID(),mutation},before);
        if(!ok)break;
        applied++;
      }
      return {applied,total};
    } finally {ctx.release();}
  }
  async function applyItems(items:readonly DraftItem[]) {
    let chunks:DraftItem[][];
    try {chunks=splitDraftItems(items);}catch{return {applied:0,total:items.length};}
    const result=await applyMany(chunks.map(items=>({action:"upsert_many",payload:{items}})));
    return {applied:chunks.slice(0,result.applied).reduce((count,chunk)=>count+chunk.length,0),total:items.length};
  }
  const apply=async(action:DraftMutation["action"],payload:unknown)=>
    (await applyMany([{action,payload}])).applied===1;
  async function retry() {
    const ctx=acquire(["error"]);if(!ctx)return false;
    try { return ctx.r.pending ? await call(ctx.s,ctx.epoch,ctx.r.pending,ctx.r.snapshot) : false; }
    finally {ctx.release();}
  }
  async function reload() {
    const ctx=acquire(["clean","conflict","error"]);if(!ctx)return false;
    try {
      // Explicit reload may discard an uncertain request. If the original open
      // failed, reuse that key rather than opening an unintended new draft.
      const req:Request=ctx.r.snapshot ? {kind:"read",draftId:ctx.r.snapshot.draftId}
        : {kind:"open",key:openAttempt.current?.key??crypto.randomUUID()};
      return await call(ctx.s,ctx.epoch,req,ctx.r.snapshot);
    } finally {ctx.release();}
  }
  async function submit() {
    const ctx=acquire(["clean"]);if(!ctx)return false;
    try {
      const before=ctx.r.snapshot;
      if(!before||before.state!=="open")return false;
      return await call(ctx.s,ctx.epoch,{kind:"submit",draftId:before.draftId,expectedRevision:before.revision,key:crypto.randomUUID()},before);
    } finally {ctx.release();}
  }
  async function openNext() {
    const ctx=acquire(["clean"]);if(!ctx)return false;
    try {
      const before=ctx.r.snapshot;if(!before||before.state!=="submitted")return false;
      const key=crypto.randomUUID();openAttempt.current={epoch:ctx.epoch,key};
      return await call(ctx.s,ctx.epoch,{kind:"open",key,previous:before.draftId},before);
    } finally {ctx.release();}
  }
  const visible=scope&&record&&record.epoch===active.current.epoch&&sameScope(record.scope,scope)?record:null;
  const status:DraftStatus=!scope?"disabled":visible?.status??"loading";
  const snapshot=visible?.snapshot??null;
  const canMutate=status==="clean"&&snapshot?.state==="open"&&!lock.current;
  return {snapshot,status,canMutate,canSubmit:canMutate,
    unsynced:status==="conflict"||(status==="error"&&visible?.pending!==null),
    apply,applyMany,applyItems,retry,reload,submit,openNext};
}
