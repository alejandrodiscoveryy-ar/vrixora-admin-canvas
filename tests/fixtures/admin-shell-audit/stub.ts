const now=new Date().toISOString(),version={version:'1.47',updated_at:now,published_at:now};
const metrics={database_bytes:190000000,cron_history_bytes:9200000,client_connections:37,max_connections:60,active_queries:5,blocked_queries:0,active_cron:6,cron_completed_sample:12,cron_failed_sample:0};
const health={server_time:now,snapshot:{sampled_at:now,...metrics,essential_cron:[{name:'fixture_cron',enabled:true,last_success:now,allowed_minutes:15}]},incidents:[{id:1,code:'fixture',severity:'warning',detail:'Alerta preventiva de prueba',opened_at:now,last_seen_at:now,resolved_at:null,acknowledged_at:null}],history:[{at:now,...metrics}],provider:{sampled_at:now,http_status:200,cpu_pct:12,ram_pct:39,swap_pct:42,disk_busy_pct:8},provider_history:[]};
const rpc=(name:string,params:Record<string,unknown>={})=>{
 let data:unknown=null,error:unknown=null;
 if(name==='admin_can_read_tuktuk_manual_v1')data=true;
 else if(name==='admin_get_system_health_v5')data=health;
 else if(name==='admin_get_agency_vitality_v1')data={from:params.target_from,to:params.target_to,computed_at:now,control:{registered:20,previous_registered:10,only_control:6,started:12,activated:8,first_ride:3},clients:{total:30,new:8,previous_new:10,served:4,recurrent:2},rides:{requested:20,completed:1,settled:1,cancelled:8,unassigned:0,previous_completed:10},finance:{cup:3200,usd:0,eur:0,other:0},operation:{profiles_total:110,profiles_active:100,incidents_open:0,topups_pending:5}};
 else if(name==='admin_list_tuktuk_manuals_v2')data=['administracion','cliente','conductor'].map(manual_key=>({manual_key,versions:[version]}));
 else if(name==='admin_get_tuktuk_manual_v2')data={manual_key:params.target_manual_key,version:'1.47',updated_at:now,markdown:'# Manual de prueba\n## Procedimiento transversal de WhatsApp\nEste registro es sintético y no modifica los datos reales.\n## Operaciones\nProceso de ejemplo.'};
 else error={message:'RPC not in read-only fixture allowlist'};
 const p=Promise.resolve({data,error});return Object.assign(p,{abortSignal:()=>p});
};
export const isSupabaseConfigured=true;export const getSupabaseClient=()=>({rpc});
export const supabaseServices={licenses:{listClients:async()=>[{registeredAt:now}]},marketplace:{overview:async()=>({pendingTopups:5,jobsIncidentOpen:2,driversSuspended:3,driversActive:9,driversTotal:15,jobsActive:2}),listJobs:async()=>({rows:[]}),listDrivers:async()=>({rows:[]})}};
