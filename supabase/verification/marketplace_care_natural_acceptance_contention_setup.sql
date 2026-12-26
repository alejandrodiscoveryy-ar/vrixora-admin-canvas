\set ON_ERROR_STOP on
-- This fixture is used only by the disposable, separate care_contention DB.
create schema fixture_natural;
create function fixture_natural.natural_proof(p uuid,actor uuid,n integer) returns uuid language plpgsql as $fn$
declare proof uuid;
begin
 insert into public.marketplace_admin_care_verified_routes(project_id,actor_user_id,service_code,vehicle_category_code,
  origin_point,destination_point,distance_km,duration_seconds,recommended_price,care_immediate_v2,passenger_count)
 values(p,actor,'passenger','tricycle','{"lat":23.1,"lon":-82.4}'::jsonb,'{"lat":23.11,"lon":-82.42}'::jsonb,
  3.8,660,1975,n is not null,n) returning id into proof;
 return proof;
end $fn$;
create function fixture_natural.natural_quote(p uuid,c uuid,actor uuid,n integer) returns uuid language plpgsql as $fn$
declare q jsonb;
begin
 q:=public.admin_prepare_marketplace_whatsapp_quote(p,c,gen_random_uuid(),fixture_natural.natural_proof(p,actor,n),
  1975,'Origen fixture','Destino fixture',null);
 return (q->>'id')::uuid;
end $fn$;

create table fixture_natural.ids(name text primary key,id uuid not null);
insert into public.projects values('10000000-0000-4000-8000-000000000001','tuktuk-control');
insert into public.project_members values('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002','owner');
insert into public.customers values
 ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000011','Fixture 1','+5350000011'),
 ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000012','Fixture 2','+5350000012'),
 ('10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000013','Fixture 3','+5350000013');
insert into app_private.marketplace_care_immediate_v2_policy values('10000000-0000-4000-8000-000000000001',true);
insert into app_private.marketplace_dispatch_reference_policy values('10000000-0000-4000-8000-000000000001',true);
set "request.jwt.claim.sub"='10000000-0000-4000-8000-000000000002';
insert into fixture_natural.ids
select name,fixture_natural.natural_quote('10000000-0000-4000-8000-000000000001',customer_id,'10000000-0000-4000-8000-000000000002',3)
from (values ('same','10000000-0000-4000-8000-000000000011'::uuid),
 ('other','10000000-0000-4000-8000-000000000012'::uuid),('correction','10000000-0000-4000-8000-000000000013'::uuid)) v(name,customer_id);
select public.admin_mark_marketplace_whatsapp_quote_sent('10000000-0000-4000-8000-000000000001',id)->>'status'
from fixture_natural.ids;
