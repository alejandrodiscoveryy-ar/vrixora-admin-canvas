-- Contact-only admin record. No access provisioning, invitation or operational review.
begin;
-- Company business contacts are private versioned admin data; no invitation or message.
create table app_private.tuktuk_company_contact_versions(
 company_id uuid not null references public.tuktuk_company_accounts(id),
 version integer not null check(version>0), contact_email text not null,
 whatsapp text not null, created_by uuid not null, created_at timestamptz not null default now(),
 primary key(company_id,version), check(contact_email=lower(btrim(contact_email)) and length(contact_email)<=320),
 check(whatsapp ~ '^\+[0-9]{8,15}$')
);
alter table app_private.tuktuk_company_contact_versions enable row level security;
revoke all on app_private.tuktuk_company_contact_versions from public,anon,authenticated,service_role;
create function app_private.tuktuk_company_contact_get(p_company uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare p uuid;
begin
 select project_id into p from public.tuktuk_company_accounts where id=p_company and active;
 if p is null or not app_private.tuktuk_company_manager(p) then raise exception 'CONTACT_FORBIDDEN' using errcode='42501';end if;
 return (select jsonb_build_object('company_id',v.company_id,'version',v.version,'email',v.contact_email,'whatsapp',v.whatsapp) from app_private.tuktuk_company_contact_versions v where v.company_id=p_company order by v.version desc limit 1);
end $$;
create function app_private.tuktuk_company_contact_save(p_company uuid,p_email text,p_whatsapp text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare p uuid; actor uuid:=app_private.tuktuk_company_actor(); e text:=lower(btrim(p_email)); w text:=btrim(p_whatsapp); old app_private.tuktuk_company_contact_versions%rowtype;
begin
 select project_id into p from public.tuktuk_company_accounts where id=p_company and active for update;
 if p is null or not app_private.tuktuk_company_manager(p) or actor is null then raise exception 'CONTACT_FORBIDDEN' using errcode='42501';end if;
 if e is null or length(e)>320 or e !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' or w is null or w !~ '^\+[0-9]{8,15}$' then raise exception 'CONTACT_INVALID' using errcode='22023';end if;
 select * into old from app_private.tuktuk_company_contact_versions where company_id=p_company order by version desc limit 1;
 if not found or old.contact_email<>e or old.whatsapp<>w then
 insert into app_private.tuktuk_company_contact_versions(company_id,version,contact_email,whatsapp,created_by) values(p_company,coalesce(old.version,0)+1,e,w,actor);
 end if;
 return app_private.tuktuk_company_contact_get(p_company);
end $$;
create function public.tuktuk_company_contact_get(p_company uuid) returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_contact_get($1)$$;
create function public.tuktuk_company_contact_save(p_company uuid,p_email text,p_whatsapp text) returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_contact_save($1,$2,$3)$$;
revoke all on function app_private.tuktuk_company_contact_get(uuid),public.tuktuk_company_contact_get(uuid),app_private.tuktuk_company_contact_save(uuid,text,text),public.tuktuk_company_contact_save(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_contact_get(uuid),public.tuktuk_company_contact_get(uuid),app_private.tuktuk_company_contact_save(uuid,text,text),public.tuktuk_company_contact_save(uuid,text,text) to authenticated;

create function app_private.tuktuk_company_print_market_contact_get(p_project uuid)
 returns jsonb language plpgsql stable security definer set search_path='' as $$
declare c uuid; n bigint;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'CONTACT_FORBIDDEN' using errcode='42501';end if;
 select count(*),(array_agg(id))[1] into n,c from public.tuktuk_company_accounts where project_id=p_project and lower(btrim(name))='print market';
 if n>1 then raise exception 'CONTACT_COMPANY_CONFLICT' using errcode='22023';end if;
 if n=0 then return null;end if;
 return app_private.tuktuk_company_contact_get(c);
end $$;
create function app_private.tuktuk_company_print_market_contact_save(p_project uuid,p_email text,p_whatsapp text)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare c uuid; n bigint;
begin
 if not app_private.tuktuk_company_manager(p_project) then raise exception 'CONTACT_FORBIDDEN' using errcode='42501';end if;
 -- Same project lock as prepare_print_market; creation and contact write are atomic and idempotent.
 perform 1 from public.projects where id=p_project and slug='tuktuk-control' for update;
 if not found then raise exception 'CONTACT_FORBIDDEN' using errcode='42501';end if;
 select count(*),(array_agg(id))[1] into n,c from public.tuktuk_company_accounts where project_id=p_project and lower(btrim(name))='print market';
 if n>1 then raise exception 'CONTACT_COMPANY_CONFLICT' using errcode='22023';end if;
 if n=0 then
   c:=(app_private.tuktuk_company_save_contract(p_project,null,'Print Market',250,1500,300000)->>'company_id')::uuid;
 end if;
 -- Existing contract, members, pilot, and invitation state: never edit here.
 return app_private.tuktuk_company_contact_save(c,p_email,p_whatsapp);
end $$;
create function public.admin_tuktuk_company_print_market_contact_get(p_project uuid)
 returns jsonb language sql stable security invoker set search_path='' as $$select app_private.tuktuk_company_print_market_contact_get($1)$$;
create function public.admin_tuktuk_company_print_market_contact_save(p_project uuid,p_email text,p_whatsapp text)
 returns jsonb language sql security invoker set search_path='' as $$select app_private.tuktuk_company_print_market_contact_save($1,$2,$3)$$;
revoke all on function app_private.tuktuk_company_print_market_contact_get(uuid),app_private.tuktuk_company_print_market_contact_save(uuid,text,text),public.admin_tuktuk_company_print_market_contact_get(uuid),public.admin_tuktuk_company_print_market_contact_save(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function app_private.tuktuk_company_print_market_contact_get(uuid),app_private.tuktuk_company_print_market_contact_save(uuid,text,text),public.admin_tuktuk_company_print_market_contact_get(uuid),public.admin_tuktuk_company_print_market_contact_save(uuid,text,text) to authenticated;
commit;
