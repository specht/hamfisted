// Bilder für die Store-Einträge (Google Play, App Store, F-Droid).
//
//   node --experimental-websocket scripts/store_screenshots.mjs [Optionen]
//
//   --no-build        vorhandenes build/web_screenshots verwenden
//   --device <name>   nur ein Gerät (android-phone, android-tablet, iphone, ipad)
//   --scene <n>       nur eine Szene (1 … 8)
//   --dark            dunkler Modus, Ausgabe nach build/store_screenshots_dark/
//   --raw             zusätzlich die reinen App-Bilder ablegen
//                     (build/store_screenshots_raw/)
//   --feature         nur die Vorstellungsgrafik für Google Play (1024×500,
//                     craft/feature.png): Name, Satz und zwei App-Bilder
//   --header          nur die App-Store-Bilder: Kopfzeile (3840×1646, mit und
//                     ohne Namen) und Suchergebnis (3840×2560) in
//                     craft/appstore-header/; mit --safe Apples sicheren
//                     Bereich rot eingezeichnet
//   --query <q> --out <datei.png>
//                     nur das App-Bild einer beliebigen Adresse (z. B.
//                     'scene=detail&qid=EA104'), ohne Rahmen; zum Nachsehen
//
// Ablauf: Die Web-App wird mit --dart-define=SCREENSHOTS=true gebaut
// (lib/screenshot_mode.dart: fester Lernstand, Szene aus der Adresse).
// Chrome ohne Fenster nimmt jede Szene in der Größe des Geräts auf; danach
// setzt eine HTML-Vorlage Überschrift und Bild auf das Zielformat.
// Ergebnis: craft/screenshots/<plattform>/<gerät>/<gerät>-NN.png (phone,
// tablet für 7 und 10 Zoll, iphone, ipad). Die Ordner unter
// fastlane/metadata/android/*/images/ verweisen per Symlink dorthin
// (F-Droid und Google Play).
//
// Braucht: flutter, google-chrome, Node 20+ (Node 20 mit
// --experimental-websocket).
import { spawn, spawnSync } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync, existsSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, extname, join, normalize, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const WEB = join(ROOT, 'build/web_screenshots');
const DARK = process.argv.includes('--dark');
const OUT = join(ROOT, DARK ? 'build/store_screenshots_dark' : 'craft/screenshots');

// Zielformate. css: Breite der App in logischen Pixeln (bestimmt das Layout:
// Telefon einspaltig, Tablet mit Textspalte).
// Google Play: Seitenverhältnis höchstens 2:1, 9:16 empfohlen, ≥ 1080 px.
// App Store: 6,9-Zoll-iPhone 1320×2868, 13-Zoll-iPad 2064×2752 (Pflichtgrößen;
// kleinere Geräte skaliert Apple selbst).
const DEVICES = [
  { name: 'android-phone', dir: 'android/phone', prefix: 'phone', w: 1080, h: 1920, css: 392 },
  { name: 'android-tablet', dir: 'android/tablet', prefix: 'tablet', w: 1440, h: 2560, css: 640 },
  { name: 'iphone', dir: 'ios/iphone', prefix: 'iphone', w: 1320, h: 2868, css: 430 },
  { name: 'ipad', dir: 'ios/ipad', prefix: 'ipad', w: 2064, h: 2752, css: 820 },
];

