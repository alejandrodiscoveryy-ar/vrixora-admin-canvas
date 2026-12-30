import {useEffect,useRef,useState} from "react";
import {Button} from "@/components/ui/button";
import {Input} from "@/components/ui/input";
import {reviewSpreadsheet,reviewWorkbookRows,updateImportRow,markPotentialDuplicates,SPREADSHEET_HEADER,MAX_IMPORT_BYTES,MAX_IMPORT_ROWS,IMPORT_FIELDS,type ImportFields,type ImportReview,type ImportedRow} from "./company-delivery-import";
import {validDelivery,type Delivery} from "./portal-model";
import {LocalXlsxWorkbook} from "./company-xlsx-intake";

const labels:Record<keyof ImportFields,string>={recipientName:"Nombre",phone:"Teléfono principal",alternatePhone:"Teléfono alternativo",address:"Dirección",municipality:"Municipio (opcional)",neighborhood:"Reparto o barrio (opcional)",reference:"Referencia",kg:"Peso (kg)",length:"Largo (cm)",width:"Ancho (cm)",height:"Alto (cm)",from:"Desde",until:"Hasta"};
const pageSize=12;
const messages:Record<string,string>={
 IMPORT_SIZE:"El archivo o texto supera 1 MB. Divídelo en partes más pequeñas.",
 IMPORT_ROWS:"Hay más de 500 entregas. Divide la hoja; no se importó ninguna.",
 IMPORT_HEADER:"Falta identificar una cabecera con nombre, teléfono, dirección y referencia.",
 IMPORT_DUPLICATE_HEADERS:"Hay columnas repetidas o ambiguas. Corrige la cabecera.",
 IMPORT_FORMAT:"No se pudo leer el formato. Comprueba separadores, cabecera y comillas.",
 IMPORT_QUOTES:"Hay comillas sin cerrar. Corrige el archivo.",
 IMPORT_COLUMNS:"Demasiadas columnas (máximo 32). Elimina las que no necesitas.",
 IMPORT_CELL:"Hay una celda demasiado larga. Corrige la hoja.",
 IMPORT_EMPTY:"No hay filas de entrega para revisar.",
 IMPORT_ENCODING:"Usa un XLSX válido, CSV UTF-8 o filas copiadas de Excel. No se pudo leer el archivo.",
 XLSX_FORMAT:"El formato XLSX no es válido o no es compatible. Guarda una copia como XLSX estándar.",
 XLSX_LIMIT:"La hoja Excel supera los límites de lectura segura. Divide el documento.",
 XLSX_UNSAFE:"El documento contiene macros, vínculos externos o estructuras no permitidas.",
 XLSX_EMPTY:"No se encontró una hoja visible con datos.",
 XLSX_MERGED:"Hay celdas combinadas. Descombínalas antes de importar.",
 XLSX_HIDDEN_ROWS:"Hay filas con datos o columnas ocultas. Muéstralas y revisa qué deseas importar.",
 IMPORT_AMBIGUOUS:"No se pudo distinguir el separador. Usa CSV con coma, punto y coma o filas tabuladas."
};
const sample=SPREADSHEET_HEADER+"\nEntrega ficticia A;50000000;;Calle I entre 15 y 17;Esquina;1,5;;;;09:00;11:00\nEntrega ficticia B;50000001;;Calle 11 entre 42 y 44;Portal;;;;;;\nEntrega ficticia C;;;Calle 10 entre A y B;Referencia;;;;;;";
function initialSelected(r:ImportReview){return new Set(r.rows.filter(row=>row.delivery&&!row.possibleDuplicate).map(row=>row.line))}
const isBadWidth=(r:ImportedRow)=>r.issues.includes("Número de columnas distinto a la cabecera");

/** Shared import review for a real authorized intake draft and a separate owner exercise.
 * This component only parses local text/file bytes, never transmits or submits a request. */
