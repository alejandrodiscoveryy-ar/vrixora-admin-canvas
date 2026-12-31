-- Administrative cancellation is an explicit event, not inferred from counts.
-- No wallets, payments, offers, jobs, company access, or automated charges.
begin;
create table app_private.tuktuk_company_manual_cancellations_v1(
 journal_id uuid primary key references app_private.tuktuk_company_manual_journals_v1(id),
 revision integer not null, request_key uuid not null,
 reason text not null check(length(btrim(reason)) between 8 and 300),
 actor uuid not null, happened_at timestamptz not null default clock_timestamp(),
 foreign key(journal_id,revision) references app_private.tuktuk_company_manual_journal_revisions_v1(journal_id,version)
);
create table app_private.tuktuk_company_manual_cancellation_corrections_v1(
 journal_id uuid primary key references app_private.tuktuk_company_manual_cancellations_v1(journal_id),
 revision integer not null, request_key uuid not null,
 reason text not null check(length(btrim(reason)) between 8 and 300),
 actor uuid not null,happened_at timestamptz not null default clock_timestamp(),
 foreign key(journal_id,revision) references app_private.tuktuk_company_manual_journal_revisions_v1(journal_id,version)
);
alter table app_private.tuktuk_company_manual_cancellations_v1 enable row level security;
alter table app_private.tuktuk_company_manual_cancellation_corrections_v1 enable row level security;
revoke all on app_private.tuktuk_company_manual_cancellations_v1,app_private.tuktuk_company_manual_cancellation_corrections_v1 from public,anon,authenticated,service_role;
create function app_private.tuktuk_company_manual_cancel_event_immutable_v1()
returns trigger language plpgsql set search_path='' as $$begin raise exception 'MANUAL_EVENT_IMMUTABLE' using errcode='22023';end $$;
revoke all on function app_private.tuktuk_company_manual_cancel_event_immutable_v1() from public,anon,authenticated,service_role;
create trigger manual_cancel_immutable before update or delete on app_private.tuktuk_company_manual_cancellations_v1 for each row execute function app_private.tuktuk_company_manual_cancel_event_immutable_v1();
create trigger manual_cancel_correction_immutable before update or delete on app_private.tuktuk_company_manual_cancellation_corrections_v1 for each row execute function app_private.tuktuk_company_manual_cancel_event_immutable_v1();
create or replace function app_private.tuktuk_company_manual_record_v1(p_project uuid,p_company uuid,p_day uuid,p_key uuid,p_expected integer,p_delivered integer,p_not_performed integer,p_closed boolean,p_agency bigint,p_driver bigint,p_helper bigint,p_note text) returns integer language plpgsql security definer set search_path='' as $$
declare j app_private.tuktuk_company_manual_journals_v1%rowtype;r app_private.tuktuk_company_manual_journal_revisions_v1%rowtype;v integer;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select * into j from app_private.tuktuk_company_manual_journals_v1 where id=p_day and project_id=p_project and company_id=p_company for update;if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if exists(select 1 from app_private.tuktuk_company_manual_cancellations_v1 c where c.journal_id=p_day and not exists(select 1 from app_private.tuktuk_company_manual_cancellation_corrections_v1 z where z.journal_id=c.journal_id)) then
  raise exception 'MANUAL_CANCELLED_CORRECTION_REQUIRED' using errcode='22023';end if;
 if p_key is null or p_expected is null or p_expected<0 or p_closed is null or p_note is null or length(p_note)>300 or p_delivered<0 or p_not_performed<0 or coalesce(p_delivered,0)+coalesce(p_not_performed,0)>j.assigned or (p_closed and (p_delivered is null or p_not_performed is null or p_delivered+p_not_performed<>j.assigned)) or p_agency<0 or p_driver<0 or p_helper<0 or (p_agency is not null and (p_delivered is null or p_agency>p_delivered::bigint*j.agency_usd_cents)) or (p_driver is not null and (p_delivered is null or p_driver>p_delivered::bigint*j.driver_usd_cents)) or p_helper>j.helper_cup_cents then raise exception 'INVALID' using errcode='22023';end if;
 select * into r from app_private.tuktuk_company_manual_journal_revisions_v1 where journal_id=p_day and request_key=p_key;
 if found then if (r.delivered,r.not_performed,r.closed,r.agency_received_usd_cents,r.driver_paid_usd_cents,r.helper_paid_cup_cents,r.note) is distinct from (p_delivered,p_not_performed,p_closed,p_agency,p_driver,p_helper,p_note) then raise exception 'KEY_CONFLICT' using errcode='22023';end if;return r.version;end if;
 select * into r from app_private.tuktuk_company_manual_journal_revisions_v1 where journal_id=p_day order by version desc limit 1;v:=coalesce(r.version,0);
 if p_expected<>v or (r.closed and (not p_closed or p_delivered is distinct from r.delivered or p_not_performed is distinct from r.not_performed)) then raise exception 'STALE_OR_CLOSED' using errcode='22023';end if;
 if (p_agency is distinct from r.agency_received_usd_cents or p_driver is distinct from r.driver_paid_usd_cents or p_helper is distinct from r.helper_paid_cup_cents) and length(btrim(p_note))=0 then raise exception 'AUDIT_NOTE_REQUIRED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_manual_journal_revisions_v1(journal_id,version,request_key,delivered,not_performed,closed,agency_received_usd_cents,driver_paid_usd_cents,helper_paid_cup_cents,note,actor) values(p_day,v+1,p_key,p_delivered,p_not_performed,p_closed,p_agency,p_driver,p_helper,p_note,app_private.tuktuk_company_actor());return v+1;
