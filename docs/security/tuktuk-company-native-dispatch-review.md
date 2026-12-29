# Empresas native job and company_net_paid contract — source candidate

**Not a migration, no activation or native writes.** It only introduces private review-only
guards and immutable candidates under docs/security. Its fixture extends synthetic native
DDL shapes (including zero commission and new billing mode). It is impossible to infer
production compatibility from these tests. No interface is granted to anon/authenticated/
service_role; no creation of jobs, service requests, assignments, payments or notifications.

## Commercial and privacy contract

1. Enterprise member accepts exact proof-bound quote. Native dispatch approval is performed
   separately by existing company-manager permission, original tenant actor and exact
   company/order/plan/proof/quote/route combination, with one immutable approval per route.
   Company actor cannot approve. The same key returns the same approval; different keys
   cannot create a second approval. No new proof or quoted price supplied by native caller.
2. Native `jobs.final_price` and `recommended_price` should both equal driver's accepted
   exact net CUP cents divided by 100; currency CUP, `company_net_paid`, native commission
   snapshot zero, no commission reservation, no commission debit/reversal, no promotional
   reward derived from fictitious collected commission. Internal quote preserves gross
   delivery, helper gross, company fee and FX/version. Driver offer only net CUP, support
   CUP **included in calculation**, vehicle category and stop count. For Print Market,
   support 3,000 CUP per driver and company commission 15% on entire gross, including support;
   the entire 85% is payable once to conductor. No independent helper payout and no second
   deduction from wallet. Fixture checks accepted historical snapshot after contract edit,
   not the currently edited terms. No real money is credited anywhere by this candidate.
3. Before broadcasting or polling, require authenticated active verified Impulsa (identity
   review not revoked, approved application, onboarding), active compatible vehicle with
   actual cargo service and physical capacity (weight, volume, parcel dimensions), positive
   *available* wallet balance and no wallet debt. This is eligibility, never collateral or
   commission. Recheck in same atomic native accept transaction under canonical job, profile,
   vehicle and wallet locks, no broad radar publication. Driver eligibility must not be
   relaxed by trial/credit/free-commission modes; accepting driver wins exactly once.
4. Native publisher must establish company link before any generic publication trigger sees
   a job, and write the native job + immutable link + native state event atomically. The
   candidate bind function validates an already-created native-shaped job and exact net,
   not a creation method. Native acceptance must write assignment with billing mode, zero
   reserve/fee snapshot and exact idempotency key; same transaction binds the unique
   existing evidence execution link. It validates already-created assigned rows, not a
   substitute for native acceptance or actual concurrency tests. Driver is not a company
   member. Contact, pickup warehouse and ordered stop address/phone/reference/geometry are
   only in assigned-only itinerary, no pre-accept notification/contact exposure. Existing
   evidence link table is immutable; every route/job/assignment unique.
5. Completion: candidate assert all expected proof stops have immutable exact receipt with
   recipient name, signature AND photo metadata, correct actor and scope. Real native
   finish must run this guard **before** any state transition or financial event; native
   settlement and due record must be atomic. The isolated payable row is a specification
   of net due, not a payment, ledger event or claim of funds transferred. No duplicates by
   execution, job, assignment, idempotency. Reject any commission reservation, debit or
   reversal. No automation for incidents, partial or canceled routes until commercial
   cancellation/refund semantics are agreed; no self-service bypass.

## Real main audit and gates in order

Reference main inspected via GitHub, not production SQL. Native DDL and incompatible paths:

- `20260914150000_tuktuk_marketplace_jobs_state_machine.sql`: jobs require service request
  unique, recommended/final price positive, CUP, commission snapshot originally positive;
  assignments constrained to actual driver/vehicle composite. Native state transitions and
  job events use idempotency keys. Verify current zero rate CHECK and provenance triggers
  before any additive mode migration. A dedicated immutable discriminator must exist before
  job publication (do not encode as `platform_free` or hidden flags).
- `20260914160000_tuktuk_marketplace_atomic_acceptance.sql`, work_trial,
  `20261012235500_marketplace_commission_global_switch.sql`, `20261114215438_marketplace_wallet_credit_engine_staged.sql`:
  actual native accept, mode constraints and finance branches allow only trial_free,
  platform_free, wallet_commission; the latter creates reservations and debits. Current
  wallet engine also locks wallets and applies credit/Impulsa rate logic. Native mode
  addition needs dedicated atomic branch, exact immutable company link/accepted route/net
  proof, zero commission rate/amount, no new reservation even if global collection enabled,
  and old modes remain byte-behavioral parity. Do not repurpose ordinary acceptance.
- `20261226233100_marketplace_comfort_runtime_dark.sql` pins current function definition
  hashes for available-list/details, accept_job, eligibility and dispatch candidate state,
  offer waves, reminders, pricing and customer publication. Company jobs must be excluded
  from generic list, direct job detail, generic accept, customer tracking and all customer
  price/offer endpoints before insertion. New company-only driver poll/notification eligibility
  under trusted session; no broad WhatsApp/push feed, no phone/address before assignment.
  Verify offer waves, dispatch candidate state, `marketplace_driver_can_receive_job`,
  `marketplace_driver_can_view_job`, `list_my_marketplace_available_jobs`,
  `list_my_marketplace_jobs_with_details`, reminders and `marketplace_reminder_recipient_eligible`,
  direct RLS views/realtime, admin offers/manual care, all deep links. Only assigned
  driver's existing service can expose exact itinerary; revoke/active identity checks enforced.
