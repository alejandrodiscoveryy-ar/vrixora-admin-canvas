import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const file=readFileSync('src/features/admin/MarketplaceSection.tsx','utf8');
test('expediente premium y ventana ancha',()=>{
 assert.match(file,/Expediente 360 de carrera/);
 assert.match(file,/max-w-\[1180px\]/);
 assert.match(file,/Identidad de la carrera/);
 assert.match(file,/Resumen ejecutivo/);
 assert.match(file,/Radar y cobertura/);
 assert.match(file,/Finanzas/);
 assert.match(file,/Trazabilidad/);
 const job = file.slice(file.indexOf("function JobDetail("));
 assert.match(job, /<TabsList aria-label="Contenido de la carrera"/);
 assert.match(job, /<TabsTrigger key=\{id\} value=\{id\}/);
 assert.match(job, /<Tabs value=\{activeTab\} onValueChange=/);
});
test('preserva eventos, cancelacion y origen de radar',()=>{
 assert.match(file,/<JobNotificationReach projectId=\{projectId\} jobId=\{jobId\}/);
 assert.match(file,/admin_get_marketplace_job_radar_analysis/);
 assert.match(file,/admin_cancel_assisted_marketplace_job/);
 assert.match(file,/timeline\.map/);
 assert.match(file,/incidentResolution/);
 assert.match(file,/formatOperationPrice/);
});

test('valor de carrera y comisión se muestran por separado; programación en Cuba',()=>{
 const job=file.slice(file.indexOf("function JobDetail("));
 assert.match(job,/displayPrice = Number\(job\.final_price\)/);
 assert.doesNotMatch(job,/displayPrice = Number\(financial/);
 assert.match(job,/commissionAmount = financial\?\.amount/);
 assert.match(job,/Comisión: \{readableCommission\}/);
 assert.match(job,/formatScheduledCuba\(serviceRequest\.scheduled_for\)/);
 assert.match(file,/formatScheduledCuba\(job\.scheduledFor\)/);
 assert.match(file,/timeZone: effectiveHavanaTimeZone\(parsed\)/);
});
