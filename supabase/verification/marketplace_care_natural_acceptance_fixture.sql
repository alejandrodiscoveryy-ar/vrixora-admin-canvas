\set ON_ERROR_STOP on
-- DISPOSABLE care_fixture only, after care v2 + dispatch reference compat fixture.
-- Migration commits; all test rows, policy switches and helper functions roll back.
\ir ../migrations/20261226170000_marketplace_care_natural_acceptance.sql
begin;
create function pg_temp.natural_proof(p uuid,actor uuid,n integer) returns uuid language plpgsql as $fn$
declare proof uuid;
begin
 insert into public.marketplace_admin_care_verified_routes(project_id,actor_user_id,service_code,vehicle_category_code,
  origin_point,destination_point,distance_km,duration_seconds,recommended_price,care_immediate_v2,passenger_count)
 values(p,actor,'passenger','tricycle','{"lat":23.1,"lon":-82.4}'::jsonb,'{"lat":23.11,"lon":-82.42}'::jsonb,
  3.8,660,1975,n is not null,n) returning id into proof;
 return proof;
end $fn$;
create function pg_temp.natural_quote(p uuid,c uuid,actor uuid,n integer) returns uuid language plpgsql as $fn$
declare q jsonb;
begin
 q:=public.admin_prepare_marketplace_whatsapp_quote(p,c,gen_random_uuid(),pg_temp.natural_proof(p,actor,n),
  1975,'Origen fixture','Destino fixture',null);
 return (q->>'id')::uuid;
end $fn$;
do $tests$
declare
 p constant uuid:='10000000-0000-4000-8000-000000000001';
 owner_id constant uuid:='10000000-0000-4000-8000-000000000002';
 c1 constant uuid:='10000000-0000-4000-8000-000000000011';
 c2 constant uuid:='10000000-0000-4000-8000-000000000012';
 c3 constant uuid:='10000000-0000-4000-8000-000000000013';
 q1 uuid; q2 uuid; q_other uuid; q_old uuid; q_new uuid; q3 uuid; q4 uuid; q5 uuid;
 r jsonb; accepted_time text; sent_time text; old_ref text;
