/* The people around the chathab table (from tool/domino/people.js): heads,
   hair, headwear and a seated adult torso, each a smooth distance field meshed
   once (baked by tool/chathab/build.mjs). Head space: skull centre at the
   origin, face towards -Z, centimetres. Adds the v5 cast: «حجي» (fez, round
   glasses, white beard, dark suit), «شاب» (shemagh + agal, moustache, olive
   vest over a cream shirt) and «الست» (floral headscarf, gold earrings,
   burgundy dress). */
(function () {
  'use strict';
  const { M, Q, G } = window.DominoGL;
  const H = window.DominoHand;
  const { cap, smin } = H;
  const smax = (a, b, k) => -smin(-a, -b, k);
  const ell = (p, c, r) => {
    const x = (p[0] - c[0]) / r[0], y = (p[1] - c[1]) / r[1], z = (p[2] - c[2]) / r[2], k0 = Math.hypot(x, y, z), k1 = Math.hypot(x / r[0], y / r[1], z / r[2]);
    return k1 < 1e-6 ? -Math.min(...r) : k0 * (k0 - 1) / k1;
  };
  const ball = (p, c, r) => Math.hypot(p[0] - c[0], p[1] - c[1], p[2] - c[2]) - r;
  const EYE = [2.4, 0.3, -5.15], EYE_R = 1.62;

  const skull = (p) => smin(ell(p, [0, 1.7, 0.7], [6.2, 6.5, 7]), ell(p, [0, -2.9, -1.5], [4.75, 5.5, 4.9]), 2.6);
  function head(p) {
    const s = [Math.abs(p[0]), p[1], p[2]];
    let d = skull(p);
    d = smin(d, ball(p, [0, -7.1, -4.2], 1.35), 2);
    d = smin(d, ball(s, [3.1, -2.5, -4.1], 1.8), 2);
    d = smin(d, cap(s, [0.9, 2.1, -5.8], [3.4, 1.9, -4.9], 0.75, 0.7), 1.2);
    d = smax(d, -ball(s, [2.5, 0.3, -7.1], 1.25), 1.1);
    d = smin(d, cap(p, [0, 0.9, -6], [0, -1.9, -7.7], 0.6, 1.05), 0.9);
    d = smin(d, ball(s, [0.85, -2.2, -6.8], 0.72), 0.5);
    d = smin(d, cap(s, [0, -4.75, -6.0], [1.5, -4.75, -5.45], 0.5, 0.3), 0.7);
    d = smin(d, ell(s, [6.1, -0.6, 1], [0.85, 2, 1.35]), 0.5);
    d = smin(d, cap(p, [0, -5, 1.2], [0, -14, 2.4], 3.1, 3.5), 1.8);
    return d;
  }
  const FIELDS = {
    head: { f: head, min: [-8, -14.5, -10], max: [8, 9.5, 9], h: 0.5 },
    // Short hair, thicker on top, with a soft front edge.
    hair: { f: (p) => smax(skull(p) - 0.45 - 0.35 * Math.max(0, p[1]) / 6, Math.max(3.4 - p[1] + Math.max(0, p[2] + 1.5) * -1.25, -(p[1] + 4.2)), 0.7), min: [-8, -6, -9], max: [8, 10, 9.5], h: 0.6 },
    // Swept back hair reaching the neck.
    hairLong: { f: (p) => { const top = skull(p) - 1.05, back = ell(p, [0, -3.2, 4.3], [6.5, 7.4, 4.2]); return smax(smin(top, back, 1.5), Math.max(3.6 - p[1] + Math.max(0, p[2] + 0.6) * -2.2, -(p[1] + 10)), 0.8); }, min: [-9, -11, -10], max: [9, 11, 10], h: 0.65 },
    beard: { f: (p) => { const s = [Math.abs(p[0]), p[1], p[2]]; let d = skull(p) - 0.55; d = smin(d, ell(p, [0, -8.3, -3.6], [3.1, 2.6, 2.6]), 1.4); d = smax(d, p[1] + 2.2 + 0.55 * Math.max(0, 4 - s[0]), 0.7); d = smax(d, p[2] - 1.2, 0.6); return smax(d, -ell(p, [0, -4.75, -6.4], [2.15, 0.75, 2]), 0.4); }, min: [-7, -12, -9], max: [7, 0, 3], h: 0.45 },
    stache: { f: (p) => { const s = [Math.abs(p[0]), p[1], p[2]]; return smin(cap(s, [0.2, -3.5, -6.6], [1.7, -3.75, -6], 0.55, 0.5), cap(s, [1.7, -3.75, -6], [3, -4.5, -4.9], 0.5, 0.16), 0.4); }, min: [-4, -6, -8], max: [4, -2, -3.5], h: 0.28 },
    // Shemagh: over the head, falling over the shoulders, open at the face.
    shemagh: { f: (p) => {
      let d = Math.min(skull(p) - 0.75, 9); d = smin(d, ell(p, [0, 3.2, 0.4], [6.9, 5.9, 7.5]), 1);
      const fold = 0.35 * Math.sin(Math.atan2(p[0], p[2]) * 7 + p[1] * 0.25);
      const y = M.clamp((4 - p[1]) / 18, 0, 1); d = smin(d, Math.max(Math.hypot(p[0] * 0.92, (p[2] - 1.6) * 1.05) - (6.6 + y * 4.6 + fold * y), p[1] - 3, -16 - p[1]), 1.4);
      d = smax(d, -Math.max(Math.hypot(p[0] * 0.98, Math.max(0, Math.abs(p[1] + 5.2) - 7.2)) - 4.9 - Math.max(0, -6 - p[1]) * 0.25, p[2] + 0.6), 0.9); return d; }, min: [-13, -16.5, -11], max: [13, 10.5, 13.5], h: 0.85 },
    hijab: { f: (p) => {
      let d = skull(p) - 0.9; d = smin(d, ell(p, [0, 2.6, 1.4], [6.9, 6.6, 7.4]), 1.2); d = smin(d, ell([Math.abs(p[0]), p[1], p[2]], [5.8, -0.6, 1], [1.8, 2.9, 2.4]), 1.2);
      const fold = 0.3 * Math.sin(Math.atan2(p[0], p[2]) * 6 + p[1] * 0.9);
      d = smin(d, cap(p, [0, -6, 0.6], [0, -13.5, 0.8], 6, 8.6) + fold, 2.2); d = smax(d, -16.5 - p[1], 1);
      d = smax(d, -ell(p, [0, -2, -9], [4.5, 6.4, 7.4]), 0.8); return d; }, min: [-11, -17, -11], max: [11, 11, 11], h: 0.8 },
    cap: { f: (p) => { let d = smax(ell(p, [0, 2.4, 0.7], [6.8, 6.9, 7.6]), 2.4 - p[1] - 0.12 * p[2], 0.4); d = smin(d, smax(ell(p, [0, 2.9 - 0.05 * p[0] * p[0], -6.8], [5.4, 0.7, 5.4]), p[2] + 5, 0.5), 0.5); return d; }, min: [-8, 0, -13], max: [8, 10.5, 9.5], h: 0.55 },
    beanie: { f: (p) => { let d = smax(ell(p, [0, 2.6, 0.8], [6.8, 7.4, 7.6]), 2 - p[1], 0.5); const r = Math.hypot(p[0] * 1.1, p[2] - 0.8) - 7.15; return smin(d, Math.hypot(r, (p[1] - 2.7) * 0.75) - 0.9, 0.5); }, min: [-9, 0, -9], max: [9, 11, 10], h: 0.6 },
    // Sidara, the folded Baghdadi cap.
    sidara: { f: (p) => smax(smin(ell(p, [0, 2.8, 0.7], [7.1, 5.4, 7.9]), ell(p, [0, 5.4, 0.8], [2.6, 5.4, 8.3]), 3.4), 2.6 - p[1], 0.3), min: [-8, 1, -10], max: [8, 12, 11], h: 0.55 },
    // Seated adult: bottom (seat) at y -28, shoulders at 17, neck to 27.
    torso2: { f: (p) => {
      const s = [Math.abs(p[0]), p[1], p[2]];
      let d = ell(p, [0, 5, 0.4], [11.6, 14.5, 7.6]); d = smin(d, ell(p, [0, -12, 1], [11.4, 14, 8.6]), 6);
      d = smin(d, cap(s, [3, 16.2, 1.2], [11.8, 15.6, 1.2], 5.2, 4.6), 5); d = smin(d, cap(p, [0, 18, 1], [0, 27.5, 1.6], 4.5, 3.8), 2.6);
      return smax(d, -28 - p[1], 1); }, min: [-18, -29, -11], max: [18, 31, 11], h: 0.85 },
    // Floral headscarf tied at the back: crown and nape covered, ears free.
    scarf: { f: (p) => {
      let d = Math.max(skull(p) - 0.95, 1.4 - p[1] - 0.45 * p[2]); d = smin(d, ell(p, [0, 2.4, 1.3], [6.95, 6.7, 7.5]) + Math.max(0, 1.4 - p[1] - 0.45 * p[2]) * 1.4, 1);
      const fold = 0.25 * Math.sin(Math.atan2(p[0], p[2]) * 6 + p[1] * 0.8);
      d = smin(d, cap(p, [0, -1, 4.6], [0, -13, 6.2], 5.4, 6.6) + fold, 2.4); d = smin(d, ell(p, [0, 1.5, 8.2], [3.6, 3.2, 2.6]), 1.4);
      d = smax(d, -15 - p[1], 1); return d; }, min: [-10, -16, -10], max: [10, 11, 12], h: 0.7 },
    torso: { f: (p) => {
      let d = ell(p, [0, 0, 0], [10.8, 17, 7.2]); d = smin(d, cap(p, [-10.2, 10.6, 0.8], [10.2, 10.6, 0.8], 4.3, 4.3), 4.5); d = smin(d, cap(p, [0, 12, 0.6], [0, 17.6, 1.2], 4.6, 3.7), 2.4); return smax(d, -15 - p[1], 1); }, min: [-16, -15.6, -10], max: [16, 19.5, 10], h: 0.9 },
  };
  function bake(name) {
    const { f, min, max, h } = FIELDS[name], g = H.surfaceNets(min, max, h, f), nrm = [], e = 0.05;
    for (let i = 0; i < g.pos.length; i += 3) {
      const p = [g.pos[i], g.pos[i + 1], g.pos[i + 2]]; let gr = [0, 1, 0];
      for (let it = 0; it < 2; it++) {
        const v = M.clamp(f(p), -h, h);
        gr = M.norm([0, 1, 2].map((k) => { const q = [...p], r = [...p]; q[k] += e; r[k] -= e; return f(q) - f(r); }));
        for (let k = 0; k < 3; k++) p[k] -= gr[k] * v * 0.7;
      }
      g.pos[i] = p[0]; g.pos[i + 1] = p[1]; g.pos[i + 2] = p[2]; nrm.push(...gr);
    }
    return { pos: g.pos, nrm, idx: g.idx };
  }
  // int16 positions: 1000 per cm keeps �32.7 cm (the seated torso reaches 31; 1400 wrapped it at 23.4)
  const PACK = 1000;
  function pack(g) {
    const n = g.pos.length / 3, b = new Uint8Array(4 + n * 9 + g.idx.length * 2), d = new DataView(b.buffer); let o = 4; d.setUint32(0, n, true);
    for (const v of g.pos) { d.setInt16(o, Math.round(v * PACK), true); o += 2; }
    for (const v of g.nrm) d.setInt8(o++, Math.round(v * 127));
    for (const v of g.idx) { d.setUint16(o, v, true); o += 2; }
    return b;
  }
  function unpack(text) {
    const raw = atob(text), b = new Uint8Array(raw.length); for (let i = 0; i < raw.length; i++) b[i] = raw.charCodeAt(i);
    const d = new DataView(b.buffer), n = d.getUint32(0, true), g = { pos: [], nrm: [], idx: [] }; let o = 4;
    for (let i = 0; i < n * 3; i++, o += 2) g.pos.push(d.getInt16(o, true) / PACK);
    for (let i = 0; i < n; i++, o += 3) g.nrm.push(...M.norm([d.getInt8(o), d.getInt8(o + 1), d.getInt8(o + 2)]));
    for (; o < b.length; o += 2) g.idx.push(d.getUint16(o, true));
    return g;
  }
  const packAll = () => Object.fromEntries(Object.keys(FIELDS).map((k) => [k, pack(bake(k))]));

  // ---- who they are. skin, hair colour, pieces; ids match the server catalogue.
  const BLACK = [0.02, 0.016, 0.014], BROWN = [0.06, 0.03, 0.016], GREY = [0.32, 0.31, 0.3], WHITE = [0.72, 0.71, 0.69];
  const PEOPLE = {
    shab: { skin: [0.62, 0.38, 0.26], hair: BLACK, style: 'hair', stubble: 0.5, eye: [0.1, 0.045, 0.02], brow: 1 },
    khala: { skin: [0.66, 0.42, 0.31], hair: BLACK, style: 'hijab', cloth: [0.16, 0.035, 0.12], eye: [0.09, 0.05, 0.02], brow: 0.35, lip: [0.5, 0.13, 0.13], size: 0.95 },
    haji: { skin: [0.5, 0.29, 0.19], hair: WHITE, style: 'shemagh', cloth: [0.78, 0.77, 0.74], check: [0.04, 0.04, 0.05], agal: 1, beard: 'beard', stache: 1, eye: [0.07, 0.04, 0.02], brow: 1.1 },
    ustath: { skin: [0.6, 0.38, 0.27], hair: GREY, style: 'hair', stache: 1, glasses: 1, eye: [0.08, 0.05, 0.03], brow: 0.9 },
    usta: { skin: [0.45, 0.25, 0.16], hair: BLACK, style: 'beanie', cloth: [0.3, 0.09, 0.04], stache: 1, stubble: 0.8, eye: [0.07, 0.04, 0.02], brow: 1.2 },
    doctora: { skin: [0.7, 0.46, 0.35], hair: BROWN, style: 'hijab', cloth: [0.1, 0.28, 0.32], glasses: 1, eye: [0.08, 0.12, 0.05], brow: 0.3, lip: [0.52, 0.16, 0.16], size: 0.95 },
    captain: { skin: [0.52, 0.31, 0.2], hair: BLACK, style: 'cap', cloth: [0.02, 0.2, 0.09], stubble: 0.35, eye: [0.08, 0.05, 0.02], brow: 1 },
    sheikh: { skin: [0.47, 0.27, 0.18], hair: BLACK, style: 'shemagh', cloth: [0.8, 0.78, 0.74], check: [0.5, 0.03, 0.04], agal: 1, beard: 'beard', stache: 1, eye: [0.07, 0.04, 0.02], brow: 1.2 },
    singer: { skin: [0.6, 0.37, 0.25], hair: BROWN, style: 'hairLong', beard: 'beard', stache: 1, shades: 1, eye: [0.08, 0.05, 0.02], brow: 0.9 },
    pasha: { skin: [0.62, 0.4, 0.29], hair: GREY, style: 'sidara', cloth: [0.02, 0.02, 0.024], stache: 1.15, eye: [0.08, 0.07, 0.04], brow: 1.1 },
    champ: { skin: [0.5, 0.3, 0.2], hair: BLACK, style: 'hair', crown: 1, beard: 'beard', stache: 1, eye: [0.3, 0.16, 0.03], brow: 1 },
    // v5 cast
    c_haji: { skin: [0.56, 0.34, 0.23], hair: [0.6, 0.59, 0.57], style: 'hair', fez: [0.12, 0.009, 0.016], glasses: 1, round: 1, beard: 'beard', stache: 1.1, eye: [0.08, 0.05, 0.03], brow: 1.05,
      body: { mat: 5, a: [0.035, 0.035, 0.045], b: [0.7, 0.69, 0.66], pr: [0.85, 0, 1, 0.17], x: 4, c: [0.3, 0.035, 0.04] }, arm: { mat: 5, a: [0.035, 0.035, 0.045], pr: [0.85, 0, 0, 0] }, legs: [0.03, 0.03, 0.038], shoe: [0.03, 0.018, 0.012] },
    c_shab: { skin: [0.6, 0.37, 0.25], hair: BLACK, style: 'shemagh', cloth: [0.8, 0.78, 0.74], check: [0.48, 0.035, 0.04], agal: 1, stache: 1, stubble: 0.55, eye: [0.09, 0.05, 0.02], brow: 1.1,
      body: { mat: 5, a: [0.13, 0.14, 0.06], b: [0.75, 0.7, 0.58], pr: [0.88, 0, -6, 0.24], x: 4 }, arm: { mat: 5, a: [0.75, 0.7, 0.58], pr: [0.9, 0, 0, 0] }, legs: [0.11, 0.09, 0.065], shoe: [0.06, 0.035, 0.02] },
    c_lady: { skin: [0.68, 0.44, 0.33], hair: BLACK, style: 'scarf', cloth: [0.66, 0.58, 0.44], flower: [0.42, 0.035, 0.07], floral: 1, earrings: 1, lip: [0.55, 0.14, 0.15], eye: [0.08, 0.05, 0.02], brow: 0.4, size: 0.95,
      body: { mat: 5, a: [0.2, 0.018, 0.04], b: [0.2, 0.018, 0.04], pr: [0.9, 0, 0, 0], x: 0 }, arm: { mat: 5, a: [0.2, 0.018, 0.04], pr: [0.9, 0, 0, 0] }, legs: [0.2, 0.018, 0.04], shoe: [0.05, 0.02, 0.015], dress: 1 },
  };

  function create(R) {
    const geo = window.DominoPeopleGeo, meshes = {};
    const mesh = (k) => meshes[k] || (meshes[k] = R.mesh(geo ? unpack(geo[k]) : bake(k)));
    const ring = R.mesh(G.lathe([[0.9, 0], [0.97, 0.09], [1.06, 0.09], [1.1, 0], [1.06, -0.09], [0.97, -0.09], [0.9, 0]], 30));
    const ball_ = R.mesh(G.sphere(1, 12)), cone = R.mesh(G.lathe([[1, 0], [0.001, 1]], 8));
    const fez = R.mesh(G.lathe([[0.001, -0.2], [5.55, -0.2], [5.75, 0], [5.7, 0.5], [5.68, 3.2], [4.62, 9.6], [4.35, 9.95], [0.001, 10.05]], 32));
    const drop = R.mesh(G.lathe([[0.001, 0], [0.45, -0.3], [0.62, -1.1], [0.38, -1.8], [0.001, -2.05]], 12));
    const arm = R.mesh(G.lathe([[0.001, -0.1], [0.72, -0.07], [0.96, 0.04], [1, 0.5], [1.08, 0.94], [0.8, 1.08], [0.001, 1.12]], 20));
    const T = (p, s) => M.mm(M.trans(p), M.scale(s)), RX = (a) => Q.mat(Q.axis([1, 0, 0], a));
    /** A limb from a to b (world), given thickness. */
    function limb(a, b, r, opt) {
      const d = M.sub(b, a), l = M.len(d) || 1, y = M.mul(d, 1 / l), x = M.norm(M.cross(Math.abs(y[2]) > 0.9 ? [1, 0, 0] : [0, 0, 1], y)), z = M.cross(x, y);
      R.draw(arm, { m: M.basis(M.mul(x, r), M.mul(y, l), M.mul(z, r), a), ...opt });
    }
    /** face: {smile, open, raise, tilt, blink, gaze:[x,y]}. m: head matrix (world). */
    function drawHead(id, m, f) {
      const P = PEOPLE[id] || PEOPLE.shab, hc = P.hair.map((v) => v * 1.6 + 0.02), tn = f.tn;
      R.draw(mesh('head'), { m, mat: 12, a: P.skin, b: P.lip || M.mix(P.skin, [0.4, 0.1, 0.09], 0.4), c: P.hair, pr: [0.5, f.smile, f.open, P.stubble || 0], tile: [f.raise, f.tilt], x: P.brow, tn: f.skinTn || tn });
      for (const s of [-1, 1]) R.draw(ball_, { m: M.mm(m, T([EYE[0] * s, EYE[1], EYE[2]], [EYE_R, EYE_R, EYE_R])), mat: 13, a: P.eye, b: P.skin, tile: f.gaze, x: f.blink, noShadow: true, tn });
      const hair = { mat: 14, a: P.hair, b: hc, pr: [0.6, 0, 0, 0], tn };
      if (P.style === 'hair' || P.style === 'hairLong') R.draw(mesh(P.style), { m, ...hair });
      else { R.draw(mesh(P.style), { m, mat: 15, a: P.cloth, b: P.flower || P.check || [0, 0, 0], x: P.floral ? 3 : P.check ? 1 : P.style === 'beanie' ? 2 : 0, pr: [0.9, 0, 0, 0], tn }); }
      if (P.fez) {
        R.draw(fez, { m: M.mm(m, M.mm(T([0, 2.5, 0.2], [1.2, 1.02, 1.3]), RX(0.07))), mat: 15, a: P.fez, pr: [0.85, 0, 0, 0], tn });
        const top = M.mp(m, [0, 14, 0.6]), end = M.mp(m, [1.2, 8.6, 7.6]); limb(top, end, 0.32, { a: [0.03, 0.025, 0.02], pr: [0.7, 0, 0, 0], tn });
        R.draw(ball_, { m: M.mm(M.trans(end), M.scale([0.75, 1.5, 0.75])), a: [0.03, 0.025, 0.02], pr: [0.8, 0, 0, 0], tn, noShadow: true });
      }
      if (P.earrings) for (const s of [-1, 1]) {
        const at = M.mp(m, [6.05 * s, -3.0, 0.9]); R.draw(ring, { m: M.mm(M.trans(at), M.mm(Q.mat(Q.axis([0, 0, 1], Math.PI / 2)), M.scale([0.55, 0.9, 0.55]))), a: [0.95, 0.68, 0.24], pr: [0.2, 1, 0, 0], noShadow: true });
        R.draw(drop, { m: M.mm(M.trans(M.add(at, [0, -0.5, 0])), M.scale([1, 1, 1])), a: [0.95, 0.68, 0.24], pr: [0.18, 1, 0, 0], noShadow: true });
      }
      if (P.beard) R.draw(mesh(P.beard), { m, ...hair });
      if (P.stache) R.draw(mesh('stache'), { m: P.stache === 1 ? m : M.mm(m, M.scale([P.stache, 1, 1.02])), ...hair });
      if (P.agal) for (const y of [4.5, 5.7]) R.draw(ring, { m: M.mm(m, M.mm(T([0, y, 0.4], [6.35 - (y - 4.5) * 0.25, 5.2, 7 - (y - 4.5) * 0.25]), RX(0.04))), mat: 14, a: [0.012, 0.012, 0.012], b: [0.04, 0.04, 0.04], pr: [0.6, 0, 0, 0] });
      if (P.glasses || P.shades) {
        const fr = P.round ? { a: [0.55, 0.4, 0.16], pr: [0.25, 1, 0, 0] } : { a: [0.02, 0.018, 0.016], pr: [0.2, 0, 0, 0] };
        for (const s of [-1, 1]) {
          const at = M.mm(m, M.mm(T([2.5 * s, 0.25, -7.15], [1, 1, 1]), M.mm(Q.mat(Q.axis([0, 1, 0], -0.12 * s)), RX(Math.PI / 2))));
          R.draw(ring, { m: M.mm(at, P.round ? M.scale([1.85, 1.2, 1.85]) : M.scale([2, 2, 1.65])), ...fr });
          if (P.shades) R.draw(ball_, { m: M.mm(at, M.scale([1.9, 0.16, 1.55])), a: [0.012, 0.01, 0.012], pr: [0.05, 0, 0, 0] });
          limb(M.mp(m, [4.4 * s, 0.6, -6.9]), M.mp(m, [6.3 * s, 0.2, 0.6]), 0.2, fr);
        }
        limb(M.mp(m, [-0.7, 0.6, -7.5]), M.mp(m, [0.7, 0.6, -7.5]), 0.18, fr);
      }
      if (P.crown) {
        const gold = { a: [0.95, 0.66, 0.22], pr: [0.22, 1, 0, 0] };
        R.draw(ring, { m: M.mm(m, T([0, 5.6, 0.5], [6.1, 9, 6.6])), ...gold });
        for (let i = 0; i < 9; i++) { const a = i / 9 * Math.PI * 2, c = [Math.sin(a) * 6.1, 6, 0.5 + Math.cos(a) * 6.6]; R.draw(cone, { m: M.mm(m, T(c, [1.2, 3.1, 1.2])), ...gold }); R.draw(ball_, { m: M.mm(m, T(M.add(c, [0, 3.1, 0]), [0.5, 0.5, 0.5])), a: i % 2 ? [0.5, 0.02, 0.03] : [0.02, 0.1, 0.5], pr: [0.1, 0, 0, 0], noShadow: true }); }
      }
      if (P.style === 'cap') R.draw(ball_, { m: M.mm(m, T([0, 9.2, 0.7], [0.6, 0.35, 0.6])), a: P.cloth, pr: [0.9, 0, 0, 0] });
    }
    const drawTorso = (m, cloth, tall) => R.draw(mesh(tall ? 'torso2' : 'torso'), { m, ...cloth });
    return { drawHead, drawTorso, limb, ball: ball_ };
  }
  window.DominoPeople = { packAll, create, PEOPLE, size: (id) => (PEOPLE[id] && PEOPLE[id].size) || 1 };
})();