end $$;
create or replace function app_private.tuktuk_company_manual_days_v1(p_project uuid,p_company uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) or not exists(select 1 from app_private.tuktuk_company_manual_terms_v1 where project_id=p_project and company_id=p_company) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(z order by z->>'service_date' desc,z->>'id'),'[]'::jsonb) from (select jsonb_build_object('id',j.id,'service_date',j.service_date,'driver_name',p.display_name,'assigned',j.assigned,'driver_usd_cents',j.driver_usd_cents,'agency_usd_cents',j.agency_usd_cents,'helper_cup_cents',j.helper_cup_cents,'version',coalesce(r.version,0),'delivered',r.delivered,'not_performed',r.not_performed,'closed',coalesce(r.closed,false),'agency_received_usd_cents',r.agency_received_usd_cents,'driver_paid_usd_cents',r.driver_paid_usd_cents,'helper_paid_cup_cents',r.helper_paid_cup_cents,'note',r.note,'updated_at',coalesce(r.happened_at,j.created_at),
 'cancelled',c.journal_id is not null and zc.journal_id is null,
 'cancellation_reason',case when c.journal_id is not null and zc.journal_id is null then c.reason else null end,
 'cancelled_at',case when c.journal_id is not null and zc.journal_id is null then c.happened_at else null end,
 'can_cancel',not coalesce(r.closed,false) and coalesce(r.delivered,0)=0 and coalesce(r.agency_received_usd_cents,0)=0 and coalesce(r.driver_paid_usd_cents,0)=0 and coalesce(r.helper_paid_cup_cents,0)=0,
 'can_correct_cancellation',c.journal_id is not null and zc.journal_id is null) z from app_private.tuktuk_company_manual_journals_v1 j join public.profiles p on p.id=j.driver_user_id left join lateral(select * from app_private.tuktuk_company_manual_journal_revisions_v1 v where v.journal_id=j.id order by v.version desc limit 1)r on true left join app_private.tuktuk_company_manual_cancellations_v1 c on c.journal_id=j.id left join app_private.tuktuk_company_manual_cancellation_corrections_v1 zc on zc.journal_id=j.id where j.company_id=p_company and j.project_id=p_project order by j.service_date desc,j.id limit 100) a);
end $$;

create function app_private.tuktuk_company_manual_cancel_v1(p_project uuid,p_company uuid,p_day uuid,p_key uuid,p_expected integer,p_reason text)
returns integer language plpgsql security definer set search_path='' as $$
declare j app_private.tuktuk_company_manual_journals_v1%rowtype;r app_private.tuktuk_company_manual_journal_revisions_v1%rowtype;e app_private.tuktuk_company_manual_cancellations_v1%rowtype;a uuid:=app_private.tuktuk_company_actor();v integer;
begin
 if a is null or not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select * into j from app_private.tuktuk_company_manual_journals_v1 where id=p_day and project_id=p_project and company_id=p_company for update;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_expected is null or p_expected<0 or p_reason is null or length(btrim(p_reason)) not between 8 and 300 then raise exception 'INVALID' using errcode='22023';end if;
 select * into e from app_private.tuktuk_company_manual_cancellations_v1 where journal_id=j.id;
 if found then
  if e.request_key=p_key and e.actor=a and e.reason=btrim(p_reason) then return e.revision;end if;
  raise exception 'MANUAL_ALREADY_CANCELLED' using errcode='22023';
 end if;
 select * into r from app_private.tuktuk_company_manual_journal_revisions_v1 where journal_id=j.id order by version desc limit 1;
 if coalesce(r.version,0)<>p_expected or coalesce(r.closed,false) or coalesce(r.delivered,0)>0 or coalesce(r.agency_received_usd_cents,0)>0 or coalesce(r.driver_paid_usd_cents,0)>0 or coalesce(r.helper_paid_cup_cents,0)>0 then
  raise exception 'MANUAL_CANNOT_CANCEL' using errcode='22023';end if;
 -- Preserve zero or unknown recorded money. Cancellation itself generates no payment.
 v:=app_private.tuktuk_company_manual_record_v1(p_project,p_company,p_day,p_key,p_expected,0,j.assigned,true,r.agency_received_usd_cents,r.driver_paid_usd_cents,r.helper_paid_cup_cents,btrim(p_reason));
 insert into app_private.tuktuk_company_manual_cancellations_v1(journal_id,revision,request_key,reason,actor) values(j.id,v,p_key,btrim(p_reason),a);
 return v;
