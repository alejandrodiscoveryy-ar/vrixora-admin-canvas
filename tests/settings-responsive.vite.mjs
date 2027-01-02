import {defineConfig} from 'vite';
import react from '@vitejs/plugin-react';
import tailwind from '@tailwindcss/vite';
import {resolve} from 'node:path';
const f=resolve('tests/fixtures/settings-responsive');
export default defineConfig({root:f,publicDir:resolve('public'),plugins:[react(),tailwind()],resolve:{alias:[
 {find:/^@\/lib\/supabase-auth$/,replacement:resolve(f,'auth.tsx')},
 {find:/^@\/hooks\/useProjects$/,replacement:resolve(f,'projects.ts')},
 {find:/^@\/lib\/(supabase|services)$/,replacement:resolve(f,'stub.ts')},
 {find:'@',replacement:resolve('src')}
 ]},server:{host:'127.0.0.1',port:4198,fs:{allow:[resolve('.')]}}});
