import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const ui=readFileSync('src/features/admin/MarketplaceCustomerCareWorkspace.tsx','utf8');
const sql=readFileSync('supabase/migrations/20261226140000_marketplace_care_manual_price.sql','utf8');

test('Asistencia conserva automático por defecto y permite manual únicamente con readiness del servidor',()=>{
 assert.match(ui,/useState<"platform" \| "manual">\("platform"\)/);
 assert.match(ui,/admin_marketplace_care_manual_price_ready/);
 assert.match(ui,/Precio calculado por la plataforma/);
 assert.match(ui,/Precio manual autorizado/);
 assert.match(ui,/maySetManualPrice \? \(/);
 assert.match(ui,/setPriceMode\("manual"\); if \(!immediatePassengersEnabled\) \{ setWhatsappMode\(true\)/);
});
test('importe aceptado se fija antes de enviar la cotización y se invalida al cambiar datos',()=>{
 assert.match(ui,/target_manual_price: Number\(manualPrice\), target_manual_reason: manualReason\.trim\(\)/);
 assert.match(ui,/Number\(whatsappQuote\.expected_price\) === effectivePrice/);
 assert.match(ui,/Number\(whatsappQuote\.platform_price\)\.toFixed\(2\) === validQuote\.recommendedPrice\.toFixed\(2\)/);
 assert.match(ui,/!manualPriceMode \|\| \(requiresAcceptedQuote && acceptedWhatsAppQuote\)/);
 assert.match(ui,/setManualPrice\(e\.target\.value\); invalidateRequest\(\)/);
 assert.match(ui,/setManualReason\(e\.target\.value\); invalidateRequest\(\)/);
 assert.match(ui,/Precio total: " \+ Number\(whatsappQuote\.expected_price\)/);
 assert.match(ui,/effectivePrice\?\.toLocaleString/);
 assert.match(ui,/admin_publish_marketplace_care_manual_job/);
});
test('el precio manual no modifica el publicador compartido ni las tarifas',()=>{
 assert.doesNotMatch(sql,/create or replace function public\.publish_marketplace_customer_job_v2/i);
 assert.doesNotMatch(sql,/update public\.marketplace_pricing_tariffs/i);
 assert.match(sql,/m\.role in \('owner','admin'\)/);
 assert.match(sql,/target_manual_price <> trunc\(target_manual_price\)/);
 assert.match(sql,/revoke all on function public\.admin_publish_marketplace_care_manual_job/);
 assert.match(sql,/v_quote\.price_mode='manual'[\s\S]*CARE_MANUAL_PRICE_REQUIRES_ADMIN_PUBLICATION/);
 assert.match(sql,/create trigger guard_care_manual_quote_job_link before insert on public\.marketplace_admin_care_jobs/);
 assert.match(sql,/q\.job_id is distinct from new\.job_id/);
 assert.match(sql,/v_quote\.status<>'accepted'/);
 assert.match(sql,/v_quote\.accepted_by is null/);
 assert.match(sql,/v_proof\.actor_user_id<>v_actor/);
 assert.match(sql,/set status='published',final_price=v_quote\.expected_price/);
 assert.match(sql,/public\.create_marketplace_customer_request_v2\(/);
 assert.match(sql,/status='revoked'/);
 assert.match(sql,/v_quote\.manual_reason/);
 assert.match(sql,/v_quote\.status='published'[\s\S]*'repeated',true/);
});
test('el alcance inmediato se advierte y no convierte reservas en carrera inmediata',()=>{
 assert.match(ui,/Esta modalidad publica una carrera inmediata/);
 assert.match(ui,/Programar y asignar/);
 assert.match(sql,/v_quote\.destination_text,null::timestamptz/);
});
