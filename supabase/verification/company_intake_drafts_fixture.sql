\set ON_ERROR_STOP on
\ir ../../docs/security/tuktuk-company-intake-drafts-v1-candidate.sql
\ir ../../docs/security/tuktuk-company-portal-intake-detail-v4-candidate.sql
-- Prior disposable contents fixture ended with intake policy disabled.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
do $$begin
 if has_function_privilege('authenticated','public.tuktuk_company_intake_draft_open_v1(uuid,uuid)','execute')
 or has_function_privilege('authenticated','public.tuktuk_company_portal_intake_detail_v4(uuid,uuid)','execute')
 or has_table_privilege('authenticated','app_private.tuktuk_company_intake_draft_items_v1','select,insert,update,delete')
 or has_function_privilege('anon','public.tuktuk_company_intake_draft_submit_v1(uuid,uuid,integer,uuid)','execute')
 then raise exception 'Unexpected draft release';end if;
 begin perform app_private.tuktuk_company_intake_draft_open_v1(current_setting('intake.company')::uuid,gen_random_uuid());raise exception 'Disabled draft accepted';exception when insufficient_privilege then null;end;
end $$;
update app_private.tuktuk_company_intake_policy_v3 set enabled=true;
-- Isolated fixture grants only, not production or candidate grants.
grant execute on function app_private.tuktuk_company_intake_draft_open_v1(uuid,uuid),public.tuktuk_company_intake_draft_open_v1(uuid,uuid),app_private.tuktuk_company_intake_draft_read_v1(uuid,uuid),public.tuktuk_company_intake_draft_read_v1(uuid,uuid),app_private.tuktuk_company_intake_draft_apply_v1(uuid,uuid,integer,uuid,text,jsonb),public.tuktuk_company_intake_draft_apply_v1(uuid,uuid,integer,uuid,text,jsonb),app_private.tuktuk_company_intake_draft_submit_v1(uuid,uuid,integer,uuid),public.tuktuk_company_intake_draft_submit_v1(uuid,uuid,integer,uuid),app_private.tuktuk_company_portal_intake_detail_v4(uuid,uuid),public.tuktuk_company_portal_intake_detail_v4(uuid,uuid) to authenticated;
set role authenticated;
select public.tuktuk_company_intake_draft_open_v1(current_setting('intake.company')::uuid,'00000000-0000-0000-0000-000000000601')->>'draft_id' draft \gset
select set_config('draft.id',:'draft',false);
do $$declare company uuid:=current_setting('intake.company')::uuid;d uuid:=current_setting('draft.id')::uuid;q jsonb;payload jsonb;other jsonb;c jsonb:=current_setting('intake.contents')::jsonb->0;delivery jsonb:=current_setting('intake.deliveries')::jsonb->0;k uuid:='00000000-0000-0000-0000-000000000602';begin
 q:=public.tuktuk_company_intake_draft_open_v1(company,gen_random_uuid());
 if q->>'draft_id' is distinct from d::text or q->>'revision' is distinct from '0' or q->'deliveries' is distinct from '[]'::jsonb then raise exception 'Open draft duplicated';end if;
 delivery:=jsonb_build_object('alternate_phone',null,'weight_g',null,'width_mm',null,'height_mm',null)||delivery||'{"window_from":"08:30","window_until":"12:00"}'::jsonb;
 payload:=jsonb_build_object('delivery',delivery,'contents',c);
 q:=public.tuktuk_company_intake_draft_apply_v1(company,d,0,k,'upsert',payload);
 if q->>'revision' is distinct from '1' or q->'deliveries'->0 is distinct from delivery or q->'contents'->0 is distinct from c then raise exception 'Saved item mismatch';end if;
 if q is distinct from public.tuktuk_company_intake_draft_read_v1(company,d) then raise exception 'Session reload mismatch';end if;
 if q is distinct from public.tuktuk_company_intake_draft_apply_v1(company,d,0,k,'upsert',payload) then raise exception 'Replay changed';end if;
 begin perform public.tuktuk_company_intake_draft_apply_v1(company,d,1,k,'upsert',payload);raise exception 'Key/expected change accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_intake_draft_apply_v1(company,d,0,gen_random_uuid(),'clear','{}');raise exception 'Stale update accepted';exception when serialization_failure then null;end;
 other:=jsonb_build_object('delivery',jsonb_set(delivery,'{parcel_key}','"B"'),'contents',jsonb_set(c,'{parcel_key}','"B"'));
 begin perform public.tuktuk_company_intake_draft_apply_v1(company,d,1,gen_random_uuid(),'upsert',other);raise exception 'Duplicate provider ref accepted';exception when invalid_parameter_value then null;end;
 other:=jsonb_set(other,'{contents,supplier}','"Second provider"');
 q:=public.tuktuk_company_intake_draft_apply_v1(company,d,1,gen_random_uuid(),'upsert',other);
 if q->>'revision' is distinct from '2' or jsonb_array_length(q->'deliveries')<>2 or q->'contents'->1->>'supplier' is distinct from 'Second provider' then raise exception 'Mixed supplier draft mismatch';end if;
 q:=public.tuktuk_company_intake_draft_apply_v1(company,d,2,gen_random_uuid(),'preference','{"preferred_vehicles":3}');
 if q->'preferred_vehicles' is distinct from '3'::jsonb then raise exception 'Preference not saved';end if;
 q:=public.tuktuk_company_intake_draft_apply_v1(company,d,3,gen_random_uuid(),'delete','{"parcel_key":"B"}');
 if q->>'revision' is distinct from '4' or jsonb_array_length(q->'deliveries')<>1 then raise exception 'Delete mismatch';end if;
 q:=public.tuktuk_company_intake_draft_apply_v1(company,d,4,gen_random_uuid(),'clear','{}');
 if q->>'revision' is distinct from '5' or q->'deliveries' is distinct from '[]'::jsonb or q->'preferred_vehicles' is distinct from 'null'::jsonb then raise exception 'Clear mismatch';end if;
 begin perform public.tuktuk_company_intake_draft_submit_v1(company,d,5,gen_random_uuid());raise exception 'Empty submit accepted';exception when invalid_parameter_value then null;end;
 q:=public.tuktuk_company_intake_draft_apply_v1(company,d,5,gen_random_uuid(),'upsert',payload);
 q:=public.tuktuk_company_intake_draft_apply_v1(company,d,6,gen_random_uuid(),'preference','{"preferred_vehicles":2}');
 if q->>'revision' is distinct from '7' then raise exception 'Revision mismatch';end if;
