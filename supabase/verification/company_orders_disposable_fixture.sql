\set ON_ERROR_STOP on
-- Run after company_access_disposable_fixture.sql in the SAME disposable PostgreSQL database.
\ir ../../docs/security/tuktuk-company-orders-candidate.sql
reset role;
update public.project_exchange_settings set rate_updated_at=now(),current_rate=970;
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-000000000218','print@example.test',now()),
 ('00000000-0000-0000-0000-000000000219','beta@example.test',now());
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
-- Synthetic contract only, no production company creation.
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',null,'Print Market',250,1500,300000)->>'company_id' as print_company \gset
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',null,'Empresa Beta',300,2000)->>'company_id' as beta_company \gset
select public.tuktuk_company_invite(:'print_company','print@example.test',48) as print_invite \gset
select public.tuktuk_company_invite(:'beta_company','beta@example.test',48) as beta_invite \gset
select set_config('orders.print',:'print_company',false),set_config('orders.beta',:'beta_company',false);
do $$declare q jsonb;
begin
 q:=public.tuktuk_company_price_preview(current_setting('orders.print')::uuid,5,2);
 if q->>'cup_cents'<>'1812500' or q->>'usd_cents'<>'1250' or q->>'helper_gross_cup_cents'<>'600000'
   or q->>'commission_cup_cents'<>'271875' or q->>'driver_net_cup_cents'<>'1540625'
   or q->>'net_cup_cents'<>'1540625' then raise exception 'preview helper split incorrect: %',q;end if;
 begin perform public.tuktuk_company_price_preview(current_setting('orders.print')::uuid,5);raise exception 'preview accepted unspecified routes with helper';exception when invalid_parameter_value then null;end;
 q:=public.tuktuk_company_price_preview(current_setting('orders.beta')::uuid,1);
 if q->>'cup_cents'<>'291000' or q->>'helper_gross_cup_cents'<>'0' then raise exception 'default helper incorrect';end if;
end $$;

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000218',false);
select public.tuktuk_company_claim(:'print_invite');
select set_config('orders.deliveries','[
 {"parcel_key":"P1","recipient_name":"Receptor ficticio P1","address":"Calle 1","phone":"+53 5555-0001","alternate_phone":"+53 5555-1001","reference":"Puerta azul"},
 {"parcel_key":"P2","recipient_name":"Receptor ficticio P2","address":"Calle 2","phone":"55550002","reference":"Entrada dos"},
 {"parcel_key":"P3","recipient_name":"Receptor ficticio P3","address":"Calle 3","phone":"55550003","reference":"Entrada tres"},
 {"parcel_key":"P4","recipient_name":"Receptor ficticio P4","address":"Calle 4","phone":"55550004","reference":"Entrada cuatro"},
 {"parcel_key":"P5","recipient_name":"Receptor ficticio P5","address":"Calle 5","phone":"55550005","reference":"Entrada cinco"}]',false),
set_config('orders.routes','[{"vehicle_type":"triciclo","parcel_keys":["P1","P2","P3"]},{"vehicle_type":"moto","parcel_keys":["P4","P5"]}]',false);

