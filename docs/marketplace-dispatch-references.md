# Referencias públicas de despacho TukTuk

## Alcance

La referencia `TUK-ABCDE` (cinco símbolos de `23456789ABCDEFGHJKLMNPQRSTUVWXYZ`) identifica una solicitud comercial en conversaciones con conductores. No contiene nombre, teléfono, dirección, UUID ni código privado de aceptación. No otorga acceso, no verifica identidad, no acepta una cotización, no asigna una carrera y no modifica estado ni dinero.

El registro privado impone unicidad global exacta del código y unicidad de la fuente por proyecto. El alfabeto de 32 símbolos se muestrea con cinco bytes criptográficos; cada colisión se resuelve con la restricción única y un reintento. No se derivan identificadores de datos personales ni se recortan UUID.

## Canonicalización y creación

* Cotización de asistencia: su ID (el antecesor original si la cotización se corrigió).
* Oferta programada abierta: su ID, antes y después de la aceptación del conductor.
* Reserva privada: su asignación original en caso de reasignación.
* Otro trabajo: el ID de su solicitud de servicio.

En producción se inspeccionaron (lectura únicamente) las funciones que publican cotizaciones de asistencia y las que convierten ofertas programadas en reservas y trabajos. Insertan solicitud/trabajo y escriben el enlace de origen en la misma transacción. La asignación de referencia emplea triggers de restricción diferidos hasta el final de la transacción, después de escribir dichos enlaces. Esto evita crear alias distintos para el trabajo y su oferta. La corrección de cotizaciones también escribe el enlace de sustitución dentro de la transacción; la resolución admite tanto el esquema antiguo sin `superseded_by_quote_id` como el nuevo. No se reconstruyen referencias de cotizaciones privadas de aceptación.

La resolución de un trabajo favorece oferta abierta > cotización > reserva privada > solicitud. Una salida y su regreso se crean como solicitudes/ofertas distintas, por tanto tienen códigos independientes. La búsqueda autorizada por código vuelve al elemento actual de la cadena de corrección/reasignación; si ya existe trabajo, devuelve su ID. Los trabajos de prueba no obtienen referencia. Si faltan vínculos, se detectan ciclos o existen orígenes de cotización ambiguos, la resolución no devuelve una referencia inventada.

Las referencias históricas se asignan perezosamente cuando un administrador autorizado las necesita, no mediante una actualización masiva. Las consultas de fuente están acotadas por proyecto/ID; la cadena de corrección usa `to_jsonb` para compatibilidad con la migración independiente. Si el volumen histórico de cotizaciones crece, revisar un índice sobre `(project_id,job_id)` y un índice específico de sucesor, sin afectar escrituras durante este piloto.

## RPC y permisos

* `admin_marketplace_dispatch_references_ready(target_project_id)`: boolean.
* `admin_get_marketplace_dispatch_reference(target_project_id,target_entity_kind,target_entity_id)`: texto o null; tipos `quote`, `open_offer`, `assignment`, `job`, `request`.
* `admin_lookup_marketplace_dispatch_reference(target_project_id,target_reference)`: JSON o null: `{reference, entity_kind, entity_id, job_id}`. `entity_id` es el elemento accionable más reciente; no incluye datos personales.
* `admin_get_marketplace_open_offer_whatsapp_payload(target_project_id,target_offer_id)`: JSON genérico de servicio más `reference`, solo oferta futura abierta, confirmada, no reclamada y con plazo vigente. Reutiliza permiso/piloto de ofertas abiertas y whitelist de municipios. No devuelve ruta exacta, notas ni datos de cliente.

Los RPC requieren administrador o propietario del proyecto, mediante el control de permisos existente. RLS está habilitada en las tablas privadas, sin acceso directo para roles anon/authenticated. La búsqueda no es pública. El RPC existente de copia para carreras inmediatas no se modifica, ni se relajan sus condiciones de disponibilidad, asignación, pruebas o prioridad protegida.

## Despliegue/rollback

La migración no inserta políticas, no activa ninguna funcionalidad, no actualiza filas existentes y no publica notificaciones. La política `app_private.marketplace_dispatch_reference_policy` debe habilitarse solamente para un proyecto tras revisión explícita. Sin fila habilitada, los triggers no generan referencias y los RPC no las entregan. Para detener la función, deshabilitar primero esa política; conservar la tabla para mantener la estabilidad de referencias ya emitidas y no reutilizar códigos. Ninguna modificación de tarifas, comisiones ni asignaciones forma parte de esta tarea.

## Verificación aislada

En un PostgreSQL desechable llamado `dispatch_fixture`, ejecutar `supabase/verification/marketplace_dispatch_references_fixture.sql` con psql y después `tests/dispatch-reference-concurrency.sh` con `DISPATCH_PG_CONTAINER` de ese contenedor. El segundo prueba dos transacciones autenticadas concurrentes sobre una cotización histórica que aún no tenía código. No ejecutar estas semillas ni pruebas en producción.
