# Acceso operativo sin depender de la computadora de Alejandro

## Qué está soportado hoy

La [guía oficial de Dots](https://learn.chatgpt.com/docs/dots/computers-and-apps)
confirma que su computadora/navegador cloud son independientes del PC del
usuario y que el ingreso de credenciales puede realizarse de forma privada.
Una sesión de sitio puede permanecer disponible mientras sea válida. La guía
no ofrece transferir esa sesión al entorno CLI ni leer o exportar tokens.

La [documentación oficial de MCP personalizado](https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt)
limita la conectividad MCP completa de lectura y escritura en ChatGPT web a
Business y Enterprise/Edu. No se ha verificado compatibilidad con el Dot
personal Plus actual. No pedir un cambio de plan ni prometer acceso directo
a través de esa opción sin comprobar el producto, la cuenta y superficie.

La [API de Agents documenta credenciales de vault](https://developers.openai.com/api/docs/guides/agents-api/environments/openai-hosted)
para aplicaciones de desarrolladores. No constituye evidencia de un vault
disponible para este Dot Plus; supone otra integración/API y potencial costo.
No se configuran servicios, suscripciones ni claves nuevos a espaldas del dueño.
La [seguridad de sandboxes de Agents API](https://developers.openai.com/api/docs/guides/agents-api/environments/security)
explica que las variables de entorno pueden ser leídas por código del agente;
un vault o broker debe ser explícito y apropiado para la superficie.

**Conclusión:** en este Dot no se confirmó un canal seguro para inyectar y
renovar tokens de una identidad Vrixora en un CLI persistente. El login
privado del navegador no es una autorización para extraerlos. No se prueba
un keyring por su mera presencia en una máquina: hace falta un mecanismo
soportado de entrega, aislamiento, renovación, revocación y recuperación de
la sesión, no solo un archivo con permisos de lectura o una variable.

## Ruta práctica con Plus, sin recorrer Administración página a página

Una consola única de operación en el navegador cloud del Dot: ingreso
privado de una identidad independiente previamente autorizada en Vrixora,
con OAuth/PKCE y un callback separado y exacto. El navegador conserva la
sesión gestionada por Supabase; el proceso no inspecciona ni exporta
credenciales ni reutiliza el almacenamiento de sesión de Administración.
Si expira la sesión, el dueño puede completar el nuevo ingreso por el
formulario privado o toma de control documentada.

La consola candidata en `src/features/delegated-operator-candidate`:
- tiene rutas de fuente `/operador` y `/admin/operador` **deshabilitadas por defecto** con `VITE_VRIXORA_OPERATOR_CONSOLE_ENABLED=true` requerido para preparar clientes. No se ha configurado esa variable ni desplegado. El callback sigue pendiente de allowlist y verificación;
- usa un storageKey dedicado y únicamente el publishable/anon key del
  proyecto esperado. Comprueba por Auth el mismo actor antes de cada llamada;
- muestra un formulario tipado por acción permitida, consulta la versión
  vigente y presenta revisión de los datos actuales y nuevos sin mutar;
- exige referencia de la instrucción aprobada y confirmación inline antes
  de escribir; esto no es una solicitud adicional de aprobación al usuario
  si ya autorizó expresamente la acción desde su chat;
- llama una sola vez al gateway estático con ID de recibo, comprueba el
  resultado por nueva lectura y detiene toda escritura de resultado incierto
  hasta reconciliarla. No hay SQL, formulario JSON libre, llamada arbitraria,
  modo legacy, reintento ciego o navegación de módulos;
- la auditoría guarda actor, acción, objeto, fecha y recibo en servidor; la
  referencia de autorización se conserva también en el recibo SQL de cada escritura (una referencia no sensible, sin credenciales ni mensajes completos). La instrucción completa se conserva en el chat. El registro de pagos
  manuales tiene además la referencia financiera de dominio. No es prueba
  criptográfica de aprobación humana.
- permisos/caducidad/revocación están preparados en la ruta de Administración del propietario, no en la consola de operador. La política servidor está deshabilitada por defecto y solo el propietario real puede habilitar, conceder/revocar acciones específicas o detener nuevas operaciones. No activa identidades, invitaciones,
  cuentas ni roles. El usuario mantiene autoridad sobre operaciones
  sensibles.

Es un acceso de **una pantalla y backend por acción**, no una conexión API
nativa del chat. Cumple la independencia de su PC y evita el recorrido de
páginas; la ejecución sigue necesitando una sesión del navegador del Dot.
No garantiza que todo el flujo se pueda hacer en chat sin navegador.

## Device code y alternativas de API directa

Un código de dispositivo de uso único no resuelve por sí solo la posesión
de una sesión después de cerrar el proceso. Para una conexión API futura:
1. usar un cliente OAuth/PKCE oficial del servicio o un flujo de autorización
   de dispositivo de estándar probado, con identidad específica del runtime,
   código de corta vida, uso único, caducidad y límites de intentos;
2. aprobar en el servidor las capacidades específicas mediante la cuenta
   real del dueño; devolver al cliente autorizado únicamente el token de
   sesión de ese actor, nunca el del dueño;
3. usar un broker/vault soportado que entregue autenticación de corta vida
   al destino y conserve las credenciales de renovación fuera del modelo;
   revocar/rotar y comprobar que el cierre del proceso, reinicio y expiración
   mantienen los controles.
4. probar el conector del producto realmente disponible. El usuario no
   pega contraseñas, códigos de recuperación, claves, refresh tokens ni JWT
   en chat; no se exporta una cookie de un navegador. No se crea un servicio
   de custodia de tokens casero para suplir esa brecha.

Sin comprobar el broker y el cliente no se implementa ni despliega el
intercambio de códigos. No se ha creado cuenta ni solicitado credenciales.

## Validación de fuente y alcance restante

- Pruebas del modelo de consola y browser fixture a 390/1280 píxeles,
  con API simulada: acción tipada, referencia, revisión, ninguna escritura
  antes de confirmación, una sola escritura y posterior lectura.
- La prueba `delegated_operator_company_schema.test.mjs` instala seis
  migraciones canónicas de Empresas en PGlite, no stubs de esos RPC.
  Comprueba nombre/contacto/contrato/historial, acuerdo manual, diario
  corregido de diez a ocho entregas, cierre sin inventar pagos, conservación
  de términos históricos y actor delegado real en auditoría; también
  rechazo de invitaciones/acceso y cero membresías nuevas.
- Las definiciones fuente reales de conductor, desglose de actividad y proyección financiera se ejecutan con el cálculo fuente de billetera, reservas financieras y retenciones. El fixture verifica 2 carreras reales terminadas, exclusión de pruebas y saldo disponible de 321,95 CUP sin exponer documentos. Las dependencias de proyecto/Auth/roles y tablas marketplace son fixtures mínimos. **No es una réplica íntegra de producción.**
- Faltan pruebas contra todas las definiciones instaladas revisadas y
  completar los módulos operativos: Atención al Cliente, cotización,
  autenticación Edge de mapas/prueba, pasajeros/equipaje, publicar,
  radar/asignación dirigida, reservas abiertas/privadas y sus cancelaciones,
  gestión de conductores y vehículos/Impulsa, conciliación de recargas
  con evidencia, devoluciones y documentos, incidentes, tarifas y políticas
  comerciales, flota/paquetería y rutas/seguimiento de Empresas, Pulso,
  informes, auditoría y demás módulos. Las operaciones de seguridad
  (usuarios/roles, credenciales, configuración/privilegios) son del dueño.
- Pruebas de composición de funciones, bloqueo concurrente/revocación y
  auditoría en un esquema íntegro PostgreSQL desechable requieren un
  inventario completo de definiciones desplegadas, sin traer datos reales.
  No se puede aprobar el despliegue con fixtures mínimos.

Antes de pedir acceso al dueño: aprobar la arquitectura y pruebas completas,
verificar UI separada de concesión/revocación y callback/login de
cuenta dedicada, y comprobar una consulta segura en un entorno autorizado.
Solo después, activar capacidades exactas y periódicamente revisar vigencia.

## Orden de ampliación después de validar la primera etapa

La fuente de esta etapa incorpora dos barreras independientes: bandera de
compilación apagada y política servidor sin fila/false; aunque una esté
activa, la otra debe impedir trabajos reales. El propietario verifica el UUID
de la cuenta dedicada, concede acciones concretas con caducidad calculada
según UTC de servidor y puede parar la consola; la identidad operacional
nunca recibe acciones de control. La revocación bloquea nuevas peticiones;
una transacción ya iniciada puede completar de forma atómica antes de que
la revocación obtenga el bloqueo. Verificar en PostgreSQL concurrente antes
de promover la política a migración.

1. **Care: búsqueda/registro de cliente y cotización inmediata.** Usar
   `admin_lookup_marketplace_care_customer`,
   `admin_register_marketplace_care_customer`,
   `admin_prepare_marketplace_whatsapp_quote`,
   `admin_prepare_marketplace_care_manual_quote`,
   `admin_prepare_marketplace_care_corrected_quote` y lista de cotizaciones.
   Revisar los guardas exactos de cada función, en especial
   `require_marketplace_care_manual_admin`,
   `require_care_immediate_v2_admin` y filtro de miembros admin/owner
   de la lista. Solo ampliar los guardas para una llamada de acción
   específica, no `has_project_permission` global ni membresía.
   El gateway de mapas `marketplace-map-admin-gateway` necesita validar por
   acción la identidad dedicada, decisión y proyecto en su propia frontera,
   con prueba de ruta de vida corta generada por el servidor y consumida por
   la cotización exacta. No conceder acceso de servicio general ni transferir
   token de la cuenta del dueño; no etiquetar ruta aproximada como verificada.
2. **Care: aceptación y publicación.** Mantener
   `admin_confirm_marketplace_care_quote_attested`,
   `admin_publish_marketplace_whatsapp_accepted_job`,
   `admin_publish_marketplace_care_manual_job`. Pruebas completas de
   pasajero/modalidad, importe y ruta, aceptación literal y natural
   con evidencia, concurrencia, publicación única, referencia e historial.
   La autorización del propietario es para efectuar la operación, no una
   aceptación ficticia del cliente; la excepción de propietario que solicita
   un viaje queda atribuida a él. No notificar por WhatsApp sin canal autorizado.
3. **Reservas.** `marketplace_server_time_v1` y validación de hora Cuba,
   `admin_list_marketplace_scheduled_drivers`,
   `admin_create_marketplace_scheduled_assignment`,
   prueba `care_scheduled_route_verify_v1` y
   `admin_record_marketplace_scheduled_customer_confirmation`.
   Probar guardas `marketplace_scheduled_admin_actor`, activación, estado
   del conductor, ruta, hora, idempotencia y concurrencia. La confirmación
   del conductor continúa en su aplicación, no se suplanta desde la consola.
   No publicar una reserva privada a todos ni sustituir una carrera inmediata
   por una reserva futura; cancelar/reasignar requieren contrato atómico.
4. **Asignación directa (PR #650 es candidato independiente).**
   `admin_marketplace_direct_assignment_ready_v1`,
   `admin_list_marketplace_direct_assignment_drivers_v1`,
   `admin_assign_marketplace_job_attested_v1`: habilitar solo tras revisión
   de su propuesta de seguridad, prueba de carrera publicada existente,
   atestación real del conductor, exclusión de aceptación concurrente,
   reserva de comisión única, notificación y cierre del radar sobre la
   misma referencia. Nunca cancelar y recrear como sustituto. No habilitar
   el wrapper delegado hasta disponer de la función instalada revisada y
   nueva prueba aislada con sus guardas exactos.
5. **Finanzas y resto de módulos.** Mantener separado leer de conciliar.
   Para recargas/transferencias/reembolsos, crear acción estrecha exigente
   en evidencia bancaria real, titular, monto, referencia, ledger idempotente
   y autorización específica; nunca una API de saldo libre. Después
   conductores/vehículos/Impulsa, incidentes, Empresas paquetería y rutas,
   informes/auditoría y tarifas según catálogo. No delegar gestión de
   miembros ni configuración de seguridad.

Para cada fase: comprobar definiciones fuente completas contra las
instaladas, construir una réplica mínima con dependencias reales y después
ejecutar preproducción completa sin registros personales, casos negativos,
lectura posterior y pruebas de carreras concurrentes. No se activan
acciones no validadas, no se solicitan credenciales para módulos pendientes.

### Fase transporte: candidato compilable (no instalado)

El candidato amplía las 11 acciones existentes con un gateway estático de 20
acciones de Atención al cliente/reserva privada y otro de 3 acciones de
asignación directa. Los identificadores son scopes exactos, no permisos
administrativos globales. Se mantienen sin registrar los SQL bajo
`docs/security/`: requieren revisión, staging y decisión de activación
independiente, en orden núcleo → transporte → asignación directa. Ninguna
acción se concede ni se activa por integrar el código fuente.

En la misma consola autenticada, las tres vistas tipadas permiten buscar o
registrar cliente, buscar ubicaciones por el proveedor oficial, cotizar,
preparar o corregir y recuperar una oferta, marcar su envío, documentar la
aceptación real y publicar una vez; programar reserva privada usando reloj
servidor y consentimiento; o dirigir **la misma carrera publicada** a un
conductor elegible con prueba de su aceptación real e importe exacto. El
operador necesita los scopes de lectura y preparación asociados además de la
acción final. La acción directa aún requiere UUID de carrera obtenido de una
consulta autorizada; no hay buscador delegado por referencia ni se sustituye
por crear otra carrera. Las reservas abiertas y cancelaciones no están
cubiertas en esta fase. La confirmación de una reserva privada por el
conductor sigue siendo una acción en su app. En caso de respuesta incierta,
consultar el estado antes de repetir; nunca repetir una escritura
automáticamente. No se usa JSON libre, SQL, ni un prompt de navegador por
acción. No se exporta la sesión de Supabase del navegador.

La prueba corta de ruta tiene un ticket de 45 segundos ligado al actor,
proyecto, puntos, vehículo y pasajeros. La adaptación del Edge gateway
existente reconoce únicamente las dos operaciones de verificación registradas,
valida el ticket con el cliente autenticado y el servidor vuelve a comprobar
permiso y alcance al guardar la prueba. Se conserva el servicio interno
existente; no se entrega su credencial al operador. Después se consume el
ticket y se exige la prueba exacta para la escritura.

Comprobado en catálogo de producción **solo metadatos `pg_proc`**:
las 25 firmas canónicas consultadas existen; los 11 anclajes exactos de
las guardas propuestos aparecen una sola vez; los helpers privados de
aceptación nativa y registro de ruta programada no son ejecutables por
`authenticated`; los nuevos gateways delegados siguen ausentes. Esta
comprobación no incluye datos de clientes ni cambios reales, y no sustituye
una comparación de definiciones completas ni una prueba del esquema desplegado.
Las pruebas PGlite usan las funciones Care/reserva y asignación directa reales
del repositorio y dependencias sintéticas (precio/proveedor/despacho en
fixture); no reproducen todos los servicios externos ni el esquema íntegro de
producción. El detalle nativo de job se carga para validar la guarda pero no se
prueba íntegramente en ese fixture. La consola se prueba en Chromium con un
backend sintético y el mismo motor de flujo que el SDK. Antes de habilitar:
validar el conjunto completo de dependencias, revisión de seguridad y RLS,
competencia de aceptaciones, verificación de ruta oficial end-to-end,
revocación, auditabilidad y actor real en staging separado. La ruta de
consola permanece deshabilitada por defecto y no existe todavía una identidad
operadora delegada efectiva ni accesos concedidos; no se han creado cuentas,
secretos, carreras, reservas ni operaciones de dinero en producción.

La alternativa Plus sigue siendo una única consola en navegador cloud con
sesión autorizada; puede caducar. No concede una integración API persistente
ni acceso autónomo a todos los módulos. Persisten los límites de credenciales
seguras y de acceso Connector/runtime documentados arriba. Siguientes fases:
Empresa pedidos/rutas/paquetería, administración de conductor/vehículo y
verificación, conciliación recargas/transferencias con evidencia real,
reportes incidencias y cancelaciones, tarifas y demás ámbitos según catálogo.
No habilitar funciones sensibles por equivalencia de nombres ni permisos
amplios; cada operación requiere contrato estrecho y pruebas propias.

## Preflight de esquema real (2027-01-01) y correcciones antes de instalación

El archivo `supabase/verification/delegated_operator_preflight_readonly.sql`
es un único SELECT de catálogo, sin lectura de registros reales ni cambios.
Se ejecutó contra PostgreSQL 17.6.1 de producción y las 20 comprobaciones
devolvieron `ok=true`: hash exacto del cuerpo, dueño, ACL efectiva anon/auth,
SECURITY DEFINER/INVOKER, volatilidad y search_path de las 16 funciones
canónicas modificadas; ausencia de objetos delegados; columnas de identidad;
trigger de piloto de reservas; RLS de 23 relaciones esenciales. Debe
repetirse inmediatamente antes de cualquier instalación, y suspenderla si
cambia una sola condición. No es una prueba de todos los servicios ni
autoriza la activación.

La comparación de las 16 definiciones completas contra el repositorio
encontró 14 equivalentes (sin diferencias de espacios) y dos actualizaciones
reales que no estaban reflejadas en los fixtures:
- `admin_get_marketplace_driver_360` excluye las carreras de prueba y sus
  valoraciones, y tiene la guarda de lectura multilínea. La candidata
  conserva exactamente la versión desplegada, no repone la antigua.
- `admin_get_marketplace_job_detail` refleja expiración de carreras
  publicadas sin conductor y oculta el tipo de facturación sin permiso
  financiero. Se ejecuta su definición actual en el fixture y se verifica
  que el operador delegado no reciba el tipo de facturación ni la reserva
  financiera, mientras el administrador nativo sí puede consultarlos.

Las dos definiciones son metadatos de función (sin filas ni secretos) en
`supabase/verification/delegated_native_read_metadata_fixture.sql`,
exclusivamente para pruebas. No se registran como migración.
La función de autorización Care conserva volatilidad, permisos y demás cuerpo
original mediante sustitución de un anclaje exacto.

**Reservas:** el preflight detectó el piloto de producción, que no estaba en
el fixture simplificado. La autorización delegada no concede acceso al piloto
ni omite las guardas de actor/conductor. Se modifica únicamente la llamada de
actor en el envoltorio nativo, conservando su comprobación de piloto. El
trigger de inserción permanece intacto. Cualquier operador debe tener además
la autorización existente de piloto, por decisión explícita y separada del
propietario (y registro de perfil válido); el conductor debe pertenecer al
piloto y estar elegible. Si no, no se activa la reserva delegada. Revocar la
autorización piloto durante la consulta al proveedor evita guardar la prueba.
Se prueba también que el administrador nativo no recupera acceso sin piloto,
que el listado filtra conductores, y que el conductor mantiene su flujo propio.
No se ha añadido ninguna fila de piloto en producción.

**Comprobación y reversión:** los fixtures de memoria son schema-only con
filas sintéticas; una segunda ejecución en PostgreSQL 17 desechable incorpora
una prueba de concurrencia entre dos sesiones reales para ordenar una llamada
autorizada y la deshabilitación por el propietario. Los tests del Edge
ejecutan el código fuente exacto con proveedor simulado, verifican ticket y
geometría inmutable, fallo antes de proveedor y prueba ya guardada. No
ejecutan Mapbox/Supabase Auth/dispatch reales. La dependencia real de trabajo
contiene 16 triggers y el fixture no reproduce todos; tampoco el conjunto
íntegro de 297 migraciones más candidatos instalados y servicios gestionados.
No existe staging Supabase confirmado ni un canal autorizado para exportar
todo el esquema con `pg_dump --schema-only`; no crear otro proyecto de pago
ni trasladar datos reales para suplirlo. El siguiente mínimo seguro es
un Supabase local/CI aislado con esquema íntegro revisado, servicios
Auth/Edge simulados y datos sintéticos, más validación del login OAuth
autorizado en un entorno sin operaciones reales. Hasta entonces la
compilación, los resultados PGlite/PG17 y el preflight no constituyen
certificación integral de producción.

Si se aprobara instalar en el futuro: guardar inmediatamente antes los
`pg_get_functiondef`, ACL/owner, RLS/trigger DDL y hashes de las funciones
afectadas como respaldo de esquema (sin datos ni credenciales); mantener
apagadas las dos barreras de UI y servidor; instalar por orden núcleo,
transporte y extensión directa después de verificar su dependencia nativa.
Habilitar solo scopes probados con actor propio y lease corto. Para detener:
propietario apaga primero política servidor y revoca concesiones (espera
transacciones ya autorizadas), luego deshabilita UI y revierte la Edge
modificada. Ante necesidad de reversión SQL, restaurar definiciones/ACL
capturadas en transacción revisada y retirar solo triggers del candidato;
conservar recibos, auditoría, pruebas y registros operativos legítimos sin
borrar ni deshacer movimientos económicos. No usar rollback improvisado
sobre una carrera o reserva. El actor autorizado no obtiene control de
credenciales, seguridad ni miembros del proyecto.

## Ruta de activación mínima, sin proyecto nuevo ni operaciones reales de prueba

**No instalada ni autorizada aún.** La primera etapa independiente evita el
bloqueo del esquema de transporte: no cambia ninguna función nativa, no
instala el gateway operativo, no modifica carreras, empresas, billeteras,
reservas, triggers o roles. Separa la preparación de identidad del acceso.
El preflight confirmó que `auth.users` no tiene triggers no internos,
`auth.identities` y tablas de proyecto tienen RLS, y existe el esquema Google
Auth previsto. El login de una identidad independiente sí crea/renueva su
sesión y, si todavía no existe, su registro Auth normal: esto se hace solo
con aprobación del propietario y no crea por sí mismo un registro operativo
ni una membresía. No se promete que el callback OAuth esté en la allowlist
hasta validarlo con el propietario.

**Orden exacto de revisión, autorización y publicación:**

1. Mantener las variables WebApp
   `VITE_VRIXORA_OPERATOR_CONSOLE_SETUP_ENABLED` y
   `VITE_VRIXORA_OPERATOR_CONSOLE_ENABLED` sin configurar/false.
   Ejecutar únicamente el SELECT
   `supabase/verification/delegated_operator_preflight_readonly.sql`
   (20/20 comprobaciones previas). Los dos flags permanecen apagados incluso
   al integrar fuente en main.
2. Tras aprobación explícita de instalar preparación **sin operación**,
   generar fuera de producción con:
   `node scripts/vrixora-ops/render-rollout.mjs bootstrap`.
   Este comando solo produce texto SQL, no se conecta a la base. Revisarlo
   antes de promoverlo mediante el mecanismo oficial de migraciones. El SQL
   incorpora dentro de la transacción hashes y ACL del núcleo y de la ficha
   de empresa, más guardas de ausencia de operación y de triggers Auth.
   Un fallo de cualquier condición aborta. Se instalan exactamente dos
   RPC de lectura Auth, no se crea ningún objeto operativo. Comprobar
   `supabase/verification/delegated_bootstrap_postflight_readonly.sql`:
   tres indicadores true.
3. Verificar en la configuración Auth oficial la URL exacta
   `https://admin.vrixora.com/operador` de retorno (no comodines nuevos;
   el callback de Google existente no se cambia). Publicar WebApp con
   `VITE_VRIXORA_OPERATOR_CONSOLE_SETUP_ENABLED=true` y
   `VITE_VRIXORA_OPERATOR_CONSOLE_ENABLED=false`, previa autorización.
   Incluso si el segundo flag se configura erróneamente en true, la interfaz
   de preparación tiene prioridad y no expone la operacional. La preparación
   no hace llamadas operativas. El navegador usa almacenamiento PKCE separado.
4. El propietario prepara **una cuenta Google independiente**, nunca su
   propia cuenta administrativa. En el navegador cloud del Dot,
   `https://admin.vrixora.com/operador` → Iniciar sesión con Google;
   Alejandro completa la autenticación privada mediante el mecanismo
   soportado de toma de control, sin enviar contraseña, códigos ni tokens
   en chat. La pantalla devuelve su UUID Auth exacto y si es apto; no es una
   credencial. El propietario, en su propia sesión habitual de Administración,
   abre `https://admin.vrixora.com/admin/operador`, introduce el UUID
   y pulsa Comprobar identidad. El RPC comprueba confirmado, Google,
   no anónimo, no borrado/bloqueado, ninguna membresía/propiedad de proyecto.
   Ambas pantallas declaran sin permisos. Si se rechaza, no cambiar roles
   para forzarlo. Si hay que volver a autenticar, usar el mismo ingreso
   privado. Esta fase no requiere correr ni crear ninguna carrera de prueba.
5. Solo tras confirmar el login y revisión del núcleo, generar
   `node scripts/vrixora-ops/render-rollout.mjs core`.
   El render exige hashes nativos exactos y los RPC bootstrap exactos con ACL
   revisada. No aplicar los candidatos transporte/asignación. El núcleo
   añade tablas de control privadas, auditables, sin filas de política,
   concesiones ni publicación de acciones; las guardas nativas siguen su
   rama normal cuando no hay un scope privado. No añade triggers de negocio.
   Una tercera barrera servidor, registro de acciones **liberadas** por
   revisión de fuente, bloquea incluso una concesión del propietario a una
   acción no liberada. Los gateways, el scope privado y los tickets también
   rechazan una acción no liberada. La interfaz del dueño solo muestra
   acciones liberadas. Comprobar
   `supabase/verification/delegated_first_read_postflight_readonly.sql`:
   action_count=0, profile_only=true, policy_live=false, grants=0,
   active_scopes=0, only_core_candidate=true. La WebApp sigue en preparación.
6. Para la **primera consulta real**, aprobación separada de solo lectura:
   `node scripts/vrixora-ops/render-rollout.mjs profile-read`.
   El guard verifica cuerpo completo/ACL de la ficha canónica privada y
   wrapper, actor y contacto, los RPC bootstrap y núcleo ya instalados,
   y que ningún gateway de transporte/directo exista. Se admite únicamente
   `company-profile`; no se instala ni activa ningún módulo de escritura.
   La respuesta de ficha omite identidad de login del responsable de empresa.
   Postflight anterior: action_count=1, demás indicadores iguales.
   Cambiar solo WebApp a SETUP_ENABLED=false y CONSOLE_ENABLED=true.
   Propietario: en /admin/operador, comprobar la lista (única ficha
   de empresa), conceder al UUID la acción por 1 día y habilitar
   la consola. Operador: en /operador, consultar una ficha cuyo ID
   el propietario seleccione/autorice, comprobar contra su lectura
   administrativa, y comprobar recibo en auditoría. Solo se escribe el
   recibo técnico, no la empresa ni una carrera. No otorgar escritura
   para comprobar el login. Tras prueba, deshabilitar/revocar si no se
   acuerda continuar; la cuenta sigue sin membresía de proyecto.
7. Los demás 33 scopes siguen sin liberar. Añadir siguientes lecturas
   individualmente tras su prueba y aprobación; modificaciones, publicación,
   reservas, asignación directa y operaciones financieras requieren
   revisión de dependencias/guardas y una liberación aparte. El candidato
   de transporte introduce triggers y la puerta de piloto; no lo instales
   como parte de este primer acceso. No conceder saldo, usuarios, seguridad,
   permisos ni credenciales. El propietario mantiene parada/revocación.

Los tres comandos de render se ejecutaron en la prueba aislada de funciones
reales de Empresas con las ACL nativas reproducidas, y se verificó la lectura
canónica primera, rechazo de cambio de nombre y ausencia de mutación antes
de habilitar el resto de fixtures sintéticos. El login y callback reales
siguen pendientes de autorización y toma de control. Para esta primera
lectura no hace falta contratar staging: preparación sin dominio, núcleo
deshabilitado, hashes exactos y consulta de ficha con alcance explícito.
El resto de escrituras sí necesita completar las pruebas de esquema,
incluyendo servicios externos, sin crear proyectos de pago.

**Reversión:** etapa 0, apagar ambos flags y retirar únicamente los dos RPC
bootstrap si todavía no se instaló núcleo; no revocar ni eliminar al usuario
Google sin instrucción. Etapa 1/2, primero dueño deshabilita consola y revoca
leases; luego no publicar acciones, apagar flags. Si se requiere retirar
esquema, restaurar definiciones/ACL nativas exactas capturadas antes del
despliegue mediante migración revisada, después de deshabilitar y comprobar
cero scopes activos; conservar auditoría. El registro de liberaciones no
es editable desde Administración: solo una nueva revisión/migración puede
ampliarlo. No instalar y revertir toda la plataforma para probar login.

### Instalación autorizada, etapa 0 (1 de enero de 2027)

Alejandro autorizó habilitar exclusivamente la preparación de identidad,
sin permisos de escritura. La migración Supabase registrada
`20270101155417_vrixora_delegated_bootstrap_setup_v1` se aplicó
mediante el SQL exacto de la etapa bootstrap generado desde main
`4004ebefa2d62aec9ce3b86143556828ee501424`.
SHA-256 del SQL generado: `313e93e0690a3e90ab035c64544302f05e736e3b6f6e2dbea6da37e59ea6e867`.
Preflight de catálogo 20/20 satisfactorio; postflight 3/3:
los dos RPC de preparación tienen ACL correcta, no existe gateway operativo
ni registro de acciones liberadas, y no hay triggers Auth de negocio.
No se creó cuenta, membresía, concesión, política ni dato operativo.
La configuración de compilación de producción únicamente habilita
`VITE_VRIXORA_OPERATOR_CONSOLE_SETUP_ENABLED=true` y mantiene
`VITE_VRIXORA_OPERATOR_CONSOLE_ENABLED=false`; preparación restringida al
origen exacto https://admin.vrixora.com. Se usa Workers Builds automático
existente, sin cambios de infraestructura ni allowlist OAuth. Las etapas
núcleo, lectura y transporte no se han instalado.

### Instalación autorizada, etapas 1 y 2 (1 de enero de 2027)

Alejandro autorizó pasar a la primera consulta con identidad independiente.
Se instalaron desde main `4e117774e0ba7b4546519e85fec7670f30348150`
los SQL exactos del renderer después de verificar hashes completos, dueño,
ACL, volatilidad y configuración:

- `20270101161255_vrixora_delegated_operator_core_default_off_v1`,
  SHA-256 generado `222f0ee35354c083bf8d8b285769e1c531c426bf043994285442fe03493cd2fa`; postflight comprobado: 0 acciones liberadas,
  0 concesiones, política apagada, 0 scopes, núcleo solamente.
- `20270101161307_vrixora_delegated_first_company_profile_read_release_v1`,
  SHA-256 generado `a1fcbe3ed6bfa6c8a6c0701abd361cda9f084d243eb757723ae398657e94b7c5`; postflight comprobado: 1 acción
  (`company-profile`), las demás sin liberar, 0 concesiones, política
  apagada, 0 scopes y sin gateways de transporte/asignación.

La WebApp se publica por la ruta existente con preparación=false y
consola=true. Ambos formularios operativos quedan restringidos al origen
exacto https://admin.vrixora.com. El servidor bloquea cualquier acción
sin liberación y sin concesión vigente. No se han creado usuarios, cambiado
membresías, concedido leases, habilitado política ni mutado registros
comerciales como parte de estas migraciones. La conversión de la cuenta
designada y su primera concesión se gestionan exclusivamente desde la
interfaz del propietario, con autorización explícita de Alejandro.

### Siguiente etapa: cuatro lecturas del núcleo ya instalado

Tras la primera consulta de empresa verificada, el siguiente incremento
independiente no requiere cambiar funciones nativas, instalar transporte,
ni incorporar una APK: se liberan cuatro acciones de **lectura** que estaban
implementadas en el núcleo, pero aún no publicadas:
- historial de contratos de la empresa;
- jornadas de la empresa;
- resumen del conductor (identidad operativa, actividad comercial y
  valoraciones, sin datos privados de perfil o vehículo);
- saldos de billetera (proyección canónica del saldo, reservas y deuda,
  no comprobantes, transacciones privadas ni documentos bancarios).

El renderer `node scripts/vrixora-ops/render-rollout.mjs next-reads`
genera un SQL candidato de liberación fija, en transacción, con hashes
completos y ACL exactas de las funciones instaladas, incluyendo guardas
de las tres lecturas de conductor y los helpers financieros internos.
La consulta previa de catálogo de producción devolvió cero discrepancias.
El fixture de Empresas ejecuta el renderer exacto después de una primera
consulta con lease/política activa, verifica que el actor sigue teniendo
solo la ficha, rechaza leer billetera sin concesión y después verifica
las lecturas con concesiones sintéticas. No altera la ficha ni la
política previa, no concede acceso por liberar código. El postflight
`supabase/verification/delegated_next_read_postflight_readonly.sql`
debe devolver 5 acciones, solo lecturas, 0 concesiones nuevas, 0 scopes,
sin gateways de escritura de transporte. El dueño concede por separado
las cuatro acciones a la identidad verificada; ninguna queda implícita.

La consulta por referencia de carrera, detalle de viaje, radar y resumen
operativo será una etapa de lectura independiente, sin instalar los
triggers de prueba de ruta o escrituras de transporte. No se introducen
concesiones ni operaciones reales en esa etapa hasta revisión.

La etapa siguiente de cuatro lecturas se instaló mediante
`20270101162748_vrixora_delegated_release_four_core_reads_v1` (main
`e865b9a490b234d0d337479a9c4f795af0352f18`), tras CI PGlite y PostgreSQL 17.
El postflight confirmó exactamente 5 acciones liberadas, solo lecturas,
0 concesiones nuevas, 0 scopes, sin gateways de transporte. Se mantuvo
la concesión anterior de consulta de ficha y política ya autorizada.

### Lecturas independientes de Operaciones y concesión agrupada

El candidato `node scripts/vrixora-ops/render-rollout.mjs operational-reads`
preserva las funciones nativas: sustituye anclajes únicos de autorización
en siete RPC de lectura, sin cambiar reglas comerciales, roles, identidad
ni guardas generales. La consulta de metadatos de producción previa
devolvió cero discrepancias exactas de cuerpo/ACL. El gateway nuevo
`vrixora_delegated_read_call_v1` es un despacho fijo, con actor Auth real,
release + lease vigente, autorización del proyecto, parámetros exactos,
recibo único y scope privado de transacción. No instala triggers de
prueba de ruta, publicación, reservación, asignación o bolsillo. Libera
estas siete lecturas, que sumadas a las cinco previas son doce:

- `driver-find`: búsqueda por nombre o teléfono, directorio canónico
  paginado y acotado a 800 resultados revisados, hasta 20 coincidencias.
  Si incompleta/truncada se declara; no expone teléfono ni saldo.
- `ride-list`: últimas carreras reales de pasajeros, estado y límite,
  filtro de pruebas, sin teléfonos, comisión ni notas de incidencias.
- `ride-overview`: resumen canónico de actividad y conductores.
- `ride-radar`: análisis histórico de avisos de la carrera real y
  distancia de selección; no inventa GPS ni confirmaciones de recepción.
- `ride-reference-ready`: disponibilidad del registro de referencias.
- `ride-reference`: resolver referencia exacta TUK, sin asignar nuevas
  referencias ni publicar.
- `care-job-detail`: detalle de carrera real, con cliente y ruta
  autorizados pero facturación/reserva financiera ocultas.

La ficha, historial, jornadas, resumen conductor y saldo siguen usando
el gateway núcleo existente. Las nuevas consultas son visibles en la
misma consola y el resultado se proyecta donde corresponde. El SDK
delega los RPC de resumen, radar, referencia y detalle a este gateway
fijo; no retorna al modo admin/legacy si una concesión falta.

**Concesión grupal del propietario:** la UI muestra exactamente las 12
lecturas liberadas, el UUID, la duración (1–29 días, máximo del servidor
30) y un resumen explícito antes de confirmar. Una llamada a
`vrixora_owner_grant_released_reads_v1` recorre solo la lista explícita
validada y llama al procedimiento canónico de concesión por cada acción
dentro de una misma transacción. No acepta una lista vacía, duplicados,
acciones no liberadas o cualquier escritura, aunque ésta se libere
en el futuro. Cada concesión se audita; ante fallo se revierte la totalidad.
No cambia la política global. El dueño conserva la revocación individual
y el interruptor de parada. La UI no muestra el botón grupal hasta
comprobar las doce lecturas liberadas.

Pruebas: los cuerpos de los RPC instalados se ejecutan desde copia
de metadatos sin registros reales; las tablas y auxiliares de cálculo
no críticos son fixtures sintéticos. La prueba verifica búsqueda por
teléfono/nombre y segunda página, carrera real vs prueba, referencia
existente sin nuevo registro, radar sin nuevo aviso, detalle expirado y
campos de pago ocultos, rechazo de usuario sin concesión, rechazo de
mezcla lectura/escritura, duplicados, y fallo en la segunda concesión
que revierte el primer lease y la auditoría. Las pruebas Chromium
verifican la revisión completa del lote y no escritura antes del clic
de confirmación. Antes de promoción, exigir CI PostgreSQL 17 y PGlite,
compilación WebApp y repetir preflight; postflight
`delegated_operational_read_postflight_readonly.sql`: 12 lecturas, 0
concesiones nuevas, 0 scopes, ACL correcta, sin transporte/directa.
El propietario es quien valida el lote y lo concede, no el despliegue.

### Siguiente promoción independiente: seis escrituras de Empresas

La extensión de doce lecturas fue instalada en la migración
`20270101172404_vrixora_delegated_operational_reads_and_owner_batch_v1`.
El siguiente candidato `company-writes` libera exclusivamente las acciones
company-rename, company-contact, company-contract-terms,
company-manual-terms, company-adjust-journal y company-record-journal.
No crea permisos, no cambia el interruptor ni modifica registros empresariales.
El propietario debe revisar y conceder cada escritura explícitamente.
El renderer compara los cuerpos y ACL de los procedimientos instalados de
Empresas y de la frontera de autorización antes de permitir la promoción.
El postflight exige exactamente 18 acciones, 0 concesiones de escritura, 0 scopes
activos, y transporte/directa aún ausentes. Antes de promoción se requiere CI
PG17, PGlite y revisión del diff. Los pagos reales conservan la obligación de
referencia y la evidencia de autorización; una revisión de contrato no altera
jornadas históricas. La concesión grupal de lecturas no admite escrituras.

### Instalación dormida de transporte: revisión de compatibilidad

Después de la promoción de Empresas (migración 20270101173004), el
renderer transport-install protege los cuerpos y ACL exactos de 29
dependencias nativas y todas las fronteras instaladas. La comprobación
metadata-only en producción devolvió cero diferencias. No libera acciones,
no concede leases ni cambia los pilotos; el registro de 18 acciones queda
intacto. En particular, care-job-detail ya instalado se conserva solo si
su hash exacto coincide.

Corrección de compatibilidad: el nuevo trigger de Care devuelve sin modificar
una prueba ordinaria sin delegated_request_id; el gateway delegado exige
el ticket no nulo. Para pruebas programadas NO se instala trigger adicional
en la tabla nativa. Se introduce un RPC service-only que requiere el ID
exacto de ticket, actor, reserva y geometría inmutable, vuelve a comprobar
política, permiso y pilotos, llama exclusivamente al RPC nativo y consume
el ticket una sola vez. La llamada ordinaria conserva el mismo RPC y cuerpo,
sin campo adicional. No se entrega la credencial de servicio al navegador.
PGlite prueba ticket equivocado, geometría alterada, piloto revocado, replay,
no concesión antes de liberación, y el cuerpo inalterado de prueba nativa.
El handler Edge se prueba con proveedor simulado, normal y delegado.

Orden: (1) candidato SQL guardado y revisado, postflight sin nuevo scope o
lease; (2) actualización del Edge gateway existente con su JWT validado,
sin modificar configuración/secrets; (3) prueba sin escritura real; (4)
liberación separada Care inmediata y concesión por propietario. No habilitar
reserva programada ni directa hasta revisión de piloto y aceptación.
Los fixtures de precios/despacho son deterministas, no reproducen todos los
triggers de producción. El despliegue SQL dormido no es una certificación
de operación write real.

### Promoción Care inmediata + lote explícito de 31 operaciones
El candidato dormido fue aplicado (20270101174441). El Edge
marketplace-map-admin-gateway v44 conserva verify_jwt=true; sus dos
archivos fueron recuperados y comparados con main exacto. Hash de paquete:
3f3c209a89250c24f9ca66c5e1e45e69802bb5c44ba2166b55950d78b7f3c4cf.
El renderer care-release comprueba 35 dependencias de transporte
instaladas, incluidas funciones nuevas, y la frontera previa. Vigila
solo metadatos; se comprobó que los cambios nativos reales fueran
exclusivamente las ramas autorizadas, y la prueba programada legacy y
el detalle ya liberado conservaron sus hashes. El candidato libera 13
scopes Care inmediata, NO reservas/directa, NO pagos/saldo ni seguridad,
y crea un lote atómico de hasta 31 operaciones explícitas; no otorga
concesiones ni toca datos de negocio. La UI solo muestra el botón al
verificar las 31 acciones. El propietario ve cada nombre, UUID y vigencia
antes de confirmar; ninguna llamada al RPC antes de confirmar.
Postflight exige 31 acciones, cero nuevas concesiones Care, cero scopes y
tickets, ACL exacta, no reservas/directa. La prueba de esquema aislada
ejecuta la promoción exacta, prueba rechazo de no-propietario,
duplicados, scopes de reserva o saldo, y fallo del segundo lease que
revierte el lote. No tomar esta prueba como validación de una carrera
real publicada; eso solo podrá verificarse con el primer encargo real
autorizado, sin publicar carreras de prueba.

### Instalación dormida de asignación directa, sin concesiones
Tras Care (20270101174854), direct-install exige las 31 acciones
previas y ausencia de scope de reserva/directa. Valida firmas y hashes
del flujo nativo de asignación atestada, conductor candidato, readiness
y trigger de notificación, además de la totalidad del núcleo de
transporte ya instalado y lote Care. No libera ningún scope. Conserva
la aceptación nativa, identidad de conductor, precio, reserva de
comisión, saldo y cierre de radar existentes. No crea otra referencia.
La prueba ejecuta el código nativo real en un ledger aislado y revisa
una sola asignación, una reserva de 150 CUP, evento con actor delegado
y notificación única; rechaza precio cambiado y falta de consentimiento.
El piloto programado existente no se cambia. El postflight comprueba
31 acciones, 0 grants nuevos, 0 scopes, ACL exacta y trigger intacto.

### Promoción de nueve scopes de asignación y reserva; lote 40
Directa dormida instalada mediante 20270101175148. La promoción
assignment-release exige 31 acciones previas, ninguna concesión de
asignación/reserva, transporte y directa revisados, ausencia de scopes
activos, hashes nativos exactos. La comparación de cuerpos reales
confirmó exclusivamente las dos ramas scoped nuevas de readiness y
aceptación; las funciones de asignación, candidatos y trigger de
notificación conservaron sus hashes. La política programada y la
admisión existente del actor/driver piloto no se modifican.
Este lote agrega seis scopes de reserva privada y tres de directa.
No incluye reservas abiertas ni cancelaciones, cobros, acreditaciones,
permisos, credenciales o publicación de versiones. Requiere evidencia
del cliente y, para directa, del conductor real; el servidor mantiene
la disponibilidad, balance, comisión y exclusión de aceptación doble.
La UI muestra una única revisión de 40 operaciones cuando todas están
liberadas; conserva la opción previa 31 mientras falten. El propietario
ve cada acción, UUID y vigencia de 1–29 días; confirma una vez, el
servidor concede por transacción atómica y audita individualmente.
Prueba PostgreSQL aislada ejecuta la promoción exacta y lote de 40,
rechaza un scope de saldo, ejecuta directa con el actor real de fixture,
una sola comisión/aviso. La prueba de reservas independiente conserva
piloto y geografía exacta. Postflight exige 40 scopes liberados, ningún
lease nuevo de reservas/directa, zero tickets/scopes, ACL y triggers
nativos exactos. La primera operación real debe ser una petición real
de Alejandro; no se publican viajes ni reservas de prueba.

### Siguiente fase independiente: soporte de carrera y reserva
Después de 40 scopes liberados (20270101175428), candidato support-install
no libera ni concede. Nuevas seis acciones: support-job-state y
support-reservation-state (lecturas exactas, estado/versión, sin detalle
financiero), support-cancel-customer (solicitud real del cliente, NUNCA
retirada administrativa o reasignación imputada al cliente),
support-republish (cliente reconfirmó ruta e importe; misma carrera sin
asignación), support-finish (solo in_progress y evidencia de servicio
realmente concluido; liquidación nativa, sin inventar rating),
support-cancel-reservation (reserva privada futura exacta, piloto vigente).
Toda escritura exige referencia de orden, motivo, evidencia adicional,
estado, versión cuando exista, importe y conductor comprobados bajo lock.
El server usa únicamente el RPC canónico con actor real, sin DML de negocio
en el gateway. La UI verifica consulta previa, muestra revisión, escribe
una vez y verifica el resultado. El lote 40 permanece restringido; estas
seis acciones requerirán otra liberación y concesión explícita.
Prueba aislada con definiciones nativas exactas de metadatos y ledger
sintético ejecuta cancelación publicada, cancelación asignada (reserva
comisión liberada sin débito), republicación única, finalización
efectiva (una comisión, sin rating inventado) y cancelación de reserva
solo tras admitir actor piloto de fixture; rechaza cambio de precio,
versión, ausencia de evidencia y finalización antes de en curso.
El proveedor de despacho es un adaptador sintético que cuenta una llamada,
no valida tráfico real. Guard de producción compara 10 dependencias
nativas y las fronteras anteriores. No hay cambios de registro fiscal,
ajuste de wallet, recargas, usuarios o permisos.

Instalación dormida comprobada en producción mediante 20270101180558:
40 scopes anteriores, 0 support leases, 0 scopes, ACL exacta y
settlement/pilot trigger sin cambios. El candidato support-release
libera solo las 6 acciones adicionales después del guard de los cuerpos
instalados; no amplía el lote anterior 40 ni renueva ningún lease.
Los cuatro cambios nativos de permiso son únicamente las ramas scoped
nuevas: el algoritmo de liquidación y cancelación privada no cambian.
Postflight: 46 scopes liberados, cero support leases, ACL exacta,
liquidación y piloto intactos. Requerirá aprobación de propietario
separada antes de operar, no la crea este despliegue.

### Candidato financiero independiente (no instalar ni liberar sin aprobación)
El lote de 40 permanece intacto y soporte liberado 46 no concede
automáticamente las acciones nuevas. La preparación financiera requiere
primero el candidato native bank-reference uniqueness (PR #674 ya
integrado source-only, NO desplegado). El renderer finance-install
comprueba hash esperado de confirmación nativa endurecida
942446bdb7a2a52f094d2f26fb6ab77d (verificado en PGlite) y helper de
referencia exacto/ACL, índice, recibo y ledger. La ausencia de protección
en producción debe dar rechazo, no permitir un atajo.

Tres scopes separados: finance-topup-list (máximo 50 solicitudes pendientes
y cursor, sin datos de tarjeta o teléfono), finance-topup-state (ID exacto,
titular, importe, estado, recibo y referencia), finance-confirm-verified-topup
(única transferencia CUP solicitada, titular/importe exactos comprobados
bajo lock; evidencia real bancaria verificada por Alejandro y autorización
específica por operación, nunca inferidas de captura). El servidor no
consulta al banco; la verificación se realiza por propietario/fuente
autorizada antes de la acción. No incluye efectivo, reversión, rechazo,
traslado de saldo, emisión de transferencia, permisos o cambios de tarifas.

La UI revisa estado, importe, titular y referencia; escribe una sola vez,
reconsulta estado y ledger, no reintenta ante incertidumbre. No hay lote
de concesión financiera; una escritura financiera exige prueba y orden
específica además de permiso vigente. Los tests PGlite ejecutan las
definiciones nativas exactas sobre ledger y recibos sintéticos, con
rechazo de otro titular, importe discrepante, efectivo, falta de orden
o prueba, referencia reutilizada y llamada directa sin scope. No
representan una verificación bancaria real ni autoriza desplegar.

**Efectivo (fase futura separada):** la confirmación nativa genérica
admite recargas no-transferencia, pero el scope actual las rechaza.
Preparar acción específica de efectivo solo con solicitud de método
cash, titular/importe CUP y estado exactos, recibo físico/folio real
verificado por el propietario y orden explícita. Debe comprobarse la
unicidad de ese recibo (diferente del número de transferencia), respetar
idempotencia y ledger, y nunca simular un número bancario para efectivo.
No se activa ni se concede esta acción con el candidato actual.

### Directorio y datos de conductor (fase independiente)
Candidato dormido directory-install requiere 46 scopes liberados y ninguna
instalación financiera; la secuencia de futuras fases debe revalidarse al
cambiar el guard de concesiones, no sobrescribir acciones previas. Cinco
scopes: búsqueda de clientes con paginación acotada y sin pruebas;
ficha de cliente con estadísticas/rating sin correo por defecto;
consulta exacta de contacto de conductor; corrección de nombre/teléfono
con identidad y solicitud reales verificadas por Alejandro; estado de
verificación sin imágenes/documentos. No expone fotos, documentos, ni
datos ajenos a la operación. El perfil de contacto es global: se bloquea
si tiene conductor/membresía en otro proyecto o es propietario
de un proyecto; no tocar cuenta owner, credenciales ni roles.
Corrección verifica los datos anteriores bajo lock y usa únicamente RPC
nativo, que registra actor real, razón y antes/después en auditoría.
Las pruebas de metadatos fuente exacta PGlite usan clientes sintéticos,
excluyen test, mantienen estadísticas reales del fixture, no muestran
email, rechazan falta de identidad, estado desactualizado y cruce
de proyecto, y verifican contacto actualizado, auditoría y estado
de verificación. Permisos/leases/release permanecen intactos.

Directorio dormido instalado 20270101182256; postflight exacto 46 scopes,
0 grants de directorio, 0 scopes, ACL correcta, identidad nativa intacta.
Los cuatro cambios nativos verificados son solo guardas scoped;
la consulta de verificación y edición conservaron lógica, auditoría y
restricciones. directory-release libera 5 scopes, no concede.
Postflight esperado 51 scopes, 0 directory grants, ACL y guard de
identidad conservados. La concesión se agrupará aparte, no cambia
el lote 40 activo.

### Informes y consultas operativas de Empresa
Candidato reporting-install tras 51 scopes (directorio liberado
20270101182743), sin finanzas instaladas. Siete scopes solo lectura:
Pulso (conteos reales, comisiones generadas/cobradas y topups separados),
salud técnica (métricas permitidas CPU/RAM/swap/DB/GPS/cron, no secretos,
IP ni log crudo), auditoría empresarial resumida (hasta 14 días y
100 filas, sin email/IP/metadata/user-agent), solicitudes recientes de
empresa seleccionada (lista nativa limitada al proyecto; marca límite
y posibilidad de más), detalle de una solicitud exacta de esa empresa
(datos imprescindibles del paquete, no otras firmas), rutas de empresa de
hoy (estado/conductor/progreso/tiempo/km sin coordenadas), posición de
ejecución única seleccionada (GPS nativo actual, nunca otros vehículos).
No autoriza despacho, sondas, sondeo continuo, permisos, roles, tráfico
de mapas, cancelaciones adicionales, tarifas o pagos.
El manager nativo permite únicamente estos cuatro scopes company dentro
de la transacción privada, sin members.manage; las flags del Pulso se
usan exclusivamente en su cálculo agregado y no conceden payments.manage.
PGlite ejecuta exactos cuerpos nativos de Pulso, health v2–v5, auditoría,
intake y tracking wrappers; proveedor de GPS/tracking base sintético
(no geolocalización real), métricas fixture sin secretos a la salida,
empresa ajena rechazada, posición no elegible nula, no escritura.
El renderer comprueba todas las dependencias de metadatos instaladas,
incluido reloj oficial con search_path=pg_catalog. El postflight exige
51 scopes, cero leases de estos nuevos 7, ACL exacta; no ampliar
concesiones antes del lote suplementario explícito.
