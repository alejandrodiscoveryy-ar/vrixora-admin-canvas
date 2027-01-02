-- Separately reviewed owner-approved correction, no deletes.
-- Stop if a legacy Client mascot exists; preserve all existing assets.
do $$begin
 if exists(select 1 from app_private.app_brand_assets_v1 where app_key='cliente' and asset_key='mascot') then raise exception 'CLIENT_MASCOT_EXISTS';end if;
end $$;
alter table app_private.app_brand_assets_v1 add constraint app_brand_assets_v1_cliente_no_mascot check(app_key<>'cliente' or asset_key<>'mascot');
