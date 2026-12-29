# Native integration inventory and staged activation checklist

Reference: main commit `e935b280f64c764ae4fc4c162a2da4b61f518a5f`,
verified identical blobs in draft #546 at `928f573c423867f61d832f3311c882867b978594`.
The companion JSON records 46 exact Git blob identities and lexical function declarations.
These are **repository sources**, not a dump of currently deployed pg_proc definitions.
The source audit fails on drift. No production SQL, grant, deployment or action is authorized here.

## Prioritized implementation map

P0 blocks any real native creation. Add guards before publishing a single company job,
not afterward. Preserve existing customer ride modes; no change to rates for ordinary jobs.

| Area | Native entry points and guards to review | Required change / test |
| --- | --- | --- |
| P0 origin and finance discriminator | `jobs`, `service_requests`, `job_assignments`, `job_events`, `protect_job_pricing_snapshot`, `lock_service_request_on_job_publication`, `protect_published_service_request`, `protect_job_assignment_provenance`, `job_assignments_billing_mode_check`, `marketplace_incident_resolutions_billing_mode_check` | Immutable company-route/proof/quote/native job provenance before published status; composite keys; new explicit company_net_paid mode, zero native commission rate/amount only for exact company link; reject company mode without link and legacy mode with link. Existing ordinary three modes keep their checks and provenance. |
| P0 native publish | `publish_marketplace_customer_job`, `publish_marketplace_customer_job_v2/v3`, `publish_marketplace_customer_job_protected`, `app_private.publish_marketplace_customer_job_comfort_core`, `admin_publish_marketplace_care_job`, `admin_republish_marketplace_job`, ordinary request v2/promo/ally | Reject B2B origins from generic request/publish/republish. Dedicated transaction uses existing event/idempotency primitives and exact accepted quote; service request/customer identity mapping must not expose a company to unrelated consumers or invent a customer. Use existing operations permission `marketplace.manage` and finance authorization `payments.manage` where relevant; company contract manager (`members.manage` in candidate) is not by itself broad operational permission. Company account maps once under audited policy only. No actual user/customer/job creation until staging gate. |
| P0 eligibility, feed and push | `marketplace_driver_can_receive_job`, `marketplace_driver_can_view_job`, `marketplace_dispatch_candidate_state`, `marketplace_dispatch_policy_allows`, `enforce_marketplace_dispatch_acceptance`, `enqueue_marketplace_job_offers`, `enqueue_marketplace_job_offer_wave`, `dispatch_marketplace_offer_waves`, `enqueue_marketplace_job_reminders`, `marketplace_reminder_recipient_eligible`, `claim_push_notification_batch`, `marketplace_promo_preferred_eligible`, `admin_get_marketplace_job_notification_recipients`, send-push-notifications Edge | Generic audience excludes linked jobs before any trigger/outbox. Dedicated narrow eligible projection uses active confirmed identity/Impulsa approved/no revocation, active profile, compatible cargo vehicle and exact physical capacity, available balance >0 and no debt. No wallet reservation/charge or trial-credit substitution. Offer payload net CUP and support INCLUDED, no gross/fee/USD/FX/recipient PII. Outbox claim/recheck same eligibility, bounded fanout and no WhatsApp group send. |
| P0 reads / privacy | `list_my_marketplace_available_jobs`, `list_my_marketplace_available_jobs_with_details` / v2, `list_my_marketplace_jobs`, `list_my_marketplace_jobs_with_details`, `get_my_marketplace_customer_contact`, `get_marketplace_customer_job`, `get_marketplace_customer_tracking_snapshot`, `list_marketplace_customer_history`, marketplace-map-gateway and marketplace-customer-gateway, jobs/service_requests RLS, realtime/public views | Ordinary endpoints exclude company job. Dedicated actor-scoped ticket returns net/support/stop count, and only assigned driver can see pickup and proof stop sequence, address/phone/reference. Company reads its own operational data, not fleet/internal pricing; admin separates business data from operation. Review all direct database view grants, policies, events/realtime and deep link clients; no company membership granted admin. |
| P0 native acceptance | `accept_job`, `accept_job_v2`, `app_private.accept_job_comfort_core`, `accept_and_start_my_marketplace_job` / v2, `advance_my_marketplace_job` | Dedicated atomic path with job lock, current exact approval + proof validity, driver/vehicle/profile/live wallet availability and race/overlap locks; one assignment, zero native commission amount, zero commission reservation, one immutable execution link. Idempotency actor+job+key; concurrent drivers first wins. Ordinary acceptance including Confort wrappers rejects linked B2B (cannot silently charge 15% again). Ensure mode-specific native transition guard for pickup/in_progress and exact custody confirmation. |
| P0 private and open reservations | `driver_respond_marketplace_scheduled_assignment`, `admin_create_marketplace_scheduled_assignment`, `admin_reassign_marketplace_scheduled_assignment`, `admin_cancel_marketplace_scheduled_assignment`, `driver_claim_marketplace_open_scheduled_offer`, `admin_publish_marketplace_open_scheduled_offer`, `admin_cancel_marketplace_open_scheduled_offer`, `marketplace_open_scheduled_push_current`, private departure patch at 20261226152200 | Neither booking mode may substitute for company dispatcher. For tomorrow: approved company order can remain pending; reverify map proof before offering/accepting after 15-min expiry without recomputing accepted price. Operational overlap/availability uses existing locks/departure rules; no new assignment/reservation API grants here. |
| P0 finish / ratings | `app_private.finish_marketplace_job_core`, `finish_my_marketplace_job`, `finish_marketplace_customer_job`, `admin_finish_marketplace_job`, `advance_my_marketplace_job`, `create_my_marketplace_customer_rating`, `create_marketplace_customer_rating`, `driver_marketplace_scheduled_manual_finish_policy`, `driver_finish_private_scheduled_job_with_rating` | Old completion paths reject B2B; dedicated completion in canonical locked transaction with all exact stop receipts (recipient name, signature, photo), complete pickup, assignment/provenance, zero wallet reservation/debit/reversal; one completion event, native state settlement and one B2B due record. Driver app cannot skip via ordinary rating modal, legacy APK preflight, admin or customer finish. Custody incidents/partial deliveries need explicit policy, not automatic completion. |
| P0 cancellation / incident / recovery | `cancel_my_marketplace_job`, `cancel_marketplace_customer_job` including pre-trip guards, `marketplace_no_show_guard`, `get_my_marketplace_cancellation_policy`, `marketplace_recover_cancelled_job`, `recover_marketplace_customer_job`, `admin_recover_marketplace_customer_job`, `marketplace_retry_excludes_driver`, `marketplace_cancellation_notice`, `admin_resolve_marketplace_incident`, `expire_unassigned_marketplace_jobs_v1`, ordinary republish | Generic cancel/recover/expiry must not mutate company-linked job as ordinary. Implement explicit linked cancel before pickup, then custody-aware issue workflow after pickup; no wallet refund for non-existent commission, no second native job for same exact route, no new route after quote without explicit versioned recovery policy. Terminal canceled/incident not payable automatically. Preserve receipts and status/audit; no claim of total loss or automatic charge/refund yet. |
| P0 ledger and commercial controls | `wallet_job_charge_enabled`, `wallet_can_finance`, `marketplace_attribute_commission_reservation`, `marketplace_classify_wallet_transaction`, `impulsa_enqueue_reward`, `impulsa_on_commission_reversal`, `impulsa_process_one`, `wallet_cash_collected`, `protect_commission_reservation_provenance`, `admin_resolve_marketplace_impulsa_withdrawal_v1` | Hard deny all ordinary job-commission entries/reservations for company; classify company fee once on B2B receivables/collection, not wallet ledger, not Impulsa commission-derived reward. Payable to conductor remains due until separately authenticated/manual-authorized proof of transfer. No helper independent payout. Amount in native job final_price = net exact CUP; USD, FX, fee, gross remain internal snapshots. Payout rail and reconciliation unspecified, so never label due as paid. |
| P1 history/observability | `list_my_marketplace_income_changes`, `list_my_marketplace_income_verification`, `admin_get_marketplace_overview`, `admin_list_marketplace_jobs`, `admin_get_marketplace_job_detail`, `admin_get_operational_pulse_v1`, `admin_list_marketplace_incidents`, wallet summaries | Preserve normal reports. Separate internal B2B fee generated/collected, payable/paid, and ordinary ride earnings. Driver history net/support only. Company history scoped. Measure no extra calls/provider cost and no data leakage. |

