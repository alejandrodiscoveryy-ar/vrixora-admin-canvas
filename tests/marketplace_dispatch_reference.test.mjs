import {test} from "node:test";
import assert from "node:assert/strict";
import {buildServiceShareMessage, normalizeDispatchReference, isDispatchReference} from "../src/lib/marketplace-service-share.ts";
const base={serviceCode:"passenger",origin:"Centro Habana",destination:"Playa",vehicleCategory:"tricycle",price:2500,currency:"CUP",passengers:3};
test("reference exact, no ambiguous characters or partial matching",()=>{
 assert.equal(normalizeDispatchReference("yo tuk-abcd2"),"TUK-ABCD2");
 assert.equal(normalizeDispatchReference("ABCD2"),"TUK-ABCD2");
 for(const invalid of ["TUK-ABC","TUK-ABC01","TUK-ABCIO","YO TUK-ABCD2 más","TUK-ABCD22","TUK-ABCD2 TUK-ABCD3"])assert.equal(normalizeDispatchReference(invalid),null);
 assert.equal(isDispatchReference("TUK-ABCD2"),true);
});
test("driver CTA contains only server reference and no private acceptance token",()=>{
 const message=buildServiceShareMessage({...base,reference:"TUK-ABCD2",acceptanceToken:"SECRET",customerId:"private"});
 assert.match(message,/Referencia: \*TUK-ABCD2\*/);assert.match(message,/YO TUK-ABCD2/);assert.match(message,/Pasajeros: 3/);
 assert.doesNotMatch(message,/SECRET|private|ACEPTO|radar/i);
 assert.doesNotMatch(buildServiceShareMessage({...base,reference:"bad\nprivate"}),/YO |bad|private/);
 assert.doesNotMatch(buildServiceShareMessage(base),/YO |Referencia:/);
});
