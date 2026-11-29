-- Fase 1: conciliación previa a devoluciones voluntarias.
-- Solo lectura; ejecutar como operador autorizado en un entorno administrativo.
-- No desplegar como RPC ni exponer a usuarios. No crea tablas ni modifica saldos.
-- El resultado contiene información financiera individual: no publicar ni almacenar en GitHub.
-- Issue de seguimiento: alejandrodiscoveryy-ar/tuktuk-backend#4.
BEGIN TRANSACTION READ ONLY;
WITH scope AS (
  SELECT id FROM public.projects WHERE slug = 'tuktuk-control'
), paid AS (
  SELECT t.project_id, t.user_id, sum(t.amount) AS contributed_cup
  FROM public.topups t JOIN scope s ON s.id=t.project_id
  WHERE t.status='confirmed' AND t.currency='CUP'
    AND NOT EXISTS (
      SELECT 1 FROM public.marketplace_topup_reversals r
      WHERE r.project_id=t.project_id AND r.topup_id=t.id
    )
  GROUP BY t.project_id,t.user_id
), ledger AS (
  SELECT w.project_id,w.user_id,
    coalesce(sum(w.impulsa_delta),0) AS impulsa_cup,
    coalesce(sum(w.debt_delta),0) AS debt_cup
  FROM public.wallet_transactions w
  JOIN paid p ON p.project_id=w.project_id AND p.user_id=w.user_id
  GROUP BY w.project_id,w.user_id
), reconciled AS (
  SELECT p.project_id,p.user_id,p.contributed_cup,
    b.real_balance AS real_balance_cup,
    b.real_reserved_balance AS real_reserved_cup,
    b.real_available_balance AS real_available_cup,
    coalesce(l.impulsa_cup,0) AS impulsa_cup,
    coalesce(l.debt_cup,0) AS debt_cup
  FROM paid p
  CROSS JOIN LATERAL app_private.marketplace_wallet_source_balances(p.project_id,p.user_id) b
  LEFT JOIN ledger l ON l.project_id=p.project_id AND l.user_id=p.user_id
)
SELECT r.user_id,pr.display_name,r.contributed_cup,r.real_balance_cup,
  r.real_reserved_cup,r.real_available_cup,r.impulsa_cup,r.debt_cup,
  CASE WHEN r.debt_cup<>0 THEN 0 ELSE greatest(0,least(
    r.contributed_cup,r.real_available_cup,
    r.real_balance_cup-r.impulsa_cup-r.real_reserved_cup
  )) END AS provisional_refundable_cup,
  CASE WHEN r.debt_cup<>0 THEN 'review_debt'
       WHEN r.real_reserved_cup<>0 THEN 'review_reservations'
       WHEN r.contributed_cup<>r.real_balance_cup-r.impulsa_cup THEN 'review_difference'
       ELSE 'review_payment_evidence' END AS review_reason
FROM reconciled r
LEFT JOIN public.profiles pr ON pr.id=r.user_id
ORDER BY pr.display_name,r.user_id;
ROLLBACK;
-- IMPORTANTE: la estimación no autoriza una transferencia. Contrastar el pago original
-- y descartar pruebas o pagos manuales no conciliados. Revalidar dentro de la futura
-- transacción con bloqueo de billetera. No usar esta consulta como cálculo de reservas.
-- Los reembolsos futuros deben restarse del principal elegible; esa fase no existe aún.
