\set ON_ERROR_STOP on
\ir ../../docs/security/tuktuk-company-direct-execution-candidate.sql
\ir ../../docs/security/tuktuk-company-direct-execution-api-candidate.sql
\ir ../../docs/security/tuktuk-company-helper-confirmation-candidate.sql
\ir ../../docs/security/tuktuk-company-materialize-v4-candidate.sql
\ir ../../docs/security/tuktuk-company-direct-intake-contents-v4-candidate.sql
-- Exact cancellation table/function subset from v7 (later full v7 has
-- dependencies beyond this focused direct execution fixture).
create table app_private.tuktuk_company_order_cancellations_v7 (
 order_id uuid primary key references public.tuktuk_company_orders(id),
 project_id uuid not null, company_id uuid not null, actor uuid not null,
 request_key uuid not null, reason text not null check(length(btrim(reason)) between 8 and 300),
 cancelled_at timestamptz not null default clock_timestamp(),
 unique(project_id,request_key)
);
create function app_private.tuktuk_company_order_cancelled_v7(p_order uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from app_private.tuktuk_company_order_cancellations_v7 where order_id=p_order)
$$;
\ir ../../docs/security/tuktuk-company-direct-itinerary-contents-v4-candidate.sql
do $$begin
 if has_function_privilege('authenticated','public.driver_get_tuktuk_company_itinerary_v4(uuid)','execute') then raise exception 'Candidate enabled before release';end if;
end $$;
\ir ../../docs/security/tuktuk-company-direct-itinerary-release-v4-candidate.sql
begin;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000801',true);
do $$begin
 begin perform app_private.tuktuk_company_bind_direct_assignment_v3(current_setting('offer.v2.two')::uuid,'00000000-0000-0000-0000-000000000993');raise exception 'disabled direct assignment';exception when insufficient_privilege then null;end;
end $$;
insert into app_private.tuktuk_company_direct_execution_policy_v3 values('00000000-0000-0000-0000-000000000100',true);
do $$begin
 if not app_private.tuktuk_company_offer_helper_required_v3(current_setting('offer.v2.two')::uuid) then raise exception 'helper not required';end if;
 begin perform app_private.tuktuk_company_driver_response_with_helper_v3(current_setting('offer.v2.two')::uuid,true,false,'00000000-0000-0000-0000-000000000993');raise exception 'missing helper response accepted';exception when insufficient_privilege then null;end;
 if app_private.tuktuk_company_driver_response_with_helper_v3(current_setting('offer.v2.two')::uuid,true,true,'00000000-0000-0000-0000-000000000993')<>'assigned_company' then raise exception 'assignment with helper failed';end if;
end $$;
select id as exec from app_private.tuktuk_company_execution_links where private_offer_id=current_setting('offer.v2.two')::uuid \gset
select set_config('direct.execution',:'exec',true);
do $$declare q jsonb;begin
 if app_private.tuktuk_company_bind_direct_assignment_v3(current_setting('offer.v2.two')::uuid,'00000000-0000-0000-0000-000000000993')<>current_setting('direct.execution')::uuid then raise exception 'binding retry';end if;
 q:=app_private.tuktuk_company_direct_offer_list_v3(25);
 if jsonb_array_length(q)<>1 or q->0->>'state'<>'assigned_company' or q->0->>'execution_id'<>current_setting('direct.execution') or q::text like '%phone%' or q::text like '%support_cup_cents%' then raise exception 'direct list projection %',q;end if;
 q:=app_private.tuktuk_company_direct_itinerary_with_status_v3(current_setting('direct.execution')::uuid);
 if q->'stops'->0->>'delivered'<>'false' then raise exception 'initial receipt status %',q;end if;
 if jsonb_array_length(q->'stops')<1 or q->>'net_cup_cents' is null or q::text like '%commission%' then raise exception 'direct ticket %',q;end if;
