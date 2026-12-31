-- Source candidate: general company profile and immutable manual agreement revisions.
-- No invitation, activation, dispatch, automated quote, charge or payment.
begin;
create table app_private.tuktuk_company_legacy_binding_v2(
 project_id uuid primary key,company_id uuid not null unique,
 foreign key(company_id,project_id) references public.tuktuk_company_accounts(id,project_id)
);
alter table app_private.tuktuk_company_legacy_binding_v2 enable row level security;
revoke all on app_private.tuktuk_company_legacy_binding_v2 from public,anon,authenticated,service_role;
-- Existing exact company identity, if unambiguous; no company creation or rename.
insert into app_private.tuktuk_company_legacy_binding_v2(project_id,company_id)
select project_id,(array_agg(id))[1] from public.tuktuk_company_accounts where lower(btrim(name))='print market' group by project_id having count(*)=1;
create function app_private.tuktuk_company_legacy_print_market_v2(p_project uuid)
returns uuid language plpgsql stable security definer set search_path='' as $$
declare c uuid;n bigint;
begin
 select company_id into c from app_private.tuktuk_company_legacy_binding_v2 where project_id=p_project;
 if found then return c;end if;
 select count(*),(array_agg(id))[1] into n,c from public.tuktuk_company_accounts where project_id=p_project and lower(btrim(name))='print market';
 if n>1 then raise exception 'LEGACY_COMPANY_CONFLICT' using errcode='22023';end if;
 return c;
end $$;
revoke all on function app_private.tuktuk_company_legacy_print_market_v2(uuid) from public,anon,authenticated,service_role;
create or replace function app_private.tuktuk_company_print_market_contact_get(p_project uuid)
 returns jsonb language plpgsql stable security definer set search_path='' as $$
declare c uuid; n bigint;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'CONTACT_FORBIDDEN' using errcode='42501';end if;
 c:=app_private.tuktuk_company_legacy_print_market_v2(p_project);n:=case when c is null then 0 else 1 end;
 if n>1 then raise exception 'CONTACT_COMPANY_CONFLICT' using errcode='22023';end if;
 if n=0 then return null;end if;
 return app_private.tuktuk_company_contact_get(c);
end $$;
create or replace function app_private.tuktuk_company_print_market_contact_save(p_project uuid,p_email text,p_whatsapp text)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare c uuid; n bigint;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'CONTACT_FORBIDDEN' using errcode='42501';end if;
 -- Same project lock as prepare_print_market; creation and contact write are atomic and idempotent.
 perform 1 from public.projects where id=p_project and slug='tuktuk-control' for update;
 if not found then raise exception 'CONTACT_FORBIDDEN' using errcode='42501';end if;
 c:=app_private.tuktuk_company_legacy_print_market_v2(p_project);n:=case when c is null then 0 else 1 end;
 if n>1 then raise exception 'CONTACT_COMPANY_CONFLICT' using errcode='22023';end if;
 if n=0 then
   c:=(app_private.tuktuk_company_save_contract(p_project,null,'Print Market',250,1500,300000)->>'company_id')::uuid;
 end if;
 -- Existing contract, members, pilot, and invitation state: never edit here.
 return app_private.tuktuk_company_contact_save(c,p_email,p_whatsapp);
end $$;
create or replace function app_private.tuktuk_company_prepare_print_market(p_project uuid,p_manager_email text)
returns uuid language plpgsql security definer set search_path='' as $$
declare c uuid; n bigint; good boolean;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'PILOT_MANAGEMENT_FORBIDDEN' using errcode='42501';end if;
 perform 1 from public.projects where id=p_project and slug='tuktuk-control' for update;
 if not found then raise exception 'PILOT_MANAGEMENT_FORBIDDEN' using errcode='42501';end if;
 c:=app_private.tuktuk_company_legacy_print_market_v2(p_project);n:=case when c is null then 0 else 1 end;
 if n>1 then raise exception 'PILOT_CONTRACT_CONFLICT' using errcode='22023';end if;
 if n=0 then
  c:=(app_private.tuktuk_company_save_contract(p_project,null,'Print Market',250,1500,300000)->>'company_id')::uuid;
 else
  select true into good from public.tuktuk_company_accounts a join app_private.tuktuk_company_contract_versions v on v.company_id=a.id and v.version=a.current_version where a.id=c and a.active and v.usd_cents_per_delivery=250 and v.commission_bps=1500 and v.helper_cup_cents=300000 for update of a;
  if not coalesce(good,false) then raise exception 'PILOT_CONTRACT_CONFLICT' using errcode='22023';end if;
 end if;
 -- This resolves and locks the existing verified identity, not a new account or invite.
 return app_private.tuktuk_company_prepare_access_pilot(c,p_manager_email);
