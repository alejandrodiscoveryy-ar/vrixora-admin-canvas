/** Public basemap contract. Bounds are an approved public geographic frame,
 * never a recipient address, private GPS point, or private route payload. */
export const COMPANY_APPROVED_MAP_STYLE="alejandrodiscoveryy/cmuxhqa9v00ez01rwegq7703v";
export type CompanyMapBounds={minX:number;maxX:number;minY:number;maxY:number};
export type CompanyMapPoint={lon:number;lat:number};
export type CompanyMapProjector=(point:CompanyMapPoint)=>[number,number];
export type CompanyApprovedMapConfig={accessToken:string;mapStyle:string};
export function approvedCompanyBasemapConfig(config:CompanyApprovedMapConfig|null|undefined){
 if(!config||typeof config.accessToken!=="string"||!/^pk\.[A-Za-z0-9._-]+$/.test(config.accessToken))return null;
 const style=typeof config.mapStyle==="string"?config.mapStyle.replace(/^mapbox:\/\/styles\//,""):"";
 return style===COMPANY_APPROVED_MAP_STYLE?{accessToken:config.accessToken,style:"mapbox://styles/"+COMPANY_APPROVED_MAP_STYLE}:null;
}
export function validCompanyMapBounds(b:CompanyMapBounds){
 return [b.minX,b.maxX,b.minY,b.maxY].every(Number.isFinite)&&b.minX>=-180&&b.maxX<=180&&b.minY>=-85&&b.maxY<=85&&b.minX<b.maxX&&b.minY<b.maxY;
}
/** Outward public grid; never clip the supplied extent. */
export function coarsenCompanyMapBounds(b:CompanyMapBounds):CompanyMapBounds{
 const cells=200;
 return {minX:Math.max(-180,Math.floor(b.minX*cells)/cells),maxX:Math.min(180,Math.ceil(b.maxX*cells)/cells),minY:Math.max(-85,Math.floor(b.minY*cells)/cells),maxY:Math.min(85,Math.ceil(b.maxY*cells)/cells)};
}
/** Convert CSS pixel coordinates to a viewBox with default xMidYMid meet. */
export function companyMapViewBoxPoint(x:number,y:number,cssWidth:number,cssHeight:number,width:number,height:number):[number,number]{
 const scale=Math.min(cssWidth/width,cssHeight/height);
 return [(x-(cssWidth-width*scale)/2)/scale,(y-(cssHeight-height*scale)/2)/scale];
}
const RESOURCE_TYPES=new Set(["Style","Source","Tile","Glyphs","SpriteImage","SpriteJSON","Iconset"]);
/** No arbitrary third-party sources, remote geocoding or routing APIs. */
export function companyBasemapResourceAllowed(url:string,type:unknown){
 if(!RESOURCE_TYPES.has(String(type)))return false;
 try{
  const u=new URL(url);
  if(u.protocol!=="https:"||u.port||u.username||u.password)return false;
  const host=u.hostname==="api.mapbox.com"||u.hostname==="tiles.mapbox.com"||/^[a-d]\.tiles\.mapbox\.com$/.test(u.hostname);
  if(!host)return false;
  // Mapbox GL 3.32 Studio imports fetch the iconset protobuf separately.
  if(type==="Iconset")return /^\/styles\/v1\/[A-Za-z0-9_-]+\/[A-Za-z0-9_-]+\/iconset\.pbf$/.test(u.pathname);
  // The SDK normalizes standard raster and raster-array tile requests to these tile-only prefixes.
  if(type==="Tile"&&/^\/(raster|rasterarrays)\/v1\//.test(u.pathname))return true;
  return /^\/(styles|fonts)\/v1\//.test(u.pathname)||/^\/v4\//.test(u.pathname)||/^\/tiles\/v4\//.test(u.pathname);
 }catch{return false}
}
