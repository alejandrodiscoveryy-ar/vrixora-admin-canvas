\set ON_ERROR_STOP on
-- Run after marketplace_open_scheduled_offers_fixture.sql in a disposable database only,
-- before the concurrent claim/browser exercises consume the open fixture.
-- The previous open fixture omits the unrelated care quote table. Supply its
-- minimal columns for the real dispatch-reference migration and use that
-- exact registry instead of a simulated lookup.
create table public.marketplace_admin_whatsapp_quotes(id uuid primary key,project_id uuid not null,job_id uuid);
\ir ../migrations/20261226164500_marketplace_dispatch_references.sql
\ir ../migrations/20261226194500_marketplace_operational_open_scheduled_offers.sql
begin;
do $test$
declare
 p constant uuid:='00000000-0000-4000-8000-000000000001';
 owner_id constant uuid:='00000000-0000-4000-8000-000000000010';
 support constant uuid:='00000000-0000-4000-8000-000000000011';
 driver_id constant uuid:='00000000-0000-4000-8000-000000000030';
 open_id uuid; rows_data jsonb; row_data jsonb; dummy_job uuid;
begin
 select id into strict open_id from public.fixture_offer_ids where name='concurrent';
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 rows_data:=public.admin_list_marketplace_operational_open_scheduled_offers(p);
 if jsonb_array_length(rows_data)<>1 or rows_data->0->>'id'<>open_id::text then
  raise exception 'Operational map should include only open confirmed unclaimed fixture';
 end if;
 row_data:=rows_data->0;
 if row_data->'dispatch_reference' is distinct from 'null'::jsonb then raise exception 'Reference unexpectedly allocated';end if;
 if (select array_agg(k order by k) from jsonb_object_keys(row_data) k) is distinct from
  array['claim_deadline','deadline_local','destination','destination_area','dispatch_reference','distance_km','duration_minutes','id','origin','origin_area','passenger_count','pickup_at','pickup_local','price_cup','vehicle_code','waypoints']::text[]
 then raise exception 'Unexpected operational payload keys %',row_data;end if;
 if row_data->'origin'<>'{"lat":23.1,"lon":-82.4}'::jsonb
 or row_data->'destination'<>'{"lat":23.12,"lon":-82.42}'::jsonb
 or row_data->'waypoints'<>'[{"lat":23.11,"lon":-82.41}]'::jsonb
 or row_data->>'origin_area'<>'Centro Habana'
 or row_data->>'destination_area'<>'Plaza de la Revolución'
 or row_data->>'price_cup'<>'1975' or row_data->>'passenger_count'<>'3'
 or (row_data->>'distance_km')::numeric<>3.8 or row_data->>'duration_minutes'<>'20'
 then raise exception 'Operational coordinates/summary mismatch %',row_data;end if;
 if row_data::text like '%privada%' or row_data::text like '%ACEPTO%' then raise exception 'Private labels/evidence leaked';end if;

 -- Even enabled, the read must not allocate historical references.
 insert into app_private.marketplace_dispatch_reference_policy(project_id,enabled) values(p,true);
 rows_data:=public.admin_list_marketplace_operational_open_scheduled_offers(p);
 if rows_data->0->'dispatch_reference' is distinct from 'null'::jsonb
 or exists(select 1 from app_private.marketplace_dispatch_references) then raise exception 'Read allocated reference';end if;
 insert into app_private.marketplace_dispatch_references(project_id,entity_kind,entity_id,reference)
 values(p,'open_offer',open_id,'TUK-ABCDE');
 rows_data:=public.admin_list_marketplace_operational_open_scheduled_offers(p);
 if rows_data->0->>'dispatch_reference'<>'TUK-ABCDE'
 or (select count(*) from app_private.marketplace_dispatch_references)<>1 then raise exception 'Existing reference missing or new allocation';end if;
 update app_private.marketplace_dispatch_reference_policy set enabled=false where project_id=p;
 rows_data:=public.admin_list_marketplace_operational_open_scheduled_offers(p);
 if rows_data->0->'dispatch_reference' is distinct from 'null'::jsonb
 or (select count(*) from app_private.marketplace_dispatch_references)<>1 then raise exception 'Disabled reference gate ignored';end if;

 -- Support, driver, anonymous and cross-project actors cannot enumerate coordinates.
 perform set_config('request.jwt.claim.sub',support::text,true);
 begin perform public.admin_list_marketplace_operational_open_scheduled_offers(p);raise exception 'support allowed';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',driver_id::text,true);
 begin perform public.admin_list_marketplace_operational_open_scheduled_offers(p);raise exception 'driver allowed';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub','',true);
 begin perform public.admin_list_marketplace_operational_open_scheduled_offers(p);raise exception 'anonymous allowed';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 begin perform public.admin_list_marketplace_operational_open_scheduled_offers('00000000-0000-4000-8000-000000000099');raise exception 'cross project allowed';exception when insufficient_privilege then null;end;
 if not has_function_privilege('authenticated','public.admin_list_marketplace_operational_open_scheduled_offers(uuid)','execute')
 or has_function_privilege('anon','public.admin_list_marketplace_operational_open_scheduled_offers(uuid)','execute')
 or has_function_privilege('service_role','public.admin_list_marketplace_operational_open_scheduled_offers(uuid)','execute')
 then raise exception 'Wrong operational RPC ACL';end if;

 -- Expiry and unconfirmed draft exclusions; restore seed after each assertion.
 update app_private.marketplace_open_scheduled_offers set quote_expires_at=now()-interval '2 minutes',
   claim_deadline=now()-interval '1 minute' where id=open_id;
 if jsonb_array_length(public.admin_list_marketplace_operational_open_scheduled_offers(p))<>0 then raise exception 'Expired offer returned';end if;
 update app_private.marketplace_open_scheduled_offers set claim_deadline=pickup_at-interval '15 minutes',quote_expires_at=now()+interval '1 minute',status='draft'
   where id=open_id;
 if jsonb_array_length(public.admin_list_marketplace_operational_open_scheduled_offers(p))<>0 then raise exception 'Draft offer returned';end if;
 update app_private.marketplace_open_scheduled_offers set status='open' where id=open_id;
 -- Defensive no-job filter, even if persisted status is malformed.
 insert into public.jobs(project_id,status) values(p,'published') returning id into dummy_job;
 update app_private.marketplace_open_scheduled_offers set job_id=dummy_job where id=open_id;
 if jsonb_array_length(public.admin_list_marketplace_operational_open_scheduled_offers(p))<>0 then raise exception 'Materialized job returned';end if;
 update app_private.marketplace_open_scheduled_offers set job_id=null where id=open_id;