Supabase Confort runtime migration 20261226233100 pins pre-patch function hashes and creates
wrapper/core splits. Do **not** apply old function body over these wrappers. Native integration
must inspect the current deployed definitions/read-only fingerprints and reconstruct exact
current migrations in a disposable environment before producing a surgical patch. Manifest
is a code-review drift gate, not proof of deployed schema parity.

## Test evidence and limitations

The repository's ordinary wallet fixture executes five SQL bodies that the inventory script
compares byte-for-byte with the historical actual 20261114215438 migration (accept, finish core,
incident resolver, available list, receive eligibility). It tests existing free/commission,
cash, promo, credit debt and incident reversal behavior under mocked infrastructure. The
extra native boundary test intentionally feeds a synthetic net-priced job through ordinary
accept in a rollback scope and checks the second 15% reservation, then verifies the existing
finish/incident paths reject unknown company_net_paid. This demonstrates the blocker directly;
not a recommendation to run it in production. The current Confort wrappers and hosted schema
are not reproduced. Existing cancellation fixture applies the proposal that is exactly the
same Git blob as the main cancellation migration and verifies legacy recovery/no-show. Neither
fixture constitutes parity for future B2B operations. All tests local socket-only PostgreSQL
16.16, no hosted Supabase, no provider, no actual payment or actual careers.

