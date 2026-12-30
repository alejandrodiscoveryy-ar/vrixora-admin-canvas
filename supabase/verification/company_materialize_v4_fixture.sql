\set ON_ERROR_STOP on
\ir ../../docs/security/tuktuk-company-materialize-v4-candidate.sql
\ir ../migrations/20261230013235_tuktuk_company_osm_proof_disabled_v4.sql
\ir ../migrations/20261230124909_tuktuk_company_portal_progress_disabled_v5.sql
begin;
-- Synthetic current company actor from exact-baseline candidate chain only.
insert into app_private.tuktuk_company_access_pilots(company_id,project_id,manager_user_id,enabled) values(current_setting('vquote.ca')::uuid,'00000000-0000-0000-0000-000000000100','00000000-0000-0000-0000-000000000240',true);
insert into app_private.tuktuk_company_intake_policy_v3 values(current_setting('vquote.ca')::uuid,true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
select app_private.tuktuk_company_submit_intake_v3(current_setting('vquote.ca')::uuid,gen_random_uuid(),'[{"parcel_key":"PX","recipient_name":"Persona prueba","address":"Calle prueba","phone":"55550000","reference":"Esquina","weight_g":2000,"length_mm":150,"width_mm":200,"height_mm":150}]') intake \gset
select set_config('mat.intake',:'intake',true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
select app_private.tuktuk_company_review_intake_load_v3('00000000-0000-0000-0000-000000000100',:'intake',gen_random_uuid(),'[]');
select app_private.tuktuk_company_admin_save_route_draft_v4('00000000-0000-0000-0000-000000000100',:'intake',null,gen_random_uuid(),'Almacén ficticio',to_char((clock_timestamp()+interval '30 minutes') at time zone 'America/Havana','YYYY-MM-DD"T"HH24:MI'),'[{"vehicle_type":"triciclo","parcel_keys":["PX"]}]')->>'id' draft \gset
select set_config('mat.draft',:'draft',true);
do $$begin
 begin perform app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,gen_random_uuid());raise exception 'operator impersonated company';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$declare q jsonb; x jsonb;begin
 q:=app_private.tuktuk_company_portal_intake_progress_v4(current_setting('vquote.ca')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) a where a->>'id'=current_setting('mat.intake') and a->>'draft_id'=current_setting('mat.draft') and a->>'state'='route_draft_ready' and a->>'route_count'='1') then raise exception 'draft not visible to company %',q;end if;
 x:=app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'00000000-0000-0000-0000-000000000761');
 if x<>app_private.tuktuk_company_materialize_latest_draft_v4(current_setting('vquote.ca')::uuid,current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'00000000-0000-0000-0000-000000000761') then raise exception 'request retry';end if;
 if not exists(select 1 from public.tuktuk_company_parcels p join public.tuktuk_company_route_plan_parcels l on l.parcel_id=p.id where p.order_id=(x->>'order_id')::uuid and l.plan_id=(x->>'plan_id')::uuid and p.parcel_key='PX' and p.recipient_name='Persona prueba' and l.weight_g=2000) then raise exception 'exact materialization missing';end if;
 if exists(select 1 from app_private.tuktuk_company_order_quotes where order_id=(x->>'order_id')::uuid) then raise exception 'premature quote';end if;
 q:=app_private.tuktuk_company_portal_intake_progress_v4(current_setting('vquote.ca')::uuid,25);
 if not exists(select 1 from jsonb_array_elements(q) a where a->>'id'=current_setting('mat.intake') and a->>'state'='plan_confirmed') then raise exception 'confirmed plan not reflected';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 begin perform app_private.tuktuk_company_admin_save_route_draft_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,gen_random_uuid(),'Otro almacén',to_char((clock_timestamp()+interval '40 minutes') at time zone 'America/Havana','YYYY-MM-DD"T"HH24:MI'),'[{"vehicle_type":"moto","parcel_keys":["PX"]}]');raise exception 'materialized route revised';exception when invalid_parameter_value then null;end;
end $$;

