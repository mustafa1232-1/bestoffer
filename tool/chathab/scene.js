/* «چاي وچذب» live table (docs/chathab_spec.md "Visual v5"): a SQUARE cafe
   table seen from the viewer's own chair, real 3D people on the domino engine.
   Flutter owns the rules, the network and the accessible HUD; this page draws
   the room, the people, where they look and how they feel, and reports where
   it drew them (anchors) and where the viewer looks (look).

   World: centimetres, table top at y 0, floor at -74. Seats by side: S (the
   viewer, +Z), W (viewer's left, -X), N (opposite, -Z), E (viewer's right, +X).
   Every person lives in "seat space": sitting at +Z, facing -Z (the centre),
   their right hand towards +X; rotY(p, SIDE[side]) takes it to the world. */
(function () {
  'use strict';
  const { M, Q, G, Renderer } = window.DominoGL;
  const H = window.DominoHand, P = window.DominoPeople;
  const canvas = document.getElementById('c');
  const emit = (o) => {
    const s = JSON.stringify(o);
    try { if (window.ChathabNative) { window.ChathabNative.postMessage(s); return; } } catch (_) { /* not in the app */ }
    try { if (window.parent !== window) window.parent.postMessage({ chathab: s }, location.origin); } catch (_) { /* detached */ }
    if (window.ChathabTest) window.ChathabTest(o);
  };
  let R = null; try { R = Renderer(canvas); } catch (err) { console.error(err); }
  if (!R) { emit({ type: 'unsupported' }); return; }
  const gl = R.gl;

  // A lost context comes back after a reload of this page (Flutter re-sends
  // the state on 'ready'); repeated losses or no restore fall back to 2.5D.
  // The loss count rides in the URL hash (works on file:// without storage).
  let lostTimer = 0; const losses = +((/lost=(\d+)/.exec(location.hash) || [0, 0])[1]) || 0;
  canvas.addEventListener('webglcontextlost', (e) => { e.preventDefault(); if (losses >= 3) { emit({ type: 'unsupported' }); return; } lostTimer = setTimeout(() => emit({ type: 'unsupported' }), 5000); }, { passive: false });
  canvas.addEventListener('webglcontextrestored', () => { clearTimeout(lostTimer); location.hash = 'lost=' + (losses + 1); location.reload(); });

  const QS = new URLSearchParams(location.search), DEMO = QS.has('demo'), DEMO_ZOOM = DEMO ? Math.min(8, Math.max(1, +QS.get('zoom') || 1)) : 1; // demo-only close-up
  const DEG = Math.PI / 180, clamp = M.clamp, lerp = M.lerp;
  const rotY = (p, a) => [p[0] * Math.cos(a) + p[2] * Math.sin(a), p[1], -p[0] * Math.sin(a) + p[2] * Math.cos(a)];
  const RY = (a) => Q.mat(Q.axis([0, 1, 0], a));
  const T = M.trans, S = M.scale;
  const S_MIRROR = S([-1, 1, 1]);

  // ---- layout (cm)
  const TH = 40, FELT = 32, FLOOR = -74, SEAT_Y = -27, CHAIR_Z = 71, HIP_Z = 66, PS = 1.08;
  const ORIGIN_Y = SEAT_Y + 28 * PS, HEAD_Y = 34.5 * PS;
  const EYE_Y = ORIGIN_Y + HEAD_Y + 0.4, EYE_Z = 62;
  const SIDE = { S: 0, E: Math.PI / 2, N: Math.PI, W: -Math.PI / 2 };
  const SPOT = { left: 'W', center: 'N', centre: 'N', right: 'E', south: 'S', bottom: 'S', self: 'S', W: 'W', N: 'N', E: 'E', S: 'S' };
  const YAW_MAX = 80 * DEG, PITCH_UP = 15 * DEG, PITCH_DOWN = 35 * DEG;

  // ---- materials
  const WOOD = { mat: 17, x: 3, a: [0.11, 0.05, 0.024], b: [0.3, 0.15, 0.066], pr: [0.34, 0, 0, 0] };
  const WOOD_D = { mat: 3, a: [0.075, 0.034, 0.017], b: [0.19, 0.09, 0.04], pr: [0.42, 0, 0, 0] };
  const CHAIR_W = { mat: 3, a: [0.12, 0.06, 0.028], b: [0.26, 0.13, 0.055], pr: [0.45, 0, 0, 0] };
  const BRASS = { a: [0.86, 0.6, 0.26], pr: [0.26, 1, 0, 0] };
  const FELT_M = { mat: 17, x: 1, a: [0.03, 0.19, 0.1], b: [0.025, 0.045, 0.13], pr: [0.95, 0, 0, FELT + 0.4], noShadow: true };
  const RUSH = { mat: 17, x: 2, a: [0.6, 0.43, 0.2], pr: [0.8, 0, 0, 0] };

  // ---- meshes
  const rbox = (x, y, z, r, seg) => R.mesh(G.roundedBox(x, y, z, r, seg || 4));
  const feltMesh = rbox(FELT + 0.4, 1.0, FELT + 0.4, 0.4, 3);
  const RW = (TH - FELT) / 2;
  const railX = rbox(TH, 1.6, RW, 1.25, 5), railZ = rbox(RW, 1.6, FELT + 0.01, 1.25, 5);
  const apronX = rbox(TH - 3.5, 4.5, 1.1, 0.6), apronZ = rbox(1.1, 4.5, TH - 3.5, 0.6);
  const legMesh = R.mesh(G.lathe([[0.001, 0], [2.3, 0], [2.6, 1.2], [2.0, 3], [1.65, 12], [2.25, 30], [1.8, 44], [2.6, 50], [2.9, 52], [2.9, 62], [3.3, 63], [3.3, 70.5], [0.001, 70.5]], 18));
  const plate = rbox(3.3, 0.28, 3.3, 0.26);
  const sphere = R.mesh(G.sphere(1, 12));
  const rod = R.mesh(G.lathe([[0.001, 0], [0.82, 0.015], [1, 0.07], [1, 0.93], [0.82, 0.985], [0.001, 1]], 14));
  const seatBox = rbox(21, 1.5, 20, 1.1), rushBox = rbox(18.6, 0.45, 17.6, 0.4, 3), slat = rbox(17.4, 2.6, 0.85, 0.7);
  const shadeMesh = R.mesh(G.lathe([[15, 0], [14.3, 1.1], [3.2, 11], [2, 12.4], [0.001, 12.6]], 36));
  const bulbMesh = R.mesh(G.sphere(1, 14));
  const quad = R.mesh({ pos: [-1, -1, 0, 1, -1, 0, 1, 1, 0, -1, 1, 0], nrm: [0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1], extra: [-1, -1, 1, -1, 1, 1, -1, 1], idx: [0, 1, 2, 0, 2, 3] });
  const handMesh = R.mesh(H.build());
  const sleeveMesh = R.mesh(G.lathe([[2.85, 0], [3.2, 0.12], [3.3, 0.55], [3.12, 0.95], [3.2, 3], [3.35, 7], [3.5, 8], [3.42, 9], [3.8, 18], [4.3, 34]], 36));
  const cuffMesh = R.mesh(G.lathe([[2.85, 0], [3.2, 0.12], [3.3, 0.55], [3.12, 0.95], [3.2, 3], [3.42, 8], [3.75, 13]], 30));
  const folk = P.create(R);
  /** Matrix that stretches the unit rod from a to b with radius r. */
  function rodM(a, b, r, rz) {
    const d = M.sub(b, a), l = M.len(d) || 1, y = M.mul(d, 1 / l), x = M.norm(M.cross(Math.abs(y[2]) > 0.9 ? [1, 0, 0] : [0, 0, 1], y)), z = M.cross(x, y);
    return M.basis(M.mul(x, r), M.mul(y, l), M.mul(z, rz || r), a);
  }
  const flatM = (p, sx, sz, yaw) => M.mm(T(p), M.mm(RY(yaw || 0), M.basis([sx, 0, 0], [0, 0, -sz], [0, 1, 0], [0, 0, 0])));

  // ---- the room's fixed pieces, built once
  const statics = [], blobs = [], southChair = [];
  const put = (mesh, m, o) => statics.push([mesh, Object.assign({}, o, { m })]);
  function chair(side, list) {
    const a = SIDE[side], R0 = RY(a), at = (m) => M.mm(R0, m), add = (mesh, m, o) => list.push([mesh, Object.assign({}, o, { m: at(m) })]);
    const z = CHAIR_Z;
    add(seatBox, T([0, SEAT_Y - 1.7, z]), CHAIR_W); add(rushBox, T([0, SEAT_Y - 0.25, z]), RUSH);
    for (const sx of [-1, 1]) {
      add(rod, rodM([sx * 18.2, FLOOR, z - 17.5], [sx * 18.4, SEAT_Y - 2, z - 17.2], 1.7), CHAIR_W);
      add(rod, rodM([sx * 17.8, FLOOR, z + 17.5], [sx * 17.2, SEAT_Y + 46, z + 22.5], 1.75), CHAIR_W);
      add(sphere, M.mm(T([sx * 17.2, SEAT_Y + 46.4, z + 22.6]), S([2, 1.4, 2])), CHAIR_W);
      add(rod, rodM([sx * 18.2, FLOOR + 17, z - 17.5], [sx * 17.8, FLOOR + 17, z + 17.6], 0.85), CHAIR_W);
    }
    add(rod, rodM([-18.2, FLOOR + 22, z - 17.5], [18.2, FLOOR + 22, z - 17.5], 0.85), CHAIR_W);
    for (const [y, dz] of [[SEAT_Y + 27, 20.2], [SEAT_Y + 39, 21.6]]) add(slat, M.mm(T([0, y, z + dz]), Q.mat(Q.axis([1, 0, 0], -0.12))), CHAIR_W);
  }
  function buildStatics() {
    statics.length = 0; blobs.length = 0;
    put(feltMesh, T([0, -1.0, 0]), FELT_M);
    for (const s of [-1, 1]) { put(railX, T([0, -0.7, s * (FELT + RW)]), WOOD); put(railZ, T([s * (FELT + RW), -0.7, 0]), WOOD); }
    for (const s of [-1, 1]) { put(apronX, T([0, -6.6, s * (TH - 3.6)]), WOOD_D); put(apronZ, T([s * (TH - 3.6), -6.6, 0]), WOOD_D); }
    for (const sx of [-1, 1]) for (const sz of [-1, 1]) {
      put(legMesh, T([sx * (TH - 4.8), FLOOR, sz * (TH - 4.8)]), WOOD_D);
      put(plate, T([sx * (TH - 3.2), 0.98, sz * (TH - 3.2)]), BRASS);
      put(sphere, M.mm(T([sx * (TH - 2.2), 1.2, sz * (TH - 2.2)]), S([0.55, 0.38, 0.55])), BRASS);
    }
    // the hanging lamp over the middle of the table
    put(shadeMesh, T([2, 104, -6]), { a: [0.62, 0.38, 0.14], pr: [0.3, 1, 0, 0], noShadow: true });
    put(rod, rodM([2, 116, -6], [2, 170, -6], 0.35), { a: [0.02, 0.02, 0.02], pr: [0.6, 0, 0, 0], noShadow: true });
    blobs.push([flatM([0, FLOOR + 0.3, 0], 62, 62), 0.62]);
    southChair.length = 0; for (const side of ['S', 'E', 'N', 'W']) { chair(side, side === 'S' ? southChair : statics); blobs.push([flatM(rotY([0, FLOOR + 0.35, CHAIR_Z + 2], SIDE[side]), 30, 30, SIDE[side]), 0.5]); }
  }
  buildStatics();

  // ---- the cast
  const BLACK = [0.02, 0.016, 0.014];
  const SLEEVES = { navy: [0.07, 0.1, 0.18], white: [0.72, 0.71, 0.67], brown: [0.2, 0.11, 0.05], jacket: [0.045, 0.028, 0.02], red: [0.36, 0.03, 0.035], stripe: [0.62, 0.6, 0.55], jersey: [0.02, 0.28, 0.1] };
  const V5 = { shab: 'c_shab', haji: 'c_haji', saad: 'c_lady', lady: 'c_lady', sitt: 'c_lady' };
  const BY_SIDE = { W: 'c_shab', N: 'c_haji', E: 'c_lady', S: 'ustath' };
  // look.person ids that ARE the v5 characters; other domino ids keep their own face.
  const PERSON_V5 = { shab: 'c_shab', haji: 'c_haji', khala: 'c_lady', sitt: 'c_lady', lady: 'c_lady' };
  function outfit(id, appearance) {
    const p = P.PEOPLE[id] || P.PEOPLE.c_shab, skin = p.skin;
    const hand = { a: M.mul(skin, 1.14), b: M.mix(M.mul(skin, 1.14), [0.85, 0.6, 0.55], 0.4) };
    if (p.body) return { body: p.body, arm: p.arm, legs: p.legs, shoe: p.shoe, dress: !!p.dress, hand };
    const c = SLEEVES[(appearance && appearance.sleeve) || ''] || (id === 'doctora' ? [0.78, 0.8, 0.8] : id === 'khala' ? [0.16, 0.035, 0.12] : SLEEVES.navy);
    return { body: { mat: 5, a: c, pr: [0.9, 0, 0, 0], x: 2 }, arm: { mat: 5, a: c, pr: [0.9, 0, 0, 0] }, legs: id === 'khala' || id === 'doctora' ? c : [0.05, 0.045, 0.05], shoe: BLACK, dress: id === 'khala' || id === 'doctora', hand };
  }

  // ---- state from Flutter
  let state = { seats: [], reducedMotion: false, quality: 'balanced' }, paused = false, firstState = true;
  const people = new Map(); // seat -> person
  const MOODS = { calm: [0.12, 0, 0, 0], happy: [0.9, 0.25, 0.15, 0], laughing: [1, 0.85, 0.3, -0.02], sad: [-0.9, 0, 0.1, -0.2], angry: [-0.5, 0.05, -0.25, 0.24], shocked: [0.05, 0.9, 0.7, 0], thinking: [-0.1, 0, 0.25, 0.08], smug: [0.6, 0, 0.1, 0.12], sour: [-0.8, 0.16, -0.5, 0.34] };
  const MOOD_ALIAS = { laugh: 'laughing', wow: 'shocked', think: 'thinking', surprised: 'shocked', relief: 'happy' };
  const moodName = (m) => { m = String(m || '').toLowerCase(); m = MOOD_ALIAS[m] || m; return MOODS[m] ? m : ''; };
  function newPerson(seat, side) {
    const p = { seat, side, id: '', s: {}, mood: 'calm', tmood: '', until: 0, face: [0.12, 0, 0, 0], blinkAt: 1 + Math.random() * 3, blink: 0, squint: 0,
      yaw: 0, vy: 0, pit: 0, vp: 0, roll: 0, vr: 0, lean: 0.05, vl: 0, twist: 0, vt: 0, bob: 0, vb: 0, gaze: [0, 0], talk: 0, seed: Math.random() * 10,
      m: M.ident(), rt: M.ident(), head: M.ident(), headPos: [0, 40, 60], ok: false, look: null, target: null, glanceAt: 0, noticed: 0, seenFor: 0, slump: 0, vs: 0, tn: null, skinTn: null, sourAt: -9, fan: null, tea: { drank: 0, held: null, last: 0, busyI: -1 } };
    p.arms = [Arm(p, 1), Arm(p, -1)];
    return p;
  }
  function feel(p, mood, dur) { p.tmood = moodName(mood) || 'calm'; p.until = now + (dur || 2.5); if (p.tmood === 'laughing' || p.tmood === 'happy') p.vb += 3; if (p.tmood === 'shocked') p.vb += 5; if (p.tmood === 'sour') p.sourAt = now; }
  function talk(p, dur) { p.talk = now + (dur || 1.3); }
  function applyState(next) {
    const prevVT = state.viewerActionTick;
    state = Object.assign({}, state, next); playSrc = null;
    const seen = new Set();
    for (const s of state.seats || []) {
      const side = SPOT[s.spot] || SPOT[s.side]; if (!side || s.seat == null) continue;
      if (side === 'S' && !watching()) continue;
      let p = people.get(s.seat); if (!p || p.side !== side) { p = newPerson(s.seat, side); people.set(s.seat, p); }
      seen.add(s.seat);
      if (s.actionTick != null && s.actionTick !== p.s.actionTick && s.action && !firstState) onAction(p, s.action, s);
      const prevMood = p.mood; p.mood = moodName(s.mood) || 'calm'; if (p.mood === 'sour' && prevMood !== 'sour') p.sourAt = now;
      if (s.look && Number.isFinite(+s.look.yaw)) p.look = { yaw: clamp(+s.look.yaw, -1, 1), pitch: clamp(+s.look.pitch || 0, -1, 1), at: now };
      else if (!s.look && p.look && p.look.state) p.look = null;
      if (p.look && s.look) p.look.state = true;
      if ((s.drunk | 0) < p.tea.last) p.tea.drank = 0; p.tea.last = s.drunk | 0;
      p.s = s;
    }
    for (const k of [...people.keys()]) if (!seen.has(k)) people.delete(k);
    if (state.viewerActionTick != null && state.viewerActionTick !== prevVT && state.viewerAction && !firstState && !watching()) onViewerAction(state.viewerAction);
    // my cards (only drawn when the page owns the hand), the selection, my tea
    if (Array.isArray(state.hand)) me.hand = state.hand.filter((c) => c && c.id != null).slice(0, 8).map((c) => ({ id: String(c.id), kind: String(c.kind || '') }));
    else if (typeof state.viewerCards === 'number' && me.hand.length !== state.viewerCards) me.hand = Array.from({ length: Math.max(0, Math.min(8, state.viewerCards | 0)) }, (_, i) => ({ id: 'n' + i, kind: '' }));
    if (Array.isArray(next.selected)) me.sel = new Set(next.selected.map(String));
    for (const id of [...me.sel]) if (!me.hand.some((c) => c.id === id)) me.sel.delete(id);
    if ((state.viewerDrunk | 0) < me.tea.last) me.tea.drank = 0; me.tea.last = state.viewerDrunk | 0;
    syncReveal(); syncPile(playSrc);
    assignIds(); firstState = false; dirtyAnchors = true; fpsNow();
  }
  function onAction(p, act, s) {
    const ang = SIDE[p.side], R0 = p.arms[0];
    if (act === 'win') { feel(p, 'laughing', 4); void cheerGesture(p.arms, false); }
    else if (act === 'call') { feel(p, 'smug', 2); talk(p, 1); const t = callTarget(); void pointGesture(R0, ang, t != null && t !== p.seat ? seatHead(t) : [0, 30, 0], false); }
    else if (act === 'drink') { void drinkGesture(R0, ang, p.tea, p.side, nextGlass(p.tea, s.drunk), s.sour, () => mouthOf(p), false); wait(1.4).then(() => feel(p, s.sour ? 'sour' : 'happy', s.sour ? 4.5 : 1.6)); }
    else if (act === 'react') { feel(p, 'happy', 2); void waveGesture(R0, ang, false); }
    else if (act === 'play') {
      talk(p, 0.6); lastPlay = p.seat;
      playSrc = (i, n) => { const f = p.fan || { pivot: rotY([-6, 14, 48], ang), q: holdQ(p.side), n: 1 }; return fanCard(f.pivot, f.q, i, n + 2, CH * 0.95, 0.06); }; playSrc.delay = 0.32;
      void playGesture(R0, ang, false);
    }
  }
  function assignIds() {
    const used = new Set(), list = [...people.values()].sort((a, b) => a.seat - b.seat);
    const want = (p) => { const per = String((p.s.appearance || {}).person || '').toLowerCase(); if (PERSON_V5[per] && V5[p.s.kind] === PERSON_V5[per]) return PERSON_V5[per]; if (P.PEOPLE[per] && !PERSON_V5[per]) return per; return V5[p.s.kind] || PERSON_V5[per] || ''; };
    for (const p of list) { const w = want(p); p.id = w && !used.has(w) ? w : ''; if (p.id) used.add(p.id); }
    for (const p of list) if (!p.id) { const d = BY_SIDE[p.side]; p.id = !used.has(d) ? d : ['c_shab', 'c_haji', 'c_lady', 'ustath', 'pasha', 'doctora', 'captain'].find((k) => !used.has(k)) || 'c_shab'; used.add(p.id); }
    for (const p of list) p.dress = outfit(p.id, p.s.appearance);
  }
  const watching = () => !!state.watch;

  // ---- tweens and arms (domino style; gestures build on these)
  let now = 0; const tweens = new Set();
  const ease = { io: (t) => t * t * t * (t * (t * 6 - 15) + 10), soft: (t) => 0.5 - 0.5 * Math.cos(Math.PI * t), out: (t) => 1 - Math.pow(1 - t, 3), in: (t) => t * t };
  function tween(dur, fn, e) { return new Promise((res) => { tweens.add({ t0: now, dur, fn, e: e || ease.io, res }); fn(0); }); }
  const wait = (d) => tween(d, () => {});
  function runTweens() { for (const tw of [...tweens]) { const k = tw.dur <= 0 ? 1 : Math.min(1, (now - tw.t0) / tw.dur); tw.fn(tw.e(k)); if (k >= 1) { tweens.delete(tw); tw.res(); } } }
  function restOf(side, mine) {
    return mine ? { pos: [side * 17, 3.3, 33.5], yaw: side * 0.36, pitch: 0.03, roll: side * 0.1, pose: H.POSES.rest }
      : { pos: [side * 12.5, 3.4, 36.5], yaw: side * 0.32, pitch: 0.04, roll: side * 0.08, pose: H.POSES.rest };
  }
  function Arm(p, side) { const a = { p, side, busy: 0, seed: Math.random() * 6 }; Object.assign(a, restOf(side, false)); return a; }
  const handQ = (a) => Q.mul(Q.axis([0, 1, 0], a.yaw), Q.mul(Q.axis([1, 0, 0], a.pitch), Q.axis([0, 0, 1], a.roll)));
  const pinchCache = new WeakMap();
  function pinchPoint(pose, side) {
    if (side < 0) { const p = pinchPoint(pose, 1); return [-p[0], p[1], p[2]]; }
    if (pinchCache.has(pose)) return pinchCache.get(pose);
    const b = H.bones(pose), i = H.pointOn(b, 3, H.TIPS[0]), t = H.pointOn(b, 15, H.TIPS[4]);
    const p = M.mix(i, t, 0.5); pinchCache.set(pose, p); return p;
  }
  /** Arm placement so that the pinch lands on a seat-space point. */
  function reachTo(a, target, pose, pitch, roll) {
    const elbow = a.p ? [a.side * 15, 6, HIP_Z + 18] : [a.side * 17, VY - 26, VZ + 2], d = M.sub(target, elbow), yaw = Math.atan2(-d[0], -d[2]) + a.side * 0.1;
    const g = { yaw, pitch: pitch == null ? -0.42 : pitch, roll: roll == null ? a.side * 0.12 : roll, pose };
    g.pos = M.sub(target, Q.rot(handQ(g), pinchPoint(pose, a.side)));
    return g;
  }
  function moveArm(a, to, dur, arc, e) {
    const f = { pos: a.pos, yaw: a.yaw, pitch: a.pitch, roll: a.roll, pose: a.pose };
    return tween(dur, (k) => {
      a.pos = M.mix(f.pos, to.pos, k); a.pos[1] += Math.sin(k * Math.PI) * (arc || 0);
      a.yaw = lerp(f.yaw, to.yaw, k); a.pitch = lerp(f.pitch, to.pitch, k); a.roll = lerp(f.roll, to.roll, k);
      if (to.pose) a.pose = H.mixPose(f.pose, to.pose, k);
    }, e);
  }
  const home = (a, dur) => moveArm(a, restOf(a.side, false), dur || 0.42, 2.2);

  // ---- camera: the viewer's own eyes (or behind the south chair when watching)
  const look = { cur: [0, 0, 0], vel: [0, 0, 0], goal: [0, 0, 0], soft: false, tilt: null };
  let VY = EYE_Y, VZ = EYE_Z, asp = 1, fovV = 1, fovH = 1, basePitch = 0, camPos = [0, EYE_Y, EYE_Z], vpMat = M.ident(), camBase = { f: [0, 0, -1], u: [0, 1, 0], r: [1, 0, 0] };
  /** Critically damped: no overshoot and no jump when the goal changes. */
  function smooth(cur, vel, goal, time, dt) {
    const w = 2 / time, x = w * dt, e = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x);
    for (let i = 0; i < 3; i++) { const d = cur[i] - goal[i], k = (vel[i] + w * d) * dt; vel[i] = (vel[i] - w * k) * e; cur[i] = goal[i] + (d + k) * e; }
  }
  function setLookGoal(yaw, pitch) { look.goal[0] = clamp(yaw, -YAW_MAX, YAW_MAX); look.goal[1] = clamp(pitch, -PITCH_DOWN, PITCH_UP); }
  function camera(dt) {
    const k = clamp((asp - 0.46) / 1.7, 0, 1), e = k * k * (3 - 2 * k);
    // portrait: the viewer sits up and back a little, and the left/right seats slide toward the far
    // end of their edges, so a tall screen still shows all three players
    const pk = clamp((1.05 - asp) / 0.59, 0, 1), pw = (l, t, ph) => (pk < 0.5 ? lerp(l, t, pk * 2) : lerp(t, ph, pk * 2 - 1));
    VZ = EYE_Z + pw(0, 22, 32); VY = EYE_Y + pw(0, 11, 18); slideSides(pw(0, 0.5, 0.62));
    fovV = (pk > 0 ? pw(68, 84, 94) : lerp(68, 58, e)) * DEG / DEMO_ZOOM; fovH = 2 * Math.atan(Math.tan(fovV / 2) * asp);
    basePitch = -(pk > 0 ? pw(17, 26, 29) : lerp(17, 15.5, e)) * DEG;
    let gy = look.goal[0], gp = look.goal[1];
    if (look.tilt && look.tilt.on) { gy = clamp(gy + look.tilt.yaw, -YAW_MAX, YAW_MAX); gp = clamp(gp + look.tilt.pitch, -PITCH_DOWN, PITCH_UP); }
    smooth(look.cur, look.vel, [gy, gp, 0], look.soft ? 0.34 : 0.085, dt);
    const yaw = look.cur[0], pitch = look.cur[1];
    const q = Q.mul(Q.axis([0, 1, 0], -yaw), Q.axis([1, 0, 0], basePitch + pitch - (watching() ? 8 * DEG : 0)));
    const breathe = state.reducedMotion ? 0 : Math.sin(now * 1.55) * 0.18;
    if (watching()) camPos = M.add([0, EYE_Y + 22, CHAIR_Z + 48], [0, breathe, 0]);
    else { const neck = [0, VY - 9, VZ + 7], o = Q.rot(q, [0, 9, -7]); camPos = [neck[0] + o[0], neck[1] + o[1] + breathe, neck[2] + o[2]]; }
    const f = Q.rot(q, [0, 0, -1]), vw = M.look(camPos, M.add(camPos, f), [0, 1, 0]);
    camBase = { f, u: [vw[1], vw[5], vw[9]], r: [vw[0], vw[4], vw[8]] };
    vpMat = M.mm(M.persp(fovV, asp, 3, 700), vw);
  }
  const toScreen = (p) => { const v = M.mp4(vpMat, p); return [v[0] / v[3] * 0.5 + 0.5, 0.5 - v[1] / v[3] * 0.5, v[3]]; };

  // ---- input: drag turns the head, double tap or two-finger tap recentres
  const pts = new Map(); let lastTap = 0, lastTapAt = [0, 0], multi = 0;
  const recentre = () => { look.soft = true; setLookGoal(0, 0); };
  canvas.addEventListener('pointerdown', (e) => {
    try { canvas.setPointerCapture(e.pointerId); } catch (_) { /* synthetic */ }
    pts.set(e.pointerId, { x: e.clientX, y: e.clientY, x0: e.clientX, y0: e.clientY, t0: performance.now(), moved: 0 });
    if (pts.size >= 2) multi = performance.now(); wake();
  });
  canvas.addEventListener('pointermove', (e) => {
    const p = pts.get(e.pointerId); if (!p) return; const dx = e.clientX - p.x, dy = e.clientY - p.y; p.x = e.clientX; p.y = e.clientY; p.moved += Math.hypot(dx, dy);
    if (pts.size !== 1 || watchingLocked()) return;
    look.soft = false; setLookGoal(look.goal[0] - dx / Math.max(1, innerWidth) * fovH, look.goal[1] + dy / Math.max(1, innerHeight) * fovV); wake();
  });
  const up = (e) => {
    const p = pts.get(e.pointerId); if (!p) return; pts.delete(e.pointerId); const t = performance.now();
    if (multi && t - multi < 350 && p.moved < 14) { multi = 0; recentre(); return; }
    if (pts.size) return; multi = 0;
    if (p.moved > 12 || t - p.t0 > 350) return;
    if (t - lastTap < 330 && Math.hypot(e.clientX - lastTapAt[0], e.clientY - lastTapAt[1]) < 40) { lastTap = 0; recentre(); return; }
    if (pickCard(e.clientX / innerWidth, e.clientY / innerHeight)) { lastTap = 0; return; }
    lastTap = t; lastTapAt = [e.clientX, e.clientY];
    if (window.ChathabScene.onTap) window.ChathabScene.onTap(e.clientX / innerWidth, e.clientY / innerHeight);
  };
  canvas.addEventListener('pointerup', up); canvas.addEventListener('pointercancel', (e) => pts.delete(e.pointerId));
  const watchingLocked = () => false;
  // Device tilt only when the player turned it on (state.tilt === true).
  const onTilt = (e) => { if (e.gamma == null || e.beta == null) return; const t = look.tilt; if (!t.base) t.base = [e.gamma, e.beta]; t.yaw = clamp(-(e.gamma - t.base[0]) * DEG * 1.2, -YAW_MAX, YAW_MAX); t.pitch = clamp((e.beta - t.base[1]) * DEG * 0.8, -PITCH_DOWN, PITCH_UP); };
  function syncTilt() { const want = state.tilt === true && !watching(); const on = !!(look.tilt && look.tilt.on); if (want === on) return; if (want) { look.tilt = { on: true, yaw: 0, pitch: 0, base: null }; addEventListener('deviceorientation', onTilt, { passive: true }); } else { look.tilt = null; removeEventListener('deviceorientation', onTilt); } }

  // The viewer's look goes out normalised (yaw -1 = my left, pitch -1 = down), 0.05 steps, >= 250 ms apart.
  let lookAt = 0, lookSent = [0, 0];
  const q05 = (v) => Math.round(clamp(v, -1, 1) * 20) / 20;
  function sendLook(t) {
    if (watching() || paused || document.hidden || state.sendLook === false || t - lookAt < 0.25) return;
    const y = q05(look.cur[0] / YAW_MAX), p = q05(look.cur[1] >= 0 ? look.cur[1] / PITCH_UP : look.cur[1] / PITCH_DOWN);
    if (Math.abs(y - lookSent[0]) < 0.049 && Math.abs(p - lookSent[1]) < 0.049) return;
    lookAt = t; lookSent = [y, p]; emit({ type: 'look', yaw: y, pitch: p });
  }

  // ---- people
  const spring = (o, x, v, goal, k, c, dt) => { o[v] += (k * (goal - o[x]) - c * o[v]) * dt; o[x] += o[v] * dt; };
  const centre = [0, 1, 0];
  /** Somewhere natural to look: who speaks, whose turn, the viewer, the cards. */
  function glance(p) {
    const others = [...people.values()].filter((o) => o !== p && o.ok), speaker = others.find((o) => o.s.speaking), r = Math.random();
    const turnSeat = state.turn, turnP = turnSeat != null ? people.get(turnSeat) : null, myTurn = turnP === p;
    if (p.s.out) return { at: M.add(rotY([0, 0, 18], SIDE[p.side]), [0, -6, 0]), for: 3 };
    if (now - p.noticed < 1.8) return { at: 'cam', for: 1.4 + Math.random() };
    if (speaker && r < 0.62) return { at: speaker, for: 1.6 + Math.random() * 1.6 };
    if (myTurn) return r < 0.7 ? { at: rotY([Math.random() * 10 - 5, 1, 18], SIDE[p.side]), for: 1.4 + Math.random() } : { at: 'cam', for: 0.9 };
    if (turnP && r < 0.5) return { at: turnP, for: 1.8 + Math.random() * 1.5 };
    if (turnSeat != null && !turnP && !watching() && r < 0.55 && state.turn === state.mySeat) return { at: 'cam', for: 1.8 };
    const k = Math.random();
    if (k < 0.34) return { at: 'cam', for: 1.4 + Math.random() * 1.8 };
    if (k < 0.68 && others.length) return { at: others[(Math.random() * others.length) | 0], for: 1.4 + Math.random() * 2 };
    return { at: M.add(centre, [Math.random() * 16 - 8, 0, Math.random() * 16 - 8]), for: 1.2 + Math.random() * 1.8 };
  }
  const targetPoint = (t) => (t === 'cam' ? camPos : Array.isArray(t) ? t : t && t.ok ? t.headPos : centre);
  function animate(p, dt) {
    const a = SIDE[p.side], s = p.s, rm = state.reducedMotion; dt = Math.min(dt, 0.05);
    if (now > p.until) p.tmood = '';
    const out = !!s.out, mood = out ? 'sad' : p.tmood || p.mood || (state.turn === p.seat ? 'thinking' : 'calm'), goal = MOODS[mood] || MOODS.calm, k = 1 - Math.exp(-dt * 9);
    for (let i = 0; i < 4; i++) p.face[i] += (goal[i] - p.face[i]) * k;
    p.blinkAt -= dt; if (p.blinkAt < 0) p.blinkAt = 2 + Math.random() * 3.6; const bl = p.blinkAt < 0.16 ? Math.sin((0.16 - p.blinkAt) / 0.16 * Math.PI) : 0;
    const squintGoal = mood === 'sour' ? 0.55 : mood === 'laughing' ? 0.5 : out ? 0.5 : mood === 'happy' ? 0.18 : 0;
    p.squint += (squintGoal - p.squint) * k; p.blink = Math.max(bl, p.squint);
    // sour: a green pulse in the face for the first seconds, laughing: the shoulders shake
    const sourK = mood === 'sour' ? Math.max(0, 1 - (now - p.sourAt) / 4.5) : 0;
    p.skinTn = sourK > 0.01 ? [0.2, 0.5, 0.12, sourK * (0.32 + 0.16 * Math.sin(now * 6))] : null;
    p.tn = out ? [0.06, 0.055, 0.05, 0.42] : null;
    const thinking = mood === 'thinking';
    spring(p, 'slump', 'vs', out ? 1 : 0, 30, 11, dt);
    spring(p, 'lean', 'vl', 0.06 + (thinking ? 0.08 : 0) + (mood === 'shocked' ? -0.08 : 0) + (mood === 'laughing' ? 0.06 : 0) - p.slump * 0.2 + (rm ? 0 : Math.sin(now * 0.31 + p.seed) * 0.015), 50, 13, dt);
    const lively = rm ? 0 : mood === 'laughing' ? Math.abs(Math.sin(now * 12)) * 0.7 : 0;
    spring(p, 'bob', 'vb', lively, 160, 13, dt);
    // where to look
    let gy, gp;
    if (p.look && now - p.look.at < 10) {
      gy = -p.look.yaw * YAW_MAX; gp = p.look.pitch >= 0 ? p.look.pitch * PITCH_UP : p.look.pitch * PITCH_DOWN;
    } else {
      if (!p.target || now > p.glanceAt) { const g = glance(p); p.target = g.at; p.glanceAt = now + (rm ? g.for * 1.6 : g.for); }
      const at = targetPoint(p.target), neck = M.mp(p.rt, [0, HEAD_Y - 3, 0]), d = rotY(M.sub(at, neck), -a);
      gy = Math.atan2(-d[0], -d[2]); gp = Math.atan2(d[1], Math.hypot(d[0], d[2]));
      gy = clamp(gy, -YAW_MAX * 1.05, YAW_MAX * 1.05) + (rm ? 0 : Math.sin(now * 0.37 + p.seed) * 0.04); gp = clamp(gp * 0.8 + p.lean * 0.5, -0.55, 0.4);
    }
    if (mood === 'sour' && !rm) gy += Math.sin(now * 13) * 0.09 * sourK;
    gp += p.slump * -0.38 + (mood === 'laughing' && !rm ? 0.12 + Math.sin(now * 12) * 0.03 : 0) + (mood === 'shocked' ? 0.08 : 0) + (now < p.talk && !rm ? Math.sin(now * 9) * 0.035 : 0);
    spring(p, 'yaw', 'vy', clamp(gy, -1.45, 1.45), 55, 12.5, dt); spring(p, 'pit', 'vp', gp, 55, 12.5, dt);
    spring(p, 'twist', 'vt', clamp(p.yaw, -1.4, 1.4) * 0.26, 40, 12, dt);
    spring(p, 'roll', 'vr', (mood === 'smug' ? 0.12 : thinking ? 0.08 : mood === 'sour' ? -0.07 : 0) + (mood === 'laughing' && !rm ? Math.sin(now * 11) * 0.05 : 0) + p.slump * 0.1, 45, 12, dt);
    const neckYaw = clamp(p.yaw - p.twist, -1.12, 1.12), eyesYaw = p.yaw - p.twist - neckYaw;
    const gk = 1 - Math.exp(-dt * 14); p.gaze[0] += (clamp(-eyesYaw - (gy - p.yaw) * 0.45, -0.42, 0.42) - p.gaze[0]) * gk; p.gaze[1] += (clamp((gp - p.pit) * 0.8 + 0.04, -0.4, 0.3) - p.gaze[1]) * gk;
    // body: lean and twist about the hips; breathing in the chest
    const br = rm ? 0 : Math.sin(now * 1.55 + p.seed), hip = 28 * PS;
    p.rt = M.mm(RY(a), M.mm(T([0, ORIGIN_Y + p.bob * 0.5 - p.slump * 2, HIP_Z + p.slump * 2.5]), M.mm(T([0, -hip, 0]), M.mm(Q.mat(Q.mul(Q.axis([0, 1, 0], p.twist), Q.axis([1, 0, 0], -p.lean))), T([0, hip, 0])))));
    const bw = p.dress && p.dress.dress ? 0.88 : 1; p.m = M.mm(p.rt, S([PS * bw * (1 + br * 0.004), PS * (1 + br * 0.008), PS * (0.94 + 0.06 * bw) * (1 + br * 0.01)]));
    const sz = P.size(p.id);
    p.head = M.mm(p.rt, M.mm(T([0, HEAD_Y + br * 0.2 + p.bob * 0.4, -0.2 - p.slump * 1.5]), M.mm(Q.mat(Q.mul(Q.axis([0, 1, 0], neckYaw), Q.mul(Q.axis([1, 0, 0], p.pit), Q.axis([0, 0, 1], p.roll)))), S([PS * sz, PS * sz, PS * sz]))));
    p.headPos = [p.head[12], p.head[13], p.head[14]]; p.ok = true;
    // the viewer looks at me for a while: I notice and look back
    if (!watching()) { const d = M.norm(M.sub(p.headPos, camPos)); if (M.dot(d, camBase.f) > Math.cos(13 * DEG)) { p.seenFor += dt; if (p.seenFor > 0.8 && now - p.noticed > 6) { p.noticed = now; p.target = null; p.glanceAt = 0; } } else p.seenFor = 0; }
    // resting hands breathe a little
    for (const arm of p.arms) if (!arm.busy) { if (arm.side < 0 && (s.cards | 0) > 0 && !out) { Object.assign(arm, holdPose(p)); arm.pos[1] += rm ? 0 : Math.sin(now * 0.9 + arm.seed) * 0.2; continue; } const r = restOf(arm.side, false); arm.pos = [r.pos[0] + (rm ? 0 : Math.sin(now * 0.7 + arm.seed) * 0.25), r.pos[1] + p.slump * -0.3, r.pos[2] + p.slump * 3 + (rm ? 0 : Math.sin(now * 0.5 + arm.seed) * 0.3)]; }
  }
  function drawArm(a, p) {
    const o = p.dress, wrist = Q.axis([1, 0, 0], clamp(-a.pitch * 0.95 + 0.04, -0.9, 0.75)), bones = H.bones(a.pose, wrist);
    let m = M.mm(RY(SIDE[p.side]), Q.mat(handQ(a), a.pos)); if (a.side < 0) m = M.mm(m, S_MIRROR);
    R.draw(handMesh, { m, bones, mat: 4, a: o.hand.a, b: o.hand.b, pr: [0.5, 0, 0, 0], tn: p.tn });
    const fore = M.mm(m, Array.from(bones.subarray(256, 272))), cloth = Object.assign({}, o.arm, { tn: p.tn });
    const el = M.mp(fore, [0, -0.2, 17.4]), sh = M.mp(p.m, [a.side * 12.6, 16.2, 1.4]);
    R.draw(cuffMesh, { m: M.mm(fore, M.mm(T([0, -0.1, 4.6]), M.mm(Q.mat(Q.axis([1, 0, 0], Math.PI / 2)), S([1, 1, 0.86])))), ...cloth });
    R.draw(rod, { m: rodM(el, sh, 4.1), ...cloth }); R.draw(sphere, { m: M.mm(T(el), S([3.9, 3.9, 3.9])), ...cloth });
  }
  /** Seated legs and lap, in seat space (fixed per chair). */
  function drawLegs(p) {
    const o = p.dress, a = SIDE[p.side], W = (q) => rotY(q, a), tn = p.tn, cloth = { mat: 5, a: o.legs, pr: [0.9, 0, 0, 0], tn }, shoe = { a: o.shoe, pr: [0.35, 0, 0, 0], tn };
    const lap = M.mm(RY(a), M.mm(T([0, SEAT_Y + 7.5, HIP_Z + 1]), S([15, 8.5, 12])));
    R.draw(sphere, { m: lap, ...cloth });
    for (const sx of [-1, 1]) {
      const hip = W([sx * 8, SEAT_Y + 7.4, HIP_Z - 2]), knee = W([sx * 10.2, SEAT_Y + 8, HIP_Z - 40]), ankle = W([sx * 10.8, FLOOR + 9, HIP_Z - 43]);
      const r = o.dress ? 8.2 : 7.2;
      R.draw(rod, { m: rodM(knee, hip, r), ...cloth }); R.draw(sphere, { m: M.mm(T(knee), S([r * 0.95, r * 0.95, r * 0.95])), ...cloth });
      R.draw(rod, { m: rodM(ankle, knee, o.dress ? 6.6 : 5.2), ...cloth });
      R.draw(sphere, { m: M.mm(T(W([sx * 10.8, FLOOR + 3.2, HIP_Z - 47])), M.mm(RY(a), S([4.4, 3.2, 8]))), ...shoe });
    }
    if (o.dress) R.draw(sphere, { m: M.mm(RY(a), M.mm(T([0, SEAT_Y + 3, HIP_Z - 28]), S([17, 7, 14]))), ...cloth });
  }
  function drawPerson(p) {
    const f = p.face, open = now < p.talk || p.s.speaking ? 0.2 + 0.45 * Math.abs(Math.sin(now * 11 + p.seed) * Math.sin(now * 6.3)) : f[1];
    folk.drawHead(p.id, p.head, { smile: f[0], open, raise: f[2], tilt: f[3], blink: p.blink, gaze: p.gaze, tn: p.tn, skinTn: p.skinTn || p.tn });
    folk.drawTorso(p.m, Object.assign({}, p.dress.body, { tn: p.tn }), true);
    drawLegs(p); for (const a of p.arms) drawArm(a, p);
    drawFan(p); carryGlass(p.tea, p.arms[0], SIDE[p.side]);
  }
  // The viewer's own forearms resting on the near rail (first person only).
  const mine = [1, -1].map((side) => Object.assign({ side, busy: 0 }, restOf(side, true)));
  function drawMine() {
    const look_ = state.viewerLook || {}, id = PERSON_V5[String(look_.person || '').toLowerCase()] || (P.PEOPLE[look_.person] ? look_.person : 'c_shab'), o = outfit(id, look_);
    for (const a of mine) {
      if (!a.busy) Object.assign(a, mineRest(a));
      const wrist = Q.axis([1, 0, 0], clamp(-a.pitch * 0.95 + 0.04, -0.9, 0.75)), bones = H.bones(a.pose, wrist); let m = Q.mat(handQ(a), a.pos); if (a.side < 0) m = M.mm(m, S_MIRROR);
      R.draw(handMesh, { m, bones, mat: 4, a: o.hand.a, b: o.hand.b, pr: [0.5, 0, 0, 0] });
      const fore = M.mm(m, Array.from(bones.subarray(256, 272)));
      R.draw(sleeveMesh, { m: M.mm(fore, M.mm(T([0, -0.1, 4.6]), M.mm(Q.mat(Q.axis([1, 0, 0], Math.PI / 2)), S([1, 1, 0.82])))), ...o.arm });
    }
  }

  // ======== play: cards in hand, the pile, the call reveal and the tea trays
  // Cards are 6.2 x 8.8 cm in their XY plane, face +Z. Faces come from one
  // 1024x360 atlas (4 cells: ace, king, queen, joker) painted at load from the
  // portraits; backs are drawn in the shader (navy, gold lattice, medallion).
  const CW = 3.1, CH = 4.4, KIND = { ace: 1, king: 2, queen: 3, joker: 4 };
  const cardMesh = R.mesh(G.roundedBox(CW, CH, 0.022, 0.02, 1));
  (function cardAtlas() {
    const cv = document.createElement('canvas'); cv.width = 1024; cv.height = 360;
    const g = cv.getContext('2d'), imgs = {}, LETTER = { ace: ['A', '#1f6b45'], king: ['K', '#8C2F2A'], queen: ['Q', '#7A3B6E'], joker: ['★', '#B8862B'] };
    const rr = (x, y, w, h, r) => { g.beginPath(); g.moveTo(x + r, y); g.arcTo(x + w, y, x + w, y + h, r); g.arcTo(x + w, y + h, x, y + h, r); g.arcTo(x, y + h, x, y, r); g.arcTo(x, y, x + w, y, r); g.closePath(); };
    function paint() {
      ['ace', 'king', 'queen', 'joker'].forEach((k, i) => {
        const x0 = i * 256, [L, col] = LETTER[k];
        g.fillStyle = '#FBF3E2'; g.fillRect(x0, 0, 256, 360);
        const im = imgs[k];
        g.save(); rr(x0 + 16, 16, 224, 328, 14); g.clip();
        if (im) { const s = Math.max(224 / im.width, 328 / im.height), w = im.width * s, h = im.height * s; g.drawImage(im, x0 + 128 - w / 2, 16 + 328 - h, w, h); }
        else { const gr = g.createLinearGradient(0, 16, 0, 344); gr.addColorStop(0, '#f1dfb8'); gr.addColorStop(1, '#d9bf8a'); g.fillStyle = gr; g.fillRect(x0 + 16, 16, 224, 328); g.fillStyle = col; g.font = 'bold 150px Georgia, serif'; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(L, x0 + 128, 186); }
        g.restore();
        g.lineWidth = 3; g.strokeStyle = '#C9A66B'; rr(x0 + 16, 16, 224, 328, 14); g.stroke();
        g.lineWidth = 2; g.strokeStyle = '#d8bd86'; rr(x0 + 7, 7, 242, 346, 18); g.stroke();
        for (const [cx, cy, rot] of [[x0 + 38, 40, 0], [x0 + 218, 320, Math.PI]]) {
          g.save(); g.translate(cx, cy); g.rotate(rot);
          g.fillStyle = 'rgba(251,243,226,0.94)'; rr(-24, -26, 48, 54, 12); g.fill(); g.lineWidth = 2; g.strokeStyle = '#C9A66B'; g.stroke();
          g.fillStyle = col; g.font = `900 ${k === 'joker' ? 40 : 40}px Georgia, 'Times New Roman', serif`; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(L, 0, 2);
          g.restore();
        }
      });
      R.texture(cv);
    }
    paint();
    const art = window.ChathabCardArt || {};
    for (const k of ['ace', 'king', 'queen', 'joker']) {
      const done = (im) => { imgs[k] = im; paint(); };
      if (art[k]) { const im = new Image(); im.onload = () => done(im); im.src = art[k]; } else setTimeout(() => image('../p_' + k + '.webp').then(done, () => {}), 0);
    }
  })();
  function qBasis(x, y, z) {
    const tr = x[0] + y[1] + z[2];
    if (tr > 0) { const s = Math.sqrt(tr + 1) * 2; return [(y[2] - z[1]) / s, (z[0] - x[2]) / s, (x[1] - y[0]) / s, 0.25 * s]; }
    if (x[0] > y[1] && x[0] > z[2]) { const s = Math.sqrt(1 + x[0] - y[1] - z[2]) * 2; return [0.25 * s, (y[0] + x[1]) / s, (z[0] + x[2]) / s, (y[2] - z[1]) / s]; }
    if (y[1] > z[2]) { const s = Math.sqrt(1 + y[1] - x[0] - z[2]) * 2; return [(y[0] + x[1]) / s, 0.25 * s, (z[1] + y[2]) / s, (z[0] - x[2]) / s]; }
    const s = Math.sqrt(1 + z[2] - x[0] - y[1]) * 2; return [(z[0] + x[2]) / s, (z[1] + y[2]) / s, 0.25 * s, (x[1] - y[0]) / s];
  }
  const QX = (a) => Q.axis([1, 0, 0], a), QY = (a) => Q.axis([0, 1, 0], a), QZ = (a) => Q.axis([0, 0, 1], a);
  const Q_DOWN = QX(Math.PI / 2); // lying face down, top towards +Z
  const NO_C = [0, 0, 0];
  function drawCard(pos, q, kind, sel, glow, col, shadow) {
    const m = Q.mat(q, pos);
    R.draw(cardMesh, { m, mat: 19, pr: [0.5, 0, CW, CH], x: kind || 0, tile: [sel ? 1 : 0, 0], c: col || NO_C, glow: glow || 0, noShadow: !shadow });
    return m;
  }
  const fanSpread = (n) => (n <= 1 ? 0 : Math.min(0.2, 0.86 / (n - 1)));
  /** Card i of n fanned about a pivot (the holding hand) in frame q. */
  function fanCard(pivot, q, i, n, r, dz, lift) {
    const phi = (i - (n - 1) / 2) * fanSpread(n), cq = Q.mul(q, QZ(-phi));
    return { pos: M.add(pivot, Q.rot(cq, [0, r + (lift || 0), dz * (i - (n - 1) / 2)])), q: cq };
  }
  const pinchW = (a, ang) => rotY(M.add(a.pos, Q.rot(handQ(a), pinchPoint(a.pose, a.side))), ang);

  // ---- opponents hold their fan in the left hand, at the chest, backs out
  // Each fan turns its back a little towards the viewer's chair so it never shows edge-on.
  const FAN_YAW = { W: -0.55, N: 0, E: 0.38, S: 0 }, holdQ = (side) => Q.mul(QY(SIDE[side] + FAN_YAW[side]), QX(-0.68));
  const CARD_GRIP = window.ChathabCardGrip, GRIP_RADIUS = CH * 0.72, OPP_GRIP = CARD_GRIP.opp, OPP_RADIUS = CH * 0.5;
  const holdPose = (p) => OPP_GRIP.place(
    [-8, 15 - p.slump * 3, 43 + p.slump * 3],
    Q.mul(QY(FAN_YAW[p.side]), QX(-0.38)), -1);
  function drawFan(p) {
    const n = Math.max(0, Math.min(8, (p.s.cards | 0))); if (!n || p.s.out) { p.fan = null; return; }
    const a = SIDE[p.side], L = p.arms[1], f0 = OPP_GRIP.frame(-1), piv = rotY(M.add(L.pos, Q.rot(handQ(L), f0.contact)), a);
    // Carry the fan in the hand's frame, including during gestures.
    const local = M.inv(f0.inverse);
    const basis = M.mm(Q.mat(Q.mul(QY(a), handQ(L))), local);
    const q = qBasis(basis.slice(0, 3), basis.slice(4, 7), basis.slice(8, 11));
    p.fan = { pivot: piv, q, n };
    for (let i = 0; i < n; i++) { const f = fanCard(piv, q, i, n, OPP_RADIUS, 0.06); drawCard(f.pos, f.q, 0, false, 0, null, true); }
  }

  // ---- the viewer's own cards (state.hand [{id,kind}], drawn when viewerHand === 'page')
  const me = { hand: [], sel: new Set(), lift: new Map(), mats: [], pivot: [0, 0, 0], centre: [0, 0, 0], q: [0, 0, 0, 1], x: [1, 0, 0], y: [0, 1, 0], by: 0, tea: { drank: 0, held: null, last: 0, busyI: -1 }, drop: 0 };
  let frameDt = 0;
  const pageHand = () => state.viewerHand === 'page' && !watching();
  function viewerFrame() {
    const land = asp > 1, by = look.cur[0] * 0.42, halfV = fovV / 2;
    const dirA = basePitch - (land ? 0.86 : 0.74 - 0.08 * Math.max(0, (1.05 - asp) / 0.59)) * halfV, D = land ? 33 : 27.5 - 3.5 * clamp((0.8 - asp) / 0.34, 0, 1);
    const neck = [0, VY - 9, VZ + 7], turn = (v) => M.add(neck, rotY(M.sub(v, neck), -by));
    const c = turn([0, VY + Math.sin(dirA) * D, VZ - Math.cos(dirA) * D]), eye = turn([0, VY + 3, VZ]);
    const z = M.norm(M.sub(eye, c)), x = M.norm(M.cross([0, 1, 0], z)), y = M.cross(z, x);
    // while a call is revealed the fan drops a little so the middle of the table shows
    me.drop += ((reveal ? 1 : 0) - me.drop) * Math.min(1, frameDt * 5);
    const dc = M.add(c, M.mul(y, (land ? 2.15 : 1.45) - me.drop * (land ? 6.5 : 4.5)));
    me.by = by; me.q = qBasis(x, y, z); me.x = x; me.y = y; me.z = z; me.centre = dc; me.pivot = M.sub(dc, M.mul(y, GRIP_RADIUS));
  }
  function drawViewerCards(dt) {
    me.mats.length = 0; if (!pageHand()) return;
    const list = me.hand, n = list.length, k = 1 - Math.exp(-dt * 14);
    for (let i = 0; i < n; i++) {
      const c = list[i], sel = me.sel.has(c.id), l = (me.lift.get(c.id) || 0) + ((sel ? 1 : 0) - (me.lift.get(c.id) || 0)) * k; me.lift.set(c.id, l);
      const f = fanCard(me.pivot, me.q, i, n, GRIP_RADIUS, 0.07, l * 2.4);
      me.mats.push([drawCard(f.pos, f.q, KIND[c.kind] || 0, sel, 0, null, false), c.id]);
    }
  }
  /** Tap on one of my cards: toggle it (at most 3) and tell Flutter. */
  function pickCard(x01, y01) {
    if (!me.mats.length) return false;
    const inv = M.inv(vpMat), un = (z) => { const v = M.mp4(inv, [x01 * 2 - 1, 1 - y01 * 2, z, 1]); return [v[0] / v[3], v[1] / v[3], v[2] / v[3]]; };
    const o = un(-1), d = M.norm(M.sub(un(1), o)); let best = null, bt = 1e9;
    for (const [m, id] of me.mats) {
      const im = M.inv(m), lo = M.mp(im, o), ld = M.sub(M.mp(im, M.add(o, d)), lo); if (Math.abs(ld[2]) < 1e-6) continue;
      const t = -lo[2] / ld[2]; if (t <= 0 || t >= bt) continue;
      const hx = lo[0] + ld[0] * t, hy = lo[1] + ld[1] * t; if (Math.abs(hx) <= CW && Math.abs(hy) <= CH) { bt = t; best = id; }
    }
    if (best == null) return false;
    if (me.sel.has(best)) me.sel.delete(best); else if (me.sel.size < 3) me.sel.add(best); else return true;
    emit({ type: 'select', ids: [...me.sel] }); wake(); return true;
  }

  // ---- the viewer's first-person arms: hold the fan, or rest on the rail
  function mineRest(a) {
    if (!pageHand() || !me.hand.length) return restOf(a.side, true);
    // Two hands, like the owner's reference: the left thumb pins the fan's
    // rivet, the right thumb holds the front card's right edge; fingers stay
    // behind the cards and both hands lean in from the lower corners.
    if (a.side < 0) return CARD_GRIP.place(me.pivot, me.q, -1, -GRIP_TILT[0]);
    const n = me.hand.length, f = fanCard(me.pivot, me.q, n - 1, n, GRIP_RADIUS, 0);
    return CARD_GRIP.place(M.add(f.pos, Q.rot(f.q, GRIP_RIGHT)), f.q, 1, GRIP_TILT[1]);
  }
  const GRIP_TILT = [1.1, 1.05], GRIP_RIGHT = [CW * 0.8, -CH * 0.4, 0];
  const homeMine = (a, dur) => moveArm(a, mineRest(a), dur || 0.42, 1.5);

  // ---- tea: a round brass tray of 6 istikan glasses in front of every player (to their right)
  const glassGeo = G.lathe([[1.15, 0], [1.35, 0.15], [1.5, 0.9], [1.35, 1.9], [1.1, 2.9], [1.2, 3.8], [1.62, 5.0], [1.55, 5.0], [1.12, 3.8]], 22);
  const glassMesh = R.mesh(glassGeo);
  const teaMesh = R.mesh(G.lathe([[0.001, 0.2], [1.25, 0.2], [1.4, 0.9], [1.25, 1.9], [1.02, 2.9], [1.1, 3.7], [1.2, 4.1], [0.001, 4.1]], 20));
  const saucerGeo = G.lathe([[0.001, 0.1], [1.3, 0.1], [2.1, 0.35], [2.7, 0.75], [2.78, 0.8], [2.7, 0.62], [2.0, 0.15], [1.2, 0], [0.001, 0]], 22);
  const trayGeo = G.lathe([[0.001, 0.25], [8.0, 0.25], [8.3, 0.3], [8.55, 0.95], [8.8, 1.1], [8.95, 0.95], [8.6, 0.12], [8.2, 0], [0.001, 0]], 40);
  const bowlGeo = G.lathe([[0.001, 0], [1.0, 0], [1.7, 0.5], [2.0, 1.6], [1.85, 2.2], [0.8, 2.45], [0.45, 2.9], [0.6, 3.15], [0.001, 3.3]], 18);
  /** Merge lathe parts [geo, at, scale] into one mesh (one draw per tray part). */
  function bake(parts) {
    const pos = [], nrm = [], idx = [];
    for (const [g, at, k] of parts) {
      const base = pos.length / 3;
      for (let i = 0; i < g.pos.length; i += 3) { pos.push(g.pos[i] * k + at[0], g.pos[i + 1] * k + at[1], g.pos[i + 2] * k + at[2]); nrm.push(g.nrm[i], g.nrm[i + 1], g.nrm[i + 2]); }
      for (const v of g.idx) idx.push(v + base);
    }
    return R.mesh({ pos, nrm, idx });
  }
  const TRAY = [16.5, 0, 21.5], TS = 0.87, RING = 4.85, GS = 0.78, TEA = [0.3, 0.075, 0.012], SOUR_TEA = [0.11, 0.3, 0.025];
  const PORCELAIN = { a: [0.86, 0.82, 0.74], pr: [0.16, 0, 0, 0] }, TRAY_M = { a: [0.8, 0.55, 0.24], pr: [0.3, 1, 0, 0] };
  // Glass i sits on the ring, 0 nearest the player and the middle of the table.
  // One tray baked in seat space (the south seat), drawn per side with that side's turn,
  // so the side seats can slide along the circle (portrait) without re-baking.
  const trayAt = {}, glassAt = {}, trayRot = {}, glassM = {}, dregM = {};
  const LOCAL_G = [0, 1, 2, 3, 4, 5].map((i) => M.add(TRAY, [Math.cos(Math.PI * 0.62 + i * Math.PI / 3) * RING, 0.3, Math.sin(Math.PI * 0.62 + i * Math.PI / 3) * RING]));
  const trayB = { brass: bake([[trayGeo, TRAY, TS], [bowlGeo, [TRAY[0], 0.25, TRAY[2]], TS]]), china: bake(LOCAL_G.map((p) => [saucerGeo, p, 0.78])), shells: bake(LOCAL_G.map((p) => [glassGeo, [p[0], p[1] + 0.12, p[2]], GS])) };
  function layoutTrays() {
    for (const side of ['S', 'E', 'N', 'W']) {
      trayAt[side] = rotY(TRAY, SIDE[side]); trayRot[side] = RY(SIDE[side]);
      const g = glassAt[side] = LOCAL_G.map((q) => rotY(q, SIDE[side]));
      glassM[side] = g.map((p) => M.mm(T([p[0], p[1] + 0.12, p[2]]), S([GS * 0.97, GS, GS * 0.97])));
      dregM[side] = g.map((p) => M.mm(T([p[0], p[1] + 0.12, p[2]]), S([GS * 0.92, GS * 0.07, GS * 0.92])));
    }
  }
  layoutTrays();
  /** Portrait: the left/right seats slide toward the far side of their edge (by d rad) so a tall screen still shows them. */
  let sideSlide = 0;
  function slideSides(d) {
    if (Math.abs(d - sideSlide) < 0.004) return;
    sideSlide = d; SIDE.W = -Math.PI / 2 - d; SIDE.E = Math.PI / 2 + d;
    buildStatics(); layoutTrays(); dirtyAnchors = true;
  }
  const ID = M.ident(), DREGS = [0.16, 0.04, 0.01];
  const drunkShown = (t, n) => Math.min(6, Math.max(n | 0, t.drank));
  function drawGlass(m, level, sour) {
    if (level > 0.03) R.draw(teaMesh, { m: M.mm(m, S([0.97, level, 0.97])), a: sour ? SOUR_TEA : TEA, pr: [0.06, 0, 0, 0], noShadow: true });
    else R.draw(teaMesh, { m: M.mm(m, S([0.92, 0.07, 0.92])), a: [0.16, 0.04, 0.01], pr: [0.1, 0, 0, 0], noShadow: true });
    R.draw(glassMesh, { m, mat: 7, a: [1, 1, 1], blend: true });
  }
  function drawTray(side, tea, n) {
    const drunk = drunkShown(tea, n), held = tea.held, b = trayB, tr = trayRot[side];
    R.draw(b.brass, { m: tr, ...TRAY_M }); R.draw(b.china, { m: tr, ...PORCELAIN });
    for (let i = 0; i < 6; i++) {
      if (held && held.i === i) continue;
      if (i < drunk && i !== tea.busyI) R.draw(teaMesh, { m: dregM[side][i], a: DREGS, pr: [0.1, 0, 0, 0], noShadow: true });
      else R.draw(teaMesh, { m: glassM[side][i], a: TEA, pr: [0.06, 0, 0, 0], noShadow: true });
      if (held) R.draw(glassMesh, { m: M.mm(T([glassAt[side][i][0], glassAt[side][i][1] + 0.12, glassAt[side][i][2]]), S([GS, GS, GS])), mat: 7, a: [1, 1, 1], blend: true });
    }
    if (!held) R.draw(b.shells, { m: tr, mat: 7, a: [1, 1, 1], blend: true });
    else if (held.m) drawGlass(held.m, held.level, held.sour);
  }
  /** The carried glass hangs from the grip and tips towards the drinker. */
  function carryGlass(tea, a, ang) {
    const h = tea.held; if (!h) return;
    h.m = M.mm(T(pinchW(a, ang)), M.mm(Q.mat(Q.mul(QY(ang), QX(h.tilt))), M.mm(T([0, -2.3, 0.4]), S([GS, GS, GS]))));
  }

  // ---- the pile: played cards face down in a neat row across the middle
  const pile = { cards: [] }; // {pos, q, kind, flipAt, fly}
  const rnd = (i, k) => { const v = Math.sin(i * 12.9898 + k * 78.233) * 43758.5453; return v - Math.floor(v); };
  function pileSlot(i, n) {
    const sp = n <= 1 ? 0 : Math.min(4.6, 46 / (n - 1)), j = rnd(i, 1) - 0.5;
    return { pos: [(i - (n - 1) / 2) * sp + j * 0.3, 0.42 + i * 0.046, -9 + (rnd(i, 2) - 0.5) * 0.7], q: Q.mul(QY(j * 0.09), Q_DOWN) };
  }
  let reveal = null, revealKey = '', lastPlay = null;
  function syncPile(src) {
    const want = Math.max(0, Math.min(24, state.pile | 0)), cards = pile.cards;
    if (want > cards.length) {
      const add = want - cards.length;
      for (let i = 0; i < add; i++) cards.push({ pos: null, q: null, kind: 0, flipAt: 0, fly: src ? { from: src(i, add), t0: now + src.delay + i * 0.1, dur: 0.6 } : null });
    } else if (want < cards.length && !reveal) cards.length = want;
  }
  function syncReveal() {
    const r = state.reveal && Array.isArray(state.reveal.cards) && state.reveal.cards.length ? state.reveal : null, key = r ? JSON.stringify(r) : '';
    if (key === revealKey) return; revealKey = key;
    if (!r) { reveal = null; for (const c of pile.cards) c.kind = 0; syncPile(null); return; }
    const k = Math.min(r.cards.length, 6);
    while (pile.cards.length < k) pile.cards.push({ pos: null, q: null, kind: 0, flipAt: 0, fly: null });
    const list = pile.cards.slice(-k);
    list.forEach((c, i) => { c.kind = KIND[r.cards[i]] || 0; c.flipAt = now + 0.55 + i * 0.16; });
    reveal = { list, lie: !!r.lie, at: now };
    const cp = people.get(r.caller), tp = people.get(r.target), lie = !!r.lie;
    wait(0.75 + k * 0.16).then(() => { if (reveal && revealKey === key) { if (cp) feel(cp, lie ? 'laughing' : 'shocked', 3); if (tp) feel(tp, lie ? 'shocked' : 'smug', 3); } });
  }
  function drawPile(dt) {
    const cards = pile.cards, n = cards.length, k = 1 - Math.exp(-dt * 8);
    const col = reveal ? (reveal.lie ? [1, 0.2, 0.12] : [0.25, 1, 0.45]) : NO_C;
    let gx = 0, gz = 0, gn = 0;
    for (let i = 0; i < n; i++) {
      const c = cards[i], sl = pileSlot(i, n);
      if (c.fly) {
        const f = c.fly, u = clamp((now - f.t0) / f.dur, 0, 1), e = ease.io(u);
        c.pos = M.add(M.mix(f.from.pos, sl.pos, e), [0, Math.sin(u * Math.PI) * 7, 0]); c.q = Q.slerp(f.from.q, sl.q, ease.soft(u));
        if (u >= 1) c.fly = null;
      } else if (!c.pos) { c.pos = sl.pos; c.q = sl.q; }
      else { c.pos = M.mix(c.pos, sl.pos, k); c.q = Q.slerp(c.q, sl.q, k); }
      let pos = c.pos, q = c.q, glow = 0;
      if (c.kind && reveal) {
        const u = clamp((now - c.flipAt) / 0.55, 0, 1), e = ease.io(u);
        q = Q.mul(q, QX(Math.PI * e)); pos = M.add(pos, [0, Math.sin(u * Math.PI) * 5 + e * 0.6, e * 1.2]);
        if (u >= 1) { glow = 0.9 + 0.5 * Math.sin(now * 5); gx += pos[0]; gz += pos[2]; gn++; }
      }
      drawCard(pos, q, c.kind && reveal && now > c.flipAt + 0.27 ? c.kind : 0, false, glow, col, false);
    }
    if (gn) {
      const w = gn * 2.6 + 6.5;
      R.draw(quad, { m: flatM([gx / gn, 0.3, gz / gn], w, 9), mat: 20, a: col, alpha: 0.5 + 0.14 * Math.sin(now * 5), blend: true, noShadow: true });
    }
  }

  // ---- gestures (opponents in seat space, the viewer in world space = seat S)
  const mouthOf = (p) => rotY(M.mp(p.head, [0, -5.2, -6.5]), -SIDE[p.side]);
  const myMouth = () => M.add([0, VY - 9.5, VZ], rotY([2.5, 0, -17], -me.by));
  /** Where a seat's head is (the viewer's eyes when it is mine). */
  function seatHead(seat) {
    const p = people.get(seat); if (p && p.ok) return p.headPos;
    return watching() ? [0, EYE_Y, CHAIR_Z - 4] : camPos;
  }
  async function playGesture(a, ang, mine) {
    if (a.busy) return; a.busy++;
    try {
      const fan = mine ? M.add(me.centre, M.mul(me.y, CH * 0.6)) : (a.p.fan ? rotY(a.p.fan.pivot, -ang) : [-6, 14, 48]);
      const slot = rotY([0, 1.5, 0], -ang);
      await moveArm(a, reachTo(a, mine ? fan : M.add(fan, [2, 2, -1]), H.POSES.pinch, 0.2), 0.26, 1);
      await moveArm(a, reachTo(a, M.mix(slot, fan, mine ? 0.55 : 0.35), H.POSES.pinch, -0.5), 0.42, 4);
      await wait(0.12);
    } finally { await (mine ? homeMine(a, 0.4) : home(a, 0.4)); a.busy--; }
  }
  async function pointGesture(a, ang, target, mine) {
    if (a.busy) return; a.busy++;
    try {
      const hp = mine ? M.add(me.centre, M.add(M.mul(me.x, 7), [0, 6, -9])) : [8, 11, 46];
      const d = M.sub(rotY(target, -ang), hp), yaw = Math.atan2(-d[0], -d[2]), pitch = clamp(Math.atan2(d[1], Math.hypot(d[0], d[2])), -0.35, 0.55);
      const at = (dy, dz) => ({ pos: [hp[0], hp[1] + dy, hp[2] + dz], yaw, pitch, roll: (mine ? 1 : 1) * 0.15, pose: H.POSES.point });
      await moveArm(a, at(0, 0), 0.32, 2);
      for (let i = 0; i < 2; i++) { await moveArm(a, at(0.7, -1.4), 0.13, 0); await moveArm(a, at(0, 0), 0.15, 0); }
      await wait(1.1);
    } finally { await (mine ? homeMine(a, 0.45) : home(a, 0.45)); a.busy--; }
  }
  /** The glass a drink action takes: the one this state just counted, else the next full one. */
  const nextGlass = (tea, n) => Math.min(5, (n | 0) > tea.last ? (n | 0) - 1 : drunkShown(tea, n));
  async function drinkGesture(a, ang, tea, side, i, sour, mouth, mine) {
    if (a.busy || tea.held) return; a.busy++; tea.busyI = i;
    try {
      const g = rotY(glassAt[side][i], -ang), grip = M.add(g, [0, 2.3 * GS + 0.2, -0.3]);
      const pick = reachTo(a, grip, H.POSES.glass, -0.05, a.side * -0.75);
      await moveArm(a, pick, 0.45, 3);
      tea.held = { i, level: 1, sour: !!sour, tilt: 0, m: null };
      const mo = reachTo(a, M.add(mouth(), [0, -2.6, mine ? 0 : -2.2]), H.POSES.glass, mine ? 0.25 : 0.1, a.side * -0.75);
      await moveArm(a, mo, 0.6, 3);
      await tween(1.0, (k) => { tea.held.tilt = Math.sin(Math.min(1, k * 1.6) * Math.PI / 2) * (0.95 - 0.35 * Math.max(0, k - 0.7) / 0.3); tea.held.level = 1 - k; }, ease.soft);
      tea.held.tilt = 0; await moveArm(a, pick, 0.55, 3);
      tea.drank = Math.max(tea.drank, i + 1); tea.held = null;
    } finally { tea.held = null; tea.busyI = -1; await (mine ? homeMine(a, 0.4) : home(a, 0.4)); a.busy--; }
  }
  async function cheerGesture(arms, mine) {
    const free = arms.filter((a) => !a.busy); free.forEach((a) => a.busy++);
    const up = (a, y) => (mine ? { pos: M.add([0, VY - 7 + (y - 42) * 0.5, VZ], rotY([a.side * (asp < 1 ? 10.5 : 19), 0, -44], -me.by)), yaw: -me.by - a.side * (asp < 1 ? 0.12 : 0.3), pitch: 1.3, roll: a.side * 0.3, pose: H.POSES.fist }
      : { pos: [a.side * 15.5, y, 60], yaw: -a.side * 0.15, pitch: 1.3, roll: a.side * 0.25, pose: H.POSES.fist });
    try {
      await Promise.all(free.map((a) => moveArm(a, up(a, 42), 0.45, 2)));
      for (let i = 0; i < 5; i++) await Promise.all(free.map((a) => moveArm(a, up(a, i % 2 ? 42 : 37), 0.22, 0)));
      await wait(0.4);
    } finally { await Promise.all(free.map((a) => (mine ? homeMine(a, 0.55) : home(a, 0.55)))); free.forEach((a) => a.busy--); }
  }
  async function waveGesture(a, ang, mine) {
    if (a.busy) return; a.busy++;
    const base = mine ? M.add(me.centre, M.add(M.mul(me.x, 8), [0, 9, -6])) : [10, 16, 50];
    const at = (r) => ({ pos: base, yaw: mine ? -me.by - 0.2 : -0.2, pitch: 1.1, roll: r, pose: H.POSES.open });
    try { await moveArm(a, at(0), 0.3, 1); for (let i = 0; i < 3; i++) await moveArm(a, at(i % 2 ? 0.3 : -0.35), 0.15, 0); }
    finally { await (mine ? homeMine(a, 0.4) : home(a, 0.4)); a.busy--; }
  }
  function callTarget() { const r = state.reveal; return r && r.target != null ? r.target : lastPlay; }
  let playSrc = null;
  function onViewerAction(act) {
    const a = mine[0];
    if (act === 'play') {
      lastPlay = state.mySeat != null ? state.mySeat : 'me';
      const c = me.centre, q = me.q; playSrc = (i, n) => ({ pos: M.add(c, M.mul(me.x, (i - (n - 1) / 2) * 2.4)), q }); playSrc.delay = 0.3; void playGesture(a, 0, true);
    } else if (act === 'call') { const t = callTarget(); void pointGesture(a, 0, t != null ? seatHead(t) : [0, 40, -66], true); }
    else if (act === 'drink') { const s = state.viewerSour === true; void drinkGesture(a, 0, me.tea, 'S', nextGlass(me.tea, state.viewerDrunk), s, myMouth, true); }
    else if (act === 'win') void cheerGesture(mine, true);
    else if (act === 'react') void waveGesture(a, 0, true);
  }

  // ---- anchors (page -> Flutter), 0..1 of the viewport (a little outside = cut off)
  let dirtyAnchors = true, anchorsAt = 0, lastAnchors = '';
  const an = (p) => { const v = M.mp4(vpMat, p); if (v[3] <= 1) return null; return [+clamp(v[0] / v[3] * 0.5 + 0.5, -0.25, 1.25).toFixed(3), +clamp(0.5 - v[1] / v[3] * 0.5, -0.25, 1.25).toFixed(3)]; };
  function anchors(t) {
    if (t - anchorsAt < 0.15) return; anchorsAt = t;
    const seats = {};
    for (const p of people.values()) {
      if (!p.ok || (p.side === 'S' && !watching())) continue;
      const top = M.add(p.headPos, [0, 12, 0]), head = an(top), right = p.arms[0], hand = an(rotY(right.pos, SIDE[p.side])), hip = an(M.mp(p.rt, [0, -24, 0]));
      if (!head) { const side = M.dot(M.sub(p.headPos, camPos), camBase.r) < 0 ? -0.25 : 1.25; seats[String(p.seat)] = { head: [side, 0.4], hand: [side, 0.55], scale: 1, visible: false }; continue; }
      const h = hip ? Math.abs(hip[1] - head[1]) : 0.3;
      seats[String(p.seat)] = { head, hand: hand || head, scale: +clamp(h / 0.3 * 0.62, 0.5, 2).toFixed(3), visible: head[0] > 0 && head[0] < 1 && head[1] > 0 && head[1] < 1 };
    }
    const msg = { type: 'anchors', seats, pile: an([0, 0, 0]) || [0.5, 0.6] }, key = JSON.stringify(msg);
    if (key !== lastAnchors || dirtyAnchors) { lastAnchors = key; dirtyAnchors = false; emit(msg); }
  }

  // ---- frame pacing: 30 fps (12 reduced motion, 20 low, 3 hidden or paused); DPR caps 1.5 / 1.25 / 1
  let freezeAt = null, simming = false;
  /** Demo only: advance the table by d seconds in 1/30 s steps, letting gestures run between steps. */
  async function seek(d) { simming = true; try { const end = now + d; while (now < end - 1e-6) { now += 1 / 30; tick(1 / 30, false); await new Promise((r) => setTimeout(r, 0)); } } finally { simming = false; } }
  let fps = 30, dprScale = 1, lastMs = 0, slow = 0, frames = 0, awakeAt = 0;
  const wake = () => { awakeAt = performance.now(); };
  function fpsNow() { fps = paused || document.hidden ? 3 : state.reducedMotion ? 12 : state.quality === 'low' ? 20 : 30; syncTilt(); resize(); }
  const dprCap = () => (state.quality === 'full' ? 1.5 : state.quality === 'low' ? 1 : 1.25);
  function resize() {
    const d = Math.min(window.devicePixelRatio || 1, dprCap()) * dprScale, w = Math.max(2, Math.round(innerWidth * d)), h = Math.max(2, Math.round(innerHeight * d));
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; dirtyAnchors = true; }
    asp = Math.max(1, innerWidth) / Math.max(1, innerHeight);
  }
  addEventListener('resize', resize);
  document.addEventListener('visibilitychange', () => { fpsNow(); lastMs = 0; });
  const ROOM = { id: 0, lamp: [1.08, 0.84, 0.58], amb: [1.05, 0.98, 0.95] };
  function loop(ms) {
    requestAnimationFrame(loop);
    if (gl.isContextLost() || simming) return;
    if (lastMs && ms - lastMs < 1000 / fps - 2) return;
    let dt = lastMs ? Math.min(0.1, (ms - lastMs) / 1000) : 1 / 30; if (lastMs && dt > 1.6 / fps && fps >= 20) slow++; lastMs = ms;
    if (freezeAt != null && now >= freezeAt) dt = 0; now += dt;
    if (++frames >= 90) { if (slow > 40 && dprScale > 0.7) { dprScale -= 0.1; resize(); } frames = 0; slow = 0; }
    tick(dt, true);
  }
  /** One step of the table; render=false only advances it (demo seeking). */
  function tick(dt, render) {
    frameDt = dt; resize(); camera(dt); viewerFrame(); runTweens();
    for (const [mesh, o] of statics) R.draw(mesh, o);
    if (watching()) for (const [mesh, o] of southChair) R.draw(mesh, o);
    for (const [m, al] of blobs) R.draw(quad, { m, mat: 18, alpha: al, blend: true, noShadow: true });
    R.draw(bulbMesh, { m: M.mm(T([2, 103, -6]), S([3.4, 2.6, 3.4])), mat: 16, a: [1, 0.8, 0.5], glow: 3.2, noShadow: true });
    for (const p of people.values()) { if (p.side === 'S' && !watching()) continue; animate(p, dt); drawPerson(p); }
    for (const p of people.values()) if (p.ok) R.draw(quad, { m: flatM(rotY([0, FLOOR + 0.4, HIP_Z - 30], SIDE[p.side]), 22, 26, SIDE[p.side]), mat: 18, alpha: 0.45, blend: true, noShadow: true });
    if (!watching()) { drawMine(); carryGlass(me.tea, mine[0], 0); drawViewerCards(dt); }
    for (const side of ['S', 'E', 'N', 'W']) { const p = side === 'S' && !watching() ? null : [...people.values()].find((o) => o.side === side); if (p) drawTray(side, p.tea, p.s.drunk); else if (side === 'S') drawTray('S', me.tea, state.viewerDrunk); }
    drawPile(dt);
    if (!render) { R.discard(); return; }
    R.frame(vpMat, camPos, now, asp, ROOM, { ...camBase, tan: Math.tan(fovV / 2) });
    sendLook(now); anchors(now);
  }

  // ---- bridge (Flutter -> page)
  const pendingImg = new Map();
  /** A bundled image: on file:// (the app WebView) Flutter sends it back as a data URL. */
  function image(name) {
    return new Promise((res, rej) => {
      const im = new Image(); im.onload = () => res(im); im.onerror = rej;
      if (location.protocol === 'file:') { pendingImg.set(name, im); emit({ type: 'asset', name }); } else im.src = name;
    });
  }
  function receive(m) {
    if (typeof m === 'string') { try { m = JSON.parse(m); } catch (_) { return; } }
    if (!m || typeof m.type !== 'string') return;
    if (m.type === 'state' && m.state && typeof m.state === 'object') applyState(m.state);
    else if (m.type === 'look' && m.seat != null) { const p = people.get(m.seat); if (p && Number.isFinite(+m.yaw)) p.look = { yaw: clamp(+m.yaw, -1, 1), pitch: clamp(+m.pitch || 0, -1, 1), at: now }; }
    else if (m.type === 'mood' && m.seat != null) { const p = people.get(m.seat); if (p) feel(p, m.mood, m.duration || 3); }
    else if (m.type === 'recentre') recentre();
    else if (m.type === 'pause') { paused = true; fpsNow(); }
    else if (m.type === 'resume') { paused = false; fpsNow(); }
    else if (m.type === 'asset' && typeof m.name === 'string' && typeof m.data === 'string' && m.data.startsWith('data:image/')) { const im = pendingImg.get(m.name); if (im) { pendingImg.delete(m.name); im.src = m.data; } }
  }
  window.ChathabScene = {
    receive, image, onTap: null,
    look: () => ({ yaw: look.cur[0] / YAW_MAX, pitch: look.cur[1] >= 0 ? look.cur[1] / PITCH_UP : look.cur[1] / PITCH_DOWN }),
    setLook: (yaw, pitch, instant) => { setLookGoal(yaw * YAW_MAX, pitch >= 0 ? pitch * PITCH_UP : pitch * PITCH_DOWN); look.soft = !instant; if (instant) { look.cur[0] = look.goal[0]; look.cur[1] = look.goal[1]; look.vel.fill(0); } },
    toScreen, people, feel: (seat, mood, dur) => { const p = people.get(seat); if (p) feel(p, mood, dur); }, talk: (seat, dur) => { const p = people.get(seat); if (p) talk(p, dur); },
    debug: () => ({ now, freezeAt, pile: pile.cards.map((c) => ({ kind: c.kind, flipAt: c.flipAt, fly: !!c.fly, pos: c.pos })), reveal: reveal && { lie: reveal.lie, at: reveal.at, n: reveal.list.length }, state, people: [...people.values()].map((p) => ({ seat: p.seat, side: p.side, id: p.id, yaw: p.yaw, pit: p.pit })), fps, canvas: [canvas.width, canvas.height] }),
    _: { M, Q, H, R, folk, arms: { reachTo, moveArm, home, restOf, pinchPoint, handQ }, tween, wait, ease, rotY, SIDE, TH, FELT, FLOOR, SEAT_Y, HIP_Z, EYE_Y, EYE_Z },
  };
  addEventListener('message', (e) => { if (e.origin === location.origin && e.data && e.data.chathabIn) receive(e.data.chathabIn); });

  // ---- demo: ?demo[&n=2|3|4][&yaw=-0.7][&pitch=0][&looks=a,b,c or a:p,..][&mood=happy|sour|laughing|..(one or per seat)][&watch][&turn|out|speak=left|center|right][&calm][&q=low]
  //   play: [&cards=5][&pile=4][&sel=0,2][&drunk=1,2,0][&mydrunk=2][&action=play|call|drink|win|react][&actor=left|center|right|me][&reveal=1][&lie=1][&sour=1][&t=<freeze s after the action>]
  if (DEMO) {
    const n = clamp(+(QS.get('n') || 4), 2, 4), spots = n === 2 ? ['center'] : n === 3 ? ['left', 'right'] : ['left', 'center', 'right'];
    const kinds = { left: 'shab', center: 'haji', right: 'saad' }, looks = (QS.get('looks') || '').split(',').filter((x) => x !== ''), moods = (QS.get('mood') || '').split(',');
    const nCards = clamp(+(QS.has('cards') ? QS.get('cards') : 5), 0, 8), drunk = (QS.get('drunk') || '').split(',');
    const seats = spots.map((spot, i) => {
      const lk = looks[i] != null ? looks[i].split(':') : null, out = QS.get('out') === spot;
      return { seat: i + 1, spot, kind: kinds[spot], cards: out ? 0 : nCards, drunk: +(drunk.length > 1 ? drunk[i] : drunk[0]) || 0, appearance: {}, look: lk ? { yaw: +lk[0] || 0, pitch: +lk[1] || 0 } : null, mood: moods.length > 1 ? moods[i] : moods[0] || null, turn: QS.get('turn') === spot, out, speaking: QS.get('speak') === spot };
    });
    if (QS.has('watch')) seats.push({ seat: 0, spot: 'south', kind: 'haji', cards: nCards, appearance: { person: 'ustath' } });
    const HK = ['king', 'queen', 'ace', 'joker', 'king', 'ace', 'queen', 'king'];
    let hand = HK.slice(0, nCards).map((kind, i) => ({ id: 'c' + i, kind }));
    const sel = (QS.get('sel') || '').split(',').filter((x) => x !== '').map((i) => 'c' + i);
    let pileN = +(QS.get('pile') || 0);
    applyState({ seats, turn: (seats.find((x) => x.turn) || {}).seat, mySeat: 0, pile: pileN, hand, selected: sel, viewerHand: 'page', viewerDrunk: +(QS.get('mydrunk') || 0), watch: QS.has('watch'), quality: QS.get('q') || 'full', reducedMotion: QS.has('calm'), sendLook: true });
    const y = +(QS.get('yaw') || 0), pt = +(QS.get('pitch') || 0); window.ChathabScene.setLook(y, pt, true);
    const act = QS.get('action'), actor = QS.get('actor') || 'center', lie = QS.has('lie'), sour = QS.has('sour');
    const actorSeat = actor === 'me' ? 0 : (seats.find((x) => x.spot === actor) || seats[0]).seat;
    const target = actor === 'me' ? (seats.find((x) => x.spot === 'center') || seats[0]).seat : 0;
    const revealObj = () => ({ cards: lie ? ['king', 'queen'] : ['king', 'joker'], lie, caller: actorSeat, target, table: 'king' });
    const freeze = QS.has('t') ? +QS.get('t') : null;
    if (QS.has('reveal') && !act) { applyState({ reveal: revealObj(), pile: Math.max(pileN, 2) }); if (freeze != null) seek(freeze).then(() => { freezeAt = now; }); }
    else if (act) {
      (async () => { if (freeze != null) await seek(0.5); else await new Promise((r) => setTimeout(r, 500));
        const next = { actionTick: 1 }, ns = seats.map((x) => ({ ...x }));
        if (act === 'play') { pileN += 2; next.pile = pileN; }
        if (act === 'call') lastPlay = target;
        if (actor === 'me') {
          next.viewerAction = act; next.viewerActionTick = 1; next.viewerSour = sour;
          if (act === 'play') { const take = sel.length ? sel : ['c0', 'c1']; hand = hand.filter((c) => !take.includes(c.id)); next.hand = hand; next.selected = []; }
        } else {
          const me_ = ns.find((x) => x.seat === actorSeat); Object.assign(me_, { action: act, actionTick: 1, sour });
          if (act === 'play') me_.cards = Math.max(0, me_.cards - 2);
        }
        next.seats = ns; applyState(next);
        const t0 = now;
        if (act === 'call' && QS.has('reveal')) { if (freeze != null) await seek(Math.min(0.9, freeze)); else await new Promise((r) => setTimeout(r, 900)); applyState({ reveal: revealObj(), pile: Math.max(pileN, 2) }); }
        if (freeze != null) { await seek(Math.max(0, t0 + freeze - now)); freezeAt = now; }
      })().catch((err) => console.error('demo', err && err.stack));
    }
  }

  resize(); camera(1 / 30); requestAnimationFrame(loop);
  emit({ type: 'ready' });
})();
