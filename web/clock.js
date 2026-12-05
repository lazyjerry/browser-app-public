// 離線時鐘：three.js 從 APP 內嵌的 vendor/ 載入，不需要網路。
import * as THREE from './vendor/three.module.min.js';

const PALETTES = {
  light: { dial: 0xffffff, rim: 0x1c1c1a, mark: 0x2a2a27, minor: 0x9a9993, hand: 0x1c1c1a, second: 0xd1453b, cap: 0x1c1c1a },
  dark: { dial: 0x1f1f1d, rim: 0xd9d8d2, mark: 0xecebe6, minor: 0x5f5e59, hand: 0xecebe6, second: 0xf0675d, cap: 0xecebe6 },
};

const DIAL_RADIUS = 2.6;

export function startClock(canvas) {
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(35, 1, 0.1, 100);

  scene.add(new THREE.AmbientLight(0xffffff, 1.4));
  const key = new THREE.DirectionalLight(0xffffff, 2.2);
  key.position.set(3, 5, 8);
  scene.add(key);
  const fill = new THREE.DirectionalLight(0xffffff, 0.6);
  fill.position.set(-6, -2, 4);
  scene.add(fill);

  const mats = {};
  for (const name of Object.keys(PALETTES.light)) {
    mats[name] = new THREE.MeshStandardMaterial({ roughness: name === 'dial' ? 0.85 : 0.45, metalness: name === 'rim' ? 0.35 : 0.05 });
  }

  const clock = new THREE.Group();
  scene.add(clock);

  const dial = new THREE.Mesh(new THREE.CylinderGeometry(DIAL_RADIUS, DIAL_RADIUS, 0.3, 128), mats.dial);
  dial.rotation.x = Math.PI / 2;
  dial.position.z = -0.15;
  clock.add(dial);

  const rim = new THREE.Mesh(new THREE.TorusGeometry(DIAL_RADIUS, 0.09, 24, 160), mats.rim);
  clock.add(rim);

  // 60 個刻度：整點較粗長，3/6/9/12 再加粗。
  for (let i = 0; i < 60; i++) {
    const hour = i % 5 === 0;
    const quarter = i % 15 === 0;
    const w = quarter ? 0.16 : hour ? 0.09 : 0.03;
    const h = hour ? 0.42 : 0.14;
    const tick = new THREE.Mesh(new THREE.BoxGeometry(w, h, 0.06), hour ? mats.mark : mats.minor);
    const angle = (i / 60) * Math.PI * 2;
    const r = DIAL_RADIUS - 0.22 - h / 2;
    tick.position.set(Math.sin(angle) * r, Math.cos(angle) * r, 0.03);
    tick.rotation.z = -angle;
    clock.add(tick);
  }

  // 指針做成「樞紐 group + 偏移的 mesh」，轉 group 就是繞中心轉。
  const makeHand = (width, length, tail, depth, z, mat) => {
    const pivot = new THREE.Group();
    const mesh = new THREE.Mesh(new THREE.BoxGeometry(width, length + tail, depth), mat);
    mesh.position.y = (length - tail) / 2;
    pivot.position.z = z;
    pivot.add(mesh);
    clock.add(pivot);
    return pivot;
  };
  const hourHand = makeHand(0.16, 1.35, 0.25, 0.07, 0.08, mats.hand);
  const minuteHand = makeHand(0.1, 2.0, 0.3, 0.06, 0.15, mats.hand);
  const secondHand = makeHand(0.035, 2.15, 0.55, 0.04, 0.21, mats.second);

  const cap = new THREE.Mesh(new THREE.CylinderGeometry(0.13, 0.13, 0.12, 48), mats.cap);
  cap.rotation.x = Math.PI / 2;
  cap.position.z = 0.26;
  clock.add(cap);

  const scheme = window.matchMedia('(prefers-color-scheme: dark)');
  const applyPalette = () => {
    const theme = document.documentElement.dataset.theme;
    const p = theme === 'dark' || (theme !== 'light' && scheme.matches) ? PALETTES.dark : PALETTES.light;
    for (const [name, color] of Object.entries(p)) mats[name].color.setHex(color);
  };
  applyPalette();
  scheme.addEventListener('change', applyPalette);

  // 錶盤放在下方文字上面：可用高度扣掉面板，再算相機距離讓錶盤剛好塞進去。
  const panel = document.getElementById('panel');
  let offsetY = 0;
  const resize = () => {
    const w = canvas.clientWidth || window.innerWidth;
    const h = canvas.clientHeight || window.innerHeight;
    renderer.setSize(w, h, false);
    camera.aspect = w / h;
    const panelH = panel && !panel.hidden ? panel.offsetHeight : 0;
    const usable = Math.max(0.35, (h - panelH) / h);
    const halfFov = THREE.MathUtils.degToRad(camera.fov / 2);
    const needHalfHeight = Math.max((DIAL_RADIUS + 0.35) / usable, (DIAL_RADIUS + 0.35) / camera.aspect);
    camera.position.set(0, 0, needHalfHeight / Math.tan(halfFov));
    offsetY = needHalfHeight * (1 - usable);
    camera.updateProjectionMatrix();
  };
  new ResizeObserver(resize).observe(canvas);
  resize();

  // 跟著滑鼠微微傾斜；沒有滑鼠時緩慢擺動。
  const tilt = { x: 0, y: 0 };
  let pointerAt = 0;
  window.addEventListener('pointermove', (e) => {
    tilt.x = (e.clientY / window.innerHeight - 0.5) * 0.5;
    tilt.y = (e.clientX / window.innerWidth - 0.5) * 0.6;
    pointerAt = performance.now();
  });

  const render = (t) => {
    const now = new Date();
    const ms = now.getMilliseconds();
    const s = now.getSeconds() + ms / 1000;
    const m = now.getMinutes() + s / 60;
    const hr = (now.getHours() % 12) + m / 60;
    secondHand.rotation.z = -(s / 60) * Math.PI * 2;
    minuteHand.rotation.z = -(m / 60) * Math.PI * 2;
    hourHand.rotation.z = -(hr / 12) * Math.PI * 2;

    const idle = t - pointerAt > 4000;
    const tx = idle ? Math.sin(t / 5200) * 0.08 : tilt.x;
    const ty = idle ? Math.sin(t / 4100) * 0.12 : tilt.y;
    clock.rotation.x += (tx - clock.rotation.x) * 0.06;
    clock.rotation.y += (ty - clock.rotation.y) * 0.06;
    clock.position.y = offsetY;

    renderer.render(scene, camera);
    requestAnimationFrame(render);
  };
  requestAnimationFrame(render);
}
