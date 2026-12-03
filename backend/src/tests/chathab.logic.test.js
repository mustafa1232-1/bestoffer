import assert from "node:assert/strict";
import crypto from "node:crypto";
import test from "node:test";

import { botReaction, CHATHAB_BOTS, pickBots } from "../modules/games/chathab.bots.js";
import * as r from "../modules/games/chathab.logic.js";

const rnd = (n) => crypto.randomInt(n);

/** A seeded randomInt (mulberry32) so a game can be replayed exactly. */
function seeded(seed) {
  let a = seed >>> 0;
  return (n) => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return Math.floor((((t ^ (t >>> 14)) >>> 0) / 4294967296) * n);
  };
}

/**
 * Rigs a round: hands by kind list per seat, table card fixed, turn at [turn].
 * Trays default to the sour glass last (index 5), so a penalty is sweet unless
 * a test says otherwise.
 */
function rig(players, kinds, { symbol = "ace", turn = 0, drunk, out, sourAt } = {}) {
  const state = r.newGame({ players });
  // Rigged hands are tiny: these tests judge plays by hand, so the
  // last-card auto-call is off unless a test turns it on.
  state.autoCallEmpty = false;
  state.sourAt = sourAt ? [...sourAt] : Array(players).fill(5);
  if (drunk) state.drunk = [...drunk];
  if (out) state.out = [...out];
  const pool = r.CHATHAB_DECK.map((c) => ({ ...c }));
  state.hands = kinds.map((list) =>
    list.map((kind) => {
      const i = pool.findIndex((c) => c.kind === kind);
      return pool.splice(i, 1)[0].id;
    })
  );
  state.round = 1;
  state.symbol = symbol;
  state.turn = turn;
  state.phase = "playing";
  return state;
}

function allCards(state) {
  return [...state.hands.flat(), ...state.pile.flatMap((p) => p.ids)];
}

/** Every key anywhere in [value] (deep). */
function keysOf(value, out = new Set()) {
  if (Array.isArray(value)) value.forEach((v) => keysOf(v, out));
  else if (value && typeof value === "object") {
    for (const [k, v] of Object.entries(value)) {
      out.add(k);
      keysOf(v, out);
    }
  }
  return out;
}

/** Another tray layout that fits everything already seen (out seats keep theirs). */
function otherTrays(state, randomInt) {
  return state.sourAt.map((at, s) =>
    state.out[s] ? at : state.drunk[s] + randomInt(r.GLASSES - state.drunk[s]));
}

function playGame(players, personas, randomInt, { finalAfter = null } = {}) {
  const state = r.newGame({ players, randomInt });
  assert.equal(state.sourAt.length, players);
  assert.ok(state.sourAt.every((at) => Number.isInteger(at) && at >= 0 && at < r.GLASSES));
  let guard = 0;
  let calls = 0;
  while (state.phase !== "game_over") {
    assert.ok((guard += 1) < 2000, "game never ends");
    if (state.phase !== "playing") {
      r.dealRound(state, randomInt);
      const alive = r.aliveSeats(state);
      alive.forEach((s) => assert.equal(state.hands[s].length, 5));
      state.out.forEach((o, s) => o && assert.equal(state.hands[s].length, 0));
      assert.ok(r.isAlive(state, state.turn));
      assert.ok(r.CHATHAB_SYMBOLS.includes(state.symbol));
      continue;
    }
    const seat = state.turn;
    const legal = r.legalMoves(state, seat);
    assert.ok(legal.length > 0, "turn holder has no legal move");
    const move = r.chooseMove(state, seat, { persona: personas[seat], randomInt });
    if (move.kind === "call") {
      assert.ok(legal.some((m) => m.kind === "call"), "illegal call");
      r.call(state, seat);
      calls += 1;
      if (finalAfter != null && calls === finalAfter && state.phase !== "game_over") state.finalRound = true;
    } else {
      assert.ok(legal.some((m) => m.kind === "play" && m.size === move.cardIds.length), "illegal play size");
      r.play(state, seat, move.cardIds);
      if (state.phase === "playing") {
        assert.ok(r.isAlive(state, state.turn));
        assert.notEqual(state.turn, seat);
        assert.ok(state.hands[seat].length > 0, "an empty hand must be called at once");
      } else {
        // The last card was played: the next seat called automatically.
        const auto = state.events.findLast((e) => e.type === "call");
        assert.equal(auto.auto, true);
        assert.equal(auto.target, seat);
        calls += 1;
        if (finalAfter != null && calls === finalAfter && state.phase !== "game_over") state.finalRound = true;
      }
    }
    const cards = allCards(state);
    assert.equal(new Set(cards).size, cards.length, "a card is in two places");
    assert.ok(cards.length <= 20);
    // The trays: an out seat drank its sour glass last; a seat still in has not reached it.
    state.out.forEach((o, s) => {
      if (o && !state.events.some((e) => e.type === "out" && e.seat === s && e.left)) {
        assert.equal(state.drunk[s] - 1, state.sourAt[s]);
      }
      if (!o) assert.ok(state.drunk[s] <= state.sourAt[s] && state.drunk[s] < r.GLASSES);
    });
  }
  return state;
}

