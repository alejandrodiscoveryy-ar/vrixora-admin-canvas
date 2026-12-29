import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import assert from 'node:assert/strict';
const read = p => readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('Empresas demo only in TukTuk and behind existing settings.manage permission',()=>{
  const route=read('src/routes/admin.proyectos.$id.$section.tsx');
  const nav=read('src/lib/admin-navigation.ts');
  const admin=read('src/routes/admin.tsx');
  assert.match(route,/empresas: "settings.manage"/);
  assert.match(route,/case "empresas":\s*return project.slug === "tuktuk-control" \? <EmpresasPilotSection/);
  assert.match(route,/permissions.includes\(requiredPermission\)/);
  assert.match(nav,/slug: "empresas", label: "Empresas", icon: Building2, permission: "settings.manage"/);
  assert.match(admin,/item.slug === "empresas" && project.slug !== "tuktuk-control"/);
});
test('demo frame cannot access parent origin or network, no storage or operations',()=>{
  const component=read('src/features/admin/EmpresasPilotSection.tsx');
  const demo=read('src/features/admin/empresas-pilot/demo.html');
  assert.match(component,/sandbox="allow-scripts allow-forms allow-downloads"/);
  assert.doesNotMatch(component,/allow-same-origin|allow-top-navigation|useSupabase|fetch\(/);
  assert.match(demo,/default-src 'none'/);
  assert.match(demo,/connect-src 'none'/);
  assert.match(demo,/form-action 'none'/);
  assert.match(demo,/base-uri 'none'/);
  assert.doesNotMatch(demo,/\bfetch\s*\(|XMLHttpRequest|WebSocket|localStorage|sessionStorage|indexedDB|https?:\/\//);
  assert.match(demo,/Datos simulados/);
});
