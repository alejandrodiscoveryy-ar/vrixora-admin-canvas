# Scheduled availability: canonical parity and rollout

Ordinary trips settle even with another accepted job. The baseline finish and incident callbacks, however, refuse to free the same vehicle if another accepted job exists. A future linked reservation is canonical accepted but does not own the availability lock until it moves to en_route. Baseline driver/customer pre-service cancellation instead writes is_available=is_active regardless of ownership. For a linked job canceled before acquiring the lock, skip that assignment mutation; the legacy financial and job state operations still run.

The review-only companion SQL patches one exact availability clause per function, all in one transaction. It fails before committing if any exact anchor is absent or ambiguous. It excludes only accepted jobs with a canonical scheduled link from availability blockers, including overdue-but-not-started bookings. Ordinary accepted jobs, launched scheduled jobs (including en_route, pickup, in_progress), and unresolved incidents still block. Scheduled cancellation after departure still follows ordinary cancellation. Cancellation never forces a pre-departure linked vehicle from false to true or true to false. No wallet, commission, permissions, job history or messages are changed here. Re-review the existing canonical driver/customer cancellation business rules for the project wallet modes independently.

Read-only production parity (no rider data):
```sql
begin read only;
select name, to_regprocedure(name) is not null as present,
       md5(pg_get_functiondef(to_regprocedure(name))) as fingerprint
from (values
 ('app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid)'),
 ('public.admin_resolve_marketplace_incident(uuid,uuid,text,text,uuid)'),
 ('public.cancel_my_marketplace_job(uuid,text,uuid)'),
 ('public.cancel_marketplace_customer_job(uuid,text,uuid,text,uuid)'),
 ('public.accept_job(uuid,text,uuid)')
) checked(name);
rollback;
```
Capture the exact four function definitions and their fingerprints privately before any application. Compare to reviewed staging source; validate no financial clauses or ACL/owner attributes changed. Reapply original definitions from the captured release ledger only after disabling the pilot and draining/reconciling bookings, not while linked accepted jobs remain. The new helper can stay dormant. This SQL does not touch ordinary accept_job.

Synthetic test runs the exact historical availability statements before/after the candidate against disposable PostgreSQL. It demonstrates historical failures and corrected availability for accepted future, actual travel states, unresolved incidents, disabled vehicle, and pre-departure linked cancellation. It does not replace isolated staging validation using full live-parity function definitions and canonical driver/customer/Admin/wallet journeys, including race order between scheduler and ordinary cancellation. Do not enable production on this fixture alone.