-- Synthetic SQL proof contract; distances are test fixtures only. The trusted Edge graph is tested separately.
select app_private.tuktuk_company_review_osm_point_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'',23.1000,-82.3700,'Punto confirmado en prueba',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;p uuid;r uuid;b uuid;pr uuid;inp jsonb;geo jsonb;
 c uuid:=current_setting('vquote.ca')::uuid; a uuid:='00000000-0000-0000-0000-000000000240';
 ih text:='6d69c4a1b23f974cd94600b1373745eccaebee418659d8a7d6016394964ba40d';gh text:='44d6a9eca010ea655c257243ed04360050f688bb51f384abadff8a578c8eab4d';
 pick jsonb:='{"lat":23.10,"lon":-82.37,"source":"operator_confirmed","label":"Operador"}';
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select id into strict p from public.tuktuk_company_parcels where order_id=m.order_id;
 select id into strict r from public.tuktuk_company_routes where order_id=m.order_id;
 inp:=app_private.tuktuk_company_osm_input_v4(a,c,m.order_id,m.plan_id);
 if jsonb_array_length(public.service_tuktuk_company_osm_capacity_refs_v4(a,c,m.order_id,m.plan_id))<>1 then raise exception 'capacity route coverage';end if;
 if (inp->'pickup_review'->>'lat')::numeric<>23.1 then raise exception 'review not read back';end if;
 geo:=jsonb_build_array(jsonb_build_object('parcel_id',p,'lat',23.101,'lon',-82.371,'source','openstreetmap','label','Dirección exacta de prueba'));
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,geo,'wrong',gh);raise exception 'untrusted hash accepted';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,jsonb_set(pick,'{lat}','23.12'),geo,ih,gh);raise exception 'reviewed point changed';exception when invalid_parameter_value then null;end;
 begin perform public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,jsonb_set(geo,'{0,source}','"operator_confirmed"'),ih,gh);raise exception 'unreviewed operator point accepted';exception when invalid_parameter_value then null;end;
 b:=public.service_tuktuk_company_record_osm_geocodes_v4(a,c,m.order_id,m.plan_id,pick,geo,ih,gh);
 if not exists(select 1 from app_private.tuktuk_company_geocode_batches x where x.id=b and x.expires_at>x.created_at+interval '15 minutes') then raise exception 'daily proof duration missing';end if;
 pr:=public.service_tuktuk_company_record_osm_route_proof_v4(a,c,m.order_id,m.plan_id,b,jsonb_build_array(jsonb_build_object('route_id',r,'capacity_reference_vehicle_id','fixture-tricycle','legs',jsonb_build_array(jsonb_build_object('parcel_id',p,'distance_m',220,'duration_seconds',60)),'geometry',jsonb_build_array(jsonb_build_object('lat',23.10,'lon',-82.37),jsonb_build_object('lat',23.101,'lon',-82.371)))));
 if public.service_tuktuk_company_existing_osm_proof_v4(a,c,m.order_id,m.plan_id) is distinct from pr then raise exception 'proof retry lookup failed';end if;
 if not exists(select 1 from app_private.tuktuk_company_route_proofs x where x.id=pr and x.provider='openstreetmap' and x.expires_at>x.created_at+interval '15 minutes') then raise exception 'osm proof missing';end if;
 perform app_private.tuktuk_company_verified_proof(a,c,m.order_id,m.plan_id,pr,true);
 if has_function_privilege('authenticated','public.service_tuktuk_company_record_osm_route_proof_v4(uuid,uuid,uuid,uuid,uuid,jsonb)','execute') or has_function_privilege('service_role','public.service_tuktuk_company_record_osm_route_proof_v4(uuid,uuid,uuid,uuid,uuid,jsonb)','execute') then raise exception 'premature caller grant';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$begin
 begin perform app_private.tuktuk_company_review_osm_point_v4('00000000-0000-0000-0000-000000000100',current_setting('mat.intake')::uuid,current_setting('mat.draft')::uuid,'',23.102,-82.370,'Cambio tardío',gen_random_uuid());raise exception 'review changed after proof';exception when invalid_parameter_value then null;end;
end $$;


select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',true);
do $$
declare m app_private.tuktuk_company_intake_v4_materializations%rowtype; f uuid; c uuid:=current_setting('vquote.ca')::uuid; r jsonb; q uuid; x jsonb;
begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 select id into strict f from app_private.tuktuk_company_route_proofs where order_id=m.order_id;
 r:=app_private.tuktuk_company_portal_progress_v5(c,25);
 if not exists(select 1 from jsonb_array_elements(r) a where a->>'id'=m.intake_id::text and a->>'state'='plan_confirmed' and a->>'order_id'=m.order_id::text) then raise exception 'plan progress unavailable';end if;
 x:=app_private.tuktuk_company_portal_quote_action_v5(c,m.intake_id,'quote',f,'00000000-0000-0000-0000-000000000981');
 q:=(x->>'quote_id')::uuid;
 if q is null or (x->>'cup_cents')::bigint<=0 or x ? 'driver_net_cup_cents' or x ? 'commission_cup_cents' then raise exception 'quote projection unsafe %',x;end if;
 if not exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_portal_progress_v5(c,25)) a where a->>'quote_id'=q::text and a->>'state'='quote_ready') then raise exception 'quote not listed';end if;
 x:=app_private.tuktuk_company_portal_quote_action_v5(c,m.intake_id,'accept_quote',q,'00000000-0000-0000-0000-000000000982');
 if x->>'accepted'<>'true' then raise exception 'quote acceptance missing';end if;
 if not exists(select 1 from jsonb_array_elements(app_private.tuktuk_company_portal_progress_v5(c,25)) a where a->>'quote_id'=q::text and a->>'state'='quote_accepted') then raise exception 'acceptance not listed';end if;
 if public.tuktuk_company_portal_receipts_v5(c,m.intake_id)<>'[]'::jsonb then raise exception 'unexpected receipt';end if;
 if has_function_privilege('authenticated','public.tuktuk_company_portal_quote_action_v5(uuid,uuid,text,uuid,uuid)','execute') then raise exception 'premature grant';end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',true);
do $$declare m app_private.tuktuk_company_intake_v4_materializations%rowtype;r jsonb;begin
 select * into strict m from app_private.tuktuk_company_intake_v4_materializations where intake_id=current_setting('mat.intake')::uuid;
 r:=public.admin_tuktuk_company_dispatch_routes_v5('00000000-0000-0000-0000-000000000100',m.order_id);
 if jsonb_array_length(r->'routes')<>1 or r->'routes'->0->>'offer_id' is not null then raise exception 'unexpected admin route %',r;end if;
 begin perform app_private.tuktuk_company_portal_quote_action_v5(current_setting('vquote.ca')::uuid,m.intake_id,'quote',gen_random_uuid(),gen_random_uuid());raise exception 'admin impersonation';exception when insufficient_privilege then null;end;
end $$;

rollback;
\echo PASS: real intake plus latest admin plan becomes exact company-owned draft; no impersonation, charge, quote or native service.
