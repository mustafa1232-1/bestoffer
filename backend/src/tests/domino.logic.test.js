import assert from "node:assert/strict";
import crypto from "node:crypto";
import test from "node:test";

import { DOMINO_ITEMS, levelForXp, unlockedBetween, xpForLevel } from "../modules/games/domino.catalog.js";
import * as r from "../modules/games/domino.logic.js";

const rnd = (n) => crypto.randomInt(n);

function step(state) {
  const move = r.chooseMove(state, state.turn, { level: 2 });
  if (move.kind === "play") r.play(state, state.turn, move.tile, move.end);
  else if (move.kind === "draw") r.draw(state, state.turn);
  else r.pass(state, state.turn);
}

test("every game keeps all 28 tiles, joins matching ends and finishes", () => {
  for (const mode of Object.keys(r.DOMINO_MODES)) {
    for (let game = 0; game < 25; game += 1) {
      const state = r.newGame({ mode, target: 101 });
      let guard = 0;
      while (state.phase !== "game_over") {
        assert.ok((guard += 1) < 5000, `${mode} never ends`);
        if (state.phase !== "playing") {
          r.dealRound(state, rnd);
          continue;
        }
        step(state);
        const all = [...state.chain.map((c) => c.t), ...state.hands.flat(), ...state.boneyard];
        assert.equal(new Set(all.map((t) => [...t].sort().join("-"))).size, 28);
        for (let i = 1; i < state.chain.length; i += 1) {
          assert.equal(state.chain[i - 1].t[1], state.chain[i].t[0]);
        }
      }
      assert.ok(Math.max(...state.scores) >= 101);
    }
  }
});

test("the first round opens with the highest double, wrong moves are refused", () => {
  const state = r.newGame({ mode: "pairs", target: 101 });
  r.dealRound(state, rnd);
  const turn = state.turn;
  assert.ok(state.hands[turn].some((t) => t[0] === 6 && t[1] === 6));
  assert.throws(() => r.play(state, (turn + 1) % 4, state.hands[(turn + 1) % 4][0], "start"), /NOT_YOUR_TURN/);
  const other = state.hands[turn].find((t) => !(t[0] === 6 && t[1] === 6));
  assert.throws(() => r.play(state, turn, other, "start"));
  assert.throws(() => r.play(state, turn, state.hands[(turn + 1) % 4][0], "start"));
  assert.throws(() => r.pass(state, turn), /CAN_PLAY/);
  r.play(state, turn, [6, 6], "start");
  assert.equal(state.turn, (turn + 1) % 4);
});

test("a player never sees another hand or the boneyard", () => {
  const state = r.newGame({ mode: "duel", target: 101 });
  r.dealRound(state, rnd);
  const view = r.viewFor(state, 0);
  // Scores of [0,0] are not the double blank.
  const text = JSON.stringify({ ...view, scores: null, roundWins: null });
  assert.equal(view.hands, null);
  assert.equal(view.boneyard, 14);
  for (const tile of state.hands[1]) {
    if (state.hands[0].some((t) => r.sameTile(t, tile))) continue;
    if (view.mustOpen && r.sameTile(view.mustOpen, tile)) continue;
    assert.ok(!text.includes(`[${tile.join(",")}]`), "opponent tile leaked");
  }
  assert.deepEqual(view.counts, [7, 7]);
});

test("levels rise steadily and every item unlocks once", () => {
  for (let level = 1; level < 40; level += 1) {
    assert.ok(xpForLevel(level + 1) > xpForLevel(level));
    assert.equal(levelForXp(xpForLevel(level)), level);
  }
  const later = Object.values(DOMINO_ITEMS).flat().filter((i) => i.level > 1);
  assert.equal(unlockedBetween(1, 1000).length, later.length);
  assert.equal(unlockedBetween(5, 5).length, 0);
});
