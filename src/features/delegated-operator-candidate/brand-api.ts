import type {SupabaseClient} from '@supabase/supabase-js';
import {PROJECT_ID} from './console-model.mjs';
import {requireTransparentArtwork} from '../../lib/app-brand-preview.mjs';
import {readImageDimensions} from '../../lib/image-file';
import {generateProjectIconVariants,PROJECT_ICON_VARIANT_NAMES} from '../../lib/project-icon-variants';
export const BRAND_ACTION='brand-cliente-conductor';
export const BRAND_LABEL='Identidad visual · Cliente y Conductor';
export type BrandApp='cliente'|'conductor';
export type BrandAsset='exterior'|'logo'|'startup'|'mascot';
export type BrandEntry={asset_key:BrandAsset;object_path:string;revision:number;url:string};
export type BrandDraft={app:BrandApp;asset:BrandAsset;file:File;revision:number;background:string;authorization:string};
export interface BrandAPI{list(app:BrandApp):Promise<BrandEntry[]>;publish(draft:BrandDraft):Promise<BrandEntry>}
export const brandAssets=(app:BrandApp):BrandAsset[]=>app==='cliente'?['exterior','logo','startup']:app==='conductor'?['exterior','logo','startup','mascot']:[];
const pathOK=(p:string,asset:BrandAsset)=>new RegExp('^'+PROJECT_ID+'/'+(asset==='exterior'?'favicon-':'logo-')+'[0-9a-f-]{36}\\.'+(asset==='exterior'?'png':'(?:png|webp)')+'$','i').test(p);
export async function validateBrandFile(file:File,asset:BrandAsset){
 if(file.type!=='image/png'||file.size<1||file.size>2097152)throw Error('Usa PNG original de hasta 2 MB.');
 const bytes=new Uint8Array(await file.slice(0,8).arrayBuffer());if(bytes.join(',')!=='137,80,78,71,13,10,26,10')throw Error('PNG inválido.');
 const {width,height}=await readImageDimensions(file);
 if(width<128||height<128||width>2048||height>2048||asset==='exterior'&&(width!==1024||height!==1024)||asset==='logo'&&(width/height<2||width/height>3))throw Error('Dimensiones no válidas. Exterior 1024 × 1024; logo horizontal 2:1 a 3:1; resto 128–2048 px.');
 if(asset!=='exterior')await requireTransparentArtwork(file);
}
export function createBrandAPI(client:SupabaseClient,actor:string):BrandAPI{
 const bucket=client.storage.from('project-branding');
 async function verify(){
  const {data:user,error}=await client.auth.getUser();if(error||user.user?.id!==actor)throw Error('SESIÓN_NO_VERIFICADA');
  const {data:s,error:e}=await client.rpc('vrixora_delegated_console_status_v1',{p_project:PROJECT_ID});if(e||s?.enabled!==true||!Array.isArray(s.actions)||!s.actions.includes(BRAND_ACTION))throw Error('PERMISO_NO_VIGENTE');
 }
 async function list(app:BrandApp):Promise<BrandEntry[]>{
  if(!brandAssets(app).length)throw Error('APP_NO_AUTORIZADA');await verify();
  const {data,error}=await client.rpc('get_public_app_brand_assets_v1',{target_project_id:PROJECT_ID,target_app_key:app});
  if(error||!Array.isArray(data))throw Error('CATÁLOGO_NO_CONFIRMADO');
  return data.filter((x:any)=>brandAssets(app).includes(x.asset_key)).map((x:any)=>{
   if(typeof x.object_path!=='string'||!pathOK(x.object_path,x.asset_key)||!Number.isSafeInteger(Number(x.revision))||Number(x.revision)<1)throw Error('RECURSO_NO_CONFIRMADO');
   return {asset_key:x.asset_key,object_path:x.object_path,revision:Number(x.revision),url:bucket.getPublicUrl(x.object_path).data.publicUrl};
  });
 }
 return {list,async publish(d){
  if(!brandAssets(d.app).includes(d.asset)||!Number.isSafeInteger(d.revision)||d.revision<0||d.authorization.trim().length<5||d.authorization.trim().length>240||!/^#[0-9a-f]{6}$/i.test(d.background))throw Error('DATOS_NO_VÁLIDOS');
  await validateBrandFile(d.file,d.asset);const variants=d.asset==='exterior'?await generateProjectIconVariants(d.file,d.background):[];
  if(d.asset==='exterior'&&(variants.length!==PROJECT_ICON_VARIANT_NAMES.length||new Set(variants.map(v=>v.name)).size!==PROJECT_ICON_VARIANT_NAMES.length||variants.some(v=>!PROJECT_ICON_VARIANT_NAMES.includes(v.name as any)||v.blob.type!=='image/png'||v.blob.size<1||v.blob.size>2097152)))throw Error('VARIANTES_NO_VÁLIDAS');
  const current=(await list(d.app)).find(x=>x.asset_key===d.asset);if((current?.revision??0)!==d.revision)throw Error('REVISIÓN_CAMBIÓ');
  const {data:path,error}=await client.rpc('vrixora_prepare_brand_upload_v1',{p_project:PROJECT_ID,p_app:d.app,p_asset:d.asset,p_format:'png',p_expected:d.revision,p_authorization:d.authorization.trim()});
  if(error||typeof path!=='string'||!pathOK(path,d.asset))throw Error('TICKET_NO_CONFIRMADO');
  async function upload(name:string,blob:Blob){const {error}=await bucket.upload(name,blob,{contentType:'image/png',upsert:false,cacheControl:'31536000'});if(error)throw Error('CARGA_NO_CONFIRMADA');}
  await upload(path,d.file);for(const v of variants)await upload(path.replace(/\.png$/,'')+'/'+v.name,v.blob);
  await verify();
  const {data:rev,error:publishError}=await client.rpc('admin_save_app_brand_asset_v1',{target_project_id:PROJECT_ID,target_app_key:d.app,target_asset_key:d.asset,target_object_path:path,expected_revision:d.revision});
  if(publishError||Number(rev)!==d.revision+1)throw Error('PUBLICACIÓN_NO_CONFIRMADA; consulta catálogo antes de repetir');
  const after=(await list(d.app)).find(x=>x.asset_key===d.asset);if(!after||after.object_path!==path||after.revision!==Number(rev))throw Error('PUBLICACIÓN_NO_CONFIRMADA; consulta catálogo antes de repetir');
  return after;
 }};
}
