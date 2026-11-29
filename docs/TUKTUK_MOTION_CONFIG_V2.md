# Configuración remota GPS y seguimiento — V2

## Evidencia de producción y código
- marketplace_customer_fleet_presence_v2: posición recibida y capturada dentro de 5 min.
- marketplace_customer_tracking_snapshot: coordenada capturada dentro de 120 s; fresca dentro de 60 s.
- marketplace_autopickup_from_driver_location: captura <=45 s de antigüedad, <=15 s futura, precisión <=35 m, radio 90 m, permanencia >=12 s, ventana de 120 s.
- MarketplaceOperationalLocationPolicy: muestreo disponible 120 s, Android disponible 60 s, activo 15 s; heartbeat disponible 120 s y activo 30 s; distancia 75/15 m; frescura de fix 120/45 s. Aviso y watchdog independientes. No se alteran sus límites de frescura.
- marketplace_jobs.dart: presencia 120 s, recuperación de ofertas en primer plano 30 s; los eventos push siguen siendo prioritarios.
- marketplace_customer_tracking.dart: polling 10 s, detención al finalizar. No sustituir con datos antiguos.

## Rango candidato (no certificado por pruebas de campo)
| Aplicación / parámetro | Inicial | Mín. | Máx. |
|---|---:|---:|---:|
| Conductor disponible: muestreo web (s) | 120 | 90 | 150 |
| Conductor disponible: intervalo Android (s) | 60 | 45 | 75 |
| Conductor disponible: heartbeat GPS (s) | 120 | 90 | 150 |
| Conductor disponible: distancia (m) | 75 | 50 | 100 |
| Conductor activo: muestreo (s) | 15 | 10 | 15 |
| Conductor activo: heartbeat (s) | 30 | 20 | 30 |
| Conductor activo: distancia (m) | 15 | 10 | 15 |
| Conductor: recuperación ofertas (s) | 30 | 15 | 30 |
| Conductor: heartbeat presencia (s) | 120 | 90 | 180 |
| Cliente: tracking (s) | 10 | 5 | 10 |

Los máximos activos no degradan la configuración existente. El margen disponible es una hipótesis de ingeniería, no una garantía frente a sensores, red o suspensión de Android. No se aumenta frescura aceptada ni se alteran criterios de llegada, precisión, asignación, saldo, suspensión, autenticación o expiración. No se incrementará ninguna frecuencia en producción sin observar recursos.

## Compatibilidad
V1 exige exactamente sus claves; no ampliarla silenciosamente. V2 usa historial separado, misma autorización settings.manage y comparación de revisión. get_tuktuk_runtime_bundle_v2 entrega los dos contratos en una sola lectura; los consumidores anteriores siguen consultando V1. Sin nueva conexión Realtime ni consultas adicionales periódicas. La UI debe distinguir segundos de metros y estado disponible/activo, mostrar revisiones y no activar ajustes antes de validar consumidores.

## Integración y aceptación
1. Completar V1 CI, publicación WebApp y validaciones.
2. Ejecutar pruebas V2 aisladas. Autorizar expresamente el despliegue de V2.
3. Aplicar valores V2 a política y temporizadores con defaults, caché validada, renovación única y fallback V1 en servidores anteriores. No reiniciar stream GPS activo por cambios remotos; aplicar nueva configuración de adquisición al siguiente inicio seguro (preferentemente transición a disponible o nuevo servicio). Los heartbeat y distancias activos deben quedar fijados al inicio de cada carrera; evitar alterar una carrera en curso. Sin suprimir recuperación inmediata, manual o por push.
4. Pruebas de límites, dispositivos y red intermitente, ubicación estacionaria y movimiento, recepción de oferta sin push, claxon manual y automático, seguimiento cliente, cambios de estado y rollback. Medir batería, carga, latencia y GPS reciente por separado. Validar WebApps antes de APK; probar Android real para servicio en segundo plano y permisos.
5. Publicar un único lanzamiento Android cuando las pruebas justifiquen hacerlo.

El SQL de esta rama es candidato aislado, no una migración ejecutada.
