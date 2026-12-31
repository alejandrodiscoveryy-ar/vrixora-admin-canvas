# Seguimiento Empresas v1 — diseño integrado con la operación existente

Estado: código candidato. No migración aplicada, no grants, no publicación GPS ni datos de clientes. Comprobación agregada de producción: 0 políticas directas habilitadas, 0 ejecuciones directas, 0 accesos empresa habilitados, 0 políticas intake habilitadas y 0 tablas own-fleet.
El mapa consume una sola proyección `TrackingSnapshot` con las modalidades `contracted` y `own`.
La vista se comparte entre Empresas (tenant exacto) y Administración (permiso del proyecto, global o por empresa).
Las rutas se distinguen por estado, número y trazo; el conductor se filtra con una acción.
El fondo vial se carga del activo OSM local; no se envían coordenadas a Mapbox ni a geocodificadores.
Los kilómetros/minutos son del plan comprobado, no lecturas de odómetro ni tiempo real.

## Directo

El registro manual de jornadas NO es la fuente de asignación, entrega o ubicación.
El candidato consulta vínculos de ejecución, selección y aceptación de cotización exactos, prueba de ruta, paradas y recibos confirmados.
El GPS general solo se muestra tras inicio real, ocupación exclusiva no liberada, identidad y vehículo elegibles, consentimiento explícito por ejecución revocable, y posición posterior al inicio/consentimiento, de menos de 90 s y precisión hasta 300 m. El GPS se retira al cierre, revocación o error; la lista se consulta cada 30 s solo visible. Al seleccionar una ejecución activa, una consulta focal mínima cada 8 s devuelve únicamente la posición exacta de esa ejecución, sin geometría, paradas ni otros conductores; no hay consultas focales si está cerrada, al volver a la lista o al ocultar la pestaña. El marcador se retira al perder autorización/posición; el GPS del conductor debe venir del heartbeat activo autorizado.
No se crean cargos, carreras públicas, reservas, envíos de avisos ni solicitudes automáticas. No APK.
No hay recibos ni ejecución real para una previsión de entregas: se excluye del mapa.

## Activación y dependencias

1. Validar en PostgreSQL 17 y con esquema exacto de producción (la prueba aislada mínima no sustituye la revisión de políticas ni el flujo real).
2. Incorporar WebApp Conductor: acción explícita "Compartir mi ubicación con la empresa durante esta jornada" tras inicio real; permitir detener compartir, aclarar finalidad, no reutilizar consentimiento entre jornadas. El RPC privado propuesto no está concedido. Validar interbloqueo nativo, gestión de revocación, cierre, visibilidad de ubicación y restricciones de proyecto.
3. Revisar permisos/grants de las dos funciones públicas invoker y sus wrappers privados; la función core jamás concede execute a authenticated, anon ni service_role. Auditar límites y planes de consulta. No aplicar el candidato anterior hasta completar el circuito y recibir autorización de publicación.
4. Activar el flag `VITE_EMPRESAS_TRACKING_V1_ENABLED` solo tras ese circuito. El componente `CompanyAdminTrackingMap` admite `projectId`, `companyId=null` (global), `userId`; montado detrás del flag exclusivamente en el acceso Seguimiento del directorio aprobado y en pestaña independiente Mapa de la Ficha360. La pestaña Mapa mantiene un estado no habilitado sin flag; no sustituye Servicios ni consulta datos privados. El servidor limita ambas lecturas a la fecha actual de La Habana. Portal actual usa acceso piloto habilitado y company ID de build fijo: la API verifica el tenant en servidor, pero el portal no permite aún seleccionar múltiples empresas de producción ni activar Mipyme sin una membresía autorizada. No modificar invitaciones o crear miembros por este trabajo.
5. Flota propia: producción todavía no contiene el esquema `tuktuk_logistics_orgs_v1` ni `tuktuk_own_fleet_*`. Son candidatos en docs/security. Orden de dependencias: foundation (org/entitlement/staff/vehicles), intake/draft, order contents, route evidence + journey segments + segment network, capacity, preselection, shared occupancy y day execution (+ driver read y receipt/evidence gateways). La organización se vincula por `transport_company_id`; no por nombre. Para la empresa, autorización de planner/dispatcher de la propia organización y entitlement activo, además del contexto autenticado de esa empresa. No unir GPS nativo por driver_id cuando su vehículo propio no tiene identidad nativa; el canal propio debe registrar posiciones nuevas vinculadas a ejecución exacta y consentimiento revocable, con cierre y caducidad. El resultado se normaliza a la misma proyección, sin nuevas tablas de pagos ni billetera. Las pruebas actuales admiten concurrencia de ambos tipos en una respuesta autorizada, pero no afirman que la adquisición de GPS ni la ejecución real own-fleet esté activa. La evidencia vial de own-fleet conserva puntos verificados y métricas de piernas, no geometría completa: mientras esta no exista, se acepta mostrar puntos sin inventar líneas, claramente etiquetados.

## Validación

- Prueba SQL aislada con tres ejecuciones sintéticas (dos conductores de empresa A y una de B), autorización tenant, Admin global, entrega confirmada, falta de consentimiento, liberación de ocupación y revocación. Candidato ejecutado localmente en PGlite; CI PG17 adicional.
- Modelo: flota mixta, cross-tenant, duplicados, GPS cerrado/caducado/futuro, previsión sin rutas y fecha Habana. Smoke local con bundle esbuild y assert Node, CI Bun adicional.
- Sin revisión visual real del mapa ni autorización de producción todavía. La pantalla utiliza tokens existentes y mapa local; comprobar móvil/escritorio (360/390/768/1440), ambos temas, error, desconexión, selector, lectura GPS y privacidad antes de activarla.
