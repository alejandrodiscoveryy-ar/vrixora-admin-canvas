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
