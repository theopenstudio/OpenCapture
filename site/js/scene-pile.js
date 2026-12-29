// Everything caught falls onto one pile. The pile can be leafed through: the top one goes to the back.
import { scene, measure, still, push, clamp, part, slap } from './motion.js';

const root = document.getElementById('pile');
const pile = root.querySelector('.pile'), box = root.querySelector('.heapbox'), button = root.querySelector('.button'), live = root.querySelector('[aria-live]');
const perch = pile.querySelector('.perch');
const leaves = [...box.querySelectorAll('.leaf')];
const heading = root.querySelector('h2'), strips = [...heading.children];
const order = [...leaves]; // bottom first, the last one is on top
let flying = null, hop = 0, settle = () => {};

function stack() {
  order.forEach((el, i) => { el.style.zIndex = i + 1; el.toggleAttribute('data-top', i === order.length - 1); });
}

/** The top one leaves sideways and slides in under the others. */
function toBack(side = 1, from = '') {
  flying?.finish();
  settle(); // a second click must not wait for the first
  const top = order[order.length - 1], card = top.firstElementChild;
  const commit = () => {
    order.pop(); order.unshift(top); stack();
    live.textContent = 'On top now: ' + order[order.length - 1].dataset.name;
  };
  hop = 1;
  if (still || !card.animate) { card.style.transform = ''; commit(); return; }
  const away = `translate(${side * 108}%, -6%) rotate(${side * 14}deg)`;
  const leave = card.animate([{ transform: from || 'none' }, { transform: away }], { duration: 120, easing: 'cubic-bezier(.4,0,1,1)', fill: 'forwards' });
  card.style.transform = '';
  let done = false;
  settle = () => {
    if (done) return;
    done = true;
    leave.cancel();
    commit();
    flying = card.animate([{ transform: away }, { transform: 'none' }], { duration: 140, easing: 'cubic-bezier(.2,.8,.3,1)' });
  };
  flying = leave;
  leave.onfinish = settle;
}

button.hidden = false;
button.addEventListener('click', () => toBack());

let start = null, dx = 0;
box.addEventListener('pointerdown', e => {
  const card = e.target.closest('.leaf[data-top] .card');
  if (!card || e.button) return;
  flying?.finish();
  start = { x: e.clientX, card, id: e.pointerId };
  dx = 0;
  card.setPointerCapture(e.pointerId);
});
box.addEventListener('pointermove', e => {
  if (!start || e.pointerId !== start.id) return;
  dx = e.clientX - start.x;
  start.card.style.transform = `translateX(${dx}px) rotate(${dx / 20}deg)`;
});
const release = e => {
  if (!start || e.pointerId !== start.id) return;
  const { card } = start, from = card.style.transform;
  start = null;
  if (e.type === 'pointerup' && (Math.abs(dx) < 6 || Math.abs(dx) > 50)) toBack(dx < 0 ? -1 : 1, from);
  else card.style.transform = '';
};
box.addEventListener('pointerup', release);
box.addEventListener('pointercancel', release);
stack();

// The fall runs while the middle of the pile crosses the window, wherever the layout puts it.
let first = .18, step = .03, land = .5, fall = 100, words = .2;
function sizes() {
  const vh = innerHeight, H = root.offsetHeight;
  const mid = pile.getBoundingClientRect().top - root.getBoundingClientRect().top + pile.offsetHeight / 2;
  const at = y => clamp((vh + mid - y * vh) / (H + vh)); // progress at which the middle is at y of the window
  const top = heading.getBoundingClientRect().top - root.getBoundingClientRect().top;
  // the drop lands, with the last line, while the heading is still under the header (phones: words sit above the pile)
  land = Math.min(at(.6), clamp((vh + top - Math.max(96, vh * .12)) / (H + vh)));
  const last = land - .02;
  first = Math.min(at(.95), last - .16);
  step = (last - first) / (leaves.length + 1);
  // the first line lands as soon as the heading is well inside the window
  words = Math.min(first, clamp((vh + top - .86 * vh) / (H + vh)));
  fall = Math.min(110, vh * .12);
  if (perch.dataset.from !== land.toFixed(3)) {
    perch.dataset.from = land.toFixed(3);
    perch.dataset.to = Math.min(.96, land + .12).toFixed(3);
    measure();
  }
}
if (!still) {
  new ResizeObserver(sizes).observe(root);
  addEventListener('resize', sizes);
}

const shown = leaves.map(() => -1), said = strips.map(() => -1);
scene('pile', (p, { dt, near }) => {
  if (!near) return;
  leaves.forEach((el, i) => {
    const t = part(p, first + i * step, first + (i + 2) * step);
    if (t === shown[i]) return;
    shown[i] = t;
    const e = slap(t), turn = (i % 2 ? 1 : -1) * 16 * (1 - e);
    el.style.opacity = t > 0 ? 1 : 0;
    el.style.transform = t < 1 ? `translateY(${(-(1 - e) * fall).toFixed(1)}px) rotate(${turn.toFixed(2)}deg) scale(${(1 + (1 - e) * .22).toFixed(3)})` : '';
  });
  // three lines slap down while things fall, the last one with the drop
  strips.forEach((el, i) => {
    const a = i < 3 ? words + (land - words) * i / 3.4 : land - .028;
    const t = part(p, a, a + .035);
    if (t === said[i]) return;
    said[i] = t;
    const e = slap(t);
    el.style.opacity = t > 0 ? 1 : 0;
    el.style.transform = t < 1 ? `rotate(${((i % 2 ? 9 : -9) * (1 - e)).toFixed(2)}deg) scale(${(1 + (1 - e) * .35).toFixed(3)})` : '';
  });
  // the pile gives way under the drop, and the drop hops when a card leaves
  const give = Math.sin(part(p, land - .004, land + .05) * Math.PI);
  box.style.transform = give ? `scale(${1 + give * .015},${1 - give * .035})` : '';
  perch.style.transform = give ? `translateY(${(give * 14).toFixed(1)}px)` : '';
  if (hop > 0) {
    hop = Math.max(0, hop - dt * 3.2);
    const here = part(p, land, land + .02) * (1 - part(p, land + .11, land + .13));
    push.y -= Math.sin(hop * Math.PI) * 34 * here;
    push.rot += Math.sin(hop * Math.PI * 2) * 10 * here;
  }
});
