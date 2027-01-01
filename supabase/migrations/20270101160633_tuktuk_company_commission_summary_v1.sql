-- Read-only reporting of direct business commissions; no financial posting.
begin;
create or replace function public.admin_get_company_commission_summary_v1(target_project_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; valuation jsonb;
begin
 if auth.uid() is null or not coalesce(app_private.has_project_permission(target_project_id,'marketplace.view'),false)
 or not coalesce(app_private.has_project_permission(target_project_id,'analytics.view'),false)
 or not coalesce(app_private.has_project_permission(target_project_id,'payments.view'),false)
 then raise exception 'FORBIDDEN' using errcode='42501';end if;
 with current_journals as (
   select j.id,j.agency_usd_cents,r.delivered,r.agency_received_usd_cents
   from app_private.tuktuk_company_manual_journals_v1 j
   left join lateral (
     select v.delivered,v.agency_received_usd_cents from app_private.tuktuk_company_manual_journal_revisions_v1 v
     where v.journal_id=j.id order by v.version desc limit 1
   ) r on true
   left join app_private.tuktuk_company_manual_cancellations_v1 c on c.journal_id=j.id
   left join app_private.tuktuk_company_manual_cancellation_corrections_v1 cc on cc.journal_id=j.id
   where j.project_id=target_project_id and (c.journal_id is null or cc.journal_id is not null)
 ), totals as (
   select count(*) as journal_count,
     coalesce(sum(delivered),0) as delivered_confirmed,
     coalesce(sum(delivered::bigint*agency_usd_cents),0) as generated_usd_cents,
     sum(agency_received_usd_cents) as collected_usd_cents,
     count(*) filter(where delivered is not null and delivered::bigint*agency_usd_cents>0 and agency_received_usd_cents is null) as unrecorded_collection_journals,
     count(*) filter(where delivered is null) as unconfirmed_journals,
     count(*) filter(where agency_received_usd_cents is not null) as recorded_collection_journals
   from current_journals
 )
 select jsonb_build_object('currency','USD','journal_count',journal_count,'delivered_confirmed',delivered_confirmed,
   'generated_usd_cents',generated_usd_cents,'collected_usd_cents',collected_usd_cents,
   'pending_confirmation_usd_cents',generated_usd_cents-coalesce(collected_usd_cents,0),
   'unrecorded_collection_journals',unrecorded_collection_journals,'unconfirmed_journals',unconfirmed_journals,
   'recorded_collection_journals',recorded_collection_journals) into result from totals;
 select jsonb_build_object('rate',e.current_rate,'source',e.rate_source,'updated_at',e.rate_updated_at) into valuation
 from public.project_exchange_settings e where e.project_id=target_project_id and e.rate_source='elTOQUE' and e.base_currency='USD' and e.charge_currency='CUP' and e.auto_currency='USD' and e.auto_sync_enabled and e.last_auto_sync_status='ok'
 and e.current_rate>0 and e.current_rate<=100000 and e.rate_updated_at<=now() and timezone('America/Havana',e.rate_updated_at)::date=timezone('America/Havana',now())::date;
 return result||jsonb_build_object('valuation_fx',valuation);
end $$;
revoke all on function public.admin_get_company_commission_summary_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function public.admin_get_company_commission_summary_v1(uuid) to authenticated;
commit;
