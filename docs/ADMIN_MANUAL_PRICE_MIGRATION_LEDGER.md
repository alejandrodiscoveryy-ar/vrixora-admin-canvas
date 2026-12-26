# Correspondencia de migración de precio manual de Asistencia

Registro del cambio integrado en PR #497, commit main 2d6b1a489406666b39fd3f7c5b3ecacac509e79a, 26-dic-2026:

- Archivo de origen revisado: `supabase/migrations/20261226140000_marketplace_care_manual_price.sql`, blob Git 73cd83d85fb94753749c8d103cedb1fd52a53011.
- Supabase registró por su API de migraciones el nombre **marketplace_care_manual_price** con versión real **20261226144322**. La definición registrada (un solo statement de 22.290 caracteres) se comparó byte por byte con el archivo revisado: coincidencia exacta.
- No repetir la migración por ausencia de la versión nominal 20261226140000 en el historial. La implementación ya está activa. No cambiar/borrar entradas de historial ni aplicar un db push masivo sin reconciliación autorizada.
- El historial se conserva; cualquier futura reparación o rollback deberá ser explícita, mantener cotizaciones/auditorías y respetar permisos. Esta nota no aplica SQL ni cambia el entorno productivo.
