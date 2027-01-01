# Dormant direct company v4 contents installation checklist

**This is a plan, not a migration or authorization.** No runtime grants, company membership, intake policy, execution policy, feature flags, offers, currency conversion, financial posting, data import, GPS, or native marketplace mutation form part of the installation. Existing access-only familiarization remains unchanged.

## Exact approved-scope candidates, in this order

| Order | Source under docs/security | Git blob | SHA-256 | Bytes |
|---|---|---|---|---:|
| 1 | tuktuk-company-direct-intake-contents-v4-candidate.sql | 71b5b8d2504477380e3afde8d0e8acdb796d06f3 | 80b38b5fa0f66d588f7197a4cf5d5b2a318c940da1347070392f79a4abf48374 | 12553 |
| 2 | tuktuk-company-direct-itinerary-contents-v4-candidate.sql | 68a95a668dba4af56c9fe1529bc2655f052392a6 | ee2a1987b61e4b30b3a15f3e0422c752262b9bee9be62fb7bb0109e39262f83c | 5000 |

Do not install old candidate revisions. Do not apply these until the actual project owner authorization is confirmed and an appropriate installation window has been chosen. Verify exact bytes before invocation. Each candidate is independently transactional (BEGIN/COMMIT); stop on any error. The second depends on the first. If the first commits and the second fails, the first remains dormant; recheck before retrying only the missing exact candidate. Never reapply a committed candidate. After successful readback, archive the byte-identical applied migration under the actual Supabase migration version and verify the archive. Do not add release grants to these migration bytes.

## Object and behavior inventory

Candidate 1 adds exactly two private tables (RLS enabled, zero rows, no grants):
- app_private.tuktuk_company_intake_content_batches_v4: intake reference, exact tenant/project, preference, payload digest.
- app_private.tuktuk_company_intake_contents_v4: exact intake parcel, optional supplier/external reference, physical package count, product lines and observations.

Both use existing private intake keys/FKs; PostgreSQL creates internal referential integrity triggers for those FKs on referenced intake tables. No native marketplace, wallet, commission, payment, shipment, GPS, or reservation triggers are changed. Each new table has one explicit immutable trigger, and the contents table adds partial unique index `company_intake_supplier_ref_v4` on exact (intake_id, supplier, order_ref), NULLS NOT DISTINCT, where order_ref is not null. Supplier is metadata, not route partition or tenant identity.

Candidate 1 functions (all newly created, no replacement of existing functions):
- app_private.tuktuk_company_portal_intake_submit_v4(uuid,uuid,jsonb,jsonb,integer) — atomic canonical v3 intake + immutable contents, exact company/policy/member, stable replay. Dormant.
- app_private.tuktuk_company_intake_contents_projection_v4(uuid,uuid,uuid) — internal exact project/company/intake read; never grant directly.
- app_private.tuktuk_company_admin_intake_contents_v4(uuid,uuid) — authenticated actor and intake operator, exact project/intake.
- app_private.tuktuk_company_portal_intake_contents_v4(uuid,uuid) — exact active company pilot/member/policy and intake.
- public.tuktuk_company_portal_intake_submit_v4(uuid,uuid,jsonb,jsonb,integer) — invoker wrapper.
- public.admin_tuktuk_company_intake_contents_v4(uuid,uuid) — invoker wrapper.
- public.tuktuk_company_portal_intake_contents_v4(uuid,uuid) — invoker wrapper.

Candidate 2:
- app_private.tuktuk_company_direct_itinerary_with_contents_v4(uuid) — existing canonical driver verifier, exact accepted offer, valid pre-start or active custody, exact order/route/proof/parcel, rejects cancelled/completed/revoked; never queries unrelated manifests.
- public.driver_get_tuktuk_company_itinerary_v4(uuid) — invoker wrapper.

All nine explicitly revoke PUBLIC, anon, authenticated, service_role EXECUTE before commit. The two new tables explicitly revoke all those roles. No existing ACL/policy is changed, no GRANT occurs. Existing internal dependencies remain private. Neither candidate adds live records. No functions are exposed simply because wrappers exist in public schema. No pilot is enabled or converted to operational.

## Preflight (read only)

