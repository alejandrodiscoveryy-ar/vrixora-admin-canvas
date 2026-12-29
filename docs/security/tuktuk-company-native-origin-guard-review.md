# Native P0 origin interlock: current production metadata, review-only

Read-only inspection 2026-12-29: only one hosted TukTuk PostgreSQL 17.6.1 project exists;
development branches: none. No new branch or expense authorized. Disposable CI is available,
not equivalent to hosted Supabase parity.

Current live CHECKs:
- jobs_commission_rate_snapshot_check: rate >0 and <=1 (zero native rate impossible for company).
- job_assignments_billing_mode_check: wallet_commission with positive snapshot, trial_free
  with legitimate trial timestamps and zero, platform_free with zero/no trial timestamps.
- marketplace_incident_resolutions_billing_mode_check: same three modes only.

Two live function hashes match the exact preimages in main migration
20261226233100_marketplace_comfort_runtime_dark.sql: marketplace_driver_can_receive_job
4b74a397cc8ba620692326b9001fe414, marketplace_driver_can_view_job
c37ca701d18895b8b2494101b23500e1. Current accept_job, list and offer-wave definitions
are wrapper/patched fingerprints, not these historical preimages. The other 17 live
fingerprints below are metadata, not proof of complete source equivalence. No function
bodies or user records exported.

- `accept_job(uuid,text,uuid)`: `0852dadd41f7c36f6e924a0e6282d8dc`
- `app_private.accept_job_comfort_core(uuid,text,uuid,boolean)`: `eb705ab600eb51d822a89361cad23037`
- `accept_job_v2(uuid,text,uuid)`: `1b08eaed1e830cc3380c0b41cc5d82be`
- `admin_resolve_marketplace_incident(uuid,uuid,text,text,uuid)`: `c7f344ea6bfa63726704e92c71e5a663`
- `cancel_marketplace_customer_job(uuid,text,uuid,text,uuid)`: `5a3a1c6b16fb415fc3c219a76a2f07fe`
- `cancel_my_marketplace_job(uuid,text,uuid)`: `a8bd6781c441ee78b12980872ece91ba`
- `app_private.enqueue_marketplace_job_offer_wave(uuid)`: `09e33e190aad1ecd63ccf931fc9925f9`
- `app_private.expire_unassigned_marketplace_jobs_v1()`: `58b67f80c0e2bb945abb4b02aaae7aac`
- `app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid)`: `5b676a30aab8f5d51dd7d63f87889018`
- `list_my_marketplace_available_jobs(text,integer,timestamp with time zone,uuid)`: `b110ef2b4e1ea7a7e4c2316b22615e50`
- `list_my_marketplace_jobs_with_details(text,integer,timestamp with time zone,uuid)`: `0b92638ab975f9d8fa7ef0db2e756226`
- `app_private.marketplace_classify_wallet_transaction()`: `7ee3fc9d856a913a3cf93f308dbe55eb`
- `app_private.marketplace_driver_can_receive_job(uuid,uuid,text,uuid)`: `4b74a397cc8ba620692326b9001fe414`
- `app_private.marketplace_driver_can_view_job(uuid,uuid,text,uuid)`: `c37ca701d18895b8b2494101b23500e1`
- `app_private.marketplace_driver_identity_verified_v1(uuid,uuid)`: `52dc19c2c0bc3e3a1bad6f9098329d12`
- `app_private.marketplace_recover_cancelled_job(uuid,uuid,uuid,text,uuid)`: `21814f6d39c988c2d0bda646cffe8f20`
- `app_private.protect_job_assignment_provenance()`: `336ba89feba9451309269faa58728e6a`
- `app_private.protect_job_pricing_snapshot()`: `9814c5837a492eae6cd1a0279d93183e`
- `app_private.wallet_job_charge_enabled(uuid,uuid,boolean)`: `d183d574daeb4dc12c08ad57c86dec52`

The candidate SQL interlock lives under docs/security. It adds a unique private approval
origin marker to a native job, binds exact accepted route/proof/quote/net and requires zero
driver commission rate, while retaining the actual ordinary positive-rate CHECK and all
three old billing-mode rules. The default policy has no enabled row. Even if an owner
enables the synthetic fixture policy, publication and acceptance remain blocked until
dedicated native wrappers and notification/privacy/financial/finish transaction are ready.
This is intentional: prevents premature cross-feed leak or second wallet charge. Existing
company draft candidate approves routes separately and this source layer is not yet
applied there, nor to native production. An ordinary job cannot be converted later.
No commission reservation, job debit or reversal can be created for a marked job. No
incident mode extension or payment workflow. No live actions.

Next release gate: reproduce exact PG17 native schema/runtime wrappers in isolated existing
environment without fee, then write dedicated publication/eligibility/acceptance and
finish/cancellation branches behind feature gate and replace permanent interlock only
after all tests. A passed PG17 fixture proves these constraints and triggers on reduced
native shapes; no claim of full parity. Production remains unchanged.
