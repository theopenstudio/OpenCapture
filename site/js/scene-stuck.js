// The things drop onto the heap, and then nothing moves any more.
import { scene, part, twos } from './motion.js';

const bits = [...document.querySelectorAll('#stuck .bit')];
const was = [];

scene('stuck', p => {
  bits.forEach((el, i) => {
    const start = .16 + i * .019;
    const k = twos(part(p, start, start + .07), 5);
    if (k === was[i]) return;
    was[i] = k;
    el.style.opacity = k ? 1 : 0;
    // it falls, and lands a little squashed
    const y = -(1 - Math.min(1, k / .8)) * (innerWidth < 800 ? 90 : 340), squash = k === .8 ? .05 : 0;
    // `translate` is applied before the paper's own tilt, so it falls straight down
    el.style.translate = k < 1 ? `0 ${y}px` : '';
    el.style.transform = k < 1 ? `rotate(${(1 - k) * (i % 2 ? 14 : -14)}deg) scale(${1 + squash}, ${1 - squash})` : '';
  });
});
