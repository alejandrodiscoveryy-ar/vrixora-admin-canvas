import {defineConfig} from 'vite';import react from '@vitejs/plugin-react';import tailwind from '@tailwindcss/vite';import {resolve} from 'node:path';
export default defineConfig({root:resolve('tests/fixtures/mobile-touch-targets'),plugins:[react(),tailwind()],resolve:{alias:{'@':resolve('src')}},server:{host:'127.0.0.1',port:4199,strictPort:true,fs:{allow:[resolve('.')]}}});
