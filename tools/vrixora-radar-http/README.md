# Vrixora Radar: contrato HTTP local (inactivo)

Primera fase del acceso de solo lectura. No se registra ninguna ruta, no hay autenticador de producción y no se necesitan credenciales para ejecutar las pruebas.

```powershell
node --test tools/vrixora-radar-http/*.test.mjs
```

- GET con un único `job_id` UUID; el servidor debe fijar el proyecto TukTuk en su configuración verificada. El solicitante no puede indicar un proyecto.
- El autenticador inyectado debe comprobar firma, vigencia, emisor y audiencia del token por solicitud, resolver la capacidad `radar.read` para el operador y proyecto exactos y enlazar la llamada RPC con el JWT del mismo usuario. Un cliente privilegiado, una clave de servicio o una sesión compartida no cumplen el contrato.
- La única RPC admitida, `admin_get_marketplace_dispatch_outcome`, vuelve a comprobar `marketplace.view` en PostgreSQL y filtra por el proyecto y la carrera exactos (migración `20261207115000_marketplace_dispatch_outcome.sql`).
- Respuesta únicamente con `outcome` y `evaluated_at`. Ambos nulos significan que no hay evidencia disponible para el solicitante; no afirman que la carrera no exista ni que una notificación se haya entregado.
- Antes de publicar: fijar/revisar la vinculación del proyecto TukTuk; integrar autenticación institucional y concesión revocable de capacidad, limitar frecuencia y duración en el servidor y probar con roles independientes y fixtures de dos proyectos. Sin WhatsApp, webhooks ni transporte MCP remoto en esta fase.

El adaptador local `supabase-auth.mjs` verifica la identidad contra Auth del proyecto, exige una concesión independiente exacta y después consulta `get_my_project_permissions` con la misma sesión. Solo acepta una clave publicable `sb_publishable_`, más JWT institucional de audiencia autenticada. No hay configuración, proveedor de concesiones ni rutas montadas; sin proveedor confiable la autenticación se deniega. La integración deberá probar en staging el formato real de los tokens, claves publicables, expiración/revocación de acceso y que el proveedor de concesiones respete la cancelación de la solicitud.
