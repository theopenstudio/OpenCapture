// The app's recording pill, drawn in SVG. One replaceable part: looks are in css/pill.css,
// shapes and states are here. Units are the app's points (10 points = 1em of the element).
//
//   const pill = makePill(el, { scale: 2 });   // scale sets el's font-size (1 = real size)
//   pill.set('listening', { time: '0:03' });    // resting listening handsfree transcribing pasted filming filmingface
//   pill.wave(seconds, loud);                   // every frame: moves the bars (loud 0..1), turns the spinner

/** width, height of each state in points */
export const SIZES = {
  resting: [44, 20], listening: [202, 42], handsfree: [286.7, 42], transcribing: [162, 42],
  pasted: [91, 36], filming: [286.7, 42], filmingface: [313, 42],
};

const g = (x, y, body, cls = 'pill-line') => `<g class="${cls}" transform="translate(${x} ${y})">${body}</g>`;
const path = (d, cls = '') => `<path${cls && ` class="${cls}"`} d="${d}"/>`;

// Icons, each drawn around 0,0. The mouth and the drop mark are the app's own shapes.
const ICONS = {
  speech: (x, y) => `<g class="pill-line pill-mouth" transform="translate(${x - 8.5} ${y - 8.4}) scale(.85)">${path('M2.5 13.4C4.6 11.5 6.5 10.5 8 10.5C8.8 10.5 9.4 10.8 10 11.2C10.6 10.8 11.2 10.5 12 10.5C13.5 10.5 15.4 11.5 17.5 13.4C15.4 16.6 12.8 18.2 10 18.2C7.2 18.2 4.6 16.6 2.5 13.4ZM5 13.4C6.8 12.6 13.2 12.6 15 13.4C13.2 16.6 6.8 16.6 5 13.4ZM7.5 7.4Q10 5.3 12.5 7.4M5.3 4.5Q10 .8 14.7 4.5')}</g>`,
  video: (x, y) => g(x, y, path('M-7.1-2.6a2.3 2.3 0 0 1 2.3-2.3h6a2.3 2.3 0 0 1 2.3 2.3v5.2a2.3 2.3 0 0 1-2.3 2.3h-6a2.3 2.3 0 0 1-2.3-2.3ZM3.8-1.6 7.1-4v8L3.8 1.6')),
  face: (x, y) => g(x, y, '<circle r="6"/><circle class="pill-fill" cy="-1.7" r="2.2"/>' + path('M-3.9 4.3C-3 2.2-1.4 1.6 0 1.6S3 2.2 3.9 4.3C1.6 6.2-1.6 6.2-3.9 4.3Z', 'pill-fill')),
  wand: (x, y) => g(x, y, path('M-2.6-2.6 6 6') + path('M3-6.6q.3 2.3 2.6 2.6-2.3.3-2.6 2.6-.3-2.3-2.6-2.6 2.3-.3 2.6-2.6ZM-4.600.200q.2 1.7 1.900 1.900-1.700.2-1.900 1.900-.2-1.700-1.900-1.900 1.700-.2 1.900-1.900ZM-2.200 3.800q.1 1.300 1.400 1.400-1.3.1-1.4 1.4-.1-1.300-1.400-1.400 1.300-.1 1.400-1.400Z', 'pill-fill')),
  camera: (x, y) => g(x, y, path('M-7-2.800a1.8 1.800 0 0 1 1.800-1.800h2l1.2-1.700h4l1.200 1.700h2a1.8 1.8 0 0 1 1.800 1.800v6.600a1.8 1.800 0 0 1-1.800 1.800H-5.2A1.800 1.800 0 0 1-7 3.800Z') + '<circle cy=".6" r="2.700"/><circle class="pill-fill" cx="4.6" cy="-2.400" r=".8"/>'),
  pause: (x, y) => g(x, y, '<rect x="-4" y="-5.5" width="3" height="11" rx=".6"/><rect x="1" y="-5.5" width="3" height="11" rx=".6"/>', 'pill-fill'),
  cross: (x, y) => g(x, y, path('M-4.500-4.500 4.500 4.500M4.500-4.500-4.500 4.500')),
  check: (x, y) => g(x, y, path('M-5.200 1.300-1.600 5 5.200-5.200')),
  spinner: (x, y) => g(x, y, '<g class="pill-spin">' + [0, 1, 2, 3, 4, 5, 6, 7].map(i => `<path d="M0-3.200V-5.800" transform="rotate(${i * 45})" opacity="${(.12 + i * .09).toFixed(2)}"/>`).join('') + '</g>'),
};

