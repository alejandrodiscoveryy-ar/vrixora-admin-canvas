import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const section = readFileSync('src/features/admin/MarketplaceSection.tsx','utf8');
const card = readFileSync('src/features/admin/MarketplaceRadarReadinessCard.tsx','utf8');
const migration = readFileSync('supabase/migrations/20261031230453_radar_operational_eligibility_finance_off.sql','utf8');

test('Trabajos no duplica el bloque GPS operativo y conserva la búsqueda y el radar', () => {
  const jobsView = section.slice(section.indexOf('<TabsContent value="trabajos"'), section.indexOf('</TabsContent>', section.indexOf('<TabsContent value="trabajos"')));
  assert.doesNotMatch(section, /import MarketplaceRadarReadinessCard|<MarketplaceRadarReadinessCard/);
  assert.match(jobsView, /<MarketplaceDispatchReferenceSearch/);
  assert.match(jobsView, /jobRows\.length/);
  const map = readFileSync('src/features/admin/MarketplaceOperationalMap.tsx','utf8');
  assert.match(map, /Trabajando · GPS reciente/);
  assert.match(readFileSync('src/features/admin/SystemHealthSection.tsx','utf8'), /gps_recent_5m/);
  assert.match(card, /admin_get_marketplace_radar_readiness/);
  assert.match(card, /radar_reachable/);
  assert.match(card, /GPS reciente/);
  assert.match(card, /El diagnóstico no cambia el estado de los conductores/);
});

test('Radar informa candidatos tecnicos, sin etiquetas comerciales', () => {
  assert.match(card, /Perfil y vehículo aptos/);
  assert.match(card, /Candidatos con GPS/);
  assert.match(card, /d\.profile_ready/);
  assert.match(card, /d\.profile_blocked/);
  assert.match(card, /radio, expansión, prioridad, servicio y compatibilidad/);
  assert.doesNotMatch(card, /Aptos comercialmente|Sin requisito comercial|depósito|prueba gratuita/i);
});

test('Si comisiones estan desactivadas no bloquean seleccion de conductores', () => {
  assert.match(migration, /marketplace_driver_can_receive_job/);
  assert.match(migration, /financial\.commission_enabled is false/);
  assert.match(migration, /and a\.is_active and a\.accepting_jobs and a\.is_available/);
  assert.match(migration, /has_active_marketplace_work_trial/);
  assert.match(migration, /has_confirmed_marketplace_initial_deposit/);
});

test('El radar cuenta GPS y perfil sin exigir prueba ni deposito', () => {
  assert.match(migration, /'profile_ready',count\(distinct driver_user_id\) filter\(where onboarding_complete and profile_active\)/);
  assert.match(migration, /'profile_blocked',count\(distinct driver_user_id\) filter\(where not onboarding_complete or not profile_active\)/);
  assert.match(migration, /'radar_reachable',count\(distinct driver_user_id\) filter\(where onboarding_complete and profile_active and gps_recent\)/);
  assert.match(migration, /RADAR_ELIGIBILITY_SOURCE_CHANGED/);
});

const funnel = readFileSync('supabase/migrations/20261216210824_tuktuk_radar_funnel_by_category.sql','utf8');
const dispatch = readFileSync('supabase/migrations/20261216210656_tuktuk_fresh_gps_and_bounded_parallel_drills.sql','utf8');
const health = readFileSync('supabase/migrations/20261216210707_tuktuk_health_retry_and_log_coverage.sql','utf8');
const monitor = readFileSync('src/features/admin/SystemHealthSection.tsx','utf8');
const care = readFileSync('src/features/admin/MarketplaceCustomerCareWorkspace.tsx','utf8');