end $$;
-- Legacy remains unknown before a linked content sidecar.
do $$declare x uuid:=current_setting('direct.execution')::uuid;q jsonb;begin
 if not has_function_privilege('authenticated','public.driver_get_tuktuk_company_itinerary_v4(uuid)','execute') or has_function_privilege('anon','public.driver_get_tuktuk_company_itinerary_v4(uuid)','execute') or has_function_privilege('service_role','public.driver_get_tuktuk_company_itinerary_v4(uuid)','execute') then raise exception 'Driver release boundary mismatch';end if;
 q:=app_private.tuktuk_company_direct_itinerary_with_contents_v4(x);
 if exists(select 1 from jsonb_array_elements(q->'stops') s where s->'products' is distinct from 'null'::jsonb or s->'package_count' is distinct from 'null'::jsonb or s->'order_ref' is distinct from 'null'::jsonb or s->'observations' is distinct from 'null'::jsonb or s->'supplier' is distinct from 'null'::jsonb) then raise exception 'Legacy inferred';end if;
end $$;
-- Seed immutable source rows only in this disposable fixture. Existing
-- materialization fixture separately tests the canonical creation routine.
do $$declare x app_private.tuktuk_company_execution_links%rowtype;plan uuid;bid uuid;did uuid;p record;actor uuid:='00000000-0000-0000-0000-000000000240';begin
 select * into strict x from app_private.tuktuk_company_execution_links where id=current_setting('direct.execution')::uuid;
 select plan_id into strict plan from app_private.tuktuk_company_route_proofs where id=x.proof_id;
 insert into app_private.tuktuk_company_intakes_v3(company_id,project_id,actor,request_key,payload_digest) values(x.company_id,x.project_id,actor,gen_random_uuid(),sha256('fixture'::bytea)) returning id into bid;
 for p in select * from public.tuktuk_company_parcels where order_id=x.order_id loop
  insert into app_private.tuktuk_company_intake_parcels_v3(intake_id,parcel_key,recipient_name,address,phone,alternate_phone,reference) values(bid,p.parcel_key,p.recipient_name,p.address,p.phone,p.alternate_phone,p.reference);
 end loop;
 insert into app_private.tuktuk_company_intake_reviews_v3(intake_id,reviewed_by,request_key,payload_digest) values(bid,actor,gen_random_uuid(),sha256('fixture'::bytea));
 insert into app_private.tuktuk_company_intake_route_drafts_v4(intake_id,revision,prepared_by,request_key,digest,pickup_address,depart_at,routes) values(bid,1,actor,gen_random_uuid(),sha256('fixture'::bytea),'Fixture warehouse',now()+interval '10 minutes','[]') returning id into did;
 insert into app_private.tuktuk_company_intake_v4_materializations(intake_id,draft_id,order_id,plan_id,actor,request_key) values(bid,did,x.order_id,plan,actor,gen_random_uuid());
 insert into app_private.tuktuk_company_intake_content_batches_v4(intake_id,company_id,project_id,preferred_vehicles,payload_digest) values(bid,x.company_id,x.project_id,2,sha256('fixture'::bytea));
 for p in select * from public.tuktuk_company_parcels where order_id=x.order_id loop
  insert into app_private.tuktuk_company_intake_contents_v4(intake_id,parcel_key,order_ref,package_count,observations,supplier,products) values(bid,p.parcel_key,p.id::text,2,'Fixture instructions','Proveedor ficticio',jsonb_build_array(jsonb_build_object('name',p.id::text,'quantity','2.250','unit','kg')));
 end loop;
