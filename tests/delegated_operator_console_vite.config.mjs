import {defineConfig} from 'vite';
import react from '@vitejs/plugin-react';
export default defineConfig({plugins:[react()],server:{host:'127.0.0.1',port:8939,strictPort:true,open:false},appType:'mpa',build:{rollupOptions:{input:'tests/delegated_operator_console_fixture.html'}}});
