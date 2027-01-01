# Protección de comprobantes de recarga contra doble uso (candidato)
No libera acciones ni concede permisos. No cambia saldos, referencias
históricas, importes o recibos. Los dos RPC nativos exactos se fijan por
hash, propietario, ruta de búsqueda y ACL. El preflight de datos solo
cuenta colisiones de referencias normalizadas. Producción consultada el
1 de enero: 0 grupos duplicados entre el histórico de comprobantes
recibidos y transferencias confirmadas/reconciliadas; no se leyeron
referencias individuales. Repetir antes de instalar. Si aparece una
colisión, parar y revisar; nunca corregir automáticamente una recarga.

El nuevo índice único en comprobantes recibidos conserva el original.
Normaliza solo para deduplicar: mayúsculas, espacios y separadores.
El helper privado bloquea la referencia normalizada en una transacción,
comprueba comprobantes recibidos y la vía legacy de referencias
originales de recargas transferidas, y se llama exclusivamente dentro
de la confirmación canónica, antes de crédito y recibo. El replay
idempotente existente sigue intacto. Un comprobante no se reutiliza en
otra recarga aunque cambien separadores o mayúsculas. No se modifica
la vía no-transfer. Una referencia reservada por una solicitud no
confirmada no se reasigna automáticamente: requiere comprobar el
incidente y el comprobante real antes de cualquier corrección.

Pruebas aisladas ejecutan definiciones exactas de los dos RPC nativos
desde metadatos; ledger y emisión de recibo son fixtures sintéticos.
Prueba PGlite de legado previo, referencia repetida, normalización,
replay y comprobantes cruzados entre ambas vías. CI PostgreSQL 17
verifica ambos sentidos de carrera entre dos sesiones y que solo una
confirmación acredita, con el monto exacto, ninguna doble recepción.
No es una prueba real bancaria ni comprobación de transferencia.
Para delegación financiera posterior, exigir ID de solicitud, conductor,
importe CUP exacto, estado solicitado y comprobante bancario verificado
por el propietario; una captura del conductor no equivale a confirmación.
La acción de acreditar se autoriza explícitamente por cada pago y no se
incluye en lote operacional de 40. No se crea ni envía transferencia.