test("the deck has 20 fixed cards: 6 ace, 6 king, 6 queen, 2 joker (wild)", () => {
  assert.equal(r.CHATHAB_DECK.length, 20);
  const count = (k) => r.CHATHAB_DECK.filter((c) => c.kind === k).length;
  assert.deepEqual([count("ace"), count("king"), count("queen"), count("joker")], [6, 6, 6, 2]);
  assert.deepEqual([...r.CHATHAB_SYMBOLS], ["ace", "king", "queen"]);
  assert.equal(r.kindOf("c0"), "ace");
  assert.equal(r.kindOf("c19"), "joker");
  assert.equal(r.kindOf("x"), null);
  assert.ok(r.matches("joker", "queen") && r.matches("king", "king") && !r.matches("ace", "king"));
  assert.equal(r.GLASSES, 6);
  assert.throws(() => r.newGame({ players: 1 }), /PLAYERS_INVALID/);
  assert.throws(() => r.newGame({ players: 5 }), /PLAYERS_INVALID/);
  // A lobby's placeholder has no trays; the first deal draws them.
  const lobby = r.newGame({ players: 3 });
  assert.equal(lobby.sourAt, null);
  r.dealRound(lobby, seeded(4));
  assert.equal(lobby.sourAt.length, 3);
  assert.deepEqual(lobby.drunk, [0, 0, 0]);
  assert.deepEqual(lobby.out, [false, false, false]);
});

test("hundreds of random bot games never break a rule and end with one winner", () => {
  const personas = r.CHATHAB_PERSONAS;
  let games = 0;
  for (const players of [2, 3, 4]) {
    for (let g = 0; g < 150; g += 1) {
      const mix = Array.from({ length: players }, () => personas[rnd(personas.length)]);
      const state = playGame(players, mix, rnd);
      assert.equal(state.phase, "game_over");
      assert.ok(Number.isInteger(state.winner));
      assert.equal(r.aliveSeats(state).length, 1);
      assert.equal(r.aliveSeats(state)[0], state.winner);
      assert.ok(state.events.length <= 40);
      assert.equal(state.events.at(-1).type, "game_over");
      for (let i = 1; i < state.events.length; i += 1) {
        assert.equal(state.events[i].seq, state.events[i - 1].seq + 1);
      }
      games += 1;
    }
  }
  assert.equal(games, 450);
});

test("time-up games end on the next call: fewest glasses drunk wins", () => {
  for (let g = 0; g < 200; g += 1) {
    const players = 2 + (g % 3);
    const state = playGame(players, Array(players).fill("sharp"), rnd, { finalAfter: 1 + (g % 3) });
    assert.equal(state.phase, "game_over");
    const alive = r.aliveSeats(state);
    assert.ok(alive.includes(state.winner));
    assert.equal(state.drunk[state.winner], Math.min(...alive.map((s) => state.drunk[s])));
    assert.equal(r.viewFor(state, null).lastRound, state.finalRound === true);
  }
});

test("seeded games replay exactly (trays and bots are deterministic)", () => {
  for (let seed = 1; seed <= 30; seed += 1) {
    const a = playGame(4, ["honest", "bluffer", "sharp", "sharp"], seeded(seed));
    const b = playGame(4, ["honest", "bluffer", "sharp", "sharp"], seeded(seed));
    assert.deepEqual(a, b);
  }
});

