import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwind from "@tailwindcss/vite";
import { resolve } from "node:path";
const fixture = resolve("tests/fixtures/capacity-probe-browser");
export default defineConfig({
  root: fixture,
  plugins: [react(), tailwind()],
  resolve: {
    alias: [
      { find: /^@\/lib\/(supabase|services)$/, replacement: resolve(fixture, "stub.ts") },
      { find: "@", replacement: resolve("src") },
    ],
  },
  server: { host: "127.0.0.1", port: 4187, fs: { allow: [resolve(".")] } },
});
