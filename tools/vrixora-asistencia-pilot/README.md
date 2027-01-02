# Asistencia por WhatsApp: prueba sintética, inactiva

Prueba el flujo desde el mensaje hasta una cotización aceptada. No monta rutas, lee WhatsApp, guarda registros, manda mensajes ni crea carreras; todos los puertos se simulan. El permiso de prueba y la autorización aparte para crear clientes son comprobaciones internas del contrato, no cambios a los permisos de producción.

```powershell
node --test tools/vrixora-asistencia-pilot/pilot.test.mjs
```

| Paso | Contrato existente que se reutilizaría en staging |
| --- | --- |
| Interpretación | `interpretManualWhatsAppMessage`; los datos extraídos son sugerencias, no puntos confirmados. |
| Cliente | `admin_lookup_marketplace_care_customer`; alta confirmada por separado con `admin_register_marketplace_care_customer`. Mensajes con otro teléfono pasan a revisión. |
| Mapa | Seleccionar los puntos mediante la interfaz actual (`geocode`, `reverse_geocode`, dibujo de ruta con `route_quote`). Para cotizar, usar la prueba de ruta/tarifa de `marketplace-map-admin-gateway` (`care_route_verify_v1`), no distancia ni precio aportados por WhatsApp. |
| Cotización | `admin_prepare_marketplace_whatsapp_quote`; el adaptador futuro traduce los campos nativos a valores normalizados y no replica precios. |
| Envío/aceptación | La prueba no envía. Usa evidencia simulada del envío ya observado en el chat, antes de `admin_mark_marketplace_whatsapp_quote_sent`. Una respuesta exacta con referencia e importe, en el chat correcto y dentro de la vigencia, habilita `admin_confirm_marketplace_whatsapp_quote`. El RPC original solo registra una constancia del operador. |
| Fin de la prueba | `readyForExistingPublish` es un resultado inerte para el operador autorizado; no confirma publicación ni genera cola. La acción original de Asistencia queda por separado y vuelve a verificar sus propios requisitos. Sin llamadas al radar, asignación ni alertas. |

Antes de pasar a staging: puertos ligados al operador y proyecto de prueba, servicio de rutas/tarifas configurado en el servidor, chat de test, evidencia comprobable y permiso explícito para cada tipo de escritura. La prueba usa un flujo en memoria; en staging la única fuente de verdad sería la cotización persistida por Asistencia. No exponer RPC genéricas ni puertos de publicación.

## Prueba directa de la entrada de Asistencia

```powershell
node --test tools/vrixora-asistencia-pilot/existing-intake.test.mjs
```

La prueba usa un sobre ficticio de WhatsApp comercial y ejecuta los cuerpos exactos de los dos callbacks de Admin (`extractWhatsAppMessage` y `recoverWhatsAppQuote`) en un arnés de estado, junto con el parser real. No monta React, no toca Admin en producción ni envía mensajes. El sobre y la deduplicación solo existen en la prueba. La recuperación exige selección manual de la cotización y comprobación de su identificador, clave y teléfono; no supone un enlace automático entre el ID del mensaje y la cotización.

El paso manual comprobable, cuando se disponga de un entorno aislado, es abrir el chat autorizado en WhatsApp, copiar el mensaje a «Mensaje recibido» en Atención al cliente y usar «Detectar datos». Para retomar, seleccionar la cotización guardada correspondiente; no volver a pegar el mensaje inicial sobre una cotización en curso. Sin webhook, credenciales de WhatsApp Cloud ni publicación en este piloto.