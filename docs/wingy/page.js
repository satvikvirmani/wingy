/* Mounts the live Wingy characters on the landing page. */
import { pausable } from '../assets/ui/ui.js';

const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
const Wingy = window.Wingy;

// one pause button per place a character keeps moving (a card, the desktop, the hero stage)
const withPause = (box, w) => pausable(box, { pause: () => w.setPaused(true), resume: () => w.setPaused(false) });

document.querySelectorAll('[data-wingy]').forEach((el) => {
  const isStatic = still || el.dataset.static === '1';
  const w = new Wingy(el, { act: el.dataset.wingy, genre: el.dataset.genre || null, static: isStatic });
  if (isStatic) return;
  const card = el.closest('.card');
  const host = el.closest('.card, [data-visual]');
  if (host) withPause(card ? el.closest('.panel') : host, w);
  if (el.dataset.react) (card || host || el).addEventListener('pointerenter', () => w.react(el.dataset.react, 1800));
});

// the hero: its eyes follow the pointer, and a click plays the next reaction
const heroEl = document.getElementById('hero-wingy');
if (heroEl) {
  const hero = new Wingy(heroEl, { act: 'idle', static: still });
  if (!still) {
    withPause(heroEl.closest('[data-ui-pause-host]'), hero);
    window.addEventListener('pointermove', (e) => {
      const r = hero.svg.getBoundingClientRect();
      const cx = r.left + r.width * 0.482, cy = r.top + r.height * 0.5175;
      const dx = e.clientX - cx, dy = e.clientY - cy, d = Math.hypot(dx, dy) || 1, s = Math.min(1, d / 320);
      hero.look((dx / d) * s, (dy / d) * s);
    }, { passive: true });
    const moods = [['happy', 1300], ['love', 1800], ['laugh', 1500], ['dizzy', 2400], ['surprised', 1100], ['idea', 1600], ['wink', 1100], ['twirl', 1300], ['excited', 1200]];
    let i = 0;
    heroEl.addEventListener('click', () => { const [m, ms] = moods[i++ % moods.length]; hero.react(m, ms); });
  }
}
