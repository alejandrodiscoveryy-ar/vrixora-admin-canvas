# Cierre de la auditoría estructural de TukTuk: fase 1

Fecha de corte: 7 de diciembre de 2026. Seguimiento: #469. Lecturas de producción sin modificaciones; prueba de Aliados exclusivamente en PostgreSQL desechable.

## Permisos: mantener los perfiles existentes

| Perfil | Se conserva | Límite de las mejoras |
| --- | --- | --- |
| Dueño y Administrador | Los permisos del proyecto observados son iguales para ambos. | No confundir equivalencia funcional con transferencia de propiedad. Incluye correcciones y devoluciones sensibles. |
| Contabilidad | Gestión de pagos y recargas, consulta y conciliación. | No ampliar a corrección o devolución sin una decisión explícita y verificada. |
| Comercial y Marketing | Un solo perfil existente: campañas, métricas, captación, ofertas, referidos, Impulsa y administración de Aliados según sus permisos vigentes. | No añadir otro perfil ni otorgar pagos o devoluciones. Revisar el alcance de los datos personales de los Aliados por necesidad operativa. |
| Soporte | Perfil existente; sin ampliación. | Mantener los límites actuales mientras se inventarían las funciones nuevas. |

El registro de pagos de Aliados exige actualmente los permisos de gestión comercial y de pagos. En la matriz revisada solo Dueño y Administrador reúnen ambos. Mantener ese circuito hasta que se apruebe un flujo separado de preparación comercial y confirmación contable. No abrir el permiso financiero a Marketing ni el comercial a Contabilidad para resolverlo.

En las tres cuentas consideradas para el acceso privilegiado (propiedad, gestión de pagos o de miembros) no figuraba un factor verificado propio de Supabase. Eso no indica si Google exige o no el segundo factor. No se accedió a identidades ni secretos. Antes de cualquier requisito adicional: confirmar la política de Google, preparar una recuperación segura del administrador, verificar acceso del propietario y probar con cuentas de ensayo que los permisos no se amplían. No bloquear cuentas, revocar sesiones ni activar cambios de autenticación como parte de esta fase.

## Informe privado de Aliados, sin inicio de sesión

En el código vigente el informe requiere una clave de enlace, que se contrasta con una huella guardada y caduca. Devuelve identidad comercial básica del aliado y métricas agregadas, no teléfonos, documentos, direcciones, claves ni detalle de viajes. La rotación requiere permiso comercial y pertenencia del aliado al proyecto indicado.

La prueba nueva ejecuta las funciones existentes en una base desechable con registros ficticios. Comprueba campos permitidos, vigencia, sustitución inmediata de la clave anterior, rechazo de claves malformadas y aislamiento entre proyectos. No se rotan enlaces reales. El permiso de ejecución pública del informe es intencional; no equivale a disponibilidad del informe sin su clave.

## Siguiente fase, sin tocar carreras ni saldos

1. Inventariar la copia recuperable más reciente y el procedimiento para volver a una versión estable de la WebApp. Ensayar solo en un entorno aislado, sin servicios que puedan disparar avisos, cargos o escritura en producción; conservar evidencias de restauración y definir quién puede autorizar una recuperación real.
2. Comparar una cancelación, un cargo y una devolución en los historiales existentes de Cliente, Conductor y Vrixora. Partir de pruebas ya hechas e incorporar solo explicaciones faltantes, sin cambiar importes, estados, tarifas ni despacho.
3. Actualizar el PRD con la evidencia comprobada después. No generar APK ni alterar la operación.