end $$;
-- Read after a role/session transition, another actor cannot read, mutate or submit.
reset role;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000241',false);
set role authenticated;
do $$declare c uuid:=current_setting('intake.company')::uuid;d uuid:=current_setting('draft.id')::uuid;begin
 begin perform public.tuktuk_company_intake_draft_read_v1(c,d);raise exception 'Other actor read draft';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_intake_draft_apply_v1(c,d,7,gen_random_uuid(),'clear','{}');raise exception 'Other actor changed draft';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_intake_draft_submit_v1(c,d,7,gen_random_uuid());raise exception 'Other actor submitted draft';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_portal_intake_detail_v4(c,current_setting('intake.content_id')::uuid);raise exception 'Other actor read intake detail';exception when insufficient_privilege then null;end;
end $$;
reset role;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000240',false);
set role authenticated;
do $$declare c uuid:=current_setting('intake.company')::uuid;d uuid:=current_setting('draft.id')::uuid;q jsonb;hist jsonb;submitted uuid;k uuid:='00000000-0000-0000-0000-000000000603';begin
 q:=public.tuktuk_company_intake_draft_read_v1(c,d);
 if q->>'revision' is distinct from '7' then raise exception 'Draft lost between sessions';end if;
 q:=public.tuktuk_company_intake_draft_submit_v1(c,d,7,k);
 submitted:=(q->>'submitted_intake_id')::uuid;
 if submitted is null or q->>'revision' is distinct from '8' or q->>'state' is distinct from 'submitted' or q->'deliveries' is distinct from '[]'::jsonb or q->'contents' is distinct from '[]'::jsonb then raise exception 'Submit terminal state mismatch';end if;
 if q is distinct from public.tuktuk_company_intake_draft_submit_v1(c,d,7,k) then raise exception 'Submit replay changed';end if;
 if q is distinct from public.tuktuk_company_intake_draft_open_v1(c,'00000000-0000-0000-0000-000000000601') then raise exception 'Original open replay created new draft';end if;
 begin perform public.tuktuk_company_intake_draft_submit_v1(c,d,7,gen_random_uuid());raise exception 'Second submit accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_intake_draft_apply_v1(c,d,8,gen_random_uuid(),'clear','{}');raise exception 'Submitted draft cleared';exception when invalid_parameter_value then null;end;
 hist:=public.tuktuk_company_portal_intake_detail_v4(c,submitted);
 if hist->>'intake_id' is distinct from submitted::text or hist->'preferred_vehicles' is distinct from '2'::jsonb
 or hist->'deliveries'->0->>'supplier' is distinct from 'Proveedor Alfa' or hist->'deliveries'->0->>'observations' is distinct from 'Synthetic leave at door'
 or hist->'deliveries'->0->>'window_from' is distinct from '08:30' or hist->'deliveries'->0->>'window_until' is distinct from '12:00'
 or hist->'deliveries'->0->>'address' is distinct from 'Calle ficticia' or hist->'deliveries'->0->'products'->0->>'quantity' is distinct from '2.250'
 then raise exception 'Canonical history lost exact data %',hist;end if;
 hist:=public.tuktuk_company_portal_intake_detail_v4(c,current_setting('intake.new_id')::uuid);
 if hist->'deliveries'->0->'products' is distinct from 'null'::jsonb or hist->'deliveries'->0->'supplier' is distinct from 'null'::jsonb then raise exception 'Legacy history invented';end if;
 q:=public.tuktuk_company_intake_draft_open_v1(c,gen_random_uuid());
 if q->>'draft_id'=d::text or q->>'revision' is distinct from '0' then raise exception 'New draft not created after submit';end if;
 perform set_config('draft.next',q->>'draft_id',false);
