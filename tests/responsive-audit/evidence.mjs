// Read-only layout evidence. Use against local/synthetic fixture pages; no login/session export.
// Reports only geometry, element types and counts, deliberately no visible text, hrefs or values.
export const viewports = Object.freeze([
  { width: 360, height: 800 }, { width: 390, height: 844 },
  { width: 430, height: 932 }, { width: 1440, height: 900 },
]);
export const themes = Object.freeze(['light','dark']);
export async function collectLayout(page, { screen, viewport, theme, stage = 'initial' }) {
  const result = await page.evaluate(() => {
    const root = document.documentElement;
    const width = root.clientWidth;
    const height = root.clientHeight;
    const geometry = (el) => {
      const r = el.getBoundingClientRect();
      return { tag: el.tagName.toLowerCase(), x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height) };
    };
    const visible = el => {
      if (!el.getClientRects().length || el.closest('[hidden],[inert],[aria-hidden="true"]')) return false;
      const r = el.getBoundingClientRect();
      const style = getComputedStyle(el);
      return r.width > 0 && r.height > 0 && style.visibility === 'visible' && style.display !== 'none';
    };
    const inHorizontalScroller = el => {
      for (let p=el.parentElement; p && p!==root; p=p.parentElement) {
        const s=getComputedStyle(p);
        if (['auto','scroll'].includes(s.overflowX) && p.scrollWidth>p.clientWidth+1) return true;
      }
      return false;
    };
    const controls = [...document.querySelectorAll('button,a[href],input:not([type=hidden]),select,textarea,[role=button],[role=tab]')].filter(visible);
    const clipped = controls.filter(el => {
      const r=el.getBoundingClientRect();
      return (r.left < -2 || r.right > width+2) && !inHorizontalScroller(el);
    }).map(geometry);
    const narrow = controls.filter(el => {
      const r=el.getBoundingClientRect(); return r.width<24 || r.height<24;
    }).map(geometry);
    const dialogs = [...document.querySelectorAll('[role=dialog],[role=alertdialog]')].filter(visible).map(el => {
      const g=geometry(el);return {...g, exceedsViewport:g.x < -2 || g.x+g.w > width+2 || g.y < -2 || g.y+g.h > height+2};
    });
    const scrollers = [...document.querySelectorAll('main *,[role=dialog] *')].filter(el=>{
      if (!visible(el)||el.scrollWidth<=el.clientWidth+2)return false;
      return ['auto','scroll'].includes(getComputedStyle(el).overflowX);
    }).map(geometry);
    // A horizontally scrollable table is not a document overflow failure.
    const pageOverflow = Math.max(root.scrollWidth,document.body?.scrollWidth||0)-width;
    return { width,height,pageOverflow,controls:controls.length,clipped,narrow,dialogs,scrollers };
  });
  const hardFailures=[];
  if(result.pageOverflow>2)hardFailures.push('document horizontal overflow');
  if(result.clipped.length)hardFailures.push('control outside viewport without horizontal scroller');
  if(result.dialogs.some(d=>d.exceedsViewport))hardFailures.push('dialog exceeds viewport');
  return {screen,viewport,theme,stage,status:hardFailures.length?'fail':'pass',hardFailures,...result,notes:'Narrow controls and intentional horizontal scrollers require review; geometry pass is not a functional pass.'};
}
// Explicit local-only browser context gate for QA. Never issue production writes or network requests.
export async function fixtureContext(browser, viewport, site = 'http://127.0.0.1:4194') {
  const context = await browser.newContext({viewport, serviceWorkers:'block', isMobile:viewport.width<=430, hasTouch:viewport.width<=430, deviceScaleFactor:1});
  const origin = new URL(site).origin;
  if(!['127.0.0.1','localhost','[::1]'].includes(new URL(site).hostname))throw Error('QA fixture must be local');
  await context.route('**/*', route => {
    const url=new URL(route.request().url());
    return url.origin===origin||['data:','blob:'].includes(url.protocol)?route.continue():route.abort('blockedbyclient');
  });
  return context;
}
