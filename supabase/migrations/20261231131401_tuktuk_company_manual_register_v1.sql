-- Candidate only: administrative record of direct contracts, no charge, payout or dispatch.
begin;
create table app_private.tuktuk_company_manual_terms_v1 (
 company_id uuid primary key, project_id uuid not null,
 driver_usd_cents integer not null check(driver_usd_cents between 1 and 1000000),
 agency_usd_cents integer not null check(agency_usd_cents between 0 and 1000000),
 helper_cup_cents integer not null check(helper_cup_cents between 0 and 100000000),
 created_by uuid not null, created_at timestamptz not null default now(),
 foreign key(company_id,project_id) references public.tuktuk_company_accounts(id,project_id)
);
create table app_private.tuktuk_company_manual_journals_v1 (
 id uuid primary key default gen_random_uuid(), company_id uuid not null, project_id uuid not null,
 request_key uuid not null, service_date date not null, driver_user_id uuid not null,
 assigned integer not null check(assigned between 1 and 500),
 driver_usd_cents integer not null check(driver_usd_cents between 1 and 1000000),
 agency_usd_cents integer not null check(agency_usd_cents between 0 and 1000000),
 helper_cup_cents integer not null check(helper_cup_cents between 0 and 100000000),
 created_by uuid not null, created_at timestamptz not null default now(),
 foreign key(company_id,project_id) references public.tuktuk_company_accounts(id,project_id),
 unique(company_id,request_key), unique(company_id,service_date,driver_user_id)
);
create table app_private.tuktuk_company_manual_journal_revisions_v1 (
 id uuid primary key default gen_random_uuid(), journal_id uuid not null references app_private.tuktuk_company_manual_journals_v1(id),
 version integer not null check(version>0), request_key uuid not null,
 delivered integer check(delivered between 0 and 500), not_performed integer check(not_performed between 0 and 500),
 closed boolean not null, agency_received_usd_cents bigint check(agency_received_usd_cents>=0),
 driver_paid_usd_cents bigint check(driver_paid_usd_cents>=0),helper_paid_cup_cents bigint check(helper_paid_cup_cents>=0),
 note text not null check(length(note)<=300), actor uuid not null, happened_at timestamptz not null default now(),
 unique(journal_id,version),unique(journal_id,request_key),
 check(not closed or delivered is not null and not_performed is not null)
);
alter table app_private.tuktuk_company_manual_terms_v1 enable row level security;
alter table app_private.tuktuk_company_manual_journals_v1 enable row level security;
alter table app_private.tuktuk_company_manual_journal_revisions_v1 enable row level security;
revoke all on app_private.tuktuk_company_manual_terms_v1,app_private.tuktuk_company_manual_journals_v1,app_private.tuktuk_company_manual_journal_revisions_v1 from public,anon,authenticated,service_role;
create function app_private.tuktuk_company_manual_list_v1(p_project uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'manual',t.company_id is not null,'driver_usd_cents',t.driver_usd_cents,'agency_usd_cents',t.agency_usd_cents,'helper_cup_cents',t.helper_cup_cents) order by c.created_at,c.id),'[]'::jsonb) from public.tuktuk_company_accounts c left join app_private.tuktuk_company_manual_terms_v1 t on t.company_id=c.id and t.project_id=c.project_id where c.project_id=p_project and c.active);
end $$;
create function app_private.tuktuk_company_manual_create_v1(p_project uuid,p_name text,p_driver integer,p_agency integer,p_helper integer) returns uuid language plpgsql security definer set search_path='' as $$
declare c uuid; t app_private.tuktuk_company_manual_terms_v1%rowtype;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if p_name is null or length(btrim(p_name)) not between 1 and 70 or p_driver is null or p_driver not between 1 and 1000000 or p_agency is null or p_agency not between 0 and 1000000 or p_driver+p_agency>1000000 or p_helper is null or p_helper not between 0 and 100000000 then raise exception 'INVALID' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_project::text||':'||lower(btrim(p_name)),0));
 select id into c from public.tuktuk_company_accounts where project_id=p_project and lower(btrim(name))=lower(btrim(p_name));
 if found then
  select * into t from app_private.tuktuk_company_manual_terms_v1 where company_id=c and project_id=p_project;
  if not found or t.driver_usd_cents<>p_driver or t.agency_usd_cents<>p_agency or t.helper_cup_cents<>p_helper then raise exception 'NAME_CONFLICT' using errcode='22023';end if;
  return c;
 end if;
 -- Zero automated commission, no member, pilot, invitation, order, offer, wallet or financial transfer.
 c:=(app_private.tuktuk_company_save_contract(p_project,null,btrim(p_name),p_driver+p_agency,0,p_helper)->>'company_id')::uuid;
 insert into app_private.tuktuk_company_manual_terms_v1 values(c,p_project,p_driver,p_agency,p_helper,app_private.tuktuk_company_actor(),now());return c;
