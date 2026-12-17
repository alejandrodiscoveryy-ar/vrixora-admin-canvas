# Private scheduled commercial pilot: review and rollback ledger

No opt-in rows, real trips, charges, messages, or router edits are part of this bundle. Keep the draft unchanged in production until preflight is signed off. The checked-in SQL under docs is not picked up by Supabase migrations. Stage the following scripts in their own time-ordered review migration artifacts, or apply by exact tracked checksum using the established migration pipeline; do not shell-paste chunks.

| Order | SQL file | What changes |
| --- | --- | --- |
| 1 | supabase/migrations/20261217183619_marketplace_private_scheduled_assignments.sql | Private model and disabled project policy, no initial rows |
| 2 | docs/security/marketplace-scheduled-route-proof-candidate.sql | Server-bound route proof |
| 3 | docs/security/marketplace-scheduled-customer-confirmation-candidate.sql | Explicit customer confirmation by operator |
| 4 | docs/security/marketplace-scheduled-commercial-bridge-candidate.sql | Private-to-canonical bridge and disabled commercial policy |
| 5 | docs/security/marketplace-scheduled-wallet-snapshot-candidate.sql | Capture exactly the existing wallet rules for linked bookings |
| 6 | docs/security/marketplace-scheduled-finance-core-candidate.sql | Scheduled-only private finance entry, linked departure trigger; no replacement of ordinary public.accept_job |
| 7 | docs/security/marketplace-scheduled-real-job-adapter-candidate.sql | Creates one canonical private job only at approved driver's acceptance |
| 8 | docs/security/marketplace-scheduled-real-job-views-candidate.sql | Replaces only newly introduced private reservation RPCs plus linked cancellation sync |
| 9 | docs/security/marketplace-scheduled-availability-candidate.sql | Preserves selected driver's availability on cancellation before departure |
| 10 | docs/security/marketplace-scheduled-recovery-guard-candidate.sql | Rejects linked jobs in ordinary recovery before any fleet publication; requires step 4 |
| 11 | docs/security/marketplace-scheduled-push-candidate.sql | Disabled per-project outbox opt-in, selected driver only |
| 12 | docs/security/marketplace-scheduled-pilot-candidate.sql | Disabled unless explicit Admin and driver membership exist; SQL readiness and guard |

Preflight: compare live fingerprints of canonical money/settings/ledger/refund, explicit transition writers, outbox columns/claim contracts and all triggers for jobs/service_requests with source. Preserve existing ordinary public.accept_job; both added jobs status triggers must ignore rows without private links. Record migration versions/checksums, previous flags, approved exact project/admin/driver IDs, timestamp and reviewer. Stage complete sequence with pins. Prove ordinary publish/accept/cancel/settle remain normal, and scheduled cancel before departure reverses reserve or credit exactly once while not disrupting an unrelated active job. Exercise Android with a selected pilot-only test account and follow existing release procedure; do not send a real notification simply to validate gate state. No fallback to fleet.

Possible deployment levels: the private base, Admin/Conductor code and Edge code can be staged inert with flags unset. No user-facing reservations may be enabled merely by toggling the base policy: the pilot readiness requires commercial gate and installed adapter. Activate after test evidence, approve one Admin + one driver by stable ID only (never name or broad cohort), then opt in only that project. Enable UI only after server negative controls pass. Edge claim opt-in additionally requires exact env TUKTUK_SCHEDULED_ASSIGNMENT_PUSH_ENABLED=true plus per-project push enablement. Positive readiness is availability of the scoped workflow, not notification permission or delivery.

Rollback: first set Edge claim flag off and disable per-project push policy; then disable commercial and base policies atomically for the approved project. Retain allowlist and durable links while draining, so authorized support can cancel unlinked offers and can use canonical cancellation for already linked jobs. Do not delete rows, replay debits, edit ledgers, or drop the departure/cancellation triggers until all real bookings are reconciled. Canceled private previews never unlink or refund by themselves; existing cancellation logic of a linked job must make financial reversals. Each change gets a readback; already dispatched FCM cannot be recalled. Full rollback/drain requires operator audit of pending offers, linked jobs, held funds, status/escalations, and delivery records; do not simply restore files.

Local evidence: canonical wallet/debt/Impulsa and linked synthetic cases pass with ordinary acceptance unchanged; pilot scope, cutoff and linkage status sync pass against disposable PostgreSQL; HTTP mock uses no actual carrier. This is not proof of production schema parity, real-device display, or automatic wallet reversal on every canonical cancellation entrypoint. The real cancellation refund variants must be run in complete staging before enabling live.
