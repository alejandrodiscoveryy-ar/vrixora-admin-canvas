import {test,expect} from "bun:test";
import {reviewWorkbookRows,reviewSpreadsheet,updateImportRow,SPREADSHEET_HEADER,MAX_IMPORT_BYTES,MAX_IMPORT_ROWS} from "../src/features/empresas-candidate/company-delivery-import";
import {intakePayload} from "../src/features/empresas-candidate/company-intake-model";
const header="Nombre;Teléfono principal;Dirección;Referencia";
const row="Entrega ficticia;50000000;Calle I entre 15 y 17;Esquina";
test("Excel CSV UTF-8 BOM and semicolon, decimal comma, optional blanks, exact normalized payload",()=>{
 const v=reviewSpreadsheet("\uFEFF"+SPREADSHEET_HEADER+"\r\nPersona ficticia;+53 50000000;;\"Calle I, entre 15 y 17\";Esquina;1,250;20,5;15;10;9:00:00;11:30\r\nOtra ficticia;50000001;;Calle 30;Portal;;;;;;\r\n");
 expect(v.delimiter).toBe(";");expect(v.rows.length).toBe(2);expect(v.rows[0].issues).toEqual([]);
 const d=v.rows[0].delivery!;
 expect(d).toMatchObject({phone:"+5350000000",alternatePhone:"",address:"Calle I, entre 15 y 17",kg:1.25,length:20.5,from:"09:00",until:"11:30"});
 expect(v.rows[1].delivery).toMatchObject({kg:null,length:null,width:null,height:null,from:"",until:""});
 expect(intakePayload(v.rows.map((r,i)=>({...r.delivery!,key:"row-"+i})))[0]).toMatchObject({weight_g:1250,length_mm:205,alternate_phone:null,window_from:"09:00"});
});
test("comma CSV escaped quotes, embedded newline, and exact physical row numbering; tab paste",()=>{
 const csv=reviewSpreadsheet('Nombre,Teléfono,Dirección,Referencia\n"Persona ""Ficticia""",50000000,"Calle A\nentre B y C",Esquina\nOtra,50000001,Calle B,Parque');
 expect(csv.delimiter).toBe(",");expect(csv.rows.map(r=>r.line)).toEqual([2,4]);expect(csv.rows[0].delivery?.recipientName).toBe('Persona "Ficticia"');expect(csv.rows[0].delivery?.address).toBe("Calle A entre B y C");
 const tsv=reviewSpreadsheet("Nombre\tTeléfono\tDirección\tReferencia\nFicticia\t50000000\tCalle A\tParque");
 expect(tsv.delimiter).toBe("\t");expect(tsv.rows[0].delivery?.phone).toBe("50000000");
});
test("missing and unknown fields are explicit; no silent mapping or unauthorized product support",()=>{
 const v=reviewSpreadsheet(header+";Producto;Cantidad\n"+row+";Ficticio;3\nFalta;\u0020;Calle A;Esquina;Ficticio;1");
 expect(v.ignoredHeaders).toEqual(["Producto","Cantidad"]);expect(v.rows[0].delivery).not.toHaveProperty("producto");
 expect(v.rows[1].issues).toContain("Teléfono principal no válido");expect(v.rows[1].delivery).toBeNull();
 expect(()=>reviewSpreadsheet("Nombre;Dirección;Referencia\nFicticia;Calle;Ref")).toThrow();
 expect(()=>reviewSpreadsheet(header+";Teléfono\n"+row+";50000001")).toThrow();
});
test("invalid dimensions, incomplete time, scientific phone, formula, malformed width fail closed; corrections revalidate",()=>{
 const h=SPREADSHEET_HEADER;
 const data=h+"\n=FORMULA();5e+7;;Calle A;Parque;0;3.24;;;;09:00\nFicticia;50000000;;Calle B;Ref;abc;;;;09:00;08:00\nRota;50000001";
 let v=reviewSpreadsheet(data);
 expect(v.rows.map(r=>r.delivery)).toEqual([null,null,null]);
 expect(v.rows[0].issues).toContain("Nombre no válido");expect(v.rows[0].issues).toContain("Teléfono principal no válido");expect(v.rows[0].issues).toContain("Largo no válido");expect(v.rows[2].issues).toContain("Número de columnas distinto a la cabecera");
 const fields={...v.rows[0].fields,recipientName:"Ficticia",phone:"50000000",kg:"",length:"",from:"",until:""};
 v=updateImportRow(v,2,fields,[]);expect(v.rows[0].delivery).not.toBeNull();expect(v.rows[1].delivery).toBeNull();
 v=updateImportRow(v,4,fields,[]);expect(v.rows[2].delivery).toBeNull();
});
test("potential same-recipient address duplicates remain distinct with explicit warning, across draft/import and formatting",()=>{
 const existing={key:"existing",recipientName:"Entrega ficticia",phone:"+5350000000",alternatePhone:"",address:"Calle I entre 15 y 17",reference:"Portal",kg:null,length:null,width:null,height:null,from:"",until:""};
 const v=reviewSpreadsheet(header+"\n"+row+"\nEntrega ficticia;+5350000000;Calle I entre 15 y 17;Otra referencia\nOtra;50000001;Calle B;Ref",[existing]);
 expect(v.rows.map(r=>r.possibleDuplicate)).toEqual([true,true,false]);expect(v.rows.every(r=>r.delivery!==null)).toBe(true);
 expect(reviewSpreadsheet(header+"\n"+row+"\n"+row).rows.map(r=>r.possibleDuplicate)).toEqual([false,true]);
});
test("bounds and malformed files: no truncation, no invalid encoding",()=>{
 expect(()=>reviewSpreadsheet("x".repeat(MAX_IMPORT_BYTES+1))).toThrow("IMPORT_SIZE");
 expect(()=>reviewSpreadsheet(header+"\n"+Array(MAX_IMPORT_ROWS+1).fill(row).join("\n"))).toThrow();
 expect(()=>reviewSpreadsheet(header+"\n\"Ficticia;50000000;Calle;Ref")).toThrow();
 expect(()=>reviewSpreadsheet(header+"\nFicticia;50000000;\0Calle;Ref")).toThrow("IMPORT_ENCODING");
 expect(()=>reviewSpreadsheet(header)).toThrow("IMPORT_EMPTY");
});

