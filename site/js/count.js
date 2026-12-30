// Counts visits and download clicks with PostHog. Without a key in the page, or on this computer,
// it does nothing and loads nothing. No cookies, no names, no email addresses.
const meta = name => document.querySelector(`meta[name="${name}"]`)?.content?.trim() || '';
const key = meta('count-key');
const here = location.protocol === 'file:' || ['localhost', '127.0.0.1', '[::1]'].includes(location.hostname);
if (key && !here) count(meta('count-host') || '/ingest');

function count(host) {
  let posthog = null, asked = false;
  const waiting = [];

  // Everything goes through here. A beacon still arrives when the click leaves the page.
  const send = (name, props) => posthog
    ? posthog.capture(name, props, { send_instantly: true, transport: 'sendBeacon' })
    : waiting.push([name, props]);

  const load = () => {
    if (asked) return;
    asked = true;
    const script = document.createElement('script');
    script.src = `${host}/static/array.js`;
    script.async = true;
    script.crossOrigin = 'anonymous';
    script.onload = () => window.posthog.init(key, {
      api_host: host,
      ui_host: 'https://us.posthog.com',
      cookieless_mode: 'always', // must also be switched on in the PostHog project
      person_profiles: 'identified_only',
      capture_pageview: true,
      autocapture: false,
      disable_session_recording: true,
      capture_performance: { web_vitals: true },
      loaded: ready => {
        posthog = ready;
        for (const event of waiting.splice(0)) send(...event);
      },
    });
    document.head.append(script);
  };

  const click = e => {
    if (e.type === 'auxclick' && e.button !== 1) return;
    const el = e.target.closest?.('[data-cta]');
    if (el) {
      const cta_id = el.dataset.cta;
      send('cta_click', { cta_id, cta_label: el.textContent.replace(/\s+/g, ' ').trim() });
      if (el.dataset.download !== undefined)
        send('download_click', { cta_id, version: el.getAttribute('href')?.match(/\/v(\d+\.\d+\.\d+)\//)?.[1] });
    }
    load();
  };
  document.addEventListener('click', click, true);
  document.addEventListener('auxclick', click, true);

  // scene-catch.js says how far the film was watched
  document.addEventListener('film', e => send('film_watched', e.detail));

  const depths = [25, 50, 75, 100];
  window.addEventListener('scroll', () => {
    const seen = (window.scrollY + window.innerHeight) / document.documentElement.scrollHeight * 100;
    while (depths.length && seen >= depths[0] - .5) send('scroll_depth', { depth: depths.shift() });
  }, { passive: true });

  const idle = () => window.requestIdleCallback ? window.requestIdleCallback(load, { timeout: 3000 }) : setTimeout(load, 1500);
  if (document.readyState === 'complete') idle();
  else window.addEventListener('load', idle, { once: true });
}
