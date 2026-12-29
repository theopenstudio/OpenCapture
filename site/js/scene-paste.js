// The drop carries a small print of the lamp and sets a copy down in each window.
import { scene, measure, still, clamp, part } from './motion.js';

const section = document.getElementById('paste');
if (section && !still) {
  const spots = [...section.querySelectorAll('.spot')].map(el => ({ el, perch: el.querySelector('.perch'), from: 1 }));
  const carry = section.querySelector('.carry'), body = document.querySelector('#drop .drop-body');

  // The drop lands on a window when that window is well inside the screen, whatever the layout is.
  const place = () => {
    const vh = innerHeight, top = section.getBoundingClientRect().top, H = section.offsetHeight;
    for (const s of spots) {
      const r = s.perch.getBoundingClientRect(), y = r.top + r.height / 2 - top;
      s.from = clamp((y + vh * .28) / (H + vh));
      s.perch.dataset.from = s.from.toFixed(4);
      s.perch.dataset.to = clamp((y + vh * .56) / (H + vh)).toFixed(4);
    }
    measure();
  };
  place();
  new ResizeObserver(place).observe(section);
  addEventListener('resize', place);

  let shown = false, p = 0, near = false;
  // Runs after the drop has moved in this frame, and hangs the print just under it.
  const hang = () => {
    const m = near && body.style.transform.match(/translate3d\((-?[\d.]+)px,\s*(-?[\d.]+)px.*?scale\((-?[\d.]+)/);
    const last = spots[spots.length - 1].from, first = spots[0].from;
    const k = m ? part(p, first - .07, first - .03) * (1 - part(p, last - .012, last)) : 0;
    if (!k) { if (shown) carry.style.visibility = 'hidden'; shown = false; return; }
    const x = +m[1] + 100, y = +m[2] + 100, size = +m[3] * 200;
    const w = Math.max(64, size * 1.25), swing = Math.sin(p * 60) * 7;
    carry.style.transform = `translate3d(${x - w * .36}px,${y + size * .3}px,0) rotate(${swing}deg) scale(${w / 112 * k})`;
    if (!shown) carry.style.visibility = 'visible';
    shown = true;
  };

  scene('paste', (now, frame) => {
    p = now; near = frame.near;
    for (const s of spots) s.el.classList.toggle('set', p >= s.from - .004);
    queueMicrotask(hang);
  });
}