test("a seat never sees another hand, a face-down kind or any sour glass", () => {
  for (let g = 0; g < 100; g += 1) {
    const state = r.newGame({ players: 4, randomInt: rnd });
    r.dealRound(state, rnd);
    let guard = 0;
    while (state.phase !== "game_over" && (guard += 1) < 300) {
      if (state.phase === "round_over") {
        r.dealRound(state, rnd);
        continue;
      }
      for (const seat of [null, 0, 1, 2, 3]) {
        const view = r.viewFor(state, seat);
        const text = JSON.stringify(view);
        // Nothing but the own hand may carry a card id.
        const own = new Set(seat == null ? [] : state.hands[seat]);
        for (const id of text.match(/c\d+/g) || []) assert.ok(own.has(id), `seat ${seat} sees ${id}`);
        assert.equal(view.hand.length, own.size);
        assert.deepEqual(view.counts, state.hands.map((h) => h.length));
        assert.deepEqual(view.drunk, state.drunk);
        assert.equal(view.glasses, 6);
        assert.ok(!("lives" in view) && !("hands" in view) && !("ids" in (view.lastPlay || {})));
        // The trays: no key that names them, anywhere (events included).
        const keys = keysOf(view);
        for (const k of ["sourAt", "sour_at", "tray", "trays", "glass", "next"]) assert.ok(!keys.has(k), `${k} leaked`);
        assert.ok(!/sourAt/i.test(text));
        // Only these event fields exist; `sour` is what happened, never what comes.
        const allowed = new Set(["seq", "type", "seat", "round", "symbol", "opener", "count", "left", "target", "cards",
          "lie", "drinker", "drunk", "sour", "winner", "reaction", "auto"]);
        for (const e of view.events) for (const k of Object.keys(e)) assert.ok(allowed.has(k), `event key ${k}`);
        // Face-down kinds only appear in a call event.
        assert.ok(view.events.every((e) => e.type === "call" || !("cards" in e)));
        if (seat == null) assert.equal(view.canCall, false);
        // The strongest proof: any other tray layout that fits what was seen gives the same view.
        const other = structuredClone(state);
        other.sourAt = otherTrays(state, rnd);
        assert.equal(JSON.stringify(r.viewFor(other, seat)), text);
      }
      const move = r.chooseMove(state, state.turn, { persona: "sharp", randomInt: rnd });
      if (move.kind === "call") r.call(state, state.turn);
      else r.play(state, state.turn, move.cardIds);
    }
  }
});

test("bots decide on what they can see: other hands and every tray may be changed freely", () => {
  for (let g = 0; g < 300; g += 1) {
    const state = r.newGame({ players: 3, randomInt: rnd });
    r.dealRound(state, rnd);
    state.drunk = [rnd(4), rnd(4), rnd(4)];
    state.sourAt = state.drunk.map((d) => d + 1 + rnd(5 - d));
    // A few plays so there is a pile and a pending claim.
    for (let i = 0; i < 1 + rnd(4) && state.phase === "playing"; i += 1) {
      const m = r.chooseMove(state, state.turn, { persona: "bluffer", randomInt: rnd });
      if (m.kind === "call") break;
      r.play(state, state.turn, m.cardIds);
    }
    if (state.phase !== "playing") continue;
    const seat = state.turn;
    const persona = r.CHATHAB_PERSONAS[g % 3];
    const before = r.chooseMove(structuredClone(state), seat, { persona, randomInt: seeded(g) });
    // Swap the hidden cards of the others (their hands and their face-down plays) keeping counts.
    const other = structuredClone(state);
    const slots = [];
    other.hands.forEach((h, s) => s !== seat && h.forEach((_, i) => slots.push([h, i])));
    other.pile.forEach((p) => p.seat !== seat && p.ids.forEach((_, i) => slots.push([p.ids, i])));
    const ids = slots.map(([list, i]) => list[i]);
    const mixed = [...ids].sort(() => rnd(3) - 1);
    slots.forEach(([list, i], k) => (list[i] = mixed[k]));
    other.lastPlay = other.pile.length ? { ...other.pile.at(-1), ids: [...other.pile.at(-1).ids] } : null;
    // Its own tray too: a bot never knows where its sour glass is.
    other.sourAt = otherTrays(state, rnd);
    const after = r.chooseMove(other, seat, { persona, randomInt: seeded(g) });
    assert.deepEqual(after, before);
  }
});

test("a call reveals the play: a lie makes the player drink, the truth the caller", () => {
  // Seat 0 lies with a king on an ace table, seat 1 calls.
  let state = rig(2, [["king", "ace", "ace", "queen", "queen"], ["ace", "king", "queen", "queen", "king"]]);
  const king = state.hands[0].find((id) => r.kindOf(id) === "king");
  r.play(state, 0, [king]);
  assert.equal(r.viewFor(state, 1).canCall, true);
  assert.equal(r.viewFor(state, 0).canCall, false);
  r.call(state, 1);
  const called = state.events.find((e) => e.type === "call");
  assert.deepEqual(
    { seat: called.seat, target: called.target, cards: called.cards, lie: called.lie, drinker: called.drinker },
    { seat: 1, target: 0, cards: ["king"], lie: true, drinker: 0 }
  );
  const drank = state.events.find((e) => e.type === "drink");
  assert.deepEqual({ seat: drank.seat, drunk: drank.drunk, sour: drank.sour }, { seat: 0, drunk: 1, sour: false });
  assert.deepEqual(state.drunk, [1, 0]);
  assert.deepEqual(state.out, [false, false]);
  assert.equal(state.phase, "round_over");
  assert.equal(state.loser, 0);

  // A joker counts as the table card: the caller drinks.
  state = rig(3, [["joker", "ace", "queen", "queen", "queen"], ["king", "king", "king", "king", "queen"], ["ace"]]);
  const honest = state.hands[0].filter((id) => r.kindOf(id) !== "queen");
  r.play(state, 0, honest);
  r.call(state, 1);
  assert.deepEqual(state.drunk, [0, 1, 0]);
  assert.equal(state.events.find((e) => e.type === "call").lie, false);
  // The penalised player opens the next round, with a new table card.
  r.dealRound(state, rnd);
  assert.equal(state.turn, 1);
  assert.ok(r.CHATHAB_SYMBOLS.includes(state.symbol));
  assert.equal(r.viewFor(state, 1).canCall, false);
});

