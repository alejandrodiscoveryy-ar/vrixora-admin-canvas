import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const marketplace=readFileSync(new URL('../src/features/admin/MarketplaceSection.tsx',import.meta.url),'utf8');
const driver=readFileSync(new URL('../src/features/admin/MarketplaceDriver360Record.tsx',import.meta.url),'utf8');
const customer=marketplace.slice(marketplace.indexOf('function Customer360Detail('),marketplace.indexOf('<Tabs defaultValue="overview"',marketplace.indexOf('function Customer360Detail(')));
const identity=driver.slice(driver.indexOf('aria-label="Identidad del conductor"'),driver.indexOf('<nav aria-label="Secciones de la ficha 360"'));
test('both identity summaries use compact mobile grid and original desktop flex',()=>{
  for(const source of [identity,customer]){
    assert.match(source,/grid-cols-\[auto_minmax\(0,1fr\)\].*sm:flex sm:flex-row sm:items-center sm:gap-3/);
    assert.match(source,/col-span-2 flex min-w-0 flex-wrap/);
    assert.match(source,/text-lg font-bold tracking-tight text-foreground sm:text-2xl/);
    assert.match(source,/min-h-11/);
    assert.match(source,/sm:mt-3 sm:grid-cols-2 sm:gap-2 sm:pt-3/);
  }
});
test('only driver and customer 360 dialogs eliminate mobile header gap, retaining hidden accessible title and close clearance',()=>{
  for(const open of ['open={Boolean(driver360Id)}','open={Boolean(customerId)}']){
    const section=marketplace.slice(marketplace.indexOf(open),marketplace.indexOf('</Dialog>',marketplace.indexOf(open)));
    assert.match(section,/max-md:gap-0 max-md:p-0/);
    assert.match(section,/DialogHeader className="sr-only max-md:absolute max-md:pb-0"/);
    assert.match(section,/DialogTitle>Ficha 360 del/);
    assert.match(section,/p-3 pt-12 sm:p-4 sm:pt-12/);
  }
});
test('principal badge cannot split word on handheld and keeps dark desktop palette',()=>{
  assert.match(driver,/max-md:shrink-0 max-md:whitespace-nowrap max-md:text-emerald-800 dark:max-md:text-emerald-200">Principal/);
});
