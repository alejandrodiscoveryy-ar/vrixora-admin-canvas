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

El manifiesto separado `tuktuk-company-own-fleet-configuration-owner-release-candidate.sql` contiene exactamente esos 14 GRANT EXECUTE a authenticated, en una transacción, sin DML ni otro grant. CI lo comprueba sólo sobre el fixture aislado: owner real pasa; otro administrador con permisos, gerente/tenant y anon no pueden preparar ni alterar. La UI sólo aparece si la bandera de configuración está explícitamente en true, el origin/ref/project son exactos y el actor autenticado cuenta con permisos y owner ID. Tras una release autorizada, comprobar en Admin con sesión del propietario: abrir Ficha 360 → Acceso → Flota propia → Gestionar; readback de empresa seleccionada retorna org null si no ha sido preparada, y ninguna organización, staff, vehículo, entitlement, acceso portal, GPS o jornada se crea por leer. Inspeccionar ACL 14 funciones owner-only autenticado, anon/service_role no, tabla RLS sin permisos; owner podrá introducir datos y confirmar acciones individualmente bajo audit, sin que la mera publicación o el grant habilite una identidad.

## Release verificada del propietario (2026-12-31)

La DDL de configuración y el manifiesto de permisos estrecho fueron aplicados exactamente una vez, con readback 14 RPC owner-only authenticated, 0 unsafe anon/service, RLS audit sin permiso tabla, org/staff/entitlement/eventos 0, interlock false. Archivos exactos de historial:
- `supabase/migrations/20261231163714_tuktuk_own_fleet_configuration_v1.sql` SHA256 `907d87d7332739eb8f602af1a01b096806fb29485e1a5d3b356088623bd80091`
- `supabase/migrations/20261231163720_tuktuk_own_fleet_configuration_owner_release_v1.sql` SHA256 `fde6cb12a4d41fdfc8ed088ae2da18286e8a246c9ea5a91af3422bad43ea4b73`

La UI de preparación owner está habilitada exclusivamente para URL Supabase/ref, origen y proyecto de producción exactos, permisos members.manage/marketplace.manage y owner ID verificado contra Auth y proyecto. VITE_EMPRESAS_OWN_FLEET_CONFIG_ENABLED=false (o valor no reconocido) es kill switch. No se llama a config_read automáticamente al abrir ficha, sólo al pulsar Gestionar; no hay DML automático. El propietario puede introducir y confirmar datos, pero la liberación no habilita proveedor/claim/portal, flota/entitlement, política de ejecución, consentimientos GPS ni identidad en sí. No reaplicar.