do $$declare c uuid:=current_setting('orders.print')::uuid; ds jsonb:=current_setting('orders.deliveries')::jsonb; rs jsonb:=current_setting('orders.routes')::jsonb;
begin
 begin perform public.tuktuk_company_create_order(c,gen_random_uuid(),ds#-'{0,recipient_name}',rs);raise exception 'missing name accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_create_order(c,gen_random_uuid(),jsonb_set(ds,'{0,alternate_phone}','"invalid"'),rs);raise exception 'invalid alternate accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_create_order(c,gen_random_uuid(),ds#-'{0,address}',rs);raise exception 'missing address accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_create_order(c,gen_random_uuid(),ds#-'{0,phone}',rs);raise exception 'missing phone accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_create_order(c,gen_random_uuid(),jsonb_set(ds,'{0,phone}','"none"'),rs);raise exception 'invalid phone accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_create_order(c,gen_random_uuid(),jsonb_set(ds,'{0,reference}','"   "'),rs);raise exception 'blank reference accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_create_order(c,gen_random_uuid(),jsonb_set(ds,'{0,cup_cents}','1'),rs);raise exception 'client price accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_create_order(c,gen_random_uuid(),ds,jsonb_set(rs,'{0,delivery_count}','1'));raise exception 'client count accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_create_order(c,gen_random_uuid(),ds,jsonb_set(rs,'{1,parcel_keys,0}','"P1"'));raise exception 'duplicate route assignment accepted';exception when unique_violation then null;end;
 begin perform public.tuktuk_company_create_order(c,gen_random_uuid(),ds,jsonb_set(rs,'{1,parcel_keys,0}','"unknown"'));raise exception 'unknown parcel accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_create_order(c,gen_random_uuid(),ds,rs#-'{1,parcel_keys,0}');raise exception 'unassigned parcel accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_create_order(c,gen_random_uuid(),ds||jsonb_build_array(ds->0),rs);raise exception 'duplicate parcel accepted';exception when unique_violation then null;end;
 begin perform public.tuktuk_company_create_order(current_setting('orders.beta')::uuid,gen_random_uuid(),ds,rs);raise exception 'cross-company creation';exception when insufficient_privilege then null;end;
 if exists(select 1 from public.tuktuk_company_orders) then raise exception 'invalid orders partially persisted';end if;
end $$;

select public.tuktuk_company_create_order(:'print_company','00000000-0000-0000-0000-000000000301',current_setting('orders.deliveries')::jsonb,current_setting('orders.routes')::jsonb) as print_order \gset
select set_config('orders.print_order',:'print_order',false);
do $$declare c uuid:=current_setting('orders.print')::uuid; o uuid:=current_setting('orders.print_order')::uuid;
begin
 if public.tuktuk_company_create_order(c,'00000000-0000-0000-0000-000000000301',current_setting('orders.deliveries')::jsonb,current_setting('orders.routes')::jsonb)<>o then raise exception 'request retry did not return original order';end if;
 begin perform public.tuktuk_company_create_order(c,'00000000-0000-0000-0000-000000000301',jsonb_set(current_setting('orders.deliveries')::jsonb,'{0,reference}','"Cambio"'),current_setting('orders.routes')::jsonb);raise exception 'changed idempotent payload accepted';exception when invalid_parameter_value then null;end;
 if (select count(*) from public.tuktuk_company_orders)<>1 or (select count(*) from public.tuktuk_company_parcels)<>5 or (select count(*) from public.tuktuk_company_routes)<>2 or (select count(*) from public.tuktuk_company_route_stops)<>5 then raise exception 'order route persistence wrong';end if;
 if not exists(select 1 from public.tuktuk_company_parcels where parcel_key='P1' and phone='+5355550001' and reference='Puerta azul') then raise exception 'contact persistence wrong';end if;
 begin update public.tuktuk_company_parcels set address='changed';raise exception 'member wrote raw parcel';exception when insufficient_privilege then null;end;
 begin perform 1 from app_private.tuktuk_company_order_quotes;raise exception 'member read internal quote';exception when insufficient_privilege then null;end;
 if has_function_privilege('authenticated','app_private.tuktuk_company_order_rate(uuid)','EXECUTE') or has_function_privilege('authenticated','app_private.tuktuk_company_order_lock(uuid)','EXECUTE') then raise exception 'private helpers directly executable';end if;
end $$;

select public.tuktuk_company_quote_order(:'print_company',:'print_order','00000000-0000-0000-0000-000000000311')->>'quote_id' as print_old_quote \gset
select set_config('orders.old_quote',:'print_old_quote',false);
do $$declare q jsonb;
begin
 q:=public.tuktuk_company_quote_order(current_setting('orders.print')::uuid,current_setting('orders.print_order')::uuid,'00000000-0000-0000-0000-000000000311');
 if q->>'quote_id'<>current_setting('orders.old_quote') or q->>'delivery_count'<>'5' or q->>'route_count'<>'2'
  or q->>'exchange_source'<>'elTOQUE' or q->>'cup_cents'<>'1812500' or q->>'helper_cup_cents_per_route'<>'300000' or q->>'helper_gross_cup_cents'<>'600000'
  or q ? 'commission_bps' or q ? 'commission_cup_cents' or q ? 'helper_net_cup_cents' then raise exception 'quote snapshot or company privacy incorrect: %',q;end if;
 if jsonb_array_length(q->'routes')<>2 or q->'routes'->0->>'gross_cup_cents'<>'1027500'
   or q->'routes'->1->>'gross_cup_cents'<>'785000'
   or exists(select 1 from jsonb_array_elements(q->'routes') x where x ? 'commission_cup_cents' or x ? 'driver_net_cup_cents') then
   raise exception 'company route quote visibility/scope incorrect: %',q;end if;
end $$;

reset role;
-- A fresh rate event invalidates a not-yet-accepted quote, even if the contract has not changed.
update public.project_exchange_settings set current_rate=975,rate_updated_at=now();
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000218',false);
do $$begin
 begin perform public.tuktuk_company_accept_quote(current_setting('orders.print')::uuid,current_setting('orders.print_order')::uuid,current_setting('orders.old_quote')::uuid,gen_random_uuid());raise exception 'stale rate quote accepted';exception when invalid_parameter_value then null;end;
end $$;

reset role;
update public.project_exchange_settings set current_rate=970,rate_updated_at=now();
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000218',false);
select public.tuktuk_company_quote_order(:'print_company',:'print_order','00000000-0000-0000-0000-000000000312')->>'quote_id' as print_quote \gset
select set_config('orders.print_quote',:'print_quote',false);
select public.tuktuk_company_accept_quote(:'print_company',:'print_order',:'print_quote','00000000-0000-0000-0000-000000000321') as accepted \gset
select set_config('orders.accepted',:'accepted',false);
do $$declare c uuid:=current_setting('orders.print')::uuid; o uuid:=current_setting('orders.print_order')::uuid; q uuid:=current_setting('orders.print_quote')::uuid;
begin
 if public.tuktuk_company_accept_quote(c,o,q,'00000000-0000-0000-0000-000000000321')<>current_setting('orders.accepted')::jsonb then raise exception 'accept retry differs';end if;
 begin perform public.tuktuk_company_accept_quote(c,o,q,gen_random_uuid());raise exception 'double acceptance accepted';exception when object_not_in_prerequisite_state then null;end;
 begin perform public.tuktuk_company_accept_quote(c,o,current_setting('orders.old_quote')::uuid,'00000000-0000-0000-0000-000000000321');raise exception 'accept idempotency key reused for other quote';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_quote_order(c,o,gen_random_uuid());raise exception 'accepted order quoted again';exception when object_not_in_prerequisite_state then null;end;
end $$;

-- Other tenant has independent quote, assignments and zero helper.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000219',false);
select public.tuktuk_company_claim(:'beta_invite');
do $$begin
 if exists(select 1 from public.tuktuk_company_orders) or exists(select 1 from public.tuktuk_company_parcels) or exists(select 1 from public.tuktuk_company_routes) or exists(select 1 from public.tuktuk_company_route_stops) then raise exception 'cross-company row visibility';end if;
 begin perform public.tuktuk_company_quote_order(current_setting('orders.beta')::uuid,current_setting('orders.print_order')::uuid,gen_random_uuid());raise exception 'cross-company quote accepted';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_accept_quote(current_setting('orders.beta')::uuid,current_setting('orders.print_order')::uuid,current_setting('orders.print_quote')::uuid,gen_random_uuid());raise exception 'cross-company acceptance accepted';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_order_quote_history(current_setting('orders.print')::uuid,current_setting('orders.print_order')::uuid);raise exception 'cross-company history accepted';exception when insufficient_privilege then null;end;
end $$;
select public.tuktuk_company_create_order(:'beta_company','00000000-0000-0000-0000-000000000301',jsonb_build_array(current_setting('orders.deliveries')::jsonb->0),'[{"vehicle_type":"moto","parcel_keys":["P1"]}]'::jsonb) as beta_order \gset
select set_config('orders.beta_order',:'beta_order',false);
select public.tuktuk_company_quote_order(:'beta_company',:'beta_order','00000000-0000-0000-0000-000000000311')->>'quote_id' as beta_quote \gset
select set_config('orders.beta_quote',:'beta_quote',false);
do $$begin
 if (select count(*) from public.tuktuk_company_orders)<>1 or (select count(*) from public.tuktuk_company_parcels)<>1 or (select count(*) from public.tuktuk_company_route_stops)<>1 then raise exception 'beta order isolation failed';end if;
 if public.tuktuk_company_quote_order(current_setting('orders.beta')::uuid,current_setting('orders.beta_order')::uuid,'00000000-0000-0000-0000-000000000311')->>'cup_cents'<>'291000' then raise exception 'beta quote total wrong';end if;
end $$;

-- Administration may see accounting, never new parcel/phone/route records by commercial role alone.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
do $$declare h jsonb; q jsonb;
begin
 if exists(select 1 from public.tuktuk_company_orders) or exists(select 1 from public.tuktuk_company_parcels) or exists(select 1 from public.tuktuk_company_routes) then raise exception 'commercial manager received operational data';end if;
 h:=public.tuktuk_company_order_quote_history(current_setting('orders.print')::uuid,current_setting('orders.print_order')::uuid);
 if jsonb_array_length(h)<>2 then raise exception 'quote history lost';end if;
 select x into q from jsonb_array_elements(h) x where x->>'quote_id'=current_setting('orders.print_quote');
 if q->>'cup_cents'<>'1812500' or q->>'commission_cup_cents'<>'271875' or q->>'driver_net_cup_cents'<>'1540625'
   or q->>'net_cup_cents'<>'1540625' or q->>'accepted_at' is null then raise exception 'internal accepted snapshot mismatch: %',q;end if;
 if q->'routes'->0->>'commission_cup_cents'<>'154125' or q->'routes'->0->>'driver_net_cup_cents'<>'873375'
  or q->'routes'->1->>'commission_cup_cents'<>'117750' or q->'routes'->1->>'driver_net_cup_cents'<>'667250' then
   raise exception 'internal route allocation mismatch: %',q;end if;
 begin perform public.tuktuk_company_accept_quote(current_setting('orders.print')::uuid,current_setting('orders.print_order')::uuid,current_setting('orders.print_quote')::uuid,gen_random_uuid());raise exception 'commercial manager accepted as client';exception when insufficient_privilege then null;end;
end $$;
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',:'print_company','Print Market',275,1600,400000);
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',:'print_company','Print Market',280,1700);
do $$declare h jsonb;
begin
 h:=public.tuktuk_company_contract_history(current_setting('orders.print')::uuid);
 if h->0->>'helper_cup_cents'<>'400000' or h->1->>'helper_cup_cents'<>'400000' or h->2->>'helper_cup_cents'<>'300000' then raise exception 'versioned helper edit/default behavior wrong: %',h;end if;
end $$;
select public.tuktuk_company_save_contract('00000000-0000-0000-0000-000000000100',:'beta_company','Empresa Beta',320,1800);

-- Stale contract alone invalidates beta quote. Accepted Print Market quote stays frozen.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000219',false);
do $$begin
 begin perform public.tuktuk_company_accept_quote(current_setting('orders.beta')::uuid,current_setting('orders.beta_order')::uuid,current_setting('orders.beta_quote')::uuid,gen_random_uuid());raise exception 'stale contract accepted';exception when invalid_parameter_value then null;end;
end $$;
reset role;
update public.project_exchange_settings set current_rate=999,rate_updated_at=now();
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000218',false);
do $$declare h jsonb; q jsonb;
begin
 q:=public.tuktuk_company_accept_quote(current_setting('orders.print')::uuid,current_setting('orders.print_order')::uuid,current_setting('orders.print_quote')::uuid,'00000000-0000-0000-0000-000000000321');
 if q<>current_setting('orders.accepted')::jsonb then raise exception 'accepted contract/rate snapshot changed';end if;
 h:=public.tuktuk_company_order_quote_history(current_setting('orders.print')::uuid,current_setting('orders.print_order')::uuid);
 if exists(select 1 from jsonb_array_elements(h) x where x ? 'commission_cup_cents' or x ? 'helper_net_cup_cents') then raise exception 'company history leaked commission';end if;
end $$;

-- Fractional-cent route commission is allocated cumulatively, not independently rounded.
select public.tuktuk_company_create_order(:'print_company','00000000-0000-0000-0000-000000000302',
 (select jsonb_agg(x) from (select value as x from jsonb_array_elements(current_setting('orders.deliveries')::jsonb) limit 3) subset),
 '[{"vehicle_type":"moto","parcel_keys":["P1"]},{"vehicle_type":"moto","parcel_keys":["P2"]},{"vehicle_type":"moto","parcel_keys":["P3"]}]'::jsonb) as round_order \gset
select public.tuktuk_company_quote_order(:'print_company',:'round_order','00000000-0000-0000-0000-000000000313')->>'quote_id' as round_quote \gset
select set_config('orders.round_quote',:'round_quote',false);
reset role;
do $$declare fees bigint[];
begin
 select array_agg(commission_cup_cents order by ordinal) into fees from app_private.tuktuk_company_quote_route_lines
 where quote_id=current_setting('orders.round_quote')::uuid;
 if fees is distinct from array[115552,115553,115552]::bigint[] then raise exception 'rounding residue allocation wrong: %',fees;end if;
 if (select commission_cup_cents from app_private.tuktuk_company_order_quotes where id=current_setting('orders.round_quote')::uuid)<>346657 then raise exception 'aggregate commission rounding wrong';end if;
end $$;

-- Privileged accidental update still fails via immutable history trigger.
do $$begin
 begin update app_private.tuktuk_company_order_quotes set cup_cents=cup_cents;raise exception 'quote changed';exception when object_not_in_prerequisite_state then null;end;
 begin delete from app_private.tuktuk_company_quote_acceptances;raise exception 'acceptance deleted';exception when object_not_in_prerequisite_state then null;end;
 begin update app_private.tuktuk_company_quote_route_lines set driver_net_cup_cents=0;raise exception 'route quote modified';exception when object_not_in_prerequisite_state then null;end;
 begin update public.tuktuk_company_route_stops set ordinal=ordinal;raise exception 'accepted plan mutable';exception when object_not_in_prerequisite_state then null;end;
 if (select count(*) from app_private.tuktuk_company_quote_acceptances)<>1 then raise exception 'acceptance count invalid';end if;
 if has_table_privilege('anon','public.tuktuk_company_orders','SELECT') or has_table_privilege('service_role','app_private.tuktuk_company_order_quotes','UPDATE')
  or has_table_privilege('authenticated','app_private.tuktuk_company_quote_route_lines','SELECT')
  or has_function_privilege('anon','public.tuktuk_company_create_order(uuid,uuid,jsonb,jsonb)','EXECUTE')
  or has_function_privilege('anon','public.tuktuk_company_accept_quote(uuid,uuid,uuid,uuid)','EXECUTE') then raise exception 'unsafe grants';end if;
end $$;

-- Revocation invalidates access immediately, even an existing idempotent request.
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000201',false);
select public.tuktuk_company_revoke_member(:'print_company','00000000-0000-0000-0000-000000000218');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000218',false);
do $$begin
 if exists(select 1 from public.tuktuk_company_orders) or exists(select 1 from public.tuktuk_company_parcels) then raise exception 'revoked member kept order access';end if;
 begin perform public.tuktuk_company_accept_quote(current_setting('orders.print')::uuid,current_setting('orders.print_order')::uuid,current_setting('orders.print_quote')::uuid,'00000000-0000-0000-0000-000000000321');raise exception 'revoked retry succeeded';exception when insufficient_privilege then null;end;
end $$;
reset role;
\echo Orders, unique routes, tenant isolation, contacts, immutable quote/acceptance, commission on total gross and driver net and idempotency passed.
