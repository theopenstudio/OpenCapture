// The drop lands in the icon. And the button that sends this page to a Mac, which works without motion too.
import { scene, measure, still, clamp } from './motion.js';

for (const button of document.querySelectorAll('[data-share]')) {
  const label = button.textContent;
  let timer;
  button.addEventListener('click', async () => {
    const page = { title: document.title, url: location.href.split('#')[0] };
    if (navigator.share) {
      try { await navigator.share(page); return; } catch (error) { if (error.name === 'AbortError') return; }
    }
    try { await navigator.clipboard.writeText(page.url); button.textContent = 'Link copied'; } catch { button.textContent = 'Copy the address above'; }
    clearTimeout(timer);
    timer = setTimeout(() => { button.textContent = label; }, 2000);
  });
}

const section = document.getElementById('get');
if (section && !still) {
  const finale = section.querySelector('.finale'), perch = section.querySelector('.perch');
  let from = 1;
  // It lands when the end of the page nearly fills the window.
  const place = () => {
    const vh = innerHeight, H = section.offsetHeight;
    const y = finale.getBoundingClientRect().top - section.getBoundingClientRect().top;
    from = clamp((y + vh * .86) / (H + vh));
    perch.dataset.from = from.toFixed(4);
    measure();
  };
  place();
  new ResizeObserver(place).observe(section);
  addEventListener('resize', place);
  scene('get', p => section.classList.toggle('caught', p >= from - .001));
}
