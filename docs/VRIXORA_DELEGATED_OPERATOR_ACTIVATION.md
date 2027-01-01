# Activación de Alex: identidad operativa separada y revocable

Estado: **prototipo de autorización en código, sin despliegue ni acceso real**.
La operación independiente del PC todavía no está lista. El candidato vive en
`docs/security/vrixora-delegated-operator-v1-candidate.sql` y no es una migración
automática. No se debe ejecutar contra producción desde este documento.

## Motivo del diseño

`admin` y `owner` tienen paridad de permisos en el esquema instalado. Darle
a Alex uno de esos roles le daría administración de miembros, configuración,
correcciones de pagos y acceso de seguridad. `support` no basta: Care v2
exige admin/owner explícitamente; además `marketplace.manage` habilita
suspensiones, tarifas, simulacros y políticas, y Empresas usa
`members.manage` para contratos. No se debe dar un rol amplio ni copiar la
sesión del propietario para resolverlo.

## Preparación realizada

La frontera candidata utiliza una cuenta Auth independiente, confirmada, sin
ninguna membresía de proyecto ni propiedad. Acciones concedidas una por una
por el propietario real (`projects.owner_id`), con vencimiento de hasta 30
días y revocación inmediata para nuevas llamadas. Sin suplantar JWT, sin
asignar roles o membresías, sin `service_role`, sin permisos generales.
Cada llamada tiene actor autenticado, proyecto, acción, objeto, ID de recibo y
fecha, incluso lecturas. Para mutaciones, la auditoría del dominio conserva
su versión, actor, clave de idempotencia e importes. Una repetición con el
mismo recibo no se ejecuta. Un error posterior a escribir se reconcilia
mediante lecturas, nunca mediante un reintento ciego.

La llamada es estática y exacta: once acciones candidatas (perfil e historial
de empresa, jornadas, contacto, nombre, términos, registro/ajuste,
resumen de conductor y lectura de proyección de billetera). Los dos guardas
financieros/de conductor se amplían únicamente para el alcance privado de
la llamada seleccionada; el permiso global no cambia. Los métodos de
Empresas conservan su guarda original para usuarios existentes y solo
incorporan esa llamada privada. No hay una función RPC arbitraria ni
argumentos para actor/proyecto/permiso. El dueño puede conceder y revocar, habilitar o detener nuevas operaciones globalmente; Alex no. El servidor arranca deshabilitado. Las referencias de autorización de escrituras se conservan en sus recibos (no prueban autorización humana por sí solas). El ámbito privado no es un GUC, no puede editarlo un autenticado,
no sobrevive a la transacción ni admite peticiones concurrentes dentro de
esa transacción. Los recibos no guardan credenciales ni material del cliente.
Cualquier intento fallido no produce recibo de éxito; la capa de operación
debe registrar que no pudo confirmar el resultado.

El SDK admite `VRIXORA_OPS_TRANSPORT_MODE=delegated-v1`, en cuyo modo solo
llama al candidato. Si una acción o mapa no está disponible falla cerrado,
sin usar la sesión de Alejandro ni cambiar al transporte canónico. El modo
no concede acceso por sí solo. Sigue existiendo el transporte canónico para
uso autorizado separado, no como alternativa automática.

## Verificaciones antes de pedir acceso

1. Comparar el código completo de funciones instaladas con las revisiones
   fuente aprobadas. La prueba candidata verifica coincidencia exacta de
   anclas de guarda; eso **no sustituye** comparar la definición completa
   y probarlas contra el esquema aislado íntegro. Probar las operaciones,
   permisos negativos, caducidad/revocación concurrente, idempotencia y
   auditoría en PostgreSQL desechable, incluidas funciones gateway de mapa
   y los contratos de finanzas. No habilitar si falta una definición.
2. Probar un mecanismo soportado de sesión independiente para la cuenta
   dedicada: OAuth/PKCE o mecanismo equivalente del servicio con flujo
   oficial de autorización y almacenamiento seguro del refresh token.
   El SDK consume sesión corta y publishable key mediante un inyector
   seguro; no debe recibirlos por chat, WhatsApp, archivo, GitHub, argumento,
   navegador del dueño, historial, ejecución que imprima secretos ni
   variable persistente sin protección. No usar service-role.
   **Esta Dot no dispone aún de un proveedor de secretos o conector
   genérico verificado que pueda inyectar y renovar esa sesión en el
   entorno cloud de forma autónoma.** Un usuario Supabase específico
   tampoco equivale por sí solo a una integración de ChatGPT Plus.
   No asumir que un custom MCP está disponible para ese plan. Si no existe
   un canal soportado, se mantiene bloqueada la operación permanente; no
   pedir contraseñas ni claves como solución. El SDK está diseñado para
   ejecutarse en un runtime autorizado, no utiliza el PC del propietario.
3. Tras comprobar ambos puntos y revisar los resultados, preparar un
   despliegue independiente con las acciones mínimas sin activar y el
   panel de concesión/revocación en Administración. El propietario crea
   o autoriza la identidad específica a través del mecanismo seguro,
   aprueba las capacidades exactas y caducidad, y verifica la primera
   conexión. Solo entonces se piden las aprobaciones de acceso.
4. El dueño conserva autoridad y seguridad. No se habilitan usuarios,
   invitaciones, modificaciones de permisos/configuración, pago/reversión
   financiera ni cambios masivos mediante la identidad de operación.
   Operaciones ordinarias expresamente autorizadas no requieren repetir
   la aprobación; el origen de la orden se conserva. Operaciones
   sensibles siguen requiriendo autorización explícita y evidencia real
   según su implicación. La sesión y cada concesión se pueden revocar;
   rotar credenciales mediante el proveedor autorizado.

## Brechas que aún impiden control completo

- Care, cotización, publicación y reservas se ejecutan actualmente a través
  de contratos canónicos del SDK pero **no integrados en este gateway**:
  tienen guardas específicas admin/owner, además de una llamada Edge de
  mapas y prueba que debe validar la identidad delegada por acción
  (sin reusar sesión, ni ampliar marketplace.manage). Revisar
  generación/almacenamiento de prueba y cada contrato completo antes de
  incluirlos. No confundir la existencia de los métodos SDK con acceso real.
- Finanzas: la proyección de billetera de lectura es candidata; no
  confirma recargas, no altera saldos y no acredita ni infiere deuda no
  incluida en la respuesta. Recaudación, conciliación y evidencia bancaria
  requieren un contrato atómico separado con revisión financiera.
- Falta despacho/asignación efectiva, cancelación atómica de carreras y
  reservas, otros módulos de Empresas, conductores/vehículos, incidentes,
  informes y otras operaciones enumeradas en el catálogo.
- La interfaz administrativa de concesiones y consulta de auditoría está preparada bajo ruta deshabilitada; falta validación real e integración PC-independiente de credenciales, entorno de preproducción
  completo, revisión de seguridad, despliegue y verificación real.
- No se abre una puerta general de acceso a tablas, SQL, roles, usuarios,
  llaves, configuración de seguridad o credenciales.