## Asymmetric activation checklist: forward stages require all passes, rollback disables new work

- [x] Review-only tenant, orders, exact quote/route proof, private evidence and synthetic native
  dispatch/due candidates under #546; no public dispatch RPC, no production migration.
- [ ] Read-only current native schema/function fingerprint and current deployment review. Match
  constraints, permissions, function wrappers, triggers, all edge/push clients and current
  RLS to inventory. No production DDL even for this step. If any source drift, re-review.
- [ ] Confirm **already available**, isolated staging with no additional expense, no production
  data, no provider spend, no live users/push/payment and PostgreSQL 17 parity. Current CI
  disposable socket is available and sufficient for synthetic tests, not hosted parity.
  No isolated hosted staging with necessary parity has been confirmed. Do not create a paid
  instance or use production as staging. If none exists, stop at code/CI and report blocker.
- [ ] Build additive migration/guard patches against exact native current sources using the
  existing main-first PR process; never apply from this review-only PR. Separate disabled
  feature gates and no default enabled row or grants. Make existing interfaces reject B2B
  before offering, sending notifications, accepting or charging. Exercise ordinary modes
  integration and rollback behavior in staging before opening any company mode.
- [ ] Wire and test dedicated company publish/accept/finish/cancel/incident path in existing
  staging only. Prove transactionality with two drivers contending, retry and loss of response,
  expired proof, changed tariff, simultaneous balance use, revoked identity, capacity/overlap,
  legacy clients attempting accept/finish/republish recovery, evidence missing/forged or
  cross-tenant, no second fee, no duplicate payable, no outbox leakage. Recheck port license
  and existing global quotas/cost gates, permanent location data storage, real Havana map
  result shapes within explicitly authorized existing entitlement. No external call if cost
  uncertainty. Require PG17, actual current wrappers and canonical native state/commission
  logic, not just old fixture. No new service subscription or resource.
- [ ] Resolve operations policy for cancellations/partial custody/retry, exact B2B due vs paid
  reporting/collection and authorized actual payout process; retain user rules: Print Market
  2.50 USD per delivery × existing elTOQUE rate, gross helper support 3,000 CUP per driver
  included, 15% withheld on total, all 85% net to driver; only net CUP and support-included
  shown to driver, no second wallet debit or assistant-specific payment. Do not trigger a
  payment as a test.
- [ ] Integrate WebApps with role and permissions, account invitation and assigned-only view
  only after staging validation. Production remains disabled until authorized gate and
  independent verification; no APK until WebApp pilot validated. Config flag rollback
  **stops new company publishing/acceptance** first, must preserve existing custody/receipts/
  due records and allow reviewed in-flight incident handling; never undo historical accepted
  quotes, delete records, or bypass ordinary mode safety. Do not auto-enable after a test.
- [ ] A bounded real-data pilot, actual company access and real operations/payment only with
  explicit authorized activation scope, verified no extra cost and current preconditions.

No credible calendar date until native staged parity, cost constraints, cancellation and
payment policy are resolved. The visual WebApp prototype is independent of these gates.