// Szenen: Adresse für lib/screenshot_mode.dart und Text darüber.
// \n in der Überschrift erzwingt einen Zeilenumbruch.
const SCENES = [
  {
    query: 'scene=overview',
    title: 'Alle 1750 Prüfungsfragen',
    text: 'Der Fragenkatalog der Bundesnetzagentur für die Klassen N, E und A. Kostenlos, ohne Werbung, auch offline.',
  },
  {
    query: 'scene=quiz&hid=2024/TN&qid=NG108',
    title: 'Üben mit System',
    text: 'Die App merkt sich, was du schon kannst, und fragt gezielt nach, was noch nicht sitzt.',
  },
  {
    query: 'scene=detail&qid=NE205',
    title: 'Erklärungen zu den Fragen',
    text: 'Warum die richtige Antwort stimmt und die anderen nicht, mit Quellen zum Nachlesen.',
  },
  {
    query: 'scene=quiz&hid=2024/TA&qid=AC108&reveal&scroll=explanation',
    title: 'Rechenwege\nSchritt für Schritt',
    text: 'Mit allen Zwischenschritten und den Formeln aus den Hilfsmitteln.',
  },
  {
    query: 'scene=aid&source=AC108/1&width=1',
    title: 'Die Hilfsmittel der Prüfung',
    text: 'Formelsammlung und Tabellen der Bundesnetzagentur. Aus der Erklärung direkt an die richtige Stelle.',
  },
  {
    query: 'scene=exam',
    title: 'Prüfung simulieren',
    text: 'Mit Zeitlimit wie in der echten Prüfung und deiner geschätzten Chance zu bestehen.',
  },
  {
    query: 'scene=search&q=Dipol',
    title: 'Schnell gefunden',
    text: 'Suche in allen Fragen, Antworten und Erklärungen.',
  },
  {
    query: 'scene=list&slug=q-gruppen&row=QRZ',
    title: 'Zum Nachschlagen',
    text: 'Q-Gruppen, Abkürzungen, Buchstabieralphabet, Landeskenner und Gesetzestexte.',
  },
];

// ---------------------------------------------------------------------------

const args = process.argv.slice(2);
const opt = (name) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : undefined;
};
const devices = DEVICES.filter((d) => !opt('--device') || d.name === opt('--device'));
const scenes = opt('--query')
  ? [{ query: opt('--query'), title: '', text: '', n: 0, out: resolve(opt('--out') ?? 'shot.png') }]
  : SCENES.map((s, i) => ({ ...s, n: i + 1 }))
    .filter((s) => !opt('--scene') || s.n === Number(opt('--scene')));
if (!devices.length || !scenes.length) {
  console.error('Unbekanntes Gerät oder unbekannte Szene.');
  process.exit(1);
}

if (!args.includes('--no-build')) {
  const r = spawnSync('flutter', ['build', 'web', '--release',
    '--dart-define=SCREENSHOTS=true', '-o', WEB], { cwd: ROOT, stdio: 'inherit' });
  if (r.status !== 0) process.exit(r.status ?? 1);
}

// Einfacher Webserver: die gebaute App, dazu Vorlage und Schriften.
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png',
  '.jpg': 'image/jpeg', '.svg': 'image/svg+xml', '.ttf': 'font/ttf', '.otf': 'font/otf',
  '.css': 'text/css' };
const server = createServer((req, res) => {
  const path = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  if (path === '/__appstore.html') {
    res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
    return res.end(appstoreHtml());
  }
  if (path === '/__feature.html') {
    res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' });
    return res.end(featureHtml());
  }
  if (path === '/__icon.png') {
    res.writeHead(200, { 'content-type': 'image/png' });
    return res.end(readFileSync(join(ROOT, 'assets/icon.png')));
  }
  if (path === '/__frame.html') {
    res.writeHead(200, { 'content-type': 'text/html' });
    return res.end(frameHtml());
  }
  const base = path.startsWith('/__fonts/') ? join(ROOT, 'assets/google_fonts') : WEB;
  const rel = path.startsWith('/__fonts/') ? path.slice(9) : path;
  let file = normalize(join(base, rel));
  if (!file.startsWith(base)) { res.writeHead(403); return res.end(); }
  if (existsSync(file) && statSync(file).isDirectory()) file = join(file, 'index.html');
  if (!existsSync(file)) { res.writeHead(404); return res.end(); }
  res.writeHead(200, { 'content-type': TYPES[extname(file)] ?? 'application/octet-stream' });
  res.end(readFileSync(file));
});
await new Promise((r) => server.listen(0, '127.0.0.1', r));
const origin = `http://127.0.0.1:${server.address().port}`;

