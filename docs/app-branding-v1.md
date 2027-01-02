# Identidad visual independiente — decisión del propietario, 2 de enero de 2027

## Estado y alcance
La sección Configuración → Identidad y marca incorpora, en la cabecera **Marca e identidad visual**, tres selectores: **Vrixora**, **TukTuk Cliente**, **TukTuk Conductor**. No se modifican los archivos vigentes al instalar el cambio. La flecha oficial de TukTuk es el símbolo compartido y Cliente/Conductor pueden distinguirse por un fondo aprobado, no por identidades inconexas. Vrixora conserva su propia identidad.

Cada superficie puede administrar sus recursos sin escribir los de otra: icono exterior y logotipo completo; en TukTuk, imagen de arranque y mascota interior. La web corporativa no tiene pantalla de arranque ni mascota. El icono exterior genera variantes a partir del PNG maestro de 1024×1024. Los demás recursos se cargan individualmente y no generan ni sustituyen iconos de launcher ni avisos. La mascota puede cambiar por fechas especiales; no debe modificar el icono de la aplicación ni su identidad comercial. La decoración navideña interior termina el 6 de enero; conservar el carrito.

## Auditoría de main (2 de enero)
- Admin 951c5ba: ConfiguracionSection tiene un único par logoUrl/iconUrl en public.projects. uploadBrandAsset crea objetos inmutables y genera favicon/PWA/Android/notificación. La fila actual es TukTuk Control (dfb41cea-a812-46f2-b511-7a60bd3d78af). No hay filas Cliente o Vrixora: no conviene crear proyectos comerciales ficticios solo para marca.
- Conductor ed80468: public.get_public_project_identity alimenta el cache de ProjectIdentity, arranque web, imagen interior y arte promocional, y el sincronizador de recursos nativos usa ese mismo iconUrl. La bienvenida consume logoUrl. Cambiar el master antiguo altera múltiples superficies.
- Cliente f168a35: manifest/favicons y launcher empaquetados, cabecera de marca construida con texto; sus recursos no reciben el iconUrl de Conductor.
- Vrixora b6a43cc: una identidad corporativa propia, logotipo SVG y PNG históricos; enlaces de campaña y SEO deben quedar intactos.

## Contrato técnico
Un catálogo de recursos por project_id, app_key y asset_key con versiones independientes. No se cambia el esquema ni el dato heredado projects.icon_url: las versiones antiguas siguen leyendo la identidad congelada. Las aplicaciones actualizadas consultan únicamente su app_key; un recurso ausente, una red lenta o un error dejan su imagen local/legada, no toman la de otra app. Los recursos de branding son públicos por naturaleza; las operaciones administrativas usan el permiso existente settings.manage (y propietario para identidad corporativa) y un registro de auditoría. Validar objeto de storage, MIME, tamaño, variantes completas y revisión esperada. Nunca guardar credenciales, servir imágenes arbitrarias de terceros ni cambiar permisos de operación.

Primera fase: catálogo y editor, sin modificar iconos activos ni habilitar en producción antes de confirmar la migración y las pruebas. Segunda: conectar consumidores de Cliente, Conductor y Vrixora con fallback, respetando arranque offline y presupuesto de red. Los iconos Android solo cambian cuando el propietario autorice una compilación de publicación desde main; el icono de ficha de Play se administra por separado y no se cambia automáticamente. El manifiesto y favicon web deben apuntar a variantes publicadas por aplicación; comprobar comportamiento instalado y caché, no prometer actualización instantánea del icono PWA. Mantener sin cambios reservas, cartera, permisos, GPS y otros servicios.

## Criterios de liberación
- Los tres selectores muestran solo su superficie y sus valores; las subidas o guardados no cambian otra superficie ni otro tipo.
- Previsualización, estados de carga/error, revisiones concurrentes, edición autorizada, auditoría, ausencia de URL arbitraria, fallback offline, tamaños y límites validados.
- Pruebas cruzadas de cada app y de una app antigua: cambio de mascota solo interior, cambio de arranque solo arranque, icono exterior no cambia los otros recursos.
- Build/CI y revisión móvil/escritorio en claro/oscuro; WebApp validada antes de cualquier compilación Android.

### Evidencia inicial
15 verificaciones estáticas de contrato y configuración pasaron en la rama de trabajo. La candidata SQL se ejecutó en un PostgreSQL aislado vía PGlite 0.3.14 con fixtures de permisos y Storage: escritura anónima/ajena rechazada, acceso corporativo de no propietario rechazado, variantes incompletas rechazadas, recurso externo rechazado, revisiones concurrentes protegidas, cinco cambios auditados y lectura por aplicación separada. El script reproducible es tests/app_brand_assets_isolated.mjs; instalar PGlite 0.3.14 en el entorno aislado (no es una dependencia de producción). La prueba aislada no equivale por sí sola a validar permisos de producción.


### Instalación autorizada el 2 de enero de 2027
El propietario autorizó el catálogo privado y su publicación web. Supabase registró la migración `20270102131033_app_brand_assets_v1`. Se conserva exactamente el SQL probado en `supabase/migrations/20270102131033_app_brand_assets_v1.sql`. La lectura de producción confirmó RLS activa, acceso directo a la tabla revocado para anon/authenticated, guardado exclusivo del endpoint autenticado, lectura pública limitada a punteros y catálogo vacío. Las imágenes vigentes de `projects` permanecieron intactas y no se registraron escrituras de activos. El archivo candidato queda como fixture de pruebas del contrato.
