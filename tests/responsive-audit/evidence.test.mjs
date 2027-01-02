import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { collectLayout, fixtureContext, viewports } from './evidence.mjs';
const {chromium}=createRequire(process.env.PLAYWRIGHT_PACKAGE)('playwright');
const browser=await chromium.launch({headless:true,executablePath:process.env.CHROMIUM_PATH||undefined});
try{
 const vp=viewports[1];
 const ctx=await fixtureContext(browser,vp);
 const page=await ctx.newPage();
 const run=stage=>collectLayout(page,{screen:'synthetic',viewport:vp,theme:'light',stage});
 await page.setContent('<meta name="viewport" content="width=device-width, initial-scale=1"><main><button style="width:80px;height:30px">ok</button><div style="width:250px;overflow:auto"><button style="width:950px;height:32px">scrollable</button></div></main>');
 const good=await run('intentional scroller');assert.equal(good.status,'pass');assert.equal(good.scrollers.length,1);
 await page.setContent('<meta name="viewport" content="width=device-width, initial-scale=1"><button style="width:900px;height:40px">outside</button>');
 const overflow=await run('overflow');assert.equal(overflow.status,'fail');assert.ok(overflow.hardFailures.includes('document horizontal overflow'));
 await page.setContent('<meta name="viewport" content="width=device-width, initial-scale=1"><div role="dialog" style="position:fixed;top:10px;left:0;width:500px;height:900px">dialog</div>');
 const dialog=await run('invalid modal');assert.equal(dialog.status,'fail');assert.ok(dialog.hardFailures.includes('dialog exceeds viewport'));
 await assert.rejects(()=>fixtureContext(browser,vp,'https://admin.vrixora.com'),/local/);
 await ctx.close();
 console.log('PASS responsive evidence: intentional table scroller, real overflow, oversized dialog, local-only context');
} finally {await browser.close();}