// Chrome über das DevTools-Protokoll steuern
const profile = mkdtempSync(join(tmpdir(), 'hamfisted-shots-'));
const port = 9400 + Math.floor(Math.random() * 500);
const chrome = spawn('google-chrome', ['--headless=new', '--no-sandbox', '--hide-scrollbars',
  '--enable-unsafe-swiftshader', '--use-angle=swiftshader', '--force-color-profile=srgb',
  `--remote-debugging-port=${port}`, `--user-data-dir=${profile}`, 'about:blank'],
  { stdio: 'ignore' });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let version;
for (let i = 0; i < 100 && !version; i++) {
  try { version = await (await fetch(`http://127.0.0.1:${port}/json/version`)).json(); }
  catch { await sleep(200); }
}
if (!version) throw new Error('Chrome startet nicht');
const ws = new WebSocket(version.webSocketDebuggerUrl);
await new Promise((r) => (ws.onopen = r));
let nextId = 0;
const pending = new Map();
const listeners = new Set();
ws.onmessage = (e) => {
  const m = JSON.parse(e.data);
  if (m.id && pending.has(m.id)) {
    const { resolve: ok, reject } = pending.get(m.id);
    pending.delete(m.id);
    m.error ? reject(new Error(m.error.message)) : ok(m.result);
  } else if (m.method) {
    for (const l of listeners) l(m);
  }
};
const send = (method, params = {}, sessionId) => new Promise((ok, reject) => {
  const id = ++nextId;
  pending.set(id, { resolve: ok, reject });
  ws.send(JSON.stringify({ id, method, params, sessionId }));
});

async function openPage(width, height, dpr) {
  const { browserContextId } = await send('Target.createBrowserContext');
  const { targetId } = await send('Target.createTarget', { url: 'about:blank', browserContextId });
  const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
  await send('Runtime.enable', {}, sessionId);
  await send('Page.enable', {}, sessionId);
  await send('Emulation.setDeviceMetricsOverride',
    { width, height, deviceScaleFactor: dpr, mobile: true }, sessionId);
  return {
    sessionId,
    send: (m, p) => send(m, p, sessionId),
    close: () => send('Target.disposeBrowserContext', { browserContextId }),
  };
}

function waitForConsole(sessionId, text, timeoutMs) {
  return new Promise((ok, reject) => {
    const timer = setTimeout(() => { listeners.delete(l); reject(new Error(`kein ${text}`)); }, timeoutMs);
    const l = (m) => {
      if (m.sessionId !== sessionId) return;
      if (m.method === 'Runtime.exceptionThrown') {
        console.error('  JS-Fehler:', m.params.exceptionDetails.exception?.description?.slice(0, 300));
      }
      if (m.method !== 'Runtime.consoleAPICalled') return;
      const msg = m.params.args.map((a) => a.value ?? '').join(' ');
      if (/Exception|Error/.test(msg)) console.error('  ', msg.slice(0, 300));
      if (msg.includes(text)) { clearTimeout(timer); listeners.delete(l); ok(); }
    };
    listeners.add(l);
  });
}

// Aufteilung der Zielfläche: oben Text, darunter das App-Bild bis zum Rand.
function layout(d) {
  const shotW = Math.round(d.w * (d.w / d.h > 0.7 ? 0.8 : 0.86));
  const top = Math.round(d.h * (d.w / d.h > 0.7 ? 0.17 : 0.2));
  const bottom = Math.round(d.w * 0.06);
  const dpr = shotW / d.css;
  const cssH = Math.round((d.h - top - bottom) / dpr);
  return { shotW, top, dpr, cssH };
}

