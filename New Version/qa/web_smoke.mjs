// Node 22+ and a local Chrome with a debugging port. Serve build/web on
// 127.0.0.1:8080 and launch Chrome with --remote-debugging-port=9222.
// Usage: node qa/web_smoke.mjs [http://127.0.0.1:8080] [widthxheight]
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';

const app = process.argv[2] ?? 'http://127.0.0.1:8080';
const [width, height] = (process.argv[3] ?? '360x640').split('x').map(Number);
assert(width >= 320 && height >= 320, 'Pass widthxheight, each at least 320.');
assert(['127.0.0.1', 'localhost'].includes(new URL(app).hostname));
const tab = (await (await fetch('http://127.0.0.1:9222/json/list')).json())
  .find((t) => t.type === 'page');
assert(tab, 'No Chrome debugging tab');
const ws = new WebSocket(tab.webSocketDebuggerUrl);
await new Promise((resolve, reject) => {
  ws.addEventListener('open', resolve, { once: true });
  ws.addEventListener('error', reject, { once: true });
});
const callbacks = new Map();
const exceptions = [];
const external = [];
let next = 0;
let fileChooser;
let stalledCatalogRequest;
ws.addEventListener('message', ({ data }) => {
  const msg = JSON.parse(data);
  if (msg.method === 'Runtime.exceptionThrown') {
    exceptions.push(msg.params.exceptionDetails.text);
  }
  if (msg.method === 'Network.requestWillBeSent') {
    const url = new URL(msg.params.request.url);
    if (['https:', 'http:'].includes(url.protocol) &&
        !['127.0.0.1', 'localhost'].includes(url.hostname)) {
      external.push(url.href);
    }
  }
  if (msg.method === 'Page.fileChooserOpened') fileChooser = msg.params;
  if (msg.method === 'Fetch.requestPaused') stalledCatalogRequest = msg.params;
  if (!msg.id) return;
  const { resolve, reject } = callbacks.get(msg.id) ?? {};
  callbacks.delete(msg.id);
  if (msg.error) reject?.(Error(msg.error.message));
  else resolve?.(msg.result);
});
const send = (method, params = {}) => new Promise((resolve, reject) => {
  const id = ++next;
  callbacks.set(id, { resolve, reject });
  ws.send(JSON.stringify({ id, method, params }));
});
async function evaluate(expression) {
  const { result, exceptionDetails } = await send('Runtime.evaluate', {
    expression, returnByValue: true,
  });
  if (exceptionDetails) throw Error(exceptionDetails.exception.description);
  return result.value;
}
const labels = `(() => {
 const out = [];
 const walk = (root) => {
  for (const e of root.querySelectorAll('*')) {
   if (e.tagName === 'FLT-SEMANTICS-PLACEHOLDER' || e.tagName === 'FLT-SEMANTICS') {
    const label = e.getAttribute('aria-label') || e.textContent?.trim();
    if (label) {
      const r = e.getBoundingClientRect();
      out.push({label, x:r.x+r.width/2, y:r.y+r.height/2, w:r.width, h:r.height, tag:e.tagName});
    }
   }
   if (e.shadowRoot) walk(e.shadowRoot);
  }
 };
 walk(document);
 return out;
})()`;
async function until(fn, label) {
  const end = Date.now() + 15000;
  do {
    const got = await fn();
    if (got) return got;
    await sleep(120);
  } while (Date.now() < end);
  throw Error(`Timed out: ${label}. Current labels: ${JSON.stringify(await evaluate(labels))}`);
}
const locate = (re) => until(async () => (await evaluate(labels))
  .find(({label}) => re.test(label)), String(re));
async function click({x,y}) {
  for (const type of ['mousePressed', 'mouseReleased']) {
    await send('Input.dispatchMouseEvent', {type, x, y, button:'left', clickCount:1});
  }
}
async function tap(re) {
  await click(await locate(re));
}

async function searchRow(name, horizon) {
  // The combined accessibility node for a row contains its title and subtitle.
  // Unlike the whole scroll area, it starts with the exact requested title.
  return until(async () => (await evaluate(labels)).filter(({label, y}) =>
    label.split('\n')[0] === name &&
    horizon.test(label) &&
    y > 56 && y < height
  ).sort((a, b) => a.h - b.h || a.y - b.y)[0], `${name} search row with current horizon status`);
}

