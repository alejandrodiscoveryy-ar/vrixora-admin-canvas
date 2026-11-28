begin;
-- Historical exhausted exchange-rate alerts, not active trips or health events.
-- Preserve original error, attempt history, IDs and body; never requeue.
update public.notification_outbox o
set delivery_status='failed',next_attempt_at=null,claim_id=null,claimed_at=null
where o.project_id in (select id from public.projects where slug='tuktuk-control')
and o.kind in ('daily_exchange_rate','exchange_rate_update')
and o.delivery_status='pending' and o.attempt_count>=5
and o.created_at < timestamptz '2026-10-01 00:00:00+00'
and o.last_error='Could not load device tokens'
and o.claim_id is null and o.sent_at is null;
commit;
