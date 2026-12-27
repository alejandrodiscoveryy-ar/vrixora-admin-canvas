// VRIXORA PWA cache + dedicated, authenticated-admin FCM push notifications.
const CACHE_VERSION = "v6";
const APP_CACHE = `vrixora-admin-pwa-${CACHE_VERSION}`;
const ADMIN_PUSH_KINDS = new Set([
  "admin_marketplace_new_job", "admin_marketplace_new_driver", "admin_marketplace_pending_job", "admin_marketplace_pickup", "admin_marketplace_cancellation", "admin_system_health",
]);
let firebaseMessagingReady = false;
const ESSENTIAL_ASSETS = [
  "/offline.html", "/manifest.webmanifest", "/favicon.png", "/apple-touch-icon.png",
  "/icon-192.png", "/icon-512.png", "/icon-maskable-192.png", "/icon-maskable-512.png",
  "/brand/vrixora-mark.jpg", "/brand/vrixora-lockup.jpg",
];

self.addEventListener("install", (event) => {
  // Ensure the reviewed worker replaces the old handler even if Admin stays open.
  // Never activate a new worker unless its offline assets were cached successfully.
  event.waitUntil(caches.open(APP_CACHE)
    .then((cache) => cache.addAll(ESSENTIAL_ASSETS))
    .then(() => self.skipWaiting()));
});
self.addEventListener("activate", (event) => {
  event.waitUntil(caches.keys().then((keys) =>
    Promise.all(keys.filter((key) => key !== APP_CACHE).map((key) => caches.delete(key)))));
  self.clients.claim();
});
self.addEventListener("message", (event) => {
  if (event.data?.type === "SKIP_WAITING") self.skipWaiting();
  if (event.data?.type === "VRIXORA_FCM_DIAGNOSTIC") {
    event.ports?.[0]?.postMessage({
      type: "VRIXORA_FCM_DIAGNOSTIC", firebaseReady: firebaseMessagingReady,
    });
  }
});

function safeTarget(raw) {
  try {
    const url = new URL(typeof raw === "string" ? raw : "/admin/proyectos", self.location.origin);
    if (url.origin === self.location.origin && url.pathname.startsWith("/admin/proyectos")) return url.toString();
  } catch { /* invalid URL */ }
  return new URL("/admin/proyectos", self.location.origin).toString();
}

function adminAlertTarget(data, raw) {
  const project = typeof data?.project_id === "string" ? data.project_id : "";
  const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  if (!uuid.test(project)) return safeTarget(raw);
  if (data.kind === "admin_system_health") return safeTarget(`/admin/proyectos/${encodeURIComponent(project)}/salud`);
  const base = `/admin/proyectos/${encodeURIComponent(project)}/trabajos`;
  if (data.kind === "admin_marketplace_new_driver" && uuid.test(data.driver_id || "")) {
    return safeTarget(`${base}?vista=conductores&conductor=${encodeURIComponent(data.driver_id)}`);
  }
  if (ADMIN_PUSH_KINDS.has(data.kind) && uuid.test(data.job_id || "")) {
    return safeTarget(`${base}?vista=trabajos&carrera=${encodeURIComponent(data.job_id)}`);
  }
  return safeTarget(raw);
}

// Registered BEFORE Firebase to avoid its default click handler stealing navigation.
self.addEventListener("notificationclick", (event) => {
  // Resolve FCM's automatic notification link ourselves: this listener is
  // registered before Firebase's own click listener and must not open two tabs.
  event.stopImmediatePropagation();
  event.notification.close();
  const fcmData = event.notification.data?.FCM_MSG;
  const destination = adminAlertTarget(
    fcmData?.data || {}, event.notification.data?.url || fcmData?.data?.url || fcmData?.fcmOptions?.link,
  );
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    const existing = windows.find((item) => new URL(item.url).origin === self.location.origin);
    if (existing) {
      if ("navigate" in existing) await existing.navigate(destination);
      if ("focus" in existing) return existing.focus();
    }
    return self.clients.openWindow(destination);
  })());
});

