// The drop is the pointer: it drags out an area, draws a ring and starts a film.
import { scene, push, clamp, lerp, part, smooth, out, slap } from './motion.js';
import { makePill } from './pill.js';

const root = document.getElementById('show');
const $ = s => root.querySelector(s);
const play = $('.play'), screen = $('.screen'), glass = $('.glass'), page = $('.page'), dim = $('.dim'), edge = $('.edge'), dims = $('.dims');
const ring = $('.ring'), line = $('.ring path'), badge = $('.badge'), picker = $('.picker'), rec = $('.rec'), white = $('.white'), face = $('.face');
const pillbox = $('.pillbox'), said = $('.said'), bang = $('.bang');
const pSnap = $('.p-snap'), pRing = $('.p-ring'), pFilm = $('.p-film');
const men = [...root.querySelectorAll('.men img')], shots = [...root.querySelectorAll('.shot')];

const pill = makePill($('.pill'));
pill.set('filming', { time: '0:00' });

// The area in points of the pictured screen (1512 x 945).
const X0 = 856, Y0 = 226, X1 = 1253, Y1 = 559;

// The line of the ring as a table, so no frame has to ask the path.
const STEPS = 240, len = line.getTotalLength();
const table = Array.from({ length: STEPS + 1 }, (_, i) => line.getPointAtLength(len * i / STEPS));

let k = 1, W = 0, from = [];
function sizes() {
  W = glass.clientWidth; k = W / 1512;
  // where each print starts: the area, the ring, the whole screen
  const at = [[1054, 392, 397], [759, 736, 500], [756, 472, 1512]];
  from = shots.map((el, i) => {
    const [x, y, w] = at[i];
    return {
      x: screen.offsetLeft + screen.clientLeft + x * k - el.offsetLeft - el.offsetWidth / 2,
      y: screen.offsetTop + screen.clientTop + y * k - el.offsetTop - el.offsetHeight / 2,
      s: w * k / el.offsetWidth,
    };
  });
}
new ResizeObserver(sizes).observe(play);

const pc = (v, of) => (v / of * 100).toFixed(2) + '%';
function holed(x, y, inner) { // a polygon with a hole: the whole box, then the area the other way round
  const l = pc(X0, 1512), t = pc(Y0, 945), r = pc(x, 1512), b = pc(y, 945);
  return inner
    ? `polygon(${l} ${t},${r} ${t},${r} ${b},${l} ${b},${l} ${t},calc(${l} + 2px) calc(${t} + 2px),calc(${l} + 2px) calc(${b} - 2px),calc(${r} - 2px) calc(${b} - 2px),calc(${r} - 2px) calc(${t} + 2px),calc(${l} + 2px) calc(${t} + 2px))`
    : `polygon(0 0,100% 0,100% 100%,0 100%,0 0,${l} ${t},${l} ${b},${r} ${b},${r} ${t},${l} ${t})`;
}

const move = (el, x, y) => { el.style.transform = `translate(${(x * k).toFixed(1)}px,${(y * k).toFixed(1)}px)`; };
const show = (el, v) => { el.style.opacity = v; };

let way = -1, drawn = '', second = -1;

scene('show', (p, { time, near }) => {
  if (!near) return;

  const w = p < .345 ? 0 : p < .665 ? 1 : 2;
  if (w !== way) root.dataset.way = way = w;

  // the man of this way lands with a slap
  const since = [1, part(p, .345, .375), part(p, .665, .695)][w];
  men.forEach((m, i) => {
    show(m, i === w ? 1 : 0);
    if (i !== w) return;
    const e = slap(since);
    m.style.transform = `rotate(${(1 - e) * -9}deg) scale(${lerp(1.16, 1, e)})`;
  });

  // a) snap
  const drag = smooth(part(p, .095, .215)), x = lerp(X0, X1, drag), y = lerp(Y0, Y1, drag);
  const dark = part(p, .04, .055) * (p < .232 ? 1 : 0);
  show(dim, dark * .48);
  show(picker, dark);
  const sel = p < .09 ? 0 : 1 - part(p, .3, .34);
  show(edge, sel); show(dims, p < .095 ? 0 : 1 - part(p, .25, .29));
  const key = drag.toFixed(3);
  if (key !== drawn) {
    drawn = key;
    edge.style.clipPath = holed(x, y, true);
    dim.style.clipPath = holed(x, y);
    dims.textContent = `${Math.round(397 * drag)} x ${Math.round(333 * drag)}`;
  }
  dims.style.transform = `translate(${((x - X1) * k).toFixed(1)}px,${((y - Y1) * k).toFixed(1)}px)`;
  move(pSnap, x, y);
  show(white, p < .232 ? 0 : (1 - part(p, .232, .275)) * .95);
  const pop = p < .232 ? 0 : 1 - part(p, .232, .29);
  show(bang, pop); bang.style.transform = `scale(${.6 + .6 * (1 - pop)}) rotate(${pop * 30}deg)`;

  // b) circle
  const t = smooth(part(p, .405, .56)), i = t * STEPS, a = table[Math.floor(i)], b = table[Math.ceil(i)];
  move(pRing, lerp(a.x, b.x, i % 1), lerp(a.y, b.y, i % 1));
  line.style.strokeDashoffset = (1 - t).toFixed(4);
  const gone = 1 - part(p, .655, .68);
  show(ring, t > 0 ? gone : 0);
  show(badge, p < .565 ? 0 : gone);
  badge.style.transform = `scale(${slap(part(p, .565, .59))})`;
  const talk = slap(part(p, .43, .46));
  show(said, p < .43 ? 0 : gone);
  said.style.transform = `translateY(${(1 - talk) * 24}px) rotate(${-5 - (1 - talk) * 8}deg) scale(${lerp(.7, 1, talk)})`;

  // c) film: a click, a red frame, the pill, then the face
  const click = Math.sin(part(p, .7, .725) * Math.PI);
  move(pFilm, lerp(790, 930, smooth(part(p, .73, .8))), lerp(560, 720, smooth(part(p, .73, .8))));
  if (click) { push.y += click * 9; push.x += click * 5; push.rot -= click * 14; }
  const filming = p >= .718 && p < .89;
  show(rec, filming ? 1 : 0);
  show(pillbox, filming ? 1 : 0);
  if (filming) {
    const s = Math.min(12, Math.floor(part(p, .725, .875) * 13));
    pill.set(p < .79 ? 'filming' : 'filmingface', s === second ? {} : { time: `0:${String(second = s).padStart(2, '0')}` });
    pill.wave(time, .7);
  }
  const bubble = slap(part(p, .79, .82));
  show(face, p < .79 ? 0 : 1);
  face.style.transform = `scale(${lerp(1.5, 1, bubble)}) rotate(${(1 - bubble) * 12}deg)`;
  const roll = part(p, .718, .89);

  // the prints come out of the screen and pile up at its corner
  [[.245, .315], [.592, .65], [.892, .945]].forEach(([a0, a1], n) => {
    const el = shots[n], q = part(p, a0, a1), f = from[n];
    show(el, p < a0 ? 0 : 1);
    if (!f) return;
    const e = slap(q), r = clamp(1 - out(q));
    el.style.transform = `translate(${(f.x * (1 - e)).toFixed(1)}px,${(f.y * (1 - e) - Math.sin(q * Math.PI) * 40).toFixed(1)}px) scale(${lerp(f.s, 1, out(q))}) rotate(${r * -10}deg)`;
  });
});
