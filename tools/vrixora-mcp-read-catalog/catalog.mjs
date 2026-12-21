import {quoteTool,readQuote} from './quote.mjs';

const UUID=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const radarTool={
  name:'diagnosticar_radar_carrera',
  description:'Consulta el diagnóstico y los conteos registrados del radar. Despacho no equivale a entrega.',
  inputSchema:{type:'object',properties:{carrera_id:{type:'string',format:'uuid'}},required:['carrera_id'],additionalProperties:false},
  annotations:quoteTool.annotations,
};
const statistics=['destinatarios','avisos_registrados','despachados','con_error','pendientes','abiertos','estado_desconocido','simulados'];
const number=(x)=>Number.isSafeInteger(x)&&x>=0?x:null;
const allowed=(p,s)=>typeof p?.accountId==='string' && !!p.accountId &&
  typeof p.projectId==='string' && UUID.test(p.projectId) &&
  Array.isArray(p.scopes) && p.scopes.includes(s);

// Trusted server inputs only: resolve principal per request and give each adapter
// a reader restricted to that authenticated user's existing upstream privileges.
// readRadar is the callable reader from the existing pilot, not its local stdio server.
export function makeReadCatalog({readPending,readRadar}){
  return {
    list(principal){
      return structuredClone([
        ...(typeof readPending==='function'&&allowed(principal,'asistencia.read')?[quoteTool]:[]),
        ...(typeof readRadar==='function'&&allowed(principal,'radar.read')?[radarTool]:[]),
      ]);
    },
    async call({name,args,principal}){
      if(name===quoteTool.name){
        if(typeof readPending!=='function'||!allowed(principal,'asistencia.read'))return {result:'forbidden'};
        return readQuote({args,principal,readPending});
      }
      if(name!==radarTool.name)return {result:'unknown_tool'};
      if(typeof readRadar!=='function'||!allowed(principal,'radar.read'))return {result:'forbidden'};
      if(!args||Object.keys(args).length!==1||typeof args.carrera_id!=='string'||!UUID.test(args.carrera_id))return {result:'invalid_trip'};
      const trip=args.carrera_id.toLowerCase();
      try{
        const data=await readRadar({proyecto_id:principal.projectId,carrera_id:trip});
        if(data?.carrera_id!==trip||!['usado','no_usado','sin_registro'].includes(data.radar?.estado))return {result:'unavailable'};
        const code=data.resultado_ultima_evaluacion?.codigo;
        return {result:'found',carrera_id:trip,
          radar:data.radar.estado,
          evaluaciones:number(data.radar.evaluaciones_registradas),
          ofertas_encoladas:number(data.radar.ofertas_encoladas_segun_radar),
          resultado:['enqueued','already_enqueued','not_yet_eligible','no_eligible_candidates'].includes(code)?code:null,
          avisos:Object.fromEntries(statistics.map(k=>[k,number(data.avisos?.[k])])),
          nota:'El despacho no confirma recepción en el teléfono.',
        };
      }catch{return {result:'unavailable'};}
    },
  };
}
