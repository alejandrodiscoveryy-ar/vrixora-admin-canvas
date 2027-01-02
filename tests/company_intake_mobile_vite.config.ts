import {defineConfig} from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";
import {fileURLToPath} from "node:url";
export default defineConfig({
 root:fileURLToPath(new URL(".",import.meta.url)),plugins:[react(),tailwindcss()],
 resolve:{alias:{"@":fileURLToPath(new URL("../src",import.meta.url))}},
 define:{"import.meta.env.VITE_EMPRESAS_DIRECT_ENABLED":"false"},
 build:{rollupOptions:{input:fileURLToPath(new URL("./company_intake_mobile_fixture.html",import.meta.url))}}
});
