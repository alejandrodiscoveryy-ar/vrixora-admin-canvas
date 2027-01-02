import {useEffect,useRef,useState} from 'react';
import {brandAssets,validateBrandFile,type BrandAPI,type BrandApp,type BrandAsset,type BrandEntry} from './brand-api';
const labels:Record<BrandAsset,string>={exterior:'Icono exterior',logo:'Logo completo',startup:'Imagen de arranque',mascot:'Mascota interior'};
export function BrandWorkflow({api}:{api:BrandAPI}){
 const [app,setApp]=useState<BrandApp>('cliente'),[asset,setAsset]=useState<BrandAsset>('exterior'),[rows,setRows]=useState<BrandEntry[]>([]),[ready,setReady]=useState(false);
 const [file,setFile]=useState<File|null>(null),[preview,setPreview]=useState(''),[background,setBackground]=useState('#101010'),[authorization,setAuthorization]=useState(''),[confirm,setConfirm]=useState(false),[busy,setBusy]=useState(false),[status,setStatus]=useState('');
 const running=useRef(false);
 const current=rows.find(x=>x.asset_key===asset);
 useEffect(()=>{let active=true;setReady(false);setRows([]);setFile(null);setConfirm(false);void api.list(app).then(x=>{if(active){setRows(x);setReady(true)}}).catch(()=>{if(active)setStatus('Catálogo no confirmado. No publiques.');});return()=>{active=false};},[api,app]);
 useEffect(()=>{if(!file){setPreview('');return;}const url=URL.createObjectURL(file);setPreview(url);return()=>URL.revokeObjectURL(url)},[file]);
 async function choose(f:File|null){setConfirm(false);setFile(null);if(!f)return;try{await validateBrandFile(f,asset);setFile(f);setStatus('Imagen preparada localmente; todavía no se ha subido.');}catch(e){setStatus(String(e instanceof Error?e.message:'Imagen no válida'));}}
 async function publish(){
  if(running.current||!ready||!file||!confirm||authorization.trim().length<5)return;
  running.current=true;setBusy(true);setStatus('');
  try{const result=await api.publish({app,asset,file,revision:current?.revision??0,background,authorization});
   setRows(r=>[...r.filter(x=>x.asset_key!==asset),result]);setFile(null);setConfirm(false);setStatus('Publicado y comprobado · revisión '+result.revision+'.');
  }catch(e){setReady(false);setConfirm(false);setStatus(String(e instanceof Error?e.message:'Publicación no confirmada')+'. Recarga la consola y consulta antes de repetir.');}
  finally{running.current=false;setBusy(false)}
 }
 return <section className="operator-panel" aria-label="Identidad visual autorizada"><h2>Identidad visual · Cliente y Conductor</h2><p>Solo PNG original. No cambia tarifas, usuarios ni carreras. El icono Android se incorpora en la próxima compilación.</p>
 <div className="operator-grid"><label>Aplicación<select disabled={busy} value={app} onChange={e=>{setApp(e.target.value as BrandApp);setAsset('exterior');setFile(null);setConfirm(false);setStatus('')}}><option value="cliente">TukTuk Cliente</option><option value="conductor">TukTuk Conductor</option></select></label><label>Recurso<select disabled={busy} value={asset} onChange={e=>{setAsset(e.target.value as BrandAsset);setFile(null);setConfirm(false)}}>{brandAssets(app).map(x=><option key={x} value={x}>{labels[x]}</option>)}</select></label></div>
 <p>Revisión actual: {ready?current?.revision??0:'consultando'}</p>{current&&<img src={current.url} alt="Recurso actualmente publicado" style={{maxWidth:'180px',maxHeight:'120px',objectFit:'contain'}}/>}
 <label>PNG original<input type="file" accept="image/png" disabled={busy||!ready} onChange={e=>{const f=e.target.files?.[0]??null;e.target.value='';void choose(f)}}/></label>
 {preview&&<><img src={preview} alt="Vista previa del PNG original" style={{maxWidth:'220px',maxHeight:'180px',objectFit:'contain'}}/>{asset==='exterior'&&<label>Fondo de variantes<input type="color" disabled={busy} value={background} onChange={e=>{setBackground(e.target.value);setConfirm(false)}}/></label>}<label>Referencia de autorización de Alejandro<input value={authorization} maxLength={240} disabled={busy} onChange={e=>{setAuthorization(e.target.value);setConfirm(false)}}/></label><label className="operator-check"><input type="checkbox" disabled={busy} checked={confirm} onChange={e=>setConfirm(e.target.checked)}/>Confirmo aplicación, recurso, imagen y revisión; publicar una sola vez.</label><button disabled={busy||!ready||!confirm||authorization.trim().length<5} onClick={()=>void publish()}>{busy?'Publicando…':'Publicar identidad visual'}</button><button disabled={busy} onClick={()=>{setFile(null);setConfirm(false)}}>Descartar</button></>}
 {status&&<p role="status">{status}</p>}</section>;
}