test('un resumen bajo demanda, sin consultas por carrera ni datos personales', () => {
  assert.match(card, /enabled: diagnosisOpen && funnelOpen/);
  assert.match(card, /admin_get_marketplace_radar_funnel_v1/);
  assert.doesNotMatch(card, /admin_list_marketplace_jobs|admin_get_marketplace_job_radar_analysis/);
  assert.match(funnel, /require_project_permission\(target_project_id,'marketplace.view'\)/);
  assert.match(funnel, /p.slug='tuktuk-control'/);
  assert.match(funnel, /stable security invoker set search_path = ''/);
  assert.match(funnel, /revoke all on function public.admin_get_marketplace_radar_funnel_v1\(uuid\) from public, anon, authenticated/);
  assert.match(funnel, /not j.is_test and j.test_deleted_at is null/);
  assert.match(funnel, /marketplace_admin_test_customers/);
  assert.match(funnel, /marketplace_admin_care_jobs/);
  assert.match(funnel, /marketplace_admin_whatsapp_quotes/);
  assert.match(funnel, /status='cancelled_by_customer' and not assigned and total_offers_enqueued=0/);
  assert.match(funnel, /total_offers_enqueued is null/);
  assert.match(funnel, /count\(distinct o.user_id\) filter \(where o.read_at is not null\)/);
  assert.match(funnel, /count\(distinct a.driver_user_id\) from accepted/);
  assert.doesNotMatch(funnel, /latitude|longitude|display_name|whatsapp_phone/);
  assert.match(card, /Sin ofertas/);
  assert.match(card, /Ofertas sin asignación/);
  assert.match(card, /notificación «enviada» no equivale a recepción confirmada/);
  assert.match(card, /Alcance por modalidad/);
  assert.match(card, /r.fresh <= r.working/);
});

test('la expansión final admite cobertura sin fingir cercanía y las pruebas no desplazan pedidos', () => {
  assert.match(dispatch, /l.received_at >= now\(\) - interval '300 seconds'/);
  assert.match(dispatch, /coalesce\(v_driver_gps_fresh,false\) or v_job.is_test/);
  assert.match(dispatch, /or not coalesce\(v_settings.allow_outside_max_radius,false\)/);
  assert.match(dispatch, /test_parallel_cycle/);
  assert.match(dispatch, /r.driver_user_id<>j.test_driver_user_id/);
  assert.match(dispatch, /e.action='admin_republish'/);
  assert.match(dispatch, /j.is_test, coalesce\(j.published_at, j.created_at\)/);
  assert.match(dispatch, /expires_at=now\(\)\+interval '15 minutes'/);
});

test('salud reintenta fallos transitorios sin reemplazar una ventana válida', () => {
  assert.match(health, /status not between 500 and 599/);
  assert.match(health, /sampled_at > now\(\)-interval '9 minutes'/);
  assert.match(health, /excluded.status=200/);
  assert.match(health, /log_coverage_7d/);
  assert.match(monitor, /intervalos sin datos/);
  assert.match(monitor, /data.valid \+ data.missing === data.expected/);
});

test('la revisión de recargas es informativa y la asignación se comprueba aparte', () => {
  assert.match(section, /item.status === "requested" && !creditNotesByTopup.has/);
  assert.match(section, /Date.parse\(item.requestedAt\) < reviewCutoff/);
  assert.match(section, /Verifica el movimiento bancario/);
  assert.match(care, /admin_publish_marketplace_whatsapp_accepted_job/);
  assert.match(care, /admin_publish_marketplace_care_job/);
  assert.match(care, /Registrar aceptación del cliente/);
  assert.match(care, /Comprueba la asignación en el detalle/);
});

test('el corte indica hora local como Salud y permite actualizar solo a petición', () => {
  assert.match(card, /dateTime=\{funnel.checkedAt\}/);
  assert.match(card, /hora local/);
  assert.match(card, /hour12: false/);
  assert.doesNotMatch(card, /timeZone: "America\/Havana"/);
  assert.match(card, /disabled=\{funnel.isFetching\}/);
  assert.match(card, /onClick=\{\(\) => void funnel.refetch\(\)\}/);
});

