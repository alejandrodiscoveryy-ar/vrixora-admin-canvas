const { PGlite } = await import(process.env.PGLITE_MODULE || '@electric-sql/pglite');
import { readFileSync } from 'node:fs';
const db=new PGlite();
const root=new URL('../../../',import.meta.url).pathname;
const src=readFileSync(root+'verification/marketplace_comfort_review_draft_fixture.sql','utf8');
await db.exec(src.split('\\ir')[0].replace(/^\\set[^\n]*\n/,''));
await db.exec(readFileSync(root+'migrations/20261226224000_marketplace_comfort_review_draft.sql','utf8'));
await db.exec(`
ALTER TABLE public.vehicle_categories ADD name text,ADD sort_order integer;
ALTER TABLE public.driver_vehicle_assignments ADD accepting_jobs boolean DEFAULT true,ADD is_available boolean DEFAULT true;
ALTER TABLE public.marketplace_pricing_tariffs ADD id uuid DEFAULT gen_random_uuid(), ADD version text,ADD status text,ADD currency text, ADD minimum_price_usd numeric,ADD per_km_price_usd numeric, ADD per_extra_passenger_price_usd numeric, ADD per_stop_price_usd numeric,ADD effective_from timestamptz,ADD effective_to timestamptz,ADD metadata jsonb,ADD created_by uuid,ADD updated_by uuid,ADD updated_at timestamptz;
CREATE TABLE public.project_marketplace_pricing_settings(project_id uuid,engine_enabled boolean,base_currency text,charge_currency text,max_dynamic_adjustment_ratio numeric);
CREATE TABLE public.service_types(project_id uuid,code text,active boolean);
CREATE TABLE public.service_requests(project_id uuid,id uuid,vehicle_category_code text,service_code text,scheduled_for timestamptz,passenger_count integer);
CREATE TABLE public.jobs(project_id uuid,id uuid,service_request_id uuid,pricing_vehicle_category_code text,service_code text,status text,is_test boolean,test_deleted_at timestamptz,expires_at timestamptz,pricing_tariff_id uuid,assigned_driver_user_id uuid,assigned_vehicle_id text);
CREATE TABLE public.job_assignments(project_id uuid,job_id uuid,driver_user_id uuid,vehicle_id text);
CREATE TABLE public.marketplace_pricing_adjustments(project_id uuid,id uuid default gen_random_uuid(),code text,version integer,name text,rule_kind text,status text,service_code text,vehicle_category_codes text[],adjustment_type text,adjustment_value numeric,priority integer,stack_group text,weekdays integer[],local_time_start time,local_time_end time,effective_from timestamptz,effective_to timestamptz,condition_config jsonb,created_by uuid,updated_by uuid);
CREATE TABLE app_private.marketplace_passenger_distance_curve_settings(project_id uuid,vehicle_category_code text,enabled boolean,start_km numeric,peak_km numeric,end_km numeric,discount_usd_per_km numeric,updated_at timestamptz);
ALTER TABLE app_private.marketplace_passenger_distance_curve_settings ADD CONSTRAINT marketplace_passenger_distance_curv_vehicle_category_code_check CHECK (vehicle_category_code = ANY (ARRAY['motorcycle'::text,'tricycle'::text,'light_car'::text]));
`);
await db.exec(readFileSync(new URL('./foundation-review.sql',import.meta.url),'utf8'));

const expectedCert=readFileSync(root+'migrations/20261226234000_marketplace_comfort_runtime_certification.sql','utf8');
const runtime=readFileSync(root+'migrations/20261226233100_marketplace_comfort_runtime_dark.sql','utf8');
const funcs=[...runtime.matchAll(/CREATE(?: OR REPLACE)? FUNCTION (\w+)\.(\w+)\s*\([\s\S]*?\)\s+RETURNS[\s\S]*?\bAS\s*(\$[A-Za-z_]*\$)([\s\S]*?)\3\s*;/gi)];
if(funcs.length!==45)throw Error('runtime function count drift');
await db.exec(`
-- Install actual runtime function bodies against disposable schema. Untested
-- noncalled dependencies remain explicit placeholders; only the certification
-- preflight, guard and dark catalogue are actually invoked in this fixture.
CREATE FUNCTION public.list_marketplace_published_modalities(text) RETURNS TABLE(service_code text,vehicle_category_code text) LANGUAGE sql AS $$ SELECT 'passenger'::text,c.code FROM public.vehicle_categories c WHERE c.active AND c.code='light_car' $$;
SET check_function_bodies=false;
`);
for(const f of funcs)await db.exec(f[0].replace(/^CREATE FUNCTION/i,'CREATE OR REPLACE FUNCTION'));
await db.exec('SET check_function_bodies=true');
const actual=(await db.query("SELECT md5(pg_get_functiondef('app_private.marketplace_comfort_runtime_certified()'::regprocedure)) AS hash")).rows[0].hash;
if(actual!=='679d71d8e994f03539f7fc8de3cf94ce')throw Error('baseline cert fingerprint drift '+actual);
const p='00000000-0000-4000-8000-000000000001';
async function expectRefusal(reason) {
 let failed=false;
 try {await db.exec(expectedCert)} catch(e){if(e.message!==reason)throw e;failed=true;} finally {await db.exec('ROLLBACK');}
 if(!failed)throw Error('certificate should refuse '+reason);
 if((await db.query("SELECT app_private.marketplace_comfort_runtime_certified() AS flag")).rows[0].flag!==false)throw Error('certificate not false after refusal');
 console.log('PASS fail-closed',reason);
}
await db.query("UPDATE app_private.marketplace_comfort_runtime_policy SET enabled=true WHERE project_id=$1",[p]);
await expectRefusal('COMFORT_CERTIFICATE_GATE_NOT_DARK');
await db.query("UPDATE app_private.marketplace_comfort_runtime_policy SET enabled=false WHERE project_id=$1",[p]);
const helper=funcs.find(f=>f[1]==='app_private'&&f[2]==='marketplace_comfort_job_is_comfort');
await db.exec("CREATE OR REPLACE FUNCTION app_private.marketplace_comfort_job_is_comfort(p_project uuid,p_job uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$ SELECT false $$;");
await expectRefusal('COMFORT_CERTIFICATE_RUNTIME_DRIFT');
await db.exec(helper[0].replace(/^CREATE FUNCTION/i,'CREATE OR REPLACE FUNCTION'));
await db.exec(expectedCert);
const check=(await db.query("SELECT app_private.marketplace_comfort_runtime_certified() AS certified, app_private.marketplace_comfort_enabled($1) AS enabled,(SELECT count(*) FROM public.marketplace_pricing_tariffs WHERE vehicle_category_code='comfort') AS tariffs,(SELECT count(*) FROM public.list_marketplace_published_modalities_v2('tuktuk-control') WHERE vehicle_category_code='comfort') AS visible",[p])).rows[0];
if(check.certified!==true||check.enabled!==false||Number(check.tariffs)!==0||Number(check.visible)!==0)throw Error('certificate appeared to activate service');
console.log('PASS exact certificate flips certification only; gate, tariff and catalogue remain dark');
await db.close();