end $$;
create function app_private.tuktuk_company_manual_days_v1(p_project uuid,p_company uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) or not exists(select 1 from app_private.tuktuk_company_manual_terms_v1 where project_id=p_project and company_id=p_company) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(z order by z->>'service_date' desc,z->>'id'),'[]'::jsonb) from (select jsonb_build_object('id',j.id,'service_date',j.service_date,'driver_name',p.display_name,'assigned',j.assigned,'driver_usd_cents',j.driver_usd_cents,'agency_usd_cents',j.agency_usd_cents,'helper_cup_cents',j.helper_cup_cents,'version',coalesce(r.version,0),'delivered',r.delivered,'not_performed',r.not_performed,'closed',coalesce(r.closed,false),'agency_received_usd_cents',r.agency_received_usd_cents,'driver_paid_usd_cents',r.driver_paid_usd_cents,'helper_paid_cup_cents',r.helper_paid_cup_cents,'note',r.note,'updated_at',coalesce(r.happened_at,j.created_at)) z from app_private.tuktuk_company_manual_journals_v1 j join public.profiles p on p.id=j.driver_user_id left join lateral(select * from app_private.tuktuk_company_manual_journal_revisions_v1 v where v.journal_id=j.id order by v.version desc limit 1)r on true where j.company_id=p_company and j.project_id=p_project order by j.service_date desc,j.id limit 100) a);
end $$;
create function app_private.tuktuk_company_manual_drivers_v1(p_project uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('id',d.user_id,'name',p.display_name) order by p.display_name,d.user_id),'[]'::jsonb) from public.driver_profiles d join public.profiles p on p.id=d.user_id where d.project_id=p_project and d.status='active');
end $$;
create function app_private.tuktuk_company_manual_add_day_v1(p_project uuid,p_company uuid,p_key uuid,p_date date,p_driver uuid,p_assigned integer) returns uuid language plpgsql security definer set search_path='' as $$
declare t app_private.tuktuk_company_manual_terms_v1%rowtype;j app_private.tuktuk_company_manual_journals_v1%rowtype;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select * into t from app_private.tuktuk_company_manual_terms_v1 where project_id=p_project and company_id=p_company for update;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_date is null or p_date>timezone('America/Havana',now())::date or p_driver is null or p_assigned is null or p_assigned not between 1 and 500 or not exists(select 1 from public.driver_profiles where project_id=p_project and user_id=p_driver and status='active') then raise exception 'INVALID' using errcode='22023';end if;
 select * into j from app_private.tuktuk_company_manual_journals_v1 where company_id=p_company and (request_key=p_key or (service_date=p_date and driver_user_id=p_driver));
 if found then if j.request_key<>p_key or j.service_date<>p_date or j.driver_user_id<>p_driver or j.assigned<>p_assigned then raise exception 'DAY_CONFLICT' using errcode='22023';end if;return j.id;end if;
 insert into app_private.tuktuk_company_manual_journals_v1(company_id,project_id,request_key,service_date,driver_user_id,assigned,driver_usd_cents,agency_usd_cents,helper_cup_cents,created_by) values(p_company,p_project,p_key,p_date,p_driver,p_assigned,t.driver_usd_cents,t.agency_usd_cents,t.helper_cup_cents,app_private.tuktuk_company_actor()) returning * into j;return j.id;
