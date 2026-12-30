// Local-only parser for Excel CSV UTF-8 or pasted tab-separated rows.
// Uses exactly the existing Delivery contract; no geocoding, upload, persistence or billing.
import {validDelivery,validPhone,type Delivery} from "./portal-model";

export const MAX_IMPORT_BYTES=1024*1024,MAX_IMPORT_ROWS=500;
export const IMPORT_FIELDS=["recipientName","phone","alternatePhone","address","municipality","neighborhood","reference","kg","length","width","height","from","until"] as const;
type Field=typeof IMPORT_FIELDS[number];
export type ImportFields=Record<Field,string>;
export type ImportedRow={line:number;fields:ImportFields;issues:string[];delivery:Omit<Delivery,"key">|null;possibleDuplicate:boolean};
export type ImportReview={rows:ImportedRow[];ignoredHeaders:string[];delimiter:","|";"|"\t"};
const required:Field[]=["recipientName","phone","address","reference"];
export const SPREADSHEET_HEADER="Nombre de quien recibe;Teléfono principal;Teléfono alternativo;Dirección;Referencia;Peso (kg);Largo (cm);Ancho (cm);Alto (cm);Desde;Hasta";
const aliases:Record<Field,string[]>={
 recipientName:["nombre","nombre completo","nombre y apellidos","nombre de quien recibe","destinatario","nombre del destinatario","receptor","nombre receptor"],
 phone:["telefono","telefono principal","telefono de contacto","telefono 1","celular","movil"],
 alternatePhone:["telefono alternativo","otro telefono","telefono 2","telefono secundario"],
 address:["direccion","direccion de entrega","direccion completa","domicilio"],
 municipality:["municipio"],
 neighborhood:["reparto","barrio"],
 reference:["referencia","punto de referencia","referencias"],
 kg:["peso kg","peso (kg)","kg","peso en kg"],
 length:["largo cm","largo (cm)","largo en cm"],
 width:["ancho cm","ancho (cm)","ancho en cm"],
 height:["alto cm","alto (cm)","altura cm","alto en cm"],
 from:["desde","entrega desde","hora desde","hora inicial"],
 until:["hasta","entrega hasta","hora hasta","hora final"]
};
const norm=(s:string)=>s.normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase().trim().replace(/[^a-z0-9]+/g," ").trim();
const headerLookup=new Map(IMPORT_FIELDS.flatMap(field=>aliases[field].map(a=>[norm(a),field] as const)));
export type RecordLine={line:number;cells:string[]};
const clean=(s:string)=>s.replace(/\r\n|\r|\n/g," ").trim();
const textIsSafe=(s:string)=>!/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/.test(s)&&!/^\s*[=@]/.test(s);
function readRecords(text:string,delimiter:ImportReview["delimiter"]):RecordLine[]{
 const records:RecordLine[]=[];let cells:string[]=[],field="",state:"plain"|"quoted"|"closed"="plain",line=1,start=1;
 const pushCell=()=>{if(cells.length>=32)throw Error("IMPORT_COLUMNS");cells.push(field);field="";state="plain"};
 const pushRecord=()=>{pushCell();if(cells.some(x=>x.trim())){if(records.length>=MAX_IMPORT_ROWS+1)throw Error("IMPORT_ROWS");records.push({line:start,cells})}cells=[];start=line+1};
 for(let i=0;i<text.length;i++){
  const c=text[i];
  if(state==="quoted"){
   if(c==='"'){if(text[i+1]==='"'){field+='"';i++}else state="closed"}
   else if(c==="\r"||c==="\n"){if(c==="\r"&&text[i+1]==="\n")i++;field+="\n";line++}
   else field+=c;
  }else if(c===delimiter)pushCell();
  else if(c==="\r"||c==="\n"){if(c==="\r"&&text[i+1]==="\n")i++;pushRecord();line++}
  else if(c==='"'){if(state!=="plain"||field.length)throw Error("IMPORT_QUOTES");state="quoted"}
  else if(state==="closed"){if(c!==" "&&c!=="\t")throw Error("IMPORT_QUOTES")}
  else field+=c;
  if(field.length>4096)throw Error("IMPORT_CELL");
 }
 if(state==="quoted")throw Error("IMPORT_QUOTES");
 if(field.length||cells.length||state==="closed")pushRecord();
 return records;
}
function detectHeader(records:RecordLine[]){
 if(!records.length)return null;
 const columns=records[0].cells.map(h=>headerLookup.get(norm(h))??null);
 const recognized=columns.filter((x):x is Field=>x!==null);
 if(!required.every(f=>recognized.includes(f)))return null;
 if(new Set(recognized).size!==recognized.length)throw Error("IMPORT_DUPLICATE_HEADERS");
 return columns;
}
const normalizeTime=(s:string)=>{const match=s.match(/^([0-9]{1,2}):([0-5][0-9])(?::00)?$/);if(!match||Number(match[1])>23)return null;return match[1].padStart(2,"0")+":"+match[2]};
const numberField=(s:string,precision:number)=>{if(!s)return null;const re=new RegExp("^\\d{1,3}(?:[.,]\\d{1,"+precision+"})?$");if(!re.test(s))return NaN;const n=Number(s.replace(",","."));return n>0&&n<=300?n:NaN};
const normalizePhone=(s:string)=>validPhone(s)||null;
function toDelivery(fields:ImportFields):{issues:string[];delivery:Omit<Delivery,"key">|null}{
 const issues:string[]=[];
 const name=clean(fields.recipientName),phone=normalizePhone(fields.phone),alternate=fields.alternatePhone?normalizePhone(fields.alternatePhone):"",address=[clean(fields.address),clean(fields.neighborhood),clean(fields.municipality)].filter(Boolean).join(", "),reference=clean(fields.reference);
 for(const [key,label,max] of [["recipientName","Nombre",120],["address","Dirección",300],["reference","Referencia",300]] as const){
  const value=clean(fields[key]);if(!value||value.length>max||!textIsSafe(value))issues.push(label+" no válido");
 }
 if(!textIsSafe(fields.municipality)||!textIsSafe(fields.neighborhood)||address.length>300)issues.push("Municipio, reparto o dirección completa no válidos");
 if(!phone)issues.push("Teléfono principal no válido");
 if(fields.alternatePhone&&!alternate)issues.push("Teléfono alternativo no válido");
 const kg=numberField(fields.kg,3),length=numberField(fields.length,1),width=numberField(fields.width,1),height=numberField(fields.height,1);
 for(const [n,label] of [[kg,"Peso"],[length,"Largo"],[width,"Ancho"],[height,"Alto"]] as const){if(Number.isNaN(n))issues.push(label+" no válido")}
 const from=fields.from?normalizeTime(fields.from):"",until=fields.until?normalizeTime(fields.until):"";
 if(from===null||until===null||Boolean(from)!==Boolean(until)||(from&&until&&from>=until))issues.push("Horario no válido o incompleto");
 if(issues.length)return {issues,delivery:null};
 const delivery={recipientName:name,phone:phone!,alternatePhone:alternate!,address,reference,kg,length,width,height,from:from!,until:until!};
 if(!validDelivery({...delivery,key:"import-preview"}))return {issues:["Datos de entrega no válidos"],delivery:null};
 return {issues,delivery};
}
// A match is a warning, never proof of duplication: two packages can share a recipient/address.
function duplicateKey(d:Omit<Delivery,"key">){return [norm(d.recipientName),d.phone.replace(/^\+?53(?=\d{8}$)/,""),norm(d.address)].join("\u001f")}
export function markPotentialDuplicates(rows:ImportedRow[],existing:readonly Delivery[]):ImportedRow[]{
 const seen=new Set(existing.map(duplicateKey));
 return rows.map(row=>{const k=row.delivery?duplicateKey(row.delivery):null,possibleDuplicate=k!==null&&seen.has(k);if(k)seen.add(k);return {...row,possibleDuplicate}});
}
export function readDeliverySpreadsheetRecords(text:string):{delimiter:ImportReview["delimiter"];records:RecordLine[];columns:(Field|null)[]}{
 if(typeof text!=="string"||text.length>MAX_IMPORT_BYTES||new TextEncoder().encode(text).length>MAX_IMPORT_BYTES)throw Error("IMPORT_SIZE");
 if(!text.trim())throw Error("IMPORT_EMPTY");
 const source=text.replace(/^\uFEFF/,"");
 if(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/.test(source))throw Error("IMPORT_ENCODING");
 const found:{delimiter:ImportReview["delimiter"];records:RecordLine[];columns:(Field|null)[]}[]=[];let errorCode="";
 for(const delimiter of [",",";","\t"] as const){
  try{const records=readRecords(source,delimiter),columns=detectHeader(records);if(columns)found.push({delimiter,records,columns})}
  catch(e){const code=e instanceof Error?e.message:"";if(["IMPORT_ROWS","IMPORT_COLUMNS","IMPORT_CELL","IMPORT_DUPLICATE_HEADERS"].includes(code))errorCode=code;else if(!errorCode)errorCode=code}
 }
 if(found.length!==1)throw Error(found.length>1?"IMPORT_AMBIGUOUS":errorCode==="IMPORT_QUOTES"?"IMPORT_FORMAT":errorCode||"IMPORT_HEADER");
 return found[0];
}
export function reviewSpreadsheet(text:string,existing:readonly Delivery[]=[]):ImportReview{
 const {delimiter,records,columns}=readDeliverySpreadsheetRecords(text);
 return reviewRecords(records,columns,delimiter,existing);
}
function reviewRecords(records:RecordLine[],columns:(Field|null)[],delimiter:ImportReview["delimiter"],existing:readonly Delivery[]):ImportReview{
 const ignoredHeaders=records[0].cells.flatMap((h,i)=>columns[i]===null?[h.trim()||"(columna sin nombre)"]:[]);
 if(records.length===1)throw Error("IMPORT_EMPTY");
 const rows=records.slice(1).map(({line,cells}):ImportedRow=>{
  const fields=Object.fromEntries(IMPORT_FIELDS.map(k=>[k,""])) as ImportFields;
  for(let i=0;i<Math.min(cells.length,columns.length);i++){const field=columns[i];if(field)fields[field]=cells[i].trim()}
  if(cells.length!==columns.length)return {line,fields,issues:["Número de columnas distinto a la cabecera"],delivery:null,possibleDuplicate:false};
  return {line,fields,...toDelivery(fields),possibleDuplicate:false};
 });
 return {rows:markPotentialDuplicates(rows,existing),ignoredHeaders,delimiter};
}
/** Native worksheet rows preserve the source row number and sparse cells. A
 * spreadsheet omits trailing empty cells structurally; pad only to the header,
 * and never discard data beyond the header. The same common validator applies. */
