import {useEffect,useRef,useState} from "react";
import {LocalXlsxWorkbook} from "./company-xlsx-intake";
import {MAX_IMPORT_BYTES,SPREADSHEET_HEADER} from "./company-delivery-import";
import {reviewOwnFleetOrderRows,reviewOwnFleetOrderSpreadsheet,type OrderImport,type OrderImportReview} from "./own-fleet-order-import";
import type {Delivery} from "./portal-model";
const header=SPREADSHEET_HEADER+";Pedido;Bultos;Producto;Cantidad;Unidad";
const button="rounded-lg border border-border px-3 py-2 text-sm font-semibold disabled:opacity-40";
const input="mt-1 block w-full rounded border bg-background p-2 text-sm";
export function OwnFleetOrderImport({existing,onAdd,disabled=false,direct=false}:{existing:readonly Delivery[];onAdd:(rows:OrderImport[])=>boolean|Promise<boolean>;disabled?:boolean;direct?:boolean}){
 const template=header+(direct?";Municipio;Reparto;Proveedor;Observaciones particulares":"");
 const [text,setText]=useState(""),[result,setResult]=useState<OrderImportReview|null>(null),[selected,setSelected]=useState<Set<string>>(new Set()),[ignored,setIgnored]=useState(false),[status,setStatus]=useState(""),[reading,setReading]=useState(false),[adding,setAdding]=useState(false),[book,setBook]=useState<LocalXlsxWorkbook|null>(null),[sheet,setSheet]=useState("");
 const addLock=useRef(false),readId=useRef(0),file=useRef<HTMLInputElement|null>(null), reviewedExisting=useRef("");
 useEffect(()=>()=>{readId.current++},[]);
 const blocked=disabled||reading||adding;
 const chosen=result?.orders.filter(o=>selected.has(o.rowKey))??[];
 function review(r:OrderImportReview){reviewedExisting.current=JSON.stringify(existing);setResult(r);setIgnored(false);setSelected(new Set(r.orders.filter(o=>!o.possibleDuplicate).map(o=>o.rowKey)));setStatus("Revisión local; selecciona pedidos completos. No se guardó nada.")}
 function clear(){setResult(null);setSelected(new Set());setIgnored(false);setStatus("")}
 function fail(){setResult(null);setStatus("No se pudo leer la hoja. Revisa cabeceras, formato y datos; no se agregó ningún pedido.")}
 function analyze(){if(blocked)return;readId.current++;setBook(null);setSheet("");clear();try{review(reviewOwnFleetOrderSpreadsheet(text,existing,direct))}catch{fail()}}
 async function readFile(f:File|undefined){
  if(!f||blocked)return;const id=++readId.current;setReading(true);clear();setBook(null);setSheet("");setText("");
  try{
   if(f.size>MAX_IMPORT_BYTES||! /\.(xlsx|csv|tsv|txt)$/i.test(f.name))throw Error("IMPORT");
   const bytes=await f.arrayBuffer();if(id!==readId.current)return;
   if(/\.xlsx$/i.test(f.name)){const workbook=await LocalXlsxWorkbook.open(bytes);if(id!==readId.current)return;setBook(workbook);
    if(workbook.sheets.length===1){const chosen=workbook.sheets[0];setSheet(chosen.id);const rows=await workbook.rows(chosen.id);if(id===readId.current)review(reviewOwnFleetOrderRows(rows,existing,direct))}
    else setStatus("Selecciona la hoja que contiene los pedidos.")
   }else{const content=new TextDecoder("utf-8",{fatal:true}).decode(bytes);if(id===readId.current)review(reviewOwnFleetOrderSpreadsheet(content,existing,direct))}
  }catch{if(id===readId.current)fail()}finally{if(id===readId.current){setReading(false);if(file.current)file.current.value=""}}
 }
 async function readSheet(id:string){if(!book||blocked||!id)return;const read=++readId.current;setReading(true);clear();setSheet(id);try{const rows=await book.rows(id);if(read===readId.current)review(reviewOwnFleetOrderRows(rows,existing,direct))}catch{if(read===readId.current)fail()}finally{if(read===readId.current)setReading(false)}}
 async function add(){if(addLock.current||blocked||!result||!chosen.length||chosen.length+existing.length>500||result.ignoredHeaders.length&&!ignored)return;
  if(reviewedExisting.current!==JSON.stringify(existing)){setStatus("El borrador cambió. Vuelve a revisar la hoja.");return}
  const id=++readId.current;addLock.current=true;setAdding(true);try{const ok=await onAdd(chosen);if(id!==readId.current)return;if(ok){clear();setBook(null);setSheet("");setText("");setStatus(chosen.length+" pedido(s) incorporados al borrador; los productos conservan su detalle.")}else setStatus("No se confirmó la incorporación completa. Revisa el borrador antes de volver a importar.")}catch{if(id===readId.current)setStatus("No se pudo confirmar la incorporación. Revisa el borrador antes de reintentar.")}finally{addLock.current=false;if(id===readId.current)setAdding(false)}
 }
 return <details aria-label="Importación de pedidos con productos" className="rounded-lg border p-3 space-y-3">
  <summary className="font-semibold cursor-pointer">Importar pedidos desde hoja de cálculo</summary>
  <p className="text-sm">Excel XLSX, CSV o filas copiadas. {direct?"Las líneas con el mismo proveedor y referencia exactos se agrupan en una sola entrega. Sin proveedor, se usa la referencia; revísala si combinas orígenes.":"Las líneas con la misma referencia de pedido se agrupan en una sola entrega y se seleccionan juntas."} Los bultos no se deducen de los productos. No se envía el archivo durante la revisión.</p>
  <a href={"data:text/csv;charset=utf-8,"+encodeURIComponent("\uFEFF"+template+"\r\n")} download={direct?"plantilla-pedidos-tuktuk.csv":"plantilla-pedidos-flota-propia.csv"} className="text-sm underline">Descargar plantilla CSV vacía</a>
  <label className="block text-sm">Archivo Excel XLSX, CSV o TSV<input type="file" accept=".xlsx,.csv,.tsv,.txt" className={input} disabled={blocked} ref={file} onChange={e=>void readFile(e.target.files?.[0])}/></label>
  {book&&<div><label>Hoja de Excel<select className={input} value={sheet} disabled={blocked} onChange={e=>void readSheet(e.target.value)}><option value="" disabled>Seleccionar hoja</option>{book.sheets.map(s=><option key={s.id} value={s.id}>{s.name}</option>)}</select></label>{book.hiddenCount>0&&<p>{book.hiddenCount} hoja(s) ocultas no se importan.</p>}</div>}
  <label className="block text-sm">Pegar filas con cabecera<textarea className={input+" min-h-24"} value={text} disabled={blocked} placeholder={template} onChange={e=>setText(e.target.value)}/></label>
  <button type="button" className={button} disabled={blocked||!text.trim()} onClick={analyze}>Revisar pedidos</button>
  {reading&&<p role="status">Leyendo archivo local…</p>}{status&&<p role="status">{status}</p>}
  {result&&<section aria-label="Revisión de pedidos agrupados" className="space-y-2">
   <p className="text-sm">{result.orders.length} pedidos válidos · {result.issues.length} filas por corregir · {chosen.length} seleccionados.</p>
   {result.issues.length>0&&<div className="rounded border p-2"><p>Corrige las filas en el fichero y vuelve a importar. Se excluye el pedido completo si una de sus líneas no es válida.</p><ul className="text-xs max-h-36 overflow-auto">{result.issues.map((x,i)=><li key={i}>Fila {x.line}: {x.message}</li>)}</ul></div>}
   {result.ignoredHeaders.length>0&&<label className="block text-sm"><input type="checkbox" checked={ignored} disabled={blocked} onChange={e=>setIgnored(e.target.checked)}/> Confirmo que no se incorporarán estas columnas: {result.ignoredHeaders.join(", ")}</label>}
   <ul className="max-h-[32rem] space-y-2 overflow-auto" aria-label="Pedidos de importación">
    {result.orders.map((o,i)=><li key={o.rowKey} className="rounded border p-2 text-sm">
     <label className="flex items-start gap-2"><input type="checkbox" checked={selected.has(o.rowKey)} disabled={blocked} onChange={e=>{const checked=e.target.checked;setSelected(old=>{const x=new Set(old);if(checked)x.add(o.rowKey);else x.delete(o.rowKey);return x})}}/><span><strong>{direct&&o.contents.supplier?o.contents.supplier+" · ":""}Pedido {o.contents.orderRef??("sin referencia · "+(i+1))}</strong><br/>{o.delivery.recipientName} · {o.delivery.address}<br/>{o.contents.packageCount===null?"Bultos por confirmar":o.contents.packageCount+" bulto(s)"} · {o.contents.products.length} producto(s) · filas {o.contents.sourceRows.join(", ")}</span></label>
     {o.possibleDuplicate&&<p className="text-xs">Posible duplicado de destinatario y lugar: selecciona solo si es otro pedido.</p>}
     {direct&&o.contents.observations&&<p className="ml-6 text-xs">Observaciones: {o.contents.observations}</p>}{o.contents.products.length>0&&<ul className="ml-6 text-xs list-disc">{o.contents.products.map((p,j)=><li key={j}>{p.quantity??"Cantidad sin confirmar"} {p.unit??""} · {p.name}</li>)}</ul>}
    </li>)}
   </ul>
   <button type="button" className={button} disabled={blocked||!chosen.length||chosen.length+existing.length>500||result.ignoredHeaders.length>0&&!ignored} onClick={()=>void add()}>Agregar {chosen.length} pedido(s) al borrador</button>
  </section>}
 </details>
}
