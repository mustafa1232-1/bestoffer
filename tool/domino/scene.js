/* The domino table: layout, hands, animation, HUD and the bridge to the app.
   The app owns the network; this page only draws state and reports taps. */
(function () {
  'use strict';
  const { M, Q, G, Renderer } = window.DominoGL;
  const H = window.DominoHand, P = window.DominoPeople;
  const $ = (id) => document.getElementById(id);
  const canvas = $('c');
  let R = null; try { R = Renderer(canvas); } catch (err) { console.error(err); }
  let tut = null, forced = false;
  const send = (msg) => {
    if (tut && tut.take(msg)) return;
    const s = JSON.stringify(msg);
    if (window.DominoNative) window.DominoNative.postMessage(s);
    else if (window.parent !== window) window.parent.postMessage({ domino: s }, window.location.origin);
    else if (window.DominoTest) window.DominoTest(msg);
  };
  if (!R) { send({ type: 'unsupported' }); $('loading').textContent = 'جهازك لا يدعم العرض ثلاثي الأبعاد.'; return; }

  // A lost GPU context cannot be drawn on again: start over once visible.
  canvas.addEventListener('webglcontextlost', () => { if (!document.hidden) location.reload(); else document.addEventListener('visibilitychange', () => location.reload(), { once: true }); });

  // ---- looks (ids match the server catalogue)
  const TILES = {
    ivory: { a: [0.86, 0.8, 0.66], b: [0.74, 0.65, 0.48], c: [0.035, 0.03, 0.03], pr: [0.3, 0, 0.25, 0] },
    ebony: { a: [0.035, 0.03, 0.03], b: [0.09, 0.06, 0.045], c: [0.9, 0.87, 0.78], pr: [0.26, 0, 0.5, 0] },
    emerald: { a: [0.02, 0.2, 0.11], b: [0.05, 0.42, 0.24], c: [0.95, 0.86, 0.55], pr: [0.16, 0, 0.6, 0] },
    sapphire: { a: [0.02, 0.07, 0.3], b: [0.06, 0.2, 0.6], c: [0.92, 0.93, 0.97], pr: [0.16, 0, 0.6, 0] },
    ruby: { a: [0.32, 0.015, 0.03], b: [0.6, 0.05, 0.07], c: [0.98, 0.9, 0.75], pr: [0.16, 0, 0.6, 0] },
    marble: { a: [0.85, 0.85, 0.84], b: [0.36, 0.36, 0.39], c: [0.1, 0.1, 0.1], pr: [0.13, 0, 0.8, 1] },
    gold: { a: [0.95, 0.66, 0.24], b: [0.75, 0.46, 0.12], c: [0.06, 0.035, 0.02], pr: [0.34, 0.45, 0.5, 0] },
    night: { a: [0.015, 0.02, 0.05], b: [0.05, 0.04, 0.14], c: [0.2, 0.9, 1], pr: [0.18, 0.2, 0.8, 2] },
    turquoise: { a: [0.03, 0.42, 0.42], b: [0.28, 0.2, 0.1], c: [0.97, 0.94, 0.85], pr: [0.24, 0, 0.55, 0] },
    obsidian: { a: [0.008, 0.008, 0.01], b: [0.1, 0.02, 0.02], c: [0.95, 0.3, 0.12], pr: [0.07, 0, 0.5, 0] },
    fire: { a: [0.05, 0.012, 0.008], b: [0.42, 0.07, 0.015], c: [1, 0.45, 0.08], pr: [0.3, 0, 0.9, 3] },
    rose: { a: [0.9, 0.5, 0.4], b: [0.72, 0.32, 0.26], c: [0.1, 0.02, 0.03], pr: [0.32, 0.45, 0.5, 0] },
  };
  const TABLES = {
    walnut: { a: [0.15, 0.07, 0.035], b: [0.33, 0.17, 0.08], s: 1 }, oak: { a: [0.36, 0.21, 0.1], b: [0.56, 0.37, 0.19], s: 1 },
    green: { a: [0.025, 0.17, 0.085], b: [0, 0, 0], s: 2 }, blue: { a: [0.025, 0.08, 0.24], b: [0, 0, 0], s: 2 },
    velvet: { a: [0.26, 0.02, 0.03], b: [0, 0, 0], s: 2 }, mosaic: { a: [0.05, 0.22, 0.33], b: [0.78, 0.72, 0.6], c: [0.5, 0.14, 0.08], s: 3 },
    marble: { a: [0.8, 0.79, 0.77], b: [0.3, 0.29, 0.31], s: 4 }, ebony: { a: [0.02, 0.014, 0.012], b: [0.085, 0.05, 0.035], s: 1 },
    kilim: { a: [0.36, 0.03, 0.03], b: [0.75, 0.62, 0.4], c: [0.04, 0.1, 0.2], s: 5 },
  };
  const HANDS = {
    bare: { mat: 4, a: [0.72, 0.44, 0.31], b: [0.85, 0.62, 0.55], pr: [0.5, 0, 0, 0] }, tan: { mat: 4, a: [0.5, 0.28, 0.18], b: [0.7, 0.46, 0.38], pr: [0.5, 0, 0, 0] },
    watch: { mat: 4, a: [0.64, 0.38, 0.26], b: [0.82, 0.58, 0.5], pr: [0.5, 0, 0, 0], watch: 1 }, wool: { mat: 6, a: [0.3, 0.06, 0.07], b: [0.45, 0.12, 0.1], pr: [0.95, 0, 1, 0] },
    leather: { mat: 6, a: [0.06, 0.035, 0.025], b: [0.14, 0.08, 0.05], pr: [0.38, 0, 0, 0] }, white: { mat: 6, a: [0.82, 0.82, 0.8], b: [0.7, 0.7, 0.68], pr: [0.8, 0, 0, 0] },
    gold: { mat: 6, a: [0.9, 0.6, 0.2], b: [0.7, 0.42, 0.1], pr: [0.34, 1, 0, 0] },
    henna: { mat: 4, a: [0.66, 0.4, 0.28], b: [0.6, 0.2, 0.1], pr: [0.5, 0, 0, 0], x: 1 }, knight: { mat: 6, a: [0.56, 0.58, 0.62], b: [0.3, 0.31, 0.34], pr: [0.3, 1, 0, 0] },
  };
  const SLEEVES = {
    navy: { a: [0.07, 0.1, 0.18] }, white: { a: [0.72, 0.71, 0.67] }, brown: { a: [0.2, 0.11, 0.05] }, jacket: { mat: 6, a: [0.045, 0.028, 0.02], b: [0.1, 0.06, 0.04], pr: [0.42, 0, 0, 0] },
    red: { a: [0.36, 0.03, 0.035] }, stripe: { a: [0.62, 0.6, 0.55], b: [0.1, 0.16, 0.3], x: 1 }, jersey: { a: [0.02, 0.28, 0.1], b: [0.75, 0.75, 0.72], x: 1 },
  };
  const BACKS = { plain: 0, lines: 1, star: 2, palm: 3, sun: 4 };
  const ROOMS = {
    cafe: { id: 0, lamp: [1, 0.83, 0.6], amb: [1, 1, 1] }, roof: { id: 1, lamp: [0.8, 0.82, 0.95], amb: [0.55, 0.75, 1.5] }, sunset: { id: 2, lamp: [1.1, 0.68, 0.4], amb: [1.6, 0.95, 0.8] },
    garden: { id: 3, lamp: [1, 0.97, 0.84], amb: [1.7, 2, 1.7] }, palace: { id: 4, lamp: [1.12, 0.86, 0.52], amb: [1.35, 0.85, 0.75] },
  };
  const FX = {
    confetti: { x: 0, cols: [[0.95, 0.25, 0.25], [0.98, 0.8, 0.2], [0.2, 0.7, 0.95], [0.3, 0.85, 0.4], [0.9, 0.4, 0.9]] }, spark: { x: 1, cols: [[1, 0.75, 0.25], [1, 0.9, 0.55]] },
    petals: { x: 2, cols: [[0.8, 0.06, 0.16], [0.95, 0.35, 0.45], [0.65, 0.02, 0.1]] }, fireworks: { x: 1, cols: [[1, 0.35, 0.3], [0.35, 0.8, 1], [0.5, 1, 0.5], [1, 0.8, 0.3]] }, stars: { x: 3, cols: [[1, 0.85, 0.3], [0.7, 0.85, 1]] },
  };

  // ---- meshes
  const tileMesh = R.mesh(G.roundedBox(1.12, 0.44, 2.24, 0.16, 5));
  const HALF = 34;
  const topMesh = R.mesh(G.plane(HALF, HALF));
  const railX = R.mesh(G.roundedBox(HALF + 3, 1.5, 1.5, 0.9, 6)), railZ = R.mesh(G.roundedBox(1.5, 1.5, HALF + 3, 0.9, 6));
  const handGeo = H.build();
  const handMesh = R.mesh(handGeo);
  const sleeveMesh = R.mesh(G.lathe([[2.85, 0], [3.2, 0.12], [3.3, 0.55], [3.12, 0.95], [3.2, 3], [3.35, 7], [3.5, 8], [3.42, 9], [3.8, 18], [4.3, 34]], 36));
  const sphere = R.mesh(G.sphere(1, 14));
  const glassMesh = R.mesh(G.lathe([[1.15, 0], [1.35, 0.15], [1.5, 0.9], [1.35, 1.9], [1.1, 2.9], [1.2, 3.8], [1.62, 5.0], [1.55, 5.0], [1.12, 3.8]], 28));
  const teaMesh = R.mesh(G.lathe([[0.001, 0.2], [1.25, 0.2], [1.4, 0.9], [1.25, 1.9], [1.02, 2.9], [1.1, 3.7], [1.2, 4.1], [0.001, 4.1]], 28));
  const saucerMesh = R.mesh(G.lathe([[0.001, 0.1], [1.3, 0.1], [2.1, 0.35], [2.7, 0.75], [2.78, 0.8], [2.7, 0.62], [2.0, 0.15], [1.2, 0], [0.001, 0]], 36));
  const ashMesh = R.mesh(G.lathe([[0.001, 0.25], [2.2, 0.25], [2.7, 1.2], [3.1, 1.35], [3.35, 1.15], [3.2, 0.2], [2.9, 0], [0.001, 0]], 36));
  const cigMesh = R.mesh(G.lathe([[0.001, 0], [0.39, 0], [0.39, 3], [0.39, 8.4], [0.001, 8.4]], 14));
  const cuffMesh = R.mesh(G.lathe([[2.85, 0], [3.2, 0.12], [3.3, 0.55], [3.12, 0.95], [3.2, 3], [3.42, 8], [3.75, 13]], 30));
  const folk = P.create(R);
  const quadGeo = { pos: [-1, -1, 0, 1, -1, 0, 1, 1, 0, -1, 1, 0], nrm: [0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1], extra: [-1, -1, 1, -1, 1, 1, -1, 1], idx: [0, 1, 2, 0, 2, 3] };
  const quad = R.mesh(quadGeo);
  const cupMesh = R.mesh(G.lathe([[0.001, 0.1], [0.5, 0.1], [0.85, 0.5], [1.05, 1.5], [1.0, 1.5], [0.8, 0.6], [0.001, 0.3]], 24));
  const shishaMesh = R.mesh(G.lathe([[0.001, 0], [3, 0], [3.5, 1.2], [3.3, 3.6], [1.6, 5.4], [0.8, 6.2], [0.9, 7], [0.5, 7.6], [0.5, 11], [1, 11.6], [0.5, 12.3], [0.5, 14], [2.4, 14.2], [2.5, 14.5], [0.8, 14.7], [1.3, 16.6], [0.001, 16.6]], 32));
  const ringMesh = R.mesh(G.lathe([[1.0, -0.12], [1.16, -0.12], [1.16, 0.12], [1.0, 0.12], [1.0, -0.12]], 28));

  // ---- sound (synthesised; nothing to download)
  let AC = null, muted = false;
  try { muted = localStorage.getItem('domino.mute') === '1'; } catch (_) { /* private mode */ }
  // Only a touch may open the sound; what happens before it stays silent.
  const unlock = () => { if (!AC) { const C = window.AudioContext || window.webkitAudioContext; if (C) AC = new C(); } if (AC && AC.state !== 'running') AC.resume(); };
  document.addEventListener('pointerdown', unlock, true);
  const audio = () => (AC && AC.state === 'running' ? AC : null);
  function noise(dur, freq, qv, vol, when) {
    const ac = audio(); if (!ac || muted) return; const t = ac.currentTime + (when || 0);
    const b = ac.createBuffer(1, Math.max(1, ac.sampleRate * dur), ac.sampleRate), d = b.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / d.length, 2.4);
    const s = ac.createBufferSource(), f = ac.createBiquadFilter(), g = ac.createGain(); s.buffer = b; f.type = 'bandpass'; f.frequency.value = freq; f.Q.value = qv; g.gain.value = vol;
    s.connect(f); f.connect(g); g.connect(ac.destination); s.start(t);
  }
  function tone(freq, dur, vol, when, type) {
    const ac = audio(); if (!ac || muted) return; const t = ac.currentTime + (when || 0), o = ac.createOscillator(), g = ac.createGain();
    o.type = type || 'sine'; o.frequency.setValueAtTime(freq, t); o.frequency.exponentialRampToValueAtTime(freq * 0.6, t + dur);
    g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(0.0008, t + dur); o.connect(g); g.connect(ac.destination); o.start(t); o.stop(t + dur);
  }
  const S = {
    pick: () => noise(0.05, 3200, 2, 0.16), clack: () => { noise(0.06, 2400, 3, 0.9); noise(0.1, 700, 2, 0.6); tone(210, 0.09, 0.22); },
    shuffle: () => { for (let i = 0; i < 15; i++) noise(0.07, 1700 + Math.random() * 1600, 3, 0.2 + Math.random() * 0.25, i * 0.075 + Math.random() * 0.04); },
    slam: () => { noise(0.18, 240, 1, 1.5); tone(90, 0.22, 0.6); noise(0.08, 2100, 2, 0.5, 0.04); }, knock: () => { tone(160, 0.07, 0.4); tone(150, 0.07, 0.4, 0.15); },
    win: () => [523, 659, 784, 1047].forEach((f, i) => tone(f, 0.32, 0.13, i * 0.1, 'triangle')), lose: () => [392, 349, 311].forEach((f, i) => tone(f, 0.35, 0.1, i * 0.14, 'triangle')),
    turn: () => tone(880, 0.12, 0.09, 0, 'triangle'), lighter: () => { noise(0.05, 5000, 4, 0.4); noise(0.4, 900, 0.6, 0.12, 0.12); }, glass: () => tone(2400, 0.25, 0.08), bead: () => noise(0.03, 2800, 5, 0.22),
    clap: () => noise(0.07, 1400, 1.2, 0.7), bubbles: () => { for (let i = 0; i < 9; i++) tone(150 + Math.random() * 120, 0.09, 0.14, i * 0.09); }, boom: () => { noise(0.5, 400, 0.6, 0.5); noise(0.4, 3000, 1, 0.15, 0.08); },
    gift: () => [659, 880, 1175].forEach((f, i) => tone(f, 0.28, 0.1, i * 0.09, 'triangle')),
  };
  // A quiet bed of sound for the place; it follows the mute button.
  let amb = null;
  function ambience() {
    const ac = audio(); if (!ac) return; const id = roomId(); if (amb && amb.id === id && amb.ac === ac) { amb.g.gain.value = muted ? 0 : amb.vol; return; }
    if (amb) { try { amb.s.stop(); } catch (_) { /* already stopped */ } }
    const n = ac.sampleRate * 4, b = ac.createBuffer(1, n, ac.sampleRate), d = b.getChannelData(0); let v = 0;
    for (let i = 0; i < n; i++) { const t = i / ac.sampleRate; v = v * 0.97 + (Math.random() * 2 - 1) * 0.06; let o = v * Math.min(1, t * 4, (4 - t) * 4); if (id === 'roof') o += Math.sin(t * 26000) * 0.03 * (Math.sin(t * Math.PI * 60) > 0.3 ? 1 : 0) * (t % 1 < 0.45 ? 1 : 0); if (id === 'garden') { const k = t % 2; if (k > 0.5 && k < 0.72) o += Math.sin(t * (17000 + 5000 * Math.sin(k * 90))) * 0.035; } d[i] = o; }
    const s = ac.createBufferSource(), f = ac.createBiquadFilter(), g = ac.createGain(); s.buffer = b; s.loop = true; f.type = 'lowpass'; f.frequency.value = id === 'roof' || id === 'garden' ? 6000 : 700; const vol = id === 'sunset' ? 0.22 : 0.14;
    g.gain.value = muted ? 0 : vol; s.connect(f); f.connect(g); g.connect(ac.destination); s.start(); amb = { id, ac, s, g, vol };
  }

  // ---- state
  let st = null, view = null, profile = null, lastSeq = -1, busy = false, queue = [], selected = null, pending = null, turnEndsAt = 0, dealAt = 0, startAt = 0, emoted = 0, wakeLoad = 0;
  const me = () => (st && st.mySeat != null ? st.mySeat : 0);
  const watching = () => !!st && st.mySeat == null;
  const isMe = (seat) => !watching() && seat === me();
  const haptic = (kind) => { if (!watching()) send({ type: 'haptic', kind }); };
  const nSeats = () => (st ? st.seats.length && { duel: 2, trio: 3, pairs: 4, quad: 4 }[st.room.mode] : 2);
  // Counter-clockwise: the next player sits to the right.
  const SEAT_ANGLE = { 2: [0, Math.PI], 3: [0, Math.PI / 2, -Math.PI / 2], 4: [0, Math.PI / 2, Math.PI, -Math.PI / 2] };
  const rel = (seat) => (seat - me() + nSeats()) % nSeats();
  const angleOf = (seat) => SEAT_ANGLE[nSeats()][rel(seat)];
  // Upright phones are too narrow for people at the sides: they sit at the far
  // corners and reach for their tiles from there.
  // Still left and right of the viewer (not all three in front): the narrower
  // the phone, the further round they sit, so their faces stay on screen.
  const tallSide = () => M.lerp(2.4, 2.56, M.clamp((0.7 - asp) / 0.24, 0, 1));
  const bodyAngle = (seat) => { const a = angleOf(seat); return asp < 0.8 && Math.abs(Math.sin(a)) > 0.5 ? Math.sign(a) * tallSide() : a; };
  const roomId = () => (st && lookOf(me()).room) || 'cafe';
  const lookOf = (seat) => { const s = st && st.seats.find((x) => x.seat === seat); return (s && s.look) || {}; };

  // ---- camera
  let topView = false, viewK = 0; try { topView = localStorage.getItem('domino.top') === '1'; } catch (_) { /* default view */ }
  let asp = 1, limX = 22, W = 30, camBase = null, shake = 0, shot = null, camV = [0, 0, 0], camC = null, camCV = [0, 0, 0], vpMat = M.ident(), camPos = [0, 40, 40], camEye = [0, 40, 40], dpr = 1, quality = 1;
  function resize() {
    const w = Math.max(1, window.innerWidth), h = Math.max(1, window.innerHeight); dpr = Math.min(window.devicePixelRatio || 1, 2) * quality;
    canvas.width = Math.max(2, Math.round(w * dpr)); canvas.height = Math.max(2, Math.round(h * dpr)); asp = w / h;
    const old = limX; limX = M.clamp(asp * 17, 10.4, 18.5); camC = null; W = limX + (asp < 0.8 ? 5.6 : 8);
    if (!(Math.abs(old - limX) < 0.01) && view) settle(true);
    for (const a of arms ? arms.values() : []) if (!a.busy) Object.assign(a, restOf(a.side, rel(a.seat) === 0));
    if (st) hud();
  }
  const FOV = 0.9;
  /** Critically damped: no overshoot and no jump when the goal changes. */
  function smooth(cur, vel, goal, time, dt) {
    const w = 2 / time, x = w * dt, e = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x);
    for (let i = 0; i < 3; i++) { const d = cur[i] - goal[i], k = (vel[i] + w * d) * dt; vel[i] = (vel[i] - w * k) * e; cur[i] = goal[i] + (d + k) * e; }
  }
  function camera(t, dt) {
    const tan = Math.tan(FOV / 2), tall = asp < 0.8;
    viewK += ((topView ? 1 : 0) - viewK) * (1 - Math.exp(-dt * 6));
    const pitch = M.lerp(tall ? 0.74 : 0.62, tall ? 1.16 : 1.08, viewK), d = Math.max(W / (tan * asp) * (tall ? 1.16 : 1.04), tall ? 70 : 62) * (1 - viewK * 0.06);
    let c = [0, M.lerp(tall ? 9.5 : 5, 0, viewK), M.lerp(tall ? -1 : 1.5, tall ? 4 : 3.5, viewK)];
    let p = M.add(c, [0, Math.sin(pitch) * d, Math.cos(pitch) * d]);
    if (shot && rt > shot.until) shot = null;
    if (shot) { const g = shot.fn(p, c); p = g[0]; c = g[1]; }
    const time = shot ? shot.time : 0.5;
    if (!camC) { camC = [...c]; camEye = [...p]; camV = [0, 0, 0]; camCV = [0, 0, 0]; }
    smooth(camEye, camV, p, time, dt); smooth(camC, camCV, c, time, dt);
    camPos = M.add(camEye, [Math.sin(t * 0.4) * 0.25, Math.sin(t * 0.55) * 0.2, 0]);
    if (shake > 0.001) { camPos[1] += Math.sin(t * 70) * shake; camPos[0] += Math.cos(t * 53) * shake * 0.5; shake *= Math.exp(-dt * 6.5); }
    const vw = M.look(camPos, camC, [0, 1, 0]);
    camBase = { f: M.norm(M.sub(camC, camPos)), u: [vw[1], vw[5], vw[9]], r: [vw[0], vw[4], vw[8]] };
    vpMat = M.mm(M.persp(FOV, asp, 4, 300), vw);
  }
  const camShot = (dur, time, fn, kind) => { if (!calm) shot = { until: rt + dur, time, fn, kind }; };
  const calm = !!(window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches);
  const toScreen = (p) => { const v = M.mp4(vpMat, p); return [(v[0] / v[3] * 0.5 + 0.5) * window.innerWidth, (0.5 - v[1] / v[3] * 0.5) * window.innerHeight, v[3]]; };

  // ---- chain layout: a snake growing from the first tile in both directions
  // A clear gap between tiles so opponents can count the chain at a glance.
  const L = 2.24, T = 1.12, GAP = 0.32;
  function layout(chain, start) {
    const out = new Array(chain.length);
    if (!chain.length) return out;
    const dbl = (t) => t[0] === t[1];
    const put = (i, x, z, dx, dz) => { out[i] = { x, z, yaw: Math.atan2(dx, dz) }; };
    const s = M.clamp(start, 0, chain.length - 1), t0 = chain[s].t;
    put(s, 0, 0, dbl(t0) ? 0 : 1, dbl(t0) ? 1 : 0);
    const arm = (from, step, sx, sz) => {
      let x = sx * (dbl(t0) ? T : L), z = 0, dir = sx, prevHalf = dbl(t0) ? L : T, run = 0;
      for (let i = from; i >= 0 && i < chain.length; i += step) {
        const d = dbl(chain[i].t), len = d ? T : L;
        // On the left arm the tile's second value faces inward.
        const face = step > 0 ? 1 : -1;
        if (!d && run > 0 && Math.abs(x + dir * (len * 2 + GAP)) > limX && Math.sign(x) === dir) {
          const cx = x - dir * T, cz = z + sz * (prevHalf + L + GAP);
          put(i, cx, cz, 0, sz * face); z = cz + sz * T; dir = -dir; x = cx + dir * T; prevHalf = T; run = 0; continue;
        }
        x += dir * (GAP + len); put(i, x, z, d ? 0 : dir * face, d ? 1 : 0); x += dir * len; prevHalf = d ? L : T; run++;
      }
      return { x, z, dir, sz, prevHalf, run };
    };
    out.right = arm(s + 1, 1, 1, -1); out.left = arm(s - 1, -1, -1, 1);
    return out;
  }
  /** Where a tile would land: lay out the chain as if it were already there. */
  function landing(tile, end) {
    const ch = view.chain.map((c) => ({ t: c.t })); let start = view.startIndex, idx, placed;
    if (end === 'start' || !ch.length) { placed = tile; ch.push({ t: placed }); idx = 0; start = 0; }
    else if (end === 'left') { placed = tile[1] === ch[0].t[0] ? tile : [tile[1], tile[0]]; ch.unshift({ t: placed }); idx = 0; start++; }
    else { const e = ch[ch.length - 1].t[1]; placed = tile[0] === e ? tile : [tile[1], tile[0]]; ch.push({ t: placed }); idx = ch.length - 1; }
    return { ...layout(ch, start)[idx], placed };
  }

  // ---- tile entities
  const ents = new Map(); // key -> {tile,pos,q,tp,tq,face,owner,held}
  const HOLD = new Set(); // keys a hand is moving
  const key = (t) => 't' + Math.min(t[0], t[1]) + Math.max(t[0], t[1]);
  function ent(k, init) { let e = ents.get(k); if (!e) { e = { tile: [0, 0], pos: [0, 5, 0], q: [0, 0, 0, 1], v: [0, 0, 0], stiff: 150, skin: 'ivory', ...init }; e.tp = e.tp || e.pos; e.tq = e.tq || e.q; ents.set(k, e); } return e; }
  const flatQ = (yaw) => Q.axis([0, 1, 0], yaw);
  const downQ = (yaw) => Q.mul(flatQ(yaw), Q.axis([1, 0, 0], Math.PI));
  const rotY = (p, a) => [p[0] * Math.cos(a) + p[2] * Math.sin(a), p[1], -p[0] * Math.sin(a) + p[2] * Math.cos(a)];
  function rackSlot(i, n, mine) {
    const maxW = mine ? Math.min(2 * W - 5, 40) : 22;
    const per = mine ? Math.max(1, Math.floor(maxW / 2.36)) : 9, rows = Math.max(1, Math.ceil(n / per));
    const row = Math.floor(i / per), inRow = row < rows - 1 ? per : n - row * per, sp = Math.min(2.62, maxW / Math.max(1, inRow));
    const k = i - row * per;
    return { x: (k - (inRow - 1) / 2) * sp, row, rows };
  }
  function myRack(i, n) {
    const s = rackSlot(i, n, true), tilt = 0.98, z = (asp < 0.8 ? 24.5 : 21.2) - (s.rows - 1 - s.row) * 4.6;
    return { p: [s.x, 2.1 + (s.rows - 1 - s.row) * 0.4, z], q: Q.axis([1, 0, 0], tilt) };
  }
  function seatRadius(a) { return Math.abs(Math.sin(a)) > 0.5 ? W - (asp < 0.8 ? 1.2 : 4.5) : (asp < 0.8 ? 22 : 18.5); }
  function oppRack(seat, i, n) {
    const a = angleOf(seat), s = rackSlot(i, n, false), side = Math.abs(Math.sin(a)) > 0.5, sc = side && asp < 0.8 ? 0.86 : 1;
    const p = rotY([s.x * sc, 2.05, seatRadius(a) + s.row * 2.2], a);
    return { p, q: Q.mul(flatQ(a), Q.axis([1, 0, 0], 1.25)) };
  }
  function boneSlot(i) {
    const c = Math.floor(i / 2), col = c % 2, r = Math.floor(c / 2);
    // Upright phones: a narrow tower the chain never reaches.
    if (nSeats() === 2 && asp < 0.8) { const c4 = Math.floor(i / 4); return { p: [-(W - 1.25), 0.44 + (i % 4) * 0.9, -14 + c4 * 4.75], q: downQ(0.02 * ((i * 7) % 3 - 1)) }; }
    const side = nSeats() === 3 ? 0 : -1;
    if (side === 0) return { p: [(c - 3) * 2.5, 0.44 + (i % 2) * 0.9, -(asp < 0.8 ? 21 : 18)], q: downQ(0.02 * (i % 3)) };
    return { p: [-(W - 3.4 - col * 2.5), 0.44 + (i % 2) * 0.9, -13 + r * 4.8], q: downQ(0.03 * ((i * 7) % 3 - 1)) };
  }

  /** Moves every tile towards where the current view says it belongs. */
  function settle(instant) {
    if (!view) return; const used = new Set(); const skin = (seat) => (lookOf(seat).tiles || 'ivory');
    const base = skin(me());
    const go = (k, tile, p, q, opt) => { if (HOLD.has(k)) { used.add(k); return ents.get(k); } const e = ent(k, { pos: p, q, tile }); used.add(k); if (instant) e.v = [0, 0, 0]; e.tile = tile; e.skin = base; e.owner = opt && opt.owner; e.kind = opt && opt.kind; if (!e.held) { e.tp = p; e.tq = q; if (instant) { e.pos = p; e.q = q; } } return e; };
    const lay = layout(view.chain, view.startIndex);
    view.chain.forEach((c, i) => { const o = lay[i]; go(key(c.t), c.t, [o.x, 0.44, o.z], flatQ(o.yaw), { kind: 'chain' }); });
    const n = view.hand.length;
    view.hand.forEach((t, i) => {
      const r = myRack(i, n), k = key(t), sel = selected === k; const p = sel ? M.add(r.p, [0, 2.3, -1.4]) : r.p;
      go(k, t, p, r.q, { kind: 'mine', owner: me() });
    });
    for (let s = 0; s < nSeats(); s++) {
      if (isMe(s)) continue; const open = view.hands && view.hands[s];
      for (let i = 0; i < (view.counts[s] || 0); i++) {
        const r = watching() && rel(s) === 0 ? { p: [rackSlot(i, view.counts[s], false).x, 0.44, seatRadius(0) - 1], q: downQ(0) } : oppRack(s, i, view.counts[s]);
        if (open) { const a = angleOf(s), sl = rackSlot(i, view.counts[s], false), k = key(open[i]); const p = rotY([sl.x, 0.44, seatRadius(a) - 2 + sl.row * 4.6], a); if (!ents.has(k)) { const from = ents.get('o' + s + '_' + i); if (from) { ents.delete('o' + s + '_' + i); ents.set(k, from); } } go(k, open[i], watching() && rel(s) === 0 ? [p[0], p[1], seatRadius(0) - 1] : p, flatQ(0), { kind: 'open', owner: s }); }
        else go('o' + s + '_' + i, [0, 0], r.p, r.q, { kind: 'opp', owner: s });
      }
    }
    for (let i = 0; i < view.boneyard; i++) { const b = boneSlot(i); go('b' + i, [0, 0], b.p, b.q, { kind: 'bone' }); }
    for (const k of [...ents.keys()]) if (!used.has(k) && !ents.get(k).held && !HOLD.has(k)) ents.delete(k);
  }

  // ---- tween helpers
  let now = 0, rt = 0, pace = 1; const tweens = new Set();
  const ease = { io: (t) => t * t * t * (t * (t * 6 - 15) + 10), soft: (t) => 0.5 - 0.5 * Math.cos(Math.PI * t), out: (t) => 1 - Math.pow(1 - t, 3), in: (t) => t * t };
  function tween(dur, fn, e) { return new Promise((res) => { const tw = { t0: now, dur: dur * (wakeLoad > 3 ? 0.35 : 1), fn, e: e || ease.io, res }; tweens.add(tw); fn(0); }); }
  const wait = (d) => tween(d, () => {});
  function runTweens() { for (const tw of [...tweens]) { const k = tw.dur <= 0 ? 1 : Math.min(1, (now - tw.t0) / tw.dur); tw.fn(tw.e(k)); if (k >= 1) { tweens.delete(tw); tw.res(); } } }

  // ---- hands. Each arm lives in its seat's space (the player's own is seat 0).
  function Arm(side) { return { side, pos: [0, 0, 0], yaw: 0, pitch: 0, roll: 0, pose: H.POSES.rest, tx: null, prop: null, busy: 0 }; }
  const arms = new Map();
  function restOf(side, mine) {
    const p = mine ? (asp < 0.8 ? [side * 13.6, 2.6, 41.5] : [side * 18.5, 2.6, 35]) : [side * (asp < 0.8 ? 9 : 12), 2.6, asp < 0.8 ? 37.5 : 36];
    return { pos: p, yaw: side * 0.34, pitch: 0.02, roll: side * 0.06, pose: H.POSES.rest };
  }
  function arm(seat, side) {
    const k = seat + ':' + side; let a = arms.get(k);
    if (!a) { a = Arm(side); a.seat = seat; Object.assign(a, restOf(side, rel(seat) === 0)); arms.set(k, a); }
    return a;
  }
  const rightOf = (seat) => arm(seat, 1);
  const handQ = (a) => Q.mul(Q.axis([0, 1, 0], a.yaw), Q.mul(Q.axis([1, 0, 0], a.pitch), Q.axis([0, 0, 1], a.roll)));
  // Midpoint between thumb and index tips for a pose, in hand space.
  const pinchCache = new Map();
  function pinchPoint(pose, side) {
    if (side < 0) { const p = pinchPoint(pose, 1); return [-p[0], p[1], p[2]]; }
    if (pinchCache.has(pose)) return pinchCache.get(pose);
    const b = H.bones(pose), i = H.pointOn(b, 3, H.TIPS[0]), m = H.pointOn(b, 6, H.TIPS[1]), t = H.pointOn(b, 15, H.TIPS[4]);
    const p = M.add(M.mul(M.add(M.mul(i, 0.6), M.mul(m, 0.4)), 0.5), M.mul(t, 0.5)); pinchCache.set(pose, p); return p;
  }
  /** Arm placement so that the pinch lands on a seat-space point. */
  function reachTo(a, target, pose, pitch, mine, roll) {
    const elbow = [a.side * (mine ? 17 : 14), 6, 66], d = M.sub(target, elbow), yaw = Math.atan2(-d[0], -d[2]) + a.side * 0.1;
    const g = { yaw, pitch: pitch == null ? -0.42 : pitch, roll: roll == null ? a.side * 0.12 : roll, pose };
    g.pos = M.sub(target, Q.rot(handQ(g), pinchPoint(H.POSES.pinch, a.side)));
    return g;
  }
  function moveArm(a, to, dur, arc, e) {
    const f = { pos: a.pos, yaw: a.yaw, pitch: a.pitch, roll: a.roll, pose: a.pose };
    return tween(dur, (k) => {
      a.pos = M.mix(f.pos, to.pos, k); a.pos[1] += Math.sin(k * Math.PI) * (arc || 0);
      a.yaw = M.lerp(f.yaw, to.yaw, k); a.pitch = M.lerp(f.pitch, to.pitch, k); a.roll = M.lerp(f.roll, to.roll, k);
      if (to.pose) a.pose = H.mixPose(f.pose, to.pose, k);
    }, e);
  }
  const home = (a, dur) => moveArm(a, restOf(a.side, rel(a.seat) === 0), dur || 0.42, 2.2);
  const seatLocal = (seat, p) => rotY(p, -bodyAngle(seat));
  const pinchWorld = (a) => rotY(M.add(a.pos, Q.rot(handQ(a), pinchPoint(H.POSES.pinch, a.side))), bodyAngle(a.seat));

  /** Take entity [k] and set it down at a world place, in one flowing move. */
  async function carry(seat, k, to, opts) {
    const e = ents.get(k), mine = rel(seat) === 0 && !watching(); if (!e) return;
    // The nearer hand does the work, so an arm rarely crosses the table.
    const lx = seatLocal(seat, e.pos)[0] * 0.5 + seatLocal(seat, to.p)[0]; let a = arm(seat, lx < -2.5 ? -1 : 1); if (a.busy) a = arm(seat, -a.side);
    a.busy++; HOLD.add(k); const up = [0, 0.75, 0], quick = wakeLoad > 3 ? 0.35 : 1, tilt = mine ? -0.34 : -0.42;
    look_(e.pos, 1.4);
    const grab = reachTo(a, seatLocal(seat, M.add(e.pos, up)), H.POSES.pinch, tilt, mine), f0 = { pos: a.pos, yaw: a.yaw, pitch: a.pitch, roll: a.roll, pose: a.pose };
    // Fingers open on the way and close in the last third of the approach.
    await tween(mine ? 0.3 : 0.42, (u) => { a.pos = M.mix(f0.pos, grab.pos, u); a.pos[1] += Math.sin(u * Math.PI) * 2.6; a.yaw = M.lerp(f0.yaw, grab.yaw, u); a.pitch = M.lerp(f0.pitch, grab.pitch, u); a.roll = M.lerp(f0.roll, grab.roll, u); a.pose = u < 0.68 ? H.mixPose(f0.pose, H.POSES.reach, ease.soft(u / 0.68)) : H.mixPose(H.POSES.reach, H.POSES.pinch, ease.soft((u - 0.68) / 0.32)); }, ease.soft);
    S.pick(); if (mine) haptic('light');
    e.held = true; const q0 = e.q, off = M.sub(e.pos, pinchWorld(a)), off1 = [0, -0.75, 0];
    if (opts && opts.reveal) e.tile = opts.reveal;
    const target = reachTo(a, seatLocal(seat, M.add(to.p, up)), H.POSES.pinch, -0.5, mine), dist = M.len(M.sub(target.pos, a.pos)), dur = M.clamp(0.34 + dist * 0.009, 0.4, 0.72);
    const g0 = { pos: a.pos, yaw: a.yaw, pitch: a.pitch, roll: a.roll }, lift = 3 + dist * 0.12, slam = opts && opts.slam ? 5 : 0;
    const place = (u) => {
      // Sideways motion eases both ends; the height leaves early and lands late, like a real throw of the wrist.
      const s = ease.io(u), h = Math.sin(Math.PI * Math.pow(u, slam ? 1.35 : 0.86)) * (lift + slam);
      a.pos = M.mix(g0.pos, target.pos, s); a.pos[1] += h; a.yaw = M.lerp(g0.yaw, target.yaw, s); a.pitch = M.lerp(g0.pitch, target.pitch, s) + Math.sin(u * Math.PI * 2) * 0.13; a.roll = M.lerp(g0.roll, target.roll, s); a.pose = H.POSES.pinch;
      e.pos = M.add(pinchWorld(a), M.mix(off, off1, s)); e.q = Q.slerp(q0, to.q, ease.soft(M.clamp(u * 1.2, 0, 1)));
    };
    await tween(dur, place, (u) => u);
    e.pos = to.p; e.q = to.q; e.tp = to.p; e.tq = to.q; e.v = [0, 0, 0]; e.held = false; HOLD.delete(k); void quick;
    if (!(opts && opts.quiet)) { S.clack(); shake = Math.max(shake, 0.12); if (mine) haptic('medium'); glint(e); nudge(to.p, e, 0.7); }
    const back = restOf(a.side, rel(a.seat) === 0), p0 = a.pos, y0 = a.yaw, t0 = a.pitch, r0 = a.roll; a.busy--; const token = (a.token = (a.token || 0) + 1);
    const away = tween(mine ? 0.5 : 0.56, (u) => { if (a.busy || a.token !== token) return; a.pos = M.mix(p0, back.pos, u); a.pos[1] += Math.sin(Math.min(1, u * 1.15) * Math.PI) * 2.6; a.yaw = M.lerp(y0, back.yaw, u); a.pitch = M.lerp(t0, back.pitch, u); a.roll = M.lerp(r0, back.roll, u); a.pose = u < 0.3 ? H.mixPose(H.POSES.pinch, H.POSES.reach, ease.soft(u / 0.3)) : H.mixPose(H.POSES.reach, back.pose, ease.soft((u - 0.3) / 0.7)); }, ease.soft);
    if (opts && opts.waitHome) await away;
  }
  /** Neighbouring tiles feel the hit. */
  function nudge(p, self, power) { for (const e of ents.values()) { if (e === self || e.kind !== 'chain' || e.held) continue; const d = M.sub(e.pos, p), l = Math.hypot(d[0], d[2]); if (l < 5 && l > 0.1) e.v = M.add(e.v, [d[0] / l * power * 0.8, power * 2.4 * (1 - l / 5), d[2] / l * power * 0.8]); } }
  /** A little light for the rarer sets. */
  const GLINT = { gold: [1, 0.8, 0.35], rose: [1, 0.65, 0.55], fire: [1, 0.45, 0.1], night: [0.3, 0.9, 1], sapphire: [0.4, 0.6, 1], ruby: [1, 0.3, 0.35], emerald: [0.3, 1, 0.6] };
  function glint(e) { const c = GLINT[e.skin]; if (!c || lite) return; for (let i = 0; i < (e.skin === 'fire' ? 16 : 9) && sparks.length < 130; i++) { const an = Math.random() * 6.28, sp = 3 + Math.random() * 5; sparks.push({ p: M.add(e.pos, [Math.cos(an), 0.4, Math.sin(an)]), v: [Math.cos(an) * sp, 2 + Math.random() * 6, Math.sin(an) * sp], g: e.skin === 'fire' ? 3 : 11, life: 0.5 + Math.random() * 0.5, age: 0, rot: 0, w: 0, x: 1, size: 0.3 + Math.random() * 0.25, col: c }); } }

  // ---- people
  const ZB = 46, SEATED = [0, -3, ZB];
  const MOODS = { calm: [0.15, 0, 0, 0], happy: [0.9, 0.25, 0.15, 0], laugh: [1, 0.8, 0.25, -0.02], sad: [-0.9, 0, 0.1, -0.2], angry: [-0.5, 0.05, -0.25, 0.24], wow: [0.1, 0.8, 0.5, 0], think: [-0.1, 0, 0.25, 0.08], smug: [0.6, 0, 0.1, 0.12] };
  const persons = new Map();
  function person(seat) { let p = persons.get(seat); if (!p) { p = { mood: 'calm', until: 0, face: [0.15, 0, 0, 0], blinkAt: 1 + Math.random() * 3, blink: 0, yaw: 0, vy: 0, pit: 0, vp: 0, roll: 0, vr: 0, lean: 0, vl: 0, twist: 0, vt: 0, bob: 0, vb: 0, gaze: [0, 0], talk: 0, seed: Math.random() * 10, m: M.ident(), head: M.ident() }; persons.set(seat, p); } return p; }
  function feel(seat, mood, dur) { const p = person(seat); p.mood = mood; p.until = now + (dur || 2.5); if (mood === 'laugh' || mood === 'happy') p.vb += 3; if (mood === 'wow') p.vb += 6; }
  function talk(seat, dur) { person(seat).talk = now + (dur || 1.3); }
  let lookP = null, lookT = 0; function look_(p, dur) { lookP = p; lookT = now + (dur || 1.2); }
  const spring = (o, x, v, goal, k, c, dt) => { o[v] += (k * (goal - o[x]) - c * o[v]) * dt; o[x] += o[v] * dt; };
  const personOf = (seat) => lookOf(seat).person || 'shab';
  const headAt = (seat) => { const p = persons.get(seat); return p && p.ok ? [p.head[12], p.head[13], p.head[14]] : rotY([0, 20, ZB], bodyAngle(seat)); };
  function animate(seat, dt) {
    const p = person(seat), ba = bodyAngle(seat), r = arm(seat, 1), l = arm(seat, -1), z = Math.min(r.pos[2], l.pos[2]), far = r.pos[2] < l.pos[2] ? r : l; dt = Math.min(dt, 0.033);
    if (now > p.until) p.mood = 'calm';
    const thinking = p.mood === 'calm' && view && view.phase === 'playing' && view.turn === seat && !busy, goal = MOODS[thinking ? 'think' : p.mood] || MOODS.calm, k = 1 - Math.exp(-dt * 9);
    for (let i = 0; i < 4; i++) p.face[i] += (goal[i] - p.face[i]) * k;
    p.blinkAt -= dt; if (p.blinkAt < 0) p.blinkAt = 2 + Math.random() * 3.6; p.blink = p.blinkAt < 0.16 ? Math.sin((0.16 - p.blinkAt) / 0.16 * Math.PI) : 0;
    const reach = M.clamp((36 - z) / 34, -0.1, 1);
    spring(p, 'lean', 'vl', 0.04 + reach * 0.42 + (thinking ? 0.06 : 0), 70, 14, dt); spring(p, 'twist', 'vt', reach * -far.side * 0.16, 70, 14, dt);
    const lively = p.mood === 'laugh' ? Math.abs(Math.sin(now * 13)) * 0.5 : p.mood === 'happy' && p.cheer ? Math.abs(Math.sin(now * 7)) * 1.3 : 0;
    spring(p, 'bob', 'vb', lively, 160, 13, dt);
    const body = M.mm(Q.mat(flatQ(ba)), M.mm(M.trans(M.add(SEATED, [0, p.bob + Math.sin(now * 1.5 + p.seed) * 0.12, 0])), M.mm(M.trans([0, -14, 0]), M.mm(Q.mat(Q.mul(Q.axis([0, 1, 0], p.twist), Q.axis([1, 0, 0], -p.lean))), M.trans([0, 14, 0]))))); p.m = body;
    // Where to look: a moving tile, then whoever plays, then the table.
    let at = null; for (const h of HOLD) { const e = ents.get(h); if (e) at = e.pos; } if (!at && lookP && now < lookT) at = lookP;
    if (!at && view && view.turn != null && view.phase === 'playing') at = view.turn === seat ? (thinking && Math.sin(now * 0.9 + p.seed) > 0 ? rotY([0, 3, seatRadius(0)], angleOf(seat)) : [0, 0, 0]) : isMe(view.turn) || (watching() && rel(view.turn) === 0) ? camPos : headAt(view.turn);
    if (!at || (p.mood === 'happy' && p.cheer)) at = p.cheer || !at ? M.mix(camPos, [0, 0, 0], p.cheer ? 0 : 0.8) : at;
    if (shot && shot.kind === 'self' && isMe(seat)) at = camPos;
    const neck = M.mp(body, [0, 20, 0]), d = rotY(M.sub(at, neck), -ba), yaw = Math.atan2(-d[0], -d[2]) + Math.sin(now * 0.37 + p.seed) * 0.05, pit = Math.atan2(d[1], Math.hypot(d[0], d[2]));
    const gy = M.clamp(yaw, -0.85, 0.85), gp = M.clamp(pit * 0.75 + p.lean * 0.7, -0.5, 0.45);
    spring(p, 'yaw', 'vy', gy, 60, 13, dt); spring(p, 'pit', 'vp', gp + (p.mood === 'sad' ? -0.16 : 0) + (now < p.talk ? Math.sin(now * 9) * 0.04 : 0), 60, 13, dt); spring(p, 'roll', 'vr', (p.mood === 'smug' ? 0.12 : thinking ? 0.07 : 0) + (p.mood === 'laugh' ? Math.sin(now * 11) * 0.05 : 0), 50, 12, dt);
    const gk = 1 - Math.exp(-dt * 14); p.gaze[0] += (M.clamp((gy - p.yaw) * -1 + (yaw - gy) * -0.4, -0.42, 0.42) - p.gaze[0]) * gk; p.gaze[1] += (M.clamp(pit - p.pit + p.lean * 0.4, -0.45, 0.3) - p.gaze[1]) * gk;
    const sz = P.size(personOf(seat));
    p.head = M.mm(body, M.mm(M.trans([0, 23.4, -0.6]), M.mm(Q.mat(Q.mul(Q.axis([0, 1, 0], p.yaw - p.twist), Q.mul(Q.axis([1, 0, 0], p.pit), Q.axis([0, 0, 1], p.roll)))), M.scale([sz, sz, sz])))); p.ok = true;
  }
  function drawPerson(seat) {
    const p = person(seat), f = p.face, open = now < p.talk ? 0.2 + 0.45 * Math.abs(Math.sin(now * 11 + p.seed) * Math.sin(now * 6.3)) : f[1];
    folk.drawHead(personOf(seat), p.head, { smile: f[0], open, raise: f[2], tilt: f[3], blink: p.blink, gaze: p.gaze }); const c = cloth(seat); folk.drawTorso(p.m, c.mat === 5 ? { ...c, x: c.x + 2 } : c);
  }
  async function cheer(seat) {
    const p = person(seat); p.cheer = true; feel(seat, 'happy', 6); const r = arm(seat, 1), l = arm(seat, -1), free = [r, l].filter((a) => !a.busy); free.forEach((a) => a.busy++);
    const up = (a, y, pose) => ({ pos: [a.side * 13.5, y, 36], yaw: -a.side * 0.15, pitch: 1.25, roll: a.side * 0.25, pose });
    try { await Promise.all(free.map((a) => moveArm(a, up(a, 20, H.POSES.fist), 0.45, 2))); for (let i = 0; i < 4; i++) { await Promise.all(free.map((a) => moveArm(a, up(a, i % 2 ? 20 : 16, H.POSES.fist), 0.24, 0))); } } finally { free.forEach((a) => { a.busy--; void home(a, 0.6); }); }
    setTimeout(() => { p.cheer = false; }, 1500);
  }

  // ---- reactions
  const props = []; // {draw(t)}
  const smoke = [];
  function puff(p, v, size, life, alpha, col) { if (smoke.length < 90) smoke.push({ p: [...p], v, size, life, age: 0, alpha, seed: [Math.random() * 9, Math.random() * 9, Math.random() * 9], col: col || [0.75, 0.75, 0.78] }); }
  const mouth = (seat) => (rel(seat) === 0 && !watching() ? M.add(M.add(camPos, M.mul(camBase.f, asp < 0.8 ? 46 : 34)), M.mul(camBase.u, asp < 0.8 ? -9.5 : -8)) : person(seat).ok ? M.mp(person(seat).head, [0, -5, -7.4]) : rotY([0, 18, 38], bodyAngle(seat)));
  async function emote(seat, id) {
    const FEEL = { thumb: 'happy', wave: 'happy', slam: 'angry', point: 'smug', clap: 'laugh', knock: 'smug', say_luck: 'angry', say_king: 'smug', say_lock: 'smug', say_sorry: 'sad', say_wait: 'think', say_good: 'happy', say_hala: 'happy' }; if (FEEL[id]) feel(seat, FEEL[id], 2.6);
    if (id.startsWith('say_')) { S.turn(); talk(seat, 1.4); return bubble(seat, id); }
    const a = rightOf(seat), mine = rel(seat) === 0 && !watching(); if (a.busy) return bubble(seat, id); a.busy++; bubble(seat, id);
    const at = (p, yaw, pitch, roll, pose) => ({ pos: p, yaw, pitch, roll, pose }); const z = mine ? (asp < 0.8 ? 27 : 25) : 25;
    try {
      if (id === 'thumb') { await moveArm(a, at([6, 8, z], 0.55, 0.1, -1.5, H.POSES.thumb), 0.35, 1); await wait(0.9); }
      else if (id === 'wave') { await moveArm(a, at([9, 11, z], 0.1, 1.15, 0, H.POSES.open), 0.35, 1); for (let i = 0; i < 4; i++) await moveArm(a, at([9, 11, z], i % 2 ? 0.35 : -0.2, 1.15, i % 2 ? 0.35 : -0.35, H.POSES.open), 0.16, 0); }
      else if (id === 'point') { const t = st && view && view.turn != null && view.turn !== seat ? bodyAngle(view.turn) - bodyAngle(seat) : Math.PI; const p = rotY([0, 0, 18], t); await moveArm(a, at([6, 6, z], Math.atan2(-(p[0] - 6), -(p[2] - z)), 0.05, 0.1, H.POSES.point), 0.3, 1); for (let i = 0; i < 2; i++) { await moveArm(a, at([6, 6.8, z - 1], a.yaw, 0.12, 0.1, H.POSES.point), 0.13, 0); await moveArm(a, at([6, 6, z], a.yaw, 0, 0.1, H.POSES.point), 0.13, 0); } await wait(0.3); }
      else if (id === 'slam') { await moveArm(a, at([4, 17, z - 4], 0.2, 0.5, 0, H.POSES.flat), 0.3, 1); await moveArm(a, at([4, 1.6, z - 8], 0.15, 0, 0, H.POSES.flat), 0.09, 0, ease.in); S.slam(); shake = 0.9; hop(); await wait(0.3); }
      else if (id === 'tea') {
        const g = teaFor(seat), up = seatLocal(seat, M.add(g.base, [0, 3, 0])); const r = reachTo(a, up, H.POSES.glass, -0.1, mine, -0.7); await moveArm(a, r, 0.4, 2); S.glass(); g.held = a; g.off = M.sub(g.pos, pinchWorld(a));
        const mo = reachTo(a, seatLocal(seat, mouth(seat)), H.POSES.glass, 0, mine, -0.7); await moveArm(a, mo, 0.6, 2); await wait(0.7); await moveArm(a, r, 0.6, 2); g.held = null; g.pos = g.base; S.glass();
      } else if (id === 'cigarette') {
        a.prop = 'cig'; a.ember = 0.3; S.lighter(); const mo = { ...reachTo(a, seatLocal(seat, mouth(seat)), H.POSES.cig, 0.2, mine) }; mo.pose = H.POSES.cig;
        for (let i = 0; i < 2; i++) {
          await moveArm(a, mo, 0.6, 1.5); await tween(0.8, (k) => { a.ember = 0.3 + Math.sin(k * Math.PI) * 1.2; });
          await moveArm(a, at([8.5, 5, z + 2], 0.35, 0.12, -0.15, H.POSES.cig), 0.5, 1);
          const m = mouth(seat), dir = mine ? M.mul(camBase.f, 9) : rotY([0, 1, -8], bodyAngle(seat));
          for (let k = 0; k < 12; k++) { puff(M.add(m, [Math.random() - 0.5, Math.random() - 0.5, 0]), M.add(dir, [Math.random() * 3 - 1.5, 1.5 + Math.random() * 2, Math.random() * 2 - 1]), 1.4 + Math.random(), 2.2 + Math.random(), 0.2); await wait(0.05); }
          await wait(0.5);
        }
        a.prop = null;
      } else if (id === 'sibha') { a.prop = 'sibha'; await moveArm(a, at([5, 9, z], 0.35, 0.15, -0.5, H.POSES.cig), 0.4, 1); for (let i = 0; i < 8; i++) { S.bead(); a.bead = (a.bead || 0) + 1; await wait(0.26); } a.prop = null; }
      else if (id === 'clap') {
        const b = arm(seat, -1); const free = !b.busy; if (free) b.busy++;
        try {
          const pose = (s, gap) => at([s * gap, 8, z - 1], s * 0.16, 0.35, s * -1.35, H.POSES.open); await Promise.all([moveArm(a, pose(1, 9), 0.32, 1), free && moveArm(b, pose(-1, 9), 0.32, 1)]);
          for (let i = 0; i < 5; i++) { await Promise.all([moveArm(a, pose(1, 3.2), 0.09, 0, ease.in), free && moveArm(b, pose(-1, 3.2), 0.09, 0, ease.in)]); S.clap(); await Promise.all([moveArm(a, pose(1, 9), 0.13, 0), free && moveArm(b, pose(-1, 9), 0.13, 0)]); }
        } finally { if (free) { b.busy--; void home(b, 0.45); } }
      } else if (id === 'knock') { await moveArm(a, at([4, 7, z - 6], 0.2, 0.1, 0, H.POSES.fist), 0.3, 1); for (let i = 0; i < 3; i++) { await moveArm(a, at([4, 1.9, z - 6], 0.2, 0, 0, H.POSES.fist), 0.08, 0, ease.in); S.knock(); shake = 0.35; hop(); await moveArm(a, at([4, 5, z - 6], 0.2, 0.1, 0, H.POSES.fist), 0.15, 0); } }
      else if (id === 'coffee') { a.prop = 'cup'; S.glass(); await moveArm(a, reachTo(a, seatLocal(seat, mouth(seat)), H.POSES.glass, 0, mine, -0.7), 0.7, 2); await wait(0.8); for (let i = 0; i < 3; i++) { await moveArm(a, at([7, 8, z], 0.35, 0.1, i % 2 ? -0.9 : -0.4, H.POSES.glass), i ? 0.12 : 0.5, 0); } S.glass(); await wait(0.25); }
      else if (id === 'shisha') {
        a.prop = 'hose'; S.lighter(); const mo = { ...reachTo(a, seatLocal(seat, mouth(seat)), H.POSES.cig, 0.2, mine), pose: H.POSES.cig };
        await moveArm(a, mo, 0.7, 2); S.bubbles(); await wait(1.1); await moveArm(a, at([9, 5, z + 1], 0.35, 0.12, -0.15, H.POSES.cig), 0.5, 1);
        const m = mouth(seat), dir = mine ? M.mul(camBase.f, 10) : rotY([0, 1, -9], bodyAngle(seat));
        for (let k = 0; k < 22; k++) { puff(M.add(m, [Math.random() * 2 - 1, Math.random() - 0.5, 0]), M.add(dir, [Math.random() * 6 - 3, 1 + Math.random() * 3, Math.random() * 4 - 2]), 2 + Math.random() * 1.4, 2.8 + Math.random(), 0.22, [0.82, 0.83, 0.86]); await wait(0.045); }
        await wait(0.4);
      }
    } finally { a.prop = null; a.busy--; }
    await home(a, 0.45);
  }
  // ---- celebrations
  const sparks = [];
  function burst(id, o, n, sp) { const f = FX[id] || FX.confetti; for (let i = 0; i < n && sparks.length < 130; i++) { const an = Math.random() * 6.28, up = Math.random(); sparks.push({ p: [...o], v: [Math.cos(an) * sp * (0.3 + Math.random() * 0.7), (0.35 + up) * sp, Math.sin(an) * sp * (0.3 + Math.random() * 0.7)], g: f.x === 1 ? 9 : 15, life: 1.6 + Math.random() * 1.2, age: 0, rot: Math.random() * 6, w: Math.random() * 8 - 4, x: f.x, size: f.x === 1 ? 0.7 : f.x === 3 ? 0.85 : 0.6, col: f.cols[i % f.cols.length] }); } }
  async function celebrate(seat, big) {
    const id = (lookOf(seat) || {}).finish || 'confetti', a = angleOf(seat);
    for (let i = 0; i < (big ? 4 : 1); i++) { const o = id === 'fireworks' ? [Math.random() * 20 - 10, 12 + Math.random() * 6, Math.random() * 14 - 12] : rotY([Math.random() * 10 - 5, 3, 10], a); burst(id, o, big ? 34 : 26, id === 'fireworks' ? 11 : 15); if (id === 'fireworks') S.boom(); await wait(0.45); }
  }
  function drawSparks(dt) {
    for (let i = sparks.length - 1; i >= 0; i--) {
      const s = sparks[i]; s.age += dt; if (s.age > s.life) { sparks.splice(i, 1); continue; } s.v = [s.v[0] * (1 - dt), s.v[1] - s.g * dt, s.v[2] * (1 - dt)]; s.p = M.add(s.p, M.mul(s.v, dt)); if (s.p[1] < 0.25) { s.p[1] = 0.25; s.v = [0, 0, 0]; s.w = 0; } s.rot += s.w * dt;
      const c = Math.cos(s.rot), n = Math.sin(s.rot), fl = s.x === 0 || s.x === 2 ? Math.max(0.25, Math.abs(Math.cos(s.rot * 1.7))) : 1, r = M.add(M.mul(camBase.r, c), M.mul(camBase.u, n)), u = M.add(M.mul(camBase.r, -n), M.mul(camBase.u, c));
      R.draw(quad, { m: M.basis(M.mul(r, s.size), M.mul(u, s.size * fl), M.mul(camBase.f, -1), s.p), mat: 11, x: s.x, a: s.col, alpha: Math.min(1, (s.life - s.age) * 2.5), blend: true, noShadow: true });
    }
  }
  function hop() { for (const e of ents.values()) if (e.kind === 'chain' && !e.held) e.v = M.add(e.v, [(Math.random() - 0.5) * 2.4, 7 + Math.random() * 7, (Math.random() - 0.5) * 2.4]); }
  const teas = new Map();
  function teaFor(seat) {
    let g = teas.get(seat); const a = angleOf(seat), x = Math.min(W - 3.2, asp < 0.8 ? 12.6 : 20);
    const base = rotY([x, 0, (asp < 0.8 ? 19.5 : 19)], a); if (!g) { g = { pos: base, base }; teas.set(seat, g); } if (!g.held) { g.pos = base; } g.base = base; return g;
  }

  // ---- events
  async function handle(ev, snap) {
    const v = view;
    if (ev.type === 'deal') {
      hidePanels(); selected = null; pending = null; v.chain = []; v.startIndex = 0; v.hands = null; v.result = null; v.round = ev.round; v.hand = []; v.scores = snap.game.scores;
      for (const e of ents.values()) e.held = false; ents.clear(); HOLD.clear(); S.shuffle();
      const n = nSeats(), total = 28, per = 7; v.counts = Array(n).fill(0); v.boneyard = 0;
      for (let i = 0; i < total; i++) ent('d' + i, { pos: [(Math.random() - 0.5) * 20, 0.44, (Math.random() - 0.5) * 12], q: downQ(Math.random() * 6) });
      await tween(1.05, (k) => { let i = 0; for (const e of ents.values()) { const an = k * 5 + i * 0.9, r = 4 + (i % 7); e.pos = e.tp = [Math.cos(an) * r * 1.2, 0.44 + (i % 3) * 0.06, Math.sin(an * 1.1) * r * 0.75]; e.q = e.tq = downQ(an); i++; } });
      ents.clear(); const full = firstHands(snap, ev); v.hand = full; v.counts = Array(n).fill(per); v.boneyard = total - n * per;
      const before = new Map(); settle(true); let i = 0;
      for (const e of ents.values()) { before.set(e, 0); e.pos = [(Math.random() - 0.5) * 14, 0.44, (Math.random() - 0.5) * 8]; e.q = downQ(Math.random() * 6); e.delay = now + (i++ % 14) * 0.05; e.v = [0, 11, 0]; }
      await wait(1.0); v.turn = ev.opener; hud();
    } else if (ev.type === 'play') {
      const mine = isMe(ev.seat), k = key(ev.tile); v.turn = null; const slam = ev.left === 0;
      if (mine && pending && pending.k === k) { await pending.anim; pending = null; if (!v.chain.some((c) => key(c.t) === k)) commit(ev); settle(); return; }
      const l = landing(ev.tile, ev.end); const to = { p: [l.x, 0.44, l.z], q: flatQ(l.yaw) }; let src = k;
      if (!mine) { const n = v.counts[ev.seat]; src = 'o' + ev.seat + '_' + Math.floor(n / 2); if (!ents.has(src)) src = 'o' + ev.seat + '_' + (n - 1); const e = ents.get(src); if (e) { ents.delete(src); ents.set(k, e); reindex(ev.seat, n); } else ent(k, { pos: rotY([0, 2, 20], angleOf(ev.seat)), tile: l.placed }); }
      else if (!ents.has(k)) ent(k, { pos: [0, 2, 22], tile: l.placed });
      const e = ents.get(k); e.kind = 'chain'; e.tile = l.placed; if (!mine) v.counts[ev.seat] = ev.left; if (slam) closeUp(to.p, ev.seat); await carry(ev.seat, k, to, { slam }); commit(ev); settle(); last_(ev.left);
      if (ev.left === 1) { if (!mine) bubble(ev.seat, 'one'); feel(ev.seat, 'smug', 4); for (const x of st.seats) if (sideOf(x.seat) !== sideOf(ev.seat)) feel(x.seat, 'wow', 1.6); } else if (ev.tile[0] === ev.tile[1] && Math.random() < 0.5) feel(ev.seat, 'smug', 1.6);
    } else if (ev.type === 'draw') {
      const mine = isMe(ev.seat); if (!mine && !ents.has('o' + ev.seat + '_9') && ev.left > 8) feel(ev.seat, 'sad', 2); v.boneyard = Math.max(0, v.boneyard - 1); const src = 'b' + v.boneyard; v.counts[ev.seat] = ev.left;
      let k; if (mine) { const t = snap.game.hand.find((x) => !v.hand.some((y) => key(x) === key(y)) && !v.chain.some((c) => key(c.t) === key(x))); if (!t) { settle(); return; } v.hand = [...v.hand, t]; k = key(t); } else k = 'o' + ev.seat + '_' + (ev.left - 1);
      const e = ents.get(src); if (e) { ents.delete(src); ents.set(k, e); } else ent(k, { pos: [-(W - 3), 0.5, -8] });
      const r = mine ? myRack(v.hand.length - 1, v.hand.length) : oppRack(ev.seat, ev.left - 1, ev.left); const tile = mine ? v.hand[v.hand.length - 1] : [0, 0];
      ents.get(k).kind = mine ? 'mine' : 'opp'; const keep = [...ents]; await carry(ev.seat, k, r, { quiet: true, reveal: tile }); settle(); hud(); void keep;
    } else if (ev.type === 'pass') { bubble(ev.seat, 'pass'); feel(ev.seat, 'sad', 2.2); talk(ev.seat, 0.5); S.knock(); const a = rightOf(ev.seat); if (!a.busy) { const r = restOf(1, rel(ev.seat) === 0); await moveArm(a, { ...r, pos: M.add(r.pos, [-3, 2.5, -5]), pose: H.POSES.fist }, 0.18, 1); for (let i = 0; i < 2; i++) { await moveArm(a, { ...r, pos: M.add(r.pos, [-3, -0.4, -5]), pose: H.POSES.fist }, 0.08, 0); shake = 0.12; await moveArm(a, { ...r, pos: M.add(r.pos, [-3, 1.6, -5]), pose: H.POSES.fist }, 0.1, 0); } await home(a, 0.3); } }
    else if (ev.type === 'react') { void emote(ev.seat, ev.reaction); }
    else if (ev.type === 'round_end') {
      v.turn = null; v.hands = ev.hands; v.scores = ev.scores; v.counts = ev.hands.map((h) => h.length); v.hand = watching() ? [] : ev.hands[me()] || []; v.result = ev; hud(); settle(); await wait(0.7);
      for (const x of st.seats) feel(x.seat, ev.side == null ? 'wow' : x.side === ev.side ? 'happy' : ev.reason === 'locked' ? 'angry' : 'sad', 5);
      if (ev.side != null && ev.seat != null && (ev.over || !isMe(ev.seat))) void cheer(ev.seat);
      if (ev.over && ev.seat != null) { const gs = ev.winner != null ? st.seats.find((x) => x.side === ev.winner) : null; winnerShot(gs ? gs.seat : ev.seat); }
      const side = mySide(); if (ev.side == null) S.knock(); else { (ev.side === side || watching() ? S.win : S.lose)(); haptic(ev.side === side ? 'success' : 'light'); } if (ev.side != null && ev.seat != null) void celebrate(ev.seat, ev.over); if (ev.over && !calm) await wait(2.4); roundPanel(ev);
    }
  }
  // The tile that ends a round lands with a slam.
  function last_(left) { if (left === 0) { S.slam(); haptic('heavy'); shake = Math.max(shake, 0.7); hop(); } }
  /** The winning tile, seen from near and a little slower. */
  function closeUp(at) { pace = calm ? 1 : 0.55; camShot(1.5, 0.28, (p, c) => { const k = M.mix(c, at, 0.75); return [M.add(k, M.mul(M.sub(p, c), 0.5)), k]; }, 'final'); setTimeout(() => { pace = 1; }, 1200); }
  function winnerShot(seat) { const ba = bodyAngle(seat); camShot(4.4, 0.55, () => { const h = headAt(seat), o = asp < 0.8 ? 64 : 46; return [M.add(rotY([Math.sin(rt * 0.5) * 7, 24, ZB - o], ba), [0, 0, 0]), [h[0], 15, h[2]]]; }, 'winner'); }
  /** A look at oneself after changing clothes or character. */
  function selfie() { const ba = bodyAngle(me()); person(me()); feel(me(), 'happy', 3); camShot(3, 0.4, () => [rotY([5, 25, ZB - (asp < 0.8 ? 60 : 44)], ba), rotY([0, 14, ZB], ba)], 'self'); }
  const sideOf = (seat) => (st.room.mode === 'pairs' ? seat % 2 : seat);
  const mySide = () => (watching() ? -1 : sideOf(me()));
  // The snapshot may already be past the deal: rebuild the dealt hand.
  function firstHands(snap, ev) {
    if (watching()) return [];
    const later = snap.game.events.filter((e) => e.seq > ev.seq && e.type === 'play' && e.seat === me()).map((e) => e.tile);
    const end = snap.game.events.find((e) => e.seq > ev.seq && e.type === 'round_end');
    const now_ = end ? end.hands[me()] : snap.game.hand; const all = [...now_, ...later]; const draws = snap.game.events.filter((e) => e.seq > ev.seq && e.type === 'draw' && e.seat === me()).length;
    return draws ? all.slice(0, Math.max(0, all.length - draws)) : all;
  }
  function reindex(seat, n) { const list = []; for (let i = 0; i < n; i++) { const k = 'o' + seat + '_' + i; if (ents.has(k)) { list.push(ents.get(k)); ents.delete(k); } } list.forEach((e, i) => ents.set('o' + seat + '_' + i, e)); }
  function commit(ev) {
    const v = view, k = key(ev.tile); if (v.chain.some((c) => key(c.t) === k)) return;
    const entry = { t: ev.tile, s: ev.seat }; if (ev.end === 'left') { v.chain = [entry, ...v.chain]; v.startIndex++; } else { if (!v.chain.length) v.startIndex = 0; v.chain = [...v.chain, entry]; }
    if (isMe(ev.seat)) { v.hand = v.hand.filter((t) => key(t) !== k); v.counts[ev.seat] = v.hand.length; } else v.counts[ev.seat] = ev.left;
  }
  async function pump() {
    if (busy) return; busy = true;
    try {
      while (queue.length) {
        // Far behind (slow phone, just returned): the newest snapshot has every event.
        if (queue.length > 4) queue.splice(0, queue.length - 1);
        const snap = queue.shift(); wakeLoad = queue.length + 1;
        const evs = snap.game.events.filter((e) => e.seq > lastSeq);
        const dealt = evs.map((e) => e.type).lastIndexOf('deal');
        const gap = forced || !view || (evs.length && evs[0].seq > lastSeq + 1 && lastSeq >= 0) || lastSeq < 0 || evs.length > 14 || (dealt >= 0 && evs.slice(dealt).some((e) => e.type === 'draw' && isMe(e.seat)));
        forced = false; st = snap;
        if (gap) { lastSeq = snap.game.seq; hard(snap); }
        else for (const ev of evs) { lastSeq = ev.seq; try { await handle(ev, snap); } catch (err) { console.error(err); hard(snap); break; } }
        if (!queue.length) { if (!pending) adopt(snap); hud(); }
      }
    } finally { busy = false; wakeLoad = 0; hud(); }
  }
  function adopt(snap) {
    const g = snap.game; view.chain = g.chain.map((c) => ({ ...c })); view.startIndex = g.startIndex; const order = new Map((view.hand || []).map((t, i) => [key(t), i]));
    view.hand = [...g.hand].sort((a, b) => (order.has(key(a)) ? order.get(key(a)) : 99) - (order.has(key(b)) ? order.get(key(b)) : 99));
    const was = view.turn; view.counts = [...g.counts]; view.boneyard = g.boneyard; view.turn = g.turn; view.moves = g.moves; view.hands = g.hands; view.scores = g.scores; view.result = g.result; view.phase = g.phase; view.mustOpen = g.mustOpen;
    if (isMe(g.turn) && was !== me() && g.phase === 'playing') { S.turn(); haptic('light'); }
    settle();
  }
  function hard(snap) { pending = null; selected = null; shot = null; pace = 1; view = { chain: [], startIndex: 0, hand: [], counts: [], boneyard: 0, scores: [], moves: [] }; for (const e of ents.values()) e.held = false; ents.clear(); HOLD.clear(); for (const a of arms.values()) if (!a.busy) Object.assign(a, restOf(a.side, rel(a.seat) === 0)); adopt(snap); settle(true); if (snap.game.phase === 'round_over' || snap.game.phase === 'game_over') roundPanel({ ...snap.game.result, hands: snap.game.hands, scores: snap.game.scores, over: snap.game.phase === 'game_over', winner: snap.game.winner }); else hidePanels(); }

  // ---- input
  function movesFor(k) { return (view && view.moves || []).filter((m) => key(m.tile) === k); }
  function myTurn() { return view && st && !watching() && !replaying && st.room.status === 'active' && view.turn === me() && view.phase === 'playing' && !busy && !pending; }
  function tryPlay(k, end) {
    const ms = movesFor(k); if (!myTurn() || !ms.length) return; const m = ms.find((x) => x.end === end) || ms[0];
    const tile = view.hand.find((t) => key(t) === k); if (!tile) return; const l = landing(tile, m.end); selected = null;
    const e = ents.get(k); e.tile = l.placed[0] === tile[0] ? l.placed : l.placed; if (l.placed[0] !== tile[0]) { e.q = Q.mul(e.q, flatQ(Math.PI)); e.tq = e.q; }
    e.kind = 'chain'; pending = { k, at: rt, anim: null }; view.moves = []; hud();
    const slam = view.hand.length === 1; if (slam) closeUp([l.x, 0.44, l.z]);
    const mine_ = pending; pending.anim = carry(me(), k, { p: [l.x, 0.44, l.z], q: flatQ(l.yaw) }, { slam }).then(() => { if (pending !== mine_) return; commit({ tile: l.placed, seat: me(), end: m.end, left: view.hand.length - 1 }); settle(); last_(view.hand.length); });
    send({ type: 'play', tile, end: m.end });
  }
  let down = null;
  function nearest(x, y) {
    let best = null, bd = 1e9;
    if (selected && myTurn()) for (const m of movesFor(selected)) { const l = landing(view.hand.find((t) => key(t) === selected), m.end), p = toScreen([l.x, 0.44, l.z]), s = window.innerHeight * 3.1 / p[2]; const d = Math.hypot(p[0] - x, p[1] - y); if (d < Math.max(26, s) && d < bd) { bd = d; best = { end: m.end }; } }
    if (best) return best;
    for (const [k, e] of ents) { if (e.kind !== 'mine') continue; const p = toScreen(M.add(e.pos, [0, 0.3, 0])), s = window.innerHeight * 1.35 / p[2]; const dx = Math.abs(p[0] - x) / (s * 1.55), dy = Math.abs(p[1] - y) / (s * 2.6); const d = Math.max(dx, dy); if (d < 1.15 && d < bd) { bd = d; best = { k }; } }
    if (best) return best;
    for (const e of ents.values()) if (e.kind === 'bone') { const p = toScreen(e.pos); if (Math.hypot(p[0] - x, p[1] - y) < 34) return { bone: 1 }; }
    return null;
  }
  canvas.addEventListener('pointerdown', (e) => { down = [e.clientX, e.clientY]; awake = rt; });
  canvas.addEventListener('pointerup', (e) => {
    if (!down || Math.hypot(e.clientX - down[0], e.clientY - down[1]) > 24) { down = null; return; } down = null; closeMenus(); awake = rt; if (shot && shot.kind !== 'final') shot = null;
    const hit = nearest(e.clientX, e.clientY);
    if (!hit) { if (selected) { selected = null; settle(); } return; }
    if (hit.end) return tryPlay(selected, hit.end);
    if (hit.bone) { if (myTurn() && !view.moves.length && view.boneyard) act('draw'); return; }
    if (selected === hit.k) { if (movesFor(hit.k).length && myTurn()) tryPlay(hit.k); else { toast(myTurn() ? 'هذه القطعة ما تركب هنا' : 'انتظر دورك'); } return; }
    selected = hit.k; S.pick(); haptic('light'); settle();
  });
  let acting = 0;
  function act(type) { if (rt - acting < 0.6) return; acting = rt; send({ type }); }

  // ---- HUD
  const REACT = { thumb: '👍', wave: '👋', slam: '💥', tea: '🍵', point: '👉', cigarette: '🚬', sibha: '📿', clap: '👏', knock: '✊', coffee: '☕', shisha: '💨', pass: 'باص', one: 'باقيله وحدة!' };
  function bubble(seat, id) { const b = document.createElement('div'); const say = id.startsWith('say_') && profile && profile.items.phrase ? profile.items.phrase.find((x) => x.id === id) : null; b.className = 'bubble' + (say || id === 'pass' || id === 'one' ? ' say' : ''); b.textContent = say ? say.name : REACT[id] || ''; const a = angleOf(seat); const p = rel(seat) === 0 ? toScreen(rotY([0, 5, seatRadius(a) - 3], a)) : toScreen(M.add(headAt(seat), [0, 4, 0])); b.style.left = M.clamp(p[0], 50, window.innerWidth - 50) + 'px'; b.style.top = M.clamp(p[1], 80, window.innerHeight - 150) + 'px'; document.body.appendChild(b); setTimeout(() => b.remove(), 1900); }
  let toastT = 0; function toast(s) { const t = $('toast'); t.textContent = s; t.classList.add('on'); clearTimeout(toastT); toastT = setTimeout(() => t.classList.remove('on'), 1900); }
  const el = (tag, cls, txt) => { const e = document.createElement(tag); if (cls) e.className = cls; if (txt != null) e.textContent = txt; return e; };
  function hud() {
    if (!st) return; const lobby = st.room.status === 'lobby';
    $('scores').replaceChildren(...(st.game.scores || []).map((s, i) => { const names = st.seats.filter((x) => x.side === i); const mine = i === mySide(); const d = el('div', 'score' + (mine ? ' mine' : '')); d.append(el('span', 'nm', mine ? (st.room.mode === 'pairs' ? 'فريقنا' : 'أنت') : st.room.mode === 'pairs' ? 'الخصم' : (names[0] && names[0].name) || '—'), el('b', '', String((view && view.scores && view.scores[i]) || 0))); return d; }));
    $('target').textContent = 'من ' + st.room.target + (st.room.rules && st.room.rules.draw === false ? ' · بدون سحب' : '') + (st.watchers ? ' · 👁 ' + st.watchers : '');
    document.body.classList.toggle('watch', watching());
    const wrap = $('names'); wrap.replaceChildren(); tags = [];
    st.seats.forEach((s) => { if (isMe(s.seat)) return; const d = el('div', 'name' + (view && view.turn === s.seat && view.phase === 'playing' ? ' on' : '') + (s.away ? ' away' : '')); d.append(el('span', '', (TIER[s.tier] || '') + (s.name || 'لاعب')), el('i', '', s.isBot ? PERSONA[s.persona] || 'آلي' : s.away ? 'غائب' : s.level ? 'م' + s.level : '')); wrap.append(d); tags.push([d, s.seat]); });
    placeTags();
    $('lobby').classList.toggle('on', lobby);
    if (!lobby && !helped) { helped = true; try { if (localStorage.getItem('domino.help') !== '1') $('help').classList.add('on'); } catch (_) { /* no storage: the ? button is there */ } }
    if (lobby) {
      // A tournament table: a talk minute before the first deal, "ready" for everyone, no code.
      const talk = st.room.eventId != null, mine = st.seats.find((x) => x.seat === me()) || {};
      $('code').textContent = talk ? '' : st.room.inviteCode; $('code').previousElementSibling.textContent = talk ? 'دقيقة سوالف قبل التوزيع' : 'رمز الطاولة';
      $('seats').replaceChildren(...Array.from({ length: nSeats() }, (_, i) => { const s = st.seats.find((x) => x.seat === i); return el('div', 'seat' + (s ? ' full' : ''), s ? s.name : 'مقعد فارغ'); }));
      $('invite').style.display = st.room.visibility === 'private' ? '' : 'none'; $('share').style.display = talk ? 'none' : '';
      $('start').textContent = talk ? (st.talk && st.talk.meReady ? 'مستعد ✓' : 'مستعد') : 'ابدأ';
      $('start').style.display = talk ? (st.watching ? 'none' : '') : st.room.hostUserId === mine.userId ? '' : 'none';
      $('lobbyHint').textContent = talk ? 'سولفوا بالصوت. يبدأ لما الكل يضغط «مستعد» أو تخلص الدقيقة.' : st.room.visibility === 'public' ? 'نبحث عن لاعبين…' : 'شارك الرمز مع أصدقائك. المقاعد الفارغة يكملها لاعب آلي.';
    }
    const mineTurn = myTurn(); $('draw').style.display = mineTurn && !view.moves.length && view.boneyard > 0 ? '' : 'none'; $('pass').style.display = mineTurn && !view.moves.length && !view.boneyard ? '' : 'none';
    $('hint').textContent = !view || lobby ? '' : mineTurn ? (view.mustOpen ? 'ابدأ بالقطعة ' + view.mustOpen.join(' | ') : view.moves.length ? 'دورك' : view.boneyard ? 'ما عندك — اسحب' : 'ما عندك — باص') : '';
    $('hint').classList.toggle('on', !!$('hint').textContent); $('bone').textContent = view && view.boneyard ? '🁢 ' + view.boneyard : '';
  }
  const TIER = { 2: '🥈', 3: '🥇', 4: '💎' }, PERSONA = { haji: 'الهادئ', fast: 'المستعجل', fox: 'الخبيث', joker: 'المرح' };
  let tags = [];
  function placeTags() { const off = !!shot && (shot.kind === 'winner' || shot.kind === 'self'); $('names').style.opacity = off ? 0 : 1; if (off) return; for (const [d, seat] of tags) { const a = angleOf(seat), p = rel(seat) === 0 ? [window.innerWidth / 2, window.innerHeight * 0.8] : toScreen(rotY([0, 4.5, ZB - 8], bodyAngle(seat))); const x = M.clamp(p[0], 54, window.innerWidth - 54), y = Math.max(96, p[1]); if (d._x !== (x | 0) || d._y !== (y | 0)) { d._x = x | 0; d._y = y | 0; d.style.transform = 'translate(-50%,-50%) translate(' + x.toFixed(1) + 'px,' + y.toFixed(1) + 'px)'; } void a; } }
  function hidePanels() { $('panel').classList.remove('on'); }
  function roundPanel(r) {
    if (tut) return;
    const gw = r.over && r.winner != null ? r.winner : r.side, onTime = gw !== r.side;
    const mine = mySide(), won = gw === mine, p = $('panel'), who = (st.seats.find((x) => x.side === gw) || {}).name || 'لاعب'; p.className = 'on ' + (gw == null ? 'tie' : won ? 'won' : 'lost');
    $('pTitle').textContent = watching() ? (r.side == null ? 'قفل بدون فائز' : (r.over ? '🏆 ' : '') + 'فاز ' + who) : r.over ? (won ? '🏆 فزت باللعبة!' : 'انتهت اللعبة') : r.side == null ? 'قفل بدون فائز' : won ? (r.reason === 'locked' ? 'قفلت لصالحك' : 'دومنة! فزت بالجولة') : r.reason === 'locked' ? 'قفلت على الخصم' : 'راحت الجولة';
    $('pPoints').textContent = onTime ? 'خلص الوقت، وفاز المتقدم بالنقاط' : r.side == null ? 'تعادل النقاط' : '+' + r.points; const list = $('pList'); list.replaceChildren();
    st.seats.forEach((s) => { const d = el('div', 'row' + (s.side === gw ? ' w' : '')); d.append(el('span', '', isMe(s.seat) ? 'أنت' : s.name), el('small', '', 'باقي ' + r.totals[s.seat]), el('b', '', String(r.scores[s.side]))); list.append(d); });
    const rw = st.reward; $('pReward').textContent = r.over && rw ? (rw.gained ? '+' + rw.gained + ' خبرة' : '') + (rw.leveledUp ? ' · صعدت للمستوى ' + rw.level : '') + (rw.leaguePoints ? ' · ' + (rw.leaguePoints > 0 ? '+' : '') + rw.leaguePoints + ' دوري' : '') + (rw.badges && rw.badges.length ? ' · 🏅 ' + rw.badges.join('، ') : '') : '';
    const un = r.over && rw && rw.unlocked || []; $('pGifts').replaceChildren(...un.slice(0, 6).map((u) => { const able = LOOK_KINDS.some((x) => x[0] === u.kind); const b = el('button', 'gift'); b.append(swatch(u.kind, u.id), el('small', '', u.name), el('em', '', able ? 'استخدمها' : 'جديد')); if (able) b.onclick = () => { equip(u.kind, u.id); b.lastChild.textContent = 'مستخدمة ✓'; }; return b; })); if (un.length) S.gift();
    $('pNext').textContent = r.over ? '' : 'الجولة التالية بعد لحظات…'; const cup = st.room.cupId || st.room.eventId; $('again').textContent = cup ? 'العودة للبطولة' : 'لعبة جديدة'; $('again').style.display = r.over && !watching() ? '' : 'none'; $('exit2').style.display = r.over ? '' : 'none'; $('extras').style.display = r.over && !tut ? '' : 'none'; $('share2').style.display = watching() ? 'none' : '';
  }
  let helped = false;
  let openMenu = null; const closeMenus = () => { openMenu = null; $('reacts').classList.remove('on'); $('looks').classList.remove('on'); };
  function menus() {
    if (!profile) return; $('lvl').textContent = 'مستوى ' + profile.level; const span = Math.max(1, profile.nextLevelXp - profile.levelXp); $('xp').style.width = M.clamp((profile.xp - profile.levelXp) / span * 100, 0, 100) + '%';
    const react = (it) => { if (!it.unlocked) return toast('تُفتح: ' + it.lock); if (it.adult && !adultOk(it.id)) return; closeMenus(); if (rt - emoted < 2.6) return; emoted = rt; send({ type: 'react', id: it.id }); };
    $('reacts').replaceChildren(...profile.items.reaction.map((it) => { const b = el('button', it.unlocked ? '' : 'locked'); b.append(el('span', 'ic', REACT[it.id]), el('small', '', it.unlocked ? it.name : it.lock)); b.onclick = () => react(it); return b; }),
      ...(profile.items.phrase || []).map((it) => { const b = el('button', 'phrase' + (it.unlocked ? '' : ' locked'), it.unlocked ? it.name : '🔒 ' + it.name); b.onclick = () => react(it); return b; }));
    const body = $('lookBody'), tabs = el('div', 'tabs'), row = el('div', 'opts');
    if (!profile.items[lookTab]) lookTab = 'tiles';
    LOOK_KINDS.forEach(([kind, title]) => { if (!profile.items[kind]) return; const b = el('button', kind === lookTab ? 'sel' : '', title); b.onclick = () => { lookTab = kind; menus(); }; tabs.append(b); });
    profile.items[lookTab].forEach((it) => { const on = profile.look[lookTab] === it.id, b = el('button', (on ? 'sel ' : '') + (it.unlocked ? '' : 'locked')); b.append(swatch(lookTab, it.id), el('small', '', it.name), el('em', '', it.unlocked ? (on ? 'مستخدم' : '') : (it.badge ? '🏅 ' : '🔒 ') + it.lock)); b.onclick = () => { if (!it.unlocked) return toast('تُفتح: ' + it.lock); equip(lookTab, it.id); if (lookTab === 'finish') void celebrate(me(), false); }; row.append(b); });
    body.replaceChildren(tabs, row);
  }
  const LOOK_KINDS = [['tiles', 'القطع'], ['back', 'الظهر'], ['table', 'الطاولة'], ['hand', 'الكف'], ['sleeve', 'الملابس'], ['room', 'المكان'], ['finish', 'الاحتفال'], ['person', 'الشخصية']];
  LOOK_KINDS.unshift(LOOK_KINDS.pop()); let lookTab = 'person';
  const ICONS = { person: { sara: '🧕', noor: '👩', zahraa: '🧕', maryam: '👧', ali: '👦', hussein: '🧢', yousif: '🤓', shab: '👦', khala: '🧕', haji: '👳', ustath: '👨‍🏫', usta: '👷', doctora: '👩‍⚕️', captain: '🧢', sheikh: '🕌', singer: '😎', pasha: '🎩', champ: '👑' }, back: { plain: '▭', lines: '▣', star: '✴', palm: '🌴', sun: '☀' }, room: { cafe: '🏮', roof: '🌙', sunset: '🌅', garden: '🌿', palace: '👑' }, finish: { confetti: '🎊', spark: '✨', petals: '🌹', fireworks: '🎆', stars: '⭐' } };
  function swatch(kind, id) { const sw = el('i', 'sw'), c = (kind === 'tiles' ? TILES : kind === 'table' ? TABLES : kind === 'hand' ? HANDS : kind === 'sleeve' ? SLEEVES : {})[id]; if (c) sw.style.background = 'rgb(' + c.a.map((x) => Math.round(Math.pow(x, 0.45) * 255)).join(',') + ')'; else sw.textContent = (ICONS[kind] && ICONS[kind][id]) || REACT[id] || '💬'; return sw; }
  function equip(kind, id) { if (profile) profile.look[kind] = id; const s = st && st.seats.find((x) => x.seat === me()); if (s) s.look[kind] = id; settle(); menus(); ambience(); send({ type: 'equip', kind, id }); if (kind === 'person' || kind === 'sleeve') { closeMenus(); if (st && st.room.status === 'active') selfie(); } }
  let adultId = 'cigarette';
  function adultOk(id) { adultId = id; try { if (localStorage.getItem('domino.adult') === '1') return true; } catch (_) { /* ask every time */ } $('adult').classList.add('on'); return false; }
  $('adultYes').onclick = () => { try { localStorage.setItem('domino.adult', '1'); } catch (_) { /* session only */ } $('adult').classList.remove('on'); closeMenus(); emoted = rt; send({ type: 'react', id: adultId }); };
  $('adultNo').onclick = () => $('adult').classList.remove('on');
  $('bReact').onclick = () => { const on = openMenu !== 'r'; closeMenus(); if (on) { openMenu = 'r'; $('reacts').classList.add('on'); } };
  $('bLook').onclick = () => { const on = openMenu !== 'l'; closeMenus(); if (on) { openMenu = 'l'; $('looks').classList.add('on'); } };
  $('bView').onclick = () => { topView = !topView;  setTimeout(hud, 700); try { localStorage.setItem('domino.top', topView ? '1' : '0'); } catch (_) { /* session only */ } };
  const help = (on) => { $('help').classList.toggle('on', on); if (!on) try { localStorage.setItem('domino.help', '1'); } catch (_) { /* shown again */ } };
  $('bHelp').onclick = () => help(true); $('helpOk').onclick = () => help(false);
  $('bMute').onclick = () => { muted = !muted; ambience(); try { localStorage.setItem('domino.mute', muted ? '1' : '0'); } catch (_) { /* session only */ } $('bMute').textContent = muted ? '🔇' : '🔊'; };
  $('bMute').textContent = muted ? '🔇' : '🔊';
  $('bExit').onclick = () => exit();
  const exit = () => { if (watching() || tut) return send({ type: 'leave' }); if (st && st.room.status === 'active') $('leave').classList.add('on'); else send({ type: 'leave' }); };
  $('leaveYes').onclick = () => { $('leave').classList.remove('on'); send({ type: 'leave' }); }; $('leaveNo').onclick = () => $('leave').classList.remove('on');
  $('draw').onclick = () => act('draw'); $('pass').onclick = () => act('pass'); $('start').onclick = () => act('start'); $('again').onclick = () => send({ type: st.room.cupId || st.room.eventId ? 'cup' : 'again' }); $('replay').onclick = () => void replay(); $('share2').onclick = () => { snapText = $('pTitle').textContent; hidePanels(); wantShot = 2; }; $('invite').onclick = () => send({ type: 'invite' }); $('exit2').onclick = () => send({ type: 'leave' }); $('share').onclick = () => send({ type: 'share', code: st.room.inviteCode });

  // ---- bridge
  function receive(msg) {
    if (msg.type === 'tutorial') return tutorial();
    if (msg.type === 'state') {
      if (tut && !msg.local) return;
      const s = msg.state; if (queue.length && queue[queue.length - 1].room.stateVersion > s.room.stateVersion) return; if (st && st.room.id === s.room.id && st.room.stateVersion > s.room.stateVersion) return; if (st && st.room.id !== s.room.id) { lastSeq = -1; view = null; queue = []; arms.clear(); teas.clear(); persons.clear(); shot = null; pace = 1; }
      turnEndsAt = s.turnEndsInMs == null ? 0 : rt + s.turnEndsInMs / 1000; dealAt = s.nextDealInMs == null ? 0 : rt + s.nextDealInMs / 1000; startAt = s.startsInMs == null ? 0 : rt + s.startsInMs / 1000; $('loading').classList.add('off'); queue.push(s); if (!st) st = s; void pump();
    } else if (msg.type === 'profile') { profile = msg.profile; menus(); }
    else if (msg.type === 'reject') { toast(msg.text || 'تعذر تنفيذ الحركة'); if (msg.state) { const p = pending; const fix = () => { pending = null; queue = []; lastSeq = -1; forced = true; receive({ type: 'state', state: msg.state }); }; if (p && p.anim) p.anim.then(fix); else fix(); } else if (pending) { const p = pending, back = () => { pending = null; if (st) { lastSeq = -1; forced = true; receive({ type: 'state', state: st }); } }; if (p.anim) p.anim.then(back); else back(); } }
    else if (msg.type === 'toast') toast(msg.text);
    else if (msg.type === 'profilePreview') selfie();
    else if (msg.type === 'back') exit();
  }
  window.DominoScene = { receive: (m) => receive(typeof m === 'string' ? JSON.parse(m) : m), at: (k) => ents.get(k) && toScreen(M.add(ents.get(k).pos, [0, 0.3, 0])), land: (k, end) => { const l = landing(view.hand.find((t) => key(t) === k), end); return toScreen([l.x, 0.44, l.z]); }, debug: () => ({ st, view, ents: ents.size, busy, queue: queue.length, pending }) };
  window.addEventListener('message', (e) => { if (e.origin !== window.location.origin || !e.data || !e.data.dominoIn) return; window.DominoScene.receive(e.data.dominoIn); });

  // ---- replay of the last moves, from what the table already showed
  let replaying = false;
  async function replay() {
    if (replaying || busy || !st) return; const evs = st.game.events, d = evs.map((e) => e.type).lastIndexOf('deal'), plays = evs.slice(d + 1).filter((e) => e.type === 'play').slice(-6), end = [...evs].reverse().find((e) => e.type === 'round_end'); if (!plays.length) return toast('لا توجد إعادة لهذه الجولة');
    replaying = true; busy = true; hidePanels(); shot = null;
    try {
      const keep = new Set(plays.map((e) => key(e.tile))), chain = st.game.chain.filter((c) => !keep.has(key(c.t))), cut_ = st.game.chain.findIndex((c, i) => i >= st.game.startIndex && keep.has(key(c.t)));
      void cut_; const leftCut = plays.filter((e) => e.end === 'left').length;
      view.chain = chain.map((c) => ({ ...c })); view.startIndex = chain.length ? Math.max(0, st.game.startIndex - leftCut) : 0; view.hands = null; view.hand = []; view.counts = Array(nSeats()).fill(0); view.phase = 'replay'; ents.clear(); HOLD.clear();
      for (const e of plays) view.counts[e.seat]++; settle(true); camShot(60, 0.6, (p, c) => { const a = Math.sin(rt * 0.35) * 0.35; return [M.add(c, rotY(M.mul(M.sub(p, c), 0.82), a)), c]; }, 'replay'); await wait(0.6);
      for (const e of plays) { const l = landing(e.tile, e.end), k = key(e.tile), n = --view.counts[e.seat]; const src = ents.get('o' + e.seat + '_' + n); if (src) { ents.delete('o' + e.seat + '_' + n); ents.set(k, src); src.tile = l.placed; src.kind = 'chain'; } else ent(k, { pos: rotY([0, 2, seatRadius(angleOf(e.seat))], angleOf(e.seat)), tile: l.placed, kind: 'chain' }); const last1 = e === plays[plays.length - 1] && e.left === 0; if (last1) closeUp([l.x, 0.44, l.z]); await carry(e.seat, k, { p: [l.x, 0.44, l.z], q: flatQ(l.yaw) }, { slam: last1 }); const entry = { t: l.placed, s: e.seat }; if (e.end === 'left') { view.chain = [entry, ...view.chain]; view.startIndex++; } else view.chain = [...view.chain, entry]; settle(); if (last1) last_(0); await wait(0.25); }
      await wait(0.8);
    } catch (err) { console.error(err); } finally { replaying = false; busy = false; shot = null; hard(st); if (end && end.seat != null) void 0; void pump(); }
  }

  // ---- a picture of the result to share
  let wantShot = 0, snapText = '';
  function takeShot() {
    const w = Math.min(1080, canvas.width), h = Math.round(canvas.height * w / canvas.width), c2 = document.createElement('canvas'); c2.width = w; c2.height = h; const g = c2.getContext('2d'); g.drawImage(canvas, 0, 0, w, h);
    const gr = g.createLinearGradient(0, h * 0.72, 0, h); gr.addColorStop(0, 'rgba(8,5,3,0)'); gr.addColorStop(1, 'rgba(8,5,3,.92)'); g.fillStyle = gr; g.fillRect(0, h * 0.72, w, h * 0.28); g.textAlign = 'center'; g.direction = 'rtl'; g.fillStyle = '#e9c27a'; g.font = '700 ' + Math.round(w * 0.075) + 'px Tajawal,"Noto Sans Arabic",sans-serif'; g.fillText(snapText, w / 2, h * 0.9); g.fillStyle = '#f6ecd9'; g.font = Math.round(w * 0.042) + 'px Tajawal,"Noto Sans Arabic",sans-serif';
    g.fillText(st.seats.map((s) => (isMe(s.seat) ? 'أنا' : s.name) + ' ' + ((view.scores && view.scores[s.side]) || 0)).join('  ·  '), w / 2, h * 0.95); g.fillText('دومينو مسلكي', w / 2, h * 0.985);
    send({ type: 'shareImage', data: c2.toDataURL('image/jpeg', 0.82), text: snapText + ' - دومينو مسلكي' }); if (st.game.result) roundPanel({ ...st.game.result, hands: st.game.hands, scores: st.game.scores, over: true, winner: st.game.winner });
  }

  // ---- learning: a small game played on this page only
  function tutorial() {
    const T = { hands: [[[6, 6], [3, 6], [3, 5], [0, 4], [1, 2]], [[4, 6], [0, 3], [2, 5], [1, 1], [0, 0]]], bone: [[2, 2], [1, 4], [4, 5], [2, 3], [0, 1]], chain: [], start: 0, turn: 0, must: [6, 6], seq: 0, events: [], phase: 'playing', ver: 0, result: null, seen: {}, over: false };
    const has = (t, n) => t[0] === n || t[1] === n, ends = () => (T.chain.length ? [T.chain[0].t[0], T.chain[T.chain.length - 1].t[1]] : null);
    const legal = (seat) => T.hands[seat].flatMap((t) => { const e = ends(); if (!e) return T.must && key(T.must) !== key(t) ? [] : [{ tile: t, end: 'start' }]; return [...(has(t, e[0]) ? [{ tile: t, end: 'left' }] : []), ...(has(t, e[1]) ? [{ tile: t, end: 'right' }] : [])]; });
    const push_ = (ev) => { T.seq++; T.events.push({ seq: T.seq, ...ev }); };
    const finish = (seat, reason) => { const tot = T.hands.map((h) => h.reduce((a, t) => a + t[0] + t[1], 0)), side = seat != null ? seat : tot[0] === tot[1] ? null : tot[0] < tot[1] ? 0 : 1, points = side == null ? 0 : tot[1 - side]; T.phase = 'game_over'; T.turn = null; T.result = { reason, seat: side, side, points, totals: tot, bySide: tot }; push_({ type: 'round_end', reason, seat: side, side, points, totals: tot, hands: T.hands.map((h) => [...h]), scores: side === 0 ? [points, 0] : side === 1 ? [0, points] : [0, 0], over: true }); T.over = true; };
    const put = (seat, tile, end) => { const i = T.hands[seat].findIndex((t) => key(t) === key(tile)); if (i < 0) return; const t = T.hands[seat].splice(i, 1)[0], e = ends(); let p = t; if (end === 'left') { p = t[1] === e[0] ? t : [t[1], t[0]]; T.chain.unshift({ t: p, s: seat }); T.start++; } else if (end === 'right') { p = t[0] === e[1] ? t : [t[1], t[0]]; T.chain.push({ t: p, s: seat }); } else T.chain.push({ t: p, s: seat }); T.must = null; T.pass = 0; push_({ type: 'play', seat, tile: p, end, left: T.hands[seat].length }); if (!T.hands[seat].length) finish(seat, 'domino'); else T.turn = 1 - seat; };
    const draw_ = (seat) => { const t = T.bone.pop(); T.hands[seat].push(t); push_({ type: 'draw', seat, left: T.hands[seat].length, boneyard: T.bone.length }); };
    const pass_ = (seat) => { T.pass = (T.pass || 0) + 1; push_({ type: 'pass', seat }); if (T.pass > 1) finish(null, 'locked'); else T.turn = 1 - seat; };
    const emit = () => { T.ver++; receive({ local: true, type: 'state', state: JSON.parse(JSON.stringify({ room: { id: -1, inviteCode: '', hostUserId: 1, mode: 'duel', visibility: 'solo', status: T.over ? 'completed' : 'active', target: 51, stateVersion: T.ver }, mySeat: 0, seats: [{ seat: 0, side: 0, userId: 1, isBot: false, name: 'أنت', look: (profile && profile.look) || {} }, { seat: 1, side: 1, userId: null, isBot: true, name: 'الحجي', persona: 'haji', look: { person: 'haji', sleeve: 'white', hand: 'tan', tiles: 'ivory' } }], game: { mode: 'duel', target: 51, round: 1, phase: T.phase, scores: T.result && T.result.side != null ? [0, 1].map((i) => (i === T.result.side ? T.result.points : 0)) : [0, 0], chain: T.chain, startIndex: T.start, ends: ends(), turn: T.turn, boneyard: T.bone.length, counts: T.hands.map((h) => h.length), hand: T.hands[0], moves: T.turn === 0 && T.phase === 'playing' ? legal(0) : [], mustOpen: T.turn === 0 ? T.must : null, result: T.result, hands: T.over ? T.hands : null, seq: T.seq, events: T.events }, turnEndsInMs: null, turnSeconds: 25, reward: null })) }); coach(); };
    const coach = () => {
      const c = $('coach'); let text = '';
      if (T.over) text = T.result.side === 0 ? 'عاشت إيدك! خلّصت الدرس. اللي يفوز ياخذ مجموع نقاط القطع الباقية عند الخصم.' : 'خلص الدرس. اللي تخلص إيده أول، أو تقفل ونقاطه أقل، يفوز بالجولة.';
      else if (T.turn !== 0) text = 'دور الحجي… شوف شنو ينزّل.';
      else if (T.must) text = 'الجولة الأولى تبدأ بأكبر دوشة. اضغط 6|6 حتى ترتفع، واضغطها مرة ثانية تنزل.';
      else if (!legal(0).length) text = T.bone.length ? 'ما عندك قطعة تركب. اضغط «اسحب» لحد ما تلگه.' : 'ما عندك وخلص السحب. اضغط «باص».';
      else { const two = legal(0).some((m) => legal(0).some((o) => o !== m && key(o.tile) === key(m.tile))); text = two && !T.seen.two ? 'هاي القطعة تركب بالجهتين: ارفعها واضغط المكان الأخضر اللي تريده.' : !T.seen.one ? 'القطع المضيئة بس هي اللي تركب: لازم رقمها يساوي رقم أحد الطرفين.' : 'اختار بعقل: حافظ على أرقام متنوعة بإيدك، وتخلّص من القطع الثقيلة بكير.'; if (two) T.seen.two = 1; T.seen.one = 1; }
      $('coachText').textContent = text; c.classList.add('on'); $('coachDone').style.display = T.over ? '' : 'none';
    };
    const bot = () => { if (T.over || T.turn !== 1) return; const ms = legal(1); if (ms.length) put(1, ms[0].tile, ms[0].end); else if (T.bone.length) { draw_(1); emit(); return void setTimeout(bot, 1700); } else pass_(1); emit(); };
    tut = { take: (m) => {
      if (m.type === 'play') put(0, m.tile, m.end); else if (m.type === 'draw') draw_(0); else if (m.type === 'pass') pass_(0); else if (m.type === 'react') push_({ type: 'react', seat: 0, reaction: m.id }); else if (m.type === 'again') { tutorial(); return true; } else return ['resync', 'equip', 'share', 'invite'].includes(m.type);
      emit(); setTimeout(bot, 2300); return true;
    } };
    $('coachDone').onclick = () => { const s2 = tut; tut = null; send({ type: 'tutorialDone' }); tut = s2; };
    helped = true; st = null; view = null; queue = []; lastSeq = -1; ents.clear(); push_({ type: 'deal', round: 1, opener: 0 }); emit();
  }

  // ---- drawing
  const rgb = (c) => c;
  function drawTile(e) {
    const k = TILES[e.skin] || TILES.ivory; const can = e.kind === 'mine' && myTurn() && movesFor(key(e.tile)).length > 0;
    let a = k.a; if (e.kind === 'mine' && myTurn() && !can && view.moves.length) a = M.mul(a, 0.5);
    R.draw(tileMesh, { m: Q.mat(e.q, e.pos), mat: 1, a: rgb(a), b: k.b, c: k.c, pr: k.pr, tile: e.tile, glow: can ? 0.6 + 0.4 * Math.sin(now * 4) : 0, x: BACKS[lookOf(e.owner == null ? me() : e.owner).back] || 0 });
  }
  const S_MIRROR = M.scale([-1, 1, 1]);
  const cloth = (seat) => { const c = SLEEVES[lookOf(seat).sleeve] || SLEEVES.navy; return { mat: c.mat || 5, a: c.a, b: c.b, pr: c.pr || [0.9, 0, 0, 0], x: c.x || 0 }; };
  function drawArm(a, t) {
    const look = HANDS[lookOf(a.seat).hand] || HANDS.bare, mine = rel(a.seat) === 0 && !watching() && !(shot && ((shot.kind === 'winner' && bodyShown(a.seat)) || shot.kind === 'self')), br = Math.sin(t * 1.3 + a.seat * 2 + a.side) * 0.06;
    const wrist = Q.axis([1, 0, 0], M.clamp(-a.pitch * 0.95 + 0.04, -0.9, 0.75)); const bones = H.bones(a.pose, wrist); const q = handQ(a); let m = M.mm(Q.mat(flatQ(bodyAngle(a.seat))), Q.mat(q, M.add(a.pos, [0, br, 0])));
    if (a.side < 0) m = M.mm(M.mm(Q.mat(flatQ(bodyAngle(a.seat))), Q.mat(q, M.add(a.pos, [0, br, 0]))), S_MIRROR);
    R.draw(handMesh, { m, bones, mat: look.mat, a: look.a, b: look.b, pr: look.pr, x: look.x || 0 });
    const fore = M.mm(m, Array.from(bones.subarray(256, 272)));
    if (!mine) { // sleeve to the elbow, then the upper arm up to the shoulder
      const c = cloth(a.seat), el_ = M.mp(fore, [0, -0.2, 17.4]), sh = M.mp(person(a.seat).m, [a.side * 11.6, 10.2, 0.4]); R.draw(cuffMesh, { m: M.mm(fore, M.mm(M.trans([0, -0.1, 4.6]), M.mm(Q.mat(Q.axis([1, 0, 0], Math.PI / 2)), M.scale([1, 1, 0.86])))), ...c }); folk.limb(sh, el_, 3.95, c);
    } else {
    const sl = M.mm(fore, M.mm(M.trans([0, -0.1, 4.6]), M.mm(Q.mat(Q.axis([1, 0, 0], Math.PI / 2)), M.scale([1, 1, 0.82]))));
    R.draw(sleeveMesh, { m: sl, ...cloth(a.seat) }); }
    if (look.watch && a.side < 0) { R.draw(ringMesh, { m: M.mm(fore, M.mm(M.trans([0, -0.05, 2.6]), M.mm(Q.mat(Q.axis([1, 0, 0], Math.PI / 2)), M.scale([2.42, 4, 1.98])))), a: [0.08, 0.05, 0.03], pr: [0.5, 0, 0, 0] }); R.draw(sphere, { m: M.mm(fore, M.mm(M.trans([0, 1.95, 2.6]), M.scale([1.25, 0.28, 1.25]))), a: [0.85, 0.62, 0.25], pr: [0.22, 1, 0, 0] }); R.draw(sphere, { m: M.mm(fore, M.mm(M.trans([0, 2.1, 2.6]), M.scale([1.02, 0.18, 1.02]))), a: [0.95, 0.95, 0.92], pr: [0.1, 0, 0, 0] }); }
    if (look.watch && a.side > 0) { const p = H.DIGITS[2], c = M.mix(p.pts[0], p.pts[1], 0.45); R.draw(ringMesh, { m: M.mm(m, M.mm(Array.from(bones.subarray(7 * 16, 8 * 16)), M.mm(M.trans(c), M.mm(Q.mat(Q.axis([1, 0, 0], Math.PI / 2)), M.scale([0.9, 1.4, 0.9]))))), a: [0.86, 0.86, 0.9], pr: [0.18, 1, 0, 0] }); R.draw(sphere, { m: M.mm(m, M.mm(Array.from(bones.subarray(7 * 16, 8 * 16)), M.mm(M.trans(M.add(c, [0, 0.95, 0])), M.scale([0.42, 0.32, 0.5])))), a: [0.35, 0.02, 0.02], pr: [0.1, 0, 0, 0] }); }
    if (a.prop === 'cig') {
      // Held between index and middle, ember up and away from the hand.
      const p = M.mix(H.pointOn(bones, 2, M.mix(H.DIGITS[0].pts[1], H.DIGITS[0].pts[2], 0.55)), H.pointOn(bones, 5, M.mix(H.DIGITS[1].pts[1], H.DIGITS[1].pts[2], 0.45)), 0.5);
      const d = M.norm([-0.35, 0.8, -0.5]), y = M.mul(d, -1), x = M.norm(M.cross([0, 0, 1], y)), zz = M.cross(x, y), top = M.add(p, M.mul(d, 5.4));
      const cm = M.mm(m, M.basis(x, y, zz, top));
      R.draw(cigMesh, { m: cm, mat: 10, a: [0.86, 0.85, 0.82], pr: [0.9, 0, 0.5, 6.2], glow: a.ember || 0.5 });
      if (Math.random() < 0.3) puff(M.mp(cm, [0, 0, 0]), [Math.random() - 0.5, 4.2, Math.random() - 0.5], 0.45, 2.4, 0.13);
    }
    if (a.prop === 'cup') { const c = M.mp(m, pinchPoint(H.POSES.glass, 1)); R.draw(cupMesh, { m: M.trans(M.add(c, [0, -0.9, 0])), a: [0.85, 0.83, 0.78], pr: [0.15, 0, 0, 0] }); if (Math.random() < 0.15) puff(M.add(c, [0, 1, 0]), [0, 2, 0], 0.5, 1.6, 0.08, [0.9, 0.9, 0.9]); }
    if (a.prop === 'hose') {
      const p = M.mp(m, M.mix(H.pointOn(bones, 2, H.DIGITS[0].pts[1]), H.pointOn(bones, 5, H.DIGITS[1].pts[1]), 0.5)), an = bodyAngle(a.seat), base = rotY([mine ? (asp < 0.8 ? 11.5 : 22) : 10, 0, mine ? (asp < 0.8 ? 13 : 12) : 14], an), from = M.add(base, [0, 8, 0]), mid = M.add(M.mix(from, p, 0.5), [0, -5, 2]);
      R.draw(shishaMesh, { m: M.trans(base), a: [0.1, 0.28, 0.3], pr: [0.16, 0.35, 0, 0] }); R.draw(sphere, { m: M.mm(M.trans(M.add(base, [0, 16.6, 0])), M.scale([0.95, 0.35, 0.95])), mat: 10, a: [0.2, 0.08, 0.04], pr: [0.9, 0, 9, 99], glow: 0.5 + 0.3 * Math.sin(t * 3) });
      for (let i = 0; i <= 26; i++) { const k = i / 26, q0 = M.mix(M.mix(from, mid, k), M.mix(mid, p, k), k); R.draw(sphere, { m: M.mm(M.trans(q0), M.scale(i > 23 ? [0.4, 0.4, 0.4] : [0.55, 0.55, 0.55])), a: i > 23 ? [0.8, 0.6, 0.25] : i % 2 ? [0.4, 0.03, 0.05] : [0.5, 0.36, 0.12], pr: i > 23 ? [0.25, 1, 0, 0] : [0.7, 0, 0, 0] }); }
    }
    if (a.prop === 'sibha') {
      const n = 25, turn = (a.beadT = M.lerp(a.beadT || 0, a.bead || 0, 0.12)) * 0.25, w = M.mp(m, H.pointOn(bones, 2, H.DIGITS[0].pts[2]));
      for (let i = 0; i < n; i++) { const an = i / n * Math.PI * 2 + turn; R.draw(sphere, { m: M.mm(M.trans([w[0] - 1.9 + Math.cos(an) * 2.5, w[1] - 1.6 + Math.sin(an) * 2.4, w[2] - 0.6 - Math.sin(an) * 2.6]), M.scale([0.5, 0.5, 0.5])), a: [0.72, 0.27, 0.04], pr: [0.14, 0, 0, 0] }); }
      R.draw(sphere, { m: M.mm(M.trans([w[0] - 1.9, w[1] - 4.6, w[2] + 2.4]), M.scale([0.4, 1.1, 0.4])), a: [0.8, 0.6, 0.25], pr: [0.25, 1, 0, 0] });
    }
  }
  const bodyShown = (seat) => !isMe(seat) ? !(watching() && rel(seat) === 0 && !(shot && shot.kind === 'winner')) : !!shot && (shot.kind === 'self' || shot.kind === 'winner');
  let last = 0, slow = 0, frames = 0, awake = 0, skip = false, sdt = 0.016, lite = false;
  /** Nothing moves: half the frames save the battery. */
  const idle = () => !tweens.size && !HOLD.size && !sparks.length && !shot && shake < 0.01 && rt - awake > 4 && Math.abs(viewK - (topView ? 1 : 0)) < 0.01;
  function loop(ms) {
    requestAnimationFrame(loop);
    if (document.hidden) return;
    const rest = idle(); skip = rest && !skip; if (skip) return;
    const t = ms / 1000, raw = Math.min(0.1, Math.max(0.001, t - last)); if (!rest && last && t - last > 0.029) slow++; last = t; rt += raw;
    // Even steps look smoother than exact ones; big gaps are taken as they are.
    sdt = raw > 0.06 ? raw : sdt + (raw - sdt) * 0.25; const dt = sdt * pace; now += dt;
    if (++frames >= 90) { if (slow > 45) { if (quality > 0.6) { quality -= 0.15; resize(); } else if (!lite) { lite = true; R.shadows(2); } } frames = 0; slow = 0; }
    camera(now, sdt); runTweens();
    for (const [k_, e] of ents) {
      if (e.held || HOLD.has(k_)) continue; if (e.delay && now < e.delay) continue;
      // A damped spring in small steps: quick, with a hint of weight.
      const n = Math.max(1, Math.ceil(dt / 0.011)), h = dt / n; for (let i = 0; i < n; i++) for (let j = 0; j < 3; j++) { e.v[j] += (e.stiff * (e.tp[j] - e.pos[j]) - 20 * e.v[j]) * h; }
      e.pos = [e.pos[0] + e.v[0] * dt, e.pos[1] + e.v[1] * dt, e.pos[2] + e.v[2] * dt]; if (e.pos[1] < 0.44 && e.tp[1] >= 0.44) { e.pos[1] = 0.44; if (e.v[1] < 0) e.v[1] *= -0.3; }
      e.q = Q.slerp(e.q, e.tq, 1 - Math.exp(-dt * 12));
    }
    if (st) for (let s = 0; s < nSeats(); s++) if (bodyShown(s)) animate(s, dt);
    for (const a of arms.values()) if (a.tx) a.tx();
    const tb = TABLES[(st && lookOf(me()).table) || 'walnut'] || TABLES.walnut;
    R.draw(topMesh, { m: M.ident(), mat: 2, a: tb.a, b: tb.b, c: tb.c || [0, 0, 0], pr: [0.4, 0, tb.s, HALF], tile: [0, HALF], noShadow: true });
    const rail = { mat: 3, a: [0.085, 0.035, 0.018], b: [0.2, 0.09, 0.042], pr: [0.3, 0, 0, 0] };
    R.draw(railX, { ...rail, m: M.trans([0, -0.1, HALF + 1.3]) }); R.draw(railX, { ...rail, m: M.trans([0, -0.1, -HALF - 1.3]) }); R.draw(railZ, { ...rail, m: M.trans([HALF + 1.3, -0.1, 0]) }); R.draw(railZ, { ...rail, m: M.trans([-HALF - 1.3, -0.1, 0]) });
    if (st) {
      for (const e of ents.values()) drawTile(e);
      for (let s = 0; s < nSeats(); s++) {
        if (!st.seats.some((x) => x.seat === s) && s !== me()) continue;
        if (bodyShown(s)) { person(s); if (!person(s).ok) animate(s, 0.016); drawPerson(s); }
        if (!watching() || rel(s) !== 0 || bodyShown(s)) { drawArm(arm(s, 1), now); drawArm(arm(s, -1), now); }
        const g = teaFor(s); if (g.held) g.pos = M.add(pinchWorld(g.held), g.off);
        R.draw(saucerMesh, { m: M.trans(M.add(g.base, [0, 0.02, 0])), a: [0.75, 0.72, 0.68], pr: [0.15, 0, 0, 0] });
        R.draw(teaMesh, { m: M.trans(M.add(g.pos, [0, 0.2, 0])), a: [0.3, 0.075, 0.012], pr: [0.08, 0, 0, 0] });
        R.draw(glassMesh, { m: M.trans(M.add(g.pos, [0, 0.18, 0])), mat: 7, a: [1, 1, 1], blend: true });
        if (Math.random() < 0.02) puff(M.add(g.pos, [0, 5.2, 0]), [0.2, 2.2, 0], 0.7, 2.2, 0.06, [0.9, 0.9, 0.9]);
      }
      R.draw(ashMesh, { m: M.trans([asp < 0.8 ? -12.5 : -13.5, 0, asp < 0.8 ? 18.5 : 14.5]), a: [0.12, 0.2, 0.2], pr: [0.12, 0, 0, 0] });
      if (selected && myTurn()) { const tl = view.hand.find((x) => key(x) === selected); if (tl) for (const m of movesFor(selected)) { const l = landing(tl, m.end); R.draw(tileMesh, { m: M.mm(Q.mat(flatQ(l.yaw), [l.x, 0.3, l.z]), M.scale([1.03, 0.5, 1.02])), mat: 9, a: [0.25, 0.85, 0.5], alpha: 0.75, blend: true }); } }
    }
    for (let i = smoke.length - 1; i >= 0; i--) { const s = smoke[i]; s.age += dt; if (s.age > s.life) { smoke.splice(i, 1); continue; } const k = s.age / s.life; s.p = M.add(s.p, M.mul(s.v, dt)); s.v = M.mul(s.v, 1 - dt * 0.9); const sz = s.size * (1 + k * 3.2); R.draw(quad, { m: M.basis(M.mul(camBase.r, sz), M.mul(camBase.u, sz), M.mul(camBase.f, -1), s.p), mat: 8, a: s.col, alpha: s.alpha * (1 - k) * Math.min(1, k * 6), pr: [s.seed[0], s.seed[1], s.seed[2], 0], blend: true, noShadow: true }); }
    drawSparks(dt);
    R.frame(vpMat, camPos, now, asp, ROOMS[roomId()] || ROOMS.cafe, { ...camBase, tan: Math.tan(FOV / 2) });
    if (wantShot && --wantShot === 0) takeShot();
    placeTags(); if (frames % 12 === 0) timers(); if (frames === 45) ambience();
  }
  function timers() {
    const tr = $('timer'); if (view && view.phase === 'playing' && turnEndsAt && st && st.room.status === 'active' && view.turn != null) { const seat = st.seats.find((s) => s.seat === view.turn), left = Math.max(0, turnEndsAt - rt); tr.style.display = seat && !seat.isBot ? '' : 'none'; tr.style.setProperty('--p', M.clamp(left / st.turnSeconds, 0, 1)); tr.textContent = Math.ceil(left); tr.classList.toggle('low', left < 7 && isMe(view.turn)); } else tr.style.display = 'none';
    if (st && st.room.status === 'lobby' && startAt) $('lobbyHint').textContent = (st.room.eventId != null ? 'سولفوا بالصوت… التوزيع بعد ' : 'نبحث عن لاعبين… تبدأ بعد ') + Math.max(0, Math.ceil(startAt - rt)) + ' ث';
    if (pending && rt - pending.at > 9) { pending = null; send({ type: 'resync' }); }
  }
  window.addEventListener('resize', resize); resize(); camera(0, 0.016); requestAnimationFrame(loop);
  window.addEventListener('pagehide', () => { if (AC) AC.close(); AC = null; amb = null; });
  document.addEventListener('visibilitychange', () => { if (AC) { if (document.hidden) AC.suspend(); else AC.resume(); } if (!document.hidden) { last = 0; send({ type: 'resync' }); } });
  send({ type: 'ready' });
})();