test("the sour glass puts a player out; a sweet one keeps them in", () => {
  // Seat 0's sour glass is the first one: caught once, out at once.
  const state = rig(3, [["king"], ["ace"], ["ace"]], { sourAt: [0, 5, 5] });
  r.play(state, 0, state.hands[0]);
  r.call(state, 1);
  const tail = state.events.slice(-3).map(({ seq, ...e }) => e);
  assert.deepEqual(tail, [
    { type: "call", seat: 1, target: 0, cards: ["king"], lie: true, drinker: 0, symbol: "ace" },
    { type: "drink", seat: 0, drunk: 1, sour: true },
    { type: "out", seat: 0 },
  ]);
  assert.deepEqual(state.out, [true, false, false]);
  assert.deepEqual(r.viewFor(state, null).out, [true, false, false]);
  assert.equal(state.phase, "round_over");
  // The next alive seat after the one who went out opens.
  r.dealRound(state, seeded(1));
  assert.equal(state.turn, 1);
  assert.equal(state.hands[0].length, 0);

  // The last glass of a tray is always the sour one.
  const last = r.newGame({ players: 2 });
  last.sourAt = [5, 5];
  for (let k = 1; k <= 5; k += 1) assert.equal(r.drink(last, 1), false);
  assert.equal(r.drink(last, 1), true);
  assert.equal(last.drunk[1], 6);
  assert.equal(last.out[1], true);
});

test("tea-glass roulette is fair: the out-rate at drink k is 1/(7-k), the sour place is uniform", () => {
  const rng = seeded(77);
  const N = 60_000;
  const reached = Array(7).fill(0);
  const outAt = Array(7).fill(0);
  for (let i = 0; i < N; i += 1) {
    const state = r.newGame({ players: 2, randomInt: rng });
    for (let k = 1; k <= r.GLASSES; k += 1) {
      reached[k] += 1;
      if (r.drink(state, 0)) {
        outAt[k] += 1;
        break;
      }
    }
    assert.equal(state.out[0], true);
  }
  for (let k = 1; k <= 6; k += 1) {
    const rate = outAt[k] / reached[k];
    const want = 1 / (7 - k);
    // A few standard errors, never a flaky margin: the RNG is seeded.
    const se = Math.sqrt((want * (1 - want)) / reached[k]);
    assert.ok(Math.abs(rate - want) <= Math.max(5 * se, 1e-9), `k=${k}: ${rate} vs ${want}`);
    // Overall: each glass is the sour one for one tray in six.
    assert.ok(Math.abs(outAt[k] / N - 1 / 6) < 0.01, `place ${k}: ${outAt[k] / N}`);
  }
  assert.equal(outAt[6], reached[6]);
});

test("playing accepts the claim; wrong moves are refused", () => {
  const state = rig(3, [["ace", "ace", "queen", "queen", "queen"], ["king", "king", "king", "king", "queen"], ["ace", "queen"]]);
  assert.throws(() => r.call(state, 0), /NOTHING_TO_CALL/);
  assert.throws(() => r.play(state, 1, [state.hands[1][0]]), /NOT_YOUR_TURN/);
  assert.throws(() => r.play(state, 0, []), /PLAY_SIZE/);
  assert.throws(() => r.play(state, 0, state.hands[0].slice(0, 4)), /PLAY_SIZE/);
  assert.throws(() => r.play(state, 0, [state.hands[0][0], state.hands[0][0]]), /CARD_TWICE/);
  assert.throws(() => r.play(state, 0, [state.hands[1][0]]), /NOT_HELD/);
  r.play(state, 0, state.hands[0].slice(0, 2));
  assert.equal(state.turn, 1);
  assert.deepEqual(r.viewFor(state, 2).lastPlay, { seat: 0, count: 2 });
  r.play(state, 1, state.hands[1].slice(0, 3));
  assert.equal(state.turn, 2);
  assert.equal(r.viewFor(state, null).pile, 5);
  assert.deepEqual(r.viewFor(state, 2).lastPlay, { seat: 1, count: 3 });
  assert.equal(state.events.filter((e) => e.type === "play").length, 2);
  r.call(state, 2);
  assert.throws(() => r.play(state, 0, [state.hands[0][0]]), /NOT_PLAYING/);
  assert.throws(() => r.call(state, 0), /NOT_PLAYING/);
});

