import {defineConfig} from "vite";
import react from "@vitejs/plugin-react";
import tailwind from "@tailwindcss/vite";
import {fileURLToPath} from "node:url";
import {dirname,resolve} from "node:path";
const here=dirname(fileURLToPath(import.meta.url)),root=resolve(here,".."),fixture=resolve(here,"fixtures/reservation-clock-browser");
const stub=resolve(fixture,"stub.tsx");
export default defineConfig({
 root:fixture,plugins:[react(),tailwind()],
 resolve:{alias:[
  {find:"@/lib/supabase-auth",replacement:stub},{find:"@/lib/supabase",replacement:stub},
  {find:"@/lib/marketplace-map",replacement:stub},{find:"@/features/admin/MarketplaceTestRouteMap",replacement:stub},
  {find:"@/features/admin/MarketplaceLiteContactCard",replacement:stub},{find:"@/features/admin/AdminWhatsAppOpenChooser",replacement:stub},
  {find:"@/features/admin/MarketplaceDispatchReference",replacement:stub},{find:"@/features/admin/MarketplaceServiceShareButton",replacement:stub},
  {find:"@/features/admin/MarketplaceAndroidOpenReservationsControl",replacement:stub},{find:"@",replacement:resolve(root,"src")}
 ]},
 define:{"import.meta.env.VITE_ENABLE_SCHEDULED_ASSIGNMENTS":JSON.stringify("true"),"import.meta.env.VITE_ENABLE_OPEN_SCHEDULED_OFFERS":JSON.stringify("true"),"import.meta.env.VITE_ENABLE_CARE_IMMEDIATE_PASSENGERS":JSON.stringify("false")},
 server:{host:"127.0.0.1",port:4187,strictPort:true,fs:{allow:[root]}},cacheDir:resolve(root,"node_modules/.vite-clock-fixture")
});