end $$;
create function app_private.tuktuk_company_manual_correct_cancellation_v1(p_project uuid,p_company uuid,p_day uuid,p_key uuid,p_expected integer,p_delivered integer,p_reason text)
returns integer language plpgsql security definer set search_path='' as $$
declare j app_private.tuktuk_company_manual_journals_v1%rowtype;r app_private.tuktuk_company_manual_journal_revisions_v1%rowtype;e app_private.tuktuk_company_manual_cancellations_v1%rowtype;z app_private.tuktuk_company_manual_cancellation_corrections_v1%rowtype;a uuid:=app_private.tuktuk_company_actor();v integer;
begin
 if a is null or not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select * into j from app_private.tuktuk_company_manual_journals_v1 where id=p_day and project_id=p_project and company_id=p_company for update;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_expected is null or p_expected<1 or p_delivered is null or p_delivered not between 0 and j.assigned or p_reason is null or length(btrim(p_reason)) not between 8 and 300 then raise exception 'INVALID' using errcode='22023';end if;
 select * into e from app_private.tuktuk_company_manual_cancellations_v1 where journal_id=j.id;
 if not found then raise exception 'MANUAL_NOT_CANCELLED' using errcode='22023';end if;
 select * into z from app_private.tuktuk_company_manual_cancellation_corrections_v1 where journal_id=j.id;
 if found then
  if z.request_key=p_key and z.actor=a and z.reason=btrim(p_reason) and exists(select 1 from app_private.tuktuk_company_manual_journal_revisions_v1 where journal_id=j.id and version=z.revision and delivered=p_delivered) then return z.revision;end if;
  raise exception 'MANUAL_ALREADY_CORRECTED' using errcode='22023';end if;
 select * into r from app_private.tuktuk_company_manual_journal_revisions_v1 where journal_id=j.id order by version desc limit 1;
 if r.version is distinct from p_expected or r.version is distinct from e.revision or r.closed is distinct from true then raise exception 'STALE_OR_CLOSED' using errcode='22023';end if;
 -- Correct factually incorrect cancellation with a new audit revision; never reopen.
 v:=r.version+1;
 insert into app_private.tuktuk_company_manual_journal_revisions_v1(journal_id,version,request_key,delivered,not_performed,closed,agency_received_usd_cents,driver_paid_usd_cents,helper_paid_cup_cents,note,actor)
 values(j.id,v,p_key,p_delivered,j.assigned-p_delivered,true,r.agency_received_usd_cents,r.driver_paid_usd_cents,r.helper_paid_cup_cents,btrim(p_reason),a);
 insert into app_private.tuktuk_company_manual_cancellation_corrections_v1(journal_id,revision,request_key,reason,actor) values(j.id,v,p_key,btrim(p_reason),a);
 return v;
end $$;
create function public.tuktuk_company_manual_cancel_v1(p_project uuid,p_company uuid,p_day uuid,p_key uuid,p_expected integer,p_reason text) returns integer language sql security invoker set search_path='' as $$select app_private.tuktuk_company_manual_cancel_v1($1,$2,$3,$4,$5,$6)$$;
create function public.tuktuk_company_manual_correct_cancellation_v1(p_project uuid,p_company uuid,p_day uuid,p_key uuid,p_expected integer,p_delivered integer,p_reason text) returns integer language sql security invoker set search_path='' as $$select app_private.tuktuk_company_manual_correct_cancellation_v1($1,$2,$3,$4,$5,$6,$7)$$;
revoke all on function app_private.tuktuk_company_manual_cancel_v1(uuid,uuid,uuid,uuid,integer,text),public.tuktuk_company_manual_cancel_v1(uuid,uuid,uuid,uuid,integer,text),app_private.tuktuk_company_manual_correct_cancellation_v1(uuid,uuid,uuid,uuid,integer,integer,text),public.tuktuk_company_manual_correct_cancellation_v1(uuid,uuid,uuid,uuid,integer,integer,text) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_manual_cancel_v1(uuid,uuid,uuid,uuid,integer,text),public.tuktuk_company_manual_cancel_v1(uuid,uuid,uuid,uuid,integer,text),app_private.tuktuk_company_manual_correct_cancellation_v1(uuid,uuid,uuid,uuid,integer,integer,text),public.tuktuk_company_manual_correct_cancellation_v1(uuid,uuid,uuid,uuid,integer,integer,text) to authenticated;
commit;