end $$;
reset role;
do $$declare d uuid:=current_setting('draft.id')::uuid;begin
 if exists(select 1 from app_private.tuktuk_company_intake_draft_items_v1 where draft_id=d) or (select count(*) from app_private.tuktuk_company_intakes_v3 i join app_private.tuktuk_company_intake_drafts_v1 t on t.submit_key=i.request_key where t.id=d)<>1 then raise exception 'Transient PII or duplicate submit';end if;
 if to_regclass('public.jobs') is not null then raise exception 'Native job changed';end if;
end $$;
-- Bulk import: one revision for two valid mixed-supplier items,
-- exact replay, duplicate/invalid second item rollback and 50-item cap.
set role authenticated;
do $$declare c uuid:=current_setting('intake.company')::uuid;d uuid:=current_setting('draft.next')::uuid;q jsonb;row1 jsonb;row2 jsonb;rows jsonb;k uuid:=gen_random_uuid();begin
 row1:=jsonb_build_object('delivery',current_setting('intake.deliveries')::jsonb->0,'contents',current_setting('intake.contents')::jsonb->0);
 row2:=jsonb_set(jsonb_set(jsonb_set(row1,'{delivery,parcel_key}','"B"'),'{contents,parcel_key}','"B"'),'{contents,supplier}','"Another provider"');
 rows:=jsonb_build_object('items',jsonb_build_array(row1,row2));
 begin perform public.tuktuk_company_intake_draft_apply_v1(c,d,0,gen_random_uuid(),'upsert_many',jsonb_build_object('items',jsonb_build_array(row1,row1)));raise exception 'Duplicate batch keys accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_intake_draft_apply_v1(c,d,0,gen_random_uuid(),'upsert_many',jsonb_build_object('items',jsonb_build_array(row1,jsonb_set(row2,'{contents,supplier}','"Proveedor Alfa"'))));raise exception 'Duplicate supplier/order batch accepted';exception when invalid_parameter_value then null;end;
 begin perform public.tuktuk_company_intake_draft_apply_v1(c,d,0,gen_random_uuid(),'upsert_many',jsonb_build_object('items',jsonb_build_array(row1,jsonb_set(row2,'{contents,observations}','"=bad"'))));raise exception 'Malformed second item accepted';exception when invalid_parameter_value then null;end;
 q:=public.tuktuk_company_intake_draft_read_v1(c,d);
 if q->>'revision' is distinct from '0' or q->'deliveries' is distinct from '[]'::jsonb then raise exception 'Failed batch partially saved';end if;
 q:=public.tuktuk_company_intake_draft_apply_v1(c,d,0,k,'upsert_many',rows);
 if q->>'revision' is distinct from '1' or jsonb_array_length(q->'deliveries')<>2 or q->'contents'->1->>'supplier' is distinct from 'Another provider' then raise exception 'Bulk atomic upsert mismatch';end if;
 if q is distinct from public.tuktuk_company_intake_draft_apply_v1(c,d,0,k,'upsert_many',rows) then raise exception 'Batch replay changed';end if;
 begin perform public.tuktuk_company_intake_draft_apply_v1(c,d,1,gen_random_uuid(),'upsert_many',jsonb_build_object('items',(select jsonb_agg(row1) from generate_series(1,51))));raise exception 'Oversize batch accepted';exception when invalid_parameter_value then null;end;
 q:=public.tuktuk_company_intake_draft_apply_v1(c,d,1,gen_random_uuid(),'clear','{}');
 if q->>'revision' is distinct from '2' or q->'deliveries' is distinct from '[]'::jsonb then raise exception 'Clear after batch mismatch';end if;