begin
 insert into public.projects values(p,'tuktuk-control');
 insert into public.project_members values(p,owner_id,'owner');
 insert into public.customers values
 (p,c1,'Cliente fixture 1','+5350000011'),(p,c2,'Cliente fixture 2','+5350000012'),(p,c3,'Cliente fixture 3','+5350000013');
 insert into app_private.marketplace_care_immediate_v2_policy values(p,true);
 insert into app_private.marketplace_dispatch_reference_policy values(p,true);
 perform set_config('request.jwt.claim.sub',owner_id::text,true);
 if not public.admin_marketplace_care_attested_confirmation_ready(p)
  or has_function_privilege('anon','public.admin_confirm_marketplace_care_quote_attested(uuid,uuid,text,text,boolean)','execute')
  or not has_function_privilege('authenticated','public.admin_confirm_marketplace_care_quote_attested(uuid,uuid,text,text,boolean)','execute')
 then raise exception 'readiness/ACL regression';end if;

 -- Bare natural reply cannot be treated as send evidence: the actual quote
 -- must already be marked sent, and the operator must have checked its facts.
 q1:=pg_temp.natural_quote(p,c1,owner_id,3);
 begin perform public.admin_confirm_marketplace_care_quote_attested(p,q1,'whatsapp','acepto',true);
  raise exception 'unsent bare accepted';
 exception when sqlstate '22023' then
  if sqlerrm<>'CARE_BARE_ACCEPTANCE_REQUIRES_WHATSAPP_SENT' then raise;end if;
 end;
 begin perform public.admin_confirm_marketplace_care_quote_attested(p,q1,'phone','ACEPTO',true);
  raise exception 'bare phone accepted';
 exception when sqlstate '22023' then
  if sqlerrm<>'CARE_BARE_ACCEPTANCE_REQUIRES_WHATSAPP_SENT' then raise;end if;
 end;
 if not exists(select 1 from pg_locks where locktype='advisory' and pid=pg_backend_pid() and granted)
 then raise exception 'quote insert did not obtain transaction advisory lock';end if;
 r:=public.admin_mark_marketplace_whatsapp_quote_sent(p,q1);sent_time:=r->>'sent_at';
 begin perform public.admin_confirm_marketplace_whatsapp_quote(p,q1,'ACEPTO!');
  raise exception 'v2 bare legacy RPC bypass';exception when sqlstate '22023' then
  if sqlerrm<>'CARE_BARE_ACCEPTANCE_USE_ATTESTED' then raise;end if;
 end;
 q_other:=pg_temp.natural_quote(p,c2,owner_id,2);
 begin perform public.admin_confirm_marketplace_care_quote_attested(p,q1,'whatsapp','ACEPTO',false);
  raise exception 'unchecked bare accepted';exception when sqlstate '22023' then
  if sqlerrm<>'CARE_ATTESTED_CONFIRMATION_REQUIRED' then raise;end if;
 end;
 r:=public.admin_confirm_marketplace_care_quote_attested(p,q1,'whatsapp','ACEPTO',true);
 if r->>'status'<>'accepted' or r->>'confirmation_evidence'<>'ACEPTO'
  or r->>'sent_at' is distinct from sent_time or r->>'sent_by'<>owner_id::text
  or r->>'acceptance_excerpt' is not null or r->'acceptance_facts'->>'passenger_count'<>'3'
  or (r->'acceptance_facts'->>'price_cup')::numeric<>1975
 then raise exception 'single bare acceptance corrupted evidence/facts';end if;
 accepted_time:=r->>'accepted_at';
 -- Exact accepted retry succeeds even if another quote appears afterward.
 q2:=pg_temp.natural_quote(p,c1,owner_id,4);
 r:=public.admin_confirm_marketplace_care_quote_attested(p,q1,'whatsapp','ACEPTO',true);
 if r->>'accepted_at' is distinct from accepted_time then raise exception 'idempotent acceptance drift';end if;
 perform public.admin_mark_marketplace_whatsapp_quote_sent(p,q2);
 begin perform public.admin_confirm_marketplace_care_quote_attested(p,q2,'whatsapp','ACEPTO!',true);
  raise exception 'accepted sibling allowed bare';
 exception when sqlstate '22023' then
  if sqlerrm<>'CARE_BARE_ACCEPTANCE_AMBIGUOUS' then raise;end if;
 end;
 r:=public.admin_confirm_marketplace_care_quote_attested(p,q2,'phone','Cliente confirma cuatro pasajeros y 1975 en llamada.',true);
 if r->>'status'<>'accepted' or r->>'confirmation_channel'<>'phone' or r->'acceptance_facts'->>'passenger_count'<>'4'
 then raise exception 'detailed actual evidence incorrectly denied';end if;

 -- Expired older quote and atomic superseded quote do not interfere.
 update public.marketplace_admin_whatsapp_quotes set quote_expires_at=now()-interval '1 minute' where id=q_other;
 q_old:=pg_temp.natural_quote(p,c2,owner_id,2);
 old_ref:=public.admin_get_marketplace_dispatch_reference(p,'quote',q_old);
 r:=public.admin_prepare_marketplace_care_corrected_quote(p,c2,gen_random_uuid(),
  pg_temp.natural_proof(p,owner_id,3),1975,'Origen fixture','Destino fixture',null,
  q_old,'platform',null,null,'Corrección fixture');
 q_new:=(r->>'id')::uuid;
 if public.admin_get_marketplace_dispatch_reference(p,'quote',q_new) is distinct from old_ref
 then raise exception 'TUK code did not survive correction';end if;
 perform public.admin_mark_marketplace_whatsapp_quote_sent(p,q_new);
 r:=public.admin_confirm_marketplace_care_quote_attested(p,q_new,'whatsapp','  acepto! 👍  ',true);
 if r->>'status'<>'accepted' or r->>'confirmation_evidence'<>'acepto! 👍'
  or r->'acceptance_facts'->>'passenger_count'<>'3' then raise exception 'expired/superseded interfered';end if;

 -- Legacy/draft/sent siblings also count conservatively, but expired ones don't.
 q3:=pg_temp.natural_quote(p,c3,owner_id,3);
 perform public.admin_mark_marketplace_whatsapp_quote_sent(p,q3);
 q4:=pg_temp.natural_quote(p,c3,owner_id,null);
 begin perform public.admin_confirm_marketplace_care_quote_attested(p,q3,'whatsapp','ACEPTO',true);
  raise exception 'quoted legacy sibling allowed bare';
 exception when sqlstate '22023' then
  if sqlerrm<>'CARE_BARE_ACCEPTANCE_AMBIGUOUS' then raise;end if;
 end;
 perform public.admin_mark_marketplace_whatsapp_quote_sent(p,q4);
 begin perform public.admin_confirm_marketplace_care_quote_attested(p,q3,'whatsapp','ACEPTO',true);
  raise exception 'sent legacy sibling allowed bare';
 exception when sqlstate '22023' then
  if sqlerrm<>'CARE_BARE_ACCEPTANCE_AMBIGUOUS' then raise;end if;
 end;
 -- The existing legacy WhatsApp actual excerpt path remains the same.
 r:=public.admin_confirm_marketplace_whatsapp_quote(p,q4,'ACEPTO');
 if r->>'status'<>'accepted' or r->>'acceptance_excerpt'<>'ACEPTO' then raise exception 'legacy regression';end if;
 update public.marketplace_admin_whatsapp_quotes set quote_expires_at=now()-interval '1 minute' where id=q4;
 r:=public.admin_confirm_marketplace_care_quote_attested(p,q3,'whatsapp','ACEPTO',true);
 if r->>'status'<>'accepted' then raise exception 'expired legacy sibling interfered';end if;
 -- Detailed v2 excerpt remains available even with another accepted sibling.
 q5:=pg_temp.natural_quote(p,c3,owner_id,4);
 perform public.admin_mark_marketplace_whatsapp_quote_sent(p,q5);
 r:=public.admin_confirm_marketplace_whatsapp_quote(p,q5,'Acepto cuatro pasajeros y 1975, referencia de cotización ABCD1234.');
 if r->>'status'<>'accepted' or r->>'confirmation_channel'<>'whatsapp' or r->'acceptance_facts'->>'passenger_count'<>'4' then raise exception 'detailed v2 legacy path changed';end if;
 if exists(select 1 from public.jobs) then raise exception 'natural acceptance published a job';end if;
 raise notice 'natural ACEPTO: sent only, exact facts/actor/replay, different customer, quoted/sent/accepted siblings, detailed evidence, expiry/supersession, TUK and legacy passed';
end $tests$;
rollback;
