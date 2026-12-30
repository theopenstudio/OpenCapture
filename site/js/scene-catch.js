// The hero. The film plays without sound while it is on screen; one button gives it its voice.
// On load the drop falls onto the corner of the film. Later it shies from the mouse.
import { scene, push, part, clamp, still } from './motion.js';

const section = document.getElementById('catch');
const film = section.querySelector('#film');
const perch = section.querySelector('.perch');
const play = section.querySelector('[data-film=play]'), sound = section.querySelector('[data-film=sound]');

// The film
let wanted = !still, near = false, told = 0;
film.muted = true;

const go = () => { if (wanted && near && !document.hidden) film.play().catch(() => {}); else film.pause(); };
new IntersectionObserver(([e]) => { near = e.intersectionRatio >= .25; go(); }, { threshold: [0, .25, .5] }).observe(film);
document.addEventListener('visibilitychange', go);

function label() {
  const on = !film.paused, loud = !film.muted;
  section.classList.toggle('playing', on);
  section.classList.toggle('loud', loud);
  play.setAttribute('aria-label', on ? 'Pause the film' : 'Play the film');
  play.title = on ? 'Pause' : 'Play';
  sound.querySelector('span').textContent = loud ? 'Sound off' : 'Play with sound';
  sound.title = loud ? 'Turn the sound off' : 'Play it from the start, with sound';
}
for (const type of ['play', 'pause', 'volumechange']) film.addEventListener(type, label);

const toggle = () => { wanted = film.paused; near = true; go(); };
play.addEventListener('click', toggle);
film.addEventListener('click', toggle);
sound.addEventListener('click', () => {
  if (film.muted) { film.muted = false; film.currentTime = 0; told = 0; wanted = near = true; go(); }
  else film.muted = true;
});
// at the end it goes round again, in silence
film.addEventListener('ended', () => { film.muted = true; film.currentTime = 0; go(); });
film.addEventListener('timeupdate', () => {
  const seen = film.currentTime / film.duration * 100;
  while (told < 100 && seen >= Math.min(told + 25, 99)) {
    told += 25;
    document.dispatchEvent(new CustomEvent('film', { detail: { percent: told, sound: !film.muted } }));
  }
});
label();

// The drop
const START = .5, FALL = .3; // seconds
let home = { x: 0, y: 0 }, size = 0, t0 = null, stale = true;
const mouse = { x: -999, y: -999 }, ease = { x: 0, y: 0 };

function measure() {
  stale = false;
  size = perch.offsetWidth;
  const r = perch.getBoundingClientRect();
  home = { x: r.left + r.width / 2, y: r.top + scrollY + r.height / 2 };
}
const again = () => { stale = true; };
addEventListener('resize', again);
new ResizeObserver(again).observe(section);

if (matchMedia('(hover: hover) and (pointer: fine)').matches)
  addEventListener('pointermove', e => { mouse.x = e.clientX; mouse.y = e.clientY; }, { passive: true });

scene('catch', (p, { time, dt }) => {
  if (stale) measure();
  if (t0 === null) t0 = time;
  const k = scrollY > 4 ? 1 : clamp((time - t0 - START) / FALL);
  push.y -= (1 - k * k) * (home.y + size) * (1 - part(p, .5, .55));

  const dx = home.x - mouse.x, dy = home.y - scrollY - mouse.y, d = Math.hypot(dx, dy) || 1;
  const shy = 1 - part(d, size * .4, size * 1.6), f = 1 - Math.exp(-dt * 8), here = 1 - part(p, .62, .66);
  ease.x += (dx / d * shy * 18 - ease.x) * f; ease.y += (dy / d * shy * 18 - ease.y) * f;
  push.x += ease.x * here; push.y += ease.y * here;
});
