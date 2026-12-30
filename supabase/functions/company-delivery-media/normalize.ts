import { Buffer } from "node:buffer";
// @deno-types="npm:@types/pngjs@6.0.5"
import { PNG } from "npm:pngjs@7.0.0";
import jpeg from "npm:jpeg-js@0.4.4";
import type {Kind,NormalizedImage} from "./handler.ts";
const MAX=12_000_000;
function dimensions(width:number,height:number) {
 if(!Number.isSafeInteger(width)||!Number.isSafeInteger(height)||width<16||height<16||width>4096||height>4096||width*height>MAX)throw Error("IMAGE_SIZE");
}
function jpegSize(b:Uint8Array) {
 if(b.length<16||b[0]!==255||b[1]!==216)throw Error("JPEG");
 let p=2;
 while(p+4<b.length) {
  if(b[p++]!==255)throw Error("JPEG");
  while(b[p]===255)p++;
  const code=b[p++]; if(code===0xd9||code===0xda)break;
  if(p+2>b.length)throw Error("JPEG");
  const n=b[p]*256+b[p+1]; if(n<2||p+n>b.length)throw Error("JPEG");
  if([0xc0,0xc1,0xc2].includes(code)) {
    if(n<8)throw Error("JPEG");
    return {width:b[p+5]*256+b[p+6],height:b[p+3]*256+b[p+4]};
  }
  p+=n;
 }
 throw Error("JPEG");
}
export function normalizeImage(kind:Kind,bytes:Uint8Array):NormalizedImage {
 if(kind==="signature") {
   if(bytes.length<33||bytes.length>1048576||!([137,80,78,71,13,10,26,10].every((v,i)=>bytes[i]===v)))throw Error("PNG");
   const h=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength);dimensions(h.getUint32(16),h.getUint32(20));
   if(bytes[12]!==73||bytes[13]!==72||bytes[14]!==68||bytes[15]!==82)throw Error("PNG");
   // Reject APNG/malformed chunk spans before decoding. Input only RGBA/RGB/grayscale etc supported by PNG decoder.
   let p=8,ended=false;
   while(p+12<=bytes.length){const len=h.getUint32(p),name=String.fromCharCode(...bytes.subarray(p+4,p+8));if(len>bytes.length-p-12||["acTL","fcTL","fdAT"].includes(name))throw Error("PNG");p+=12+len;if(name==="IEND"){ended=true;break}}
   if(!ended||p!==bytes.length)throw Error("PNG");
   const image=PNG.sync.read(Buffer.from(bytes),{checkCRC:true});dimensions(image.width,image.height);
   let inkPixels=0;
   for(let i=0;i<image.data.length;i+=4) {
     const alpha=image.data[i+3]/255;
     for(let j=0;j<3;j++)image.data[i+j]=Math.round(image.data[i+j]*alpha+255*(1-alpha));
     image.data[i+3]=255;
     if(Math.min(image.data[i],image.data[i+1],image.data[i+2])<180)inkPixels++;
   }
   if(inkPixels<12||inkPixels>image.width*image.height*.75)throw Error("SIGNATURE_BLANK");
   const out=PNG.sync.write({width:image.width,height:image.height,data:image.data} as PNG,{colorType:6});
   return {bytes:Uint8Array.from(out),mime:"image/png",width:image.width,height:image.height,inkPixels,metadataStripped:true};
 }
 if(bytes.length<16||bytes.length>5242880||bytes.at(-2)!==255||bytes.at(-1)!==217)throw Error("JPEG");
 const size=jpegSize(bytes);dimensions(size.width,size.height);
 const image=jpeg.decode(bytes,{useTArray:true,formatAsRGBA:true,maxResolutionInMP:12,maxMemoryUsageInMB:96,tolerantDecoding:false});
 dimensions(image.width,image.height);if(image.width!==size.width||image.height!==size.height)throw Error("JPEG");
 const out=jpeg.encode({data:Buffer.from(image.data),width:image.width,height:image.height},80).data;
 return {bytes:Uint8Array.from(out),mime:"image/jpeg",width:image.width,height:image.height,inkPixels:0,metadataStripped:true};
}
