# TukTuk — servidor primero, APK excepcional

## Decisión
Una configuración central para Conductor y Cliente, con perfiles independientes. Reutilizar las tablas existentes para precios, comisiones, despacho, promociones, mapa, identidad, pagos, WhatsApp y publicaciones; no duplicar sus datos. No reemplazar reglas autorizativas del servidor.

## V1: contrato de parámetros operativos
Los valores están en segundos y conservan el comportamiento inicial de main. Límites conservadores propuestos, sujetos a validación funcional.

| App | Parámetro | Inicial | Mínimo | Máximo |
|---|---|---:|---:|---:|
| conductor | sync_interval_seconds | 1800 | 1800 | 3600 |
| conductor | financial_audit_seconds | 3600 | 3600 | 7200 |
| conductor | identity_cache_seconds | 21600 | 1800 | 21600 |
| conductor | exchange_cache_seconds | 3600 | 900 | 3600 |
| conductor | whatsapp_cache_seconds | 1800 | 300 | 1800 |
| conductor | push_registration_cache_seconds | 1800 | 300 | 1800 |
| cliente | fleet_poll_seconds | 30 | 30 | 60 |
| cliente | exchange_poll_seconds | 900 | 900 | 3600 |
| cliente | lite_support_poll_seconds | 900 | 300 | 900 |

Fuentes auditadas: Conductor record_store.dart, push_token_registration_coordinator.dart y whatsapp_settings_service.dart; Cliente marketplace_vector_map.dart, customer_eltoque_banner.dart y marketplace_customer_booking_flow.dart.

## Contrato cliente
RPC pública get_tuktuk_runtime_config_v1(target_app) devuelve schema_version=1, app, revision y values. Solo parámetros no sensibles. Revisión 0 significa valores de fábrica. Consumidores validarán esquema, app, revisión y tipos/rangos localmente; ignorarán respuestas inválidas sin sustituir la última configuración válida. Una sola consulta en inicio no bloqueante y renovación espaciada con jitter (propuesta: 30 minutos), single-flight y timeout. Cache persistente separada por app; ningún parámetro autoriza operaciones. Tras 24h sin confirmación, recuperar valores de fábrica; nunca bloquear funciones por falta de configuración. Conservar manual/urgente, reintentos, recuperación offline, cambio de cuenta y eventos de servidor. Aplicar cambios a temporizadores sin duplicarlos, sin alterar carreras activas. No añadir una conexión Realtime nueva para configuración.

## Administración
Usar permiso settings.manage del proyecto. La escritura exige la revisión esperada; los cambios crean nuevas revisiones con usuario y fecha, sin editar el historial. Restaurar una revisión anterior crea una nueva revisión. La interfaz mostrará valores vigentes, unidades, límites, estado y confirmación; no permitirá alterar claves arbitrarias. El contrato no permite parámetros de seguridad. El candidato SQL está fuera de migrations y se prueba únicamente en PostgreSQL desechable.

## V2 pendiente de auditoría específica
GPS disponible (120 s / 75 m), GPS durante servicio (30 s / 15 m, muestreo 15 s), recuperación de ofertas 30 s, presencia 120 s, seguimiento de Cliente 10 s. Evaluar conjuntamente umbrales de frescura, llegada automática, recepción de ofertas, segundo plano y vida útil de cachés. No modificar suspensión (45 s), permisos, RLS, tokens, controles financieros ni reglas de transición por configuración pública. Los precios y comisiones siguen calculándose en el servidor. Mantener cambios nativos y capacidades nuevas sujetos a compilación.

## Secuencia
1. Validar contrato SQL aislado. 2. Autorizar migración remota explícitamente. 3. Consumidores Conductor/Cliente con pruebas y valores de fábrica; panel Admin. 4. Validar WebApps, restauración, red intermitente y ausencia de regresiones. 5. Compilación Android solo cuando las pruebas lo justifiquen. Las APK actuales no consumirán el nuevo contrato hasta incorporar los consumidores en una actualización.