test('disponibilidad separa contacto de GPS y cuenta descansos sin otra consulta', () => {
  const sql = readFileSync('supabase/migrations/20261216214345_tuktuk_gps_shift_recovery.sql','utf8');
  for (const key of ['gps_no_contact','gps_unconfirmed','gps_rests_today','gps_watch_active']) {
    assert.ok(sql.includes("'" + key + "'"));
    assert.ok(card.includes('d.' + key));
  }
  assert.match(card, /Disponibilidad sin confirmar/);
  assert.match(card, /d\.gps_unconfirmed - d\.gps_no_contact/);
  assert.match(card, /readiness\.isError \? undefined/);
  assert.equal(card.match(/admin_get_marketplace_radar_readiness/g)?.length, 1);
  assert.match(sql, /require_project_permission\(target_project_id,'marketplace.view'\)/);
  assert.match(sql, /for update of a skip locked/i);
  assert.doesNotMatch(sql, /update public\.(jobs|marketplace_driver_locations|job_assignments)\b/i);
});


test('la referencia se integra en la cabecera y busca únicamente a demanda', () => {
  const jobsView = section.slice(section.indexOf('<TabsContent value="trabajos"'), section.indexOf('</TabsContent>', section.indexOf('<TabsContent value="trabajos"')));
  assert.match(jobsView, /<MarketplaceJobsToolbar/);
  assert.ok(jobsView.indexOf('jobRows.length') < jobsView.indexOf('<MarketplaceDispatchReferenceSearch'));
  assert.match(jobsView, /enabled=\{canManageMarketplace && canCustomers\} compact/);
  assert.match(jobsView, /onDeleteTests=\{canManageMarketplace/);
  assert.match(jobsView, /window.confirm/);
  const toolbar = readFileSync('src/features/admin/MarketplaceJobsToolbar.tsx','utf8');
  assert.match(toolbar, /data-testid="jobs-compact-toolbar"/);
  const panel = toolbar.slice(toolbar.indexOf('<PopoverContent'));
  for(const text of ['Publicados','Activos','Incidencias','Borrar pruebas','labelText="Estado"','labelText="Servicio"']) assert.ok(panel.includes(text),text);
  assert.doesNotMatch(toolbar.slice(0,toolbar.indexOf('<PopoverContent')), /Borrar pruebas|labelText="Estado"|labelText="Servicio"/);
  const search = readFileSync('src/features/admin/MarketplaceDispatchReference.tsx','utf8');
  assert.match(search, /<PopoverTrigger asChild>/);
  assert.match(search, /<PopoverContent/);
  assert.match(search, /lookupDispatchReference\(projectId, code\)/);
  assert.match(search, /if \(!ready\) return null/);
});

test('los buscadores de Administración se abren a demanda, los de formularios conservan ancho compacto', () => {
  const css = readFileSync('src/styles.css','utf8');
  assert.match(css, /\.admin-compact-search \{[\s\S]*?inline-size: min\(9\.5rem, 100%\)/);
  for (const file of [
    'src/components/admin/DataToolbar.tsx','src/components/admin/FilterToolbar.tsx',
    'src/features/admin/MarketplaceSection.tsx','src/features/admin/AuditoriaSection.tsx',
    'src/features/admin/CommercialReferralsPanel.tsx','src/features/admin/TuktukLabelDirectory.tsx',
    'src/features/admin/TuktukManualSection.tsx','src/features/admin/AppReleaseSettingsCard.tsx'
  ]) assert.match(readFileSync(file,'utf8'), /CompactSearchPopover/,file);
  const toolbar = readFileSync('src/components/admin/CompactListToolbar.tsx','utf8');
  assert.match(toolbar, /data-testid="admin-compact-list-toolbar"/);
  assert.match(toolbar, /<PopoverTrigger asChild>/);
  assert.match(toolbar, /data-search-active/);
  assert.match(toolbar, /data-filter-count/);
  for (const file of ['MarketplaceBalanceTransferPanel','MarketplaceCashRefundPanel','MarketplaceTestCenterV2']) {
    assert.match(readFileSync('src/features/admin/'+file+'.tsx','utf8'),/admin-compact-search/);
  }
});
