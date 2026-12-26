-- Generated body mirrors docs/MANUAL_VRIXORA_PROCEDIMIENTOS.md exactly.
-- Read-only, scoped to real project owners/administrators. No public static body.
CREATE OR REPLACE FUNCTION app_private.admin_can_read_tuktuk_manual_v1(target_project_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT (SELECT auth.uid()) IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.projects p
    WHERE p.id = target_project_id AND p.slug = 'tuktuk-control'
      AND (app_private.is_project_owner(target_project_id)
           OR app_private.is_project_administrator(target_project_id))
  )
$$;
REVOKE ALL ON FUNCTION app_private.admin_can_read_tuktuk_manual_v1(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app_private.admin_can_read_tuktuk_manual_v1(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_can_read_tuktuk_manual_v1(target_project_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  SELECT app_private.admin_can_read_tuktuk_manual_v1(target_project_id)
$$;
REVOKE ALL ON FUNCTION public.admin_can_read_tuktuk_manual_v1(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_can_read_tuktuk_manual_v1(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION app_private.admin_get_tuktuk_manual_v1(target_project_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT CASE WHEN app_private.admin_can_read_tuktuk_manual_v1(target_project_id)
    THEN jsonb_build_object('version','1.0','updated_at','2026-12-26','markdown',$manual$# Manual interno de procedimientos de Vrixora / TukTuk

Versión 1.0 — 26 de diciembre de 2026  
Propietario: Vrixora Solutions. Responsable funcional: dirección de Operaciones.  
Clasificación: uso interno. Aprobación formal y revisión de permisos por el propietario pendientes.  
Revisión: después de cada cambio operativo, de tarifas o de versión; y al menos mensualmente.

## 1. Alcance, reglas e índice

Este manual permite que un operador autorizado sustituya a otro sin perder solicitudes, compromisos, dinero ni trazabilidad. La Administración es la fuente de verdad de carreras, clientes, conductores y saldos. WhatsApp es el canal de conversación y coordinación, no el libro contable ni el motor de asignación. El operador debe verificar el resultado en la plataforma antes de anunciarlo.

**Convenciones de evidencia:** «Verificado» indica navegación o funcionamiento comprobado en el código main o en despliegue documentado; «Norma operativa» distingue instrucciones de gestión comunicadas por la dirección; «Condicional» indica una función cuya activación actual debe comprobarse; «Pendiente» indica que no debe darse por disponible. Este manual no concede acceso ni autoriza gastos, cambios de tarifas, identidad, reembolsos, divulgación ni pruebas reales.

Índice: 2. Accesos y navegación; 3. Turno; 4. Atención al cliente y cotización; 5. Carreras inmediatas; 6. Programadas privadas y abiertas; 7. Seguimiento, cierre e incidencias; 8. Conductores y comunidades; 9. Recargas y billeteras; 10. Mapa, Pulso y paneles; 11. Configuración, Comercial, Tarifas y otros módulos; 12. Escalado, pruebas y seguridad; 13. Plantillas, listas de control y mantenimiento.

## 2. Accesos, roles y navegación

Entrar en https://admin.vrixora.com con la cuenta personal autorizada. Seleccionar proyecto TukTuk y comprobar identidad, permisos y hora local de La Habana que muestra el sistema. Usar la sesión autorizada de WhatsApp Business Web; si se desconecta, solicitar revinculación a quien custodia el teléfono, no improvisar otra cuenta ni API. Cliente: https://www.vrixora.com/cliente/tuk/. Conductor: https://www.vrixora.com/tuktuk/app/. No almacenar credenciales en este manual ni compartir sesiones.

- Operador de Atención: identifica cliente, prepara cotización, registra aceptación real, comunica estado, escalará incidencias. No aprueba identidades ni acredita dinero por una captura.
- Operaciones: verifica disponibilidad, publica o asigna cuando corresponda, controla viajes y cancelaciones. El acceso efectivo depende de los permisos otorgados, no del cargo nominal.
- Finanzas: concilia abonos reales, confirma recargas con evidencia y revisa saldos, comisiones, retenciones y retiros. Ajustes excepcionales requieren autorización y trazabilidad según política vigente.
- Propietario/administrador autorizado: resuelve excepciones, revisión humana de identidad de Impulsa, autorizaciones y políticas. No delegar la identidad o una segunda firma al mismo usuario.
- Tecnología: atiende incidentes, verifica permisos y cambios desde main, pruebas y despliegues; no gestiona carreras reales como fixture.

**Mapa de navegación verificado en main:** la barra principal contiene Salud del sistema; Trabajos (Pulso, Operaciones, Atención al cliente, Mapa, Conductores, Clientes, Billeteras, Recargas, Incidencias, Configuración operativa); Panel general; Usuarios app; Comercial; Tarifas (Ajuste general, Pasajeros, Carga, Mensajería); Analítica; Configuración (Ajustes generales, Empleados, Comunicados, Integraciones); Auditoría. Las entradas se filtran por permisos: si falta una opción, no sortear la restricción; notificar al responsable.

## 3. Apertura y entrega de turno

1. Comprobar WhatsApp conectado, mensajes no leídos y respuestas pendientes. Revisar solicitudes de servicios urgentes antes que consultas generales. No marcar una respuesta como enviada sin observar el envío.
2. Abrir Trabajos → Pulso y Operaciones. Identificar carreras publicadas no asignadas, asignadas sin comenzar, en curso, canceladas por revisar, reservas futuras y expiraciones próximas; buscar por su identificador. Revisar Incidencias.
3. Revisar Atención al cliente: cotizaciones pendientes de respuesta, aceptadas sin publicar/asignar, precios modificados y clientes esperando confirmación. Priorizar recogidas inmediatas y hora comprometida.
4. Revisar Mapa: conductores Trabajando, última ubicación/GPS y vehículo; no confundir color con disponibilidad efectiva. Revisar Salud si hay alertas o lentitud.
5. Revisar Recargas pendientes y mensajes con comprobante; prioridad solicitada a montos superiores a 1.000 CUP, sin saltarse conciliación. Revisar altas y solicitudes de comunidad.
6. Mantener lista de casos con código único, cliente/conductor identificado dentro de Admin, estado comprobado, hora comprometida, siguiente acción, responsable y fecha/hora de última revisión. No duplicar fichas para cada mensaje.
7. Al cerrar turno, entregar cada pendiente con referencia, estado exacto, plazo, responsable y decisión pendiente. Confirmar recepción del relevo. No cancelar reservas ni cerrar incidencias por terminar el turno; bloquear sesión cuando se abandone el equipo.

## 4. Atención al cliente: de la conversación a la cotización aceptada

### 4.1 Identificar y completar la solicitud

1. Contestar desde WhatsApp oficial. Preguntar si desea pasajeros, carga o mensajería; hora de recogida (ahora o futura), origen y destino completos con municipio, calles/entre calles, puntos de referencia, paradas en orden, pasajeros si aplica, equipaje/carga, modalidad/vehículo y medio de pago. No presumir número de pasajeros ni geocodificar una dirección ambigua como definitiva.
2. Ir a Trabajos → Atención al cliente. Buscar cliente por teléfono normalizado o identificador y confirmar coincidencia; seleccionar ficha existente. Si no existe, usar alta/ficha prevista y registrar los datos imprescindibles con consentimiento. Evitar duplicados. Si la interfaz no ofrece alta, gestionar desde Clientes sin crear carrera.
3. Seleccionar servicio y modalidad compatible; confort no equivale a cualquier automóvil, y capacidad importa. Confirmar direcciones y marcadores en el mapa, agregar cada parada real en orden, y comprobar distancia, recorrido y duración. Si el cliente cambia una parada, recalcular. Mantener un tramo por viaje de ida o regreso, con fecha/hora y precio propios.
4. Seleccionar fecha/hora local exacta. «Ahora» no equivale a mañana ni a una reserva futura. Confirmar el punto de recogida y tiempo aproximado; no prometer un conductor aún no asignado.

### 4.2 Calcular y ofrecer el precio

1. En Asistencia, utilizar cálculo oficial según servicio, vehículo, ruta, pasajeros y horario; revisar distancia, duración aproximada, importe entero CUP y condiciones. Si la ruta no se carga o precio no aparece, detener el envío y resolver; no inventar kilómetros ni aplicar una tarifa de otra modalidad.
2. Precio manual: funcionalidad implementada por PR #497. Usar solo si la tarifa acordada necesita ajuste autorizado, registrar motivo y conservar referencia de cálculo oficial; verificar el precio efectivo que se enviará. No dejar en notas una cifra diferente al importe de la reserva. Evitar separadores y texto si el campo exige entero.
3. Enviar por privado una cotización legible con código/referencia de la plataforma, origen/destino y paradas, fecha/hora, modalidad, capacidad y precio efectivo; indicar que acepte ese servicio. No confirmar asignación ni cobro hasta que corresponda.
4. Esperar una manifestación explícita del cliente, p.ej. «ACEPTO», asociada al mensaje enviado con ese precio y recorrido. No pedir al cliente que copie un código privado. Si hay varias cotizaciones vigentes o una aceptación ambigua, pedir que precise el recorrido y el importe antes de registrarla. No convertir un «gracias» o una consulta en autorización. Conservar evidencia de conversación en canal autorizado: referencia o mensaje, fecha/hora y responsable; no copiar datos sensibles a grupos. Si cambian trayecto, hora, pasajeros, modalidad o precio, emitir revisión nueva y obtener nueva aceptación.
5. Registrar primero el envío real de la cotización y luego la aceptación mediante los controles de Atención al cliente. El flujo v2 simplificado (#506, desplegado y verificado) admite «ACEPTO» sin código privado cuando existe una sola cotización vigente, enviada e inequívoca para ese cliente. Si hay varias, verificar recorrido/importe y registrar el detalle auténtico que identifica cuál aceptó; elegir la cotización correcta, nunca marcar envío o evidencia ficticios. Comprobar contacto, canal, operador, hechos y que la aceptación se guarda sobre el mismo precio/referencia. El flujo anterior (legacy) conserva su validación de código exacto cuando v2 no aplica. Aceptación del cliente no es aceptación por el conductor ni publicación.
6. Si el cliente desiste, dejar registro de negativa/cancelación y no publicar. Si no responde, mantener pendiente y relevar; nunca registrar aceptación ficticia.

## 5. Carrera inmediata y difusión WhatsApp

1. Comprobar cotización aceptada, modalidad, fecha «ahora», cliente correcto y que no exista ya un trabajo vinculado. Operaciones autoriza el envío; usar el flujo habitual de publicación al radar, no Programar y asignar. Validar estado «publicada/disponible» y código único TUK que devuelva el sistema. No inventar código ni abrir una segunda carrera por un fallo de pantalla: recargar y buscar la original.
2. Revisar Mapa/Operaciones y capacidad de conductores cercanos. Radar prioriza compatibilidad y proximidad real; no equivale a avisar a toda La Habana. No prometer una hora de llegada hasta que el conductor esté asignado.
3. Si la política de difusión por WhatsApp aplica a una carrera abierta y la carrera aún está disponible, usar «Copiar para WhatsApp» si aparece en la fila. Publicar primero en TukTuk Billetera, grupo de conductores con recarga real. No publicar reservas privadas. Registrar hora exacta y código. Esta prioridad de Billetera aplica exclusivamente a la coordinación en WhatsApp; no es una prioridad nativa del radar.
4. Esperar un minuto para urgente o dos minutos para normal (norma operativa). Durante la espera, vigilar la carrera en Operaciones. Si ya hay conductor asignado, detener difusión y avisar únicamente si es necesario para retirar la oferta. Si sigue disponible, reenviar una sola vez al grupo general autorizado, con el mismo código; comprobar audiencia y entrega. No duplicar mensajes ni revelar teléfono/nombre del cliente, dirección particular exacta o datos de pago en grupos. Usar zonas/referencias públicas y precio, solo lo contemplado por la plantilla.
5. Las respuestas de WhatsApp no crean asignación. Pedir al conductor compatible que acepte en la aplicación por el código correspondiente o utilizar la asignación autorizada en Administración, si el flujo lo contempla. Confirmar un único ganador en la plataforma. Si dos responden, el conductor que conste confirmado en el sistema es quien tiene el servicio. No comprometerlo a otros.
6. Cuando esté asignada, informar al cliente por privado de la confirmación y del seguimiento disponible. Si expira sin aceptación, revisar condiciones, disponibilidad y confirmar con cliente antes de nueva publicación. Nunca crear solicitudes ficticias para aparentar demanda.

## 6. Carreras futuras: programar y asignar; oferta abierta

### 6.1 Reserva privada (flujo comprobado)

1. En Atención al cliente escoger «Programar y asignar», una vez aceptado el precio. Verificar los puntos en el mapa, modalidad, precio entero CUP, fecha/hora de Cuba, duración prevista y conductor elegido. El flujo privado histórico se limita a dos puntos y un pasajero; si la UI o contrato vigente no admite paradas/capacidad adicional, no falsear campos ni esconderlos en notas; escalar a Operaciones o usar flujo programado compatible verificado.
2. Seleccionar conductor activo y compatible, con documentación, vehículo aprobado y saldo/condiciones de comisión suficientes según política. Revisar agenda para evitar solapamientos; puede estar Descansando y recibir la oferta privada si es elegible. La reserva futura no debe bloquear sus carreras normales antes de iniciar el servicio.
3. Guardar reserva para el conductor. Confirmar nombre, importe, hora y que no se publicará al radar. Verificar lista «Pendiente del conductor» y código/identificador original. No necesita repetición del botón ni publicar una inmediata aparte. Solo el conductor elegido debe verla.
4. Conductor abre Trabajos → Programados en WebApp o versión Android compatible, revisa mapa, origen/destino, tiempo y precio; confirma o rechaza. Notificación enviada no equivale a entrega ni confirmación. Revisar estado guardado, aviso/reminder (30 minutos antes si configurado) y aceptación real. Si no acepta o vence, no publicar automáticamente a flota ni reasignar sin comprobar historial y operación válida.
5. Tras confirmación, verificar carrera real vinculada y avisar al cliente de forma privada. A la hora prevista, el conductor inicia el servicio y sistema reclama vehículo si está disponible; no simular GPS ni forzar disponibilidad. Si hay servicio real concurrente, resolver el conflicto antes de salida.
6. En caso de rechazo, ausencia o cancelación, aplicar acción autorizada al registro existente, confirmar liberación de comisión cuando corresponda y notificar al cliente. Si requiere otro conductor, conservar historial y fiscalizar que no quedan dos asignaciones activas. Cambios de condiciones exigen nuevo consentimiento.

### 6.2 Reserva programada abierta (condicional)

PR #498 instaló un contrato aditivo con compuerta independiente inicialmente apagada; verificación de disponibilidad actual y versión de Conductor obligatoria antes de operar. No asumir que ya está abierta a la flota porque exista un formulario. Si la función está habilitada y validada por dirección: preparar fecha/hora, paradas ordenadas, pasajeros, modalidad, precio oficial o manual autorizado, duración y plazo de aceptación; verificar ruta y aceptación del cliente. Seleccionar la modalidad de «Programar y ofrecer a conductores compatibles», no publicar carrera inmediata. Al abrir, debe existir oferta futura sin cargo ni asignación; solo información general para elegibles, sin datos personales. El primer reclamante validado por servidor recibe una única reserva; perdedores no acceden a datos privados. Comprobar ganador/expiración/cancelación antes de avisar al cliente. Si la función no está visible/activa, usar reserva privada compatible o elevar a Operaciones; nunca suplirla con una inmediata.

## 7. Seguimiento, cierre e incidencias

1. Operaciones → detalle de carrera y Mapa: verificar estado oficial, conductor, hora de recogida, última actualización GPS y evolución. Ubicación antigua no demuestra abandono; contactar por privado si hay demora real o falta información. Pedir al conductor precisión GPS, conexión e indicación de estado; compartir con cliente solo lo permitido por seguimiento privado.
2. En Conductor: Aceptar → desplazamiento/llegada y claxon de llegada según flujo → recogida confirmada → viaje → Finalizar carrera y valoración. El claxon señala llegada; no prueba por sí solo que el pasajero esté a bordo ni que el viaje terminó. No marcar llegada/recogida/fin por suposición. Verificar cambio de estado en Operaciones.
3. Una reserva privada realizada que quedó indebidamente en accepted/en_route: la WebApp publicada dispone de recuperación bajo claxon (PR #294 + servidor #499), únicamente para reserva privada propia, después de hora prevista/confirmación más duración programada cuando la política autoriza. El conductor debe confirmar explícitamente que recogió, trasladó al cliente y terminó; valorar y cerrar por el mecanismo de recuperación. No se utiliza para simular recogida. En APK anterior al cambio, emplear WebApp; no es permiso para cerrar prematuramente. Si falla, escalar; no forzar estados ni liquidar a mano.
4. Verificar estado finalizado y liquidación en detalle/registro financiero. Agradecer al cliente por privado, solicitar valoración o recoger incidencia sin falsearla. Si el pago al conductor es efectivo/transferencia según acuerdo, TukTuk no recibe ese importe como recarga de billetera por defecto.
5. Comisión: consultar la tasa/evidencia congelada de esa carrera, reserva, liberación/cargo único y saldo; no recalcular carrera histórica con precio actual. La política comercial comunicada es 15% general y 10% para origen por enlace propio Impulsa; cuando otro conductor realiza una carrera originada por enlace Impulsa, los 5 puntos comerciales son parte del 15%, no cargo adicional automático. Consultar política vigente y financiación real, no prometer crédito/recompensa sin estado confirmado. Evitar duplicar débito, reembolso o acreditación.
6. Incidencias: si conductor no llega, vehículo cambia, cliente cancela, tarifa disputada, pago duplicado o situación de seguridad, abrir/revisar incidencia, registrar código y hechos/hora, responsable y solución prevista. Priorizar seguridad real, no divulgar identidad. No borrar evidencias ni cerrar solo por silencio. Cancelación debe usar acción oficial, motivo real y confirmar efectos de saldo/asignación; no eliminar carrera.

## 8. Conductores, Impulsa y WhatsApp

### 8.1 Altas y soporte

1. Orientar interesado hacia aplicación oficial de Conductor (Android autorizado o WebApp, incluida iPhone); explicar vehículo propio, modalidad compatible, registro, GPS, notificaciones y estado Trabajando. No prometer empleo asalariado, vehículo asignado ni carreras garantizadas.
2. En Trabajos → Conductores buscar por identidad/teléfono normalizado; comprobar perfil, vehículo, documentación exigida, foto actual, estado activo y teléfono WhatsApp verificado. Un solo vehículo activo por conductor según regla vigente. Si desea alternar, usar trámite autorizado; no crear duplicado.
3. Solicitar en privado completar faltantes. No enviar fotos/documentos de identidad a grupos. Si existe aviso individual oficial, usarlo solo cuando corresponda y confirmar registro. Cambio de foto: conservar la confirmada por servidor, verificar que guarda; no borrar archivos manualmente.
4. Si no recibe carreras: comprobar perfil, vehículo, Trabajando, GPS preciso, conectividad, alertas y vigencia de ubicación; preguntar en qué zona trabaja. Android: Ajustes → Aplicaciones → TukTuk Conductor → Notificaciones y Permisos → Ubicación precisa durante uso. Revisar versión en Más → Actualización y enlace Google Play si disponible. Si la notificación llega pero la reserva no aparece, anotar versión/compilación y probar WebApp; no repetir asignación ni afirmar que es fallo de entrega.

### 8.2 Impulsa y revisión humana

Explicar incentivo de conductores verificados, enlace personal y tasa efectiva según política. En ficha 360/Impulsa comprobar solicitud y documentación completa. El administrador humano autorizado revisa directamente identidad y anverso/reverso del documento, foto, consentimiento y coincidencia; solo ese responsable pulsa aprobación de identidad y activación. Completo no equivale a verificado. Tras verificar estado activo de Impulsa, actualizar etiqueta Verificado y gestionar ingreso al grupo. Si sale de Impulsa, aplicar procedimiento de suspensión y retirar verificación según instrucción de dirección; reingreso dentro de cinco días se controla antes de la baja definitiva autorizada. No automatizar esa decisión sin validación.

### 8.3 Etiquetas y comunidades

- Cliente (verde): contacto identificado como cliente/interesado en servicio; no etiquetar como conductor por error. Conductores: perfiles registrados verificados contra directorio activo, comparar teléfono único normalizado; excluir no registrados. Pagado: únicamente recargas reales positivas confirmadas, asiento contable y sin reversión, no capturas ni registro. Verificado: Impulsa activo tras identidad aprobada. Las etiquetas no modifican montos ni permisos en Admin.
- Comunidad TukTuk: General para información universal y reglas; Conductor para registrados; Billetera para conductores con recargas verificadas; Impulsa para habilitados; Avisos según acceso definido. Solo Billetera permite conversación de miembros en la configuración observada; otros grupos cerrados. No aprobar en bloque ni divulgar enlaces privados. Mensajes temporales de siete días no sustituyen historial oficial.
- Solicitudes de ingreso: comprobar número con directorio y pertenencia a categoría exacta; aprobar solamente elegibles, rechazar no aplicables y conservar registro de revisión. Invitar a nuevos registrados con enlace vigente desde Administración, no copiar enlaces antiguos. No reinvitar repetidamente sin revisar estado; no usar invitaciones para evadir categorías.
- Salidas: detectar cambio de membresía, revisar causa y contactar individualmente cuando esté autorizado; preguntar si fue error y ofrecer retorno. No obligar ni agregar sin criterio. Nunca equiparar salida de grupo a eliminación de perfil o saldo.

## 9. Recargas y billeteras: control financiero

1. El conductor envía comprobante de transferencia por canal autorizado. Buscar conductor y solicitud en Trabajos → Recargas; validar identidad, referencia, importe real CUP y cuenta receptora autorizada. Usar las plantillas oficiales que ofrece la fila para solicitar datos faltantes o enviar confirmación; no reutilizar datos bancarios de chats anteriores ni incluirlos en este manual.
2. El comprobante no prueba por sí mismo ingreso. Conciliar el aviso bancario recibido en el canal autorizado contra el abono real de la cuenta receptora (registro bancario/financiero): importe, moneda, fecha/hora, referencia, destino y correspondencia. Verificar que el aviso pertenece a ese abono y no a una recarga anterior. Si no existe confirmación independiente, mantener pendiente. Dar prioridad >1.000 CUP y urgencias, sin bajar controles. No enviar credenciales ni extractos completos a terceros.
3. Buscar referencia/comprobante, historial de solicitudes y asiento del ledger ya registrado para evitar doble crédito. Si es duplicado, conservar la solicitud inicial más antigua y su documentación; rechazar las duplicadas mediante la acción oficial, sin liquidarlas ni acreditarlas. Resolver con estado/motivo oficial o escalar Finanzas; nunca borrar ambos registros.
4. Solo Finanzas autorizada confirma recarga cuando el abono real esté verificado. Comprobar asiento único, referencia vinculada y saldo resultante en Billeteras. Si error/reintento, releer estado y ledger antes de repetir; no ajustar saldo con valores arbitrarios.
5. Comunicar confirmación por plantilla oficial y comprobante permitido al conductor, evitando datos de terceros. Actualizar Pagado únicamente si cumple el criterio de recarga real y no reversada. Revisar elegibilidad Billetera; confirmar sin confundir grupo con saldo. Si abono rechazado/no localizado, indicar pendiente o motivo comprobado y gestionar reclamo; no decir pagado.
6. Billeteras: consultar saldo real, promocional, reservas/retenciones, deuda y movimientos según UI disponible; no sumarlos como fondos libres, ni confundir crédito/promoción con ingreso. Conciliar cargos/recompensas de carreras con referencia, estado y política; correcciones, retiros y motor de crédito son condicionales según activación y permisos. No borrar ledger, acreditar fondos artificiales ni efectuar transferencia solo por una captura. Traspasos entre cuentas de un conductor requieren identidad comprobada y autorización prevista (p. ej., segunda administración cuando aplique), no duplicar el saldo.

## 10. Paneles operativos y vigilancia

- Pulso (Trabajos): vista de demanda, actividad y alertas; entrar al inicio y ante cambio de turno, filtrar por período y abrir caso en Operaciones. Un contador no prueba entrega individual.
- Operaciones: buscar por código, estado y fecha; abrir ficha, cotejar recorrido/cliente/conductor, historial y finanzas. Usar acciones visibles según estado y permisos; registrar motivos y verificar resultado. No convertir test en carrera real.
- Mapa: usar Toda la flota, filtros Trabajando/Descansando y vehículo, radar de cercanía y ubicación reciente. Azul disponible, verde en servicio, naranja GPS antiguo, gris apagado según política visual observada. Una posición vieja no demuestra presencia actual. Comparar con hora del GPS. No controlar vehículo ni identidad desde color únicamente.
- Clientes: localizar ficha y servicios por identidad normalizada; corregir datos con autorización, revisar duplicados y vínculos. No fusionar o borrar por homonimia. Usuarios app: módulo de cuentas de aplicación distinto de Clientes operativos; consultar estado y permisos de su vista, elevar discrepancias, no inventar edición disponible.
- Incidencias: clasificar, buscar carrera afectada, registrar hechos, impacto, responsable y próxima revisión; comprobar solución antes de cerrar. No tratar ausencia de notificación como ausencia de reserva sin verificar.
- Salud del sistema: revisar disponibilidad, CPU, RAM, swap, conexiones PostgreSQL, errores HTTP, tareas y latencia que el panel muestre. Anotar hora y tendencia. Diferenciar alerta preventiva y caída; no resetear servidor ni aumentar plan por una lectura aislada. Si error persistente o servicio bloqueado, escalar con evidencia.
- Panel general: revisar resumen del proyecto y comparar períodos equivalentes; comprobar que entorno/proyecto son correctos. Analítica: consultar embudo, solicitudes, aceptación y cierre según definiciones del panel; separar visitas, cotizaciones, trabajos y carreras finalizadas, no afirmar abandono o conversión de WhatsApp sin atribución verificada.

## 11. Administración, Comercial y Tarifas

- Configuración operativa (Trabajos): consultar operación, búsqueda de conductores, territorio y pruebas según permisos. No cambiar radio, cobertura, disponibilidad o modo prueba sin decisión autorizada. Pruebas quedan identificadas y aisladas; nunca enviarlas a flota real sin autorización y condiciones controladas. Después verificar que estado normal sigue intacto.
- Comercial: revisar Ofertas TukTuk, Impulsa, Captación/Referidos y políticas visibles. Diferenciar campaña publicada de borrador, beneficio real de anuncio, comisión nueva de snapshot histórico. Verificar elegibilidad, fecha, acumulación y permisos antes de solicitar cambio; no activar motor, recompensa ni beneficio por intuición. Usar materiales y canales autorizados; separar Cliente de Conductor.
- Tarifas / centro de precios: Ajuste general, Pasajeros, Carga y Mensajería. Consultar versión publicada y condiciones por vehículo/modalidad, ruta, horario y política. Simular antes de proponer cambio, documentar comparación y someter a autorización/validación. No modificar tarifa global por una cotización individual ni publicar sin verificación. Precio manual de Asistencia no altera tabla de tarifas.
- Configuración → Ajustes generales: revisar parámetros y permisos, no cambiar por solicitud externa sin aprobación. Empleados: consultar quienes tienen acceso y otorgar/retirar solo con autorización, mínimo privilegio. Comunicados: verificar destino, texto y público antes de enviar; no confundir aviso individual y masivo. Integraciones: consultar estado y escalar fallos; no exponer ni regenerar secretos por cuenta propia.
- Auditoría: buscar por fecha, actor, permiso y entidad; conservar motivo, identificador, estado anterior/posterior cuando aparezca. No alterar la evidencia. La ausencia de una opción en UI debe revisarse con un autorizado. Los pasos de detalle de estos módulos requieren confirmación visual de las pantallas para su próxima edición; la navegación sí se verificó en código.

## 12. Escalado, continuidad, publicación técnica y privacidad

Ante error, conservar código de carrera/cotización/recarga, hora local y UTC si se conoce, navegador/versión/compilación, mensaje exacto, paso reproducible y efecto observado. No repetir acción con dinero o publicación; consultar estado primero. Si hay privacidad, pago, seguridad, doble asignación o riesgo de cliente, escalar inmediatamente a dirección/Finanzas/Tecnología según competencia. El operador puede seguir atención por WhatsApp pero debe informar que espera confirmación; no prometer estado falso. Registrar resolución y avisar al cliente/conductor afectado de forma autorizada.

Regla tecnológica: cambios desde main limpio mediante PR, pruebas aisladas, revisión de permisos e idempotencia, WebApp antes de APK. Verificar CI, despliegue exacto y pantalla/flujo web, incluyendo usuario distinto que deba ser rechazado; luego compilar Android únicamente cuando se autorice, con configuración funcional, número de versión y pruebas en app instalada. El AAB de Google Play no es APK instalable; aprobación de tienda no demuestra funcionamiento. No borrar historial, aplicar migraciones masivas a ciegas, forzar estados o usar carreras reales como pruebas. Si hay cambio de servidor, validar que no alteró carreras, ledger o permisos ajenos. Documentar rollback y comprobar resultado.

Privacidad: compartir solo necesidad mínima y destinatario correcto. Datos de viaje, dirección exacta, teléfono, comprobante, carné y ubicación pueden quedar únicamente en canales privados autorizados. No enviar enlaces internos de grupos ni datos bancarios fuera de su uso autorizado. Nunca usar identificadores reales en capturas de manual. Desconectar sesión al relevo si procede, pero conservar cuenta institucional y mecanismo seguro de recuperación.

## 13. Material de consulta rápida y control documental

Plantilla orientativa de cotización: «Referencia [código]. Recogida [fecha/hora y zona]; destino [zona]; paradas [orden]; [modalidad], [pasajeros]; total [importe CUP]. Si está de acuerdo con estas condiciones, responda ACEPTO a este mensaje. La asignación se confirma aparte». Usar la plantilla oficial del sistema si está disponible.

Plantilla de oferta pública: «[Código TUK] · [Modalidad] · [Zona origen] → [Zona destino] · [hora] · [precio CUP]. Disponible en TukTuk. Aceptar mediante la aplicación». No incluir identidad ni contacto del cliente. Retirar difusión al asignarse.

Plantilla de confirmación privada: «Su viaje [referencia] quedó confirmado para [hora]. El conductor asignado se mostrará en el seguimiento autorizado. Gracias por confiar en TukTuk». Enviar solo si el estado confirma asignación. Cierre: «Gracias por viajar con TukTuk. ¿Cómo fue su experiencia? Si tiene alguna incidencia, estamos para ayudarle». Evitar pedir opinión pública con datos personales.

Lista de control de carrera: cliente identificado; ruta completa y pasajeros; hora/modalidad; tarifa válida; aceptación real; un código; publicación/asignación confirmada; seguimiento; cierre/valoración; comisión única; agradecimiento. Lista de recarga: identidad; solicitud inicial; referencia única; abono real; autorización; asiento único; saldo; confirmación; etiqueta y grupo si aplica. Lista de relevo: pendientes con responsables, prioridades, próximas horas y riesgos; confirmación del siguiente operador.

### Referencias y límites de versión

- Navegación: repositorio interno vrixora-admin-canvas, main 7584f232697a0466db1e5b63cb0c71cd219b7bb1 (navegación contrastada con 5553d289cd0ce5615d4dda8ae095b54191bc2a45), `src/lib/admin-navigation.ts`, `docs/TUKTUK_PROGRAMAR_Y_ASIGNAR.md`, `docs/ADMIN_PROGRAMAR_OFERTA_ABIERTA.md`, `docs/ADMIN_MANUAL_PRICE_MIGRATION_LEDGER.md`, `docs/TUKTUK_IMPULSA_COMISIONES.md`, `docs/TUKTUK_WALLET_CREDIT_ENGINE.md`, `docs/COMERCIAL_V2_ALCANCE_Y_PRUEBAS.md`. La documentación histórica contiene estados de borrador; se distingue de evidencia de producción posterior.
- Precio manual #497 confirmado en main; #498 contrato instalado con política inicialmente apagada: verificar activación vigente; #499/#500 recuperación/guard de salida aplicados y #294 Conductor WebApp publicada. #506 aceptación simplificada desplegada y verificada en WebApp (main 7584f232). No se afirma que la APK instalada contenga recuperación #294.
- Los procedimientos de WhatsApp y relevos derivan de reglas operativas de dirección. Capturas, etiquetas, grupos y plantillas oficiales pueden variar por permisos/versiones. No se probaron las acciones con datos reales para confeccionar este manual. Antes de aprobar v1.0, dirección debe recorrer los módulos con operador de prueba autorizado y validar etiquetas/acciones; incorporar capturas anonimizadas y ajustar toda condición marcada pendiente.

Historial de revisiones: v1.0 (26/12/2026), primera edición integrada de trabajo; aprobación del propietario pendiente. Responsable de actualización: Operaciones con Tecnología/Finanzas y control de cambios; conservar versiones anteriores y fecha de vigencia. Revisar al cambiar reglas de precio, comisiones, WhatsApp u orden de difusión, procedimientos de identidad y recargas, versiones de WebApp/APK o permisos. Cada PR funcional debe revisar este manual, versionarlo y actualizar el historial cuando cambien pasos o políticas, sincronizar el texto canónico con la nueva migración de lectura y aprobar la prueba de coincidencia; si no altera procedimientos, dejar constancia en el PR. Nunca reescribir migraciones ya aplicadas.
$manual$)
    ELSE NULL END
$$;
REVOKE ALL ON FUNCTION app_private.admin_get_tuktuk_manual_v1(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION app_private.admin_get_tuktuk_manual_v1(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_get_tuktuk_manual_v1(target_project_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  SELECT app_private.admin_get_tuktuk_manual_v1(target_project_id)
$$;
REVOKE ALL ON FUNCTION public.admin_get_tuktuk_manual_v1(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_get_tuktuk_manual_v1(uuid) TO authenticated;
