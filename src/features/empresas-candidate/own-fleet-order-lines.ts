// Candidate contract for the newer delivery model. Product lines, physical
// packages and delivery orders are three different things. No pricing or I/O.
export type ProductLine={name:string;quantity:string|null;unit:string|null};
export type OrderInput={sourceRow:number;orderRef:string|null;recipient:string;phone:string;address:string;reference:string;packageCount:number|null;product:ProductLine|null};
export type DeliveryOrder={key:string;orderRef:string|null;recipient:string;phone:string;address:string;reference:string;packageCount:number|null;products:ProductLine[];sourceRows:number[]};
const validText=(s:string,n:number)=>typeof s==="string"&&s.trim().length>0&&s.length<=n&&!/[\u0000-\u001f\u007f]/.test(s)&&!/^\s*[=@]/.test(s);
const validQty=(s:string|null)=>s===null||/^\d{1,7}(?:\.\d{1,3})?$/.test(s)&&Number(s)>0;
export function groupDeliveryOrders(input:OrderInput[]):DeliveryOrder[]{
 if(!Array.isArray(input)||input.length<1||input.length>500)throw Error("ORDER_LIMIT");
 const byKey=new Map<string,DeliveryOrder>(),sourceRows=new Set<number>();
 for(const x of input){
  if(!Number.isSafeInteger(x.sourceRow)||x.sourceRow<1||sourceRows.has(x.sourceRow)||!validText(x.recipient,120)||!validText(x.phone,24)||!validText(x.address,300)||!validText(x.reference,300))throw Error("ORDER_FIELDS");
  sourceRows.add(x.sourceRow);
  if(x.orderRef!==null&&!validText(x.orderRef,100)||x.packageCount!==null&&(!Number.isSafeInteger(x.packageCount)||x.packageCount<1||x.packageCount>500))throw Error("ORDER_FIELDS");
  const product=x.product;
  if(product&&(!validText(product.name,240)||!validQty(product.quantity)||(product.unit!==null&&!validText(product.unit,40))))throw Error("ORDER_PRODUCT");
  // Without an explicit order reference, even identical recipients or addresses
  // cannot establish the rows are parts of the same order.
  const key=x.orderRef===null?"row:"+x.sourceRow:"order:"+x.orderRef.trim();
  let order=byKey.get(key);
  if(!order){order={key,orderRef:x.orderRef?.trim()??null,recipient:x.recipient,phone:x.phone,address:x.address,reference:x.reference,packageCount:x.packageCount,products:[],sourceRows:[]};byKey.set(key,order)}
  else {
   if(order.recipient!==x.recipient||order.phone!==x.phone||order.address!==x.address||order.reference!==x.reference||order.packageCount!==null&&x.packageCount!==null&&order.packageCount!==x.packageCount)throw Error("ORDER_REVIEW_CONFLICT");
   if(order.packageCount===null&&x.packageCount!==null)order.packageCount=x.packageCount;
  }
  order.sourceRows.push(x.sourceRow);
  if(product)order.products.push({...product});
 }
 return [...byKey.values()];
}
