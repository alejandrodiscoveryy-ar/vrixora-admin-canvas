# Prueba de estrés de TukTuk: aceptación y liquidación

## Qué prueba

La prueba de estrés es parte del workflow existente de concurrencia de cartera. Ejecuta en PostgreSQL 17 desechable de CI (2 CPU, 2 GiB, máximo 110 conexiones, red deshabilitada y ningún puerto publicado) **las funciones SQL reales del fixture canónico de aceptación y liquidación de cartera**, con tablas y conductores sintéticos, no un modelo de JavaScript. Ninguna llamada a producción, Supabase remoto, GPS, WhatsApp, App Store, Mapbox ni FCM. No provisiona un proyecto Supabase ni requiere un plan o credencial adicional. El contenedor se destruye al terminar, incluso si falla. Se aplica solo como prueba de CI, no se despliega en la aplicación.

Escalones 10, 20, …, 100 conductores distintos, cada uno con una carrera de 1.000 CUP sintética. Todas las sesiones esperan una barrera común; el observador cuenta cuántas conexiones estaban esperando antes de liberarla. Por conductor: acepta, repite exactamente la aceptación, simula el avance de estado y registro de valoración como el fixture, liquida con el núcleo SQL y repite el cierre. Se comprueba una asignación, una reserva consumida y un único débito de 150 CUP por carrera; no se compran ni transfieren fondos reales. Una prueba separada de 10 contendientes por la misma carrera debe producir un ganador y una sola reserva, sin débito aún.

## Métricas y criterio

- Sesiones observadas en la barrera, completadas, fallidas; p95 y p99 del tiempo SQL total; p95 de aceptación, reintento y cierre. Los tiempos de cliente incluyen el arranque de Docker/psql y la barrera, se registran aparte.
- Stop al primer escalón con fallo inesperado, timeout, concurrencia incompleta o p95 SQL ≥ 2 s. No se aumenta carga después del corte ni se reintenta automáticamente. Los invariantes fallidos hacen fallar CI. El límite de 100 es un techo del test, no una extrapolación. Si no hay corte, sólo se certifica que el fixture superó 100 sesiones concurrentes en las condiciones medidas.
- Informe JSONL en artefacto `tuktuk-wallet-stress-results`. Registrar el último escalón completamente observado y motivo de corte. No confundir un error SQL o la incapacidad del runner para abrir 100 procesos con saturación de PostgreSQL. Los resultados no representan una muestra de uso real ni un SLA.

## Límites de interpretación

La prueba usa un subconjunto del esquema y adaptadores de cartera de la verificación existente: alta de una carrera, rotación GPS/radar, RLS de cliente, ruta/tarifa, actualización Android y red real no son idénticos al despliegue. El avance de estado y la valoración son preparación de fixture. No certifica el código íntegro de Confort, cron, push o el ciclo completo de carreras, ni los recursos compartidos de Supabase. Se complementa con el medidor de solo lectura en Salud y la observación pasiva de carreras reales. Para determinar capacidad real de infraestructura con carga de extremo a extremo haría falta un entorno equivalente aislado y autorización de su coste, o datos reales de operación. Nunca forzar la saturación de producción, ni generar viajes ficticios o avisos reales.
