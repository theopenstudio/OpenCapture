// Run with: node --test site/tests/
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = f => fs.readFileSync(path.join(root, f), 'utf8');
const list = dir => fs.readdirSync(path.join(root, dir), { withFileTypes: true }).flatMap(e => {
  const f = path.join(dir, e.name);
  return e.isDirectory() ? list(f) : e.name.startsWith('.') ? [] : [path.normalize(f)];
});
const files = list('.');
const isText = f => /\.(html|css|js|mjs|json|txt|xml|md|py|sh|svg)$/.test(f);
const code = files.filter(f => /^(index\.html|404\.html|(css|js)\/)/.test(f));
const site = JSON.parse(read('site.json'));
const index = read('index.html');

const uncomment = s => s.replace(/<!--[\s\S]*?-->/g, '');
const decode = s => s.replace(/&(amp|lt|gt|quot|#39|#x27|nbsp);/g, (_, e) => ({ amp: '&', lt: '<', gt: '>', quot: '"', '#39': "'", '#x27': "'", nbsp: ' ' })[e]);
const text = s => decode(s.replace(/<[^>]+>/g, '')).replace(/\s+/g, ' ').trim();
const attr = (tag, name) => tag.match(new RegExp(`\\s${name}=("([^"]*)"|'([^']*)')`))?.slice(2).find(v => v !== undefined);
const tags = (s, name) => s.match(new RegExp(`<${name}(?=[\\s>/])[^>]*>`, 'g')) || [];

/** Words a visitor reads or hears: the text of a page and its alt, title, label and description. */
function visible(html) {
  const s = uncomment(html).replace(/<(script|style)[\s\S]*?<\/\1>/g, ' ');
  const attrs = [...s.matchAll(/\s(?:alt|title|aria-label|content)="([^"]*)"/g)].map(m => m[1]);
  return decode([s.replace(/<head>[\s\S]*?<\/head>/, ' ').replace(/<[^>]+>/g, ' '), ...attrs].join(' \n ')).replace(/[ \t]+/g, ' ');
}

// The files a page or a script names. `loaded` ones are fetched by the browser, the rest are links.
function refs(file) {
  const found = [];
  const add = (ref, from, loaded) => {
    if (/^([a-z]+:|\/\/|#)/i.test(ref)) return;
    const clean = ref.split(/[?#]/)[0];
    if (!clean || clean === '/') return;
    found.push({ to: path.normalize(clean.startsWith('/') ? clean.slice(1) : path.join(from, clean)), loaded });
  };
  const dir = path.dirname(file);
  const s = file.endsWith('.html') ? uncomment(read(file)) : read(file).replace(/\/\*[\s\S]*?\*\/|^\s*\/\/.*$/gm, '');
  if (file.endsWith('.html')) {
    for (const [tag, name] of s.matchAll(/<([a-z]+)\s[^>]*>/g)) {
      const loaded = ['link', 'img', 'script', 'source', 'video'].includes(name);
      for (const a of ['src', 'href', 'poster']) if (attr(tag, a) !== undefined) add(attr(tag, a), dir, loaded);
      for (const part of attr(tag, 'srcset')?.split(',') || []) add(part.trim().split(/\s+/)[0], dir, true);
    }
  }
  if (/\.(css|html)$/.test(file)) for (const m of s.matchAll(/url\(\s*['"]?([^'")]+)/g)) add(m[1], dir, true);
  if (file.endsWith('.js')) {
    for (const m of s.matchAll(/(?:^|\n)\s*import\s[^'"\n]*['"](\.[^'"]+)['"]/g)) add(m[1], dir, true);
    // names of pictures and fonts, from the page's point of view; ${...} stands for any part
    for (const m of s.matchAll(/(?<![\w-])(?:\.\.\/)?((?:img|fonts)\/(?:\$\{[^}]*\}|[\w.-])+\.(?:avif|png|jpg|svg|webp|woff2|mp4))/g)) {
      if (!m[1].includes('${')) add(m[1], '.', true);
      else {
        const like = new RegExp('^' + m[1].split(/\$\{[^}]*\}/).map(p => p.replace(/\./g, '\\.')).join('[\\w-]+') + '$');
        const hits = files.filter(f => like.test(f));
        assert.ok(hits.length, `${file} names ${m[1]} and no file fits`);
        hits.forEach(f => add(f, '.', true));
      }
    }
  }
  return found;
}

test('every local file that the pages, styles and scripts name exists', () => {
  for (const f of code) for (const { to } of refs(f))
    assert.ok(fs.existsSync(path.join(root, to)), `${f} names ${to}, which does not exist`);
});

const pictures = files.filter(f => /^img\/.*\.(avif|png|jpg|svg|webp|gif|mp4)$/.test(f));

test('every picture is listed in img/SOURCES.md, and nothing listed is gone', () => {
  const table = read('img/SOURCES.md').split('## Fonts')[0];
  const listed = new Set([...table.matchAll(/^\| ([^|]+) \|/gm)].flatMap(m => m[1].split(',').map(s => s.trim())).filter(n => /\.\w+$/.test(n)));
  for (const f of pictures) assert.ok(listed.has(path.basename(f)), `${f} has no row in img/SOURCES.md`);
  for (const n of listed) assert.ok(pictures.includes(path.join('img', n)), `img/SOURCES.md lists ${n}, which is not there`);
});

test('the old pictures on the page are the ones credited, and each is cleared', () => {
  const used = new Set(code.flatMap(f => refs(f)).filter(r => r.loaded).map(r => r.to.match(/^img\/(photo-[\w-]+)\./)?.[1]).filter(Boolean));
  const credited = new Set([...index.matchAll(/<li data-picture="([\w-]+)"/g)].map(m => m[1]));
  for (const n of used) assert.ok(credited.has(n), `${n} is on the page with no credit (see img/SOURCES.md)`);
  for (const n of credited) assert.ok(used.has(n), `${n} is credited but not on the page`);
});

test('version, address and size agree between site.json and the page', () => {
  const { version, url, size, bytes, sha256 } = site.release;
  assert.match(sha256, /^[0-9a-f]{64}$/);
  assert.equal(`${(bytes / 1e9).toFixed(2)} GB`, size, 'size in words does not fit the bytes');
  assert.ok(url.includes(`/v${version}/`) && url.includes(`-${version}-`), 'download address is for another version');
  for (const f of ['index.html', 'llms.txt']) {
    const s = read(f).replace(/<svg[\s\S]*?<\/svg>/g, ''); // drawings are full of numbers
    for (const m of s.matchAll(/\d+\.\d+\.\d+/g)) assert.ok([version, site.waiting.version].includes(m[0]), `${f} names version ${m[0]}`);
    const sizes = [size, site.rewriting.download, ...site.memory.map(r => r.download)];
    for (const m of s.matchAll(/\d+\.\d\d GB/g)) assert.ok(sizes.includes(m[0]), `${f} names size ${m[0]}`);
    for (const m of s.matchAll(/https:\/\/[^\s"')]+\/releases\/download\/[^\s"')]+/g)) assert.equal(m[0], url, `${f} has another download address`);
  }
  const downloads = tags(index, 'a').filter(t => /\sdata-download\b/.test(t));
  assert.ok(downloads.length >= 2, 'download buttons are missing');
  for (const t of downloads) assert.equal(attr(t, 'href'), url);
  assert.ok(visible(index).includes(`Download OpenCapture ${version}`));
  assert.ok(visible(index).includes(size));
});

test('every download button carries the GitHub mark', () => {
  const links = [...uncomment(index).matchAll(/<a\s[^>]*>[\s\S]*?<\/a>/g)].map(m => m[0]);
  const downloads = links.filter(a => /\sdata-download\b|data-cta="header_download"/.test(a.match(/<a[^>]*>/)[0]));
  assert.equal(downloads.length, 3);
  for (const a of downloads) assert.match(a, /<svg class="gh" aria-hidden="true"><use href="#gh"\/><\/svg>/, a);
  assert.match(index, /<symbol id="gh" viewBox="0 0 98 96">/);
});

test('the repository is linked in the hero, at the end and in the open section', () => {
  const block = id => uncomment(index).match(new RegExp(`<section id="${id}"[\\s\\S]*?</section>`))[0];
  for (const [id, cta] of [['catch', 'hero_github'], ['get', 'final_github'], ['open', 'open_github']]) {
    const link = tags(block(id), 'a').find(a => attr(a, 'data-cta') === cta);
    assert.equal(link && attr(link, 'href'), 'https://github.com/theopenstudio/OpenCapture', `${id} has no link to the code`);
  }
});

test('the memory numbers on the page are the ones in site.json', () => {
  const rows = [...index.match(/<table[\s\S]*?<\/table>/)[0].matchAll(/<th role="rowheader" scope="row">([^<]*)<\/th><td[^>]*>([^<]*)<\/td><td[^>]*><span class="gb" style="--gb:([\d.]+)"><span><i><\/i><\/span>([\d.]+) GB</g)];
  assert.deepEqual(rows.map(([, model, download, bar, said]) => {
    assert.equal(bar, said, `the strip for ${model} does not fit its number`);
    return { model: decode(model), download, peakGB: Number(said) };
  }), site.memory);
  const llms = read('llms.txt');
  for (const r of site.memory) assert.match(llms, new RegExp(`${r.model.replace(/\./g, '\\.')}.*${r.peakGB} GB`), `llms.txt and site.json differ for ${r.model}`);
  const words = visible(index).replace(/\s+/g, ' ');
  for (const n of [site.rewriting.download, `${site.rewriting.addsGB} GB`, `${site.waiting.memoryGB} GB`, `${site.waiting.activityMonitorGB} GB`, site.waiting.version]) assert.ok(words.includes(n), `the page does not say ${n}`);
});

const ld = () => JSON.parse(index.match(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/)[1])['@graph'];
const meta = name => attr(tags(index, 'meta').find(t => attr(t, 'name') === name || attr(t, 'property') === name) || '', 'content');

test('the head agrees with site.json', () => {
  const app = ld().find(n => n['@type'] === 'SoftwareApplication');
  assert.equal(app.softwareVersion, site.release.version);
  assert.equal(app.downloadUrl, site.release.url);
  assert.equal(app.fileSize, site.release.size);
  assert.equal(app.offers.price, 0);
  assert.equal(app.operatingSystem, 'macOS 15 or later');
  assert.equal(app.isAccessibleForFree, true);
  assert.match(app.memoryRequirements, /^10 GB of memory or more/);
  const code = ld().find(n => n['@type'] === 'SoftwareSourceCode');
  assert.equal(code.codeRepository, app.sameAs);
  assert.equal(code.targetProduct['@id'], app['@id']);
  for (const n of ['description', 'og:description', 'twitter:description']) assert.match(meta(n), /open source Mac app on GitHub/);
  assert.equal(meta('description'), app.description);
  assert.ok(!('aggregateRating' in app) && !('review' in app), 'no ratings');
  const home = site.address + '/';
  assert.equal(attr(tags(index, 'link').find(t => attr(t, 'rel') === 'canonical'), 'href'), home);
  assert.equal(meta('og:url'), home);
  for (const n of ['og:image', 'twitter:image']) {
    assert.ok(meta(n).startsWith(home), `${n} is not on this site`);
    const picture = meta(n).slice(home.length);
    assert.ok(fs.statSync(path.join(root, picture)).size < 600_000, `${picture} is too big`);
  }
  assert.equal(meta('twitter:card'), 'summary_large_image');
  assert.ok(meta('og:image:alt')?.length > 20);
  assert.equal(meta('count-key'), site.posthog.key);
  assert.equal(meta('count-host'), site.posthog.apiHost);
  assert.ok(read('robots.txt').includes(`Sitemap: ${home}sitemap.xml`));
  assert.ok(read('sitemap.xml').includes(`<loc>${home}</loc>`));
});

test('the questions in the JSON-LD are exactly the visible ones', () => {
  const shown = [...uncomment(index).matchAll(/<details(?![^>]*class="credits")[^>]*>\s*<summary>([\s\S]*?)<\/summary>([\s\S]*?)<\/details>/g)]
    .map(m => [text(m[1]), text(m[2])]);
  assert.ok(shown.length >= 3, 'no questions found');
  const told = ld().find(n => n['@type'] === 'FAQPage').mainEntity.map(q => [q.name, q.acceptedAnswer.text]);
  assert.deepEqual(told, shown);
});

test('no long dashes anywhere', () => {
  for (const f of files.filter(f => isText(f) && !f.startsWith('fonts') && !f.startsWith('tests')))
    assert.doesNotMatch(read(f), /[\u2013\u2014]|&[mn]dash;|&#821[12];|\\u201[34]/, `${f} has a long dash`);
  for (const f of ['index.html', '404.html']) assert.doesNotMatch(visible(read(f)), / --? /, `${f} uses a hyphen as a dash`);
});

test('no banned words or claims', () => {
  // two real titles may say "first"
  const fine = /The first time you open it|First flight/g;
  const claims = /\b(first|only app|seamless(ly)?|effortless(ly)?|revolutionary|NASA)\b/i;
  for (const f of ['index.html', '404.html', 'llms.txt', 'tools/share.html']) {
    const words = f.endsWith('.txt') ? read(f) : visible(read(f));
    assert.doesNotMatch(words.replace(fine, ''), claims, `${f} has a banned word`);
  }
  const others = /\b(Wispr|Superwhisper|MacWhisper|Whisper Flow|Loom|CleanShot|ChatGPT|OpenAI|Claude|Anthropic|Gemini|Slack|Gmail|Google|Microsoft|WhatsApp|Dropbox|Screen Studio|Raycast|Figma|Notion)\b/;
  for (const f of [...code, 'llms.txt', 'tools/share.html']) assert.doesNotMatch(read(f), others, `${f} names another product`);
});

test('one h1 and one main, every img has alt, every button and link has a name', () => {
  assert.equal(tags(uncomment(index), 'h1').length, 1);
  assert.equal(tags(uncomment(index), 'main').length, 1);
  for (const f of code) for (const t of tags(uncomment(read(f)), 'img')) assert.match(t, /\salt(=|\s|>)/, `${f}: ${t}`);
  for (const f of ['index.html', '404.html']) {
    for (const [whole, , open, inner] of uncomment(read(f)).matchAll(/<(a|button|summary)(\s[^>]*)?>([\s\S]*?)<\/\1>/g)) {
      const name = attr(open || '', 'aria-label') || text(inner) || tags(inner, 'img').map(t => attr(t, 'alt')).join('').trim();
      assert.ok(name, `${f}: no name for ${whole}`);
    }
  }
});

test('no personal paths or email addresses', () => {
  for (const f of files) {
    const s = fs.readFileSync(path.join(root, f), 'latin1');
    assert.doesNotMatch(s, /\/(Users|home)\/[a-z]|[A-Z]:\\Users\\/, `${f} has a personal path`);
    if (isText(f) && !f.startsWith('fonts')) assert.doesNotMatch(s, /[\w.+-]+@[\w-]+(\.[\w-]+)*\.[a-z]{2,}\b/i, `${f} has an email address`);
  }
});

test('the page stays light', () => {
  const load = new Set(['index.html']);
  for (const f of load) if (/\.(html|css|js)$/.test(f)) for (const r of refs(f)) if (r.loaded) load.add(r.to);
  let total = 0;
  for (const f of load) {
    if (f.endsWith('.mp4')) continue; // streams while it plays, see the test below
    const { size } = fs.statSync(path.join(root, f));
    assert.ok(size < 260_000, `${f} is ${size} bytes, over 260 KB`);
    total += size;
  }
  assert.ok(total < 1_800_000, `the page loads ${total} bytes, over 1.8 MB`);
});

test('the film starts by itself without sound, waits for the page, and stays small enough to stream', () => {
  const film = tags(index, 'video').find(t => attr(t, 'id') === 'film');
  for (const a of ['muted', 'playsinline', 'preload="none"', 'poster=']) assert.ok(film.includes(a), `the film has no ${a}`);
  assert.doesNotMatch(film, /\sautoplay/, 'js/scene-catch.js starts it, so people who ask for less motion are left in peace');
  assert.ok(attr(film, 'aria-label')?.length > 40);
  for (const k of ['play', 'sound']) assert.match(index, new RegExp(`<button[^>]*data-film="${k}"`), `no ${k} button`);
  const file = fs.readFileSync(path.join(root, attr(film, 'src')));
  assert.ok(file.length < 16_000_000, `the film is ${file.length} bytes, over 16 MB`);
  assert.ok(file.indexOf('moov') < file.indexOf('mdat'), 'the film cannot start before it is all there: use -movflags +faststart');
  const video = ld().find(n => n['@type'] === 'VideoObject');
  assert.equal(video.contentUrl, `${site.address}/${attr(film, 'src')}`);
  assert.ok(fs.existsSync(path.join(root, video.thumbnailUrl.slice(site.address.length + 1))));
});

// count.js, run against a small pretend browser.
function browse({ key = '', hostname = 'opencapture.example', protocol = 'https:' } = {}) {
  const log = { listeners: {}, scripts: [], sent: [], init: null, idle: [] };
  const on = (type, fn) => (log.listeners[type] ||= []).push(fn);
  const window = { addEventListener: on, requestIdleCallback: fn => log.idle.push(fn), scrollY: 0, innerHeight: 800,
    posthog: { init: (k, config) => { log.init = { k, config }; } } };
  const document = {
    readyState: 'complete', addEventListener: on,
    querySelector: s => ({ content: s.includes('count-key') ? key : '/ingest' }),
    createElement: () => ({}), head: { append: s => log.scripts.push(s) }, documentElement: { scrollHeight: 8000 },
  };
  vm.runInNewContext(read('js/count.js'), { window, document, location: { hostname, protocol }, setTimeout: fn => log.idle.push(fn) });
  log.ready = () => {
    log.scripts[0].onload();
    log.init.config.loaded({ capture: (name, props, options) => log.sent.push({ name, props: { ...props }, options: { ...options } }) });
  };
  log.fire = (type, event = {}) => (log.listeners[type] || []).forEach(fn => fn({ type, ...event }));
  log.window = window;
  return log;
}
const button = (data, label, href) => {
  const el = { dataset: data, textContent: label, getAttribute: () => href };
  return { target: { closest: () => el } };
};

test('count.js does nothing without a key, on this computer, or from a file', () => {
  for (const where of [{}, { key: 'k', hostname: 'localhost' }, { key: 'k', hostname: '127.0.0.1' }, { key: 'k', hostname: '', protocol: 'file:' }]) {
    const b = browse(where);
    assert.deepEqual([Object.keys(b.listeners), b.scripts, b.idle, b.init], [[], [], [], null], JSON.stringify(where));
  }
});

test('count.js loads after idle and sends the right events', () => {
  const b = browse({ key: 'phc_test' });
  assert.equal(b.scripts.length, 0, 'loaded before the page was idle');
  b.idle.forEach(fn => fn());
  assert.equal(b.scripts[0].src, '/ingest/static/array.js');
  b.window.scrollY = 1300; b.fire('scroll'); // before PostHog is there: kept
  b.ready();
  assert.equal(b.init.k, 'phc_test');
  const { loaded, ...config } = b.init.config;
  assert.deepEqual(JSON.parse(JSON.stringify(config)), {
    api_host: '/ingest', ui_host: site.posthog.uiHost, cookieless_mode: 'always', person_profiles: 'identified_only',
    capture_pageview: true, autocapture: false, disable_session_recording: true, capture_performance: { web_vitals: true },
  });
  b.fire('click', button({ cta: 'hero_download', download: '' }, '\n  Download for Mac ', site.release.url));
  b.fire('click', button({ cta: 'header_github' }, 'GitHub', 'https://github.com/theopenstudio/OpenCapture'));
  b.window.scrollY = 7200; b.fire('scroll'); b.fire('scroll');
  assert.deepEqual(b.sent.map(e => [e.name, e.props]), [
    ['scroll_depth', { depth: 25 }],
    ['cta_click', { cta_id: 'hero_download', cta_label: 'Download for Mac' }],
    ['download_click', { cta_id: 'hero_download', version: site.release.version }],
    ['cta_click', { cta_id: 'header_github', cta_label: 'GitHub' }],
    ['scroll_depth', { depth: 50 }], ['scroll_depth', { depth: 75 }], ['scroll_depth', { depth: 100 }],
  ]);
  for (const e of b.sent) assert.equal(e.options.transport, 'sendBeacon');
});