test("empty hands are skipped: the next seat holding cards judges", () => {
  // Seat 1 has no cards: after seat 0 plays, seat 2 judges (spec v2).
  const state = rig(3, [["ace", "ace"], [], ["queen", "queen"]]);
  r.play(state, 0, [state.hands[0][0]]);
  assert.equal(state.turn, 2);
  assert.equal(r.legalMoves(state, 2).length, 3); // call, or play 1–2
  assert.equal(r.viewFor(state, 2).mustCall, false);
  assert.equal(r.viewFor(state, 1).canCall, false);
  r.call(state, 2); // an honest ace: the caller drinks, the skipped seat does not
  assert.deepEqual(state.drunk, [0, 0, 1]);
  // Skipping wraps around and passes over seats that are out.
  const s2 = rig(4, [["ace"], [], ["king"], ["queen"]], { out: [false, false, true, false] });
  r.play(s2, 0, s2.hands[0]);
  assert.equal(s2.turn, 3);
  const s3 = rig(4, [["ace"], ["king"], [], []], { turn: 1 });
  r.play(s3, 1, s3.hands[1]);
  assert.equal(s3.turn, 0);
  assert.equal(r.legalMoves(s3, 0).length, 2);
});

test("auto-call: only when everyone else is empty, the next seat must call", () => {
  const state = rig(3, [["queen", "queen", "king"], ["ace", "ace"], []]);
  r.play(state, 0, state.hands[0]); // seat 0 empties; seat 1 still has cards
  assert.equal(state.turn, 1);
  r.play(state, 1, [state.hands[1][0]]); // nobody else holds a card: seat 2 must call
  assert.equal(state.turn, 2);
  assert.deepEqual(r.legalMoves(state, 2), [{ kind: "call" }]);
  assert.equal(r.viewFor(state, 2).mustCall, true);
  assert.throws(() => r.play(state, 2, ["c0"]), /MUST_CALL/);
  assert.deepEqual(r.chooseMove(state, 2, { persona: "bluffer", randomInt: rnd }), { kind: "call" });
  r.call(state, 2); // an honest ace: the caller drinks
  assert.deepEqual(state.drunk, [0, 0, 1]);
  // Someone else still holds cards: no auto-call, the empty seat is skipped.
  const s2 = rig(3, [["queen", "queen"], ["ace", "ace", "ace"], []], { turn: 1 });
  r.play(s2, 1, s2.hands[1].slice(0, 1));
  assert.equal(s2.turn, 0);
  assert.equal(r.legalMoves(s2, 0).length, 3);
  // With 2 seats the judge holding a card may still play or call.
  const s3 = rig(2, [["queen"], ["ace"]], { turn: 1 });
  r.play(s3, 1, s3.hands[1]);
  assert.equal(r.legalMoves(s3, 0).length, 2);
  const s4 = rig(3, [["queen", "queen"], ["ace"], []], { turn: 1 });
  r.play(s4, 1, s4.hands[1]); // seat 1 empties, seat 2 is empty: seat 0 judges
  assert.equal(s4.turn, 0);
  assert.equal(r.legalMoves(s4, 0).length, 3);
  // A seat out of the game does not count.
  const s6 = rig(3, [["queen"], ["ace", "ace"], []], { turn: 1, out: [false, false, true] });
  r.play(s6, 1, [s6.hands[1][0]]);
  assert.equal(s6.turn, 0);
  r.play(s6, 0, s6.hands[0]); // seat 0 empties; seat 1 still has one card
  assert.equal(s6.turn, 1);
  assert.equal(r.legalMoves(s6, 1).length, 2);
  const s8 = rig(4, [["queen"], ["ace"], [], []], { turn: 0 });
  r.play(s8, 0, s8.hands[0]);
  assert.equal(s8.turn, 1);
  r.play(s8, 1, s8.hands[1]); // all but seat 1 are empty: seat 2 must call
  assert.equal(s8.turn, 2);
  assert.deepEqual(r.legalMoves(s8, 2), [{ kind: "call" }]);
  assert.equal(r.mustCall(s8, 2), true);
});

test("a call names the table card it was judged against", () => {
  const state = rig(2, [["king", "ace"], ["queen"]], { symbol: "king" });
  r.play(state, 0, [state.hands[0][0]]);
  r.call(state, 1);
  const call = state.events.find((e) => e.type === "call");
  assert.equal(call.symbol, "king");
  r.dealRound(state, rnd); // the next deal never rewrites the old call
  assert.equal(r.viewFor(state, null).events.find((e) => e.type === "call").symbol, "king");
});

