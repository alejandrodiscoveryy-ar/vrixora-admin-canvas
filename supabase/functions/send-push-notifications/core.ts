export const DEFAULT_BATCH_LIMIT = 100;
export const MIN_BATCH_LIMIT = 1;
export const MAX_BATCH_LIMIT = 500;
export const DEFAULT_MAX_BATCHES = 10;
export const MAX_BATCHES = 20;
export const DEFAULT_CONCURRENCY = 8;
export const MAX_CONCURRENCY = 20;
export const DEFAULT_TIME_BUDGET_MS = 45_000;
export const MAX_TIME_BUDGET_MS = 50_000;
export const MAX_ATTEMPTS = 5;
export const DRIVER_PRIVATE_NOTICE_KIND = "tuktuk_driver_private_notice";

export function driverPrivateNoticeAllowed(
  mode: string | undefined, pilotProject: string | undefined, pilotUser: string | undefined,
  project: string, user: string, releaseMode: unknown,
): boolean {
  if (mode === "rollout") return releaseMode === "rollout";
  const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
  return mode === "pilot" && releaseMode === "pilot" &&
    !!pilotProject && !!pilotUser && uuid.test(pilotProject) && uuid.test(pilotUser) &&
    project === pilotProject && user === pilotUser;
}
export const TUKTUK_CONDUCTOR_ANDROID_PACKAGE = "com.alejandrocruz.tuktukcontrol";

const ADMIN_WEB_PUSH_KINDS = new Set([
  "admin_marketplace_new_job", "admin_marketplace_new_driver", "admin_marketplace_pending_job", "admin_marketplace_pickup", "admin_marketplace_cancellation", "admin_system_health",
]);

export type WorkerOptions = {
  limit: number;
  maxBatches: number;
  concurrency: number;
  timeBudgetMs: number;
};

export type FcmResult = {
  ok: boolean;
  invalid: boolean;
  permanent: boolean;
  error: string | null;
};

export function parseWorkerOptions(value: unknown): WorkerOptions {
  const body = value && typeof value === "object" ? value as Record<string, unknown> : {};
  return {
    limit: boundedInteger(body.limit, DEFAULT_BATCH_LIMIT, MIN_BATCH_LIMIT, MAX_BATCH_LIMIT, "limit"),
    maxBatches: boundedInteger(body.max_batches, DEFAULT_MAX_BATCHES, 1, MAX_BATCHES, "max_batches"),
    concurrency: boundedInteger(body.concurrency, DEFAULT_CONCURRENCY, 1, MAX_CONCURRENCY, "concurrency"),
    timeBudgetMs: boundedInteger(body.time_budget_ms, DEFAULT_TIME_BUDGET_MS, 1_000, MAX_TIME_BUDGET_MS, "time_budget_ms"),
  };
}

function boundedInteger(value: unknown, fallback: number, min: number, max: number, field: string): number {
  if (value === undefined || value === null) return fallback;
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value < min || value > max) {
    throw new Error(`${field} must be an integer between ${min} and ${max}`);
  }
  return value;
}

export async function constantTimeSecretEquals(actual: string, expected: string): Promise<boolean> {
  if (!actual || !expected) return false;
  const encoder = new TextEncoder();
  const [actualHash, expectedHash] = await Promise.all([
    crypto.subtle.digest("SHA-256", encoder.encode(actual)),
    crypto.subtle.digest("SHA-256", encoder.encode(expected)),
  ]);
  const a = new Uint8Array(actualHash);
  const b = new Uint8Array(expectedHash);
  let difference = a.length ^ b.length;
  for (let index = 0; index < Math.max(a.length, b.length); index++) {
    difference |= (a[index] ?? 0) ^ (b[index] ?? 0);
  }
  return difference === 0;
}

export function classifyFcmFailure(status: number, payload: unknown): FcmResult {
  const data = payload as { error?: { status?: string; message?: string; details?: Array<{ errorCode?: string }> } };
  const code = data?.error?.details?.find((item) => typeof item?.errorCode === "string")?.errorCode ??
    data?.error?.status ?? String(status);
  const invalid = code === "UNREGISTERED";
  const permanentCodes = new Set(["UNREGISTERED", "INVALID_ARGUMENT", "SENDER_ID_MISMATCH", "THIRD_PARTY_AUTH_ERROR"]);
  const permanent = permanentCodes.has(code) || (status >= 400 && status < 500 && status !== 408 && status !== 429);
  return { ok: false, invalid, permanent, error: `${code}: ${data?.error?.message ?? "FCM send failed"}`.slice(0, 500) };
}

export async function mapWithConcurrency<T, R>(
  values: readonly T[],
  concurrency: number,
  operation: (value: T) => Promise<R>,
): Promise<R[]> {
  const results = new Array<R>(values.length);
  let cursor = 0;
  const worker = async () => {
    while (true) {
      const index = cursor++;
      if (index >= values.length) return;
      results[index] = await operation(values[index]);
    }
  };
  await Promise.all(Array.from({ length: Math.min(concurrency, values.length) }, worker));
  return results;
}

export function retryDelaySeconds(attemptCount: number): number {
  return Math.min(900, 30 * (2 ** Math.max(0, attemptCount - 1)));
}

export function buildFcmMessage(
  platform: "android" | "ios" | "web",
  token: string,
  title: string,
  body: string,
  data: Record<string, string>,
  notificationKind: string,
  jobChannelVersion: number = 1,
): Record<string, unknown> {
  const driverPrivate = notificationKind === DRIVER_PRIVATE_NOTICE_KIND;
  if (driverPrivate && platform !== "android") {
    throw new Error("Private driver notices require TukTuk Conductor Android");
  }
  const message: Record<string, unknown> = { token, data };
  const gpsRecovery = notificationKind === "marketplace_gps_recovery";
  if (platform === "web") {
    const adminAlert = ADMIN_WEB_PUSH_KINDS.has(notificationKind);
    // Never change Conductor or Cliente push envelopes. Only Admin uses a
    // visible webpush.notification so the Firebase SDK can present it in Windows.
    message.webpush = adminAlert ? {
      headers: { Urgency: "high" },
      notification: {
        title, body,
        icon: "https://admin.vrixora.com/icon-192.png",
        badge: "https://admin.vrixora.com/favicon.png",
        tag: `vrixora:${notificationKind}:${data.job_id ?? data.driver_id ?? data.notification_id ?? "admin"}`,
        requireInteraction: notificationKind !== "admin_marketplace_new_driver",
      },
      fcm_options: {
        link: notificationKind === "admin_system_health" ? "https://admin.vrixora.com/admin/proyectos/dfb41cea-a812-46f2-b511-7a60bd3d78af/salud" : "https://admin.vrixora.com/admin/proyectos/dfb41cea-a812-46f2-b511-7a60bd3d78af/trabajos",
      },
    } : gpsRecovery ? {
      headers: { Urgency: "high", TTL: "300" },
    } : { headers: { Urgency: "high" } };
  } else {
    message.notification = { title, body };
    message.android = {
      priority: "high",
      ...(driverPrivate ? { restricted_package_name: TUKTUK_CONDUCTOR_ANDROID_PACKAGE } : {}),
      ...(gpsRecovery ? { ttl: "300s", collapse_key: "tuktuk_gps_recovery" } : {}),
      notification: {
        channel_id: notificationKind === "marketplace_job_available"
          ? (jobChannelVersion === 2 ? "tuktuk_nuevas_carreras_v2" : "tuktuk_nuevas_carreras_v1")
          : "tuktuk_general",
      },
    };
  }
  return message;
}
