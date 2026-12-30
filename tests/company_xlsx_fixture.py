"""Synthetic OOXML test workbooks, generated without dependencies or actual customer data."""
import sys, zipfile
from pathlib import Path
from xml.sax.saxutils import escape
out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
ns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
rel="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
pkg="http://schemas.openxmlformats.org/package/2006/relationships"
ct="http://schemas.openxmlformats.org/package/2006/content-types"
H=["Nombre","Teléfono principal","Dirección","Municipio","Reparto","Referencia","Peso (kg)","Desde","Hasta","Producto"]
def txt(col,row,value):
    return f'<c r="{col}{row}" t="inlineStr"><is><t>{escape(str(value))}</t></is></c>'
def num(col,row,value,style=0):
    return f'<c r="{col}{row}" s="{style}"><v>{value}</v></c>'
def row(n,cells,hidden=False):return f'<row r="{n}"'+(' hidden="1"' if hidden else '')+'>'+''.join(cells)+'</row>'
header=row(1,[txt(chr(65+i),1,v) for i,v in enumerate(H)])
r2=row(2,['<c r="A2" t="s"><v>0</v></c>',num("B",2,50000000),txt("C",2,"Calle A"),txt("D",2,"Cerro"),txt("E",2,"Palatino"),txt("F",2,"Esquina"),num("G",2,"1.5"),num("H",2,"0.375",1),num("I",2,"0.4583333333333333",1),txt("J",2,"Producto ficticio")])
r4=row(4,[txt("A",4,"Entrega ficticia A"),txt("B",4,"+53 50000000"),txt("C",4,"Calle A"),txt("D",4,"Cerro"),txt("E",4,"Palatino"),txt("F",4,"Esquina")])
r5=row(5,[txt("A",5,"Entrega ficticia B"),'<c r="B5"><f>50000000+1</f><v>50000001</v></c>',txt("C",5,"Calle B"),txt("D",5,"Plaza"),txt("F",5,"Referencia")])
r6=row(6,[txt("A",6,"Entrega ficticia C"),num("B",6,50000002,2),txt("C",6,"Calle C"),txt("F",6,"Portal")])
def worksheet(rows,extra=""):return f'<worksheet xmlns="{ns}"><sheetData>'+''.join(rows)+'</sheetData>'+extra+'</worksheet>'
def write(name,rows,multi=False,extra="",unsafe=False):
    sheets=[("Pedidos","visible")]
    if multi:sheets+=[("Otros","visible"),("Histórico","hidden")]
    with zipfile.ZipFile(out/name,"w",zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml",f'<Types xmlns="{ct}"><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/></Types>')
        z.writestr("xl/workbook.xml",f'<workbook xmlns="{ns}" xmlns:r="{rel}"><sheets>'+''.join(f'<sheet name="{name}" sheetId="{i+1}" state="{state}" r:id="rId{i+1}"/>' for i,(name,state) in enumerate(sheets))+'</sheets></workbook>')
        z.writestr("xl/_rels/workbook.xml.rels",f'<Relationships xmlns="{pkg}">'+''.join(f'<Relationship Id="rId{i+1}" Type="{rel}/worksheet" Target="worksheets/sheet{i+1}.xml"/>' for i in range(len(sheets)))+'</Relationships>')
        z.writestr("xl/styles.xml",f'<styleSheet xmlns="{ns}"><numFmts count="1"><numFmt numFmtId="164" formatCode="000000000"/></numFmts><cellXfs count="3"><xf numFmtId="0"/><xf numFmtId="20"/><xf numFmtId="164"/></cellXfs></styleSheet>')
        z.writestr("xl/sharedStrings.xml",f'<sst xmlns="{ns}"><si><r><t>Entrega ficticia </t></r><r><t>A</t></r></si></sst>')
        z.writestr("xl/worksheets/sheet1.xml",worksheet(rows,extra))
        if multi:
            z.writestr("xl/worksheets/sheet2.xml",worksheet([row(1,[txt("A",1,"No es una cabecera")])]))
            z.writestr("xl/worksheets/sheet3.xml",worksheet([header,r6]))
        if unsafe:z.writestr("xl/vbaProject.bin","not a macro but forbidden path")
write("multi.xlsx",[header,r2,r4,r5,r6],True)
write("hidden.xlsx",[header,row(2,[txt("A",2,"Oculta"),txt("B",2,"50000000")],True)])
write("merged.xlsx",[header,r2],extra='<mergeCells count="1"><mergeCell ref="A2:B2"/></mergeCells>')
write("unsafe.xlsx",[header,r2],unsafe=True)
write("single.xlsx",[header,r2])
# Compressed archive with a huge declared irrelevant part must be rejected pre-inflate.
write("oversize.xlsx",[header,r2])
with zipfile.ZipFile(out/"oversize.xlsx","a",zipfile.ZIP_DEFLATED) as z:
    z.writestr("docProps/large.xml","x"*(4*1024*1024))
# Both central and local CRC agree with each other but not the decoded payload.
import struct
crc=bytearray((out/"single.xlsx").read_bytes())
central=crc.find(b"PK\x01\x02")
local=struct.unpack_from("<I",crc,central+42)[0]
old=struct.unpack_from("<I",crc,central+16)[0]
struct.pack_into("<I",crc,central+16,old^0x1)
struct.pack_into("<I",crc,local+14,old^0x1)
(out/"corruptcrc.xlsx").write_bytes(crc)