test("a walk-out is out without a drink, and views say so", () => {
  const state = rig(3, [["ace"], ["king"], ["queen"]], { drunk: [2, 0, 0] });
  r.retire(state, 0);
  const view = r.viewFor(state, null);
  assert.deepEqual(view.out, [true, false, false]);
  assert.deepEqual(view.left, [true, false, false]);
  assert.deepEqual(view.drunk, [2, 0, 0]);
  // Out by the sour glass is not a walk-out.
  const s2 = rig(2, [["king"], ["ace"]], { sourAt: [0, 5] });
  r.play(s2, 0, s2.hands[0]);
  r.call(s2, 1);
  assert.deepEqual(r.viewFor(s2, null).out, [true, false]);
  assert.deepEqual(r.viewFor(s2, null).left, [false, false]);
});

test("final round: fewest drunk wins, then the one not penalised, then the lowest seat", () => {
  // Drunk 1,1,2: seat 1 calls seat 0's honest play → seat 1 drinks (2) → seat 0 alone on 1.
  let state = rig(3, [["ace", "ace"], ["king"], ["queen"]], { drunk: [1, 1, 2] });
  state.finalRound = true;
  r.play(state, 0, [state.hands[0][0]]);
  r.call(state, 1);
  assert.equal(state.phase, "game_over");
  assert.equal(state.winner, 0);
  assert.deepEqual(state.events.at(-1), { seq: state.seq, type: "game_over", winner: 0 });
  assert.equal(r.viewFor(state, null).winner, 0);
  assert.equal(r.viewFor(state, null).lastRound, true);

  // Drunk 0,1,0 → seat 0 calls a lie of seat 2: seat 2 drinks (1) → seat 0 alone on 0.
  state = rig(3, [["ace"], ["ace"], ["king", "queen"]], { drunk: [0, 1, 0], turn: 2 });
  state.finalRound = true;
  r.play(state, 2, [state.hands[2][0]]);
  r.call(state, 0);
  assert.equal(state.winner, 0);

  // Tie after the call between the penalised and another seat: the other one wins.
  // Drunk 0,1: seat 0 drinks to 1 → tie at 1,1 → seat 1 was not penalised → seat 1.
  state = rig(2, [["king"], ["ace"]], { drunk: [0, 1] });
  state.finalRound = true;
  r.play(state, 0, state.hands[0]);
  r.call(state, 1);
  assert.deepEqual(state.drunk, [1, 1]);
  assert.equal(state.winner, 1);

  // Still tied without the penalised one: lowest seat.
  state = rig(4, [["ace"], ["ace"], ["ace"], ["king"]], { drunk: [1, 0, 0, 0], turn: 3 });
  state.finalRound = true;
  r.play(state, 3, state.hands[3]);
  r.call(state, 0); // seat 3 lied → drinks to 1; fewest: seats 1, 2 → seat 1
  assert.equal(state.winner, 1);

  // The sour glass in the last call: that seat is out and cannot win.
  state = rig(3, [["king"], ["ace"], ["ace"]], { drunk: [0, 3, 2], sourAt: [0, 5, 5] });
  state.finalRound = true;
  r.play(state, 0, state.hands[0]);
  r.call(state, 1);
  assert.equal(state.out[0], true);
  assert.equal(state.winner, 2);
});

test("the last seat still in wins; an out seat gets no cards and is skipped", () => {
  const state = rig(3, [["king"], ["ace"], ["ace"]], { sourAt: [0, 5, 5] });
  r.play(state, 0, state.hands[0]);
  r.call(state, 1); // seat 0 lied → sour → out
  assert.deepEqual(state.out, [true, false, false]);
  assert.ok(state.events.some((e) => e.type === "out" && e.seat === 0));
  r.dealRound(state, seeded(3));
  assert.equal(state.turn, 1); // penalised one out → next alive after them
  assert.equal(state.hands[0].length, 0);
  assert.equal(r.viewFor(state, 0).hand.length, 0);
  r.play(state, 1, [state.hands[1][0]]);
  assert.equal(state.turn, 2);
  r.play(state, 2, [state.hands[2][0]]);
  assert.equal(state.turn, 1); // seat 0 is skipped
  assert.throws(() => r.dealRound(state, rnd), /ROUND_RUNNING/);
  // Whoever is penalised now drinks a sour glass: the other one is the last one in.
  state.sourAt[1] = 0;
  state.sourAt[2] = 0;
  r.call(state, 1); // on seat 2's last play
  const winner = state.events.at(-1);
  assert.equal(state.phase, "game_over");
  assert.equal(winner.type, "game_over");
  assert.equal(r.aliveSeats(state).length, 1);
  assert.equal(winner.winner, r.aliveSeats(state)[0]);
});

