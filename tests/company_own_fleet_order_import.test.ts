import {describe,expect,it} from "bun:test";
import {reviewOwnFleetOrderSpreadsheet as review} from "../src/features/empresas-candidate/own-fleet-order-import";
const header="Nombre;Teléfono;Dirección;Referencia;Pedido;Bultos;Producto;Cantidad;Unidad";
const a="A;50000000;Esquina A;Referencia A;";
describe("order spreadsheet review",()=>{
 it("groups selected whole orders with repeated lines but not products or bultos as stops",()=>{
  const r=review([header,a+"X;2;Huevos;2;cartón",a+"X;2;Aceite;1;pomo",a+"Y;;Arroz;2,5;kg"].join("\n"));
  expect(r.orders.length).toBe(2);expect(r.orders[0].contents.products.length).toBe(2);expect(r.orders[0].contents.packageCount).toBe(2);expect(r.orders[1].contents.packageCount).toBeNull();expect(r.orders[1].contents.products[0].quantity).toBe("2.5");expect(r.orders[1].possibleDuplicate).toBe(true);expect(r.ignoredHeaders).toEqual([]);expect(r.issues).toEqual([]);
 });
 it("one invalid line blocks the entire explicit order, not just the product",()=>{
  const r=review([header,a+"X;;A;1;kg",a+"X;;B;=FÓRMULA NO IMPORTADA;kg",a+"Y;;C;1;kg"].join("\n"));
  expect(r.orders.map(x=>x.contents.orderRef)).toEqual(["Y"]);expect(r.issues.map(x=>x.line).sort()).toEqual([2,3]);
 });
 it("without order ID repeated address is warning and rows stay distinct",()=>{
  const r=review([header,a+";;A;1;kg",a+";;B;;"].join("\n"));
  expect(r.orders.length).toBe(2);expect(r.orders[1].possibleDuplicate).toBe(true);expect(r.orders[0].contents.packageCount).toBeNull();
 });
 it("rejects inconsistent contact or load across product rows, preserves unrelated orders",()=>{
  const r=review([header,a+"X;;A;1;kg","A;50000001;Esquina A;Referencia A;X;;B;1;kg",a+"Y;;C;1;kg"].join("\n"));
  expect(r.orders.map(x=>x.contents.orderRef)).toEqual(["Y"]);expect(r.issues.length).toBe(2);
 });
});
