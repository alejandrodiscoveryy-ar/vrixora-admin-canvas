# Catálogo de consultas Vrixora para ChatGPT

Alcance: consultas a demanda de toda la operación, por módulos y con los permisos efectivos de la cuenta institucional. No se incluye una herramienta de SQL libre, escritura, publicación, despacho, ni acceso a WhatsApp. No hay monitoreo ni consultas periódicas asociadas al MCP.

| Módulo | Consultas candidatas | Estado |
|---|---|---|
| Asistencia | Cotización activa por referencia: estado, importe y vigencia | Contrato probado con datos sintéticos |
| Operaciones y radar | Estado de carrera, resultado de despacho, conteos de avisos | Inventariar y reutilizar prototipo #475; no desplegarlo tal cual |
| Salud | Disponibilidad, CPU, RAM, swap, conexiones y latencia | Inventariar consultas ya usadas por Vrixora Health |
| Conductores y clientes | Estado de registro y totales, detalle mínimo según rol | Inventariar y limitar los datos |
| Finanzas, billetera y recargas | Estados, conteos, conciliación y comisiones | Inventariar; permisos financieros independientes |
| Actualizaciones y soporte | Estado de versiones, avisos y sus entregas | Inventariar |
| Administración | Roles, permisos efectivos y configuración no sensible | Inventariar; permisos administrativos independientes |

`quote.mjs` es un prototipo sin servidor ni credenciales. El adaptador autenticado deberá reutilizar la lectura de pendientes `admin_list_marketplace_whatsapp_quotes` de Asistencia y comprobar permisos efectivos y pertenencia antes de devolver datos. La pantalla actual requiere acceso de Marketplace y clientes; mantener todas las restricciones de la consulta real. La referencia corta solo se compara dentro de la lista autorizada y rechaza ambigüedades. La ausencia en esa lista no prueba ausencia en todo el historial. La prueba no consulta datos reales.

Antes de habilitar: implementar adaptador con autenticación institucional y roles reales; comprobar aislamiento entre proyectos, errores y revocación; límites de frecuencia y resultados, auditoría sin datos de clientes; integrar transporte MCP remoto y verificar desde ChatGPT con usuario autorizado y otro sin permiso. No usar credenciales de servicio como identidad de consulta.

Verificación local: `node --test tools/vrixora-mcp-read-catalog/quote.test.mjs`.