async function shoot(d, scene) {
  const { shotW, top, dpr, cssH } = layout(d);
  const app = await openPage(d.css, cssH, dpr);
  const ready = waitForConsole(app.sessionId, 'SCREENSHOT_READY', 120000);
  await app.send('Page.navigate', { url: `${origin}/?${scene.query}${DARK ? '&theme=dark' : ''}` });
  await ready;
  await sleep(500);
  const raw = (await app.send('Page.captureScreenshot', { format: 'png' })).data;
  await app.close();
  if (scene.out) {
    writeFileSync(scene.out, Buffer.from(raw, 'base64'));
    console.log(scene.out);
    return;
  }

  const frame = await openPage(d.w, d.h, 1);
  const loaded = waitForConsole(frame.sessionId, 'FRAME_LOADED', 20000);
  await frame.send('Page.navigate', { url: `${origin}/__frame.html` });
  await loaded;
  const done = waitForConsole(frame.sessionId, 'FRAME_READY', 20000);
  await frame.send('Runtime.evaluate', {
    expression: `setup(${JSON.stringify({ title: scene.title, text: scene.text,
      img: `data:image/png;base64,${raw}`, w: d.w, h: d.h, top, shotW })})`,
  });
  await done;
  const out = (await frame.send('Page.captureScreenshot', { format: 'png' })).data;
  await frame.close();

  // Gerät im Dateinamen: in der Play Console liegen alle Bilder in einer
  // flachen Mediathek
  const name = `${d.prefix}-${String(scene.n).padStart(2, '0')}`;
  mkdirSync(join(OUT, d.dir), { recursive: true });
  writeFileSync(join(OUT, d.dir, `${name}.png`), Buffer.from(out, 'base64'));
  if (args.includes('--raw')) {
    const rawDir = join(ROOT, 'build/store_screenshots_raw', d.dir);
    mkdirSync(rawDir, { recursive: true });
    writeFileSync(join(rawDir, `${name}.png`), Buffer.from(raw, 'base64'));
  }
  console.log(`${d.dir}/${name}.png  ${scene.title}`);
}

// Vorstellungsgrafik (Google Play „Feature graphic“): 1024×500, Text links,
// rechts zwei App-Bilder, unten angeschnitten wie ein Telefon im Bild.
const FEATURE_SHOTS = ['scene=detail&qid=NE205', 'scene=overview'];
async function featureShots() {
  const css = 392, dpr = 2, cssH = 760;
  const raws = [];
  for (const q of FEATURE_SHOTS) {
    const app = await openPage(css, cssH, dpr);
    const ready = waitForConsole(app.sessionId, 'SCREENSHOT_READY', 120000);
    await app.send('Page.navigate', { url: `${origin}/?${q}` });
    await ready;
    await sleep(500);
    raws.push((await app.send('Page.captureScreenshot', { format: 'png' })).data);
    await app.close();
  }
  return raws;
}

/// Vorlage in cssW×cssH (mal dpr) aufnehmen, auf w×h bringen, nach target.
async function renderFeature(raws, { cssW, cssH, dpr, query, w, h, target, path = '/__feature.html' }) {
  const page = await openPage(cssW, cssH, dpr);
  const loaded = waitForConsole(page.sessionId, 'FRAME_LOADED', 20000);
  await page.send('Page.navigate', { url: `${origin}${path}${query}` });
  await loaded;
  const done = waitForConsole(page.sessionId, 'FRAME_READY', 20000);
  await page.send('Runtime.evaluate', {
    expression: `setup(${JSON.stringify(raws.map((r) => `data:image/png;base64,${r}`))})`,
  });
  await done;
  const out = (await page.send('Page.captureScreenshot', { format: 'png' })).data;
  await page.close();
  const big = join(tmpdir(), `feature-${process.pid}.png`);
  writeFileSync(big, Buffer.from(out, 'base64'));
  // ohne Alphakanal: Apple nimmt keine Transparenz an
  const r = spawnSync('convert', [big, '-resize', `${w}x${h}!`, '-alpha', 'remove', '-alpha', 'off',
    '-strip', join(ROOT, target)],
    { stdio: 'inherit' });
  rmSync(big, { force: true });
  if (r.status !== 0) throw new Error('convert fehlgeschlagen');
  console.log(target);
}