end $$;
create or replace function app_private.tuktuk_company_print_market_pilot_status(p_project uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare n bigint; c uuid; d jsonb;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'PILOT_MANAGEMENT_FORBIDDEN' using errcode='42501';end if;
 c:=app_private.tuktuk_company_legacy_print_market_v2(p_project);n:=case when c is null then 0 else 1 end;
 if n>1 then raise exception 'PILOT_CONTRACT_CONFLICT' using errcode='22023';end if;
 if n=0 then return null;end if;
 select jsonb_build_object('company_id',a.id,'prepared',p.company_id is not null,'enabled',coalesce(p.enabled,false),
  'manager_email',u.email,'member_active',coalesce(m.active,false))
 into d from public.tuktuk_company_accounts a
 left join app_private.tuktuk_company_access_pilots p on p.company_id=a.id
 left join auth.users u on u.id=p.manager_user_id
 left join public.tuktuk_company_memberships m on m.company_id=a.id and m.user_id=p.manager_user_id
 where a.id=c and a.active;
 if d is null then raise exception 'PILOT_CONTRACT_CONFLICT' using errcode='22023';end if;
 return d;
end $$;
create or replace function app_private.tuktuk_company_issue_print_market_invite(p_company uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare a app_private.tuktuk_company_access_pilots%rowtype; c public.tuktuk_company_accounts%rowtype; mail text;
begin
 select * into c from public.tuktuk_company_accounts where id=p_company and active and id=app_private.tuktuk_company_legacy_print_market_v2(project_id) for update;
 if not found or not app_private.tuktuk_company_manager(c.project_id) then raise exception 'PILOT_MANAGEMENT_FORBIDDEN' using errcode='42501';end if;
 select * into a from app_private.tuktuk_company_access_pilots where company_id=c.id and project_id=c.project_id for update;
 if not found or exists(select 1 from public.tuktuk_company_memberships m where m.company_id=c.id and m.user_id=a.manager_user_id and m.active)
 or exists(select 1 from public.project_members m where m.project_id=c.project_id and m.user_id=a.manager_user_id)
 then raise exception 'PILOT_ACTIVATION_NOT_READY' using errcode='22023';end if;
 select lower(btrim(u.email)) into mail from auth.users u where u.id=a.manager_user_id and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false) and coalesce(u.banned_until,'-infinity'::timestamptz)<=now();
 if mail is null then raise exception 'PILOT_MANAGER_IDENTITY_INVALID' using errcode='22023';end if;
 return app_private.tuktuk_company_invite(c.id,mail,48);
end $$;

create table app_private.tuktuk_company_manual_term_versions_v2(
 company_id uuid not null references app_private.tuktuk_company_manual_terms_v1(company_id),
 version integer not null check(version>0),request_key uuid,
 driver_usd_cents integer not null check(driver_usd_cents between 1 and 1000000),
 agency_usd_cents integer not null check(agency_usd_cents between 0 and 1000000),
 helper_cup_cents integer not null check(helper_cup_cents between 0 and 100000000),
 actor uuid not null,happened_at timestamptz not null,reason text not null check(length(reason) between 1 and 300),
 primary key(company_id,version),unique(company_id,request_key)
);
alter table app_private.tuktuk_company_manual_term_versions_v2 enable row level security;
revoke all on app_private.tuktuk_company_manual_term_versions_v2 from public,anon,authenticated,service_role;
alter table app_private.tuktuk_company_manual_terms_v1 add column current_version integer not null default 1 check(current_version>0);
-- Initial history from actual stored agreement. Do not infer historic rates or change any journal.
insert into app_private.tuktuk_company_manual_term_versions_v2(company_id,version,driver_usd_cents,agency_usd_cents,helper_cup_cents,actor,happened_at,reason)
select company_id,1,driver_usd_cents,agency_usd_cents,helper_cup_cents,created_by,created_at,'Acuerdo existente' from app_private.tuktuk_company_manual_terms_v1;
create function app_private.tuktuk_company_manual_term_initial_v2() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into app_private.tuktuk_company_manual_term_versions_v2(company_id,version,driver_usd_cents,agency_usd_cents,helper_cup_cents,actor,happened_at,reason)
 values(new.company_id,1,new.driver_usd_cents,new.agency_usd_cents,new.helper_cup_cents,new.created_by,new.created_at,'Acuerdo inicial');return new;
end $$;
create trigger manual_term_initial_v2 after insert on app_private.tuktuk_company_manual_terms_v1 for each row execute function app_private.tuktuk_company_manual_term_initial_v2();
create function app_private.tuktuk_company_manual_term_immutable_v2() returns trigger language plpgsql set search_path='' as $$begin raise exception 'TERM_VERSION_IMMUTABLE' using errcode='22023';end $$;
create trigger manual_term_immutable_v2 before update or delete on app_private.tuktuk_company_manual_term_versions_v2 for each row execute function app_private.tuktuk_company_manual_term_immutable_v2();
revoke all on function app_private.tuktuk_company_manual_term_initial_v2(),app_private.tuktuk_company_manual_term_immutable_v2() from public,anon,authenticated,service_role;
alter table app_private.tuktuk_company_manual_journals_v1 add column terms_version integer;
alter table app_private.tuktuk_company_manual_journals_v1 add foreign key(company_id,terms_version) references app_private.tuktuk_company_manual_term_versions_v2(company_id,version);
create or replace function app_private.tuktuk_company_manual_add_day_v1(p_project uuid,p_company uuid,p_key uuid,p_date date,p_driver uuid,p_assigned integer) returns uuid language plpgsql security definer set search_path='' as $$
declare t app_private.tuktuk_company_manual_terms_v1%rowtype;j app_private.tuktuk_company_manual_journals_v1%rowtype;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select * into t from app_private.tuktuk_company_manual_terms_v1 where project_id=p_project and company_id=p_company for update;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if p_key is null or p_date is null or p_date>timezone('America/Havana',now())::date or p_driver is null or p_assigned is null or p_assigned not between 1 and 500 or not exists(select 1 from public.driver_profiles where project_id=p_project and user_id=p_driver and status='active') then raise exception 'INVALID' using errcode='22023';end if;
 select * into j from app_private.tuktuk_company_manual_journals_v1 where company_id=p_company and (request_key=p_key or (service_date=p_date and driver_user_id=p_driver));
 if found then if j.request_key<>p_key or j.service_date<>p_date or j.driver_user_id<>p_driver or j.assigned<>p_assigned then raise exception 'DAY_CONFLICT' using errcode='22023';end if;return j.id;end if;
 insert into app_private.tuktuk_company_manual_journals_v1(company_id,project_id,request_key,service_date,driver_user_id,assigned,driver_usd_cents,agency_usd_cents,helper_cup_cents,created_by,terms_version) values(p_company,p_project,p_key,p_date,p_driver,p_assigned,t.driver_usd_cents,t.agency_usd_cents,t.helper_cup_cents,app_private.tuktuk_company_actor(),t.current_version) returning * into j;return j.id;
end $$;
create function app_private.admin_tuktuk_company_profile_v2(p_project uuid,p_company uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select * into c from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 return jsonb_build_object('company_id',c.id,'name',c.name,'contract_version',c.current_version,
  'contact',app_private.tuktuk_company_contact_get(c.id),
  'manual_terms',(select jsonb_build_object('version',t.current_version,'driver_usd_cents',t.driver_usd_cents,'agency_usd_cents',t.agency_usd_cents,'helper_cup_cents',t.helper_cup_cents) from app_private.tuktuk_company_manual_terms_v1 t where t.company_id=c.id and t.project_id=p_project),
  'access',(select jsonb_build_object('prepared',true,'enabled',a.enabled,'manager_email',u.email,'member_active',coalesce(m.active,false)) from app_private.tuktuk_company_access_pilots a join auth.users u on u.id=a.manager_user_id left join public.tuktuk_company_memberships m on m.company_id=a.company_id and m.project_id=a.project_id and m.user_id=a.manager_user_id and m.role='empresa' where a.company_id=c.id and a.project_id=p_project));
end $$;
create function app_private.admin_tuktuk_company_profile_rename_v2(p_project uuid,p_company uuid,p_expected integer,p_name text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;v app_private.tuktuk_company_contract_versions%rowtype;n text:=btrim(p_name);
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if n is null or length(n) not between 1 and 70 or n~'[[:cntrl:]]' or p_expected is null then raise exception 'INVALID' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_project::text||':'||lower(n),0));
 select * into c from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active for update;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if c.current_version<>p_expected then raise exception 'STALE_CONTRACT' using errcode='22023';end if;
 if c.name=n then return jsonb_build_object('company_id',c.id,'version',c.current_version);end if;
 if exists(select 1 from public.tuktuk_company_accounts where project_id=p_project and id<>c.id and lower(btrim(name))=lower(n))
 or (lower(n)='print market' and exists(select 1 from app_private.tuktuk_company_legacy_binding_v2 b where b.project_id=p_project and b.company_id<>c.id)) then raise exception 'NAME_CONFLICT' using errcode='22023';end if;
 if lower(btrim(c.name))='print market' then
  insert into app_private.tuktuk_company_legacy_binding_v2 values(p_project,c.id) on conflict(project_id) do nothing;
  if not exists(select 1 from app_private.tuktuk_company_legacy_binding_v2 where project_id=p_project and company_id=c.id) then raise exception 'LEGACY_COMPANY_CONFLICT' using errcode='22023';end if;
 end if;
 select * into strict v from app_private.tuktuk_company_contract_versions where company_id=c.id and version=c.current_version;
 return app_private.tuktuk_company_save_contract(p_project,c.id,n,v.usd_cents_per_delivery,v.commission_bps,v.helper_cup_cents);
end $$;
create function app_private.admin_tuktuk_company_profile_contact_v2(p_project uuid,p_company uuid,p_expected integer,p_email text,p_phone text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare c uuid;v integer;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select id into c from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active for update;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select coalesce(max(version),0) into v from app_private.tuktuk_company_contact_versions where company_id=c;
 if p_expected is null or v<>p_expected then raise exception 'STALE_CONTACT' using errcode='22023';end if;
 return app_private.tuktuk_company_contact_save(c,p_email,p_phone);
end $$;
create function app_private.admin_tuktuk_company_manual_terms_v2(p_project uuid,p_company uuid,p_expected integer,p_key uuid,p_driver integer,p_agency integer,p_helper integer,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare t app_private.tuktuk_company_manual_terms_v1%rowtype;c public.tuktuk_company_accounts%rowtype;r app_private.tuktuk_company_manual_term_versions_v2%rowtype;a uuid:=app_private.tuktuk_company_actor();v integer;
begin
 if a is null or not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if p_expected is null or p_key is null or p_driver is null or p_driver not between 1 and 1000000 or p_agency is null or p_agency not between 0 and 1000000 or p_driver+p_agency>1000000 or p_helper is null or p_helper not between 0 and 100000000 or p_reason is null or length(btrim(p_reason)) not between 8 and 300 then raise exception 'INVALID' using errcode='22023';end if;
 select * into t from app_private.tuktuk_company_manual_terms_v1 where project_id=p_project and company_id=p_company for update;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select * into r from app_private.tuktuk_company_manual_term_versions_v2 where company_id=p_company and request_key=p_key;
 if found then
  if (r.driver_usd_cents,r.agency_usd_cents,r.helper_cup_cents,r.actor,r.reason) is distinct from (p_driver,p_agency,p_helper,a,btrim(p_reason)) then raise exception 'KEY_CONFLICT' using errcode='22023';end if;
  return jsonb_build_object('company_id',p_company,'version',r.version);
 end if;
 if t.current_version<>p_expected then raise exception 'STALE_TERMS' using errcode='22023';end if;
 if (t.driver_usd_cents,t.agency_usd_cents,t.helper_cup_cents) is not distinct from (p_driver,p_agency,p_helper) then return jsonb_build_object('company_id',p_company,'version',t.current_version);end if;
 select * into c from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active for update;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 v:=t.current_version+1;
 -- Underlying ordinary contract remains zero automated commission; actual direct share is stored in term revisions.
 perform app_private.tuktuk_company_save_contract(p_project,c.id,c.name,p_driver+p_agency,0,p_helper);
 insert into app_private.tuktuk_company_manual_term_versions_v2(company_id,version,request_key,driver_usd_cents,agency_usd_cents,helper_cup_cents,actor,happened_at,reason) values(c.id,v,p_key,p_driver,p_agency,p_helper,a,clock_timestamp(),btrim(p_reason));
 update app_private.tuktuk_company_manual_terms_v1 set current_version=v,driver_usd_cents=p_driver,agency_usd_cents=p_agency,helper_cup_cents=p_helper where company_id=c.id;
 return jsonb_build_object('company_id',c.id,'version',v);
end $$;
create function app_private.admin_tuktuk_company_contract_terms_v2(p_project uuid,p_company uuid,p_expected integer,p_gross integer,p_commission integer,p_helper bigint)
returns jsonb language plpgsql security definer set search_path='' as $$
declare c public.tuktuk_company_accounts%rowtype;v app_private.tuktuk_company_contract_versions%rowtype;has_enabled boolean;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if p_expected is null then raise exception 'INVALID' using errcode='22023';end if;
 -- Direct manual term editor uses its own revision and zero automated commission, never this path.
 if exists(select 1 from app_private.tuktuk_company_manual_terms_v1 where company_id=p_company) then raise exception 'USE_MANUAL_TERMS' using errcode='22023';end if;
 select * into c from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active for update;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 if exists(select 1 from app_private.tuktuk_company_access_pilots a where a.company_id=c.id and a.project_id=p_project and a.enabled) then raise exception 'ACTIVE_AUTOMATED_AGREEMENT' using errcode='22023';end if;
 if to_regclass('app_private.tuktuk_company_intake_policy_v3') is not null then
  execute 'select exists(select 1 from app_private.tuktuk_company_intake_policy_v3 where company_id=$1 and enabled)' into has_enabled using p_company;
  if has_enabled then raise exception 'ACTIVE_AUTOMATED_AGREEMENT' using errcode='22023';end if;
 end if;
 if to_regclass('app_private.tuktuk_company_direct_execution_policy_v3') is not null then
  execute 'select exists(select 1 from app_private.tuktuk_company_direct_execution_policy_v3 where project_id=$1 and enabled)' into has_enabled using p_project;
  if has_enabled then raise exception 'ACTIVE_AUTOMATED_AGREEMENT' using errcode='22023';end if;
 end if;
 if c.current_version<>p_expected then raise exception 'STALE_CONTRACT' using errcode='22023';end if;
 select * into strict v from app_private.tuktuk_company_contract_versions where company_id=c.id and version=c.current_version;
 if (v.usd_cents_per_delivery,v.commission_bps,v.helper_cup_cents) is not distinct from (p_gross,p_commission,p_helper) then return jsonb_build_object('company_id',c.id,'version',c.current_version);end if;
 return app_private.tuktuk_company_save_contract(p_project,c.id,c.name,p_gross,p_commission,p_helper);
end $$;
create function app_private.admin_tuktuk_company_prepare_access_v2(p_project uuid,p_company uuid,p_manager_email text)
returns uuid language plpgsql security definer set search_path='' as $$
declare c uuid;u uuid;n bigint;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select id into c from public.tuktuk_company_accounts where id=p_company and project_id=p_project and active for update;
 if not found then raise exception 'FORBIDDEN' using errcode='42501';end if;
 select count(*),(array_agg(id))[1] into n,u from auth.users where lower(btrim(email))=lower(btrim(p_manager_email)) and email_confirmed_at is not null and deleted_at is null and not coalesce(is_anonymous,false) and coalesce(banned_until,'-infinity'::timestamptz)<=now();
 if n<>1 then raise exception 'MANAGER_IDENTITY_INVALID' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text||':company_access_v2',0));
 if exists(select 1 from public.tuktuk_company_memberships m where m.user_id=u and m.company_id<>c and m.active)
 or exists(select 1 from app_private.tuktuk_company_access_pilots a where a.manager_user_id=u and a.company_id<>c) then raise exception 'MANAGER_OTHER_COMPANY' using errcode='42501';end if;
 return app_private.tuktuk_company_prepare_access_pilot(c,p_manager_email);
end $$;
create function public.admin_tuktuk_company_prepare_access_v2(p_project uuid,p_company uuid,p_manager_email text) returns uuid language sql security invoker set search_path='' as $$select app_private.admin_tuktuk_company_prepare_access_v2($1,$2,$3)$$;
revoke all on function app_private.admin_tuktuk_company_prepare_access_v2(uuid,uuid,text), public.admin_tuktuk_company_prepare_access_v2(uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function app_private.admin_tuktuk_company_prepare_access_v2(uuid,uuid,text), public.admin_tuktuk_company_prepare_access_v2(uuid,uuid,text) to authenticated;
create function public.admin_tuktuk_company_profile_v2(p_project uuid,p_company uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.admin_tuktuk_company_profile_v2($1,$2)$$;
create function public.admin_tuktuk_company_profile_rename_v2(p_project uuid,p_company uuid,p_expected integer,p_name text) returns jsonb language sql security invoker set search_path='' as $$select app_private.admin_tuktuk_company_profile_rename_v2($1,$2,$3,$4)$$;
create function public.admin_tuktuk_company_profile_contact_v2(p_project uuid,p_company uuid,p_expected integer,p_email text,p_phone text) returns jsonb language sql security invoker set search_path='' as $$select app_private.admin_tuktuk_company_profile_contact_v2($1,$2,$3,$4,$5)$$;
create function public.admin_tuktuk_company_manual_terms_v2(p_project uuid,p_company uuid,p_expected integer,p_key uuid,p_driver integer,p_agency integer,p_helper integer,p_reason text) returns jsonb language sql security invoker set search_path='' as $$select app_private.admin_tuktuk_company_manual_terms_v2($1,$2,$3,$4,$5,$6,$7,$8)$$;
create function public.admin_tuktuk_company_contract_terms_v2(p_project uuid,p_company uuid,p_expected integer,p_gross integer,p_commission integer,p_helper bigint) returns jsonb language sql security invoker set search_path='' as $$select app_private.admin_tuktuk_company_contract_terms_v2($1,$2,$3,$4,$5,$6)$$;
revoke all on function app_private.admin_tuktuk_company_profile_v2(uuid,uuid),public.admin_tuktuk_company_profile_v2(uuid,uuid),app_private.admin_tuktuk_company_profile_rename_v2(uuid,uuid,integer,text),public.admin_tuktuk_company_profile_rename_v2(uuid,uuid,integer,text),app_private.admin_tuktuk_company_profile_contact_v2(uuid,uuid,integer,text,text),public.admin_tuktuk_company_profile_contact_v2(uuid,uuid,integer,text,text),app_private.admin_tuktuk_company_manual_terms_v2(uuid,uuid,integer,uuid,integer,integer,integer,text),public.admin_tuktuk_company_manual_terms_v2(uuid,uuid,integer,uuid,integer,integer,integer,text),app_private.admin_tuktuk_company_contract_terms_v2(uuid,uuid,integer,integer,integer,bigint),public.admin_tuktuk_company_contract_terms_v2(uuid,uuid,integer,integer,integer,bigint) from public,anon,authenticated,service_role;
grant execute on function app_private.admin_tuktuk_company_profile_v2(uuid,uuid),public.admin_tuktuk_company_profile_v2(uuid,uuid),app_private.admin_tuktuk_company_profile_rename_v2(uuid,uuid,integer,text),public.admin_tuktuk_company_profile_rename_v2(uuid,uuid,integer,text),app_private.admin_tuktuk_company_profile_contact_v2(uuid,uuid,integer,text,text),public.admin_tuktuk_company_profile_contact_v2(uuid,uuid,integer,text,text),app_private.admin_tuktuk_company_manual_terms_v2(uuid,uuid,integer,uuid,integer,integer,integer,text),public.admin_tuktuk_company_manual_terms_v2(uuid,uuid,integer,uuid,integer,integer,integer,text),app_private.admin_tuktuk_company_contract_terms_v2(uuid,uuid,integer,integer,integer,bigint),public.admin_tuktuk_company_contract_terms_v2(uuid,uuid,integer,integer,integer,bigint) to authenticated;
commit;