test("preserves explicit Cuban municipality and neighborhood as part of the address without guessing",()=>{
 const v=reviewSpreadsheet("Nombre;Teléfono;Dirección;Referencia;Municipio;Reparto\nFicticia;50000000;Calle A entre B y C;Parque;Cerro;Palatino");
 expect(v.rows[0].delivery?.address).toBe("Calle A entre B y C, Palatino, Cerro");
 expect(v.ignoredHeaders).toEqual([]);
});

test("fifteen fictional Havana blocks import once each, preserving optional unknown values",async()=>{
 const {fleetParcels}=await import("../src/features/admin/company-fleet-example");
 const csv=SPREADSHEET_HEADER+"\n"+fleetParcels.map((p,i)=>[p.recipient_name,String(50000000+i),"",p.address,"Bloque ficticio","","","","","",""].join(";")).join("\n");
 const result=reviewSpreadsheet(csv);
 expect(result.rows.length).toBe(15);expect(result.rows.every(r=>r.delivery!==null&&!r.possibleDuplicate)).toBe(true);
 const payload=intakePayload(result.rows.map((r,i)=>({...r.delivery!,key:"fixture-"+i})));
 expect(payload.map(r=>r.address)).toEqual(fleetParcels.map(p=>p.address));
 expect(payload.every(p=>p.weight_g===null&&p.length_mm===null&&p.width_mm===null&&p.height_mm===null)).toBe(true);
 expect(new Set(payload.map(p=>p.parcel_key)).size).toBe(15);
});

test("database-aligned time window and measurement precision reject zero duration and sub-unit values",()=>{
 const result=reviewSpreadsheet(SPREADSHEET_HEADER+"\nFicticia;50000000;;Calle A;Ref;;;;;09:00;09:00");
 expect(result.rows[0].delivery).toBeNull();expect(result.rows[0].issues).toContain("Horario no válido o incompleto");
 const d=reviewSpreadsheet(SPREADSHEET_HEADER+"\nFicticia;50000000;;Calle A;Ref;1.001;0.1;0.1;0.1;09:00;09:01").rows[0].delivery!;
 expect(intakePayload([{...d,key:"valid"}])[0]).toMatchObject({weight_g:1001,length_mm:1});
 expect(()=>intakePayload([{...d,key:"equal",until:"09:00"}])).toThrow();
 expect(()=>intakePayload([{...d,key:"sub-mm",length:0.01}])).toThrow();
 expect(()=>intakePayload([{...d,key:"sub-g",kg:0.0001}])).toThrow();
});

test("native worksheet sparse rows preserve physical numbering and pad trailing blank cells",()=>{
 const data=reviewWorkbookRows([{line:2,cells:["Nombre","Teléfono principal","Dirección","Referencia","Peso (kg)","Desde","Hasta"]},{line:4,cells:["Persona ficticia","50000000","Calle A","Portal"]},{line:8,cells:["Persona ficticia","50000000","Calle A","Portal","1,5","09:00","10:00"]}]);
 expect(data.rows.map(r=>r.line)).toEqual([4,8]);expect(data.rows[0].delivery?.kg).toBeNull();expect(data.rows[1].possibleDuplicate).toBe(true);expect(data.rows[1].delivery?.kg).toBe(1.5);
 expect(()=>reviewWorkbookRows([{line:2,cells:["Nombre","Teléfono","Dirección","Referencia"]},{line:2,cells:["A","50000000","A","B"]}])).toThrow("IMPORT_FORMAT");
});
