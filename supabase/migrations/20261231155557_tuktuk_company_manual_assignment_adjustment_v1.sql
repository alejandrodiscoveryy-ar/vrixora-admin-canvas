-- Confirm or correct the assigned count of an open manual journal.
-- No new delivery, completion, payout, charge, manifest, or wallet operation.
begin;
create table app_private.tuktuk_company_manual_assignment_adjustments_v1(
 journal_id uuid not null references app_private.tuktuk_company_manual_journals_v1(id),
 request_key uuid not null,revision integer not null check(revision>0),
 prior_assigned integer not null check(prior_assigned between 1 and 500),
 assigned integer not null check(assigned between 1 and 500),
 actor uuid not null,reason text not null check(length(btrim(reason)) between 8 and 300),
 happened_at timestamptz not null default clock_timestamp(),
 primary key(journal_id,revision),unique(journal_id,request_key)
);
alter table app_private.tuktuk_company_manual_assignment_adjustments_v1 enable row level security;
revoke all on app_private.tuktuk_company_manual_assignment_adjustments_v1 from public,anon,authenticated,service_role;
create function app_private.tuktuk_company_manual_assignment_immutable_v1() returns trigger language plpgsql set search_path='' as $$begin raise exception 'ASSIGNMENT_HISTORY_IMMUTABLE' using errcode='22023';end$$;
create trigger manual_assignment_immutable_v1 before update or delete on app_private.tuktuk_company_manual_assignment_adjustments_v1 for each row execute function app_private.tuktuk_company_manual_assignment_immutable_v1();
revoke all on function app_private.tuktuk_company_manual_assignment_immutable_v1() from public,anon,authenticated,service_role;

create function app_private.tuktuk_company_manual_adjust_assignment_v1(p_project uuid,p_company uuid,p_day uuid,p_key uuid,p_expected integer,p_assigned integer,p_reason text)
returns integer language plpgsql security definer set search_path='' as $$
declare a uuid:=app_private.tuktuk_company_actor();j app_private.tuktuk_company_manual_journals_v1%rowtype;r app_private.tuktuk_company_manual_journal_revisions_v1%rowtype;e app_private.tuktuk_company_manual_assignment_adjustments_v1%rowtype;v integer;old integer;
begin
 if a is null or not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_expected is null or p_expected<0 or p_assigned is null or p_assigned not between 1 and 500 or p_reason is null or length(btrim(p_reason)) not between 8 and 300 then raise exception 'INVALID' using errcode='22023';end if;
 select * into j from app_private.tuktuk_company_manual_journals_v1 where id=p_day and company_id=p_company and project_id=p_project for update;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select * into e from app_private.tuktuk_company_manual_assignment_adjustments_v1 where journal_id=j.id and request_key=p_key;
 if found then
  if (e.assigned,e.actor,e.reason,e.revision) is distinct from (p_assigned,a,btrim(p_reason),p_expected+1) then raise exception 'KEY_CONFLICT' using errcode='22023';end if;
  return e.revision;
 end if;
 select * into r from app_private.tuktuk_company_manual_journal_revisions_v1 where journal_id=j.id order by version desc limit 1;
 v:=coalesce(r.version,0);
 if v<>p_expected or coalesce(r.closed,false) or p_assigned<coalesce(r.delivered,0)+coalesce(r.not_performed,0) then raise exception 'STALE_CLOSED_OR_COUNT' using errcode='22023';end if;
 old:=j.assigned;
 update app_private.tuktuk_company_manual_journals_v1 set assigned=p_assigned where id=j.id;
 -- Keep every previous delivery/financial value exactly unchanged. This records only assignment correction.
 if app_private.tuktuk_company_manual_record_v1(p_project,p_company,j.id,p_key,v,r.delivered,r.not_performed,false,r.agency_received_usd_cents,r.driver_paid_usd_cents,r.helper_paid_cup_cents,btrim(p_reason))<>v+1 then raise exception 'KEY_CONFLICT' using errcode='22023';end if;
 insert into app_private.tuktuk_company_manual_assignment_adjustments_v1(journal_id,request_key,revision,prior_assigned,assigned,actor,reason) values(j.id,p_key,v+1,old,p_assigned,a,btrim(p_reason));
 return v+1;
