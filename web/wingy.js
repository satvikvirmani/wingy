/*!
 * Wingy — character rig + behaviour engine.
 * One file drives both the desktop widget (web/widget.html) and the motion sheet (design/board.html).
 *
 * Public API (what the macOS host calls):
 *   W.setActivity('idle'|'watching'|'music'|'coding'|'working'|'browsing'|'chatting'|'gaming'|'meeting'|'sleeping')
 *   W.setMusic(true|false)        // headphones layer, combines with any activity
 *   W.react('happy'|'love'|'surprised'|'dizzy'|'curious'|'laugh'|'idea'|'bug'|'fixed'|'combo'|'excited'|'yawn', ms)
 *   W.hold(true|false)            // being dragged
 *   W.sing('a lyric line', ms)    // speech-bubble karaoke for one line; W.sing(null) hides it
 *   W.look(x, y)                  // -1..1, where the cursor is relative to Wingy's face
 *   W.setVelocity(vx, vy)         // window velocity in pt/s, tilts the body while flying
 *   W.setPaused(true|false)       // freeze everything while hidden
 */
(function (global) {
  'use strict';

  const NS = 'http://www.w3.org/2000/svg';

  // ---- Geometry, traced from the reference art (1179×893 canvas coordinates) ----
  const HEAD = 'M310,302 Q400,326 468,356 L442,165 Q500,250 578,290 Q636,236 685,152 Q690,260 700,346 Q790,322 872,278 C850,342 802,420 760,482 C712,552 642,588 592,588 C540,588 482,524 452,456 C420,392 362,334 310,302 Z';
  const HALO = 'M493,136 Q503,131 502,124 C496,70 662,64 654,122 Q654,131 664,133';
  const HAND_L = 'M262,565 C300,555 325,575 318,605 C312,630 290,640 272,650 C270,690 262,725 252,742 C240,748 230,738 234,725 C238,690 236,650 236,620 C234,590 240,570 262,565 Z';
  const HAND_R = 'M845,530 C880,515 920,545 930,580 C950,610 975,635 988,655 C995,668 980,675 970,668 C950,650 930,630 910,612 C880,612 845,590 838,560 C836,545 838,535 845,530 Z';
  const EARRING = 'M420,430 C402,432 386,452 390,474 C394,494 416,494 420,476 M406,438 C399,450 399,464 405,476';
  const HEART = 'M0,18 C-30,-2 -26,-28 -12,-28 C-4,-28 0,-20 0,-16 C0,-20 4,-28 12,-28 C26,-28 30,-2 0,18 Z';
  const STAR4 = 'M0,-34 Q6,-6 34,0 Q6,6 0,34 Q-6,6 -34,0 Q-6,-6 0,-34 Z';
  const SPIRAL = 'M0,0 m-3,0 a3,3 0 1,1 6,0 a7,7 0 1,1 -14,0 a11,11 0 1,1 22,0 a15,15 0 1,1 -30,0';
  const CLOUD = 'M420,694 C386,694 380,650 414,642 C408,604 458,590 482,612 C494,574 556,568 576,600 C598,566 662,574 668,610 C696,588 748,602 744,642 C780,646 780,694 744,694 Z';

  const ACTS = ['idle', 'watching', 'music', 'coding', 'working', 'browsing', 'chatting', 'gaming', 'meeting', 'drowsy', 'sleeping'];
  const MOOD_EYES = { happy: 'happy', love: 'heart', surprised: 'wide', dizzy: 'dizzy', curious: 'curious', held: 'wide', laugh: 'happy', bug: 'wide', fixed: 'happy', idea: 'wide', combo: 'star', excited: 'star', yawn: 'closed',
    wink: 'wink', stretch: 'closed', jolt: 'wide', yum: 'heart', wow: 'wide', camera: 'wide', cheer: 'star', scared: 'wide', aww: 'heart',
    headbang: 'closed', twirl: 'happy', airguitar: 'focus', drums: 'wide', sway: 'closed', belt: 'star' };
  const ACT_EYES = { coding: 'focus', gaming: 'focus', sleeping: 'closed', drowsy: 'sleepy', music: 'happy' };
  /** What Wingy does while watching each kind of video (the macOS app guesses the genre from the video title). */
  const GENRES = {
    food:    { fx: ['🍜', '🍕', '🍣', '🍩', '🌮', '🍔', '🥟'], moods: [['yum', 1800], ['love', 1500]], hello: 'yum' },
    travel:  { fx: ['✈️', '🌴', '🗺️', '🏝️', '🗻', '🧳'], moods: [['wow', 1500], ['camera', 1000]], hello: 'wow' },
    music:   { fx: ['♪', '♫', '🎵'], moods: [['sway', 2600], ['headbang', 2000], ['belt', 1700]], hello: 'excited' },
    gaming:  { fx: ['🎮', '⭐', '💥'], moods: [['combo', 1000], ['wow', 1200]], hello: 'combo' },
    sports:  { fx: ['⚽', '🏀', '🏆', '🏏'], moods: [['cheer', 1800], ['surprised', 900]], hello: 'cheer' },
    comedy:  { fx: ['😂', '🤣', '😆'], moods: [['laugh', 1500], ['laugh', 1200]], hello: 'laugh' },
    scary:   { fx: ['👻', '🕷️', '🦇'], moods: [['scared', 2400], ['jolt', 900]], hello: 'scared' },
    animals: { fx: ['🐶', '🐱', '🐾', '🐥'], moods: [['aww', 1800], ['love', 1500]], hello: 'aww' },
    learn:   { fx: ['💡', '📚', '🧠'], moods: [['idea', 1500], ['curious', 1400]], hello: 'curious' },
  };
  const MUSIC_MOODS = [['headbang', 2200], ['twirl', 1300], ['airguitar', 2600], ['drums', 2400], ['sway', 3000], ['belt', 1800], ['excited', 1000]];
  const BLINKABLE = ['open', 'focus', 'wide', 'curious', 'sleepy'];
  const EVENT_GAP = { coding: [12, 26], watching: [10, 22], working: [16, 34], idle: [6, 12], browsing: [7, 14], gaming: [5, 10], chatting: [9, 18], meeting: [10, 20], music: [4, 8], drowsy: [4, 9], sleeping: [30, 60] };

  const rand = (a, b) => a + Math.random() * (b - a);
  const pick = (arr) => arr[Math.floor(Math.random() * arr.length)];
  const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
  function svgEl(tag, attrs, text) {
    const e = document.createElementNS(NS, tag);
    for (const k in attrs) e.setAttribute(k, attrs[k]);
    if (text != null) e.textContent = text;
    return e;
  }

  function eye(side, cx, cy, rx) {
    return `<g class="eye eye-${side}">
      <ellipse class="e-open" cx="${cx}" cy="${cy}" rx="${rx}" ry="56"/>
      <path class="e-line e-happy" d="M${cx - 28},${cy + 14} Q${cx},${cy - 48} ${cx + 28},${cy + 14}"/>
      <path class="e-line e-closed" d="M${cx - 30},${cy - 2} Q${cx},${cy + 32} ${cx + 30},${cy - 2}"/>
      <path class="e-line e-lid" d="M${cx - 32},${cy + 10} Q${cx},${cy - 2} ${cx + 32},${cy + 10}"/>
      <g class="e-heart-w" transform="translate(${cx},${cy + 8}) scale(1.12)"><path class="e-heart" d="${HEART}"/></g>
      <g class="e-star-w" transform="translate(${cx},${cy}) scale(1.25)"><path class="e-star" d="${STAR4}"/></g>
      <g class="e-dizzy-w" transform="translate(${cx},${cy}) scale(1.5)"><path class="e-line e-dizzy" d="${SPIRAL}"/></g>
    </g>`;
  }

  function template(id, viewBox) {
    return `<svg viewBox="${viewBox}" xmlns="${NS}" role="img" aria-label="Wingy">
<defs>
  <clipPath id="wh${id}"><path d="${HEAD}"/></clipPath>
  <radialGradient id="gt${id}"><stop offset="0" class="gs-tv"/><stop offset=".55" class="gs-tv" stop-opacity=".45"/><stop offset="1" class="gs-tv" stop-opacity="0"/></radialGradient>
  <radialGradient id="gs${id}"><stop offset="0" class="gs-sc"/><stop offset=".6" class="gs-sc" stop-opacity=".4"/><stop offset="1" class="gs-sc" stop-opacity="0"/></radialGradient>
</defs>
<g class="w-tilt"><g class="w-react">
  <g class="w-rig">
    <g class="w-halo-wrap"><g class="w-halo">
      <path class="halo-glow" d="${HALO}"/>
      <path class="halo" d="${HALO}"/>
    </g></g>
    <g class="w-body">
      <path class="w-head" d="${HEAD}"/>
      <g class="w-earring"><path class="earring" d="${EARRING}"/></g>
      <g class="w-face">
        <g class="w-eyes">${eye('l', 535, 435, 28)}${eye('r', 630, 433, 32)}</g>
        <g class="acc acc-shades">
          <rect x="488" y="398" width="92" height="70" rx="22"/>
          <rect x="588" y="396" width="92" height="70" rx="22"/>
          <path class="shade-frame" d="M580,424 Q584,412 588,424 M488,414 L456,398 M680,412 L716,394"/>
          <path class="shade-glint" d="M504,418 L522,410 M604,416 L622,408"/>
        </g>
        <g class="acc acc-glasses">
          <rect x="494" y="444" width="80" height="54" rx="18"/>
          <rect x="592" y="442" width="82" height="54" rx="18"/>
          <path d="M574,462 Q583,450 592,462 M494,456 L460,440 M674,454 L710,436"/>
        </g>
      </g>
      <g class="w-glows" clip-path="url(#wh${id})">
        <ellipse class="glow glow-tv" cx="400" cy="540" rx="300" ry="260" fill="url(#gt${id})"/>
        <ellipse class="glow glow-screen" cx="590" cy="640" rx="290" ry="230" fill="url(#gs${id})"/>
      </g>
      <g class="acc acc-headphones">
        <path class="hp-band" d="M441,398 C418,186 772,168 751,388"/>
        <rect class="hp-cup" x="412" y="370" width="56" height="96" rx="24"/>
        <rect class="hp-cup" x="724" y="360" width="56" height="96" rx="24"/>
        <rect class="hp-pad" x="456" y="388" width="12" height="60" rx="6"/>
        <rect class="hp-pad" x="724" y="378" width="12" height="60" rx="6"/>
      </g>
    </g>
  </g>

  <g class="w-front">
    <g class="prop" data-for="sleeping"><path class="cream cloud" d="${CLOUD}"/></g>
    <g class="prop" data-for="watching"><g class="p-tv">
      <path class="ink-line" d="M262,478 L214,408 M270,478 L318,402"/>
      <circle class="gold" cx="214" cy="408" r="10"/><circle class="gold" cx="318" cy="402" r="10"/>
      <rect class="gold" x="150" y="474" width="250" height="196" rx="30"/>
      <rect class="ink" x="168" y="492" width="172" height="154" rx="24"/>
      <rect class="tv-screen" x="178" y="502" width="152" height="134" rx="18"/>
      <path class="tv-ground" d="M188,606 H320"/>
      <circle class="tv-ball" cx="208" cy="590" r="13"/>
      <rect class="tv-scan" x="178" y="502" width="152" height="12"/>
      <circle class="cream" cx="370" cy="528" r="11"/><circle class="cream" cx="370" cy="566" r="11"/>
      <path class="ink-line thin" d="M358,604 H382 M358,620 H382 M358,636 H382"/>
      <path class="ink-line" d="M190,668 L178,700 M362,668 L374,700"/>
    </g></g>
    <g class="prop" data-for="working"><g transform="rotate(-6 535 638)">
      <rect class="gold" x="455" y="540" width="160" height="196" rx="14"/>
      <rect class="cream" x="469" y="560" width="132" height="164" rx="6"/>
      <rect class="gold-d" x="503" y="528" width="64" height="26" rx="9"/>
      <path class="write w1" d="M486,596 H584"/><path class="write w2" d="M486,628 H572"/>
      <path class="write w3" d="M486,660 H586"/><path class="write w4" d="M486,692 H548"/>
    </g></g>
    <g class="prop" data-for="gaming"><g>
      <path class="cream" d="M470,612 C468,586 498,574 528,584 L652,584 C682,574 714,586 712,612 L722,660 C728,694 690,704 668,678 L646,652 L536,652 L514,678 C492,704 454,694 460,660 Z"/>
      <path class="ink" d="M500,604 h14 v-14 h14 v14 h14 v14 h-14 v14 h-14 v-14 h-14 Z"/>
      <circle class="gold" cx="664" cy="598" r="10"/><circle class="red" cx="686" cy="616" r="10"/>
      <circle class="gold-d" cx="642" cy="616" r="10"/><circle class="ink" cx="664" cy="634" r="10"/>
    </g></g>
  </g>

  <g class="w-hand w-hand-l"><g class="bob"><g class="pose"><g class="hsize">
    <path class="hand" d="${HAND_L}"/>
    <g class="acc-fork"><path class="fork-handle" d="M247,712 L240,800"/><path class="fork-tines" d="M226,796 L226,830 M240,798 L240,834 M254,800 L254,832 M226,800 Q240,812 254,804"/></g>
  </g></g></g></g>
  <g class="w-hand w-hand-r"><g class="bob"><g class="pose"><g class="hsize">
    <path class="hand" d="${HAND_R}"/>
    <g class="acc-pencil">
      <path class="eraser" d="M925,598 L915,587"/>
      <path class="pencil" d="M925,598 L1000,682"/>
      <path class="cream" d="M1006.8,676.1 L993.2,687.9 L1020,704.5 Z"/>
      <path class="ink" d="M1013.5,697 L1009,701 L1020,704.5 Z"/>
    </g>
    <g class="acc-mic">
      <path class="mic-body" d="M905,575 L862,505"/>
      <circle class="mic-head" cx="852" cy="488" r="24"/>
      <path class="mic-grill" d="M834,482 H870 M838,495 H866"/>
    </g>
    <g class="acc-mag">
      <path class="gold-line" d="M955,628 L1000,690"/>
      <circle class="mag-lens" cx="1024" cy="724" r="42"/>
      <path class="mag-glint" d="M1002,714 Q1006,700 1020,696"/>
    </g>
  </g></g></g></g>

  <g class="w-top">
    <g class="prop" data-for="coding"><g>
      <rect class="cream" x="486" y="514" width="218" height="150" rx="16"/>
      <path class="gold" d="M470,664 H720 L742,692 H448 Z"/>
      <path class="ink" d="${HEAD}" transform="translate(538,556) scale(.09)"/>
      <path class="mini-halo" d="M575,566 C573,553 609,551 607,566"/>
      <ellipse class="cream" cx="586" cy="595" rx="2.6" ry="5"/><ellipse class="cream" cx="595" cy="595" rx="2.8" ry="5"/>
    </g></g>
    <g class="prop p-bowl" data-for="watching"><g>
      <path class="steam s1" d="M800,590 q-12,-18 0,-34 q12,-16 0,-34"/>
      <path class="steam s2" d="M836,590 q-12,-18 0,-34 q12,-16 0,-34"/>
      <path class="noodle" d="M786,622 q10,-22 20,0 q10,-22 20,0 q10,-22 20,0 q10,-22 18,0"/>
      <path class="cream" d="M760,620 H880 Q878,700 820,712 Q762,700 760,620 Z"/>
      <path class="stripe" d="M768,646 H872"/>
      <rect class="gold-d" x="796" y="710" width="48" height="12" rx="5"/>
    </g></g>
    <g class="prop p-popcorn" data-for="watching"><g>
      <circle class="cream" cx="784" cy="608" r="16"/><circle class="cream" cx="804" cy="594" r="18"/>
      <circle class="cream" cx="828" cy="600" r="17"/><circle class="cream" cx="850" cy="592" r="16"/>
      <circle class="cream" cx="862" cy="608" r="14"/><circle class="gold" cx="816" cy="586" r="7"/>
      <path class="cream" d="M768,612 L872,612 L856,724 L784,724 Z"/>
      <path class="stripe" d="M792,612 L800,724 M820,612 L820,724 M848,612 L840,724"/>
    </g></g>
    <g class="prop" data-for="working"><g>
      <path class="steam s1" d="M816,630 q-12,-18 0,-34 q12,-16 0,-34"/>
      <path class="steam s2" d="M842,630 q-12,-18 0,-34 q12,-16 0,-34"/>
      <path class="cream-line" d="M868,672 q34,4 30,32 q-4,24 -32,20"/>
      <rect class="cream" x="786" y="646" width="84" height="86" rx="16"/>
      <ellipse class="coffee" cx="828" cy="652" rx="36" ry="8"/>
      <path class="red" d="${HEART}" transform="translate(828,694) scale(.62)"/>
    </g></g>
    <g class="prop" data-for="chatting"><g>
      <g class="bubble b1">
        <path class="cream" d="M196,170 H372 Q400,170 400,198 V246 Q400,274 372,274 H340 L376,310 L300,274 H196 Q168,274 168,246 V198 Q168,170 196,170 Z"/>
        <circle class="ink dot" cx="236" cy="222" r="12"/><circle class="ink dot d2" cx="284" cy="222" r="12"/><circle class="ink dot d3" cx="332" cy="222" r="12"/>
      </g>
      <g class="bubble b2">
        <path class="cream" d="M816,130 H982 Q1010,130 1010,158 V206 Q1010,234 982,234 H884 L834,266 L852,234 H816 Q788,234 788,206 V158 Q788,130 816,130 Z"/>
        <path class="fx-heart" d="${HEART}" transform="translate(899,190) scale(1.05)"/>
      </g>
    </g></g>
    <g class="prop" data-for="meeting"><g>
      <rect class="cream" x="166" y="150" width="148" height="56" rx="28"/>
      <circle class="live-dot" cx="198" cy="178" r="11"/>
      <text class="live-txt" x="218" y="180">LIVE</text>
    </g></g>
  </g>
</g></g>
<g class="w-fx"></g>
</svg>`;
  }

  // ---------------- sound: a tiny synth + a squeaky voice, no audio files ----------------
  const Sfx = {
    ctx: null,
    master: null,
    init() {
      if (!this.ctx) {
        const AC = window.AudioContext || window.webkitAudioContext;
        if (!AC) return null;
        this.ctx = new AC();
        this.master = this.ctx.createGain();
        this.master.gain.value = 0.2;
        this.master.connect(this.ctx.destination);
      }
      if (this.ctx.state === 'suspended') this.ctx.resume();
      return this.ctx;
    },
    tone(f0, f1, dur, { type = 'triangle', at = 0, vol = 1, vib = 0 } = {}) {
      const c = this.init(); if (!c) return;
      const t = c.currentTime + at;
      const o = c.createOscillator(), g = c.createGain();
      o.type = type;
      o.frequency.setValueAtTime(f0, t);
      o.frequency.exponentialRampToValueAtTime(Math.max(30, f1), t + dur);
      if (vib) {
        const l = c.createOscillator(), lg = c.createGain();
        l.frequency.value = 16; lg.gain.value = vib;
        l.connect(lg).connect(o.frequency); l.start(t); l.stop(t + dur);
      }
      g.gain.setValueAtTime(0.0001, t);
      g.gain.exponentialRampToValueAtTime(vol, t + 0.015);
      g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
      o.connect(g).connect(this.master);
      o.start(t); o.stop(t + dur + 0.03);
    },
    noise(dur, { at = 0, f0 = 800, f1 = 3000, vol = 0.4 } = {}) {
      const c = this.init(); if (!c) return;
      const t = c.currentTime + at, len = Math.ceil(c.sampleRate * dur);
      const buf = c.createBuffer(1, len, c.sampleRate), d = buf.getChannelData(0);
      for (let i = 0; i < len; i++) d[i] = Math.random() * 2 - 1;
      const src = c.createBufferSource(), bp = c.createBiquadFilter(), g = c.createGain();
      src.buffer = buf; bp.type = 'bandpass'; bp.Q.value = 1.2;
      bp.frequency.setValueAtTime(f0, t); bp.frequency.exponentialRampToValueAtTime(f1, t + dur);
      g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(vol, t + dur * 0.3); g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
      src.connect(bp).connect(g).connect(this.master);
      src.start(t); src.stop(t + dur + 0.03);
    },
    play(name, vol = 1) {
      const v = (x) => x * vol;
      switch (name) {
        case 'pop': this.tone(300, 1200, 0.09, { type: 'sine', vol: v(0.7) }); break;
        case 'boing': this.tone(170, 520, 0.34, { type: 'sine', vib: 45, vol: v(0.9) }); break;
        case 'chirp': this.tone(600, 1300, 0.12, { vol: v(0.7) }); this.tone(900, 1700, 0.14, { at: 0.13, vol: v(0.7) }); break;
        case 'yippee': this.tone(700, 1000, 0.11, { vol: v(0.8) }); this.tone(1100, 1650, 0.24, { at: 0.12, vib: 60, vol: v(0.8) }); break;
        case 'giggle': for (let i = 0; i < 5; i++) this.tone(1050 - i * 60, 900 - i * 60, 0.07, { at: i * 0.085, type: 'square', vol: v(0.25) }); break;
        case 'laugh': for (let i = 0; i < 6; i++) this.tone(820 - i * 45, 700 - i * 45, 0.09, { at: i * 0.11, type: 'triangle', vib: 30, vol: v(0.7) }); break;
        case 'gasp': this.tone(480, 1400, 0.13, { type: 'sine', vol: v(0.8) }); this.noise(0.13, { f0: 2000, f1: 4200, vol: v(0.2) }); break;
        case 'uhoh': this.tone(700, 660, 0.13, { vol: v(0.8) }); this.tone(520, 470, 0.24, { at: 0.17, vol: v(0.8) }); break;
        case 'tada': this.tone(660, 660, 0.1, { type: 'square', vol: v(0.25) }); this.tone(990, 990, 0.3, { at: 0.11, type: 'square', vol: v(0.25), vib: 20 }); break;
        case 'ding': this.tone(1568, 1568, 0.5, { type: 'sine', vol: v(0.5) }); this.tone(2093, 2093, 0.5, { type: 'sine', vol: v(0.25), at: 0.02 }); break;
        case 'aww': this.tone(900, 560, 0.55, { type: 'sine', vib: 25, vol: v(0.8) }); break;
        case 'wobble': this.tone(520, 300, 0.75, { type: 'sine', vib: 120, vol: v(0.8) }); break;
        case 'hmm': this.tone(300, 430, 0.35, { vib: 10, vol: v(0.8) }); break;
        case 'yawn': this.tone(620, 210, 0.95, { type: 'sine', vib: 8, vol: v(0.7) }); break;
        case 'snore': this.tone(95, 70, 0.9, { type: 'sawtooth', vol: v(0.15) }); this.noise(0.9, { f0: 300, f1: 650, vol: v(0.12) }); break;
        case 'whoosh': this.noise(0.38, { f0: 400, f1: 3600, vol: v(0.35) }); break;
        case 'shutter': this.noise(0.05, { f0: 3000, f1: 5000, vol: v(0.5) }); this.noise(0.06, { at: 0.08, f0: 2500, f1: 4000, vol: v(0.4) }); break;
        case 'nom': for (let i = 0; i < 3; i++) this.tone(330, 260, 0.08, { at: i * 0.12, type: 'square', vol: v(0.22) }); break;
        case 'woo': this.tone(480, 1500, 0.42, { vib: 50, vol: v(0.8) }); break;
        default: break;
      }
    },
  };

  /** Mood → [synth sound, words Wingy may squeak]. Music moods stay silent so they don't clash with your song. */
  const MOOD_SOUND = {
    happy: ['yippee', ['yippee!', 'yay!', 'hehe!']], wink: ['giggle', ['hehe!']], love: ['aww', ['aww!', 'ooh!']],
    surprised: ['gasp', ['eek!', 'whoa!']], dizzy: ['wobble', ['whoaaa!']], curious: ['hmm', ['hmm?', 'ooh?']],
    laugh: ['laugh', ['hahaha!', 'hehehe!']], idea: ['ding', ['ooh!', 'aha!']], bug: ['uhoh', ['uh-oh!']], fixed: ['tada', ['ta-da!']],
    excited: ['woo', ['woo-hoo!', 'yippee!']], yawn: ['yawn', []], stretch: ['yawn', ['mmmh!']], jolt: ['gasp', ['huh?!']],
    yum: ['nom', ['yum!', 'nom nom!']], wow: ['chirp', ['wow!', 'ooh!']], camera: ['shutter', []], cheer: ['woo', ['goal!', 'woo-hoo!']],
    scared: ['gasp', ['eek!']], aww: ['aww', ['aww!']], combo: ['chirp', []], held: ['boing', ['whoa!', 'wheee!']],
  };

  /** Animation frame rates: lively moments, calm activities, asleep. */
  const FPS = { lively: 30, calm: 20, asleep: 10 };
  let uid = 0;

  class Wingy {
    constructor(el, opts = {}) {
      this.o = Object.assign({ act: 'idle', music: false, mood: null, static: false, still: false, bubble: null, genre: null, pointer: false, clickable: false, eyes: null, blink: null, viewBox: '100 20 1000 800' }, opts);
      this.el = el;
      this.id = ++uid;
      this._timers = new Set();
      el.classList.add('wingy');
      if (this.o.static) el.classList.add('is-static');
      if (this.o.still) el.classList.add('is-still');
      el.innerHTML = template(this.id, this.o.viewBox);
      const q = (s) => el.querySelector(s);
      this.svg = q('svg');
      this.tilt = q('.w-tilt');
      this.face = q('.w-face');
      this.eyes = q('.w-eyes');
      this.fx = q('.w-fx');
      this.lookIn = { x: 0, y: 0 };
      this.lookCur = { x: 0, y: 0 };
      this._lastLook = -99;
      this.vel = { x: 0, y: 0 };
      this.tiltCur = 0;
      this.act = null;
      this.mood = null;
      this.music = false;

      this.setActivity(this.o.act, { silent: true });
      this.setMusic(this.o.music, { silent: true });
      this.setGenre(this.o.genre, { silent: true });
      if (this.o.eyes) this._forcedEyes = this.o.eyes;
      if (this.o.mood) { this.mood = this.o.mood; el.dataset.mood = this.o.mood; }
      this._updateEyes();
      if (this.o.blink != null) this.eyes.style.transform = `scaleY(${this.o.blink})`;

      if (!this.o.static) {
        this._blinkLoop();
        this._tickId = setInterval(() => this._tick(), 200);
        this._startClock();
      }
      if (this.o.pointer) {
        this._onPtr = (e) => {
          const r = this.svg.getBoundingClientRect();
          const cx = r.left + r.width * 0.482, cy = r.top + r.height * 0.5175;
          const dx = e.clientX - cx, dy = e.clientY - cy, d = Math.hypot(dx, dy) || 1, s = Math.min(1, d / 260);
          this.look((dx / d) * s, (dy / d) * s);
        };
        window.addEventListener('pointermove', this._onPtr);
      }
      if (this.o.clickable) {
        let clicks = [];
        el.style.cursor = 'grab';
        el.addEventListener('pointerdown', () => { this._pressT = this._later(() => this.hold(true), 220); });
        el.addEventListener('pointerup', () => {
          clearTimeout(this._pressT);
          if (this.mood === 'held') { this.hold(false); this.react('happy', 1000); return; }
          const now = performance.now();
          clicks = clicks.filter((t) => now - t < 700).concat(now);
          if (clicks.length >= 3) { this.react('love', 1800); clicks = []; } else this.react(Math.random() < 0.3 ? 'wink' : 'happy', 1100);
        });
      }
    }

    // ---------------- public API ----------------
    setActivity(a, opt = {}) {
      if (!ACTS.includes(a)) a = 'idle';
      if (a === this.act) return;
      const prev = this.act;
      const hadPhones = this._phonesOn();
      this.act = a;
      this.el.dataset.act = a;
      if (a !== 'music') this.sing(null);
      this._updateEyes();
      this._scheduleEvent();
      if (!opt.silent && !this.o.static) {
        this._puff();
        this._popProps(a);
        if (a === 'sleeping') this._later(() => this.sfx('snore'), 900); else this.sfx('pop');
        if (prev === 'sleeping' || prev === 'drowsy') this._later(() => this.react(Math.random() < 0.5 ? 'stretch' : 'surprised', 1300), 250);
      }
      this._syncPhones(hadPhones, opt.silent);
    }

    setMusic(on, opt = {}) {
      on = !!on;
      if (on === this.music && this.el.dataset.music) return;
      const hadPhones = this._phonesOn();
      this.music = on;
      this.el.dataset.music = on ? '1' : '0';
      this._syncPhones(hadPhones, opt.silent);
    }

    /** What kind of video is on (food, travel, music, gaming, sports, comedy, scary, animals, learn), or null. */
    setGenre(g, opt = {}) {
      g = GENRES[g] ? g : null;
      if (g === (this.genre || null)) return;
      const had = this._phonesOn();
      this.genre = g;
      if (g) this.el.dataset.genre = g; else delete this.el.dataset.genre;
      this._syncPhones(had, opt.silent);
      if (g && this.act === 'watching' && !opt.silent && !this.o.static) {
        this.el.querySelectorAll('.prop[data-for~=watching], .acc-shades').forEach((n) => this._restartPop(n));
        this._later(() => { if (!this.mood) this.react(GENRES[g].hello, 1500); }, 500);
      }
    }

    /**
     * Show one lyric line in the speech bubble, words lighting up as they are sung.
     * `ms` is how long until the next line. Pass null to hide the bubble.
     */
    /** Chat reply in the bubble (no music note). */
    talk(text, ms = 3000) { this.sing(text, ms, { talk: true }); }

    /** Chat buddy state: off | starting | listening | thinking | speaking. */
    setChat(state) {
      if (!state || state === 'off') delete this.el.dataset.chat; else this.el.dataset.chat = state;
      if (state === 'thinking' && !this.o.static) this.spawn('text', 780, 200, { text: '…', size: 90, dy: -30, dx: 0, rot: 0, dur: 1500 });
    }

    sing(text, ms = 3000, opt = {}) {
      const wrap = this.o.bubble;
      clearTimeout(this._singT);
      (this._wordT || []).forEach(clearTimeout);
      this._wordT = [];
      if (!wrap) return;
      if (!text) {
        wrap.classList.remove('on');
        delete this.el.dataset.singing;
        return;
      }
      if (!opt.talk) this.el.dataset.singing = '1';
      const bubble = document.createElement('div');
      bubble.className = opt.talk ? 'lyric-bubble talk' : 'lyric-bubble';
      if (!opt.talk) {
        const note = document.createElement('span');
        note.className = 'note';
        note.textContent = '♪';
        bubble.appendChild(note);
      }
      const words = String(text).split(/\s+/).filter(Boolean);
      const spans = words.map((w, i) => {
        const sp = document.createElement('span');
        sp.className = 'w';
        sp.textContent = w;
        bubble.appendChild(sp);
        if (i < words.length - 1) bubble.appendChild(document.createTextNode(' '));
        return sp;
      });
      wrap.replaceChildren(bubble);
      wrap.classList.remove('on');
      void wrap.offsetWidth;
      wrap.classList.add('on');
      const spread = opt.talk ? ms * 0.85 : Math.min(ms * 0.72, 3200);
      spans.forEach((sp, i) => this._wordT.push(this._later(() => sp.classList.add('lit'), (i * spread) / Math.max(1, spans.length))));
      if (!opt.talk && Math.random() < 0.6) this.spawn('text', rand(470, 710), 70, { text: pick(['♪', '♫']), dx: rand(-80, 80), dy: -rand(80, 140), size: 48, cls: 'gold', dur: 1500 });
      this._singT = this._later(() => this.sing(null), ms + 1500);
    }

    react(mood, ms = 1600) {
      clearTimeout(this._moodT);
      delete this.el.dataset.mood;
      void this.svg.getBoundingClientRect(); // restart CSS animations
      this.mood = mood;
      this.el.dataset.mood = mood;
      this._updateEyes();
      this._moodFx(mood);
      this._moodSound(mood);
      if (ms > 0) this._moodT = this._later(() => this._clearMood(), ms);
    }

    hold(on) {
      if (on) this.react('held', 0);
      else if (this.mood === 'held') this._clearMood();
    }

    look(x, y) {
      this.lookIn.x = clamp(+x || 0, -1, 1);
      this.lookIn.y = clamp(+y || 0, -1, 1);
      this._lastLook = performance.now() / 1000;
    }

    setVelocity(vx, vy) { this.vel.x = +vx || 0; this.vel.y = +vy || 0; }

    /** Stop all animation work while Wingy is hidden (and start it again). */
    setPaused(on) {
      on = !!on;
      if (on === !!this._paused || this.o.static) return;
      this._paused = on;
      this.el.classList.toggle('is-paused', on);
      if (on) { clearInterval(this._clock); clearInterval(this._tickId); }
      else { this._tickId = setInterval(() => this._tick(), 200); this._startClock(); }
    }

    /** Sound mode on/off (off by default). */
    setSound(on) { this.soundOn = !!on; if (on) Sfx.init(); }

    /** Play one synth sound by name (pop, boing, whoosh, yippee…) if sound is on. */
    sfx(name) { if (this._canSound()) Sfx.play(name, this._quiet() ? 0.45 : 1); }

    /** Squeak a word ("yoo-hoo!") if sound is on. */
    say(text) {
      if (!this._canSound() || this._quiet() || !text) return;
      this._lastWord = performance.now();
      const h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.say;
      if (h) { h.postMessage(String(text)); return; }
      if (window.speechSynthesis) {
        const u = new SpeechSynthesisUtterance(String(text));
        u.pitch = 2; u.rate = 1.2; u.volume = 0.6;
        speechSynthesis.cancel(); speechSynthesis.speak(u);
      }
    }

    blink() {
      if (!BLINKABLE.includes(this.el.dataset.eyes)) return;
      this.eyes.classList.add('blink');
      this._later(() => this.eyes.classList.remove('blink'), 130);
    }

    destroy() {
      this._dead = true;
      clearInterval(this._tickId);
      clearInterval(this._clock);
      this._timers.forEach(clearTimeout);
      if (this._onPtr) window.removeEventListener('pointermove', this._onPtr);
    }

    // ---------------- internals ----------------
    _later(fn, ms) {
      const t = setTimeout(() => { this._timers.delete(t); if (!this._dead) fn(); }, ms);
      this._timers.add(t);
      return t;
    }

    _canSound() { return this.soundOn && !this.o.static && !this._dead && this.act !== 'meeting'; }
    /** Music is playing: no words, softer sounds. */
    _quiet() { return this._phonesOn(); }

    _moodSound(mood) {
      const entry = MOOD_SOUND[mood];
      if (!entry || !this._canSound()) return;
      const now = performance.now();
      if (now - (this._lastSfx || 0) < 1100) return;
      this._lastSfx = now;
      Sfx.play(entry[0], this._quiet() ? 0.45 : 1);
      const words = entry[1];
      if (words.length && now - (this._lastWord || 0) > 6000 && Math.random() < 0.7) {
        this._later(() => this.say(pick(words)), 120);
      }
    }

    _clearMood() {
      this.mood = null;
      delete this.el.dataset.mood;
      this._updateEyes();
    }

    _updateEyes() {
      this.el.dataset.eyes = this._forcedEyes || MOOD_EYES[this.mood] || (this.el.dataset.don ? 'wide' : null) || ACT_EYES[this.act] || 'open';
    }

    _phonesOn() { return this.music || this.act === 'music' || (this.act === 'watching' && this.genre === 'music'); }

    /** Plays the put-on / take-off headphone move when the headphone layer appears or disappears. */
    _syncPhones(had, silent) {
      const now = this._phonesOn();
      if (silent || this.o.static || had === now) return;
      const d = this.el.dataset;
      delete d.don; delete d.doff;
      void this.svg.getBoundingClientRect();
      if (now) {
        d.don = '1';
        this._later(() => this.sfx('boing'), 550);
        this._updateEyes();
        this._later(() => {
          delete d.don;
          this._updateEyes();
          if (!this.mood) this.react('excited', 800);
        }, 900);
      } else {
        d.doff = '1';
        this._later(() => delete d.doff, 520);
      }
    }

    _restartPop(node) {
      if (!node) return;
      node.classList.remove('pop');
      void node.getBoundingClientRect();
      node.classList.add('pop');
    }

    _popProps(a) {
      this.el.querySelectorAll('.prop').forEach((p) => {
        if ((p.dataset.for || '').split(' ').includes(a)) this._restartPop(p);
      });
    }

    _puff() {
      for (let i = 0; i < 8; i++) {
        const ang = (i / 8) * Math.PI * 2;
        this.spawn('puff', 590 + Math.cos(ang) * 120, 520 + Math.sin(ang) * 90, {
          r: rand(16, 30), dx: Math.cos(ang) * rand(80, 140), dy: Math.sin(ang) * rand(60, 110), s0: 0.6, s1: 1.4, rot: 0, dur: 650,
        });
      }
    }

    _blinkLoop() {
      const a = this.act;
      const wait = a === 'watching' ? rand(4200, 8000) : a === 'coding' ? rand(2600, 5200) : rand(2200, 5200);
      this._later(() => {
        this.blink();
        if (Math.random() < 0.22) this._later(() => this.blink(), 260);
        this._blinkLoop();
      }, wait);
    }

    _scheduleEvent() {
      const r = EVENT_GAP[this.act] || [10, 20];
      this._nextEvent = performance.now() + rand(r[0], r[1]) * 1000;
    }

    _runEvent() {
      if (this.mood) return;
      switch (this.act) {
        case 'sleeping': this.sfx('snore'); break;
        case 'coding':
          if (Math.random() < 0.55) { this.react('bug', 1100); this._later(() => this.react('fixed', 1300), 1250); }
          else this.react('idea', 1500);
          break;
        case 'watching':
          if (this.genre) { const [mood, ms] = pick(GENRES[this.genre].moods); this.react(mood, ms); }
          else Math.random() < 0.65 ? this.react('laugh', 1500) : this.react('surprised', 900);
          break;
        case 'drowsy': Math.random() < 0.55 ? this.react('yawn', 1800) : this.react('jolt', 900); break;
        case 'working': this.react('idea', 1600); break;
        case 'idle':
          if (Math.random() < 0.25) this.react('yawn', 1800);
          else this._idleLook = { x: rand(-1, 1), y: rand(-0.5, 0.7), until: performance.now() / 1000 + 1.6 };
          break;
        case 'browsing': this.react('curious', 1500); break;
        case 'gaming': this.react('combo', 1000); break;
        case 'chatting': this.react('laugh', 1200); break;
        case 'meeting': this.spawn('text', 900, 270, { text: 'hi!', dy: -60, dx: 10, size: 50, dur: 1500, rot: 0 }); break;
        case 'music': { const [mood, ms] = pick(MUSIC_MOODS); this.react(mood, ms); break; }
        default: break;
      }
    }

    _tick() {
      if (this._dead || this.mood === 'held') return;
      const chance = (p) => Math.random() < p;
      switch (this.act) {
        case 'music':
          if (chance(0.32)) {
            const left = chance(0.5);
            this.spawn('text', left ? 432 : 760, left ? 380 : 370, {
              text: pick(['♪', '♫', '♩', '♬']), dx: (left ? -1 : 1) * rand(40, 120), dy: -rand(150, 230),
              size: rand(46, 66), cls: chance(0.5) ? 'gold' : '', dur: 1900,
            });
          }
          break;
        case 'coding':
          if (chance(0.2)) this.spawn('text', rand(520, 670), 476, { text: pick(['</>', '{ }', ';', '=>', '()', '#', '[ ]', '&&', '!=']), dy: -rand(130, 210), dx: rand(-70, 70), size: rand(30, 42), cls: 'code', dur: 1900, rot: rand(-12, 12) });
          break;
        case 'watching':
          if (this.genre && chance(0.05)) this.spawn('text', rand(200, 320), 470, { text: pick(GENRES[this.genre].fx), cls: 'emoji', size: rand(46, 62), dx: rand(-60, 80), dy: -rand(140, 220), dur: 2000, rot: rand(-15, 15) });
          if (this.genre !== 'food' && chance(0.07)) this.spawn('kernel', rand(790, 850), 596, {
            frames: [
              { transform: 'translate(0px,0px) scale(.6)', opacity: 1 },
              { transform: `translate(${rand(-40, 10)}px,${-rand(80, 130)}px) scale(1)`, opacity: 1, offset: 0.45 },
              { transform: `translate(${rand(-90, -40)}px,40px) scale(.9)`, opacity: 0 },
            ], dur: 900, ease: 'ease-out',
          });
          break;
        case 'drowsy':
          if (chance(0.04)) this.spawn('text', 700, 260, { text: pick(['z', '…']), dx: rand(40, 80), dy: -rand(80, 120), size: rand(34, 48), cls: 'zz', dur: 2400 });
          break;
        case 'sleeping':
          if (chance(0.13)) this.spawn('text', 712, 230, { text: pick(['z', 'Z']), dx: rand(60, 120), dy: -rand(140, 200), size: rand(44, 74), cls: 'zz', dur: 2800, rot: rand(-10, 20) });
          break;
        case 'gaming':
          if (chance(0.05)) this.spawn('star', rand(470, 720), 590, { dx: rand(-90, 90), dy: -rand(100, 170), s1: 0.7, dur: 900 });
          break;
        case 'idle':
          if (chance(0.025)) this.spawn('star', rand(510, 650), 96, { dx: rand(-50, 50), dy: -60, s1: 0.42, dur: 1300 });
          break;
        case 'browsing':
          if (chance(0.03)) this.spawn('star', rand(700, 820), 440, { dx: rand(-30, 30), dy: -70, s1: 0.4, dur: 900 });
          break;
        default: break;
      }
      if (performance.now() > this._nextEvent) { this._runEvent(); this._scheduleEvent(); }
    }

    /** Frame rate for what Wingy is doing right now. */
    _fps() {
      const flying = Math.hypot(this.vel.x, this.vel.y) > 120;
      if (this.mood || flying || this._phonesOn() || this.el.dataset.don || this.el.dataset.doff || this.el.dataset.singing || this.el.dataset.chat) return FPS.lively;
      if (this.act === 'sleeping' || this.act === 'drowsy') return FPS.asleep;
      return FPS.calm;
    }

    /**
     * One clock drives every animation. Left alone, WebKit repaints the whole SVG 60 times a second just for the
     * idle float; stepping the animations ourselves at 10-30 fps cuts Wingy's CPU use by more than half and still
     * looks smooth at this size. (The window itself still flies at 60 fps; that's native.)
     */
    _startClock() {
      clearInterval(this._clock);
      const fps = this._fps();
      let last = performance.now();
      this._clock = setInterval(() => {
        if (this._fps() !== fps) { this._startClock(); return; }
        const now = performance.now(), dt = Math.min(100, now - last);
        last = now;
        for (const an of this.el.getAnimations({ subtree: true })) {
          if (an.playState === 'running') an.pause();          // take it off the browser's 60 fps clock
          else if (an.playState !== 'paused') continue;
          const end = an.effect && an.effect.getComputedTiming().endTime;
          const t = (an.currentTime || 0) + dt;
          if (end != null && end !== Infinity && t >= end) an.finish(); else an.currentTime = t;
        }
        this._frame();
      }, 1000 / fps);
    }

    _frame() {
      if (this._dead) return;
      const t = performance.now() / 1000;
      const a = this.act, m = this.mood;
      let tx = 0, ty = 0;
      if (m === 'dizzy' || m === 'held') { tx = Math.sin(t * 7) * 0.5; ty = Math.cos(t * 5) * 0.25; }
      else if (m === 'happy' || m === 'love' || m === 'laugh' || m === 'excited') { tx = 0; ty = -0.1; }
      else if (a === 'watching') { tx = -0.82; ty = 0.5; }
      else if (a === 'coding') { const p = (t % 2.6) / 2.6; tx = -0.75 + p * 1.5; ty = 0.5 + (Math.floor(t / 2.6) % 3) * 0.15; }
      else if (a === 'working') { tx = -0.2 + Math.sin(t * 1.1) * 0.25; ty = 0.85; }
      else if (a === 'gaming') { tx = Math.sin(t * 2.2) * 0.2; ty = 0.55; }
      else if (a === 'browsing') { tx = 0.4 + Math.sin(t * 1.05) * 0.5; ty = Math.sin(t * 0.7) * 0.3; }
      else if (a === 'music' || a === 'sleeping') { tx = 0; ty = 0; }
      else if (t - this._lastLook < 6) { tx = this.lookIn.x; ty = this.lookIn.y; }
      else { tx = Math.sin(t * 0.5) * 0.3; ty = Math.sin(t * 0.37) * 0.18; }
      if (this._idleLook && t < this._idleLook.until && !m) { tx = this._idleLook.x; ty = this._idleLook.y; }
      const speed = Math.hypot(this.vel.x, this.vel.y);
      if (speed > 220 && !m && a !== 'sleeping') { tx = this.vel.x / speed * 0.85; ty = -this.vel.y / speed * 0.6; } // look where it's flying
      if (this.o.still) { tx = 0; ty = 0; }

      const f = 30 / this._fps();                     // smoothing below is tuned per 30 fps frame
      const k = 1 - Math.pow(1 - (a === 'coding' && !m ? 0.23 : 0.17), f);
      this.lookCur.x += (tx - this.lookCur.x) * k;
      this.lookCur.y += (ty - this.lookCur.y) * k;
      const face = `translate(${(this.lookCur.x * 20).toFixed(1)}px,${(this.lookCur.y * 15).toFixed(1)}px)`;
      if (face !== this._faceT) { this._faceT = face; this.face.style.transform = face; }

      const targetTilt = clamp(this.vel.x * 0.03, -12, 12);
      this.tiltCur += (targetTilt - this.tiltCur) * (1 - Math.pow(0.85, f));
      const tilt = `rotate(${this.tiltCur.toFixed(1)}deg)`;
      if (tilt !== this._tiltT) { this._tiltT = tilt; this.tilt.style.transform = tilt; }
    }

    _moodFx(m) {
      const burst = (kind, n, o = {}) => {
        for (let i = 0; i < n; i++) {
          const ang = (i / n) * Math.PI * 2 + rand(-0.2, 0.2), r = rand(170, 250);
          this.spawn(kind, 590, 380, Object.assign({ dx: Math.cos(ang) * r, dy: Math.sin(ang) * r * 0.8, s1: rand(0.5, 0.85), dur: 900 }, o));
        }
      };
      switch (m) {
        case 'happy': burst('star', 7); break;
        case 'excited': burst('star', 4, { s1: 0.5 }); break;
        case 'combo': burst('star', 5); break;
        case 'love':
          for (let i = 0; i < 5; i++) this._later(() => this.spawn('heart', rand(480, 700), 300, { dy: -rand(170, 250), dx: rand(-90, 90), s1: rand(0.8, 1.2), dur: 1500 }), i * 140);
          break;
        case 'surprised':
        case 'bug':
          this.spawn('text', 790, 190, { text: '!', size: 120, dy: -30, dx: 0, rot: 8, dur: 1000, cls: m === 'bug' ? 'alert' : '' });
          break;
        case 'curious': this.spawn('text', 790, 190, { text: '?', size: 110, dy: -40, dx: 10, rot: 12, dur: 1400 }); break;
        case 'idea': this.spawn('bulb', 590, 20, { dy: -20, dx: 0, rot: 0, s0: 0.2, s1: 1, dur: 1500 }); break;
        case 'fixed': this.spawn('text', 790, 200, { text: '✓', size: 96, dy: -50, dx: 0, rot: 0, dur: 1200, cls: 'gold' }); break;
        case 'laugh':
          ['ha', 'ha!'].forEach((txt, i) => this._later(() => this.spawn('text', i ? 840 : 350, i ? 250 : 270, { text: txt, size: 56, dy: -70, dx: i ? 30 : -30, dur: 1100 }), i * 260));
          break;
        case 'dizzy':
          for (let i = 0; i < 3; i++) {
            const frames = [];
            for (let s = 0; s <= 12; s++) {
              const ang = (s / 12) * Math.PI * 2 + (i * Math.PI * 2) / 3;
              frames.push({ transform: `translate(${Math.cos(ang) * 190}px,${Math.sin(ang) * 46}px) scale(.55)`, opacity: s === 12 ? 0 : 1 });
            }
            this.spawn('star', 590, 150, { frames, dur: 1200, iter: 2, ease: 'linear' });
          }
          break;
        case 'yawn': this.spawn('text', 720, 300, { text: '~', size: 60, dy: -50, dx: 30, dur: 1400 }); break;
        case 'wink': this.spawn('star', 690, 380, { dx: 60, dy: -60, s1: 0.5, dur: 800 }); break;
        case 'stretch': this.spawn('text', 760, 250, { text: 'mmmh~', size: 44, dy: -50, dx: 20, dur: 1500, rot: 0 }); break;
        case 'jolt': this.spawn('text', 780, 200, { text: '!?', size: 80, dy: -30, dx: 0, rot: 8, dur: 800 }); break;
        case 'yum':
          this.spawn('text', 800, 230, { text: pick(['yum!', 'nom nom', 'mmm!']), size: 50, dy: -60, dx: 20, dur: 1500, rot: 0 });
          this.spawn('text', 640, 560, { text: '💧', cls: 'emoji', size: 34, dx: 4, dy: 60, s0: 0.6, s1: 0.8, dur: 1200, rot: 0 });
          break;
        case 'wow': this.spawn('text', 800, 220, { text: pick(['wow!', 'ooh!', 'whoa']), size: 54, dy: -60, dx: 20, dur: 1400, rot: 0 }); burst('star', 4, { s1: 0.5 }); break;
        case 'camera':
          this.spawn('puff', 600, 420, { r: 160, dx: 0, dy: 0, s0: 0.4, s1: 1.6, rot: 0, dur: 450, ease: 'ease-out' });
          this.spawn('text', 830, 260, { text: '📸', cls: 'emoji', size: 64, dy: -50, dx: 10, dur: 1200 });
          break;
        case 'cheer': this.spawn('text', 590, 60, { text: pick(['GOAL!', 'YES!', 'WOO!']), size: 70, dy: -40, dx: 0, rot: 0, dur: 1500, cls: 'gold' }); burst('star', 6); break;
        case 'scared': this.spawn('text', 820, 230, { text: pick(['eek!', '😱']), cls: 'emoji', size: 60, dy: -40, dx: 10, dur: 1400 }); break;
        case 'aww':
          for (let i = 0; i < 3; i++) this._later(() => this.spawn('heart', rand(500, 690), 330, { dy: -rand(150, 220), dx: rand(-70, 70), s1: rand(0.7, 1), dur: 1500 }), i * 180);
          this.spawn('text', 810, 230, { text: 'aww', size: 52, dy: -50, dx: 10, dur: 1500, rot: 0 });
          break;
        case 'headbang': this.spawn('text', 830, 260, { text: '🤘', cls: 'emoji', size: 64, dy: -60, dx: 20, dur: 1600 }); break;
        case 'twirl': burst('star', 6, { s1: 0.55 }); break;
        case 'airguitar':
          for (let i = 0; i < 4; i++) this._later(() => this.spawn('text', rand(300, 420), rand(380, 460), { text: pick(['⚡', '♫']), cls: i % 2 ? 'emoji' : 'gold', size: 50, dy: -rand(80, 140), dx: -rand(20, 80), dur: 1100 }), i * 450);
          break;
        case 'drums':
          for (let i = 0; i < 6; i++) this._later(() => this.spawn('text', i % 2 ? 720 : 470, 690, { text: pick(['tk', 'ba', 'dum']), size: 36, dy: -rand(50, 90), dx: (i % 2 ? 1 : -1) * rand(20, 50), dur: 800, rot: 0 }), i * 330);
          break;
        case 'sway': for (let i = 0; i < 2; i++) this._later(() => this.spawn('heart', rand(520, 680), 300, { dy: -rand(150, 200), dx: rand(-60, 60), s1: 0.8, dur: 1700 }), i * 900); break;
        case 'belt':
          for (let i = 0; i < 5; i++) this._later(() => this.spawn('text', rand(480, 700), 240, { text: pick(['♪', '♫', '♬']), size: rand(56, 80), cls: 'gold', dy: -rand(160, 240), dx: rand(-140, 140), dur: 1500 }), i * 120);
          break;
        default: break;
      }
    }

    spawn(kind, x, y, o = {}) {
      if (this.o.static || this._dead) return null;
      const g = svgEl('g', { transform: `translate(${x},${y})`, class: 'fx' });
      let shape;
      switch (kind) {
        case 'text': shape = svgEl('text', { class: `fx-text ${o.cls || ''}`, 'font-size': o.size || 56 }, o.text); break;
        case 'heart': shape = svgEl('path', { d: HEART, class: 'fx-heart' }); break;
        case 'star': shape = svgEl('path', { d: STAR4, class: 'fx-star' }); break;
        case 'puff': shape = svgEl('circle', { r: o.r || 22, class: 'fx-puff' }); break;
        case 'kernel': shape = svgEl('circle', { r: 13, class: 'fx-kernel' }); break;
        case 'bulb':
          shape = svgEl('g', { class: 'fx-bulb' });
          shape.appendChild(svgEl('path', { class: 'bulb-rays', d: 'M0,-92 V-74 M-62,-66 L-50,-54 M62,-66 L50,-54 M-84,-12 H-66 M84,-12 H66' }));
          shape.appendChild(svgEl('circle', { class: 'bulb-glass', cx: 0, cy: -12, r: 40 }));
          shape.appendChild(svgEl('rect', { class: 'bulb-base', x: -18, y: 24, width: 36, height: 26, rx: 7 }));
          break;
        default: return null;
      }
      g.appendChild(shape);
      this.fx.appendChild(g);
      shape.style.transformBox = 'fill-box';
      shape.style.transformOrigin = 'center';
      const dx = o.dx ?? rand(-30, 30), dy = o.dy ?? -140, s0 = o.s0 ?? 0.3, s1 = o.s1 ?? 1, rot = o.rot ?? rand(-25, 25);
      const frames = o.frames || [
        { transform: `translate(0px,0px) scale(${s0}) rotate(0deg)`, opacity: 0 },
        { transform: `translate(${dx * 0.25}px,${dy * 0.25}px) scale(${s1}) rotate(${rot * 0.3}deg)`, opacity: 1, offset: 0.2 },
        { transform: `translate(${dx}px,${dy}px) scale(${s1 * 0.85}) rotate(${rot}deg)`, opacity: 0 },
      ];
      const anim = shape.animate(frames, { duration: o.dur || 1600, easing: o.ease || 'cubic-bezier(.2,.65,.35,1)', iterations: o.iter || 1, fill: 'forwards' });
      anim.onfinish = () => g.remove();
      return g;
    }
  }

  Wingy.ACTS = ACTS;
  global.Wingy = Wingy;
})(window);
