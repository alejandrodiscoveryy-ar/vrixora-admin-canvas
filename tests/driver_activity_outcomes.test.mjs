import { test } from "node:test";
import assert from "node:assert/strict";
import { parseDriverActivitySummary, driverFulfillment } from "../src/lib/driver-activity.mjs";
import { readFileSync } from "node:fs";

const base = { services: 4, completed: 2, active: 2, incidents: 0, cancelled: 0,
  cancelled_by_driver: 0, cancelled_by_customer: 0, cancelled_other: 0,
  test_services: 3, rating_count: 2, rating_average: 4.5 };
test("real completion excludes active and test services from the denominator", () => {
  assert.deepEqual(driverFulfillment(parseDriverActivitySummary(base)), {completed:2,resolved:2,percent:100});
});
test("customer and unattributed cancellations are not driver failures", () => {
  const summary = parseDriverActivitySummary({...base, services:7, cancelled:3, cancelled_by_driver:1,cancelled_by_customer:1,cancelled_other:1});
  assert.deepEqual(driverFulfillment(summary), {completed:2,resolved:3,percent:67});
});
test("zero resolved is no rate, not 0% or 100%; missing metric never becomes zero", () => {
  assert.equal(driverFulfillment(parseDriverActivitySummary({...base,services:0,completed:0,active:0,rating_count:0,rating_average:null})).percent,null);
  assert.equal(driverFulfillment(parseDriverActivitySummary({...base,cancelled_by_driver:undefined})),null);
  assert.throws(() => parseDriverActivitySummary({...base,completed:undefined}), /Invalid driver activity metric/);
});
test("a closed driver cancellation alone correctly produces zero percent",()=>{
  assert.equal(driverFulfillment(parseDriverActivitySummary({...base,services:1,completed:0,active:0,cancelled:1,cancelled_by_driver:1})).percent,0);
});
test("activity displays the single fulfillment and separate counts; wallet calculation stays unchanged",()=>{
  const source=readFileSync(new URL("../src/features/admin/MarketplaceDriver360Record.tsx",import.meta.url),"utf8");
  assert.equal((source.match(/label="Cumplimiento"/g)||[]).length,1);
  assert.match(source,/label="Activos"/);
  assert.match(source,/summary\?\.cancelledByDriver \?\? "—"/);
  assert.match(source,/summary\?\.cancelledByCustomer \?\? "—"/);
  assert.match(source,/realAvailableBalance \+ financial\.wallet\.promotionalAvailableBalance/);
  assert.match(source,/servicios resueltos atribuibles/);
});