async function feature() {
  // Google Play will genau 1024×500: doppelt aufnehmen, dann verkleinern
  await renderFeature(await featureShots(),
    { cssW: 1024, cssH: 500, dpr: 2, query: '', w: 1024, h: 500, target: 'craft/feature.png' });
}

// App Store: Kopfzeile der Produktseite (21:9) und Bild für die
// Suchergebnisse (3:2). Maße und sichere Bereiche nach Apples „Creative
// assets specifications“; alles Wichtige liegt im sicheren Bereich, der Rest
// darf je nach Gerät abgeschnitten werden.
const APPSTORE = [
  { kind: 'kopfzeile', cssW: 1920, cssH: 823, dpr: 2, w: 3840, h: 1646 },
  { kind: 'kopfzeile', noname: true, cssW: 1920, cssH: 823, dpr: 2, w: 3840, h: 1646 },
  { kind: 'suchergebnis', cssW: 1920, cssH: 1280, dpr: 2, w: 3840, h: 2560 },
];
async function header() {
  const raws = await featureShots();
  mkdirSync(join(ROOT, 'craft/appstore-header'), { recursive: true });
  const safe = args.includes('--safe');  // sicheren Bereich einzeichnen (zum Prüfen)
  for (const a of APPSTORE) {
    const name = `${a.kind}${a.noname ? '-ohne-name' : ''}${safe ? '-safe' : ''}`;
    await renderFeature(raws, { ...a, path: '/__appstore.html',
      query: `?kind=${a.kind}${a.noname ? '&noname' : ''}${safe ? '&safe' : ''}`,
      target: `craft/appstore-header/${name}.png` });
  }
}

let failed = 0;
try {
  if (args.includes('--feature')) {
    try { await feature(); } catch (e) { failed++; console.error(`Vorstellungsgrafik: ${e.message}`); }
  }
  if (args.includes('--header')) {
    try { await header(); } catch (e) { failed++; console.error(`Kopfzeile: ${e.message}`); }
  }
  const only = args.includes('--feature') || args.includes('--header');
  for (const d of (only ? [] : devices)) {
    for (const s of scenes) {
      try { await shoot(d, s); }
      catch (e) { failed++; console.error(`${d.name} Szene ${s.n}: ${e.message}`); }
    }
  }
} finally {
  ws.close();
  chrome.kill();
  server.close();
  await sleep(300);
  rmSync(profile, { recursive: true, force: true });
}
process.exit(failed ? 1 : 0);

