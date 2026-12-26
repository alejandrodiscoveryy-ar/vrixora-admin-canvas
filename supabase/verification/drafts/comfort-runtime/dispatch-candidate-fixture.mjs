const {PGlite}=await import(process.env.PGLITE_MODULE||'@electric-sql/pglite');
import {readFileSync} from 'node:fs';
const db=new PGlite();
const src=readFileSync(new URL('./runtime-review.sql',import.meta.url),'utf8');
const baseline=readFileSync(new URL('../../../migrations/20261007153827_marketplace_progressive_dispatch_engine.sql',import.meta.url),'utf8');
const get=(s,n,tag)=>s.match(new RegExp('CREATE (?:OR REPLACE )?FUNCTION app_private\\.'+n+'\\s*\\([\\s\\S]*?'+tag+'\\s*;', 'i'))?.[0];
await db.exec(`
CREATE SCHEMA app_private;
CREATE TABLE app_private.marketplace_comfort_runtime_policy(project_id uuid);
CREATE TABLE public.jobs(project_id uuid,id uuid,service_request_id uuid,pricing_vehicle_category_code text,service_code text,status text,is_test boolean,test_deleted_at timestamptz,expires_at timestamptz,published_at timestamptz,created_at timestamptz);
CREATE TABLE public.service_requests(project_id uuid,id uuid,vehicle_category_code text,service_code text,scheduled_for timestamptz,passenger_count integer);
CREATE TABLE public.project_marketplace_dispatch_settings(project_id uuid,updated_at timestamptz);
CREATE TABLE public.marketplace_job_radar_trace(project_id uuid,job_id uuid,acceleration_published_at timestamptz,acceleration_settings_updated_at timestamptz,acceleration_seconds integer);
CREATE TABLE app_private.marketplace_driver_promo_attribution(project_id uuid,job_id uuid,driver_user_id uuid,phase text,priority_until timestamptz,source_code text);
CREATE TABLE app_private.marketplace_driver_promo_settings(project_id uuid,profiles_enabled boolean,priority_enabled boolean);
CREATE TABLE app_private.fixture_candidate(driver_id uuid,approved boolean,allowed boolean,eligible_from timestamptz,retry_excluded boolean);
CREATE FUNCTION app_private.marketplace_comfort_enabled(uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT true $$;
CREATE FUNCTION app_private.marketplace_comfort_driver_vehicle_eligible(uuid,uuid,text,integer) RETURNS boolean LANGUAGE sql AS $$ SELECT approved FROM app_private.fixture_candidate WHERE driver_id=$2 $$;
CREATE FUNCTION app_private.marketplace_retry_excludes_driver(uuid,uuid,uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT retry_excluded FROM app_private.fixture_candidate WHERE driver_id=$3 $$;
CREATE FUNCTION app_private.marketplace_promo_preferred_eligible(uuid,uuid,text) RETURNS boolean LANGUAGE sql AS $$ SELECT true $$;
CREATE FUNCTION app_private.marketplace_promo_base_candidate_state(uuid,uuid,text,uuid)
RETURNS TABLE(policy_enabled boolean,allowed boolean,distance_km numeric,radius_stage integer,radius_limit_km numeric,rating_average numeric,rating_count bigint,rating_preferred boolean,eligible_from timestamptz,rating_score numeric,tie_breaker text)
LANGUAGE sql AS $$ SELECT true, c.allowed, 1::numeric,1,2::numeric,5::numeric,3::bigint,false,c.eligible_from,5::numeric,'fixture' FROM app_private.fixture_candidate c WHERE c.driver_id=$2 $$;
`);
for(const n of ['marketplace_comfort_job_is_comfort','marketplace_comfort_job_eligible']) {
 const sql=get(src,n,'\\$\\$'); if(!sql)throw new Error(n); await db.exec(sql);
}
const wrapper=get(src,'marketplace_dispatch_candidate_state','\\$function\\$');
const policy=get(baseline,'marketplace_dispatch_policy_allows','\\$function\\$');
if(!wrapper||!policy)throw new Error('missing actual functions');
await db.exec(wrapper); await db.exec(policy);
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const p=id(1), other=id(2), job=id(20), std=id(21), malformed=id(22), otherJob=id(23);
await db.exec(`
INSERT INTO app_private.marketplace_comfort_runtime_policy VALUES ('${p}');
INSERT INTO app_private.fixture_candidate VALUES ('${id(10)}',true,true,now(),false),('${id(11)}',false,true,now(),false),('${id(12)}',true,false,now()+interval '1 hour',false),('${id(13)}',true,true,now(),true);
INSERT INTO public.service_requests VALUES ('${p}','${id(30)}','comfort','passenger',null,1),('${p}','${id(31)}','light_car','passenger',null,1),('${other}','${id(32)}','comfort','passenger',null,1);
INSERT INTO public.jobs VALUES
('${p}','${job}','${id(30)}','comfort','passenger','published',false,null,null,now()-interval '1 minute',now()-interval '1 minute'),
('${p}','${std}','${id(31)}','light_car','passenger','published',false,null,null,now()-interval '1 minute',now()-interval '1 minute'),
('${p}','${malformed}','${id(31)}','comfort','passenger','published',false,null,null,now()-interval '1 minute',now()-interval '1 minute'),
('${other}','${otherJob}','${id(32)}','comfort','passenger','published',false,null,null,now()-interval '1 minute',now()-interval '1 minute');
`);
for (const [name,project,j,d,allowed,nullTime] of [
 ['approved Confort',p,job,10,true,false],['unapproved Confort',p,job,11,false,true],['approved but outside window',p,job,12,false,false],['approved but retry excluded',p,job,13,false,false],['ordinary Auto unapproved Confort',p,std,11,true,false],['ordinary Auto outside window',p,std,12,false,false],['malformed alias',p,malformed,10,false,true],['other project unchanged',other,otherJob,11,true,false]]) {
 const args="'"+[project,id(d),'vehicle',j].join("','")+"'";
 const {rows:[r]}=await db.query('SELECT allowed,eligible_from IS NULL AS null_time,app_private.marketplace_dispatch_policy_allows('+args+') AS policy FROM app_private.marketplace_dispatch_candidate_state('+args+')');
 if(r.allowed!==allowed||r.null_time!==nullTime||r.policy!==allowed)throw new Error(name+': '+JSON.stringify(r));
 console.log('PASS '+name);
}
await db.close();console.log('PASS 8/8 actual candidate wrapper+policy, actual Confort helpers; synthetic base candidate, approval/retry/promo inputs');