async function reachMapControl(label) {
  return until(async () => {
    const control = (await evaluate(labels)).find(({label: value, y}) =>
      value === label && y >= 65 && y < height - 10);
    if (control) return control;
    await send('Input.dispatchMouseEvent', {
      type:'mouseWheel', x:width-2, y:Math.floor(height/2), deltaX:0, deltaY:-180,
    });
  }, `reachable ${label} control`);
}

async function enableAccessibility() {
  await until(async () => evaluate(`(() => {
    const walk=(root)=>{
      const p=root.querySelector('flt-semantics-placeholder');
      if(p){p.click();return true;}
      return [...root.querySelectorAll('*')].some(e=>e.shadowRoot&&walk(e.shadowRoot));
    };
    return walk(document) || !!document.querySelector('flt-semantics-host');
  })()`), 'enable Flutter accessibility');
}
const homeSky = /^Sky\s+Open the live sky map\.?$/;
const homeStacking = /^Stacking\s+Align frames by their stars and save a stacked PNG\.?$/;
async function tapHomeTool(pattern) {
  async function visibleTool() {
    return (await evaluate(labels)).filter(({label, y}) =>
      pattern.test(label) && y > 57 && y < height - 16,
    ).sort((a, b) => a.h - b.h)[0];
  }
  const tool = await until(async () => {
    const before = await visibleTool();
    if (before) {
      // Wheel/scroll momentum can move a tool over another tappable row.
      await sleep(300);
      const after = await visibleTool();
      return after && Math.abs(before.y - after.y) < 1 ? after : undefined;
    }
    await send('Input.dispatchMouseEvent', {
      type: 'mouseWheel', x: width / 2, y: height - 30, deltaX: 0, deltaY: 200,
    });
    await sleep(220);
  }, `reachable home tool ${pattern}`);
  await click(tool);
}
async function reload() {
  await evaluate('window.__celestifySmokeOldDocument = true');
  await send('Page.reload', {ignoreCache:true});
  await until(async () => {
    try { return await evaluate('!window.__celestifySmokeOldDocument && document.readyState !== "loading"'); }
    catch { return false; } // The old JS context may disappear during navigation.
  }, 'new document after reload');
  await enableAccessibility();
  const destination = await until(async () => {
    const nodes = await evaluate(labels);
    return nodes.find(({label}) => label === 'Set observer location') ??
      nodes.find(({label}) => /Tonight’s top targets/.test(label));
  }, 'map or home after reload');
  if (destination.label !== 'Set observer location') await tapHomeTool(homeSky);
  await locate(/^Set observer location$/);
  const controls = (await evaluate(labels)).find(({label}) => label === 'Show Sky controls');
  if (controls) await click(controls);
}
async function tabToNextField() {
  for (const type of ['keyDown','keyUp']) {
    await send('Input.dispatchKeyEvent', {type, key:'Tab', code:'Tab', windowsVirtualKeyCode:9});
  }
}
async function editorHasValue(expectedValue = null) {
  return evaluate(`(() => {
    let active = document.activeElement;
    while (active?.shadowRoot?.activeElement) active = active.shadowRoot.activeElement;
    return /^(INPUT|TEXTAREA)$/.test(active?.tagName) &&
      (${JSON.stringify(expectedValue)} === null || active.value === ${JSON.stringify(expectedValue)});
  })()`);
}
async function waitForEditor(expectedValue = null) {
  await until(() => editorHasValue(expectedValue),
    expectedValue === null ? 'text editor has focus' : 'editor contains the expected value');
}
async function focusNumberField(previousValue) {
  await until(async () => {
    if (await editorHasValue(previousValue)) return true;
    await tabToNextField();
    return false;
  }, `focus coordinate with value ${previousValue}`);
}
async function openSearch(query) {
  await tap(/^Search sky objects$/);
  await locate(/^Name, Messier, NGC, IC or HIP$/);
  await sleep(350); // Let SearchDelegate finish the route and focus handoff.
  // The accessibility node covers the route rather than the native editor.
  await click({x:width/2,y:28});
  await waitForEditor();
  await send('Input.insertText', {text:query});
  await waitForEditor(query);
}
async function editNumber(value, previousValue) {
  await waitForEditor(previousValue);
  await send('Input.dispatchKeyEvent', {type:'keyDown', key:'a', code:'KeyA',
    windowsVirtualKeyCode:65, modifiers:2, commands:['selectAll']});
  await send('Input.dispatchKeyEvent', {type:'keyUp', key:'a', code:'KeyA',
    windowsVirtualKeyCode:65, modifiers:2});
  await send('Input.insertText', {text:value});
  await waitForEditor(value);
}