- Existing Impulsa verification source: identity function
  `app_private.marketplace_driver_identity_verified_v1`, approved
  `marketplace_impulsa_applications`, active driver, actual fleet/cargo services. See
  `20261114120851_marketplace_driver360_impulsa_verification.sql`,
  `20261117213643_impulsa_conductor_self_verification_approval_v1.sql`,
  `20261124194500_impulsa_suspension_revokes_identity_and_resets_application.sql` and
  `20261124195000_impulsa_require_fresh_application_before_reverification.sql`.
  Verify canonical helper signatures against main/staging. Positive available balance and
  zero debt are separate from withheld company commission; lock eligibility in native
  accept. Actual operational availability, overlap, capacity and cargo body type must be
  revalidated; exact dimensional fit alone does not prove packing.
- `20261008220000_marketplace_unified_finish.sql`: common
  `finish_marketplace_job_core`, `finish_my_marketplace_job`,
  `finish_marketplace_customer_job`, `admin_finish_marketplace_job`,
  `advance_my_marketplace_job`, rating-based finish and income projection. Staged wallet
  engine rejects unknown billing modes and resolves wallet charges in legacy branches.
  Company-specific finish branch must fail if any proof missing; customer/admin/driver
  direct finish, rating-trigger completion and mobile old-client recovery must not bypass
  it. Complete native state/event/availability locks and exact payable status in one
  transaction; no ordinary job settlement rewrite. No payment port: actual B2B settlement
  ledger/reconciliation and authorized company invoice collection are outstanding design gates.
- `20261226151200_marketplace_private_scheduled_manual_finish.sql` patches common
  finish and exposes `driver_marketplace_scheduled_manual_finish_policy` and
  `driver_finish_private_scheduled_job_with_rating`. Block company job use; it is never
  a private ordinary booking. `20261226150000_marketplace_open_scheduled_offers.sql`
  open reservation claim and announce/skip/availability transitions are different flow;
  cannot use them to accept company without the dedicated contract. Verify native
  departure stale-test recovery `20261226152200_marketplace_private_scheduled_departure_stale_tests.sql`.
- Cancel paths: `cancel_my_marketplace_job`, customer pretrip cancellation
  (`20261022175058_marketplace_customer_cancel_before_departure_20261022.sql`,
  `20261102113231_marketplace_customer_cancel_pretrip_reason_guard.sql`), admin cancel,
  native incident open/resolve (`admin_resolve_marketplace_incident` with billing
  whitelist and reservation release/reversal), customer/admin recovery
  (`20261115153944_marketplace_cancellation_policy_v1.sql`,
  `marketplace_recover_cancelled_job`, retry exclude driver, cancellation notices),
  background `expire_unassigned_marketplace_jobs_v1` (`20261204001000`),
  scheduled cancellation/relaunch and any fleet reassignment must exclude company
  until separately specified. Never mark partial route settled, never refund or debit
  nonexistent wallet reservation, no automatic replacement job/recovery (would violate
  unique provenance). Preserve custody proof and explicit admin incident handling.
  Candidate blocks automatic due for canceled/incident status. A new commercial decision
  is needed for partial payment, retry, cancellations and evidence remediation.
- Finance and reporting: `20261114195607_marketplace_impulsa_commercial_commissions.sql`
  reward logic expects consumed wallet reservation and actual debit; company net already
  withheld fee must be classified only once in dedicated commercial collection, never
  as ordinary commission collected or wallet credit. Driver income/history/notification
  should show only net and included support, not internal company price. Pulso collection
  must distinguish company accounts receivable vs collected; no phantom payment. Review
  `20260919110000_tuktuk_marketplace_wallet_sources_v8.sql`, income/history,
  `20261227124520_admin_operational_pulse_v1.sql` and wallet debit/refund paths.
  New payout ledger must have immutable trusted settlement and explicit payment status.
- Proof freshness: initial approval and acceptance require unexpired proof (<=15m);
  no actual dispatch after expiry. Scheduled tomorrow needs audited re-verification
  preserving accepted quote/route/price, not reprice or use stale proof. Once native assigned,
  evidence checks immutable accepted proof and assignment even if planning expiry elapsed.
- No production apply. Need read-only exact current native DDL/function fingerprint review,
  staged PostgreSQL 17 parity, actual native atomic accept/finish/incident/recovery/cancel
  and ordinary mode regression, two-conductor race, concurrent wallet operations, real
  restricted notification/RLS/realtime isolation and actual evidence storage tests. Nothing
  in this candidate is exposed or makes actual native actions possible. Native billing
  contracts and payout are deliberately unresolved, not approximated by legacy trial/free.