test("retire: a walk-out is out without drinking, and the last one standing wins", () => {
  const state = r.newGame({ players: 3, randomInt: seeded(9) });
  r.dealRound(state, seeded(9));
  r.retire(state, 0);
  assert.equal(state.out[0], true);
  assert.equal(state.drunk[0], 0);
  assert.deepEqual(state.events.at(-1), { seq: state.seq, type: "out", seat: 0, left: true });
  assert.equal(state.phase, "round_over");
  r.dealRound(state, seeded(9));
  assert.notEqual(state.turn, 0);
  r.retire(state, 1);
  assert.equal(state.phase, "game_over");
  assert.equal(state.winner, 2);
  assert.throws(() => r.dealRound(state, rnd), /GAME_OVER/);
});

test("the event log keeps the last 40 with running seq numbers", () => {
  const state = r.newGame({ players: 2 });
  for (let i = 0; i < 100; i += 1) r.pushEvent(state, { type: "react", seat: 0 });
  assert.equal(state.events.length, 40);
  assert.equal(state.events[0].seq, 61);
  assert.equal(state.events.at(-1).seq, 100);
  // A view copy cannot change the state.
  r.viewFor(state, 0).events[0].seq = -1;
  r.viewFor(state, 0).drunk[0] = 9;
  assert.equal(state.events[0].seq, 61);
  assert.equal(state.drunk[0], 0);
});

test("personas differ: honest bluffs least, sharp catches lies best", () => {
  const stats = Object.fromEntries(r.CHATHAB_PERSONAS.map((p) => [p, { plays: 0, lies: 0, calls: 0, caught: 0 }]));
  for (let g = 0; g < 300; g += 1) {
    const persona = r.CHATHAB_PERSONAS[g % 3];
    const state = playGame(3, [persona, persona, persona], rnd);
    assert.equal(state.phase, "game_over");
  }
  // Measure decisions on fresh rounds (seeded, so the numbers never flake).
  const rng = seeded(2026);
  let liars = 0;
  for (let g = 0; g < 3000; g += 1) {
    const persona = r.CHATHAB_PERSONAS[g % 3];
    const state = r.newGame({ players: 3, randomInt: rng });
    r.dealRound(state, rng);
    const first = r.chooseMove(state, state.turn, { persona: "bluffer", randomInt: rng });
    const liar = first.cardIds.some((id) => !r.matches(r.kindOf(id), state.symbol));
    if (liar) liars += 1;
    r.play(state, state.turn, first.cardIds);
    const move = r.chooseMove(state, state.turn, { persona, randomInt: rng });
    const row = stats[persona];
    if (move.kind === "call") {
      row.calls += 1;
      if (liar) row.caught += 1;
    } else {
      row.plays += 1;
      if (move.cardIds.some((id) => !r.matches(r.kindOf(id), state.symbol))) row.lies += 1;
    }
  }
  const lieRate = (p) => stats[p].lies / Math.max(1, stats[p].plays);
  assert.ok(lieRate("honest") < lieRate("bluffer"), JSON.stringify(stats));
  assert.ok(stats.sharp.calls > stats.bluffer.calls, JSON.stringify(stats));
  // A sharp call hits a liar more often than liars show up at all.
  assert.ok(stats.sharp.caught / Math.max(1, stats.sharp.calls) > liars / 3000, JSON.stringify({ stats, liars }));
});

test("the sharp bot weighs its own tray: a risky tray calls less and bluffs less", () => {
  const rng = seeded(515);
  const tally = { sharp: { calm: 0, risky: 0 }, honest: { calm: 0, risky: 0 } };
  let fewerLies = 0;
  let moreLies = 0;
  for (let g = 0; g < 4000; g += 1) {
    const state = r.newGame({ players: 3, randomInt: rng });
    r.dealRound(state, rng);
    const first = r.chooseMove(state, state.turn, { persona: "bluffer", randomInt: rng });
    r.play(state, state.turn, first.cardIds);
    const seat = state.turn;
    for (const persona of ["sharp", "honest"]) {
      const decide = (drunk) => {
        const s = structuredClone(state);
        s.drunk[seat] = drunk;
        return r.chooseMove(s, seat, { persona, randomInt: seeded(g) });
      };
      const calm = decide(0);
      const risky = decide(5); // the next glass is surely the sour one
      if (calm.kind === "call") tally[persona].calm += 1;
      if (risky.kind === "call") tally[persona].risky += 1;
      // Only a stronger doubt makes a risky tray call.
      if (persona === "sharp" && risky.kind === "call") assert.equal(calm.kind, "call");
      if (persona === "honest") assert.deepEqual(risky, calm, "only the sharp one counts glasses");
    }
    // Leading a round (nothing to judge): the risky sharp bot lies less.
    const lead = r.newGame({ players: 3, randomInt: rng });
    r.dealRound(lead, rng);
    const lies = (drunk) => {
      const s = structuredClone(lead);
      s.drunk[s.turn] = drunk;
      const m = r.chooseMove(s, s.turn, { persona: "sharp", randomInt: seeded(g + 1) });
      return m.cardIds.some((id) => !r.matches(r.kindOf(id), s.symbol));
    };
    if (lies(0)) moreLies += 1;
    if (lies(5)) fewerLies += 1;
  }
  assert.equal(r.sourRisk({ drunk: [0] }, 0), 1 / 6);
  assert.equal(r.sourRisk({ drunk: [5] }, 0), 1);
  assert.ok(tally.sharp.risky < tally.sharp.calm, JSON.stringify(tally));
  assert.equal(tally.honest.risky, tally.honest.calm);
  assert.ok(fewerLies < moreLies, JSON.stringify({ fewerLies, moreLies }));
});

