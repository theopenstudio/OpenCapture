// What happens when you talk: the drop hops from piece to piece, and the pill in step 2 listens.
import { scene, measure, still, clamp } from './motion.js';
import { makePill } from './pill.js';

const section = document.getElementById('open');
if (section && !still) {
  const pill = makePill(section.querySelector('.pill'));
  const perches = [...section.querySelectorAll('.perch')];

  // The drop rides each place until the next one is well inside the window, then hops there.
  const place = () => {
    const vh = innerHeight, top = section.getBoundingClientRect().top, H = section.offsetHeight;
    const shown = perches.filter(el => el.offsetWidth)
      .map(el => { const r = el.getBoundingClientRect(); return { el, x: r.left, y: r.top + r.height / 2 - top }; })
      .sort((a, b) => Math.abs(a.y - b.y) < 80 ? a.x - b.x : a.y - b.y);
    const hop = vh * .09 / (H + vh);
    let row = 0, last = -Infinity, before = 0;
    for (const s of shown) {
      // places side by side are taken one after another, left to right
      row = Math.abs(s.y - last) < 80 ? row + 1 : 0;
      last = s.y;
      before = s.from = Math.max(clamp((s.y + vh * (.24 + row * .12)) / (H + vh)), before + hop * 1.6);
    }
    shown.forEach((s, i) => {
      s.el.dataset.from = s.from.toFixed(4);
      s.el.dataset.to = (i + 1 < shown.length ? shown[i + 1].from - hop : s.from + hop).toFixed(4);
    });
    measure();
  };
  place();
  new ResizeObserver(place).observe(section);
  addEventListener('resize', place);

  scene('open', (p, { time, near }) => { if (near) pill.wave(time); });
}
