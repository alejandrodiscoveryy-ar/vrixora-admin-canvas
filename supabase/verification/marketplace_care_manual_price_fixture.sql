\set ON_ERROR_STOP on
-- Only run in a disposable fresh PostgreSQL database (CI service).
create role anon nologin;
create role authenticated nologin;
create schema auth;
create schema app_private;
create schema extensions;
create extension pgcrypto schema extensions;
create function auth.uid() returns uuid language sql stable as
$$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create table public.projects(id uuid primary key,slug text);
create table public.project_members(project_id uuid,user_id uuid,role text);
create table public.customers(project_id uuid,id uuid,display_name text,whatsapp_phone text,primary key(project_id,id));
create table public.marketplace_admin_test_customers(project_id uuid,customer_id uuid);
create table public.jobs(id uuid default gen_random_uuid(),project_id uuid,status text,
  final_price numeric,recommended_price numeric,currency text default 'CUP',pricing_version text default 'fixture',
  commission_rate_snapshot numeric default .15, pricing_engine_version text default 'fixture',
  pricing_vehicle_category_code text default 'tricycle',price_warning_acknowledged boolean default false, published_at timestamptz,expires_at timestamptz,
  state_version int default 0,is_test boolean not null default false,primary key(project_id,id));
create table public.job_events(project_id uuid,job_id uuid,from_status text,to_status text,action text,
  actor_kind text,actor_user_id uuid,customer_id uuid,operation_idempotency_key uuid,metadata jsonb);
create table public.marketplace_customer_request_operations(project_id uuid,customer_id uuid,operation_kind text,
  idempotency_key uuid,payload_hash text,job_id uuid,unique(project_id,customer_id,idempotency_key));
create table public.marketplace_customer_sessions(id uuid default gen_random_uuid(),project_id uuid,customer_id uuid,
 token_hash text,start_idempotency_key uuid,expires_at timestamptz,status text default 'active');
create table public.marketplace_admin_care_jobs(project_id uuid,customer_id uuid,job_id uuid,
 actor_user_id uuid,idempotency_key uuid,payload_hash text,unique(project_id,idempotency_key));
create table public.marketplace_admin_care_verified_routes(id uuid default gen_random_uuid(),project_id uuid,
 actor_user_id uuid,service_code text,vehicle_category_code text,origin_point jsonb,destination_point jsonb,
 distance_km numeric,duration_seconds int,recommended_price numeric,cargo_weight_kg numeric,
 consumed_at timestamptz,expires_at timestamptz default now()+interval '3 minutes');
create table public.fixture_offers(job_id uuid,final_price numeric,commission_rate numeric);
create function app_private.capture_fixture_offer() returns trigger language plpgsql as $$
begin
 if old.status='requested' and new.status='published' then
   insert into public.fixture_offers values(new.id,new.final_price,new.commission_rate_snapshot);
 end if;
 return new;
end$$;
create trigger fixture_publish after update of status on public.jobs for each row execute function app_private.capture_fixture_offer();
create function app_private.require_project_permission(pid uuid,permission text) returns uuid language plpgsql stable as $$
begin
 if auth.uid() is null or not exists(select 1 from public.project_members m
 where m.project_id=pid and m.user_id=auth.uid() and m.role in ('owner','admin','support')) then
  raise exception 'PERMISSION_DENIED' using errcode='42501';
 end if;
 return auth.uid();
end$$;
create function app_private.calculate_marketplace_customer_quote_smart_v1(uuid,text,text,int,timestamptz,jsonb)
returns jsonb language sql stable as $$select '{"currency":"CUP","recommended_price":1975,"pricing_version":"fixture","publication_ttl_minutes":180}'::jsonb$$;
create function app_private.marketplace_job_transition_allowed(text,text,text) returns boolean language sql as $$select true$$;
create function public.create_marketplace_customer_request_v2(
 session_id uuid,token text,service text,origin text,destination text,scheduled_for timestamptz,
 passengers int,weight numeric,volume numeric,clength numeric,width numeric,height numeric,
 body text,notes text,details jsonb,category text,idem uuid
) returns table(job_id uuid,recommended_price numeric,pricing_version text) language plpgsql as $$
declare pid uuid; j uuid;
begin
 if scheduled_for is not null then raise exception 'fixture must be immediate'; end if;
 select s.project_id into strict pid from public.marketplace_customer_sessions s where s.id=session_id;
 insert into public.jobs(project_id,status,final_price,recommended_price)
 values(pid,'requested',1975,1975) returning id into j;
 return query select j,1975::numeric,'fixture'::text;
