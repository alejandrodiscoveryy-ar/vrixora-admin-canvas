# Directorio de etiquetas activas
Decisión del propietario, 28 de diciembre de 2026. Vrixora es el origen del estado de negocio; WhatsApp Web es la superficie de atención. No se usa API de WhatsApp, no se simula una conexión continua.

- Conductores: alta activa, o conductor registrado posteriormente suspendido. Cliente: ficha de cliente o contacto real de atención comprobado.
- Verificado: exclusivamente Impulsa activo (identidad vigente y perfil Impulsa no revocado). No es sinónimo de alta; no existe etiqueta adicional Impulsa.
- Pagado: recarga CUP confirmada no reversada y saldo real positivo; nunca saldo promocional.
- Foto: falta de archivo de perfil válido o incidencia visual confirmada. No se infiere calidad facial por tamaño de archivo. Una comprobación visual resuelve el marcador manual; la falta de archivo solo desaparece al corregirla en el origen.
- Incidencia: carrera real con incidencia abierta o problema de soporte registrado por operador. Salió: salida del grupo comprobada por operador. Suspendido: estado efectivo de la cuenta; una etiqueta no suspende una cuenta.
- Las etiquetas son acumulativas. No se alteran perfiles, estados de viajes, saldo, membresía, permisos ni verificación mediante el registro de etiquetas.

El directorio es privado, restringido al propietario/administrador por RPC, con filtros combinables y última observación comprobada. Un número ausente, duplicado, con identidad cambiada o con varias fichas/números de la misma persona queda bloqueado para sincronización. Un contacto de WhatsApp sin ficha puede registrarse manualmente solo con evidencia de Cliente o Incidencia. No transferir sus etiquetas a otra identidad automáticamente.

## Reconciliación operativa mediante WhatsApp Web

1. Consultar `app_private.tuktuk_label_directory_v1(project_id)` mediante acceso de gestión autorizado. No usar cuentas personales ni etiquetas de otros proyectos. La vista no contiene datos de ningún otro proyecto.
2. Verificar número exacto y nombre/contexto en el chat individual. Leer exclusivamente las etiquetas activas del chat. No inferirlas por grupo, nombre o foto de WhatsApp. No cambiar etiquetas ajenas al conjunto gestionado.
3. Cuando se comprueba una incidencia, un problema de foto, contacto real de cliente o salida, registrar esa evidencia con motivo concreto y conservar las demás etiquetas manuales. La resolución de Foto requiere cara real en la ficha. Nunca cambiar Verificado, Pagado, Conductores o Suspendido en la plataforma a partir de una etiqueta de WhatsApp. La etiqueta Foto no se aplica a personas sin ficha de conductor activa/registrada.
4. Registro de observación mediante `app_private.tuktuk_record_label_contact_v1(pid,subject_key,phone,manual,observed,expected_revision,reason,'whatsapp_web',null)` solo desde acceso de gestión autorizado. `manual=null` preserva las manuales, `observed=null` preserva la última observación; lista vacía significa verificación expresa de que no hay ninguna. La identidad y revisión se validan transaccionalmente. No inventar una observación ni reemplazar datos por una suposición.
5. Volver a consultar el contacto antes de cambiar WhatsApp. Agregar etiquetas inequívocas; no retirar una etiqueta actual si existe ambigüedad, es un marcador operativo previo sin historial suficiente o no se confirmó la resolución. No aprobar grupos, suspender cuentas ni enviar mensajes por esta tarea. Las divergencias no resueltas permanecen pendientes.
6. Confirmar visualmente las etiquetas después de cada cambio y registrar el conjunto observado y la hora real; si se pierde la sesión o aparece QR, detener. Conservar el estado pendiente si la etiqueta no se verificó; no repetir envíos ni acciones inciertas.

Se usa un read-model por solicitud sin nuevos cron ni procesos de pago. Las revisiones periódicas existentes de comunidad y atención realizan cotejo incremental. Los cambios manuales de Administración y los conjuntos de etiquetas observadas quedan auditados; los cambios automáticos derivan de los registros y auditorías existentes.