// ---------------------------------------------------------------------------
// Vorlage: Hintergrund in der App-Farbe, Funkwellen als leiser Schmuck,
// Überschrift und Satz in der Schrift der App, darunter das App-Bild.
function frameHtml() {
  return `<!DOCTYPE html>
<html><head><meta charset="utf-8"><style>
@font-face { font-family: 'Alegreya Sans'; font-weight: 400; src: url('/__fonts/AlegreyaSans-Regular.ttf'); }
@font-face { font-family: 'Alegreya Sans'; font-weight: 500; src: url('/__fonts/AlegreyaSans-Medium.ttf'); }
@font-face { font-family: 'Alegreya Sans'; font-weight: 700; src: url('/__fonts/AlegreyaSans-Bold.ttf'); }
html, body { margin: 0; padding: 0; overflow: hidden; }
body { font-family: 'Alegreya Sans', sans-serif; color: #fff;
  background: linear-gradient(165deg, #2a6a96 0%, #1d5479 45%, #123a56 100%); position: relative; }
#waves { position: absolute; right: 0; top: 0; opacity: 0.09; }
#caption { position: absolute; left: 0; right: 0; text-align: center;
  display: flex; flex-direction: column; justify-content: center; }
h1 { margin: 0; font-weight: 700; letter-spacing: -0.01em; line-height: 1.05; white-space: pre-line; text-wrap: balance; }
p { margin: 0 auto; font-weight: 400; line-height: 1.25; text-wrap: balance; color: rgba(255,255,255,0.86); }
#shot { position: absolute; left: 50%; transform: translateX(-50%); display: block;
  box-shadow: 0 0.6vw 3vw rgba(0,0,0,0.35); }
</style></head><body>
<svg id="waves" viewBox="0 0 100 100" fill="none" stroke="#fff"></svg>
<div id="caption"><h1 id="title"></h1><p id="text"></p></div>
<img id="shot">
<script>
async function setup(o) {
  document.body.style.width = o.w + 'px';
  document.body.style.height = o.h + 'px';
  const s = o.w / 1080;           // Maßstab: Telefon-Breite als Bezug
  const cap = document.getElementById('caption');
  cap.style.top = '0'; cap.style.height = o.top + 'px';
  cap.style.padding = '0 ' + (o.w - o.shotW) / 2 + 'px';
  const h1 = document.getElementById('title');
  const p = document.getElementById('text');
  h1.textContent = o.title; p.textContent = o.text;
  const big = o.w / o.h > 0.7;   // iPad: breiter, Schrift relativ kleiner
  h1.style.fontSize = (big ? 64 : 82) * s + 'px';
  p.style.fontSize = (big ? 36 : 44) * s + 'px';
  p.style.marginTop = 22 * s + 'px';
  p.style.maxWidth = o.shotW * 0.92 + 'px';
  const img = document.getElementById('shot');
  img.style.top = o.top + 'px';
  img.style.width = o.shotW + 'px';
  img.style.borderRadius = 36 * s + 'px';
  const waves = document.getElementById('waves');
  const r = Math.max(o.w, o.h) * 0.55;
  waves.setAttribute('width', r); waves.setAttribute('height', r);
  waves.innerHTML = [10, 22, 34, 46, 58, 70, 82, 94]
    .map((q) => '<circle cx="100" cy="0" r="' + q + '" stroke-width="1.6"/>').join('');
  img.src = o.img;
  await img.decode();
  await document.fonts.ready;
  console.log('FRAME_READY');
}
document.fonts.load('700 10px "Alegreya Sans"').then(() => console.log('FRAME_LOADED'));
</script></body></html>`;
}

