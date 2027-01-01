-- Same test SQL executed on PGlite locally and PostgreSQL 17 in CI.
select set_config('direct.job',public.direct_fixture_job(1)::text,false);
select set_config('direct.terminal',public.direct_fixture_job(2,'cancelled_by_customer')::text,false);
select set_config('direct.future',public.direct_fixture_job(3,'published',true)::text,false);
select set_config('direct.expired',public.direct_fixture_job(4,'published',false,true)::text,false);
select set_config('direct.test',public.direct_fixture_job(5,'published',false,false,true)::text,false);
select set_config('direct.second',public.direct_fixture_job(6)::text,false);
select set_config('direct.race',public.direct_fixture_job(7)::text,false);
insert into public.notification_outbox(project_id,user_id,kind,notification_date,dedupe_key,title,body,data)
 values ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000006','marketplace_job_available',current_date,'offer-1','Offer','Offer',jsonb_build_object('job_id',current_setting('direct.job')));
set role authenticated;
select set_config('app.test_actor','00000000-0000-4000-8000-000000000006',false);
do $$begin
 begin
  perform public.admin_assign_marketplace_job_attested_v1('00000000-0000-4000-8000-000000000001',current_setting('direct.job')::uuid,'00000000-0000-4000-8000-000000000002','veh-1',1000,'phone','Consentimiento sintético',true,gen_random_uuid());
  raise exception 'unauthorized assignment succeeded';
 exception when sqlstate '42501' then null;
 end;
end$$;
select set_config('app.test_actor','00000000-0000-4000-8000-000000000004',false);
do $$declare p uuid:='00000000-0000-4000-8000-000000000001'; d uuid:='00000000-0000-4000-8000-000000000002'; j uuid:=current_setting('direct.job')::uuid; x text; bad uuid;begin
 if not public.admin_marketplace_direct_assignment_ready_v1(p) then raise exception 'not ready';end if;
 if not exists(select 1 from jsonb_array_elements(public.admin_list_marketplace_direct_assignment_drivers_v1(p,j)) candidate where candidate->>'vehicle_id'='veh-1') then raise exception 'missing eligible driver';end if;
 begin
  perform public.admin_assign_marketplace_job_attested_v1(p,j,d,'veh-1',1000,'phone','Consentimiento sintético',false,gen_random_uuid());
  raise exception 'missing consent succeeded';
 exception when sqlstate '22023' then if sqlerrm<>'DIRECT_ASSIGNMENT_DRIVER_CONFIRMATION_REQUIRED' then raise;end if;end;
 begin
  perform public.admin_assign_marketplace_job_attested_v1(p,j,d,'veh-1',999,'phone','Consentimiento sintético',true,gen_random_uuid());
  raise exception 'changed price succeeded';
 exception when sqlstate '22023' then if sqlerrm<>'DIRECT_ASSIGNMENT_JOB_NOT_ELIGIBLE' then raise;end if;end;
 foreach x in array array['direct.terminal','direct.future','direct.expired','direct.test'] loop
  bad:=current_setting(x)::uuid;
  begin
   perform public.admin_assign_marketplace_job_attested_v1(p,bad,d,'veh-1',1000,'phone','Consentimiento sintético',true,gen_random_uuid());
   raise exception 'ineligible assignment succeeded %',x;
  exception when others then
   if sqlerrm not in ('DIRECT_ASSIGNMENT_JOB_NOT_ELIGIBLE','JOB_NOT_AVAILABLE','DIRECT_ASSIGNMENT_DRIVER_NOT_ELIGIBLE') then raise;end if;
  end;
 end loop;
 begin
  perform public.admin_assign_marketplace_job_attested_v1(p,j,'00000000-0000-4000-8000-000000000006','veh-invalid',1000,'phone','Consentimiento sintético',true,gen_random_uuid());
  raise exception 'incompatible driver succeeded';
 exception when others then if sqlerrm<>'VEHICLE_INCOMPATIBLE_WITH_SERVICE_REQUEST' then raise;end if;end;
 begin
  perform public.admin_assign_marketplace_job_attested_v1(p,j,'00000000-0000-4000-8000-000000000007','veh-3',1000,'phone','Consentimiento sintético',true,gen_random_uuid());
  raise exception 'insufficient wallet succeeded';
 exception when sqlstate '22023' then if sqlerrm<>'INSUFFICIENT_MARKETPLACE_WALLET_BALANCE' then raise;end if;end;
 if (public.admin_assign_marketplace_job_attested_v1(p,j,d,'veh-1',1000,'phone','Consentimiento sintético','true','00000000-0000-4000-8000-000000000090')->>'status')<>'accepted' then raise exception 'assign failed';end if;
 perform public.admin_assign_marketplace_job_attested_v1(p,j,d,'veh-1',1000,'phone','Consentimiento sintético',true,'00000000-0000-4000-8000-000000000090');
 begin
  perform public.admin_assign_marketplace_job_attested_v1(p,j,d,'veh-1',1000,'phone','Consentimiento cambiado',true,'00000000-0000-4000-8000-000000000090');
  raise exception 'mismatched replay succeeded';
 exception when others then if sqlerrm<>'IDEMPOTENCY_KEY_REUSED_WITH_DIFFERENT_OPERATION' then raise;end if;end;