const text = (x, y, len, words, cls) => `<text class="${cls}" x="${x}" y="${y}" textLength="${len}" lengthAdjust="spacingAndGlyphs">${words}</text>`;
const HEIGHTS = [5.3, 13, 18, 11, 20, 14, 12, 14, 11, 15, 17, 13, 18, 14.6, 12];
const bars = x => '<g class="pill-wave">' + HEIGHTS.map((h, i) => {
  const at = (x + i * 4.7).toFixed(1), half = (h - 2.4) / 2;
  return `<line x1="${at}" x2="${at}" y1="${(21 - half).toFixed(1)}" y2="${(21 + half).toFixed(1)}"/>`;
}).join('') + '</g>';

/** The capsule, with the soft corners of the app. */
const shell = (w, h) => {
  const a = .5, b = h - .5, c = w - .5, m = h / 2, k = h * .62, j = h * .19;
  return `<path class="pill-shell" d="M${a} ${m}C${a} ${j} ${j + 1} ${a} ${k} ${a}H${w - k}C${w - j - 1} ${a} ${c} ${j} ${c} ${m}C${c} ${h - j} ${w - j - 1} ${b} ${w - k} ${b}H${k}C${j + 1} ${b} ${a} ${h - j} ${a} ${m}Z"/>`;
};

const recording = (time, face, film) => {
  const d = face ? 26.3 : 0;
  return ICONS[film ? 'video' : 'speech'](23.5, 21) + (face ? ICONS.face(49.8, 21) : '') + bars(45 + d) + text(143 + d, 26, 28, time, 'pill-time');
};

const DRAW = {
  resting: () => path('M16.500 4.500H22A5.500 5.500 0 1 1 16.500 10Z', 'pill-mark'),
  listening: time => recording(time) + ICONS.cross(181.7, 21),
  handsfree: time => recording(time) + ICONS.wand(181.7, 21) + ICONS.pause(209.8, 21) + ICONS.cross(237.8, 21) + ICONS.check(265.9, 21),
  filming: time => recording(time, false, true) + ICONS.wand(181.7, 21) + ICONS.camera(209.8, 21) + ICONS.cross(237.8, 21) + ICONS.check(265.9, 21),
  filmingface: time => recording(time, true, true) + ICONS.wand(208, 21) + ICONS.camera(236, 21) + ICONS.cross(264, 21) + ICONS.check(292, 21),
  transcribing: () => ICONS.spinner(21.8, 21) + text(39, 25.5, 72, 'Transcribing', 'pill-word') + ICONS.cross(134, 21),
  pasted: () => ICONS.check(21, 18) + text(37, 22.3, 39.5, 'Pasted', 'pill-word'),
};

/** The inside of the pill for one state, as markup. */
export function pillSVG(state, { time = '0:03' } = {}) {
  const [w, h] = SIZES[state];
  return `<svg viewBox="0 0 ${w} ${h}" aria-hidden="true" focusable="false">${shell(w, h)}${DRAW[state](time)}</svg>`;
}

export function makePill(el, { scale } = {}) {
  el.classList.add('pill');
  if (scale) el.style.fontSize = 10 * scale + 'px';
  let state = null, clock = null, lines = [], spin = null, step = -1, time = '0:03';
  const api = {
    el,
    get state() { return state; },
    set(next, opts = {}) {
      if (opts.time !== undefined && opts.time !== time) { time = opts.time; if (clock) clock.textContent = time; }
      if (next === state) return api;
      state = next;
      el.dataset.pill = next;
      el.innerHTML = pillSVG(next, { time });
      clock = el.querySelector('.pill-time');
      lines = [...el.querySelectorAll('.pill-wave line')];
      spin = el.querySelector('.pill-spin');
      step = -1;
      return api;
    },
    wave(t, loud = .6) {
      if (spin) {
        const s = Math.floor(t * 10) % 8;
        if (s !== step) spin.setAttribute('transform', `rotate(${(step = s) * 45})`);
      }
      for (let i = 0; i < lines.length; i++) {
        const lively = .72 + .28 * Math.sin(i * 2.4 - t * 7);
        const energy = loud * (.2 + .65 * Math.abs(Math.sin(i * 1.7 + t * 6.1) * Math.sin(i * .53 - t * 3.3)) + .15 * Math.sin(t * 11 + i));
        const half = (Math.min(21, Math.max(2.4, 3.4 + .8 * lively + Math.max(0, energy) * 22 * lively)) - 2.4) / 2;
        lines[i].setAttribute('y1', (21 - half).toFixed(1));
        lines[i].setAttribute('y2', (21 + half).toFixed(1));
      }
      return api;
    },
  };
  api.set(el.dataset.pill || 'resting');
  return api;
}