end$$;
create function public.admin_publish_marketplace_care_job(
 pid uuid,cid uuid,request_key uuid,service text,category text,origin text,destination text,
 op jsonb,dp jsonb,km numeric,seconds int,expected numeric,notes text,weight numeric,contact text,proof uuid)
returns jsonb language plpgsql as $$
declare j uuid;
begin
 insert into public.jobs(project_id,status,final_price,recommended_price)
 values(pid,'published',expected,expected) returning id into j;
 insert into public.marketplace_admin_care_jobs(project_id,customer_id,job_id,actor_user_id,idempotency_key,payload_hash)
 values(pid,cid,j,auth.uid(),request_key,'fixture');
 return jsonb_build_object('job_id',j,'status','published','final_price',expected);
end$$;
\ir ../migrations/20261109233324_marketplace_care_whatsapp_manual_quote.sql
\ir ../migrations/20261226140000_marketplace_care_manual_price.sql

begin;
do $tests$
declare
 pid constant uuid:='00000000-0000-4000-8000-000000000001';
 cid constant uuid:='00000000-0000-4000-8000-000000000002';
 owner_id constant uuid:='00000000-0000-4000-8000-000000000003';
 support_id constant uuid:='00000000-0000-4000-8000-000000000004';
 proof_id constant uuid:='00000000-0000-4000-8000-000000000005';
 wrong_proof constant uuid:='00000000-0000-4000-8000-000000000006';
 quote_key constant uuid:='00000000-0000-4000-8000-000000000007';
 q jsonb; r jsonb; qid uuid; jid uuid; bad numeric;
