# Own fleet: orders, product lines and physical packages

Source-only candidate, after own-fleet intake draft. No application of SQL, grants, tenant or driver access, production records, charge, pricing, dispatch or location tracking. The existing deployment gates stay closed.

## Contract

An order is one delivery/stop. It can contain multiple product lines and a separately declared number of physical packages. A product quantity (including kg named by a merchant) is NOT a measured delivery weight or a physical package count. Weight and dimensions retain their own optional reviewed fields.

Own-fleet-only CSV/TSV and XLSX importer uses the existing bounded local parser and file validation; group a repeated explicit order reference only if recipient/contact/address/reference and order-level load/time fields agree. All rows of an inconsistent or malformed group are excluded until corrected. Entire orders are selected together; same address or recipient without a shared explicit order reference never silently merges. Duplicate address is a warning. Product text and optional exact decimal quantity/unit are preserved; no inferred data. Individual manual orders accept several product lines. Unknown package count is null. Old transport spreadsheet parsing remains unchanged and explicitly reports ignored columns.

The v2 API submits delivery + product contents in one transaction using v1 batch lock and idempotency; readback is exact. Historical v1 batches remain unchanged, without contents. An old request key cannot add contents after the fact. SQL requires exact one metadata row per parcel key, unique explicit order reference within batch, validates bounded products separately, rejects foreign/duplicate keys and conflicts atomically, scopes planner read to tenant and no unassigned driver access. RLS and default no grants. Schema and UI are candidate-only.

## Validation

Synthetic disposable PG17 fixture tests exact one order per stop, product details, unknown packages, retry, invalid contents rollback, foreign/duplicate stops and order refs, tenant isolation, immutable rows and no legacy mutation. Browser at 390/1280 tests CSV and native XLSX product grouping, malformed order exclusion, a manual product, exact scoped readback, no outbound network. Existing v1 transport CSV and own-fleet adapters/load/evidence tests remain regressions. No real customer documents used.
