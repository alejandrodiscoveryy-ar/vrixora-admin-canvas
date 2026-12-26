import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwind from "@tailwindcss/vite";
import { fileURLToPath } from "node:url";
import { dirname, resolve } from "node:path";
const here = dirname(fileURLToPath(import.meta.url)), root = resolve(here,"..");
const fixture = resolve(here,"fixtures/comfort-admin-browser");
export default defineConfig({
  root: fixture,
  plugins: [react(), tailwind()],
  resolve: { alias: [
    { find: "@/lib/supabase", replacement: resolve(fixture,"supabase-stub.ts") },
    { find: "@", replacement: resolve(root,"src") },
  ] },
  server: { host: "127.0.0.1", port: 4186, strictPort: true, fs: { allow: [root] } },
  cacheDir: resolve(root, "node_modules/.vite-comfort-fixture"),
});
