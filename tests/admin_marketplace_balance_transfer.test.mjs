import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
const panel = readFileSync(new URL("../src/features/admin/MarketplaceBalanceTransferPanel.tsx", import.meta.url),"utf8");
const entry = readFileSync(new URL("../src/features/admin/MarketplaceSection.tsx", import.meta.url),"utf8");

test("Billeteras mounts an admin-only transfer and requires explicit server readiness", () => {
 assert.match(entry, /tab === "billeteras" && <MarketplaceBalanceTransferPanel[^\n]+canManage=\{canManagePayments && canManageMarketplace\}/);
 assert.match(panel,/readiness\.data===true/);
 assert.match(panel,/if\(!active\) return null/);
});
test("wallets cannot be the same and available paid balance limits the reviewed amount", () => {
 assert.match(panel,/form\.source!==form\.destination/);
 assert.match(panel,/amount<=preview\.transferable_paid_cup/);
 assert.match(panel,/p\?\.source_driver_id!==form\.source \|\| p\?\.destination_driver_id!==form\.destination/);
 assert.match(panel,/preview\?\.destination_active && validAmount && proofValid/);
});
test("verification and transfer are separate, no transfer occurs without reviewed inputs", () => {
 assert.match(panel,/admin_record_marketplace_wallet_identity_verification/);
 assert.match(panel,/admin_transfer_marketplace_real_balance/);
 assert.match(panel,/action==="transfer"&&\(!validTransfer\|\|!review\)/);
 assert.match(panel,/Otro administrador autorizado/);
});
test("an ambiguous response locks inputs, retry reuses reference key and only a matching receipt ends the workflow", () => {
 assert.match(panel,/disabled=\{\!\!stage \|\| uncertain \|\| review\}/);
 assert.match(panel,/localStorage\.getItem\(storageKey\)/);
 assert.match(panel,/p_idempotency_key:key/);
 assert.match(panel,/result\?\.status!=="completed"/);
 assert.match(panel,/result\.source_driver_id!==form\.source\|\|result\.destination_driver_id!==form\.destination/);
});
