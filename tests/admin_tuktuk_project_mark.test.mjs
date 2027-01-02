import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
test('TukTuk neutral mark is the exact approved arrow, not an app mascot',()=>{
 const original=read('src/features/admin/empresas-pilot/wordmark.svg'),mark=read('src/features/admin/empresas-pilot/tuktuk-project-mark.svg');
 const hash=s=>createHash('sha256').update(Buffer.from(s.match(/data:image\/png;base64,([^"]+)/)[1],'base64')).digest('hex');
 assert.equal(hash(mark),hash(original));assert.equal(hash(mark),'b3b583683eb93fee10174638424480785614120d2980b4624a525c4a85277d67');
 assert.match(mark,/viewBox="467 238 892 1128"/);assert.doesNotMatch(mark,/EMPRESAS|foreignObject|script/);
 const admin=read('src/routes/admin.tsx'),list=read('src/routes/admin.proyectos.index.tsx');
 assert.match(admin,/project\.slug === "tuktuk-control" \? \(\s*<img src=\{tuktukProjectMark\}/);
 assert.match(admin,/project\?\.slug === "tuktuk-control" \? \(\s*<img src=\{tuktukProjectMark\}/);
 assert.match(list,/src=\{p\.slug === "tuktuk-control" \? tuktukProjectMark : p\.iconUrl!\}/);
 assert.match(admin,/projectIconVariantUrl\(project\.iconUrl, "pwa-192\.png"\)/);
});