end $$;
do $$declare x uuid:=current_setting('direct.execution')::uuid;q jsonb;before jsonb;begin
 q:=app_private.tuktuk_company_direct_itinerary_with_contents_v4(x);before:=app_private.tuktuk_company_direct_itinerary_with_status_v3(x);
 if jsonb_array_length(q->'stops')<>jsonb_array_length(before->'stops') or q-'stops' is distinct from before-'stops' then raise exception 'Canonical itinerary changed';end if;
 if exists(select 1 from jsonb_array_elements(q->'stops') s where s->>'order_ref' is distinct from s->>'parcel_id' or s->'products'->0->>'name' is distinct from s->>'parcel_id' or s->'package_count' is distinct from '2'::jsonb or s->'products'->0->>'quantity' is distinct from '2.250' or s->>'observations' is distinct from 'Fixture instructions' or s->>'supplier' is distinct from 'Proveedor ficticio') then raise exception 'Cross parcel content leak';end if;
 if exists(select 1 from jsonb_array_elements(q->'stops') s where not exists(select 1 from jsonb_array_elements(before->'stops') v where v=s-array['order_ref','package_count','products','observations','supplier'])) then raise exception 'Old stop changed';end if;
 -- Test-only additional canonical proof stop in the SAME assigned route.
 -- The surrounding test subtransaction rolls the synthetic extension back
 -- before the original lifecycle/price/completion fixture continues.
 declare oldstop app_private.tuktuk_company_route_proof_stops%rowtype; g app_private.tuktuk_company_geocode_parcels%rowtype; pp public.tuktuk_company_route_plan_parcels%rowtype; m app_private.tuktuk_company_intake_v4_materializations%rowtype; newparcel uuid:=gen_random_uuid(); mixed jsonb; ordinal_next integer; ref text;
 begin
  select s.* into strict oldstop from app_private.tuktuk_company_execution_links e join app_private.tuktuk_company_route_proof_stops s on s.proof_id=e.proof_id and s.route_id=e.route_id where e.id=x order by s.ordinal limit 1;
  select * into strict g from app_private.tuktuk_company_geocode_parcels where batch_id=oldstop.batch_id and parcel_id=oldstop.parcel_id;
  select * into strict pp from public.tuktuk_company_route_plan_parcels where plan_id=oldstop.plan_id and parcel_id=oldstop.parcel_id;
  select * into strict m from app_private.tuktuk_company_intake_v4_materializations where order_id=oldstop.order_id and plan_id=oldstop.plan_id;
  select max(s.ordinal)+1 into ordinal_next from app_private.tuktuk_company_route_proof_stops s where s.proof_id=oldstop.proof_id and s.route_id=oldstop.route_id;
  ref:=oldstop.parcel_id::text;
  insert into public.tuktuk_company_parcels(id,company_id,project_id,order_id,parcel_key,recipient_name,address,phone,reference)
   values(newparcel,oldstop.company_id,oldstop.project_id,oldstop.order_id,'MIXED-SUPPLIER-FIXTURE','Second synthetic recipient','Distinct synthetic address','55551111','Mock entrance');
  insert into public.tuktuk_company_route_stops(company_id,project_id,order_id,route_id,parcel_id,ordinal)
   values(oldstop.company_id,oldstop.project_id,oldstop.order_id,oldstop.route_id,newparcel,ordinal_next);
  insert into public.tuktuk_company_route_plan_parcels(company_id,project_id,order_id,plan_id,parcel_id,weight_g,length_mm,width_mm,height_mm,window_start,window_end)
   values(pp.company_id,pp.project_id,pp.order_id,pp.plan_id,newparcel,pp.weight_g,pp.length_mm,pp.width_mm,pp.height_mm,pp.window_start,pp.window_end);
  insert into app_private.tuktuk_company_geocode_parcels(company_id,project_id,order_id,plan_id,batch_id,parcel_id,lat,lon,source,label)
   values(g.company_id,g.project_id,g.order_id,g.plan_id,g.batch_id,newparcel,case when g.lat=23.14 then 23.15 else 23.14 end,-82.39,g.source,'Distinct synthetic address');
  insert into app_private.tuktuk_company_route_proof_stops(company_id,project_id,order_id,plan_id,batch_id,proof_id,route_id,ordinal,parcel_id,leg_m,leg_seconds,arrival_at,service_start,completed_at)
   values(oldstop.company_id,oldstop.project_id,oldstop.order_id,oldstop.plan_id,oldstop.batch_id,oldstop.proof_id,oldstop.route_id,ordinal_next,newparcel,100,30,oldstop.completed_at+interval '1 minute',oldstop.completed_at+interval '1 minute',oldstop.completed_at+interval '2 minutes');
  insert into app_private.tuktuk_company_intake_parcels_v3(intake_id,parcel_key,recipient_name,address,phone,reference)
   values(m.intake_id,'MIXED-SUPPLIER-FIXTURE','Second synthetic recipient','Distinct synthetic address','55551111','Mock entrance');
  insert into app_private.tuktuk_company_intake_contents_v4(intake_id,parcel_key,order_ref,supplier,package_count,products)
   values(m.intake_id,'MIXED-SUPPLIER-FIXTURE',ref,'Proveedor alternativo',3,'[]'::jsonb);
  mixed:=app_private.tuktuk_company_direct_itinerary_with_contents_v4(x);
  if jsonb_array_length(mixed->'stops')<>jsonb_array_length(q->'stops')+1
   or not exists(select 1 from jsonb_array_elements(mixed->'stops') z where z->>'parcel_id'=oldstop.parcel_id::text and z->>'order_ref'=ref and z->>'supplier'='Proveedor ficticio')
   or not exists(select 1 from jsonb_array_elements(mixed->'stops') z where z->>'parcel_id'=newparcel::text and z->>'order_ref'=ref and z->>'supplier'='Proveedor alternativo' and z->>'address'='Distinct synthetic address')
   then raise exception 'Mixed suppliers were merged, segregated or misattributed';end if;
  raise exception 'fixture extension rollback' using errcode='PZ001';
 exception when sqlstate 'PZ001' then null;end;
 -- Cancelled order is inaccessible even if direct event chain remains present.
 begin
 insert into app_private.tuktuk_company_order_cancellations_v7(order_id,project_id,company_id,actor,request_key,reason)
 select order_id,project_id,company_id,'00000000-0000-0000-0000-000000000201',gen_random_uuid(),'Synthetic cancelled' from app_private.tuktuk_company_execution_links where id=x;
 begin perform app_private.tuktuk_company_direct_itinerary_with_contents_v4(x);raise exception 'Cancelled content leaked';exception when insufficient_privilege then null;end;
 raise no_data_found;
 exception when no_data_found then null;end;
