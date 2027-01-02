-- Private driver portrait invalidation. No image, URL, document or profile
-- content is broadcast; the existing media gateway enforces access again.
begin;

create policy "tuktuk admin receives driver photo changes"
on realtime.messages for select to authenticated
using (
  extension = 'broadcast' and
  case when realtime.topic() ~ '^tuktuk:driver-photo:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  then app_private.has_project_permission(
    split_part(realtime.topic(), ':', 3)::uuid, 'marketplace.view'
  ) else false end
);

create function app_private.notify_marketplace_driver_photo_changed()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.projects where id = new.project_id and slug = 'tuktuk-control') then
    begin
      perform realtime.send(
        jsonb_build_object('driver_user_id', new.user_id),
        'driver_photo_changed',
        'tuktuk:driver-photo:' || new.project_id::text,
        true
      );
    exception when others then
      -- A delivery outage must never block a valid photo replacement.
      raise warning 'TUKTUK_DRIVER_PHOTO_NOTIFICATION_FAILED';
    end;
  end if;
  return new;
end;
$$;

revoke all on function app_private.notify_marketplace_driver_photo_changed()
from public, anon, authenticated;

create trigger notify_marketplace_driver_photo_changed
after update of photo_asset_id on public.driver_profiles
for each row when (old.photo_asset_id is distinct from new.photo_asset_id)
execute function app_private.notify_marketplace_driver_photo_changed();

commit;
