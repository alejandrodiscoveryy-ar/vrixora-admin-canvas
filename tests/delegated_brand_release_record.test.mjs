import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20270102135634_vrixora_delegated_brand_release_v1.sql',import.meta.url),'utf8');
test('exact single release registry insertion, no grants or asset mutation',()=>{
 assert.equal((sql.match(/insert into /gi)||[]).length,1);
 assert.match(sql,/insert into app_private\.vrixora_delegated_release_actions_v1\(action,release_reference\)\s+values\('brand-cliente-conductor'/);
 assert.doesNotMatch(sql,/insert into app_private\.vrixora_delegated_operator_grants|update \S+|delete from|grant execute|insert into storage\.objects/i);
 assert.match(sql,/BRAND_RELEASE_PREFLIGHT_FAILED/);
 assert.match(sql,/app_brand_assets_v1_cliente_no_mascot/);
 assert.equal((sql.match(/md5\(pg_get_functiondef/g)||[]).length,6);
});
