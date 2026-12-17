import { PGlite } from "@electric-sql/pglite";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
const s=(p)=>readFileSync(p,"utf8");
const db=new PGlite();
const base="supabase/migrations/";
const finance=s(base+"20261114215438_marketplace_wallet_credit_engine_staged.sql");
const driver=s(base+"20260914170000_tuktuk_marketplace_work_trial.sql");
const customer=s(base+"20260914180000_tuktuk_marketplace_privacy_rls_rpc.sql");
const grab=(code,anchor)=>{
 const i=code.indexOf(anchor), end=code.indexOf(";",i);
 assert.ok(i>=0&&end>i);
 return code.slice(i,end+1);
};
const start=finance.indexOf("CREATE OR REPLACE FUNCTION public.admin_resolve_marketplace_incident(");
assert.ok(start>0);
const finish=grab(finance,"update public.driver_vehicle_assignments dva\n     set is_available=true");
const incident=grab(finance.slice(start),"update public.driver_vehicle_assignments dva set is_available=true");
const driverCancel=grab(driver.slice(driver.indexOf("create or replace function public.cancel_my_marketplace_job(")),"update public.driver_vehicle_assignments set is_available=is_active");
const customerCancel=grab(customer.slice(customer.indexOf("create or replace function public.cancel_marketplace_customer_job(")),"update public.driver_vehicle_assignments set is_available=is_active");
const u=(n)=>"00000000-0000-0000-0000-"+String(n).padStart(12,"0");
const [p,d,future,ordinary,wrong]=[1,2,3,4,5].map(u);
const code = (statement) => `declare j record; a record; x record; previous text; previous_status text; pid uuid:='${p}'; actor uuid:='${d}'; begin select \$1 as id into j; select actor as driver_user_id,'v'::text as vehicle_id into a; select actor as driver_user_id,'v'::text as vehicle_id into x; previous:='accepted'; previous_status:=previous; ${statement} end;`.replaceAll("\\$","$");
const query=(sql,args=[])=>db.query(sql,args);
const v=async()=> (await query("select is_available from public.driver_vehicle_assignments")).rows[0].is_available;
const set=(value=false)=>query("update public.driver_vehicle_assignments set is_available=$1",[value]);
const change=(id,status)=>query("update public.jobs set status=$2 where id=$1",[id,status]);
const call=(sql,id)=>query("select "+sql,[id,p]);
try {
 await db.exec(`create role anon; create role authenticated; create role service_role; create schema app_private;
 create table public.jobs(id uuid,project_id uuid,status text,assigned_driver_user_id uuid,assigned_vehicle_id text,test_deleted_at timestamptz);
 create table public.driver_vehicle_assignments(project_id uuid,driver_user_id uuid,vehicle_id text,is_active boolean,is_available boolean);
 create table public.driver_profiles(project_id uuid,user_id uuid,status text,activated_at timestamptz,suspended_at timestamptz);
 create table public.vehicles(project_id uuid,id text,marketplace_status text,deleted_at timestamptz);
 create table public.marketplace_incident_resolutions(project_id uuid,job_id uuid,id uuid);
 create table app_private.marketplace_scheduled_commercial_links(project_id uuid,job_id uuid);
 create function app_private.finish_marketplace_job_core(uuid,text,uuid,uuid,text,uuid) returns void language plpgsql as $f$${code(finish)}$f$;
 create function public.admin_resolve_marketplace_incident(uuid,uuid,text,text,uuid) returns void language plpgsql as $f$
 ${code(incident).replace("declare j","declare target_project_id uuid:=$1; j").replace("x record","unused record").replace("into x;","into unused;")}$f$;
 create function public.cancel_my_marketplace_job(uuid,text,uuid) returns void language plpgsql as $f$${code(driverCancel)}$f$;
 create function public.cancel_marketplace_customer_job(uuid,text,uuid,text,uuid) returns void language plpgsql as $f$${code(customerCancel).replace("select $1 as id","select $3 as id")}$f$;`);
 await query("insert into public.driver_vehicle_assignments values ($1,$2,'v',true,false)",[p,d]);
 await query("insert into public.driver_profiles values ($1,$2,'active',now(),null)",[p,d]);
 await query("insert into public.vehicles values ($1,'v','active',null)",[p]);
 for (const [id,st] of [[future,"accepted"],[ordinary,"settled"]]) await query("insert into public.jobs values ($1,$2,$3,$4,'v',null)",[id,p,st,d]);
 await query("insert into app_private.marketplace_scheduled_commercial_links values ($1,$2)",[p,future]);
 const finishRide=()=>call("app_private.finish_marketplace_job_core($1,'driver',$2,$2,'fixture',$2)",ordinary);
 const resolve=()=>call("public.admin_resolve_marketplace_incident($2,$1,'cancelled','fixture',$2)",ordinary);
 const cancelDriver=id=>call("public.cancel_my_marketplace_job($1,'fixture',$2)",id);
 const cancelCustomer=id=>call("public.cancel_marketplace_customer_job($2,'fixture',$1,'fixture',$2)",id);
 await finishRide();assert.equal(await v(),false,"prove baseline blocks finishing");
 await resolve();assert.equal(await v(),false,"prove baseline blocks incident resolution");
 await cancelDriver(future);assert.equal(await v(),true,"prove baseline releases unrelated busy state");
 await set();
 await db.exec(s("docs/security/marketplace-scheduled-availability-candidate.sql"));
 for(const close of [finishRide,resolve]){
   for(const state of ["accepted","en_route","pickup","in_progress","completed","incident","settled"]) {
     await set();await change(future,state);await close();
     assert.equal(await v(),["accepted","settled"].includes(state),state);
   }
 }
 await change(future,"accepted");
 await change(ordinary,"in_progress");
 for(const cancel of [cancelDriver,cancelCustomer]){
   await set();await cancel(future);assert.equal(await v(),false);
   await set(true);await cancel(future);assert.equal(await v(),true);
   await set();await cancel(wrong);assert.equal(await v(),true,"unchanged no-link cancellation path");
 }
 await query("update public.driver_vehicle_assignments set is_active=false");
 await set();await finishRide();assert.equal(await v(),false);
 await cancelDriver(future);assert.equal(await v(),false);
 console.log("Availability SQL anchors and synthetic lifecycle checks passed");
} finally {await db.close()}
