# Configuración de flota propia por el propietario (candidate, no deploy)

Esta fase añade un único panel compacto en Acceso de la Ficha 360 de la empresa seleccionada. No cambia diseño, lista, mapa, contratos, carreras ni billeteras. El flag independiente `VITE_EMPRESAS_OWN_FLEET_CONFIG_ENABLED` se mantiene apagado; el candidato SQL no se instala automáticamente ni concede nuevos grants. Las tablas own-fleet previas ya constan en las cinco migraciones registradas; no reaplicarlas.

## Preparación y cambios auditados

El propietario real, además de `marketplace.manage` y los permisos de administración verificados por el guard existente, puede preparar la organización vinculada por ID, identidad Google existente y vehículo. El registro de preparación conserva actor/fecha; no activa staff, entitlement, ni portal. El nuevo RPC de lectura devuelve exclusivamente la empresa seleccionada y datos necesarios de su flota; no entrega información de otra empresa. Staff responsable se distingue del acceso al portal, y conductor propio no equivale a conductor marketplace. Preparación física existente valida matrícula, contraparte nativa única y atestación; no reserva vehículo.

Cada cambio de estado exige, además, razón, confirmación explícita, UUID idempotente, versión esperada y estado anterior. El propietario no proporciona identidad de actor; se deriva del servidor. El evento conserva actor/fecha, transición, razón, solicitud y revisión. El reintento exacto devuelve el mismo evento; otro payload o versión obsoleta falla. Las tablas privadas no son consultables directamente. Los estados revocado/retirado no se reabren automáticamente. Habilitar entitlement requiere responsable Google activo; activar vehículo exige identidad física vigente. Revocar conductor, retirar vehículo o deshabilitar entitlement se bloquea durante una ocupación activa: cerrar la jornada normalmente antes de cambiar permisos, no fabricar entrega ni dejar custodia varada. Un procedimiento de recuperación de emergencia por propietario sigue siendo una fase distinta. La política global de ejecución sigue desactivada, no se toca GPS ni se concede autorización portal; un responsable de portal necesita su propio vínculo habilitado. Una suspensión general de empresa con jornada activa debe coordinar cierre y revocación own antes de suspender.

## Release posterior sujeto a autorización

Sólo después de aplicar el candidato exacto, comprobar RLS/tabla vacía y validar la interfaz, se revisaría el grant estrecho de ejecución al rol autenticado para los pares siguientes, siempre con el guard owner-only dentro. No es una instrucción para ejecutar ahora. Mantener anon/service_role sin acceso y tablas sin SELECT/DML. No conceder RPCs de operación, portal, staff, receipts ni GPS como parte de esta preparación.

- `public.tuktuk_fleet_config_read_v1(uuid,uuid)` y `app_private.tuktuk_own_fleet_config_read_v1(uuid,uuid)`.
- `public.tuktuk_fleet_config_change_v1(uuid,uuid,uuid,text,uuid,integer,text,text,text,uuid,boolean)` y `app_private.tuktuk_own_fleet_config_change_v1(uuid,uuid,uuid,text,uuid,integer,text,text,text,uuid,boolean)`.
- `public.tuktuk_fleet_prepare_org_v1(uuid,uuid,text,uuid)` y `app_private.tuktuk_logistics_prepare_org_v1(uuid,uuid,text,uuid)`.
- `public.tuktuk_fleet_prepare_staff_v1(uuid,uuid,text,text)` y `app_private.tuktuk_own_fleet_prepare_staff_email_v1(uuid,uuid,text,text)`.
- `public.tuktuk_fleet_prepare_vehicle_v1(uuid,uuid,text,text,bigint,integer,integer,integer)` y `app_private.tuktuk_own_fleet_prepare_vehicle_v1(uuid,uuid,text,text,bigint,integer,integer,integer)`.
- `public.tuktuk_fleet_physical_lookup_v1(uuid,uuid,uuid,text)` y `app_private.tuktuk_own_fleet_physical_lookup_v1(uuid,uuid,uuid,text)`.
- `public.tuktuk_fleet_prepare_physical_identity_v1(uuid,uuid,uuid,uuid,text,text,boolean)` y `app_private.tuktuk_own_fleet_prepare_physical_identity_v1(uuid,uuid,uuid,uuid,text,text,boolean)`.

Los permisos de acceso real a cada empresa, el derecho a usar la plataforma, la política de ejecución, lectura de operador, subida/lectura de comprobantes y consentimiento GPS se liberan separadamente con cuentas propias verificadas y datos reales. No publicar APK.