test("claim odds: an impossible claim is 0, an empty claim is 1", () => {
  // Seat 1 holds 6 aces: only the 2 jokers back an ace claim — a 3-card claim is impossible.
  const state = rig(2, [["king", "king", "king", "queen", "queen"], ["ace", "ace", "ace", "ace", "ace"]], { turn: 0 });
  assert.equal(r.claimOdds(state, 1), 1);
  state.hands[1].push(r.CHATHAB_DECK.find((c) => c.kind === "ace" && !state.hands[1].includes(c.id)).id);
  r.play(state, 0, state.hands[0].slice(0, 3));
  assert.equal(r.claimOdds(state, 1), 0);
  for (const persona of r.CHATHAB_PERSONAS) {
    // Even on the last glass, a sure lie is called.
    state.drunk[1] = 5;
    assert.deepEqual(r.chooseMove(state, 1, { persona, randomInt: rnd }), { kind: "call" });
  }
});

test("bots get distinct names, Maslaki looks and kind reactions", () => {
  const bots = pickBots(3, rnd, ["سيف"]);
  assert.equal(bots.length, 3);
  assert.equal(new Set(bots.map((b) => b.name)).size, 3);
  assert.ok(!bots.some((b) => b.name === "سيف"));
  for (const b of bots) {
    assert.ok(r.CHATHAB_PERSONAS.includes(b.look.persona));
    assert.ok(["frame", "hat", "scarf", "person"].every((k) => typeof b.look[k] === "string"));
  }
  assert.equal(pickBots(50, rnd).length, CHATHAB_BOTS.length);
  const state = rig(2, [["king"], ["ace"]]);
  r.play(state, 0, state.hands[0]);
  r.call(state, 1);
  const seats = [{ seat: 0, user_id: 7 }, { seat: 1, user_id: null, look: { persona: "bluffer" } }];
  let said = 0;
  for (let i = 0; i < 200; i += 1) {
    const out = botReaction(state, seats, 0, rnd);
    if (out) {
      said += 1;
      assert.equal(out.seat, 1);
      assert.ok(["laugh", "clap", "thumb"].includes(out.reaction));
    }
  }
  assert.ok(said > 0 && said < 200);
  // A bot that drank a sweet glass may sigh with relief.
  const sweet = rig(2, [["ace"], ["king"]]);
  r.play(sweet, 0, sweet.hands[0]);
  r.call(sweet, 1); // an honest play: the bot (caller) drinks, sweet
  const pools = new Set();
  for (let i = 0; i < 300; i += 1) {
    const out = botReaction(sweet, seats, 0, rnd);
    if (out) pools.add(out.reaction);
  }
  assert.ok([...pools].every((x) => ["say_sorry", "tea", "laugh"].includes(x)), [...pools].join());
});

test("owner rule: playing the last card makes the next seat call «چذّاب!» at once", () => {
  const state = rig(3, [["king"], ["ace", "ace"], ["queen", "queen"]]);
  state.autoCallEmpty = true;
  r.play(state, 0, state.hands[0]); // a lie with the last card
  const call = state.events.findLast((e) => e.type === "call");
  assert.deepEqual({ seat: call.seat, target: call.target, lie: call.lie, auto: call.auto }, { seat: 1, target: 0, lie: true, auto: true });
  assert.deepEqual(state.drunk, [1, 0, 0]);
  assert.equal(state.phase, "round_over");
  // An honest last card: the auto-caller drinks.
  const honest = rig(2, [["ace", "joker"], ["queen"]]);
  honest.autoCallEmpty = true;
  r.play(honest, 0, honest.hands[0]);
  assert.deepEqual(honest.drunk, [0, 1]);
  // A new table has the rule on; a running table saved before it (no flag) too.
  assert.notEqual(r.newGame({ players: 2 }).autoCallEmpty, false);
});