async function viewport(w, h) {
  const mobile = Math.min(w, h) < 600;
  await send('Emulation.setDeviceMetricsOverride', {
    width: w, height: h, deviceScaleFactor: mobile ? 2 : 1, mobile,
  });
  await until(async () => evaluate(`innerWidth === ${w} && innerHeight === ${h}`),
    `viewport ${w}x${h}`);
  // The DOM updates innerWidth before Flutter's render and semantics trees
  // replace the old toolbar hit targets. Wait for the layout to settle.
  await sleep(350);
}

const autofillForms = `(() => {
  function count(root) {
    return root.querySelectorAll('form[id^="flt-af-"]').length +
      [...root.querySelectorAll('*')].reduce((n, e) =>
        n + (e.shadowRoot ? count(e.shadowRoot) : 0), 0);
  }
  return count(document);
})()`;

async function verifyCatalogRecovery() {
  // Deliberately hold one local request open, rather than returning an error.
  // Reload so the app must acquire its assets in a new document.
  await send('Network.setCacheDisabled', {cacheDisabled:true});
  await send('Fetch.enable', {
    patterns:[{urlPattern:'*/assets/assets/sky_deep_sky.json',requestStage:'Request'}],
  });
  try {
    await reload();
    await until(() => stalledCatalogRequest, 'intercepted deep-sky catalog request');
    const retryLabel = /^Sky catalogs took too long to load\. Tap to retry\.$/;
    await locate(retryLabel);
    await locate(/New Delhi \(default\)/);
    await openSearch('Moon');
    await searchRow('Moon', /geometric horizon · Live map · Solar system/);
    await tap(/^Back$/);
    // Finish the old request successfully after its deadline. A late
    // response must not overwrite the fallback; only Retry reloads it.
    await send('Fetch.continueRequest', {requestId:stalledCatalogRequest.requestId});
    await send('Fetch.disable');
    await until(async () => evaluate(`performance.getEntriesByType('resource')
      .some(e => e.name.endsWith('/assets/assets/sky_deep_sky.json'))`),
      'late original response finished');
    await tap(retryLabel);
    await locate(/15598 stars, 12159 deep-sky objects/);
    await openSearch('Polaris');
    await searchRow('Polaris', /Above geometric horizon · Live map · HIP 11767/);
    await tap(/^Back$/);
    console.log('Catalog recovery passed: held request, Solar System search, retry, and full catalog search.');
  } finally {
    await send('Fetch.disable');
    await send('Network.setCacheDisabled', {cacheDisabled:false});
  }
}

