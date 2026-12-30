\set ON_ERROR_STOP on
\ir ../../docs/security/tuktuk-company-direct-execution-candidate.sql
\ir ../../docs/security/tuktuk-company-direct-execution-api-candidate.sql
\ir ../../docs/security/tuktuk-company-helper-confirmation-candidate.sql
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
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000802',true);
do $$begin
 begin perform app_private.tuktuk_company_direct_itinerary_v3(current_setting('direct.execution')::uuid);raise exception 'other driver itinerary leak';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000801',true);
do $$begin
 begin perform app_private.tuktuk_company_start_direct_with_helper_v3(current_setting('direct.execution')::uuid,false,'00000000-0000-0000-0000-000000000751');raise exception 'start without helper';exception when insufficient_privilege then null;end;
end $$;
select app_private.tuktuk_company_start_direct_with_helper_v3(current_setting('direct.execution')::uuid,true,'00000000-0000-0000-0000-000000000751');
do $$begin
 begin perform app_private.tuktuk_company_finish_direct_execution_v3(current_setting('direct.execution')::uuid,gen_random_uuid());raise exception 'unverified finish';exception when invalid_parameter_value then null;end;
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
end $$;
rollback;
\echo PASS: direct exact selected assignment, private itinerary, active occupancy, evidence-gated close and one net due with no ordinary jobs or wallet charges.
