// The hero. On load the drop hops from head to head and lands in the hands of the man of today.
// Later it shies from the mouse, and the photographs shift a little.
import { scene, push, part, clamp } from './motion.js';

const section = document.getElementById('catch');
const parade = section.querySelector('.parade');
const perch = parade.querySelector('.perch');
const olds = [...parade.querySelectorAll('.old')];
// where the top of each head is inside its picture
const HEADS = { cave1: [.43, .02], scribe3: [.43, .02], monk1: [.56, .03], printer: [.22, .04], typist: [.44, .04], eighties: [.41, .02] };
const men = Object.keys(HEADS).map(n => ({ el: parade.querySelector('.m-' + n), at: HEADS[n] }));

const START = .95, FALL = .25, HOP = .17; // seconds
let stops = [], home = { x: 0, y: 0 }, origin = { x: 0, y: 0 }, size = 0;
let t0 = null, done = false, nod = null, landed = -1, stale = true;
const mouse = { x: -999, y: -999, fx: 0, fy: 0 }, ease = { x: 0, y: 0, px: 0, py: 0 };

function measure() {
  stale = false;
  size = perch.offsetWidth;
  home = { x: perch.offsetLeft + size / 2, y: perch.offsetTop + size / 2 };
  const r = parade.getBoundingClientRect();
  origin = { x: r.left, y: r.top + scrollY };
  stops = men.filter(m => m.el.offsetWidth).map(m => ({
    el: m.el, x: m.el.offsetLeft + m.at[0] * m.el.offsetWidth, y: m.el.offsetTop + m.at[1] * m.el.offsetHeight - size * .36,
  }));
  if (stops[0]) stops.unshift({ x: stops[0].x - 60, y: -origin.y - 120 });
  stops.push(home);
}
const again = () => { stale = true; };
addEventListener('resize', again);
new ResizeObserver(again).observe(parade);
for (const img of parade.querySelectorAll('.man')) img.addEventListener('load', again);

if (matchMedia('(hover: hover) and (pointer: fine)').matches) addEventListener('pointermove', e => {
  mouse.x = e.clientX; mouse.y = e.clientY;
  mouse.fx = e.clientX / innerWidth - .5; mouse.fy = e.clientY / innerHeight - .5;
}, { passive: true });

function finish() {
  done = true;
  section.classList.add('done');
  perch.style.transform = '';
  if (nod) nod.style.translate = '';
}

scene('catch', (p, { time, dt }) => {
  if (stale) measure();
  if (t0 === null) t0 = time;
  const t = time - t0;
  if (!done && (scrollY > 4 || t > START + FALL + HOP * (stops.length - 2) + .3)) {
    if (scrollY > 4) finish();
    else { done = true; perch.style.transform = ''; if (nod) nod.style.translate = ''; }
  }

  let x = home.x, y = home.y;
  if (!done && stops.length > 2) {
    const u = t - START;
    const i = u < FALL ? 0 : Math.min(stops.length - 2, 1 + Math.floor((u - FALL) / HOP));
    const k = i === 0 ? clamp(u / FALL) : clamp((u - FALL - (i - 1) * HOP) / HOP);
    const a = stops[i], b = stops[i + 1] || home;
    const last = i === stops.length - 2;
    x = a.x + (b.x - a.x) * k;
    y = i === 0 ? a.y + (b.y - a.y) * k * k : a.y + (b.y - a.y) * k - 4 * k * (1 - k) * (last ? 110 : 34);
    if (i > 0) push.rot += Math.sin(k * Math.PI) * 14;
    if (i !== landed) { // the head it lands on gives a little
      if (nod) nod.style.translate = '';
      nod = stops[i].el || null; landed = i;
    }
    if (nod) nod.style.translate = k < .5 ? `0 ${(1 - k * 2) * 9}px` : '';
    perch.style.transform = `translate(${x - home.x}px, ${y - home.y}px)`;
  }

  const f = 1 - Math.exp(-dt * 8);
  if (done) {
    const dx = origin.x + home.x - mouse.x, dy = origin.y - scrollY + home.y - mouse.y, d = Math.hypot(dx, dy) || 1;
    const k = 1 - part(d, size * .4, size * 1.6);
    ease.x += (dx / d * k * 18 - ease.x) * f; ease.y += (dy / d * k * 18 - ease.y) * f;
    push.x += ease.x * (1 - part(p, .62, .66)); push.y += ease.y * (1 - part(p, .62, .66));
  }
  if (Math.abs(mouse.fx - ease.px) + Math.abs(mouse.fy - ease.py) > .001) {
    ease.px += (mouse.fx - ease.px) * f; ease.py += (mouse.fy - ease.py) * f;
    olds.forEach((el, i) => {
      const depth = 6 + (i * 5 % 8) * 2.4;
      el.style.translate = `${(-ease.px * depth).toFixed(1)}px ${(-ease.py * depth * .7).toFixed(1)}px`;
    });
  }
});
