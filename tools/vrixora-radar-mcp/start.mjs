import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js';
import { makeReader, makeServer } from './radar.mjs';

try {
  const readRadar = makeReader({
    accessToken: process.env.VRIXORA_USER_ACCESS_TOKEN,
    publishableKey: process.env.VRIXORA_SUPABASE_PUBLISHABLE_KEY,
  });
  await makeServer(readRadar).connect(new StdioServerTransport());
} catch (error) {
  process.stderr.write((error?.message ?? 'No se pudo iniciar Vrixora Radar.') + '\n');
  process.exitCode = 1;
}
