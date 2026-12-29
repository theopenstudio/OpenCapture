// The old picture is found, and the drop pins it so it stays.
import { scene, still, part, smooth } from './motion.js';

const section = document.getElementById('keep');
if (section && !still) {
  const list = section.querySelector('.list'), track = section.querySelector('.track');
  scene('keep', p => {
    // The same steady scroll that a finger on a scroll bar would give.
    list.style.transform = `translateY(${(-76.777 * smooth(part(p, .12, .62))).toFixed(3)}%)`;
    track.style.transform = `translateY(${(100 * smooth(part(p, .12, .62))).toFixed(2)}%)`;
    section.classList.toggle('pinned', p >= .765);
  });
}