async function stackFixtureFiles(folder) {
  const clean = process.env.CELESTIFY_CLEAN_FIXTURES === '1';
  const count = clean ? 3 : 2;
  const files = Array.from({length: count}, (_, i) => resolve(folder, `celestify-test-${i + 1}.png`));
  const output = await mkdtemp(join(tmpdir(), 'celestify-browser-download-'));
  try {
    await send('DOM.enable');
    await send('Page.setInterceptFileChooserDialog', { enabled: true });
    await send('Browser.setDownloadBehavior', { behavior: 'allow', downloadPath: output });
    await tap(/^Back$/);
    await tapHomeTool(homeStacking);
    await locate(/^Choose images$/);
    await send('Network.emulateNetworkConditions', {
      offline: true, latency: 0, downloadThroughput: 0, uploadThroughput: 0,
    });
    await tap(/^Choose images$/);
    const chooser = await until(async () => fileChooser, 'the browser file picker opens');
    assert(chooser.backendNodeId, 'The native browser file input was not found');
    await send('DOM.setFileInputFiles', { backendNodeId: chooser.backendNodeId, files });
    await locate(new RegExp(`${count} frames selected`));
    const digests = new Set();
    for (const [label, file] of [
      ['Average', 'average'], ['Brighten', 'lighten'], ['Darken', 'darken'], ['Overlay', 'overlay'],
      ...(clean ? [['Clean Average', 'cleanAverage']] : []),
    ]) {
      if (label !== 'Average') {
        await tap(new RegExp(`^${label}$`));
        await until(async () => !(await evaluate(labels)).some(({ label: text }) =>
          text === 'Save stacked PNG'), 'changing blend clears the old result');
      }
      await tap(/^Align and stack$/);
      await locate(new RegExp(`Merged ${count} of ${count} frames.*196.*172`));
      await locate(/^Reference: celestify-test-1.png$/);
      const save = await until(async () => {
        const found = (await evaluate(labels)).find(({ label, y }) =>
          label === 'Save stacked PNG' && y > 56 && y < height - 5);
        if (found) return found;
        await send('Input.dispatchMouseEvent', {
          type:'mouseWheel', x:width / 2, y:height - 50, deltaX:0, deltaY:150,
        });
      }, 'save button before the preview');
      await click(save);
      const png = await until(async () => {
        try { return await readFile(join(output, `celestify-${file}-stack.png`)); }
        catch (error) { if (error.code !== 'ENOENT') throw error; }
      }, `${label} PNG download completes`);
      assert.equal(png.subarray(0, 8).toString('hex'), '89504e470d0a1a0a');
      assert.equal(png.readUInt32BE(16), 196);
      assert.equal(png.readUInt32BE(20), 172);
      const digest = createHash('sha256').update(png).digest('hex');
      assert(!digests.has(digest), `${label} must produce a distinct PNG for these fixtures`);
      digests.add(digest);
      await send('Input.dispatchMouseEvent', {
        type:'mouseWheel', x:width / 2, y:height / 2, deltaX:0, deltaY:-900,
      });
      await locate(/^Blend mode$/);
    }
    console.log(`Offline Chrome picker and distinct PNG export in ${digests.size} blend modes passed.`);
  } finally {
    await send('Network.emulateNetworkConditions', {
      offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1,
    });
    await send('Page.setInterceptFileChooserDialog', { enabled: false });
    await send('Browser.setDownloadBehavior', { behavior: 'default' });
    await rm(output, { recursive: true, force: true });
  }
}

async function verifyFullSphereDrag() {
  const chart = await locate(/^Full sky map\./);
  async function drag(dx, dy) {
    const steps = 10;
    const point = (i) => ({x: chart.x + dx * i / steps, y: chart.y + dy * i / steps});
    await send('Input.dispatchTouchEvent', {type:'touchStart', touchPoints:[point(0)]});
    for (let i = 1; i <= steps; i++) {
      await send('Input.dispatchTouchEvent', {type:'touchMove', touchPoints:[point(i)]});
    }
    await send('Input.dispatchTouchEvent', {type:'touchEnd', touchPoints:[]});
  }
  await locate(/View altitude: 0°/);
  await drag(110, 0);
  await locate(/View altitude: 0°/);
  await drag(0, -120);
  await drag(0, -120);
  const below = (await locate(/View altitude: -[0-9]+°/)).label.match(/View altitude: (-?[0-9]+)°/)[1];
  await drag(85, 40);
  await until(async () => (await evaluate(labels)).find(
    (item) => {
      const angle = item.label.match(/View altitude: (-?[0-9]+)°/);
      return angle && angle[1] !== below;
    },
  ), 'diagonal drag changes the spherical view');
  const after = await locate(/^Full sky map\./);
  assert.equal(after.y, chart.y, 'map gesture must not scroll the page');
  await tap(/^Reset map zoom$/);
  await locate(/View altitude: 0°/);
  console.log('Full sphere: real touch drags at 1× went below the horizon, then diagonally without scrolling.');
}

