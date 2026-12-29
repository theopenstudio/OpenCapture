// The drop falls into the pill, the man talks, his words fly into it and come out typed.
import { scene, part, lerp, slap, twos } from './motion.js';
import { makePill } from './pill.js';

const section = document.getElementById('say');
const play = section.querySelector('.play');
const man = play.querySelector('.shout');
const box = play.querySelector('.pillbox');
const pill = makePill(box.querySelector('.pill'));
const field = play.querySelector('.field');
const scraps = [...play.querySelectorAll('.scrap')];

let stale = true, from, via, to, half, shown = '';
const again = () => { stale = true; };
addEventListener('resize', again);
new ResizeObserver(again).observe(play);

function measure() {
  stale = false;
  // the man's mouth, the pill's wave, and a point high between them
  from = { x: man.offsetLeft + man.offsetWidth * .82, y: man.offsetTop + man.offsetHeight * .11 };
  to = { x: box.offsetLeft + box.offsetWidth * .36, y: box.offsetTop + box.offsetHeight * .5 };
  via = { x: lerp(from.x, to.x, 1.05), y: from.y - innerHeight * .02 };
  half = { x: scraps[0].offsetWidth / 2, y: scraps[0].offsetHeight / 2 };
}

scene('say', (p, { time, near }) => {
  if (!near) return;
  if (stale) measure();
  const state = p < .14 ? 'resting' : p < .58 ? 'listening' : p < .66 ? 'transcribing' : p < .8 ? 'pasted' : 'resting';
  pill.set(state, { time: '0:0' + Math.min(4, Math.floor(part(p, .14, .55) * 5)) });
  pill.wave(time, p < .56 ? .75 : .1);

  // the pill squashes as the drop falls in, and pops each time it changes
  const hit = Math.sin(Math.PI * part(p, .098, .14));
  const since = state === 'listening' ? part(p, .14, .175) : state === 'transcribing' ? part(p, .58, .605) : state === 'pasted' ? part(p, .66, .685) : 1;
  const pop = .72 + .28 * slap(since);
  const now = `scale(${(pop * (1 + hit * .2)).toFixed(3)}, ${(pop * (1 - hit * .24)).toFixed(3)})`;
  if (now !== shown) pill.el.style.transform = shown = now;

  field.classList.toggle('full', p >= .66);
  const talking = p > .15 && p < .54;
  man.style.transform = talking ? `rotate(${Math.floor(time * 6) % 2 ? .9 : 0}deg)` : '';

  scraps.forEach((el, i) => {
    const start = .152 + i * .052, k = part(p, start, start + .145);
    if (k <= 0 || k >= 1) { el.style.opacity = 0; return; }
    const u = twos(k, 22), v = 1 - u;
    const x = v * v * from.x + 2 * v * u * via.x + u * u * to.x;
    const y = v * v * from.y + 2 * v * u * (via.y + (i % 2) * 44) + u * u * to.y;
    const size = Math.min(1, .6 + u * 2) * (1 - .65 * part(u, .65, 1));
    const turn = (i % 2 ? 9 : -9) * (1 - u) + Math.sin(time * 3 + i) * 3;
    el.style.opacity = 1;
    el.style.transform = `translate(${x - half.x}px, ${y - half.y}px) rotate(${turn.toFixed(1)}deg) scale(${size.toFixed(3)})`;
  });
});