begin
 insert into public.projects values(pid,'tuktuk-control');
 insert into public.project_members values(pid,owner_id,'owner'),(pid,support_id,'support');
 insert into public.customers values(pid,cid,'Fixture','+5300000000');
 insert into public.marketplace_admin_care_verified_routes
  (id,project_id,actor_user_id,service_code,vehicle_category_code,origin_point,destination_point,distance_km,duration_seconds,recommended_price)
 values(proof_id,pid,owner_id,'passenger','tricycle','{"lat":23.1,"lon":-82.4}','{"lat":23.11,"lon":-82.42}',3.8,660,1975),
 (wrong_proof,pid,owner_id,'passenger','tricycle','{"lat":23.1,"lon":-82.4}','{"lat":23.11,"lon":-82.42}',3.8,660,2000);
 if has_function_privilege('anon','public.admin_publish_marketplace_care_manual_job(uuid,uuid,uuid)','EXECUTE')
    or has_function_privilege('anon','public.admin_prepare_marketplace_care_manual_quote(uuid,uuid,uuid,uuid,numeric,text,text,numeric,text,text)','EXECUTE')
    or has_table_privilege('authenticated','public.marketplace_admin_whatsapp_quotes','UPDATE') then
   raise exception 'manual quote permissions too broad';
 end if;
 perform set_config('request.jwt.claim.sub',support_id::text,true);
 if public.admin_marketplace_care_manual_price_ready(pid) then raise exception 'support can override price'; end if;
 begin
  perform public.admin_prepare_marketplace_care_manual_quote(pid,cid,quote_key,proof_id,1975,'Origen','Destino',2500,'Acuerdo especial',null);
  raise exception 'support override allowed';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 if not public.admin_marketplace_care_manual_price_ready(pid) then raise exception 'owner denied'; end if;
 foreach bad in array array[0::numeric,-1,2500.5,100001,'NaN'::numeric] loop
  begin
   perform public.admin_prepare_marketplace_care_manual_quote(pid,cid,quote_key,proof_id,1975,'Origen','Destino',bad,'Acuerdo especial',null);
   raise exception 'invalid manual price accepted';
  exception when sqlstate '22023' then null; end;
 end loop;
 q:=public.admin_prepare_marketplace_care_manual_quote(pid,cid,quote_key,proof_id,1975,'Origen','Destino',2500,'Acuerdo especial',null);
 qid:=(q->>'id')::uuid;
 if q->>'expected_price'<>'2500' or q->>'platform_price'<>'1975' or q->>'price_mode'<>'manual' then
   raise exception 'manual price not persisted';
 end if;
 r:=public.admin_prepare_marketplace_care_manual_quote(pid,cid,quote_key,proof_id,1975,'Origen','Destino',2500,'Acuerdo especial',null);
 if r->>'id'<>q->>'id' then raise exception 'quote retry duplicated'; end if;
 begin
  perform public.admin_prepare_marketplace_care_manual_quote(pid,cid,quote_key,proof_id,1975,'Origen','Destino',2600,'Acuerdo especial',null);
  raise exception 'changed retry accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.admin_publish_marketplace_care_manual_job(pid,qid,proof_id);
  raise exception 'unaccepted quote published';
 exception when insufficient_privilege then null; end;
 -- Bypass attempt through the existing direct automatic entry point.
 begin
  perform public.admin_publish_marketplace_care_job(pid,cid,quote_key,'passenger','tricycle','Origen','Destino',
    '{"lat":23.1,"lon":-82.4}','{"lat":23.11,"lon":-82.42}',3.8,660,1975,null,null,'phone',proof_id);
  raise exception 'direct automatic publication crossed manual key';
 exception when insufficient_privilege then null; end;
 if (select count(*) from public.jobs)<>0 then raise exception 'blocked automatic job not rolled back'; end if;
 perform public.admin_mark_marketplace_whatsapp_quote_sent(pid,qid);
 perform public.admin_confirm_marketplace_whatsapp_quote(pid,qid,'ACEPTO 2500 y referencia');
 begin
  perform public.admin_publish_marketplace_whatsapp_accepted_job(pid,qid,proof_id);
  raise exception 'manual quote passed automatic publisher';
 exception when insufficient_privilege then null; end;
 begin
  perform public.admin_publish_marketplace_care_manual_job(pid,qid,wrong_proof);
  raise exception 'changed official quote accepted';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',support_id::text,true);
 begin
  perform public.admin_publish_marketplace_care_manual_job(pid,qid,proof_id);
  raise exception 'support published manual quote';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 r:=public.admin_publish_marketplace_care_manual_job(pid,qid,proof_id);
 jid:=(r->>'job_id')::uuid;
 if r->>'final_price'<>'2500' or r->>'recommended_price'<>'1975' then raise exception 'wrong publication price'; end if;
 if not exists(select 1 from public.fixture_offers o where o.job_id=jid and o.final_price=2500 and o.commission_rate=.15)
   then raise exception 'offer received wrong final fare or commission'; end if;
 if not exists(select 1 from public.job_events e where e.job_id=jid and e.actor_kind='admin'
  and e.actor_user_id=owner_id and e.metadata->>'price_mode'='manual') then raise exception 'audit missing'; end if;
 if not exists(select 1 from public.marketplace_customer_request_operations o join public.job_events e
  on e.operation_idempotency_key=o.idempotency_key and e.job_id=o.job_id
  where o.job_id=jid and o.operation_kind='publish_job') then raise exception 'publish operation missing'; end if;
 r:=public.admin_publish_marketplace_care_manual_job(pid,qid,null);
 if r->>'job_id'<>jid::text or r->>'repeated'<>'true' or (select count(*) from public.jobs)<>1
  then raise exception 'publication retry duplicated'; end if;
 -- Existing automatic preparation/publish continues using the official fare.
 insert into public.marketplace_admin_care_verified_routes
  (id,project_id,actor_user_id,service_code,vehicle_category_code,origin_point,destination_point,distance_km,duration_seconds,recommended_price)
 values(gen_random_uuid(),pid,owner_id,'passenger','tricycle','{"lat":23.1,"lon":-82.4}','{"lat":23.11,"lon":-82.42}',3.8,660,1975)
 returning id into jid;
 q:=public.admin_prepare_marketplace_whatsapp_quote(pid,cid,gen_random_uuid(),jid,1975,'Origen','Destino',null);
 if q->>'price_mode'<>'platform' or q->>'expected_price'<>'1975' then raise exception 'automatic quote changed'; end if;
 qid:=(q->>'id')::uuid;
 perform public.admin_mark_marketplace_whatsapp_quote_sent(pid,qid);
 perform public.admin_confirm_marketplace_whatsapp_quote(pid,qid,'ACEPTO');
 r:=public.admin_publish_marketplace_whatsapp_accepted_job(pid,qid,jid);
 if r->>'final_price'<>'1975' then raise exception 'automatic publish changed'; end if;
 raise notice 'manual and automatic care fixture passed';
end
$tests$;
rollback;
