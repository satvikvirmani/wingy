/* The scroll story at the top of the page: a 3D Wingy, modelled from the character's own outline paths,
   flies onto a MacBook whose lid opens as you scroll, then reacts to what is on its screen. */
import * as THREE from 'three';
import { SVGLoader } from '../assets/three/SVGLoader.js';
import { RoundedBoxGeometry } from '../assets/three/RoundedBoxGeometry.js';
import { RoomEnvironment } from '../assets/three/RoomEnvironment.js';

const story = document.querySelector('.story');
const canvas = story && story.querySelector('.story__canvas');
const still = matchMedia('(prefers-reduced-motion: reduce)').matches;

function hasGL() {
  try { const c = document.createElement('canvas'); return !!(c.getContext('webgl2') || c.getContext('webgl')); } catch { return false; }
}
if (!story || !canvas || still || !hasGL()) {
  story && story.classList.add('story--static');
} else {
  start();
}

function start() {
  story.classList.add('story--live');

  // ---------- the character's paths (the same ones the 2D rig draws), flipped so y points up ----------
  const P = {
    head: 'M310,302 Q400,326 468,356 L442,165 Q500,250 578,290 Q636,236 685,152 Q690,260 700,346 Q790,322 872,278 C850,342 802,420 760,482 C712,552 642,588 592,588 C540,588 482,524 452,456 C420,392 362,334 310,302 Z',
    halo: 'M493,136 Q503,131 502,124 C496,70 662,64 654,122 Q654,131 664,133',
    handL: 'M262,565 C300,555 325,575 318,605 C312,630 290,640 272,650 C270,690 262,725 252,742 C240,748 230,738 234,725 C238,690 236,650 236,620 C234,590 240,570 262,565 Z',
    handR: 'M845,530 C880,515 920,545 930,580 C950,610 975,635 988,655 C995,668 980,675 970,668 C950,650 930,630 910,612 C880,612 845,590 838,560 C836,545 838,535 845,530 Z',
    earring: 'M420,430 C402,432 386,452 390,474 C394,494 416,494 420,476 M406,438 C399,450 399,464 405,476',
    band: 'M441,398 C418,186 772,168 751,388',
  };
  const CX = 590, CY = 430;                      // the body's centre in art coordinates
  const flip = (d) => { let i = 0; return d.replace(/-?\d+(\.\d+)?/g, (n) => (i++ % 2 ? String(CY - +n) : String(+n - CX))); };
  const loader = new SVGLoader();
  const parse = (d) => loader.parse(`<svg xmlns="http://www.w3.org/2000/svg"><path d="${flip(d)}"/></svg>`).paths[0];
  const shapes = (d) => SVGLoader.createShapes(parse(d));
  const tubes = (d, r, mat) => {
    const g = new THREE.Group();
    parse(d).subPaths.forEach((sp) => {
      const pts = sp.getPoints(48).map((p) => new THREE.Vector3(p.x, p.y, 0));
      const curve = new THREE.CatmullRomCurve3(pts);
      g.add(new THREE.Mesh(new THREE.TubeGeometry(curve, 96, r, 12, false), mat));
      [pts[0], pts[pts.length - 1]].forEach((e) => { const cap = new THREE.Mesh(new THREE.SphereGeometry(r, 16, 12), mat); cap.position.copy(e); g.add(cap); });
    });
    return g;
  };

  // ---------- renderer, camera, light ----------
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true });
  renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.05;
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  const scene = new THREE.Scene();
  const pmrem = new THREE.PMREMGenerator(renderer);
  scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
  const camera = new THREE.PerspectiveCamera(32, 1, 0.1, 100);
  const key = new THREE.DirectionalLight(0xfff1e6, 2.2); key.position.set(4, 6, 8); scene.add(key);
  const rim = new THREE.DirectionalLight(0xff8a70, 2.6); rim.position.set(-6, 3, -5); scene.add(rim);
  scene.add(new THREE.AmbientLight(0xffffff, 0.35));

  // ---------- materials ----------
  const ink = new THREE.MeshPhysicalMaterial({ color: 0x151110, roughness: 0.32, metalness: 0, clearcoat: 1, clearcoatRoughness: 0.12 });
  const cream = new THREE.MeshPhysicalMaterial({ color: 0xf4ead8, roughness: 0.25, clearcoat: 0.6 });
  const outline = new THREE.MeshBasicMaterial({ color: 0xeab6a4, side: THREE.BackSide });
  const gold = new THREE.MeshStandardMaterial({ color: 0xe2a33a, metalness: 1, roughness: 0.22 });
  const red = new THREE.MeshPhysicalMaterial({ color: 0xc8432f, roughness: 0.3, clearcoat: 1, clearcoatRoughness: 0.1 });
  const alu = new THREE.MeshStandardMaterial({ color: 0xd4d6da, metalness: 0.85, roughness: 0.32 });
  const darkAlu = new THREE.MeshStandardMaterial({ color: 0x2a2b2e, metalness: 0.4, roughness: 0.6 });

  // ---------- Wingy ----------
  const wingy = new THREE.Group();               // world placement
  const body = new THREE.Group(); body.scale.setScalar(0.01); wingy.add(body);
  const DEPTH = 70, BEV = 34;
  const headGeo = new THREE.ExtrudeGeometry(shapes(P.head), { depth: DEPTH, bevelEnabled: true, bevelThickness: BEV, bevelSize: 20, bevelSegments: 10, curveSegments: 40 });
  headGeo.translate(0, 0, -DEPTH / 2);
  const head = new THREE.Mesh(headGeo, ink); body.add(head);
  const rimMesh = new THREE.Mesh(headGeo, outline); rimMesh.scale.set(1.035, 1.035, 1.06); rimMesh.position.y = 4; body.add(rimMesh);
  const FRONT = DEPTH / 2 + BEV;
  const eyes = new THREE.Group(); body.add(eyes);
  const eyeL = new THREE.Mesh(new THREE.SphereGeometry(1, 32, 24), cream); eyeL.scale.set(28, 56, 14); eyeL.position.set(535 - CX, CY - 435, FRONT - 6);
  const eyeR = new THREE.Mesh(new THREE.SphereGeometry(1, 32, 24), cream); eyeR.scale.set(32, 56, 14); eyeR.position.set(630 - CX, CY - 433, FRONT - 6);
  eyes.add(eyeL, eyeR);
  const halo = tubes(P.halo, 9, ink); halo.rotation.x = -0.35; body.add(halo);
  const haloGlow = tubes(P.halo, 15, new THREE.MeshBasicMaterial({ color: 0xffd9a0, transparent: true, opacity: 0.18 })); halo.add(haloGlow);
  const earring = tubes(P.earring, 6, gold); earring.position.z = 30; body.add(earring);
  const hand = (d, px, py) => {
    const pivot = new THREE.Group(); pivot.position.set(px - CX, CY - py, 0);
    const g = new THREE.ExtrudeGeometry(shapes(d), { depth: 26, bevelEnabled: true, bevelThickness: 14, bevelSize: 8, bevelSegments: 6, curveSegments: 24 });
    g.translate(-(px - CX), -(CY - py), -13);
    pivot.add(new THREE.Mesh(g, ink)); body.add(pivot); return pivot;
  };
  const handL = hand(P.handL, 290, 590), handR = hand(P.handR, 860, 560);

  // props: headphones, a bowl of ramen, a tiny laptop
  const props = {};
  props.music = new THREE.Group();
  props.music.add(tubes(P.band, 16, red));
  [[440, 418], [752, 408]].forEach(([x, y]) => { const cup = new THREE.Mesh(new RoundedBoxGeometry(76, 116, 90, 6, 26), red); cup.position.set(x - CX + (x < 600 ? -14 : 14), CY - y, 0); props.music.add(cup); });
  props.music.position.z = 84;
  props.food = new THREE.Group();
  {
    const prof = []; for (let i = 0; i <= 16; i++) { const a = (i / 16) * Math.PI / 2; prof.push(new THREE.Vector2(Math.sin(a) * 120 + 4, -Math.cos(a) * 80)); }
    const bowl = new THREE.Mesh(new THREE.LatheGeometry(prof, 48), new THREE.MeshPhysicalMaterial({ color: 0xf4ead8, roughness: 0.3, clearcoat: 1, side: THREE.DoubleSide }));
    const stripe = new THREE.Mesh(new THREE.TorusGeometry(112, 6, 10, 64), red); stripe.rotation.x = Math.PI / 2; stripe.position.y = -22;
    const soup = new THREE.Mesh(new THREE.CircleGeometry(116, 48), new THREE.MeshStandardMaterial({ color: 0xd98a3a, roughness: 0.4 })); soup.rotation.x = -Math.PI / 2; soup.position.y = -8;
    const egg = new THREE.Mesh(new THREE.SphereGeometry(30, 24, 16), cream); egg.scale.set(1, 0.5, 1); egg.position.set(40, -4, 20);
    const yolk = new THREE.Mesh(new THREE.SphereGeometry(14, 16, 12), gold); yolk.position.set(40, 8, 20); yolk.scale.set(1, 0.5, 1);
    const stick = (x) => { const s = new THREE.Mesh(new THREE.CylinderGeometry(4, 4, 300, 8), new THREE.MeshStandardMaterial({ color: 0x8a5a33, roughness: 0.6 })); s.position.set(x, 60, -10); s.rotation.z = -0.5; return s; };
    props.food.add(bowl, stripe, soup, egg, yolk, stick(-20), stick(10));
    props.food.position.set(380 - CX, CY - 660, 110); props.food.rotation.x = 0.35;
  }
  function laptop(w, d, t, lidT) {
    const g = new THREE.Group();
    const base = new THREE.Mesh(new RoundedBoxGeometry(w, t, d, 4, t * 0.45), alu); g.add(base);
    const keys = new THREE.Mesh(new THREE.PlaneGeometry(w * 0.84, d * 0.46), darkAlu); keys.rotation.x = -Math.PI / 2; keys.position.set(0, t / 2 + 0.001 * w, -d * 0.12); g.add(keys);
    const pad = new THREE.Mesh(new THREE.PlaneGeometry(w * 0.3, d * 0.22), new THREE.MeshStandardMaterial({ color: 0xc4c6ca, metalness: 0.6, roughness: 0.4 })); pad.rotation.x = -Math.PI / 2; pad.position.set(0, t / 2 + 0.001 * w, d * 0.3); g.add(pad);
    const lid = new THREE.Group(); lid.position.set(0, t / 2, -d / 2); g.add(lid);
    const shell = new THREE.Mesh(new RoundedBoxGeometry(w, d * 0.95, lidT, 4, lidT * 0.45), alu); shell.position.set(0, d * 0.475, -lidT / 2); lid.add(shell);
    const bezel = new THREE.Mesh(new THREE.PlaneGeometry(w * 0.98, d * 0.93), new THREE.MeshStandardMaterial({ color: 0x0b0b0c, roughness: 0.3 })); bezel.position.set(0, d * 0.475, 0.002 * w); lid.add(bezel);
    return { g, lid, base };
  }
  props.coding = new THREE.Group();
  { const mini = laptop(330, 230, 16, 10); mini.lid.rotation.x = -0.25; mini.g.position.set(10, CY - 660, 170); mini.g.rotation.x = 0.55; props.coding.add(mini.g); }
  Object.values(props).forEach((g) => { g.scale.setScalar(0.0001); body.add(g); });
  scene.add(wingy);

  // ---------- the MacBook ----------
  const mac = laptop(6.4, 4.4, 0.2, 0.12);
  scene.add(mac.g);
  const screenCanvas = document.createElement('canvas'); screenCanvas.width = 1280; screenCanvas.height = 820;
  const sctx = screenCanvas.getContext('2d');
  const screenTex = new THREE.CanvasTexture(screenCanvas); screenTex.colorSpace = THREE.SRGBColorSpace; screenTex.anisotropy = 8;
  const screen = new THREE.Mesh(new THREE.PlaneGeometry(6.4 * 0.94, 4.4 * 0.86), new THREE.MeshBasicMaterial({ map: screenTex, toneMapped: false }));
  screen.position.set(0, 4.4 * 0.475, 0.02); mac.lid.add(screen);
  let screenMode = '';
  function drawScreen(mode) {
    if (mode === screenMode) return; screenMode = mode;
    const c = sctx, W = 1280, H = 820;
    const g = c.createRadialGradient(W * 0.2, 0, 10, W * 0.3, H * 0.3, W * 1.1);
    g.addColorStop(0, '#e7b9a6'); g.addColorStop(0.5, '#c8432f'); g.addColorStop(1, '#7b2a1f');
    c.fillStyle = g; c.fillRect(0, 0, W, H);
    c.fillStyle = 'rgba(255,255,255,.55)'; c.fillRect(0, 0, W, 40);
    c.fillStyle = '#1d1d1f'; c.font = '600 22px -apple-system, system-ui, sans-serif';
    const app = { desk: 'Finder', food: 'Safari', music: 'Music', coding: 'Xcode' }[mode];
    c.fillText(app, 56, 28); c.font = '22px -apple-system, system-ui, sans-serif'; c.fillText('File    Edit    View', 56 + c.measureText(app).width + 60, 28);
    c.beginPath(); c.arc(28, 20, 9, 0, 7); c.fill();
    c.fillText('Tue 9:41', W - 110, 28);
    if (mode === 'desk') return void (screenTex.needsUpdate = true);
    const x = 70, y = 90, w = 720, h = mode === 'music' ? 240 : 470;
    c.save(); c.shadowColor = 'rgba(0,0,0,.35)'; c.shadowBlur = 40; c.shadowOffsetY = 16;
    c.fillStyle = '#fbfaf8'; roundRect(c, x, y, w, h, 22); c.fill(); c.restore();
    c.fillStyle = '#efece8'; roundRect(c, x, y, w, 46, [22, 22, 0, 0]); c.fill();
    ['#ff5f57', '#febc2e', '#28c840'].forEach((col, i) => { c.fillStyle = col; c.beginPath(); c.arc(x + 28 + i * 26, y + 23, 8, 0, 7); c.fill(); });
    c.fillStyle = '#6e6e73'; c.font = '20px -apple-system, system-ui, sans-serif';
    c.fillText({ food: 'youtube.com', music: 'Music', coding: 'Mover.swift' }[mode], x + 120, y + 30);
    if (mode === 'food') {
      const vg = c.createLinearGradient(x, y + 46, x + w, y + 380); vg.addColorStop(0, '#3b2a22'); vg.addColorStop(0.5, '#8a4b2c'); vg.addColorStop(1, '#e2a35a');
      c.fillStyle = vg; c.fillRect(x, y + 46, w, 330);
      c.fillStyle = '#ff0033'; roundRect(c, x + w / 2 - 50, y + 180, 100, 70, 18); c.fill();
      c.fillStyle = '#fff'; c.beginPath(); c.moveTo(x + w / 2 - 14, y + 198); c.lineTo(x + w / 2 + 22, y + 215); c.lineTo(x + w / 2 - 14, y + 232); c.fill();
      c.fillStyle = '#ff0033'; c.fillRect(x, y + 370, w * 0.42, 6);
      c.fillStyle = '#1d1d1f'; c.font = '600 28px -apple-system, system-ui, sans-serif'; c.fillText('Street food in Osaka: 12 bowls of ramen', x + 24, y + 420);
      c.fillStyle = '#6e6e73'; c.font = '20px -apple-system, system-ui, sans-serif'; c.fillText('Food channel · 2.1M views', x + 24, y + 450);
    } else if (mode === 'music') {
      const ag = c.createLinearGradient(x + 30, y + 70, x + 190, y + 230); ag.addColorStop(0, '#ffcf6b'); ag.addColorStop(0.6, '#ff6f61'); ag.addColorStop(1, '#c8432f');
      c.fillStyle = ag; roundRect(c, x + 30, y + 70, 150, 150, 16); c.fill();
      c.fillStyle = '#1d1d1f'; c.font = '600 32px -apple-system, system-ui, sans-serif'; c.fillText('Sunny Side of the Screen', x + 210, y + 125);
      c.fillStyle = '#6e6e73'; c.font = '24px -apple-system, system-ui, sans-serif'; c.fillText('The Wingtips', x + 210, y + 160);
      c.fillStyle = '#e2dfdb'; roundRect(c, x + 210, y + 190, 420, 8, 4); c.fill(); c.fillStyle = '#fa2d48'; roundRect(c, x + 210, y + 190, 180, 8, 4); c.fill();
    } else if (mode === 'coding') {
      const lines = [['#8a8a8a', '// Wingy rests, then picks a maneuver'], ['#ad3da4', 'switch maneuver {'], ['#ad3da4', 'case .hop:'], ['#1d1d1f', '    path = hopPath(height: 180)'],
        ['#ad3da4', 'case .loop:'], ['#1d1d1f', '    path = loopPath(loops: 2)'], ['#ad3da4', 'case .dash:'], ['#1d1d1f', '    pathSpeed = 1150'], ['#1d1d1f', '}']];
      c.font = '24px "IBM Plex Mono", ui-monospace, monospace';
      lines.forEach(([col, s], i) => { c.fillStyle = col; c.fillText(s, x + 30, y + 100 + i * 40); });
    }
    screenTex.needsUpdate = true;
  }
  function roundRect(c, x, y, w, h, r) { c.beginPath(); c.roundRect(x, y, w, h, r); }
  drawScreen('desk');

  // ---------- story timeline (p = scroll progress through the pinned section) ----------
  const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x));
  const prog = (p, a, b) => clamp((p - a) / (b - a));
  const ease = (t) => (t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2);
  const lerp = (a, b, t) => a + (b - a) * t;
  const V = (x, y, z) => new THREE.Vector3(x, y, z);
  const lines = [...story.querySelectorAll('[data-in]')];
  const STAGES = [['food', 0.6, 0.7], ['music', 0.7, 0.8], ['coding', 0.8, 0.9]];
  const perchLocal = V(1.85, 0.95, 0.75);          // in the lid's frame: bottom-right of the display, just in front
  let pointer = { x: 0, y: 0 }, look = { x: 0, y: 0 };
  addEventListener('pointermove', (e) => { pointer.x = e.clientX / innerWidth * 2 - 1; pointer.y = e.clientY / innerHeight * 2 - 1; }, { passive: true });

  function progress() {
    const r = story.getBoundingClientRect();
    return clamp(-r.top / Math.max(1, r.height - innerHeight));
  }
  function resize() {
    const w = canvas.clientWidth, h = canvas.clientHeight;
    renderer.setSize(w, h, false); camera.aspect = w / h; camera.updateProjectionMatrix();
  }
  addEventListener('resize', resize); resize();

  let visible = true, blinkAt = 2, mood = '';
  new IntersectionObserver(([e]) => { visible = e.isIntersecting; }).observe(story);
  const clock = new THREE.Clock();
  const narrow = () => innerWidth < 760;

  function frame() {
    requestAnimationFrame(frame);
    if (!visible) return;
    const t = clock.getElapsedTime();
    const p = progress();
    const small = narrow();

    // text lines fade and rise in their own ranges
    lines.forEach((el) => {
      const a = +el.dataset.in, b = +el.dataset.out;
      const i = a <= 0 ? 1 : ease(prog(p, a, a + 0.05)), o = ease(prog(p, b - 0.05, b));
      const op = b >= 1 ? i : Math.min(i, 1 - o);
      el.style.opacity = op; el.style.transform = `translateY(${(1 - i) * 40 - o * 40}px) scale(${0.96 + 0.04 * i})`;
      el.style.visibility = op > 0.01 ? 'visible' : 'hidden';
    });

    // the MacBook: rises in, then its lid opens
    const rise = ease(prog(p, 0.3, 0.45));
    const open = ease(prog(p, 0.4, 0.58));
    mac.g.position.set(0, lerp(-9, -1.6, rise), 0);
    mac.g.rotation.x = lerp(0.5, 0.12, rise);
    mac.g.rotation.y = lerp(-0.6, 0, rise);
    mac.lid.rotation.x = lerp(Math.PI / 2 - 0.02, -0.2, open);   // closed lies flat on the base, open leans back
    mac.g.updateMatrixWorld(true);

    // camera: frames the laptop, pushes in on Wingy for the reactions, then a slow orbit at the end
    const orbit = ease(prog(p, 0.9, 1)) * 0.5;
    const camDist = small ? 21 : 16;
    const settle = ease(prog(p, 0.3, 0.55));
    const camPos = V(Math.sin(orbit) * camDist, lerp(0.6, 2.6, settle), Math.cos(orbit) * camDist);
    const camLook = V(0, lerp(0, 1.4, settle), 0);
    const focus = ease(prog(p, 0.58, 0.64)) * (1 - ease(prog(p, 0.88, 0.94)));
    const perchW = mac.lid.localToWorld(perchLocal.clone());
    camPos.lerp(perchW.clone().add(V(small ? 0.2 : -1.2, 1.0, small ? 8 : 6.5)), focus);
    camLook.lerp(perchW.clone().add(V(small ? 0 : -1.3, 0.55, 0)), focus);
    camLook.y += ease(prog(p, 0.9, 1)) * 1.1;            // leave room for the closing line above the laptop
    camera.position.copy(camPos);
    camera.lookAt(camLook);

    // Wingy: big in the hero, a loop-the-loop, then a flight onto the display
    look.x += (pointer.x - look.x) * 0.06; look.y += (pointer.y - look.y) * 0.06;
    const heroPos = small ? V(0, -2.0, 0) : V(1.9, -0.3, 0);
    const loopT = prog(p, 0.12, 0.32);
    const loopPos = V(heroPos.x * (1 - loopT) + Math.sin(loopT * Math.PI * 2) * 1.6, heroPos.y - Math.sin(loopT * Math.PI) * 1.1, Math.cos(loopT * Math.PI * 2) * 1.2 - 1.2);
    const perch = mac.lid.localToWorld(perchLocal.clone());
    const fly = ease(prog(p, 0.42, 0.6));
    const pos = loopPos.clone().lerp(perch, fly);
    pos.y += Math.sin(fly * Math.PI) * 1.4 + Math.sin(t * 2.1) * lerp(0.12, 0.05, fly);
    wingy.position.copy(pos);
    const s = lerp(small ? 0.42 : 0.6, 0.2, fly);
    wingy.scale.setScalar(s);
    const spin = ease(loopT) * Math.PI * 2;
    wingy.rotation.set(-look.y * 0.18 * (1 - fly) + Math.sin(t * 1.3) * 0.03, spin + look.x * 0.45 * (1 - fly) - 0.25 * fly, Math.sin(t * 1.7) * 0.04 + Math.sin(loopT * Math.PI) * 0.4);

    // what is on the screen, and Wingy's matching prop
    const stage = STAGES.find(([, a, b]) => p >= a && p < b);
    drawScreen(stage ? stage[0] : 'desk');
    const want = stage ? stage[0] : '';
    for (const [k, g] of Object.entries(props)) {
      const target = k === want ? 1 : 0.0001;
      g.scale.setScalar(g.scale.x + (target - g.scale.x) * 0.18);
    }
    if (want !== mood) { mood = want; }

    // the rig: halo bob, hands, eyes, blink
    halo.position.y = Math.sin(t * 2.4) * 8 + 6;
    halo.rotation.z = Math.sin(t * 1.2) * 0.05;
    const bounce = mood === 'music' ? Math.abs(Math.sin(t * 6)) : 0;
    body.position.y = bounce * 0.18;
    body.rotation.z = mood === 'music' ? Math.sin(t * 3) * 0.08 : 0;
    handL.rotation.z = Math.sin(t * 2.2) * 0.12 + (mood === 'coding' ? Math.sin(t * 22) * 0.12 : 0) + (p < 0.12 ? Math.sin(t * 5) * 0.25 : 0);
    handR.rotation.z = -Math.sin(t * 2.2 + 1) * 0.12 + (mood === 'coding' ? Math.sin(t * 22 + 2) * 0.12 : 0) + (mood === 'food' ? Math.sin(t * 4) * 0.2 : 0);
    eyes.position.set(look.x * 14 * (1 - fly), -look.y * 10 * (1 - fly), 0);
    if (t > blinkAt) { const k = t - blinkAt; const sy = k < 0.13 ? 1 - Math.sin(k / 0.13 * Math.PI) * 0.9 : 1; eyeL.scale.y = eyeR.scale.y = 56 * sy; if (k >= 0.13) blinkAt = t + 2.5 + Math.random() * 3; }
    if (mood === 'coding' || mood === 'food') { eyeL.scale.y = eyeR.scale.y = mood === 'coding' ? 40 : 56; }

    renderer.render(scene, camera);
  }
  frame();
}