end $$;
reset role;
-- Aggregate canonical storage limits also apply across multiple bounded calls.
set role authenticated;
do $$declare c uuid:=current_setting('intake.company')::uuid;d uuid:=current_setting('draft.next')::uuid;q jsonb;items jsonb;first jsonb;second jsonb;begin
 select jsonb_agg(jsonb_build_object('delivery',jsonb_set(current_setting('intake.deliveries')::jsonb->0,'{parcel_key}',to_jsonb('BIG-'||n)),
 'contents',jsonb_set(jsonb_set(jsonb_set(current_setting('intake.contents')::jsonb->0,'{parcel_key}',to_jsonb('BIG-'||n)),'{order_ref}','null'),'{products}',
  (select jsonb_agg(jsonb_build_object('name',repeat(md5(n::text||':'||m::text),7),'quantity',null,'unit',null)) from generate_series(1,100) m))) order by n)
 into items from generate_series(1,20) n;
 select jsonb_agg(z order by o) into first from jsonb_array_elements(items) with ordinality a(z,o) where o<=10;
 select jsonb_agg(z order by o) into second from jsonb_array_elements(items) with ordinality a(z,o) where o>10;
 q:=public.tuktuk_company_intake_draft_apply_v1(c,d,2,gen_random_uuid(),'upsert_many',jsonb_build_object('items',first));
 if q->>'revision' is distinct from '3' or jsonb_array_length(q->'deliveries')<>10 then raise exception 'First bounded batch failed';end if;
 begin perform public.tuktuk_company_intake_draft_apply_v1(c,d,3,gen_random_uuid(),'upsert_many',jsonb_build_object('items',second));raise exception 'Aggregate size overflow accepted';exception when invalid_parameter_value then null;end;
 q:=public.tuktuk_company_intake_draft_read_v1(c,d);
 if q->>'revision' is distinct from '3' or jsonb_array_length(q->'deliveries')<>10 then raise exception 'Aggregate overflow partially committed';end if;
 q:=public.tuktuk_company_intake_draft_apply_v1(c,d,3,gen_random_uuid(),'clear','{}');
 if q->>'revision' is distinct from '4' then raise exception 'Aggregate clear failed';end if;
end $$;
reset role;
-- Fill 500 valid synthetic rows directly only in isolated fixture to
-- exercise bounded append without O(n^2) request simulation.
insert into app_private.tuktuk_company_intake_draft_items_v1(draft_id,parcel_key,ordinal,delivery,contents)
select current_setting('draft.next')::uuid,'LIMIT-'||n,n,
 jsonb_set(current_setting('intake.deliveries')::jsonb->0,'{parcel_key}',to_jsonb('LIMIT-'||n)),
 jsonb_set(jsonb_set(current_setting('intake.contents')::jsonb->0,'{parcel_key}',to_jsonb('LIMIT-'||n)),'{order_ref}','null')
from generate_series(1,500) n;
set role authenticated;
do $$declare c uuid:=current_setting('intake.company')::uuid;d uuid:=current_setting('draft.next')::uuid;q jsonb;begin
 begin perform public.tuktuk_company_intake_draft_apply_v1(c,d,4,gen_random_uuid(),'upsert',jsonb_build_object('delivery',current_setting('intake.deliveries')::jsonb->0,'contents',current_setting('intake.contents')::jsonb->0));raise exception 'Draft exceeded 500';exception when invalid_parameter_value then null;end;
 q:=public.tuktuk_company_intake_draft_apply_v1(c,d,4,gen_random_uuid(),'clear','{}');
 if q->'deliveries' is distinct from '[]'::jsonb then raise exception 'Bounded clear failed';end if;
end $$;
reset role;
update app_private.tuktuk_company_intake_policy_v3 set enabled=false;
set role authenticated;
do $$begin
 begin perform public.tuktuk_company_intake_draft_read_v1(current_setting('intake.company')::uuid,current_setting('draft.id')::uuid);raise exception 'Revoked draft read';exception when insufficient_privilege then null;end;
 begin perform public.tuktuk_company_portal_intake_detail_v4(current_setting('intake.company')::uuid,current_setting('intake.content_id')::uuid);raise exception 'Revoked history read';exception when insufficient_privilege then null;end;
end $$;
reset role;
\echo PASS draft CAS, exact replay, clear/delete, multiprovider, session read, one canonical submit, transient privacy and history detail boundaries.
