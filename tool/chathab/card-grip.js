/* Shared skeletal card grips. Local +Z is the card face, +Y its top edge.
   Contact points come from the same bones used to skin the visible hand.
   Both poses were solved numerically (scratch optimiser, not shipped) so every
   finger stays >= 0.3 cm + its radius behind the contact plane and the thumb
   in front of it: a stack of up to 8 cards never shows a finger on its face. */
(function () {
  'use strict';
  const { M, Q } = window.DominoGL, H = window.DominoHand;
  function makeGrip(pose, fingerBone, fingerPoint) {
    const bones = H.bones(pose);
    const index = H.pointOn(bones, fingerBone, fingerPoint);
    const thumb = H.pointOn(bones, 15, H.TIPS[4]);
    const contact = M.mix(index, thumb, 0.5);
    const frames = new Map();
    function frame(side) {
      if (frames.has(side)) return frames.get(side);
      const mirror = (p) => [p[0] * side, p[1], p[2]];
      const z = M.norm(mirror(M.sub(thumb, index)));
      const up = [0, 0, -1];
      const y = M.norm(M.sub(up, M.mul(z, M.dot(up, z))));
      const x = M.norm(M.cross(y, z));
      const f = { contact: mirror(contact), inverse: M.inv(M.basis(x, y, z, [0, 0, 0])) };
      frames.set(side, f); return f;
    }
    /** tilt (radians, about the card normal) leans the fingers off the card's
        up axis, so a hand can come in from a lower corner. */
    function place(target, cardQ, side, tilt) {
      const q = tilt ? Q.mul(cardQ, Q.axis([0, 0, 1], tilt)) : cardQ;
      const f = frame(side), rotation = M.mm(Q.mat(q), f.inverse);
      // Euler order matches the scene's Y * X * Z arm rig.
      const pitch = Math.asin(M.clamp(-rotation[9], -1, 1));
      const yaw = Math.atan2(rotation[8], rotation[10]);
      const roll = Math.atan2(rotation[1], rotation[5]);
      return { pos: M.sub(target, M.mp(rotation, f.contact)), yaw, pitch, roll, pose };
    }
    return { pose, place, frame, index, thumb, contact };
  }
  // The viewer: a pinch between the index tip and the thumb tip at the fan's base.
  const pinch = makeGrip({
    curl: [[0.45, 1.55, 0.891], [0.38, 1.699, 1.05], [0.651, 1.651, 0.95], [0.751, 1.601, 0.9]],
    spread: 0.287,
    thumb: [1.205, -0.031, -0.449, 0.296],
  }, 3, H.TIPS[0]);
  // Opponents (seen from behind their fan): fingers bend at the knuckles and lie
  // along the card backs, the thumb presses the faces against the index finger.
  const D0 = H.DIGITS[0];
  pinch.opp = makeGrip({
    curl: [[1.086, 0.501, -0.1], [1.274, 0.239, 0.28], [1.296, 0.364, 0.092], [1.275, 0.395, 0.195]],
    spread: 1,
    thumb: [1.048, -0.191, -0.085, -0.042],
  }, 2, M.mix(D0.pts[1], D0.pts[2], 0.55));
  window.ChathabCardGrip = pinch;
})();
