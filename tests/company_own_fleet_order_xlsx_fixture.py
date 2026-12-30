from pathlib import Path
import sys, zipfile
from xml.sax.saxutils import escape
destination=Path(sys.argv[1]);destination.parent.mkdir(parents=True,exist_ok=True)
rows=[
["Nombre","Teléfono","Dirección","Referencia","Pedido","Bultos","Producto","Cantidad","Unidad"],
["Ficticia A","50000000","Esquina A","Portal","F1","2","Huevos","2","cartón"],
["Ficticia A","50000000","Esquina A","Portal","F1","2","Aceite","1","pomo"],
["Ficticia B","50000001","Esquina B","Portal","F2","","Arroz","2.5","kg"],
["Ficticia C","50000002","Esquina C","Portal","F3","","Café","0","paquete"],
["Ficticia D","50000003","Esquina D","Portal","7","","Otro","1","unidad"],
]
ns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
rel="http://schemas.openxmlformats.org/package/2006/relationships"
docrel="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
def cell(i,j,value):
    ref=chr(65+j)+str(i)
    if i==6 and j==4:
        return f'<c r="{ref}" s="1"><v>7</v></c>'
    return f'<c r="{ref}" t="inlineStr"><is><t>{escape(value)}</t></is></c>'
sheet=f'<worksheet xmlns="{ns}"><sheetData>'+''.join(f'<row r="{i}">'+''.join(cell(i,j,x) for j,x in enumerate(row))+'</row>' for i,row in enumerate(rows,1))+'</sheetData></worksheet>'
with zipfile.ZipFile(destination,"w",zipfile.ZIP_DEFLATED) as f:
    f.writestr("[Content_Types].xml",'<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>')
    f.writestr("_rels/.rels",f'<Relationships xmlns="{rel}"><Relationship Id="rId1" Type="{docrel}/officeDocument" Target="xl/workbook.xml"/></Relationships>')
    f.writestr("xl/workbook.xml",f'<workbook xmlns="{ns}" xmlns:r="{docrel}"><sheets><sheet name="Pedidos" sheetId="1" r:id="rId1"/></sheets></workbook>')
    f.writestr("xl/_rels/workbook.xml.rels",f'<Relationships xmlns="{rel}"><Relationship Id="rId1" Type="{docrel}/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="{docrel}/styles" Target="styles.xml"/></Relationships>')
    f.writestr("xl/styles.xml",f'<styleSheet xmlns="{ns}"><numFmts count="1"><numFmt numFmtId="164" formatCode="00000"/></numFmts><cellXfs count="2"><xf numFmtId="0"/><xf numFmtId="164"/></cellXfs></styleSheet>')
    f.writestr("xl/worksheets/sheet1.xml",sheet)