end
$test$;
rollback;

-- More than 100 synthetic offers, all rolled back. No jobs, assignments,
-- publishing RPCs, or notification writes involved in this bounded-read test.
begin;
create temp table operational_extra(id uuid,proof_id uuid,pickup_at timestamptz);
insert into operational_extra select gen_random_uuid(),gen_random_uuid(),now()+interval '7 hours'+i*interval '1 minute' from generate_series(1,102) i;
insert into app_private.marketplace_open_scheduled_route_proofs(id,project_id,actor_user_id,pickup_at,vehicle_code,passenger_count,origin,destination,waypoints,distance_m,duration_seconds,official_quote,official_price)
select e.proof_id,p.project_id,p.actor_user_id,e.pickup_at,p.vehicle_code,p.passenger_count,p.origin,p.destination,p.waypoints,p.distance_m,p.duration_seconds,p.official_quote,p.official_price
from operational_extra e cross join
 (select r.* from app_private.marketplace_open_scheduled_route_proofs r join app_private.marketplace_open_scheduled_offers a on a.route_proof_id=r.id
 join public.fixture_offer_ids f on f.id=a.id and f.name='concurrent') p;
insert into app_private.marketplace_open_scheduled_offers(id,project_id,customer_id,actor_user_id,request_key,payload_hash,route_proof_id,pickup_at,claim_deadline,duration_minutes,vehicle_code,passenger_count,origin_area,destination_area,price_mode,official_price,price_cup,status,quote_expires_at,confirmed_at,confirmed_by,confirmation_channel,acceptance_excerpt,opened_at)
select e.id,a.project_id,a.customer_id,a.actor_user_id,gen_random_uuid(),a.payload_hash,e.proof_id,e.pickup_at,e.pickup_at-interval '15 minutes',a.duration_minutes,a.vehicle_code,a.passenger_count,a.origin_area,a.destination_area,a.price_mode,a.official_price,a.price_cup,'open',now()+interval '1 minute',a.confirmed_at,a.confirmed_by,a.confirmation_channel,a.acceptance_excerpt,a.opened_at
from operational_extra e cross join
 (select a.* from app_private.marketplace_open_scheduled_offers a join public.fixture_offer_ids f on f.id=a.id and f.name='concurrent') a;
do $bound$
declare p constant uuid:='00000000-0000-4000-8000-000000000001'; data jsonb; bad integer;
begin
 perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000010',true);
 data:=public.admin_list_marketplace_operational_open_scheduled_offers(p);
 if jsonb_array_length(data)<>100 then raise exception 'Bounded read did not return exactly 100';end if;
 select count(*) into bad from (
 select (item->>'pickup_at')::timestamptz pickup,lag((item->>'pickup_at')::timestamptz) over(order by ord) preceding_pickup
 from jsonb_array_elements(data) with ordinality a(item,ord)) t
 where pickup<preceding_pickup;
 if bad<>0 or data->0->>'id'<>(select id::text from public.fixture_offer_ids where name='concurrent')
 then raise exception 'Operational list not sorted earliest-first';end if;
 raise notice 'Operational open scheduled map privacy, ACL, expiry, job exclusion and 100-row earliest-first bound passed';
end
$bound$;
rollback;
