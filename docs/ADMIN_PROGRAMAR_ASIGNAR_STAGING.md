# Programar y asignar · verificación aislada de Admin

Esta interfaz se entrega apagada. No equivale todavía a un viaje operativo: la reserva privada y su confirmación no hacen cargo de comisión, no aplican descuentos, no envían mensajes al cliente y no inician ni publican una carrera en el radar.

En una base y compilación de **staging**, con clientes, conductores y rutas ficticios:

1. Aplica la migración de reservas en staging. Activa la compuerta del proyecto de prueba y verifica que la respuesta autorizada de `admin_marketplace_scheduled_assignments_ready` sea `true`.
2. Compila Admin con `VITE_ENABLE_SCHEDULED_ASSIGNMENTS=true` solo en staging y configura esa compilación para conectarse a la base de prueba. Sin esta variable, la pantalla no consulta ni muestra el flujo. Con variable activa, una respuesta no autorizada, errónea o distinta de `true` también mantiene la opción oculta.
3. En **Trabajos → Atención al cliente → Programar y asignar**, identifica al cliente de prueba, selecciona el vehículo, marca los dos puntos del mapa y elige fecha/hora de Cuba, duración, importe CUP y un conductor. Guarda cada tramo por separado. Comprueba que la solicitud habitual no se publica ni pasa por la cotización automática.
4. Revisa que el conductor elegido vea la reserva y nadie más. Comprueba confirmación, rechazo, cancelación vigente, vencimiento y conflictos de horario. Tras rechazo o vencimiento, reasigna manualmente a otro conductor y verifica historial, idempotencia y ausencia de difusión a la flota.
5. Mantén producción desactivada hasta comprobar de punta a punta activación de carrera real, permisos, notificaciones pertinentes, descuentos, comisión y contacto con el cliente. La verificación de Admin no sustituye las pruebas de Conductor ni autoriza el despliegue.

Antes de habilitar: revisar escritorio y móvil (360/390 px), claro y oscuro, teclado/foco y estados de carga, error y vacío con datos ficticios.

## Prueba de aceptación: oferta privada y recordatorio

- Usa una cuenta de operador, dos conductores y una clienta ficticia en un entorno aislado. No compartas credenciales ni uses datos reales. Primero verifica la WebApp; después, una APK de prueba generada por GitHub. Mantén desactivados los envíos y los cobros de producción.
- Conductor A en **Descansando**, sin GPS reciente y con notificaciones habilitadas; conductor B disponible. Asigna a A una recogida con precio fijo CUP, fecha y hora de La Habana. Verifica que el aviso llegue solo a A, con la pantalla bloqueada. Tócalo: debe abrir la oferta en **Carreras**, no difundirla al radar. A ve fecha, hora, punto de recogida y precio antes de aceptar.
- Confirma como A. Comprueba **Programados**, el estado **Confirmada** en Admin y que el chofer no pase a ocupado antes de iniciar. Repite el toque: una carrera y una reserva de comisión en la base aislada, nunca un cobro real. Si se rechaza, no se envía a la flota por defecto.
- Verifica un solo recordatorio 30 minutos antes de la recogida. Adelanta el reloj de prueba para comprobar la hora y la deduplicación. Comprueba que cancelación o reasignación impidan avisos pendientes al chofer anterior. Si un aviso previo quedó visible, su enlace no debe permitir aceptar una oferta que ya no le pertenece. Un registro «enviado» no equivale a ver el aviso en el dispositivo.
- Registra por separado evidencias de Admin, WebApp, APK, cancelación y entrega en pantalla bloqueada. Con una clienta que solo usa WhatsApp, el operador verifica el estado en Admin y coordina por el chat original; esta prueba no envía mensajes a ninguna clienta.
