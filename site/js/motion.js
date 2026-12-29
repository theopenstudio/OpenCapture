// The scroll engine and the drop.
//
// A section with data-scene="pin" has a sticky stage: progress goes 0 to 1 while it is stuck.
// A section with data-scene="flow" scrolls by: progress goes 0 to 1 from entering to leaving the window.
// A perch is a place where the drop sits: <span class="perch" data-from=".1" data-to=".4">. Between two
// perches it hops. Without motion every perch simply shows its own picture of the drop.

export const still = matchMedia('(prefers-reduced-motion: reduce)').matches || new URLSearchParams(location.search).has('still');
export const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
export const lerp = (a, b, t) => a + (b - a) * t;
/** Progress of v between a and b, 0 to 1. */
export const part = (v, a, b) => clamp((v - a) / (b - a));
export const smooth = t => t * t * (3 - 2 * t);
export const out = t => 1 - (1 - t) ** 3;
/** Paper lands with a small overshoot. */
export const slap = t => t <= 0 ? 0 : t >= 1 ? 1 : 1 + 2.4 * (t - 1) ** 3 + 1.4 * (t - 1) ** 2;
/** Moves in steps, like paper moved by hand. */
export const twos = (t, n = 12) => Math.floor(t * n + 1e-6) / n;

const scenes = new Map();
const keys = [];
let vh = innerHeight, sy = scrollY, last = 0, at = -1, squash = 0, squashV = 0, seen = 0;

/** What a scene may add to the drop for this frame: a push in px, a turn in degrees. */
export const push = { x: 0, y: 0, rot: 0 };

/** fn(progress, {time, dt, section, near}) runs every frame while the section is near the window. */
export function scene(id, fn) {
  const s = scenes.get(id);
  if (s) s.fns.push(fn);
}

const num = (el, name, or) => el.dataset[name] === undefined ? or : parseFloat(el.dataset[name]);

for (const el of document.querySelectorAll('[data-scene]'))
  scenes.set(el.id, { el, pin: el.dataset.scene === 'pin', fns: [], p: 0, a: 0, b: 1 });

export function measure() {
  vh = innerHeight;
  for (const s of scenes.values()) {
    const top = s.el.getBoundingClientRect().top + scrollY, h = s.el.offsetHeight;
    s.a = s.pin ? top : top - vh;
    s.b = s.pin ? Math.max(top + h - vh, top + 1) : top + h;
  }
  keys.length = 0;
  for (const el of document.querySelectorAll('.perch[data-from]')) {
    if (!el.offsetWidth) continue; // not shown at this width
    const s = scenes.get(el.closest('[data-scene]').id), from = num(el, 'from'), to = num(el, 'to', from);
    keys.push({
      el, y0: lerp(s.a, s.b, from), y1: lerp(s.a, s.b, to), arc: num(el, 'arc', 90), rot: num(el, 'rot', 0),
      tip: 'tip' in el.dataset, hide: 'hide' in el.dataset, bob: num(el, 'bob', 0), lift: num(el, 'lift', .15),
    });
  }
  keys.sort((a, b) => a.y0 - b.y0);
}

// Where the pointed corner is inside the picture of the drop, from its middle, in parts of its width.
const TIP = -.436;

function pose(k) {
  const r = k.el.getBoundingClientRect(), size = k.el.offsetWidth, q = k.rot * Math.PI / 180;
  let x = r.left + r.width / 2, y = r.top + r.height / 2;
  if (k.tip) { // the corner of the drop points at the top left corner of the perch
    const c = Math.cos(q), n = Math.sin(q);
    x = r.left - (TIP * c - TIP * n) * size;
    y = r.top - (TIP * n + TIP * c) * size;
  }
  return { x, y, size, rot: k.rot, op: k.hide ? 0 : 1, lift: k.lift, bob: k.bob };
}

const drop = document.getElementById('drop'), body = drop?.querySelector('.drop-body'), shade = drop?.querySelector('.drop-shade');

function moveDrop(dt, time) {
  if (!keys.length) return;
  let i = 0;
  while (i < keys.length - 1 && keys[i + 1].y0 <= sy) i++;
  const k = keys[i], n = keys[i + 1];
  let d, landed = i;
  if (sy <= k.y1 || !n) d = pose(k);
  else {
    const t = clamp((sy - k.y1) / Math.max(1, n.y0 - k.y1)), a = pose(k), b = pose(n), e = smooth(t), up = 4 * t * (1 - t);
    // Disappearing into something happens at the very end of the way, coming out at the very start.
    const op = a.op === b.op ? a.op : a.op ? 1 - part(t, .86, 1) : part(t, 0, .14);
    d = { x: lerp(a.x, b.x, e), y: lerp(a.y, b.y, e) - up * n.arc, size: lerp(a.size, b.size, e), rot: lerp(a.rot, b.rot, e), op, lift: lerp(a.lift, b.lift, e) + up * .8, bob: lerp(a.bob, b.bob, e) };
    // On its way it stays inside the window, so it never gets lost.
    const m = d.size * .5 + 12, inside = clamp(d.y, m + 60, vh - m);
    d.y = lerp(d.y, inside, clamp(up * 2));
    landed = -1;
  }
  if (landed !== at) { if (landed >= 0 && seen) squashV += 7; at = landed; }
  squashV += (-squash * 210 - squashV * 13) * dt; squash += squashV * dt; seen++;
  const bob = Math.sin(time * 2.1) * d.bob, s = d.size / 200;
  const x = d.x + push.x, y = d.y + push.y + bob, rot = d.rot + push.rot + Math.sin(time * 1.7) * d.bob * .25;
  body.style.transform = `translate3d(${x - 100}px,${y - 100}px,0) rotate(${rot}deg) scale(${s * (1 + squash)},${s * (1 - squash)})`;
  shade.style.transform = `translate3d(${x - 100 + d.lift * 26}px,${y - 100 + d.lift * 40 + 4}px,0) rotate(${rot}deg) scale(${s * (1 + squash)},${s * (1 - squash)})`;
  body.style.opacity = d.op; shade.style.opacity = d.op * (.55 - d.lift * .25);
}

function frame(ms) {
  const time = ms / 1000, dt = Math.min(.05, time - last || .016); last = time;
  const goal = scrollY, gap = goal - sy;
  sy = Math.abs(gap) < .3 || Math.abs(gap) > vh * 2.5 ? goal : sy + gap * (1 - Math.exp(-dt * 13));
  push.x = push.y = push.rot = 0;
  for (const s of scenes.values()) {
    const near = sy > s.a - vh * 1.5 && sy < s.b + vh * 1.5;
    s.p = clamp((sy - s.a) / (s.b - s.a));
    if (!near && s.far) continue;
    s.far = !near;
    s.el.style.setProperty('--p', s.p.toFixed(4));
    for (const f of s.fns) f(s.p, { time, dt, section: s.el, near });
  }
  moveDrop(dt, time);
  requestAnimationFrame(frame);
}

/** Starts once every scene has added its part. */
export function start() {
  if (still) return;
  measure();
  new ResizeObserver(measure).observe(document.body);
  addEventListener('resize', measure);
  document.fonts?.ready.then(measure);
  requestAnimationFrame(t => { sy = scrollY; frame(t); drop.hidden = false; });
}