end $$;
-- Exact authenticated RPC wrapper: assigned actor may read, other actor may not.
set role authenticated;
do $$declare q jsonb;begin
 q:=public.driver_get_tuktuk_company_itinerary_v4(current_setting('direct.execution')::uuid);
 if q->'stops'->0->>'supplier' is distinct from 'Proveedor ficticio' then raise exception 'Authenticated wrapper projection missing';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000802',true);
do $$begin
 begin perform public.driver_get_tuktuk_company_itinerary_v4(current_setting('direct.execution')::uuid);raise exception 'Authenticated other driver leak';exception when insufficient_privilege then null;end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000802',true);
do $$begin
 begin perform app_private.tuktuk_company_direct_itinerary_v3(current_setting('direct.execution')::uuid);raise exception 'other driver itinerary leak';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_company_direct_itinerary_with_contents_v4(current_setting('direct.execution')::uuid);raise exception 'Other driver content leak';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000801',true);
do $$begin
 begin perform app_private.tuktuk_company_start_direct_with_helper_v3(current_setting('direct.execution')::uuid,false,'00000000-0000-0000-0000-000000000751');raise exception 'start without helper';exception when insufficient_privilege then null;end;
end $$;
select app_private.tuktuk_company_start_direct_with_helper_v3(current_setting('direct.execution')::uuid,true,'00000000-0000-0000-0000-000000000751');
do $$begin
 begin perform app_private.tuktuk_company_finish_direct_execution_v3(current_setting('direct.execution')::uuid,gen_random_uuid());raise exception 'unverified finish';exception when invalid_parameter_value then null;end;
 if app_private.tuktuk_company_direct_itinerary_with_contents_v4(current_setting('direct.execution')::uuid)->'stops'->0->'products' is null then raise exception 'Active route missing content';end if;