export function CompanySpreadsheetImport({existing,onAdd,disabled=false,example=false}:{existing:readonly Delivery[];onAdd:(items:Delivery[])=>boolean;disabled?:boolean;example?:boolean}){
 const [source,setSource]=useState(""),[review,setReview]=useState<ImportReview|null>(null),[selected,setSelected]=useState<Set<number>>(new Set()),[approvedDuplicates,setApprovedDuplicates]=useState<Set<number>>(new Set()),[ignoredAccepted,setIgnoredAccepted]=useState(false),[page,setPage]=useState(0),[editing,setEditing]=useState<number|null>(null),[reading,setReading]=useState(false),[status,setStatus]=useState("");
 const readId=useRef(0),fileInput=useRef<HTMLInputElement|null>(null);
 const [workbook,setWorkbook]=useState<LocalXlsxWorkbook|null>(null),[sheetId,setSheetId]=useState(""),[sheetLabel,setSheetLabel]=useState("");
 useEffect(()=>()=>{++readId.current},[]);
 const latest=review?{...review,rows:markPotentialDuplicates(review.rows,existing)}:null;
 const chosen=latest?.rows.filter(r=>r.delivery&&selected.has(r.line))??[];
 const capacity=Math.max(0,MAX_IMPORT_ROWS-existing.length);
 // A row that only became a duplicate because of another draft edit must be reviewed again.
 const newDuplicate=chosen.some(r=>r.possibleDuplicate&&!approvedDuplicates.has(r.line));
 const blocked=disabled||reading;
 function clearReview(){setReview(null);setSelected(new Set());setApprovedDuplicates(new Set());setIgnoredAccepted(false);setPage(0);setEditing(null)}
 function acceptReview(result:ImportReview,label=""){setReview(result);setSelected(initialSelected(result));setSource("");setSheetLabel(label);setStatus("Revisión lista. No se agregó ningún paquete todavía.")}
 function analyze(text:string){setWorkbook(null);setSheetId("");setSheetLabel("");clearReview();setStatus("");try{const result=reviewSpreadsheet(text,existing);acceptReview(result)}catch(e){setStatus(messages[e instanceof Error?e.message:""]??"No se pudo leer la hoja. No se agregó ningún paquete.")}}
 async function readFile(file:File|undefined){
  if(!file||blocked)return;
  ++readId.current;const current=readId.current;setReading(true);setStatus("");setWorkbook(null);setSheetId("");setSheetLabel("");clearReview();setSource("");
  try{
   if(!/\.(xlsx|csv|tsv|txt)$/i.test(file.name))throw Error("IMPORT_ENCODING");
   if(file.size>MAX_IMPORT_BYTES)throw Error("IMPORT_SIZE");
   const bytes=await file.arrayBuffer();if(current!==readId.current)return;
   if(/\.xlsx$/i.test(file.name)){const book=await LocalXlsxWorkbook.open(bytes);if(current!==readId.current)return;setWorkbook(book);
    if(book.sheets.length===1){const sheet=book.sheets[0];setSheetId(sheet.id);const rows=await book.rows(sheet.id);if(current!==readId.current)return;acceptReview(reviewWorkbookRows(rows,existing),sheet.name)}
    else setStatus("Selecciona explícitamente la hoja que contiene los pedidos.");
   }else{const content=new TextDecoder("utf-8",{fatal:true}).decode(bytes);if(current!==readId.current)return;analyze(content)}
  }catch(e){if(current===readId.current)setStatus(messages[e instanceof Error?e.message:""]??messages.IMPORT_ENCODING)}
  finally{if(current===readId.current){setReading(false);if(fileInput.current)fileInput.current.value=""}}
 }
 async function readSheet(id:string){
  if(!workbook||blocked||!id)return;const current=++readId.current;setReading(true);setSheetId(id);setSheetLabel("");clearReview();setStatus("");
  try{const rows=await workbook.rows(id);if(current!==readId.current)return;acceptReview(reviewWorkbookRows(rows,existing),workbook.sheets.find(s=>s.id===id)?.name??"")}catch(e){if(current===readId.current)setStatus(messages[e instanceof Error?e.message:""]??messages.XLSX_FORMAT)}finally{if(current===readId.current)setReading(false)}
 }
 function selectRow(row:ImportedRow){
  if(blocked||!row.delivery||!latest)return;setReview(latest);
  const wasSelected=selected.has(row.line);
  setSelected(old=>{const next=new Set(old);if(wasSelected)next.delete(row.line);else next.add(row.line);return next});
  setApprovedDuplicates(old=>{const next=new Set(old);if(wasSelected||!row.possibleDuplicate)next.delete(row.line);else next.add(row.line);return next});
 }
 function saveEdit(row:ImportedRow,fields:ImportFields){
  if(!latest||blocked||isBadWidth(row))return;
  const next=updateImportRow(latest,row.line,fields,existing);setReview(next);
  setSelected(old=>{const updated=new Set(old);for(const candidate of next.rows){if(!candidate.delivery||(candidate.possibleDuplicate&&(!approvedDuplicates.has(candidate.line)||candidate.line===row.line)))updated.delete(candidate.line);else if(candidate.line===row.line&&!candidate.possibleDuplicate)updated.add(candidate.line)}return updated});
  setApprovedDuplicates(old=>{const updated=new Set(old);updated.delete(row.line);for(const candidate of next.rows)if(!candidate.delivery||!candidate.possibleDuplicate)updated.delete(candidate.line);return updated});
  setEditing(null);
 }
 function add(){
  if(blocked||!latest||!chosen.length||chosen.length>capacity||newDuplicate||latest.ignoredHeaders.length&&!ignoredAccepted)return;
  const rows=chosen.map(row=>({...row.delivery!,key:crypto.randomUUID()}));if(rows.some(d=>!validDelivery(d))||!onAdd(rows)){setStatus("El borrador cambió. Revisa las filas antes de incorporarlas.");return}
  clearReview();setWorkbook(null);setSheetId("");setSheetLabel("");setStatus(chosen.length+" paquete(s) incorporados al "+(example?"ejercicio. No se guardó ni envió nada.":"borrador. Todavía no se envió la solicitud."));
 }
 return <details className="rounded-lg border border-border bg-card p-3" aria-label="Importación de pedidos">
  <summary className="cursor-pointer text-sm font-semibold focus-visible:outline-primary">Importar pedidos desde hoja de cálculo</summary>
  <div className="mt-3 space-y-3">
   <p className="text-sm text-muted-foreground">{example?"Usa exclusivamente datos ficticios en este ejercicio. ":""}Selecciona un archivo Excel XLSX, CSV UTF-8 o pega filas copiadas de Excel con su cabecera. El archivo se lee en este navegador; no se envía a ningún servicio durante la revisión. Las fórmulas no se ejecutan; PDF y fotos todavía no se importan directamente.</p>
   <p className="text-xs text-muted-foreground">Columnas obligatorias: nombre, teléfono principal, dirección y referencia. Teléfono alternativo, municipio/reparto, peso en kg, dimensiones en cm y horario desde/hasta son opcionales.</p>
   <a className="inline-block text-sm underline" href={"data:text/csv;charset=utf-8,"+encodeURIComponent("\uFEFF"+SPREADSHEET_HEADER+"\r\n")} download="plantilla-pedidos-tuktuk.csv">Descargar plantilla CSV vacía</a>
   {example&&<Button type="button" variant="outline" size="sm" disabled={blocked} onClick={()=>{++readId.current;analyze(sample)}}>Cargar 3 filas ficticias</Button>}
   <label className="block text-sm">Archivo Excel XLSX, CSV o TSV
    <input ref={fileInput} type="file" className="mt-1 block w-full max-w-full text-sm" accept=".xlsx,.csv,.tsv,.txt,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet,text/csv,text/tab-separated-values" disabled={blocked} onChange={e=>void readFile(e.target.files?.[0])}/>
   </label>
   {workbook&&<div className="rounded border p-2 space-y-2 text-sm"><label>Hoja de Excel<select className="mt-1 block w-full rounded border bg-background p-2" value={sheetId} disabled={blocked} onChange={e=>void readSheet(e.target.value)}><option value="" disabled>Seleccionar hoja</option>{workbook.sheets.map(s=><option key={s.id} value={s.id}>{s.name}</option>)}</select></label>{workbook.hiddenCount>0&&<p>{workbook.hiddenCount} hoja(s) ocultas no se importan.</p>}{sheetLabel&&<p>Hoja revisada: {sheetLabel}</p>}</div>}
   <label className="block text-sm">Pegar filas con cabecera
    <textarea className="mt-1 min-h-24 w-full rounded-md border border-input bg-background p-2 text-sm" value={source} disabled={blocked} placeholder={SPREADSHEET_HEADER} onChange={e=>setSource(e.target.value)}/>
   </label>
   <Button type="button" variant="outline" size="sm" disabled={blocked||!source.trim()} onClick={()=>{++readId.current;analyze(source)}}>Revisar filas</Button>
   {reading&&<p role="status" className="text-sm">Leyendo archivo local…</p>}
   {status&&<p role="status" className="text-sm">{status}</p>}
   {latest&&<section className="space-y-3" aria-label="Revisión de filas">
    <div className="flex flex-wrap gap-2 text-xs">
     <span className="rounded-md border px-2 py-1">{latest.rows.length} filas</span>
     <span className="rounded-md border px-2 py-1">{latest.rows.filter(r=>!r.delivery).length} por corregir</span>
     <span className="rounded-md border px-2 py-1">{latest.rows.filter(r=>r.possibleDuplicate).length} posibles duplicados</span>
     <span className="rounded-md border px-2 py-1">{chosen.length} seleccionadas</span>
    </div>
    {latest.ignoredHeaders.length>0&&<div className="rounded-md border p-2 text-sm"><p className="break-words">Columnas que no se incorporan: {latest.ignoredHeaders.join(", ")}.</p><label className="mt-1 flex min-h-11 items-center gap-2"><input type="checkbox" checked={ignoredAccepted} disabled={blocked} onChange={e=>setIgnoredAccepted(e.target.checked)}/>Entiendo que estas columnas no se importarán.</label></div>}
    {newDuplicate&&<p role="status" className="text-sm">El borrador cambió y hay nuevos posibles duplicados. Revisa su selección.</p>}
    {chosen.length>capacity&&<p role="status" className="text-sm">Quedan {capacity} espacios en el borrador. Desmarca algunas filas.</p>}
    <p className="text-xs text-muted-foreground">Los posibles duplicados no están seleccionados inicialmente. Si corresponden a paquetes distintos, puedes incluirlos conscientemente. Las filas con errores solo se incluyen después de corregirlas.</p>
    <ul aria-label="Filas de importación" className="space-y-2">
     {latest.rows.slice(page*pageSize,(page+1)*pageSize).map(row=><li className="rounded-md border p-2" key={row.line}>
      <div className="flex items-start justify-between gap-2">
       <div className="min-w-0 break-words text-sm"><strong>Fila {row.line} · {row.fields.recipientName||"Sin nombre"}</strong><p>{row.delivery?.address||[row.fields.address,row.fields.neighborhood,row.fields.municipality].filter(Boolean).join(", ")||"Sin dirección"} · {row.fields.phone||"Sin teléfono"}</p><p className="text-xs text-muted-foreground">Referencia: {row.fields.reference||"Sin referencia"}{row.fields.alternatePhone?" · Alternativo: "+row.fields.alternatePhone:""}</p>
        {(row.fields.kg||row.fields.length||row.fields.width||row.fields.height||row.fields.from||row.fields.until)&&<p className="text-xs text-muted-foreground">{row.fields.kg?row.fields.kg+" kg · ":""}{[row.fields.length,row.fields.width,row.fields.height].some(Boolean)?[row.fields.length||"?",row.fields.width||"?",row.fields.height||"?"].join(" × ")+" cm · ":""}{row.fields.from||row.fields.until?"Horario "+(row.fields.from||"?")+"–"+(row.fields.until||"?"):""}</p>}
        {row.issues.length>0&&<p className="text-xs text-destructive">{row.issues.join(" · ")}</p>}
        {row.possibleDuplicate&&<p className="text-xs text-muted-foreground">Posible duplicado: revisa antes de incluirlo.</p>}
       </div>
       <Button type="button" variant={selected.has(row.line)&&row.delivery?"secondary":"outline"} size="sm" aria-pressed={!!row.delivery&&selected.has(row.line)} aria-label={"Incluir fila "+row.line} disabled={blocked||!row.delivery} onClick={()=>selectRow(row)}>{selected.has(row.line)&&row.delivery?"Incluida":"Incluir"}</Button>
      </div>
      {editing===row.line?<RowEditor key={row.line} row={row} disabled={blocked} onSave={fields=>saveEdit(row,fields)} onCancel={()=>setEditing(null)}/>:!isBadWidth(row)&&<Button type="button" variant="ghost" size="sm" disabled={blocked} onClick={()=>setEditing(row.line)}>Editar fila {row.line}</Button>}
      {isBadWidth(row)&&<p className="text-xs text-muted-foreground">Corrige su estructura en la hoja y vuelve a importar.</p>}
     </li>)}
    </ul>
    {latest.rows.length>pageSize&&<div className="flex flex-wrap items-center justify-between gap-2 text-sm">
     <Button type="button" size="sm" variant="outline" disabled={blocked||page===0} onClick={()=>{setEditing(null);setPage(x=>x-1)}}>Anterior</Button><span>Página {page+1} de {Math.ceil(latest.rows.length/pageSize)}</span><Button type="button" size="sm" variant="outline" disabled={blocked||page+1>=Math.ceil(latest.rows.length/pageSize)} onClick={()=>{setEditing(null);setPage(x=>x+1)}}>Siguiente</Button>
    </div>}
    <div className="flex flex-wrap gap-2"><Button type="button" disabled={blocked||!chosen.length||chosen.length>capacity||newDuplicate||!!latest.ignoredHeaders.length&&!ignoredAccepted||editing!==null} onClick={add}>Agregar {chosen.length} fila(s) al borrador</Button><Button type="button" variant="ghost" disabled={blocked} onClick={()=>{clearReview();setWorkbook(null);setSheetId("");setSheetLabel("")}}>Descartar revisión</Button></div>
   </section>}
  </div>
 </details>;
}
function RowEditor({row,disabled,onSave,onCancel}:{row:ImportedRow;disabled:boolean;onSave:(fields:ImportFields)=>void;onCancel:()=>void}){
 const [fields,setFields]=useState(row.fields);
 return <div className="mt-2 grid gap-2 border-t pt-2 sm:grid-cols-2" aria-label={"Edición fila "+row.line}>
  {IMPORT_FIELDS.map(k=><label key={k} className="min-w-0 text-xs">{labels[k]}<Input className="mt-1" value={fields[k]} maxLength={k==="recipientName"?120:k==="address"||k==="reference"?300:k==="municipality"||k==="neighborhood"?90:40} disabled={disabled} onChange={e=>setFields(old=>({...old,[k]:e.target.value}))}/></label>)}
  <div className="flex flex-wrap gap-2 sm:col-span-2"><Button type="button" size="sm" disabled={disabled} onClick={()=>onSave(fields)}>Validar fila</Button><Button type="button" size="sm" variant="ghost" disabled={disabled} onClick={onCancel}>Cancelar edición</Button></div>
 </div>;
}
