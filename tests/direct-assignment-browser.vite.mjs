import {defineConfig} from "vite";
import react from "@vitejs/plugin-react";
import tailwind from "@tailwindcss/vite";
import {fileURLToPath} from "node:url";
import {dirname,resolve} from "node:path";
const root=resolve(dirname(fileURLToPath(import.meta.url)),"..");
const fixture=resolve(root,"tests/fixtures/direct-assignment-browser");
export default defineConfig({root:fixture,plugins:[react(),tailwind()],resolve:{alias:[{find:"@/lib/supabase",replacement:resolve(fixture,"stub.ts")},{find:"@",replacement:resolve(root,"src")}]},server:{host:"127.0.0.1",port:4194,strictPort:true,fs:{allow:[root]}},cacheDir:resolve(root,"node_modules/.vite-direct-assignment")});