end$$;
select set_config('app.test_actor','00000000-0000-4000-8000-000000000006',false);
do $$begin
 begin
 perform public.accept_job_v2(current_setting('direct.job')::uuid,'veh-2',gen_random_uuid());
 raise exception 'stale driver accept succeeded';
 exception when others then if sqlerrm<>'JOB_NOT_AVAILABLE' then raise;end if;end;
 -- Preserve legacy acceptance semantics for another published job.
 perform public.accept_job_v2(current_setting('direct.second')::uuid,'veh-2','00000000-0000-4000-8000-000000000091');
 perform public.accept_job_v2(current_setting('direct.second')::uuid,'veh-2','00000000-0000-4000-8000-000000000091');
end$$;
reset role;
-- A late wave must not reintroduce the public notification after assignment.
insert into public.notification_outbox(project_id,user_id,kind,notification_date,dedupe_key,title,body,data)
 values ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000006','marketplace_job_available',current_date,'late-offer','Offer','Offer',jsonb_build_object('job_id',current_setting('direct.job')));
do $$declare j uuid:=current_setting('direct.job')::uuid;begin
 if (select count(*) from public.job_assignments where job_id=j)<>1
 or (select count(*) from public.commission_reservations where job_id=j and amount=150)<>1
 or (select count(*) from public.job_events where job_id=j and action='admin_assign_attested' and actor_kind='admin' and actor_user_id='00000000-0000-4000-8000-000000000004' and metadata->>'driver_user_id'='00000000-0000-4000-8000-000000000002' and reason='Consentimiento sintético')<>1
 or (select count(*) from public.notification_outbox where data->>'job_id'=j::text and kind='marketplace_job_available' and delivery_status='skipped')<>1
 or exists(select 1 from public.notification_outbox where dedupe_key='late-offer')
 or (select count(*) from public.notification_outbox where data->>'job_id'=j::text and kind='marketplace_job_direct_assigned' and user_id='00000000-0000-4000-8000-000000000002')<>1
 or (select count(*) from public.jobs where id=j and final_price=1000 and status='accepted')<>1
 or (select status from app_private.marketplace_scheduled_assignments where id='00000000-0000-4000-8000-000000000070')<>'accepted'
 then raise exception 'assignment readback failed';end if;
 if has_function_privilege('anon','public.admin_assign_marketplace_job_attested_v1(uuid,uuid,uuid,text,numeric,text,text,boolean,uuid)','EXECUTE')
 or has_function_privilege('service_role','public.admin_assign_marketplace_job_attested_v1(uuid,uuid,uuid,text,numeric,text,text,boolean,uuid)','EXECUTE')
 or has_function_privilege('authenticated','app_private.accept_job_with_attested_actor_v1(uuid,text,uuid,boolean,uuid,uuid,numeric,text,text,boolean)','EXECUTE')
 then raise exception 'permission boundary failed';end if;
 -- Release synthetic availability solely for the PG17 concurrent test.
 update public.driver_vehicle_assignments set is_available=true where vehicle_id in ('veh-1','veh-2');
end$$;
