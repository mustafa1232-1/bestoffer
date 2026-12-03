/* A right hand modelled as a smooth distance field, meshed once at load with
   surface nets, and skinned to a 17-bone rig. Units are centimetres.
   Rest pose: wrist at origin, fingers along -Z, palm facing -Y, thumb to -X. */
(function () {
  'use strict';
  const { M, Q } = window.DominoGL;

  // finger: base, fan angle (around Y), phalange lengths, radii
  const FINGERS = [
    { base: [-2.85, 0.1, -8.6], fan: 0.10, len: [4.4, 2.6, 2.1], r: [0.98, 0.86, 0.78, 0.64] },
    { base: [-0.95, 0.28, -9.1], fan: 0.02, len: [4.9, 3.0, 2.2], r: [1.0, 0.88, 0.8, 0.66] },
    { base: [0.92, 0.18, -8.7], fan: -0.07, len: [4.5, 2.8, 2.15], r: [0.95, 0.84, 0.76, 0.62] },
    { base: [2.62, -0.08, -7.8], fan: -0.17, len: [3.5, 2.05, 1.85], r: [0.84, 0.72, 0.65, 0.54] },
  ];
  const THUMB = { pts: [[-1.9, -0.5, -2.0], [-4.05, -0.95, -4.5], [-5.35, -1.1, -7.1], [-6.15, -1.1, -9.1]], r: [1.45, 1.12, 0.98, 0.74] };

  // Joint points per digit, index 0..3 fingers, 4 thumb.
  const DIGITS = FINGERS.map((f) => {
    const dir = [-Math.sin(f.fan), 0, -Math.cos(f.fan)];
    const pts = [f.base];
    for (const l of f.len) pts.push(M.add(pts[pts.length - 1], M.mul(dir, l)));
    return { pts, r: f.r, axis: [Math.cos(f.fan), 0, -Math.sin(f.fan)], dir };
  });
  DIGITS.push({ pts: THUMB.pts, r: THUMB.r, axis: M.norm([0.35, -0.8, -0.3]), dir: M.norm(M.sub(THUMB.pts[3], THUMB.pts[1])) });

  const cap = (p, a, b, ra, rb) => {
    const ba = M.sub(b, a), pa = M.sub(p, a), h = M.clamp(M.dot(pa, ba) / M.dot(ba, ba), 0, 1);
    return M.len([pa[0] - ba[0] * h, pa[1] - ba[1] * h, pa[2] - ba[2] * h]) - (ra + (rb - ra) * h);
  };
  const smin = (a, b, k) => { const h = Math.max(k - Math.abs(a - b), 0) / k; return Math.min(a, b) - h * h * k * 0.25; };
  const flat = (p, s) => [p[0], p[1] * s, p[2]];

  function palm(p) {
    const q = flat(p, 1.22);
    let d = cap(q, [-1.1, 0, -0.6], [-2.75, 0.05, -8.2], 1.75, 1.22);
    d = smin(d, cap(q, [-0.2, 0.1, -0.6], [-0.95, 0.25, -8.6], 1.75, 1.25), 0.9);
    d = smin(d, cap(q, [0.7, 0.05, -0.6], [0.9, 0.15, -8.2], 1.7, 1.2), 0.9);
    d = smin(d, cap(q, [1.3, 0, -0.6], [2.5, -0.1, -7.4], 1.65, 1.12), 0.9);
    // heel and thumb mounds
    d = smin(d, cap(p, [-1.9, -0.75, -2.4], [-3.0, -0.85, -4.4], 1.35, 1.15), 1.1);
    d = smin(d, cap(p, [1.9, -0.7, -2.2], [2.2, -0.65, -4.8], 1.15, 0.95), 1.1);
    // wrist and forearm
    const w = [p[0], p[1] * 1.28, p[2]];
    d = smin(d, cap(w, [0, 0, -0.8], [0, 0, 2.2], 2.35, 2.35), 1.4);
    d = smin(d, cap(w, [0, 0, 2.0], [0, 0, 13], 2.35, 3.3), 1.2);
    // tendons and the wrist bone
    d = smin(d, cap(p, [2.0, 1.15, 1.4], [2.1, 1.2, 1.6], 0.75, 0.7), 0.8);
    return d;
  }
  function digit(p, i) {
    const D = DIGITS[i];
    let d = 1e9;
    for (let k = 0; k < 3; k++) {
      const c = cap(p, D.pts[k], D.pts[k + 1], D.r[k], D.r[k + 1]);
      d = k ? smin(d, c, 0.25) : c;
    }
    // knuckle and finger pad
    for (let k = 0; k < 3; k++) d = smin(d, M.len(M.sub(p, M.add(D.pts[k], [0, i < 4 ? 0.12 : 0.1, 0]))) - D.r[k] * 1.04, 0.3);
    const pad = M.add(M.mix(D.pts[2], D.pts[3], 0.62), [0, -0.16, 0]);
    d = smin(d, M.len(M.sub(p, pad)) - D.r[3] * 1.02, 0.4);
    return d;
  }
  function field(p) {
    const base = palm(p);
    let d = base;
    for (let i = 0; i < 5; i++) {
      const D = DIGITS[i].pts;
      // Cheap reject far from the digit.
      if (Math.abs(p[0] - (D[0][0] + D[3][0]) / 2) > 5 && p[2] < -6) continue;
      const f = digit(p, i);
      d = Math.min(d, smin(base, f, i === 4 ? 1.1 : 0.75));
    }
    return d;
  }

  function surfaceNets(min, max, h, field) {
    const n = [0, 1, 2].map((i) => Math.ceil((max[i] - min[i]) / h) + 1);
    const at = (x, y, z) => x + n[0] * (y + n[1] * z);
    const val = new Float32Array(n[0] * n[1] * n[2]);
    for (let z = 0; z < n[2]; z++) for (let y = 0; y < n[1]; y++) for (let x = 0; x < n[0]; x++) {
      val[at(x, y, z)] = field([min[0] + x * h, min[1] + y * h, min[2] + z * h]);
    }
    const vid = new Int32Array(val.length).fill(-1), pos = [], idx = [];
    for (let z = 0; z < n[2] - 1; z++) for (let y = 0; y < n[1] - 1; y++) for (let x = 0; x < n[0] - 1; x++) {
      let mask = 0; const v = [];
      for (let k = 0; k < 8; k++) { const f = val[at(x + (k & 1), y + ((k >> 1) & 1), z + (k >> 2))]; v.push(f); if (f < 0) mask |= 1 << k; }
      if (mask === 0 || mask === 255) continue;
      let sx = 0, sy = 0, sz = 0, c = 0;
      for (let a = 0; a < 8; a++) for (const bit of [1, 2, 4]) {
        if (a & bit) continue; const b = a | bit;
        if ((v[a] < 0) === (v[b] < 0)) continue;
        const t = v[a] / (v[a] - v[b]);
        sx += (a & 1) + (bit === 1 ? t : 0); sy += ((a >> 1) & 1) + (bit === 2 ? t : 0); sz += (a >> 2) + (bit === 4 ? t : 0); c++;
      }
      vid[at(x, y, z)] = pos.length / 3;
      pos.push(min[0] + (x + sx / c) * h, min[1] + (y + sy / c) * h, min[2] + (z + sz / c) * h);
    }
    const quad = (a, b, c, d, flip) => { if (a < 0 || b < 0 || c < 0 || d < 0) return; if (flip) idx.push(a, c, b, a, d, c); else idx.push(a, b, c, a, c, d); };
    for (let z = 1; z < n[2] - 1; z++) for (let y = 1; y < n[1] - 1; y++) for (let x = 1; x < n[0] - 1; x++) {
      const v0 = val[at(x, y, z)] < 0;
      if (v0 !== val[at(x + 1, y, z)] < 0) quad(vid[at(x, y - 1, z - 1)], vid[at(x, y, z - 1)], vid[at(x, y, z)], vid[at(x, y - 1, z)], !v0);
      if (v0 !== val[at(x, y + 1, z)] < 0) quad(vid[at(x - 1, y, z - 1)], vid[at(x - 1, y, z)], vid[at(x, y, z)], vid[at(x, y, z - 1)], !v0);
      if (v0 !== val[at(x, y, z + 1)] < 0) quad(vid[at(x - 1, y - 1, z)], vid[at(x, y - 1, z)], vid[at(x, y, z)], vid[at(x - 1, y, z)], !v0);
    }
    return { pos, idx };
  }

  // bones: 0 palm, 1..3 index, 4..6 middle, 7..9 ring, 10..12 pinky, 13..15 thumb, 16 forearm
  function build() {
    if (window.DominoHandGeo) return unpack(window.DominoHandGeo);
    const g = surfaceNets([-7.6, -3.2, -22.4], [4.6, 3.0, 9.0], 0.3, field);
    const nrm = [], joint = [], weight = [], extra = [];
    const e = 0.05;
    for (let i = 0; i < g.pos.length; i += 3) {
      const p = [g.pos[i], g.pos[i + 1], g.pos[i + 2]];
      // Snap to the true surface, then take its gradient: smooth at low density.
      let gr = null;
      for (let it = 0; it < 2; it++) {
        const f = field(p);
        gr = M.norm([0, 1, 2].map((k) => { const q = [...p], r = [...p]; q[k] += e; r[k] -= e; return field(q) - field(r); }));
        for (let k = 0; k < 3; k++) p[k] -= gr[k] * f * 0.8;
      }
      g.pos[i] = p[0]; g.pos[i + 1] = p[1]; g.pos[i + 2] = p[2]; nrm.push(...gr);
      // nearest digit decides which chain may move this vertex
      let best = -1, bd = 1e9;
      for (let d = 0; d < 5; d++) { const f = digit(p, d); if (f < bd) { bd = f; best = d; } }
      const w = [];
      const pd = Math.max(palm(p), 0);
      if (best >= 0 && bd < 1.2) {
        const D = DIGITS[best];
        for (let k = 0; k < 3; k++) {
          const c = Math.max(cap(p, D.pts[k], D.pts[k + 1], D.r[k], D.r[k + 1]), 0) + 0.12;
          w.push([1 + best * 3 + k, 1 / Math.pow(c, 3.2)]);
        }
        w.push([0, 1 / Math.pow(pd * 1.6 + 0.16, 3.2)]);
      } else w.push([0, 1]);
      if (p[2] > -0.6) {
        const t = M.clamp((p[2] + 0.6) / 2.4, 0, 1), s = t * t * (3 - 2 * t);
        const sum = w.reduce((a, x) => a + x[1], 0); w.forEach((x) => { x[1] *= (1 - s) / sum; }); w.push([16, s]);
      }
      w.sort((a, b) => b[1] - a[1]); w.length = Math.min(4, w.length);
      const tot = w.reduce((a, x) => a + x[1], 0);
      for (let k = 0; k < 4; k++) { joint.push(w[k] ? w[k][0] : 0); weight.push(w[k] ? w[k][1] / tot : 0); }
      // nail mask: dorsal side near each tip
      let nail = 0;
      for (let d = 0; d < 5; d++) {
        const D = DIGITS[d], c = M.mix(D.pts[2], D.pts[3], 0.78), up = d < 4 ? [0, 1, 0] : M.norm([-0.62, 0.72, -0.2]);
        const q = M.sub(p, M.add(c, M.mul(up, D.r[3] * 0.9)));
        const along = M.dot(q, D.dir), side = M.len(M.sub(q, M.mul(D.dir, along)));
        nail = Math.max(nail, M.clamp((1 - Math.hypot(along / 0.72, side / (D.r[3] * 0.82))) * 5, 0, 1) * (M.dot(gr, up) > 0.2 ? 1 : 0));
      }
      extra.push(nail, M.clamp(-gr[1], 0, 1));
    }
    return { pos: g.pos, nrm, idx: g.idx, joint, weight, extra };
  }

  // Baked by build.mjs: computing the surface takes seconds on weak phones.
  function pack(g) {
    const n = g.pos.length / 3, b = new Uint8Array(4 + n * 19 + g.idx.length * 2), d = new DataView(b.buffer); let o = 4; d.setUint32(0, n, true);
    for (const v of g.pos) { d.setInt16(o, Math.round(v * 1400), true); o += 2; }
    for (const v of g.nrm) d.setInt8(o++, Math.round(v * 127));
    for (const v of g.joint) b[o++] = v;
    for (const v of g.weight) b[o++] = Math.round(v * 255);
    for (const v of g.extra) b[o++] = Math.round(v * 255);
    for (const v of g.idx) { d.setUint16(o, v, true); o += 2; }
    return b;
  }
  function unpack(text) {
    const raw = atob(text), b = new Uint8Array(raw.length); for (let i = 0; i < raw.length; i++) b[i] = raw.charCodeAt(i);
    const d = new DataView(b.buffer), n = d.getUint32(0, true), g = { pos: [], nrm: [], joint: [], weight: [], extra: [], idx: [] }; let o = 4;
    for (let i = 0; i < n * 3; i++, o += 2) g.pos.push(d.getInt16(o, true) / 1400);
    for (let i = 0; i < n; i++, o += 3) g.nrm.push(...M.norm([d.getInt8(o), d.getInt8(o + 1), d.getInt8(o + 2)]));
    for (let i = 0; i < n * 4; i++) g.joint.push(b[o++]);
    for (let i = 0; i < n; i++, o += 4) { const t = b[o] + b[o + 1] + b[o + 2] + b[o + 3]; for (let k = 0; k < 4; k++) g.weight.push(b[o + k] / t); }
    for (let i = 0; i < n * 2; i++) g.extra.push(b[o++] / 255);
    for (; o < b.length; o += 2) g.idx.push(d.getUint16(o, true));
    return g;
  }

  /* pose: { curl:[[a,b,c] x4], spread, thumb:[swing, fold, b, c] } radians */
  const POSES = {
    rest: { curl: [[0.35, 0.45, 0.25], [0.42, 0.5, 0.28], [0.5, 0.55, 0.3], [0.55, 0.6, 0.3]], spread: 0.4, thumb: [0.05, 0.1, 0.15, 0.2] },
    open: { curl: [[0.05, 0.1, 0.05], [0.05, 0.1, 0.05], [0.08, 0.12, 0.06], [0.1, 0.14, 0.08]], spread: 1, thumb: [-0.15, -0.1, 0, 0.05] },
    reach: { curl: [[0.45, 0.5, 0.25], [0.5, 0.55, 0.25], [0.62, 0.7, 0.35], [0.75, 0.8, 0.4]], spread: 0.3, thumb: [0.25, 0.35, 0.15, 0.1] },
    pinch: { curl: [[0.78, 0.62, 0.35], [0.82, 0.66, 0.36], [1.0, 1.0, 0.5], [1.15, 1.15, 0.6]], spread: 0.1, thumb: [0.55, 0.62, 0.22, 0.12] },
    fist: { curl: [[1.45, 1.6, 0.9], [1.5, 1.65, 0.9], [1.5, 1.65, 0.95], [1.5, 1.6, 0.95]], spread: 0, thumb: [0.55, 0.75, 0.55, 0.6] },
    thumb: { curl: [[1.45, 1.6, 0.95], [1.5, 1.65, 0.95], [1.5, 1.65, 0.95], [1.5, 1.6, 0.95]], spread: 0, thumb: [-0.5, -0.55, -0.1, -0.15] },
    point: { curl: [[0.05, 0.08, 0.04], [1.4, 1.55, 0.85], [1.45, 1.6, 0.9], [1.5, 1.6, 0.9]], spread: 0, thumb: [0.5, 0.7, 0.5, 0.5] },
    flat: { curl: [[0.02, 0.04, 0.02], [0.02, 0.04, 0.02], [0.03, 0.05, 0.02], [0.04, 0.05, 0.03]], spread: 0.3, thumb: [0, 0, 0.05, 0.05] },
    glass: { curl: [[0.75, 0.85, 0.45], [0.8, 0.9, 0.45], [0.85, 0.95, 0.5], [0.95, 1.0, 0.5]], spread: 0.1, thumb: [0.45, 0.55, 0.4, 0.35] },
    cig: { curl: [[0.5, 0.75, 0.3], [0.52, 0.78, 0.32], [1.05, 1.15, 0.6], [1.2, 1.25, 0.65]], spread: 0.35, thumb: [0.3, 0.4, 0.3, 0.3] },
  };
  const mixPose = (a, b, t) => ({
    curl: a.curl.map((c, i) => c.map((v, k) => M.lerp(v, b.curl[i][k], t))),
    spread: M.lerp(a.spread, b.spread, t), thumb: a.thumb.map((v, k) => M.lerp(v, b.thumb[k], t)),
  });
  const about = (p, q) => M.mm(Q.mat(q, p), M.trans(M.mul(p, -1)));

  const FAN = [0.16, 0.04, -0.09, -0.24];
  function bones(pose, wrist) {
    const out = new Float32Array(18 * 16);
    const put = (i, m) => out.set(m, i * 16);
    put(0, M.ident());
    for (let d = 0; d < 4; d++) {
      const D = DIGITS[d]; let m = M.ident();
      for (let k = 0; k < 3; k++) {
        let r = Q.axis(D.axis, -pose.curl[d][k]);
        if (k === 0) r = Q.mul(Q.axis([0, 1, 0], FAN[d] * (pose.spread - 0.4)), r);
        m = M.mm(m, about(D.pts[k], r)); put(1 + d * 3 + k, m);
      }
    }
    { // thumb: swing under the palm, then fold
      const D = DIGITS[4]; const [swing, fold, b, c] = pose.thumb;
      let m = about(D.pts[0], Q.mul(Q.axis([0, 0, 1], swing), Q.axis([0, 1, 0], -fold)));
      put(13, m);
      m = M.mm(m, about(D.pts[1], Q.axis(M.norm([0.2, -1, 0.15]), b))); put(14, m);
      m = M.mm(m, about(D.pts[2], Q.axis(M.norm([0.2, -1, 0.15]), c))); put(15, m);
    }
    put(16, wrist ? about([0, 0, 0.4], wrist) : M.ident());
    return out;
  }
  /* Where a rest-pose point of a bone ends up for this pose (hand space). */
  function pointOn(boneArr, bone, p) { return M.mp(Array.from(boneArr.subarray(bone * 16, bone * 16 + 16)), p); }
  const TIPS = DIGITS.map((D) => D.pts[3]);
  window.DominoHand = { surfaceNets, cap, smin, build, pack, bones, POSES, mixPose, pointOn, TIPS, DIGITS };
})();
