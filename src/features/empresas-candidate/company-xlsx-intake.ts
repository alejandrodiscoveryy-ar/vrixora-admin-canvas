// Bounded local XLSX reader. No network, macros, formula evaluation or external links.
// OPC ZIP central-directory sizes are checked before decoding; actual output and CRC are verified.
const MAX_FILE=1024*1024,MAX_XML=3*1024*1024,MAX_TOTAL=8*1024*1024,MAX_ENTRIES=128;
const decoder=new TextDecoder("utf-8",{fatal:true});
type ZipEntry={name:string;method:number;crc:number;size:number;compressed:number;start:number};
function fail(code="XLSX_FORMAT"):never{throw Error(code)};
const asciiPath=(s:string)=>s.length>0&&s.length<=256&&/^[A-Za-z0-9_.\[\]/-]+$/.test(s)&&!s.startsWith("/")&&!s.includes("\\")&&!s.split("/").some(p=>p===".."||p===".")&&!s.includes("//");
const crcTable=Uint32Array.from({length:256},(_,i)=>{let c=i;for(let n=0;n<8;n++)c=c&1?0xedb88320^(c>>>1):c>>>1;return c>>>0});
function crc32(bytes:Uint8Array){let c=0xffffffff;for(const b of bytes)c=crcTable[(c^b)&255]^(c>>>8);return (c^0xffffffff)>>>0}
export class BoundedXlsxZip{
 private readonly data:Uint8Array;private readonly entries=new Map<string,ZipEntry>();
 constructor(buf:ArrayBuffer){
  if(buf.byteLength>MAX_FILE)fail("IMPORT_SIZE");if(buf.byteLength<22)fail();
  const data=this.data=new Uint8Array(buf),v=new DataView(buf);
  const u16=(i:number)=>v.getUint16(i,true),u32=(i:number)=>v.getUint32(i,true);
  let end=-1;for(let p=data.length-22;p>=Math.max(0,data.length-65557);p--){if(u32(p)===0x06054b50&&p+22+u16(p+20)===data.length){end=p;break}}
  if(end<0||u16(end+4)!==0||u16(end+6)!==0)fail();
  const count=u16(end+10),dirSize=u32(end+12),dir=u32(end+16);
  if(count<1||count>MAX_ENTRIES||u16(end+8)!==count||dir+dirSize!==end||dir<30||dir>end)fail("XLSX_LIMIT");
  let at=dir,total=0;const ranges:[number,number][]=[];
  for(let i=0;i<count;i++){
   if(at+46> end||u32(at)!==0x02014b50)fail();
   const flags=u16(at+8),method=u16(at+10),crc=u32(at+16),compressed=u32(at+20),size=u32(at+24),nl=u16(at+28),extra=u16(at+30),comment=u16(at+32),offset=u32(at+42);
   if(u16(at+34)!==0||flags&0x2041||![0,8].includes(method)||nl<1||nl>256||at+46+nl+extra+comment>end||compressed>MAX_FILE||size>MAX_XML||(method===0&&compressed!==size))fail("XLSX_LIMIT");
   total+=size;if(total>MAX_TOTAL)fail("XLSX_LIMIT");
   const name=decoder.decode(data.subarray(at+46,at+46+nl));at+=46+nl+extra+comment;
   if(!asciiPath(name)||this.entries.has(name)||/vbaProject|externalLinks|embeddings|activeX/i.test(name))fail("XLSX_UNSAFE");
   if(offset+30>dir||u32(offset)!==0x04034b50||u16(offset+6)!==flags||u16(offset+8)!==method)fail();
   const lnl=u16(offset+26),lextra=u16(offset+28),start=offset+30+lnl+lextra;
   if(start+compressed>dir||lnl!==nl||decoder.decode(data.subarray(offset+30,offset+30+lnl))!==name)fail();
   if(!(flags&8)&&(u32(offset+14)!==crc||u32(offset+18)!==compressed||u32(offset+22)!==size))fail();
   ranges.push([offset,start+compressed]);this.entries.set(name,{name,method,crc,size,compressed,start});
  }
  if(at!==end)fail();ranges.sort((a,b)=>a[0]-b[0]);for(let i=1;i<ranges.length;i++)if(ranges[i][0]<ranges[i-1][1])fail();
 }
 has(name:string){return this.entries.has(name)}
 async text(name:string):Promise<string>{
  const entry=this.entries.get(name);if(!entry||entry.size<1)fail();
  const z=this.data.slice(entry.start,entry.start+entry.compressed);let bytes:Uint8Array;
  if(entry.method===0)bytes=z;
  else {
   const out=new Uint8Array(entry.size);let offset=0;const reader=new Blob([z]).stream().pipeThrough(new DecompressionStream("deflate-raw")).getReader();
   try{for(;;){const r=await reader.read();if(r.done)break;if(offset+r.value.length>out.length){await reader.cancel();fail("XLSX_LIMIT")}out.set(r.value,offset);offset+=r.value.length}}finally{reader.releaseLock()}
   if(offset!==out.length)fail();bytes=out;
  }
  if(bytes.length!==entry.size||crc32(bytes)!==entry.crc)fail();return decoder.decode(bytes);
 }
}
const NS_SHEET=new Set(["http://schemas.openxmlformats.org/spreadsheetml/2006/main","http://purl.oclc.org/ooxml/spreadsheetml/main"]);
const NS_REL=new Set(["http://schemas.openxmlformats.org/package/2006/relationships","http://purl.oclc.org/ooxml/package/relationships"]);
function xml(raw:string,rootName:string,namespaces:Set<string>){if(/<!DOCTYPE|<!ENTITY|<\?xml-stylesheet/i.test(raw))fail("XLSX_UNSAFE");const doc=new DOMParser().parseFromString(raw,"application/xml"),root=doc.documentElement;if(doc.getElementsByTagName("parsererror").length||root.localName!==rootName||!namespaces.has(root.namespaceURI??""))fail();return root}
function children(el:Element,name:string){return [...el.children].filter(x=>x.localName===name&&x.namespaceURI===el.namespaceURI)}
function one(el:Element,name:string){const list=children(el,name);if(list.length>1)fail();return list[0]}
function textValue(el:Element){let result="";for(const ch of [...el.children]){if(ch.namespaceURI!==el.namespaceURI)continue;if(ch.localName==="t")result+=ch.textContent??"";if(ch.localName==="r")for(const t of children(ch,"t"))result+=t.textContent??""}if(result.length>4096)fail("IMPORT_CELL");return result}
const indexOf=(v:string|null,max:number)=>{if(v===null||!/^\d{1,7}$/.test(v))fail();const n=Number(v);if(!Number.isSafeInteger(n)||n<0||n>max)fail();return n};
type Sheet={id:string;name:string;path:string};
type Style={numFmtId:number;time:boolean};
const knownTime=(id:number,format:string|undefined)=>{
 if([18,19,20,21].includes(id))return true;
 if(!format)return false;
 const s=format.toLowerCase().replace(/"[^"]*"|\\.|\[[^\]]*\]/g,"").replace(/am\/pm|a\/p/g,"").trim();
 return /h/.test(s)&&!/[^hms: .]/.test(s)&&!/[dy]/.test(s);
};
async function styles(zip:BoundedXlsxZip):Promise<Style[]>{
 if(!zip.has("xl/styles.xml"))return [{numFmtId:0,time:false}];
 const root=xml(await zip.text("xl/styles.xml"),"styleSheet",NS_SHEET),fmts=new Map<number,string>();
 const formats=one(root,"numFmts");if(formats)for(const f of children(formats,"numFmt")){const id=indexOf(f.getAttribute("numFmtId"),65535),code=f.getAttribute("formatCode");if(!code||code.length>200||fmts.has(id))fail();fmts.set(id,code)}
 const xfs=one(root,"cellXfs");if(!xfs)return [{numFmtId:0,time:false}];const list=children(xfs,"xf");if(list.length>4096)fail("XLSX_LIMIT");
 return list.map(f=>{const id=indexOf(f.getAttribute("numFmtId")??"0",65535);return {numFmtId:id,time:knownTime(id,fmts.get(id))}});
}
async function strings(zip:BoundedXlsxZip):Promise<string[]>{
 if(!zip.has("xl/sharedStrings.xml"))return [];
 const root=xml(await zip.text("xl/sharedStrings.xml"),"sst",NS_SHEET),values=children(root,"si");if(values.length>20000)fail("XLSX_LIMIT");return values.map(textValue);
}
function colIndex(ref:string,row:number){const m=/^([A-Z]{1,3})([1-9][0-9]{0,6})$/.exec(ref);if(!m||Number(m[2])!==row)fail();let n=0;for(const c of m[1])n=n*26+c.charCodeAt(0)-64;return n-1}
const phoneHeader=(raw:string)=>/^(telefono( principal| de contacto| 1| alternativo| 2| secundario)?|celular|movil|otro telefono)$/.test(raw.normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase().trim().replace(/[^a-z0-9]+/g," ").trim());
// A numeric order reference with custom display formatting or beyond Excel's
// exact integer precision may have lost leading zeros. Never guess the ID.
const orderReferenceHeader=(raw:string)=>/^(pedido|id pedido|id de pedido|numero de pedido|numero pedido|referencia pedido|orden|id orden|id de orden)$/.test(raw.normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase().trim().replace(/[^a-z0-9]+/g," ").trim());
const timeHeader=(raw:string)=>/^(desde|hasta|entrega desde|entrega hasta|hora desde|hora hasta|hora inicial|hora final)$/.test(raw.normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase().trim().replace(/[^a-z0-9]+/g," ").trim());
function cellValue(cell:Element,shared:string[],allStyles:Style[],header:string):string {
 if(one(cell,"f"))return "=FÓRMULA NO IMPORTADA";
 const t=cell.getAttribute("t")??"n",v=one(cell,"v"),raw=v?.textContent??"";
 if(t==="inlineStr"){const value=one(cell,"is");return value?textValue(value):""}
 if(t==="s"){if(!raw)return "";return shared[indexOf(raw,shared.length-1)]??fail();}
 if(t==="str"||t==="d"){if(raw.length>4096)fail("IMPORT_CELL");return raw;}
 if(t==="b"||t==="e")return raw?"=VALOR NO IMPORTADO":"";
 if(t!=="n")fail();
 if(!raw)return "";if(raw.length>4096)fail("IMPORT_CELL");
 const styleIndex=indexOf(cell.getAttribute("s")??"0",allStyles.length-1),style=allStyles[styleIndex];if(!style)fail();
 if(phoneHeader(header)){if(!/^\d{8,15}$/.test(raw)||![0,1,49].includes(style.numFmtId))return "=TELÉFONO NUMÉRICO NO CONFIRMADO";return raw;}
 if(orderReferenceHeader(header)){if(!/^\d{1,15}$/.test(raw)||![0,1,49].includes(style.numFmtId))return "=REFERENCIA NUMÉRICA NO CONFIRMADA";return raw;}
 if(timeHeader(header)&&style.time){
  if(!/^\d+(?:\.\d+)?(?:[eE][+-]?\d+)?$/.test(raw))return "=HORARIO NO IMPORTADO";
  const n=Number(raw),minutes=Math.round(n*1440);
  if(n<0||n>=1||Math.abs(n*1440-minutes)>1e-6||minutes>=1440)return "=HORARIO NO IMPORTADO";
  return String(Math.floor(minutes/60)).padStart(2,"0")+":"+String(minutes%60).padStart(2,"0");
 }
 if(!/^\d+(?:\.\d+)?$/.test(raw)&&!/^[-+]\d+(?:\.\d+)?$/.test(raw))return "=NÚMERO NO IMPORTADO";
 return raw;
}
export type WorkbookRows={line:number;cells:string[]}[];
export class LocalXlsxWorkbook {
 private constructor(private readonly zip:BoundedXlsxZip,readonly sheets:Sheet[],readonly hiddenCount:number){}
 static async open(buf:ArrayBuffer){
  const zip=new BoundedXlsxZip(buf);
  if(!zip.has("[Content_Types].xml")||!zip.has("xl/workbook.xml")||!zip.has("xl/_rels/workbook.xml.rels"))fail();
  const content=await zip.text("[Content_Types].xml");if(/macroEnabled|vbaProject|<!DOCTYPE|<!ENTITY/i.test(content))fail("XLSX_UNSAFE");if(!/spreadsheetml\.sheet\.main\+xml/i.test(content))fail();
  const wb=xml(await zip.text("xl/workbook.xml"),"workbook",NS_SHEET),rels=xml(await zip.text("xl/_rels/workbook.xml.rels"),"Relationships",NS_REL);
  const links=new Map<string,string>();for(const r of children(rels,"Relationship")){
   if(r.getAttribute("TargetMode")==="External")fail("XLSX_UNSAFE");
   const type=r.getAttribute("Type")??"";if(!type.endsWith("/worksheet"))continue;
   const id=r.getAttribute("Id"),target=r.getAttribute("Target")??"",path=target.startsWith("/xl/")?target.slice(1):"xl/"+target;
   if(!id||links.has(id)||!/^xl\/worksheets\/[A-Za-z0-9_.-]+\.xml$/.test(path)||!zip.has(path))fail();links.set(id,path);
  }
  const container=one(wb,"sheets");if(!container)fail();const sheetEls=children(container,"sheet");if(!sheetEls.length||sheetEls.length>30)fail("XLSX_LIMIT");
  const sheets:Sheet[]=[];let hidden=0;const observed=new Set<string>(),names=new Set<string>();
  for(const e of sheetEls){const name=e.getAttribute("name")??"",state=e.getAttribute("state")??"visible";
   const id=e.getAttributeNS("http://schemas.openxmlformats.org/officeDocument/2006/relationships","id")??e.getAttributeNS("http://purl.oclc.org/ooxml/officeDocument/relationships","id");
   if(!id||observed.has(id)||!links.has(id)||!name.trim()||name.length>31||/[\u0000-\u001f]/.test(name)||!["visible","hidden","veryHidden"].includes(state))fail();if(names.has(name.toLowerCase()))fail();names.add(name.toLowerCase());observed.add(id);
   if(state!=="visible"){hidden++;continue}sheets.push({id,name,path:links.get(id)!});
  }
  if(!sheets.length)fail("XLSX_EMPTY");return new LocalXlsxWorkbook(zip,sheets,hidden);
 }
 async rows(sheetId:string):Promise<WorkbookRows>{
  const sheet=this.sheets.find(s=>s.id===sheetId);if(!sheet)fail();
  const [shared,formats,raw]=await Promise.all([strings(this.zip),styles(this.zip),this.zip.text(sheet.path)]);
  const root=xml(raw,"worksheet",NS_SHEET),data=one(root,"sheetData");if(!data)fail("XLSX_EMPTY");
  if(one(root,"mergeCells")&&children(one(root,"mergeCells")!,"mergeCell").length)fail("XLSX_MERGED");
  const cols=one(root,"cols");if(cols&&children(cols,"col").some(c=>["1","true"].includes(c.getAttribute("hidden")??"")))fail("XLSX_HIDDEN_ROWS");
  const rows=children(data,"row");if(rows.length>10000)fail("XLSX_LIMIT");let previous=0;const out:WorkbookRows=[];
  for(const row of rows){
   const line=row.hasAttribute("r")?indexOf(row.getAttribute("r"),1048576):previous+1;if(line<=previous||line>1048576)fail();previous=line;
   const cells:string[]=[];let prev=-1;
   for(const c of children(row,"c")){
    const col=c.hasAttribute("r")?colIndex(c.getAttribute("r")!,line):prev+1;if(col<=prev||col>=16384)fail();prev=col;
    const v=cellValue(c,shared,formats,out[0]?.cells[col]??"");
    if(col>=32){if(v.trim())fail("IMPORT_COLUMNS");continue}
    if(v.length>4096)fail("IMPORT_CELL");while(cells.length<col)cells.push("");cells[col]=v;
   }
   while(cells.length&&!cells[cells.length-1].trim())cells.pop();
   if(cells.some(v=>v.trim())){if(["1","true"].includes(row.getAttribute("hidden")??""))fail("XLSX_HIDDEN_ROWS");if(out.length>=501)fail("IMPORT_ROWS");out.push({line,cells})}
  }
  if(!out.length)fail("XLSX_EMPTY");return out;
 }
}