end $$;
create function app_private.tuktuk_company_manual_record_v1(p_project uuid,p_company uuid,p_day uuid,p_key uuid,p_expected integer,p_delivered integer,p_not_performed integer,p_closed boolean,p_agency bigint,p_driver bigint,p_helper bigint,p_note text) returns integer language plpgsql security definer set search_path='' as $$
declare j app_private.tuktuk_company_manual_journals_v1%rowtype;r app_private.tuktuk_company_manual_journal_revisions_v1%rowtype;v integer;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select * into j from app_private.tuktuk_company_manual_journals_v1 where id=p_day and project_id=p_project and company_id=p_company for update;if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_expected is null or p_expected<0 or p_closed is null or p_note is null or length(p_note)>300 or p_delivered<0 or p_not_performed<0 or coalesce(p_delivered,0)+coalesce(p_not_performed,0)>j.assigned or (p_closed and (p_delivered is null or p_not_performed is null or p_delivered+p_not_performed<>j.assigned)) or p_agency<0 or p_driver<0 or p_helper<0 or (p_agency is not null and (p_delivered is null or p_agency>p_delivered::bigint*j.agency_usd_cents)) or (p_driver is not null and (p_delivered is null or p_driver>p_delivered::bigint*j.driver_usd_cents)) or p_helper>j.helper_cup_cents then raise exception 'INVALID' using errcode='22023';end if;
 select * into r from app_private.tuktuk_company_manual_journal_revisions_v1 where journal_id=p_day and request_key=p_key;
 if found then if (r.delivered,r.not_performed,r.closed,r.agency_received_usd_cents,r.driver_paid_usd_cents,r.helper_paid_cup_cents,r.note) is distinct from (p_delivered,p_not_performed,p_closed,p_agency,p_driver,p_helper,p_note) then raise exception 'KEY_CONFLICT' using errcode='22023';end if;return r.version;end if;
 select * into r from app_private.tuktuk_company_manual_journal_revisions_v1 where journal_id=p_day order by version desc limit 1;v:=coalesce(r.version,0);
 if p_expected<>v or (r.closed and (not p_closed or p_delivered is distinct from r.delivered or p_not_performed is distinct from r.not_performed)) then raise exception 'STALE_OR_CLOSED' using errcode='22023';end if;
 if (p_agency is distinct from r.agency_received_usd_cents or p_driver is distinct from r.driver_paid_usd_cents or p_helper is distinct from r.helper_paid_cup_cents) and length(btrim(p_note))=0 then raise exception 'AUDIT_NOTE_REQUIRED' using errcode='22023';end if;
 insert into app_private.tuktuk_company_manual_journal_revisions_v1(journal_id,version,request_key,delivered,not_performed,closed,agency_received_usd_cents,driver_paid_usd_cents,helper_paid_cup_cents,note,actor) values(p_day,v+1,p_key,p_delivered,p_not_performed,p_closed,p_agency,p_driver,p_helper,p_note,app_private.tuktuk_company_actor());return v+1;
end $$;
create function public.tuktuk_company_manual_list_v1(p_project uuid) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_manual_list_v1($1)$$;
create function public.tuktuk_company_manual_create_v1(p_project uuid,p_name text,p_driver integer,p_agency integer,p_helper integer) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_manual_create_v1($1,$2,$3,$4,$5)$$;
create function public.tuktuk_company_manual_days_v1(p_project uuid,p_company uuid) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_manual_days_v1($1,$2)$$;
create function public.tuktuk_company_manual_drivers_v1(p_project uuid) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_manual_drivers_v1($1)$$;
create function public.tuktuk_company_manual_add_day_v1(p_project uuid,p_company uuid,p_key uuid,p_date date,p_driver uuid,p_assigned integer) returns uuid language sql security invoker set search_path='' as $$select app_private.tuktuk_company_manual_add_day_v1($1,$2,$3,$4,$5,$6)$$;
create function public.tuktuk_company_manual_record_v1(p_project uuid,p_company uuid,p_day uuid,p_key uuid,p_expected integer,p_delivered integer,p_not_performed integer,p_closed boolean,p_agency bigint,p_driver bigint,p_helper bigint,p_note text) returns integer language sql security invoker set search_path='' as $$select app_private.tuktuk_company_manual_record_v1($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)$$;
do $$declare f record;begin for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('public','app_private') and p.proname in ('tuktuk_company_manual_list_v1','tuktuk_company_manual_create_v1','tuktuk_company_manual_days_v1','tuktuk_company_manual_drivers_v1','tuktuk_company_manual_add_day_v1','tuktuk_company_manual_record_v1') loop execute format('revoke all on function %s from public,anon,authenticated,service_role',f.sig);execute format('grant execute on function %s to authenticated',f.sig);end loop;end $$;
commit;
