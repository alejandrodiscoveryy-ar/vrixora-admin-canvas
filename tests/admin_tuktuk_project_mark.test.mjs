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

test('TukTuk mark sits directly on the existing project background in desktop, mobile and list',()=>{
 const admin=read('src/routes/admin.tsx'),list=read('src/routes/admin.proyectos.index.tsx');
 const tags=admin.match(/<img src=\{tuktukProjectMark\}[^>]*\/>/g);
 assert.equal(tags.length,2);for(const tag of tags){assert.match(tag,/className="h-7 w-7 object-contain"/);assert.doesNotMatch(tag,/bg-|border|rounded|p-0/);}
 assert.match(admin,/grid h-9 w-9 shrink-0 place-items-center rounded-lg transition-colors/);
 assert.match(list,/className=\{p\.slug === "tuktuk-control" \? "h-full w-full object-contain" : "h-full w-full rounded-lg object-contain"\}/);
 assert.match(list,/h-10 w-10 shrink-0 items-center justify-center rounded-xl border border-border\/70 bg-muted\/30 p-1\.5/);
});
