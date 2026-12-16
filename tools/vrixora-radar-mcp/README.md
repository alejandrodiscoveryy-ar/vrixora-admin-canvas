# Vrixora Radar MCP (piloto local)

Una herramienta de solo lectura: `diagnosticar_radar_carrera`. Recibe los UUID del proyecto y de la carrera y devuelve el motivo registrado para la publicación actual, totales de destinatarios y avisos, y enlace a la ficha 360. Una apertura registrada no equivale a la entrega de todos los avisos. No devuelve nombres, teléfonos, ubicaciones ni IDs de conductores; no cambia carreras, no envía notificaciones y no toca la base de datos.

Usa las tres RPC administrativas de lectura existentes. Todas exigen `marketplace.view` en el proyecto, con la identidad y los permisos del usuario autenticado. No acepta una clave de servicio ni realiza consultas SQL. La versión piloto usa transporte local **stdio**, según la [guía del SDK oficial](https://ts.sdk.modelcontextprotocol.io/server). No crea un endpoint HTTP público ni se conecta automáticamente a ChatGPT.

## PowerShell

Desde esta carpeta, con Node.js 22 o posterior:

```powershell
npm ci
npm test
```

Para una prueba autorizada, configure `VRIXORA_SUPABASE_PUBLISHABLE_KEY` con la clave publicable del proyecto y `VRIXORA_USER_ACCESS_TOKEN` con una sesión vigente de su propio usuario, inyectadas en el entorno desde un medio seguro. No incluya una sesión de usuario en un archivo, en el historial de PowerShell, en Git, ni en el chat. Use únicamente su sesión legítima y no copie credenciales de otra persona. Configure el cliente MCP local para arrancar `node` con el argumento de ruta absoluta a `start.mjs` y heredar las variables. El piloto no refresca tokens: cuando caduque la sesión, inicie una nueva sesión autorizada y reinicie el proceso.

Antes de habilitar un acceso remoto, falta un flujo de autenticación institucional, una verificación de autorización con una cuenta de operaciones y otra sin permiso y una prueba real de extremo a extremo. No reutilizar un token privilegiado ni abrir esta herramienta al público.
