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

describe("universal direct supplier grouping",()=>{
 it("groups exact supplier and external reference, never mixes different providers or unknown supplier",()=>{
  const r=review([header+";Proveedor",a+"X;2;Producto A;1;kg;Proveedor A",a+"X;2;Producto B;1;kg;Proveedor A","B;50000001;Esquina B;Referencia B;X;3;Producto C;1;kg;Proveedor B",a+"X;;Producto D;1;kg;",a+"x;;Producto E;1;kg;Proveedor A"].join("\n"),[],true);
  expect(r.issues).toEqual([]);expect(r.ignoredHeaders).toEqual([]);
  expect(r.orders.map(x=>[x.contents.supplier,x.contents.orderRef,x.contents.products.length])).toEqual([["Proveedor A","X",2],["Proveedor B","X",1],[null,"X",1],["Proveedor A","x",1]]);
  expect(new Set(r.orders.map(x=>x.rowKey)).size).toBe(4);expect(r.orders.slice(0,2).map(x=>x.delivery.address)).toEqual(["Esquina A","Esquina B"]);
 });
 it("rejects formula-like supplier; preserves other provider with same ref",()=>{
  const r=review([header+";Proveedor",a+"X;;A;1;kg;=FÓRMULA",a+"X;;B;1;kg;Proveedor B"].join("\n"),[],true);
  expect(r.orders.map(x=>x.contents.supplier)).toEqual(["Proveedor B"]);expect(r.issues.length).toBe(1);
 });
 it("own fleet stays unchanged and warns supplier column is not imported",()=>{
  const r=review([header+";Proveedor",a+"X;;A;1;kg;Proveedor A"].join("\n"));
  expect(r.ignoredHeaders).toEqual(["Proveedor"]);expect(r.orders[0].contents.supplier).toBeUndefined();
 });
});