export function reviewWorkbookRows(rows:RecordLine[],existing:readonly Delivery[]=[]):ImportReview{
 if(!Array.isArray(rows)||!rows.length)throw Error("IMPORT_EMPTY");
 if(rows.length>MAX_IMPORT_ROWS+1)throw Error("IMPORT_ROWS");
 let total=0,previous=0;for(const r of rows){if(!Number.isSafeInteger(r.line)||r.line<=previous||!Array.isArray(r.cells)||r.cells.length>32)throw Error("IMPORT_FORMAT");previous=r.line;for(const v of r.cells){if(typeof v!=="string"||v.length>4096)throw Error("IMPORT_CELL");if(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/.test(v))throw Error("IMPORT_ENCODING");total+=new TextEncoder().encode(v).length;if(total>MAX_IMPORT_BYTES)throw Error("IMPORT_SIZE")}}
 const columns=detectHeader(rows);if(!columns)throw Error("IMPORT_HEADER");
 const records=rows.map((r,i)=>i===0||r.cells.length>=columns.length?r:{line:r.line,cells:[...r.cells,...Array(columns.length-r.cells.length).fill("")]});
 return reviewRecords(records,columns,";",existing);
}
export function updateImportRow(review:ImportReview,line:number,fields:ImportFields,existing:readonly Delivery[]):ImportReview{
 // An edited malformed-width row must be re-imported: the column mapping may not be reliable.
 const rows=review.rows.map(row=>row.line===line&&!row.issues.includes("Número de columnas distinto a la cabecera")?{...row,fields,...toDelivery(fields)}:row);
 return {...review,rows:markPotentialDuplicates(rows,existing)};
}
