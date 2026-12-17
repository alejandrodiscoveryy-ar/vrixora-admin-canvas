# Programar y asignar en Atención al cliente

Borrador funcional de reservas privadas, no habilitado para viajes reales.
La publicación habitual no cambia. No se prueban ni asignan viajes de clientes reales.

## Flujo operativo

1. Identificar al cliente. Usar el mapa de la ruta y crear un registro por tramo.
2. Seleccionar la modalidad, la fecha/hora de Cuba, el chofer y el precio acordado en CUP.
3. Guardar como pendiente de ese chofer. Desde Conductor → Trabajos → Programados
   puede confirmar o rechazar. La confirmación de esta fase solo refleja la reserva.
4. Si rechaza o vence, el modo inicial es manual: reasignar a otro chofer, conservando
   el historial y el precio. No difundir como consecuencia de rechazar o vencer.

## Condiciones imprescindibles para activar el servicio real

- Convertir la confirmación en un trabajo real en la misma transacción, usando el
  propietario/cliente de Atención al cliente y preservando el precio pactado,
  vehículo, origen, destino y `service_requests.scheduled_for`. No se puede cambiar
  la tarifa con el RPC habitual de pasajeros: deriva el importe de la cotización.
  Validar la ruta en el servidor y mantener validación de precio/permissions.
- Usar el mismo motor de aceptación y liquidación de `accept_job`, incluido el
  cálculo efectivo de comisión (Impulsa/descuentos, prueba, crédito, saldo y
  cancelación). No copiar porcentajes ni ajustar billeteras desde el formulario.
  Hoy `accept_job` marca no disponible el vehículo inmediatamente aun cuando
  `scheduled_for` es futuro. Debe desactivarse esa ocupación anticipada exclusivamente
  para esta modalidad y tomar la exclusividad operacional al comenzar el trayecto,
  sin permitir carreras solapadas o manipular la disponibilidad de viajes normales.
- Enrutar el trabajo como privado antes de la asignación: ningún actor distinto
  al elegido puede leerlo o aceptarlo; el radar y las colas de avisos excluyen
  trabajos privados. No utilizar la marca de prueba para saltar cargos o permisos.
- Verificar el evento/estado auténtico de aceptación para el seguimiento privado
  de la clienta y el canal de contacto autorizado. No enviar un WhatsApp simulado
  ni prometer que el cliente ya fue avisado solo porque la reserva está confirmada.
- Añadir dos estrategias independientes después de verificar la conversión:
  decisión manual (reasignar o abrir a flota con confirmación explícita) y
  fallback automático opcional por reserva, apagado de inicio. La apertura a flota
  conserva la hora, el precio y el registro; libera la exclusividad del conductor
  anterior una sola vez a través del flujo normal. Nunca publicar inmediatamente
  una recogida futura como si fuera «ahora» ni cambiar el importe al abrirla.
- Pruebas de extremo a extremo en entorno aislado: conductor equivocado y duplicados,
  dos tramos, rechazo/vencimiento, apertura manual y autoapagada, comisiones
  con y sin descuento, falta de saldo, no ocupar al chofer antes de salir,
  seguimiento privado del cliente, cancelación y liquidación. WebApp primero;
  no crear una carrera real ni subir APK como parte de la validación.

## Vista previa aislada

El borrador permanece protegido por barreras de interfaz y base de datos.
No activar en producción hasta completar la lista anterior. La aplicación
Conductor se puede compilar para pruebas aisladas con
`--dart-define=TUKTUK_PRIVATE_RESERVATIONS_ENABLED=true`; no modifica Android en producción.


## Segunda revisión aislada: los bloqueos del paso comercial

- El candidato de ruta toma las coordenadas guardadas, verifica la geometría con
  el proveedor vigente y conserva la tarifa manual. Su comprobante no autoriza
  publicar ni cobrar.
- La confirmación del cliente registra solo canal, operador y fecha/hora
  verificadas para ese precio y tramo, sin guardar el texto de los mensajes ni
  contactar a nadie. Una reasignación nueva no hereda confirmación por defecto.
- El núcleo financiero candidato reutiliza las ramas canónicas de deuda,
  crédito, prueba y cálculo con Impulsa. Aun así **no es la migración final**:
  hoy `wallet_transition_snapshot` e `impulsa_snapshot_on_publish` solo
  congelan sus datos al pasar por `published`. Un enlace privado no puede
  atravesar esa publicación aunque esté dentro de una transacción: los
  disparadores de ofertas, radar y notificaciones pueden encolar avisos.
  Antes de invocar el núcleo, el adaptador debe reutilizar esas mismas reglas
  en una preparación privada, contra un vínculo persistido y un comprobante
  de ruta unido al consentimiento. No activar la transición financiera
  con valores por defecto ni suponer que un importe nulo es comisión cero.
- Los candidatos separados de instantánea y adaptador probaron en PostgreSQL
  desechable la creación transaccional de un trabajo real privado, con fecha y
  tarifa intactas y el motor canónico de reservas de comisión: sin prueba de
  ruta o consentimiento no crea trabajo, el reintento no duplica cargos y no
  ocupa al conductor antes de la salida. En esta prueba se usa el mismo código
  de monedero de los fixtures y **ningún dato ni contacto real**.
- El guard de salida probado bloquea arrancar antes de la hora o con el vehículo
  ocupado. Todavía se exige la prueba contra el esquema completo, incluidas
  cancelación sin soltar un vehículo ocupado por otra carrera, liquidación,
  historial y comunicación real. El acceso de Admin a «Ver carrera» se muestra
  solo si existe un trabajo real enlazado; abrirlo no equivale a haber avisado a
  la clienta. Falta validar el piloto por la WebApp con el servidor aislado.