end $$;
do $$declare p record; x uuid:=current_setting('direct.execution')::uuid; a uuid:='00000000-0000-0000-0000-000000000801';pr jsonb;iid uuid;sig uuid;photo uuid;key uuid;begin
 for p in select s.parcel_id from app_private.tuktuk_company_execution_links e join app_private.tuktuk_company_route_proof_stops s on s.proof_id=e.proof_id and s.route_id=e.route_id where e.id=x order by s.ordinal loop
  key:=gen_random_uuid();pr:=public.service_tuktuk_company_prepare_delivery(a,x,p.parcel_id,key);iid:=(pr->>'intent_id')::uuid;sig:=gen_random_uuid();photo:=gen_random_uuid();
  -- Disposable metadata only; real uploads need the byte-checking Edge proxy.
  insert into storage.objects values(sig,'marketplace-media',pr->>'signature_path','{"mimetype":"image/png","size":256}'),(photo,'marketplace-media',pr->>'photo_path','{"mimetype":"image/jpeg","size":512}');
  perform public.service_tuktuk_company_verify_delivery_asset(a,iid,'signature',sig,'image/png',256,repeat('a',64));
  begin perform public.tuktuk_company_confirm_delivery(x,p.parcel_id,iid,'Receptor fixture',gen_random_uuid());raise exception 'partial evidence accepted';exception when invalid_parameter_value then null;end;
  perform public.service_tuktuk_company_verify_delivery_asset(a,iid,'photo',photo,'image/jpeg',512,repeat('b',64));
  perform public.tuktuk_company_confirm_delivery(x,p.parcel_id,iid,'Receptor fixture',gen_random_uuid());
 end loop;
end $$;
do $$declare q jsonb;begin
 q:=app_private.tuktuk_company_direct_offer_list_v3(25);
 if q->0->>'state'<>'in_progress_company' then raise exception 'active list state %',q;end if;
 q:=app_private.tuktuk_company_direct_itinerary_with_status_v3(current_setting('direct.execution')::uuid);
 if exists(select 1 from jsonb_array_elements(q->'stops') z where z->>'delivered'<>'true') then raise exception 'receipt progress %',q;end if;
end $$;
-- New work disabled must not prevent verified existing custody from closing.
update app_private.tuktuk_company_direct_execution_policy_v3 set enabled=false;
update app_private.tuktuk_company_private_dispatch_policy_v2 set enabled=false;
do $$begin if not app_private.tuktuk_company_direct_driver_visible_v3() then raise exception 'in-flight custody hidden by disable';end if;end $$;
select app_private.tuktuk_company_finish_direct_execution_v3(current_setting('direct.execution')::uuid,'00000000-0000-0000-0000-000000000752');
do $$declare x uuid:=current_setting('direct.execution')::uuid;begin
 if app_private.tuktuk_company_finish_direct_execution_v3(x,'00000000-0000-0000-0000-000000000752')<>x then raise exception 'finish retry';end if;
 if (select count(*) from app_private.tuktuk_company_direct_net_due_v3 where execution_id=x)<>1 or not exists(select 1 from app_private.tuktuk_company_direct_net_due_v3 d join app_private.tuktuk_company_execution_links e on e.id=d.execution_id where d.execution_id=x and d.net_cup_cents=e.private_net_cup_cents) or exists(select 1 from app_private.tuktuk_company_route_occupancies_v3 where offer_id=current_setting('offer.v2.two')::uuid and released_at is null) then raise exception 'direct due or release failure';end if;
 if exists(select 1 from public.jobs) or exists(select 1 from public.job_assignments) or exists(select 1 from public.commission_reservations) or (select sum(real_delta) from public.wallet_transactions)<>2000 or has_function_privilege('authenticated','app_private.tuktuk_company_bind_direct_assignment_v3(uuid,uuid)','execute') then raise exception 'ordinary operation or grant leak';end if;
 begin perform app_private.tuktuk_company_direct_itinerary_v3(x);raise exception 'finished contact leak';exception when insufficient_privilege then null;end;
 begin perform app_private.tuktuk_company_direct_itinerary_with_contents_v4(x);raise exception 'Completed content leak';exception when insufficient_privilege then null;end;
end $$;
rollback;
\echo PASS: direct exact selected assignment, private itinerary, active occupancy, evidence-gated close and one net due with no ordinary jobs or wallet charges.
