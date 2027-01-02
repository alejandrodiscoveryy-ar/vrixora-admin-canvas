import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const read=path=>readFileSync(new URL('../'+path,import.meta.url),'utf8');
test('Usuarios app mobile cards present full identity while desktop table retains original truncation',()=>{
 const s=read('src/features/admin/ClientesSection.tsx');
 const mobile=s.slice(s.indexOf('<div className="space-y-2 p-3 md:hidden">'),s.indexOf('<div className="hidden min-w-0 overflow-hidden md:block'));
 assert.match(mobile, /font-semibold text-text-primary \[overflow-wrap:anywhere\]/);
 assert.match(mobile, /text-xs text-text-secondary \[overflow-wrap:anywhere\]/);
 assert.doesNotMatch(mobile,/truncate/);
 const desktop=s.slice(s.indexOf('<div className="hidden min-w-0 overflow-hidden md:block'));
 assert.match(desktop,/truncate text-sm font-semibold text-foreground/);
});
test('Cliente app 360 mobile title/contact wrap, two existing permitted actions preserve handlers and 44 px targets',()=>{
 const s=read('src/features/admin/Cliente360Section.tsx');
 assert.match(s,/h1 className="truncate text-xl font-bold text-text-primary max-md:whitespace-normal max-md:\[overflow-wrap:anywhere\]/);
 assert.match(s,/<span className="max-md:min-w-0 max-md:\[overflow-wrap:anywhere\]">\{data.client.email\}<\/span>/);
 assert.match(s,/canPrepareCharge \? \(\s*<Button className="flex-1 max-md:min-h-11 sm:flex-none" onClick=\{\(\) => setPrepareOpen\(true\)\}/);
 assert.match(s,/canManageClient \? \(\s*<Button\s*variant="outline"\s*className="flex-1 max-md:min-h-11 sm:flex-none"\s*onClick=\{\(\) => \{\s*setClientPhone\(data.client.phone \?\? ""\);\s*setContactOpen\(true\)/);
});
test('Incidencias filters and Resolve preview have a mobile-only 44px target, unchanged action conditions/handlers',()=>{
 const s=read('src/features/admin/MarketplaceSection.tsx');
 assert.match(s,/variant=\{incidentState === id \? "default" : "ghost"\}\s*className="max-md:min-h-11"\s*onClick=\{\(\) => setIncidentState\(id\)\}/);
 assert.match(s,/canManageMarketplace && !item.resolved \? \(\s*<Button\s*variant="outline"\s*className="max-md:min-h-11"\s*onClick=\{\(\) => \{\s*setIncident\(item.jobId\);\s*setReason\(""\)/);
});
