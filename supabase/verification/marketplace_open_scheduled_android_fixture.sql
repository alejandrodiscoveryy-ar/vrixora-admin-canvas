\ir ../migrations/20261231200400_marketplace_open_scheduled_android_control.sql
-- Native-specific gate; the canonical Web fixture remains unchanged after rollback.
begin;
create or replace function app_private.marketplace_scheduled_pilot_member(p uuid,u uuid,r text) returns boolean language sql stable as $$
 select case when r='driver' then u='00000000-0000-4000-8000-000000000030'::uuid
 else exists(select 1 from public.project_members m where m.project_id=p and m.user_id=u and m.role in ('admin','owner') and r='admin') end
$$;
do $android$
declare
 p constant uuid:='00000000-0000-4000-8000-000000000001';
 owner_id constant uuid:='00000000-0000-4000-8000-000000000010';
 support constant uuid:='00000000-0000-4000-8000-000000000011';
 d1 constant uuid:='00000000-0000-4000-8000-000000000030';
 d2 constant uuid:='00000000-0000-4000-8000-000000000031';
 offer uuid; ck uuid:=gen_random_uuid(); res jsonb; job uuid; fees integer;
begin
 select id into strict offer from public.fixture_offer_ids where name='concurrent';
 if has_function_privilege('anon','public.admin_set_open_scheduled_android_policy(uuid,text,integer,text)','execute')
 or has_function_privilege('anon','public.driver_claim_marketplace_open_scheduled_android_offer(uuid,text,uuid)','execute')
 or has_table_privilege('authenticated','app_private.marketplace_open_scheduled_android_policy','update')
 then raise exception 'unsafe grants';end if;
 perform set_config('request.jwt.claim.sub',support::text,true);
 if public.admin_get_open_scheduled_android_policy(p) is not null then raise exception 'support read';end if;
 begin
  perform public.admin_set_open_scheduled_android_policy(p,'pilot',0,'fixture pilot');
  raise exception 'support write';
 exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 if public.admin_get_open_scheduled_android_policy(p)<>jsonb_build_object('mode','off','revision',0) then raise exception 'default not off';end if;
 begin
  perform public.admin_set_open_scheduled_android_policy(p,'enabled',0,'skip pilot');
  raise exception 'skipped pilot';
 exception when sqlstate '22023' then null;end;
 perform set_config('request.jwt.claim.sub',d1::text,true);
 if public.driver_marketplace_open_scheduled_android_ready() or jsonb_array_length(public.driver_list_marketplace_open_scheduled_android_offers())<>0
 or not public.driver_marketplace_open_scheduled_ready() then raise exception 'off affects Web or exposes Android';end if;
 begin
  perform public.driver_claim_marketplace_open_scheduled_android_offer(offer,'v1',ck);raise exception 'off claimed';
 exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 perform public.admin_set_open_scheduled_android_policy(p,'pilot',0,'fixture pilot');
 begin
  perform public.admin_set_open_scheduled_android_policy(p,'off',0,'stale revision');
  raise exception 'stale toggle';
 exception when serialization_failure then null;end;
 perform set_config('request.jwt.claim.sub',d2::text,true);
 if public.driver_marketplace_open_scheduled_android_ready() or jsonb_array_length(public.driver_list_marketplace_open_scheduled_android_offers())<>0
 then raise exception 'pilot leaked';end if;
 begin
  perform public.driver_claim_marketplace_open_scheduled_android_offer(offer,'v2',ck);raise exception 'nonpilot claimed';
 exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',d1::text,true);
 if not public.driver_marketplace_open_scheduled_android_ready() or
 public.driver_list_marketplace_open_scheduled_android_offers() is distinct from public.driver_list_marketplace_open_scheduled_offers()
 then raise exception 'pilot list';end if;
 select count(*) into fees from public.commission_reservations;
 res:=public.driver_claim_marketplace_open_scheduled_android_offer(offer,'v1',ck);
 job:=(res->>'job_id')::uuid;
 if res->>'status'<>'accepted' or (select count(*) from public.commission_reservations)<>fees+1 then raise exception 'canonical claim fee';end if;
 res:=public.driver_claim_marketplace_open_scheduled_android_offer(offer,'v1',ck);
 if res->>'job_id'<>job::text or res->>'repeated'<>'true' or (select count(*) from public.commission_reservations)<>fees+1 then raise exception 'duplicate claim';end if;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 perform public.admin_set_open_scheduled_android_policy(p,'enabled',1,'fixture test validated');
 perform set_config('request.jwt.claim.sub',d2::text,true);
 if not public.driver_marketplace_open_scheduled_android_ready() then raise exception 'general enabled not ready';end if;
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 perform public.admin_set_open_scheduled_android_policy(p,'off',2,'fixture pause');
 if (select count(*) from app_private.marketplace_open_scheduled_android_policy_audit where project_id=p)<>3 then raise exception 'audit missing';end if;
 perform set_config('request.jwt.claim.sub',d1::text,true);
 if public.driver_marketplace_open_scheduled_android_ready() or
 not exists(select 1 from jsonb_array_elements(public.driver_list_my_open_scheduled_reservations()) r where r->>'job_id'=job::text)
 then raise exception 'off lost accepted reservation';end if;
 raise notice 'Android off/pilot/all/rollback, owner only, canonical idempotency, fee and Web isolation verified';
end
$android$;
rollback;