async function main() {
  await send('Page.enable');
  await send('Runtime.enable');
  await send('Network.enable');
  await send('Page.navigate', { url: app });
  await viewport(width, height);
  await enableAccessibility();
  await locate(/Tonight’s top targets/);
  if (process.env.CELESTIFY_OFFLINE_STAGE === '1') {
    await locate(/Twilight timings/);
    await locate(/Moon:.*illuminated/);
    await tapHomeTool(homeSky);
    await locate(/^Show Sky controls$/);
    await tap(/^Sky layers$/);
    await tap(/^Milky Way$/);
    await sleep(450);
    await tap(/^Sky layers$/);
    await tap(/^Red night vision$/);
    await sleep(330);
    if (process.env.CELESTIFY_SIMULATION_SCREENSHOT) {
      const {data} = await send('Page.captureScreenshot', {format: 'png'});
      await writeFile(process.env.CELESTIFY_SIMULATION_SCREENSHOT, Buffer.from(data, 'base64'));
    }
    const network = {latency:0, downloadThroughput:-1, uploadThroughput:-1};
    await send('Network.emulateNetworkConditions', {offline: true, ...network});
    await tap(/^Sky layers$/);
    await tap(/^Offline orbit catalogue$/);
    await locate(/Orbital epoch:/);
    const track = (await evaluate(labels)).find(({label}) => label === 'Track International Space Station');
    await click(track ?? await locate(/^Preview a covered time$/));
    await locate(/^Stop tracking orbit$/);
    await locate(/International Space Station · Alt/);
    await tap(/^Stop tracking orbit$/);
    await openSearch('Moon');
    await click(await searchRow('Moon', /(?:Above|Below) geometric horizon/));
    await tap(/^Open observing planner$/);
    await locate(/^Highest:/);
    assert.deepEqual(exceptions, []);
    assert.deepEqual(external, []);
    console.log(`${width}×${height} browser smoke passed: Moon and twilight summary, Milky Way and red controls, offline orbital lock and visibility planner.`);
    return;
  }
  if (process.env.CELESTIFY_SIMULATION === '1') {
    await tapHomeTool(homeSky);
    await locate(/^Search sky objects$/);
    const expand = (await evaluate(labels)).find(({label}) => label === 'Expand sky map');
    if (expand) await click(expand);
    await tap(/^Sky layers$/);
    await tap(/^Constellation lines and names$/);
    await tap(/^Sky layers$/);
    await tap(/^Constellation artwork$/);
    await openSearch('Moon');
    await sleep(250);
    const moon = await searchRow('Moon', /(?:Above|Below) geometric horizon/);
    await click(moon);
    await tap(/^Track selected object$/);
    await locate(/^Stop tracking object$/);
    await tap(/^Time simulation$/);
    await tap(/^Fast-forward sky time$/);
    const start = (await locate(/Sky time .* UTC/)).label;
    await until(async () => (await evaluate(labels))
      .find(({label}) => /Sky time .* UTC/.test(label) && label !== start), 'simulation clock advances');
    await tap(/^Pause sky simulation$/);
    const pause = (await locate(/Sky time .* UTC/)).label;
    await sleep(850);
    assert.equal((await locate(/Sky time .* UTC/)).label, pause);
    await tap(/^Rewind sky time$/);
    await sleep(700);
    assert.notEqual((await locate(/Sky time .* UTC/)).label, pause);
    await tap(/^Pause sky simulation$/);
    if (process.env.CELESTIFY_SIMULATION_SCREENSHOT) {
      const {data} = await send('Page.captureScreenshot', {format: 'png'});
      await writeFile(process.env.CELESTIFY_SIMULATION_SCREENSHOT, Buffer.from(data, 'base64'));
    }
    await tap(/^Live now$/);
    await tap(/^Stop tracking object$/);
    await locate(/^Track selected object$/);
    await tap(/^Object details$/);
    await locate(/^Moon$/);
    await locate(/^Track object$/);
    assert.deepEqual(exceptions, []);
    assert.deepEqual(external, []);
    console.log(`${width}×${height} browser smoke passed: constellation layers, Moon search and lock, play/pause/rewind/live, Moon details.`);
    return;
  }
  if (process.env.CELESTIFY_HOME_ABOUT === '1') {
    await locate(/Default location/);
    const target = await locate(/^[^\n]+\nBest: [^\n]+° high(?:\n|$)/);
    await click(target);
    await locate(/^Live now$/);
    if (process.env.CELESTIFY_CLOSEUP === '1') {
      await sleep(350);
      await tap(/^Zoom to selected object$/);
      await locate(/(?:^|\n)Map zoom 64 times(?:$|\n)/);
      await tap(/^Reset map zoom$/);
      await locate(/(?:^|\n)Map zoom 1 times(?:$|\n)/);
      console.log('Selected object centers at maximum zoom and resets to the wide sky.');
    }
    await tap(/^Back$/);
    await locate(/Tonight’s top targets/);
    await tap(/^Open navigation menu$/);
    await sleep(400); // Let the navigation drawer finish sliding in.
    await tap(/^About the Developer$/);
    await locate(/Celestify is where my love for technology meets the cosmos/);
    await evaluate(`window.open = (url) => { window.__celestifyProfile = String(url); return null; }`);
    const instagramButton = await until(async () => (await evaluate(labels)).find(
      ({label,h}) => label === '@astro_.0101' && h < 80,
    ), 'Instagram button');
    await click(instagramButton);
    const profile = await until(() => evaluate('window.__celestifyProfile'), 'Instagram launch URL');
    assert.equal(profile, 'https://www.instagram.com/astro_.0101/');
    console.log('Home target previews and About’s Instagram action passed.');
    await tap(/^Back$/);
  }
  if (process.env.CELESTIFY_PRIVATE_PHOTOS === '1') {
    await tapHomeTool(homeSky);
    await openSearch('M42');
    await click(await searchRow('Great Orion Nebula', /geometric horizon/));
    await tap(/^Object details$/);
    await locate(/^Close object details$/);
    await locate(/Astrophotograph of Great Orion Nebula/);
    await locate(/Photo: @astro_\.0101/);
    await tap(/^Close object details$/);
    await tap(/^Zoom to selected object$/);
    await locate(/(?:^|\n)Map zoom 64 times(?:$|\n)/);
    await locate(/Astrophotograph of Great Orion Nebula/);
    await tap(/^Reset map zoom$/);
    await locate(/(?:^|\n)Map zoom 1 times(?:$|\n)/);
    await until(async () => !(await evaluate(labels)).some(({label}) =>
      label.includes('Astrophotograph of Great Orion Nebula')), 'photo hides on zoom-out');
    console.log('Orion Nebula profile and centered close-up show the credited private photo.');
    await tap(/^Back$/);
  }
  await tapHomeTool(homeSky);
  await locate(/^Show Sky controls$/);
  await locate(/^Full sky map\./);
  await viewport(height, width);
  await locate(/^Show Sky controls$/);
  await viewport(width, height);
  await tap(/^Show Sky controls$/);
  await locate(/15598 stars, 12159 deep-sky objects/);
  if (process.env.CELESTIFY_STALL_CATALOG === '1') {
    await verifyCatalogRecovery();
    assert.deepEqual(exceptions, []);
    assert.deepEqual(external, []);
    return;
  }
  if (process.env.CELESTIFY_FULL_SPHERE === '1' && width >= 380 && height >= 650) {
    await verifyFullSphereDrag();
  }
  if (process.env.CELESTIFY_EXPANDED_SKY === '1') {
    await tap(/^Expand sky map$/);
    await locate(/^Exit expanded sky map$/);
    const full = await locate(/^Full sky map\./);
    assert(full.w >= width * .95, 'expanded chart fills available width');
    assert(full.h >= height * .62, 'expanded chart fills most of the height');
    await tap(/^Zoom in$/);
    await locate(/(?:^|\n)Map zoom 1\.5 times(?:$|\n)/);
    await viewport(height, width);
    await locate(/^Exit expanded sky map$/);
    await locate(/(?:^|\n)Map zoom 1\.5 times(?:$|\n)/);
    await viewport(width, height);
    await tap(/^Exit expanded sky map$/);
    await locate(/^Expand sky map$/);
    await locate(/^Map zoom 1\.5 times$/);
    await tap(/^Reset map zoom$/);
    console.log('Expanded Sky preserved zoom across rotation and return.');
  }
  await locate(/^Map zoom 1 times$/);
  await tap(/^Zoom in$/);
  await locate(/^Map zoom 1.5 times$/);
  if (Math.min(width, height) < 600) {
    await viewport(height, width);
    await locate(/^Map zoom 1.5 times$/);
    await viewport(width, height);
    await locate(/^Map zoom 1.5 times$/);
  }
  await tap(/^Zoom out$/);
  await locate(/^Map zoom 1 times$/);
  await tap(/^Zoom in$/);
  await tap(/^Reset map zoom$/);
  await locate(/^Map zoom 1 times$/);
  const initial = (await locate(/Sky time .* UTC/)).label;
  await until(async () => (await evaluate(labels))
    .find(({label}) => /Sky time .* UTC/.test(label) && label !== initial), 'live clock advances');
  await tap(/^\+1 hour$/);
  await locate(/^Live now$/);
  const frozen = (await locate(/Sky time .* UTC/)).label;
  await sleep(1200);
  assert.equal((await locate(/Sky time .* UTC/)).label, frozen);
  await tap(/^Live now$/);
  await locate(/^Pause$/);
  const formsBeforeSearch = await evaluate(autofillForms);
  await openSearch('Sirius');
  const sirius = await searchRow('Sirius', /(?:Above|Below) geometric horizon · Live map · HIP 32349/);
  await click(sirius);
  await tap(/^Open observing planner$/);
  await locate(/^Plan: Sirius$/);
  await locate(/^Highest:/);
  if (height >= 640) await locate(/^Above the horizon after dark$/);

  await tap(/^Close$/);
  // Polaris stays above the default New Delhi horizon, unlike Sirius.
  // Use it to exercise the actual locate action at any test clock time.
  await openSearch('Polaris');
  const polaris = await searchRow('Polaris', /Above geometric horizon · Live map · HIP 11767/);
  await click(polaris);
  // Scroll along the edge, not on the chart, which handles zoom gestures.
  let focusTarget;
  for (let i = 0; i < 10; i++) {
    const nodes = await evaluate(labels);
    focusTarget = nodes.find(({label, y}) => label === 'Show on map' && y > 68 && y < height - 8);
    if (focusTarget) break;
    await send('Input.dispatchMouseEvent', {
      type:'mouseWheel', x:width-2, y:Math.floor(height/2), deltaX:0, deltaY:180,
    });
    await sleep(180);
  }
  assert(focusTarget, 'Show on map is reachable for Polaris');
  await click(focusTarget);
  await locate(/^Map zoom 2.3 times$/);
  await until(async () => await evaluate(autofillForms) === formsBeforeSearch,
    'closed searches release their browser autofill forms');

  await locate(/^Set observer location$/);
  await tap(/^Set observer location$/);
  await locate(/^Observer location$/);
  await sleep(250);
  await focusNumberField('28.6139');
  await editNumber('-33.87', '28.6139');
  await focusNumberField('77.209');
  await editNumber('151.21', '77.209');
  await tap(/^Apply location$/);
  await locate(/-33\.870°, 151\.210°/);
  // The paused preview and southern observer also apply inside search,
  // with the network disabled after the local assets have loaded.
  const network = {latency:0, downloadThroughput:-1, uploadThroughput:-1};
  await send('Network.emulateNetworkConditions', {offline:true, ...network});
  await click(await reachMapControl('+1 hour'));
  await locate(/^Live now$/);
  await openSearch('Polaris');
  await searchRow('Polaris', /Below geometric horizon · Paused map · HIP 11767/);
  await tap(/^Back$/);
  await click(await reachMapControl('Live now'));
  await locate(/^Pause$/);
  await send('Network.emulateNetworkConditions', {offline:false, ...network});
  await reload();
  await locate(/-33\.870°, 151\.210°/);
  await tap(/^Set observer location$/);
  await tap(/^Reset to New Delhi$/);
  await locate(/New Delhi \(default\)/);
  await reload();
  await locate(/New Delhi \(default\)/);

  // Exercises corrupt browser storage after a genuine app save/reset.
  await evaluate(`localStorage.setItem('celestify.sky.observer.v1',
    JSON.stringify('[0, 999]'))`);
  await reload();
  await locate(/New Delhi \(default\)/);
  await evaluate(`localStorage.removeItem('celestify.sky.observer.v1')`);
  if (process.env.CELESTIFY_STACK_FIXTURES) {
    await stackFixtureFiles(process.env.CELESTIFY_STACK_FIXTURES);
  }
  assert.deepEqual(exceptions, []);
  assert.deepEqual(external, []);
  console.log(`${width}×${height} browser smoke passed: offline catalogs, live/paused clock, button zoom, search horizon status, planner, locate target, observer save/reload/reset, and corrupt observer storage.`);
}

try {
  await main();
} finally {
  ws.close();
}
