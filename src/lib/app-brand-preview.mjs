// Only a verified uniform opaque corner color is reported, never a guessed default.
export function uniformOpaqueColor(samples){
 if(samples.length!==4||samples.some(p=>p.length!==4||p[3]!==255||p.some(v=>!Number.isInteger(v)||v<0||v>255)))return null;
 const first=samples[0];if(samples.some(p=>p.slice(0,3).some((v,i)=>v!==first[i])))return null;
 return '#'+first.slice(0,3).map(x=>x.toString(16).padStart(2,'0')).join('');
}
export function transparentArtwork(data){
 let transparent=false,visible=false;for(let i=3;i<data.length;i+=4){if(data[i]===0)transparent=true;if(data[i]>0)visible=true;if(transparent&&visible)return true;}return false;
}
function load(src,cors=false){return new Promise((resolve,reject)=>{const img=new Image();if(cors)img.crossOrigin='anonymous';img.onload=()=>resolve(img);img.onerror=()=>reject(new Error('Imagen no disponible'));img.src=src;});}
export async function readPublishedOpaqueBackground(url){
 try{
  const u=new URL(url);
  if(u.origin!=='https://vvxvnywzgtqhlaqpxyqh.supabase.co'||!/^\/storage\/v1\/object\/public\/project-branding\/[0-9a-f-]{36}\/favicon-[0-9a-f-]{36}\/maskable-192\.png$/i.test(u.pathname)||u.search||u.hash)return null;
  const img=await load(u.href,true);if(img.naturalWidth!==192||img.naturalHeight!==192)return null;
  const canvas=document.createElement('canvas');canvas.width=192;canvas.height=192;const ctx=canvas.getContext('2d',{willReadFrequently:true});if(!ctx)return null;ctx.drawImage(img,0,0);
  return uniformOpaqueColor([[0,0],[191,0],[0,191],[191,191]].map(([x,y])=>Array.from(ctx.getImageData(x,y,1,1).data)));
 }catch{return null;}
}
export async function requireTransparentArtwork(file){
 const url=URL.createObjectURL(file);
 try{const img=await load(url);if(img.naturalWidth<1||img.naturalHeight<1||img.naturalWidth>2048||img.naturalHeight>2048)throw Error('Dimensiones inválidas.');
  const canvas=document.createElement('canvas');canvas.width=img.naturalWidth;canvas.height=img.naturalHeight;const ctx=canvas.getContext('2d',{willReadFrequently:true});if(!ctx)throw Error('No se pudo verificar transparencia.');ctx.drawImage(img,0,0);
  if(!transparentArtwork(ctx.getImageData(0,0,canvas.width,canvas.height).data))throw Error('El logo, arranque o mascota debe tener fondo transparente y arte visible.');
 }finally{URL.revokeObjectURL(url);}
}