end $$;
create function public.tuktuk_company_manual_adjust_assignment_v1(p_project uuid,p_company uuid,p_day uuid,p_key uuid,p_expected integer,p_assigned integer,p_reason text)
returns integer language sql security invoker set search_path='' as $$select app_private.tuktuk_company_manual_adjust_assignment_v1($1,$2,$3,$4,$5,$6,$7)$$;
revoke all on function app_private.tuktuk_company_manual_adjust_assignment_v1(uuid,uuid,uuid,uuid,integer,integer,text),public.tuktuk_company_manual_adjust_assignment_v1(uuid,uuid,uuid,uuid,integer,integer,text) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_manual_adjust_assignment_v1(uuid,uuid,uuid,uuid,integer,integer,text),public.tuktuk_company_manual_adjust_assignment_v1(uuid,uuid,uuid,uuid,integer,integer,text) to authenticated;
create or replace function app_private.tuktuk_company_manual_add_day_v1(p_project uuid,p_company uuid,p_key uuid,p_date date,p_driver uuid,p_assigned integer) returns uuid language plpgsql security definer set search_path='' as $$
declare t app_private.tuktuk_company_manual_terms_v1%rowtype;j app_private.tuktuk_company_manual_journals_v1%rowtype;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select * into t from app_private.tuktuk_company_manual_terms_v1 where project_id=p_project and company_id=p_company for update;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_date is null or p_date>timezone('America/Havana',now())::date or p_driver is null or p_assigned is null or p_assigned not between 1 and 500 or not exists(select 1 from public.driver_profiles where project_id=p_project and user_id=p_driver and status='active') then raise exception 'INVALID' using errcode='22023';end if;
 select * into j from app_private.tuktuk_company_manual_journals_v1 where company_id=p_company and (request_key=p_key or (service_date=p_date and driver_user_id=p_driver));
 if found then if j.request_key<>p_key or j.service_date<>p_date or j.driver_user_id<>p_driver or coalesce((select e.prior_assigned from app_private.tuktuk_company_manual_assignment_adjustments_v1 e where e.journal_id=j.id order by revision limit 1),j.assigned)<>p_assigned then raise exception 'DAY_CONFLICT' using errcode='22023';end if;return j.id;end if;
 insert into app_private.tuktuk_company_manual_journals_v1(company_id,project_id,request_key,service_date,driver_user_id,assigned,driver_usd_cents,agency_usd_cents,helper_cup_cents,created_by,terms_version) values(p_company,p_project,p_key,p_date,p_driver,p_assigned,t.driver_usd_cents,t.agency_usd_cents,t.helper_cup_cents,app_private.tuktuk_company_actor(),t.current_version) returning * into j;return j.id;
end $$;
create or replace function app_private.tuktuk_company_manual_days_v1(p_project uuid,p_company uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) or not exists(select 1 from app_private.tuktuk_company_manual_terms_v1 where project_id=p_project and company_id=p_company) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(z order by z->>'service_date' desc,z->>'id'),'[]'::jsonb) from (select jsonb_build_object('id',j.id,'service_date',j.service_date,'driver_name',p.display_name,'assigned',j.assigned,
 'assigned_original',coalesce((select e.prior_assigned from app_private.tuktuk_company_manual_assignment_adjustments_v1 e where e.journal_id=j.id order by revision limit 1),j.assigned),
 'assignment_confirmed',exists(select 1 from app_private.tuktuk_company_manual_assignment_adjustments_v1 e where e.journal_id=j.id),
 'assignment_reason',(select e.reason from app_private.tuktuk_company_manual_assignment_adjustments_v1 e where e.journal_id=j.id order by revision desc limit 1),
 'can_adjust_assignment',not coalesce(r.closed,false),'driver_usd_cents',j.driver_usd_cents,'agency_usd_cents',j.agency_usd_cents,'helper_cup_cents',j.helper_cup_cents,'version',coalesce(r.version,0),'delivered',r.delivered,'not_performed',r.not_performed,'closed',coalesce(r.closed,false),'agency_received_usd_cents',r.agency_received_usd_cents,'driver_paid_usd_cents',r.driver_paid_usd_cents,'helper_paid_cup_cents',r.helper_paid_cup_cents,'note',r.note,'updated_at',coalesce(r.happened_at,j.created_at),
 'cancelled',c.journal_id is not null and zc.journal_id is null,
 'cancellation_reason',case when c.journal_id is not null and zc.journal_id is null then c.reason else null end,
 'cancelled_at',case when c.journal_id is not null and zc.journal_id is null then c.happened_at else null end,
 'can_cancel',not coalesce(r.closed,false) and coalesce(r.delivered,0)=0 and coalesce(r.agency_received_usd_cents,0)=0 and coalesce(r.driver_paid_usd_cents,0)=0 and coalesce(r.helper_paid_cup_cents,0)=0,
 'can_correct_cancellation',c.journal_id is not null and zc.journal_id is null) z from app_private.tuktuk_company_manual_journals_v1 j join public.profiles p on p.id=j.driver_user_id left join lateral(select * from app_private.tuktuk_company_manual_journal_revisions_v1 v where v.journal_id=j.id order by v.version desc limit 1)r on true left join app_private.tuktuk_company_manual_cancellations_v1 c on c.journal_id=j.id left join app_private.tuktuk_company_manual_cancellation_corrections_v1 zc on zc.journal_id=j.id where j.company_id=p_company and j.project_id=p_project order by j.service_date desc,j.id limit 100) a);
end $$;

commit;