Check exact candidate object signatures absent (0 tables, 0 functions, 0 explicit triggers); verify required dependency tables/FKs and functions already exist on the authorized project. Relevant function signatures:
`app_private.tuktuk_company_intake_immutable_v3()`,
`app_private.tuktuk_company_actor()`,
`app_private.tuktuk_company_intake_member_v3(uuid,uuid)`,
`app_private.tuktuk_company_portal_intake_submit_v3(uuid,uuid,jsonb)`,
`app_private.tuktuk_company_intake_operator_v3(uuid)`,
`app_private.tuktuk_company_access_pilot_context(uuid)`,
`app_private.tuktuk_company_require_execution(uuid,uuid,boolean)`,
`app_private.tuktuk_company_order_cancelled_v7(uuid)`,
`app_private.tuktuk_company_direct_itinerary_with_status_v3(uuid)`.

Record aggregate counts (not personal data): intake policy rows/enabled, execution policy rows/enabled, intake requests, route drafts, materializations, direct execution links, manual journals/revisions/tracking and pilot enabled count. Confirm operational flags disabled and no live deployment of the new RPCs. Confirm relevant private dependency tables RLS/ACL unchanged; no policy setter exists in current baseline. Do not impersonate an actor to test on production. The installation of new FKs obtains table locks on referenced private intake tables; choose a low-traffic window, monitor locks and stop on failure. No transactions for live operations are required.

## Post-install (read only)

Run after each committed candidate. Expected final: 2 tables with RLS, 2 non-internal immutable triggers, 1 explicit unique partial supplier/ref index, 9 new functions and no execute for public/anon/authenticated/service_role. Both new tables have zero rows. Validate table privileges per role across SELECT/INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER; PUBLIC ACL grantee 0 absent. All old policies and ACL unchanged, and company aggregates match the immediately-before baseline (unless separately authorized real activity occurred; investigate rather than altering data). No new intake or execution may be created by installing this plan.

Example postcheck catalog queries (read-only; use only after objects have been installed):
```sql
select c.relname,c.relrowsecurity,
  has_table_privilege('anon',c.oid,'SELECT') anon_read,
  has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') auth_any,
  has_table_privilege('service_role',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') service_any
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='app_private' and c.relname in ('tuktuk_company_intake_content_batches_v4','tuktuk_company_intake_contents_v4');
select count(*) as explicit_immutable_triggers
from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
where n.nspname='app_private' and c.relname in ('tuktuk_company_intake_content_batches_v4','tuktuk_company_intake_contents_v4') and not t.tgisinternal;
select c.relname,i.indisunique,i.indnullsnotdistinct,pg_get_expr(i.indpred,i.indrelid) as predicate
from pg_index i join pg_class c on c.oid=i.indexrelid where c.relname='company_intake_supplier_ref_v4';
select count(*) from app_private.tuktuk_company_intake_content_batches_v4;
select count(*) from app_private.tuktuk_company_intake_contents_v4;
```

For the nine exact function signatures above, query `pg_proc` and `has_function_privilege` per anon/authenticated/service_role; inspect `aclexplode(coalesce(proacl,acldefault('f',proowner)))` and confirm no grantee=0 EXECUTE. Use exact regprocedure signatures to avoid counting overloads. Confirm new public wrappers cannot be called by client roles. Do not call submission/itinerary RPCs in live production to verify business behavior.

## Verification and rollback

Disposable PostgreSQL17 exact chains already exercised concurrent idempotency, wrong actor/tenant, policy revocation, old v3 replay, optional supplier+external reference and two distinct mapped stops sharing one actual route fixture, legacy nulls, unchanged old itinerary, expired/cancelled/completed denial and active custody without native job/wallet mutation. Browser fixture uses synthetic packets and the default-off portal flags. Verify live catalog only, not fake jobs or customer data.

A failed transaction rolls back itself. If an already committed candidate must be removed, obtain separate authorization and first verify no rows, grants, activation, or new dependents. Use a single transaction and DROP ... RESTRICT (never CASCADE): public itinerary wrapper then private itinerary function; public intake wrappers, private callers, private projection last; contents table then batches table. Only remove objects positively identified as these exact candidates. No existing tables/functions or historical records may be removed. If any rows, grants, or dependent features now exist, stop and plan a non-destructive rollback/forward fix rather than deleting them.

## Explicitly excluded future phases

The separately reviewed runtime-grant, full history detail and server-side private-draft candidates are **not part of this installation**. They require independent review, exact installation and release approval. Operational intake also requires an audited owner decision for exact company/actor and intake policy; familiarization stays read-only, no project-wide automatic activation. Assignment/quote, route proof, execution, private GPS/receipts and own fleet require their separate verified policy/permissions and commercial rules. Never deduct direct contractor commission from driver wallets or reduce the fixed helper amount.
