import {describe,expect,it} from "bun:test";
import {groupDeliveryOrders,type OrderInput} from "../src/features/empresas-candidate/own-fleet-order-lines";
const line=(sourceRow:number,orderRef:string|null,product:string):OrderInput=>({sourceRow,orderRef,recipient:"Persona ficticia",phone:"50000000",address:"Esquina pública",reference:"Lugar de prueba",packageCount:null,product:{name:product,quantity:null,unit:null}});
describe("delivery order lines",()=>{
 it("three product lines with same explicit order are one delivery, unknown bultos",()=>{
  const result=groupDeliveryOrders([line(1,"F1","Producto A"),line(2,"F1","Producto B"),line(3,"F1","Producto C")]);
  expect(result.length).toBe(1);expect(result[0].products.length).toBe(3);expect(result[0].sourceRows).toEqual([1,2,3]);expect(result[0].packageCount).toBeNull();
 });
 it("same address, distinct order or no reference, never merged blindly",()=>{
  expect(groupDeliveryOrders([line(1,"F1","A"),line(2,"F2","B"),line(3,null,"A"),line(4,null,"B")]).length).toBe(4);
 });
 it("package count declared once, quantities preserved, never summed from product lines",()=>{
  const a={...line(1,"F1","A"),packageCount:2,product:{name:"A",quantity:"2.5",unit:"kg"}};
  const b={...line(2,"F1","B"),packageCount:2};const r=groupDeliveryOrders([a,b])[0];
  expect(r.packageCount).toBe(2);expect(r.products[0].quantity).toBe("2.5");expect(r.products[1].quantity).toBeNull();
 });
 it("inconsistent same-order fields, invalid source row and product quantity require review",()=>{
  const a=line(1,"F1","A");
  expect(()=>groupDeliveryOrders([a,{...line(2,"F1","B"),address:"Otra esquina"}])).toThrow("ORDER_REVIEW_CONFLICT");
  expect(()=>groupDeliveryOrders([a,{...line(2,"F1","B"),sourceRow:1}])).toThrow("ORDER_FIELDS");
  expect(()=>groupDeliveryOrders([{...a,product:{name:"A",quantity:"0",unit:null}}])).toThrow("ORDER_PRODUCT");
 });
});