// Vorlage der Vorstellungsgrafik, in CSS-Pixeln 1024×500 (aufgenommen mit
// doppelter Auflösung). Wichtiges bleibt weg vom Rand: Google Play legt je
// nach Ansicht Schaltflächen darüber oder schneidet an.
// Vorlage für die App-Store-Bilder. Koordinaten in CSS-Pixeln (halbe
// Zielgröße); SAFE ist Apples sicherer Bereich, ebenfalls halbiert.
function appstoreHtml() {
  return `<!DOCTYPE html>
<html><head><meta charset="utf-8"><style>
@font-face { font-family: 'Alegreya Sans'; font-weight: 400; src: url('/__fonts/AlegreyaSans-Regular.ttf'); }
@font-face { font-family: 'Alegreya Sans'; font-weight: 700; src: url('/__fonts/AlegreyaSans-Bold.ttf'); }
html, body { margin: 0; padding: 0; overflow: hidden; width: 100vw; height: 100vh; }
body { font-family: 'Alegreya Sans', sans-serif; color: #fff; position: relative;
  background: linear-gradient(165deg, #2a6a96 0%, #1d5479 45%, #123a56 100%); }
#waves { position: absolute; opacity: 0.09; }
#safe { position: absolute; display: flex; align-items: center; justify-content: center; }
body.zeigen #safe { outline: 3px dashed #ff4d4d; }
.shot { position: absolute; border-radius: 6%/3.1%; box-shadow: 0 8px 36px rgba(0,0,0,0.4); }
.name { display: flex; align-items: center; }
.name img { box-shadow: 0 4px 16px rgba(0,0,0,0.3); }
h1, h2, p { margin: 0; }
h1 { font-weight: 700; letter-spacing: -0.01em; }
h2 { font-weight: 700; line-height: 1.1; }
p { line-height: 1.3; color: rgba(255,255,255,0.86); text-wrap: balance; }
</style></head><body>
<svg id="waves" viewBox="0 0 100 100" fill="none" stroke="#fff">
${[10, 22, 34, 46, 58, 70, 82, 94].map((q) => `<circle cx="50" cy="50" r="${q / 2}" stroke-width="0.6"/>`).join('')}
</svg>
<div id="safe"></div>
<img class="shot" id="s0"><img class="shot" id="s1">
<script>
const opts = new URLSearchParams(location.search);
const kind = opts.get('kind');
if (opts.has('safe')) document.body.classList.add('zeigen');
const safe = document.getElementById('safe');
const waves = document.getElementById('waves');
const s0 = document.getElementById('s0'), s1 = document.getElementById('s1');
function box(el, x, y, w, h) {
  Object.assign(el.style, { left: x + 'px', top: y + 'px', width: w + 'px' });
  if (h !== undefined) el.style.height = h + 'px';
}
const nameRow = (icon, size) =>
  '<div class="name" style="gap:' + size * 0.28 + 'px"><img src="/__icon.png" style="width:' + icon +
  'px;height:' + icon + 'px;border-radius:' + icon * 0.23 + 'px"><h1 style="font-size:' + size +
  'px">Hamfisted</h1></div>';
if (kind === 'kopfzeile') {
  // 3840×1646, sicher 1646×661 ab (1097, 493)
  box(safe, 548.5, 246.5, 823, 330.5);
  box(waves, 960 - 700, 411 - 700, 1400, 1400);
  safe.innerHTML = opts.has('noname')
    ? '<div style="text-align:center"><h2 style="font-size:68px">Lernen für die<br>Amateurfunkprüfung</h2>' +
      '<p style="font-size:32px;margin-top:22px">Alle 1750 Prüfungsfragen, mit Erklärungen</p></div>'
    : '<div style="display:flex;flex-direction:column;align-items:center">' + nameRow(120, 112) +
      '<h2 style="font-size:50px;margin-top:26px">Lernen für die Amateurfunkprüfung</h2></div>';
  // Zierde an den Rändern; auf schmalen Geräten abgeschnitten
  box(s1, 150, 150, 330); box(s0, 1440, 110, 330);
} else {
  // 3840×2560, sicher 2168×1030 ab (836, 765)
  box(safe, 418, 382.5, 1084, 515);
  box(waves, -260, -300, 1300, 1300);
  safe.style.justifyContent = 'space-between';
  safe.innerHTML = '<div style="width:560px">' + nameRow(92, 84) +
    '<h2 style="font-size:46px;margin-top:30px">Alle 1750 Prüfungsfragen für Klasse&nbsp;N, E und&nbsp;A</h2>' +
    '<p style="font-size:32px;margin-top:18px">mit Erklärungen, Lernziel und Prüfungssimulation</p></div>';
  // zwei App-Bilder rechts im sicheren Bereich (Seitenverhältnis 392:760)
  box(s1, 418 + 1084 - 266 - 190, 382.5 + 40, 244);
  box(s0, 418 + 1084 - 266, 382.5, 266);
}
async function setup(imgs) {
  [s0, s1].forEach((el, i) => { el.src = imgs[i]; });
  await Promise.all([s0, s1].map((el) => el.decode()));
  await document.fonts.ready;
  console.log('FRAME_READY');
}
document.fonts.ready.then(() => console.log('FRAME_LOADED'));
</script></body></html>`;
}