// Existing non-FCM push fallback; skip Firebase payloads to avoid duplicate alerts.
self.addEventListener("push", (event) => {
  let payload;
  try { payload = event.data?.json?.() || {}; } catch { return; }
  const data = payload.data || {};
  if (ADMIN_PUSH_KINDS.has(data.kind)) {
    const eventTime = Date.parse(data.event_created_at || "");
    if (Number.isFinite(eventTime) && Date.now() - eventTime >= 600_000) return;
    // Firebase itself displays webpush.notification in the background. Only
    // display a fallback when the Firebase compat SDK failed to initialize.
    if (firebaseMessagingReady) return;
    const notification = payload.notification || {};
    event.waitUntil(self.registration.showNotification(
      notification.title || data.title || "VRIXORA: alerta operativa", {
        body: notification.body || data.body || "Hay una operacion que requiere atencion.",
        icon: "/icon-192.png", badge: "/favicon.png",
        tag: `vrixora:${data.kind}:${data.job_id || data.driver_id || data.notification_id || 'admin'}`,
        requireInteraction: false,
        timestamp: Date.parse(data.event_created_at || "") || Date.now(),
        data: { url: adminAlertTarget(data, data.url) },
      },
    ));
    return;
  }
  if (payload.from || payload.fcmMessageId || data.kind) return;
  const title = typeof payload.title === "string" ? payload.title : "VRIXORA Admin";
  const iconUrl = typeof payload.iconUrl === "string" ? payload.iconUrl : "";
  event.waitUntil(self.registration.showNotification(title, {
    body: typeof payload.body === "string" ? payload.body : "",
    icon: iconVariantUrl(iconUrl, "pwa-192.png") || "/icon-192.png",
    badge: iconVariantUrl(iconUrl, "notification-96.png") || "/favicon.png",
    data: { url: safeTarget(payload.url) }, tag: payload.tag,
  }));
});

// Pinned compat version matches the known working TukTuk Conductor FCM worker.
try {
importScripts("https://www.gstatic.com/firebasejs/12.17.0/firebase-app-compat.js");
importScripts("https://www.gstatic.com/firebasejs/12.17.0/firebase-messaging-compat.js");
firebase.initializeApp({
  apiKey: "AIzaSyAVDRuwMJZStQGCqHRGMuoNydCbG3JeUIo",
  authDomain: "tuktuk-control-9e74c.firebaseapp.com",
  projectId: "tuktuk-control-9e74c",
  storageBucket: "tuktuk-control-9e74c.firebasestorage.app",
  messagingSenderId: "835856456604",
  appId: "1:835856456604:web:f9ce95c62e04f050fec659",
});
const messaging = firebase.messaging();
messaging.onBackgroundMessage((payload) => {
  const data = payload.data || {};
  if (!ADMIN_PUSH_KINDS.has(data.kind)) return;
  const eventTime = Date.parse(data.event_created_at || "");
  if (Number.isFinite(eventTime) && Date.now() - eventTime >= 600_000) return;
  // FCM already displays an incoming webpush.notification. Display manually
  // only for legacy/data-only pushes, preventing two Windows alerts.
  if (payload.notification) return;
  const projectId = data.project_id || "";
  const fallback = `/admin/proyectos/${encodeURIComponent(projectId)}/trabajos`;
  return self.registration.showNotification(data.title || "Vrixora: alerta operativa", {
    body: data.body || "Hay una operación que requiere atención.",
    icon: "/icon-192.png", badge: "/favicon.png",
    tag: `vrixora:${data.kind}:${data.job_id || data.driver_id || data.notification_id || 'admin'}`,
    requireInteraction: false,
    timestamp: Date.parse(data.event_created_at || '') || Date.now(),
    renotify: true,
    data: { url: adminAlertTarget(data, data.url || fallback) },
  });
});
firebaseMessagingReady = true;
} catch (error) {
  // Offline PWA should still install even if Firebase CDN is temporarily unavailable.
  console.warn("Background push unavailable; offline shell stays active", error);
}

function iconVariantUrl(masterUrl, name) {
  const match = masterUrl.match(/^(.*\/favicon-([0-9a-f-]{36}))\.png(?:\?.*)?$/i);
  return match ? `${match[1]}/${name}` : "";
}

self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET") return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  if (request.mode === "navigate") {
    event.respondWith(fetch(request).catch(async () =>
      (await caches.match("/offline.html")) || Response.error()));
    return;
  }
  // App scripts/styles must check the network before the PWA cache.
  // Otherwise a cached old bundle can keep showing a previous release.
  if (request.destination === "script" || request.destination === "style") {
    event.respondWith((async () => {
      try {
        const response = await fetch(request);
        if (response.ok) {
          const cache = await caches.open(APP_CACHE);
          await cache.put(request, response.clone());
        }
        return response;
      } catch {
        return (await caches.match(request)) || Response.error();
      }
    })());
    return;
  }
  // Fonts and other fixed offline assets remain cache-first.
  const cacheableDestinations = new Set(["font", "worker"]);
  if (!cacheableDestinations.has(request.destination) && !ESSENTIAL_ASSETS.includes(url.pathname)) return;
  event.respondWith(caches.match(request).then((cached) => cached || fetch(request)
    .then((response) => {
      if (response?.ok) caches.open(APP_CACHE).then((cache) => cache.put(request, response.clone()));
      return response;
    }).catch(() => Response.error())));
});
