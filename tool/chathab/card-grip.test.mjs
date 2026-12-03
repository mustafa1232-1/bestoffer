import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import test from 'node:test';

const box = vm.createContext({ window: {} });
for (const file of ['gl.js', '../domino/hand.js', 'card-grip.js']) {
  vm.runInContext(fs.readFileSync(new URL(file, import.meta.url), 'utf8'), box);
}
const { M, Q } = box.window.DominoGL;
const grip = box.window.ChathabCardGrip;

for (const side of [-1, 1]) {
  test(`hand ${side}: thumb and index stay on opposite sides of the card while turning`, () => {
    for (const yaw of [-1.4, 0, 1.4, Math.PI]) {
      const q = Q.euler(-0.38, yaw, 0.13), target = [8, 15, 43];
      const arm = grip.place(target, q, side);
      const rotation = Q.euler(arm.pitch, arm.yaw, arm.roll);
      const inverseCard = M.inv(Q.mat(q, target));
      const toCard = (p) => M.mp(inverseCard, M.add(arm.pos, Q.rot(rotation, [p[0] * side, p[1], p[2]])));
      const index = toCard(grip.index), thumb = toCard(grip.thumb);
      const middle = M.mix(index, thumb, 0.5);
      assert.ok(M.len(middle) < 1e-5, 'grip must touch the fan anchor');
      assert.ok(index[2] < -0.5 && thumb[2] > 0.5, 'opposing fingers must straddle the paper');
      assert.ok(Math.abs(index[0] - thumb[0]) < 1e-5);
      assert.ok(Math.abs(index[1] - thumb[1]) < 1e-5);
      assert.ok(toCard([0, 0, 0])[1] < -7, 'wrist must stay below the cards');
    }
  });
}