function featureHtml() {
  return `<!DOCTYPE html>
<html><head><meta charset="utf-8"><style>
@font-face { font-family: 'Alegreya Sans'; font-weight: 400; src: url('/__fonts/AlegreyaSans-Regular.ttf'); }
@font-face { font-family: 'Alegreya Sans'; font-weight: 700; src: url('/__fonts/AlegreyaSans-Bold.ttf'); }
html, body { margin: 0; padding: 0; overflow: hidden; width: 100vw; height: 100vh; }
body { font-family: 'Alegreya Sans', sans-serif; color: #fff; position: relative;
  background: linear-gradient(165deg, #2a6a96 0%, #1d5479 45%, #123a56 100%); }
/* Bühne in der Größe der Play-Grafik; für andere Formate skaliert und mittig */
#stage { position: absolute; left: 0; top: 0; width: 1024px; height: 500px; transform-origin: 0 0; }
body.noname #name { display: none; }
body.noname h2 { margin-top: 0; }
#waves { position: absolute; left: -170px; top: -170px; width: 640px; height: 640px; opacity: 0.09; }
#text { position: absolute; left: 72px; top: 0; bottom: 0; width: 440px;
  display: flex; flex-direction: column; justify-content: center; }
#name { display: flex; align-items: center; gap: 18px; }
#name img { width: 76px; height: 76px; border-radius: 18px; box-shadow: 0 4px 16px rgba(0,0,0,0.3); }
h1 { margin: 0; font-size: 64px; font-weight: 700; letter-spacing: -0.01em; }
h2 { margin: 26px 0 0; font-size: 36px; font-weight: 700; line-height: 1.1; }
p { margin: 14px 0 0; font-size: 23px; line-height: 1.3; color: rgba(255,255,255,0.86); text-wrap: balance; }
.shot { position: absolute; width: 230px; border-radius: 22px;
  box-shadow: 0 8px 36px rgba(0,0,0,0.4); }
#s0 { left: 742px; top: 58px; z-index: 2; }
#s1 { left: 556px; top: 104px; z-index: 1; }
</style></head><body><div id="stage">
<svg id="waves" viewBox="0 0 100 100" fill="none" stroke="#fff">
${[10, 22, 34, 46, 58, 70, 82, 94].map((q) => `<circle cx="50" cy="50" r="${q / 2}" stroke-width="0.8"/>`).join('')}
</svg>
<div id="text">
  <div id="name"><img src="/__icon.png"><h1>Hamfisted</h1></div>
  <h2>Lernen für die<br>Amateurfunkprüfung</h2>
  <p>Alle 1750 Prüfungsfragen für die Klassen N,&nbsp;E und&nbsp;A, mit&nbsp;Erklärungen.</p>
</div>
<img class="shot" id="s0"><img class="shot" id="s1">
</div>
<script>
// ?fill=0.9: Anteil der Fläche, den die Bühne höchstens einnimmt; ?noname
const opts = new URLSearchParams(location.search);
if (opts.has('noname')) document.body.classList.add('noname');
const fill = Number(opts.get('fill') || 1);
const sc = Math.min(innerWidth / 1024, innerHeight / 500) * fill;
const stage = document.getElementById('stage');
stage.style.transform = 'translate(' + (innerWidth - 1024 * sc) / 2 + 'px, ' +
  (innerHeight - 500 * sc) / 2 + 'px) scale(' + sc + ')';
async function setup(imgs) {
  const els = [document.getElementById('s0'), document.getElementById('s1')];
  els.forEach((el, i) => { el.src = imgs[i]; });
  await Promise.all(els.map((el) => el.decode()));
  await document.fonts.ready;
  console.log('FRAME_READY');
}
Promise.all([document.fonts.load('700 10px "Alegreya Sans"'),
  document.querySelector('#name img').decode()]).then(() => console.log('FRAME_LOADED'));
</script></body></html>`;
}
