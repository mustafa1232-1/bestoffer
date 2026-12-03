/**
 * Purpose:
 * Pure domino rules (double-six set, 28 tiles). No DB, no clock.
 *
 * House rules implemented:
 * - duel (2) and trio (3): 7 tiles each, the rest is the boneyard. A player who
 *   cannot play must draw until they can; an empty boneyard means "pass".
 *   With `noDraw` the boneyard stays face down and they simply pass.
 * - pairs (4): all 28 tiles dealt, no drawing. Seats 0+2 play against 1+3.
 * - quad (4): all 28 tiles dealt, no drawing, each player for themselves.
 * - First round: the highest double must open (6-6 if anyone holds it); with no
 *   double in any hand, the heaviest tile. Later rounds: the winner opens freely.
 * - Round ends when a hand is empty, or everyone passes in a row (locked).
 *   Locked: the lowest hand (or team) total wins; a tie scores nothing and the
 *   same opener starts again.
 * - The winner scores every pip left in the opponents' hands.
 * - First side to the target (101 by default) wins the game.
 */

export const DOMINO_MODES = Object.freeze({ duel: 2, trio: 3, pairs: 4, quad: 4 });
export const DOMINO_TARGETS = Object.freeze([51, 101, 151]);
const MAX_EVENTS = 60;

export function fullSet() {
  const tiles = [];
  for (let a = 0; a <= 6; a += 1) for (let b = a; b <= 6; b += 1) tiles.push([a, b]);
  return tiles;
}

export const sameTile = (x, y) =>
  (x[0] === y[0] && x[1] === y[1]) || (x[0] === y[1] && x[1] === y[0]);
export const pips = (tile) => tile[0] + tile[1];
export const handPips = (hand) => hand.reduce((sum, tile) => sum + pips(tile), 0);
const isDouble = (tile) => tile[0] === tile[1];

export function sideOf(mode, seat) {
  return mode === "pairs" ? seat % 2 : seat;
}
export function sideCount(mode) {
  return mode === "pairs" ? 2 : DOMINO_MODES[mode];
}

function shuffled(list, randomInt) {
  const out = [...list];
  for (let i = out.length - 1; i > 0; i -= 1) {
    const j = randomInt(i + 1);
    [out[i], out[j]] = [out[j], out[i]];
  }
  return out;
}

export function pushEvent(state, event) {
  state.seq += 1;
  state.events.push({ seq: state.seq, ...event });
  if (state.events.length > MAX_EVENTS) {
    state.events.splice(0, state.events.length - MAX_EVENTS);
  }
}

export function newGame({ mode, target = 101, noDraw = false }) {
  if (!DOMINO_MODES[mode]) throw new Error("DOMINO_MODE_INVALID");
  return {
    mode,
    target,
    noDraw,
    round: 0,
    scores: Array(sideCount(mode)).fill(0),
    roundWins: Array(sideCount(mode)).fill(0),
    hands: [],
    boneyard: [],
    chain: [],
    ends: null,
    turn: null,
    mustOpen: null,
    nextOpener: null,
    passes: 0,
    phase: "waiting", // waiting | playing | round_over | game_over
    result: null,
    seq: 0,
    events: [],
  };
}

export function dealRound(state, randomInt) {
  const players = DOMINO_MODES[state.mode];
  const deck = shuffled(fullSet(), randomInt);
  state.round += 1;
  state.hands = Array.from({ length: players }, (_, i) => deck.slice(i * 7, i * 7 + 7));
  state.boneyard = deck.slice(players * 7);
  state.chain = [];
  state.ends = null;
  state.passes = 0;
  state.result = null;
  state.phase = "playing";
  if (state.nextOpener == null) {
    const opening = openingTile(state.hands);
    state.turn = opening.seat;
    state.mustOpen = opening.tile;
  } else {
    state.turn = state.nextOpener;
    state.mustOpen = null;
  }
  state.opener = state.turn;
  pushEvent(state, { type: "deal", round: state.round, opener: state.turn });
  return state;
}

export function openingTile(hands) {
  let best = null;
  const better = (tile, seat) => {
    const score = (isDouble(tile) ? 100 + tile[0] : pips(tile) + Math.max(...tile) / 10);
    if (!best || score > best.score) best = { score, seat, tile };
  };
  hands.forEach((hand, seat) => hand.forEach((tile) => better(tile, seat)));
  return best;
}

/** Ends where [tile] may be played: "left", "right", or "start". */
export function legalEnds(state, tile) {
  if (!state.chain.length) {
    return !state.mustOpen || sameTile(state.mustOpen, tile) ? ["start"] : [];
  }
  const [left, right] = state.ends;
  const out = [];
  if (tile.includes(left)) out.push("left");
  if (tile.includes(right)) out.push("right");
  return out;
}

export function legalMoves(state, seat) {
  return state.hands[seat].flatMap((tile) =>
    legalEnds(state, tile).map((end) => ({ tile, end }))
  );
}

function fail(code) {
  const error = new Error(code);
  error.domino = true;
  throw error;
}

function assertTurn(state, seat) {
  if (state.phase !== "playing") fail("DOMINO_NOT_PLAYING");
  if (state.turn !== seat) fail("DOMINO_NOT_YOUR_TURN");
}

function advance(state) {
  state.turn = (state.turn + 1) % state.hands.length;
}

export function play(state, seat, tile, end) {
  assertTurn(state, seat);
  const index = state.hands[seat].findIndex((held) => sameTile(held, tile));
  if (index < 0) fail("DOMINO_TILE_NOT_HELD");
  const ends = legalEnds(state, tile);
  const chosen = state.chain.length ? end : "start";
  if (!ends.includes(chosen)) fail("DOMINO_MOVE_ILLEGAL");
  const held = state.hands[seat][index];
  state.hands[seat].splice(index, 1);
  let placed;
  if (chosen === "start") {
    placed = [...held];
    state.chain.push({ t: placed, s: seat });
    state.ends = [placed[0], placed[1]];
    state.startIndex = 0;
  } else if (chosen === "left") {
    placed = held[1] === state.ends[0] ? [held[0], held[1]] : [held[1], held[0]];
    state.chain.unshift({ t: placed, s: seat });
    state.ends[0] = placed[0];
    state.startIndex += 1;
  } else {
    placed = held[0] === state.ends[1] ? [held[0], held[1]] : [held[1], held[0]];
    state.chain.push({ t: placed, s: seat });
    state.ends[1] = placed[1];
  }
  state.mustOpen = null;
  state.passes = 0;
  if (isDouble(held)) tally(state, seat, "doubles");
  pushEvent(state, { type: "play", seat, tile: placed, end: chosen, left: state.hands[seat].length });
  if (!state.hands[seat].length) return endRound(state, { reason: "domino", seat });
  advance(state);
  return state;
}

export function draw(state, seat) {
  assertTurn(state, seat);
  if (legalMoves(state, seat).length) fail("DOMINO_CAN_PLAY");
  if (!state.boneyard.length || state.noDraw) fail("DOMINO_BONEYARD_EMPTY");
  const tile = state.boneyard.pop();
  state.hands[seat].push(tile);
  pushEvent(state, { type: "draw", seat, left: state.hands[seat].length, boneyard: state.boneyard.length });
  return tile;
}

export function pass(state, seat) {
  assertTurn(state, seat);
  if (legalMoves(state, seat).length) fail("DOMINO_CAN_PLAY");
  if (state.boneyard.length && !state.noDraw) fail("DOMINO_MUST_DRAW");
  state.passes += 1;
  pushEvent(state, { type: "pass", seat });
  if (state.passes >= state.hands.length) return endRound(state, { reason: "locked" });
  advance(state);
  return state;
}

/** Counts for daily tasks and achievements; never part of a view. */
function tally(state, seat, what) {
  const row = ((state.tally ??= {})[seat] ??= {});
  row[what] = (row[what] || 0) + 1;
}

function endRound(state, { reason, seat = null }) {
  const totals = state.hands.map(handPips);
  const sides = sideCount(state.mode);
  const bySide = Array(sides).fill(0);
  totals.forEach((value, s) => {
    bySide[sideOf(state.mode, s)] += value;
  });
  let side = null;
  let winnerSeat = seat;
  if (reason === "domino") {
    side = sideOf(state.mode, seat);
  } else {
    const low = Math.min(...bySide);
    const lowest = bySide.flatMap((v, i) => (v === low ? [i] : []));
    if (lowest.length === 1) {
      side = lowest[0];
      // Within a team, the lighter hand opens next.
      winnerSeat = totals
        .map((value, s) => ({ value, s }))
        .filter((x) => sideOf(state.mode, x.s) === side)
        .sort((a, b) => a.value - b.value || a.s - b.s)[0].s;
    }
  }
  const points = side == null ? 0 : bySide.reduce((sum, v, i) => (i === side ? sum : sum + v), 0);
  if (side != null) {
    state.scores[side] += points;
    state.roundWins[side] += 1;
    state.nextOpener = winnerSeat;
    if (reason === "domino") tally(state, seat, "outs");
    else {
      state.hands.forEach((_, s) => {
        if (sideOf(state.mode, s) === side) tally(state, s, "locks");
      });
    }
  } else {
    state.nextOpener = state.opener;
  }
  state.result = { reason, seat: winnerSeat, side, points, totals, bySide };
  state.turn = null;
  // Out of time (a timed tournament match): the next round that leaves one
  // side ahead ends the game for the side ahead.
  const top = Math.max(...state.scores);
  const ahead = state.scores.filter((v) => v === top).length === 1 ? state.scores.indexOf(top) : null;
  const over = side != null && (state.scores[side] >= state.target || (state.finalRound === true && ahead != null));
  if (over) state.winner = state.scores[side] >= state.target ? side : ahead;
  state.phase = over ? "game_over" : "round_over";
  pushEvent(state, {
    type: "round_end", reason, seat: winnerSeat, side, points, totals,
    hands: state.hands.map((h) => h.map((t) => [...t])), scores: [...state.scores], over,
    winner: over ? state.winner : null,
  });
  return state;
}

/**
 * One bot decision. Uses only what that seat can see: its hand, the table and
 * the public passes. `level` 1 plays any legal tile, 3 plays to win; a
 * `persona` only re-weighs the legal moves.
 */
export function chooseMove(state, seat, { level = 2, persona = null, random = Math.random } = {}) {
  const moves = legalMoves(state, seat);
  if (!moves.length) return state.boneyard.length && !state.noDraw ? { kind: "draw" } : { kind: "pass" };
  if (level <= 1 && !persona) return { kind: "play", ...moves[Math.floor(random() * moves.length)] };
  const short = persona === "fox" ? shortNumbers(state) : null;
  const hand = state.hands[seat];
  const onTable = Array(7).fill(0);
  state.chain.forEach(({ t }) => t.forEach((n) => { onTable[n] += 1; }));
  const scored = moves.map((move) => {
    const rest = hand.filter((t) => !sameTile(t, move.tile));
    const ends = endsAfter(state, move);
    const follow = rest.filter((t) => t.includes(ends[0]) || t.includes(ends[1])).length;
    const taste = personaTaste(state, seat, persona, { tile: move.tile, ends, rest, follow, short });
    if (level <= 1) return { move, score: taste * 0.5 + random() * 12 };
    let score = pips(move.tile) * 1.1 + follow * 2.4 + taste;
    if (isDouble(move.tile)) score += 3.5 + move.tile[0] * 0.3;
    if (level >= 3) {
      // Prefer ends the others are running out of and we still hold.
      ends.forEach((n) => {
        const held = rest.filter((t) => t.includes(n)).length;
        score += (onTable[n] + held >= 6 ? 2.5 : 0) + held * 0.7;
      });
    }
    return { move, score: score + random() * (level >= 3 ? 0.4 : 2.5) };
  });
  scored.sort((a, b) => b.score - a.score);
  return { kind: "play", ...scored[0].move };
}

function personaTaste(state, seat, persona, { tile, ends, rest, follow, short }) {
  switch (persona) {
    case "haji": // keeps a way out and a varied hand
      return follow * 1.6 + new Set(rest.flat()).size * 0.6 - pips(tile) * 0.4;
    case "fast":
      return pips(tile) * 2;
    case "joker":
      return isDouble(tile) ? 8 : 0;
    case "fox": {
      let taste = 0;
      const next = (seat + 1) % state.hands.length;
      for (const [other, numbers] of Object.entries(short)) {
        const s = Number(other);
        if (s === seat) continue;
        const friend = sideOf(state.mode, s) === sideOf(state.mode, seat);
        for (const n of new Set(ends)) {
          if (numbers.has(n)) taste += friend ? -2 : s === next ? 5 : 3;
        }
      }
      return taste;
    }
    default:
      return 0;
  }
}

/**
 * Numbers each seat has shown it lacks this round, from the public events only.
 * A draw brings unknown tiles, so it replaces what was known before.
 */
export function shortNumbers(state) {
  const short = {};
  let ends = [null, null];
  for (const e of state.events) {
    if (e.type === "deal") {
      ends = [null, null];
      for (const s of Object.keys(short)) delete short[s];
    } else if (e.type === "play") {
      if (e.end === "start") ends = [...e.tile];
      else if (e.end === "left") ends[0] = e.tile[0];
      else ends[1] = e.tile[1];
    } else if (e.type === "draw" || e.type === "pass") {
      const known = ends.filter((n) => n != null);
      short[e.seat] = new Set(e.type === "draw" ? known : [...(short[e.seat] || []), ...known]);
    }
  }
  return short;
}

function endsAfter(state, { tile, end }) {
  if (end === "start") return [tile[0], tile[1]];
  const [left, right] = state.ends;
  if (end === "left") return [tile[0] === left ? tile[1] : tile[0], right];
  return [left, tile[0] === right ? tile[1] : tile[0]];
}

/** What one seat may know. Other hands are counts until the round is over. */
export function viewFor(state, seat) {
  const playing = state.phase === "playing";
  return {
    mode: state.mode,
    target: state.target,
    noDraw: Boolean(state.noDraw),
    // Time is up: whoever leads after this round wins.
    lastRound: state.finalRound === true,
    // Who won the game, which on time is not always who won its last round.
    winner: state.winner ?? null,
    round: state.round,
    phase: state.phase,
    scores: state.scores,
    chain: state.chain.map(({ t, s }) => ({ t, s })),
    startIndex: state.startIndex ?? 0,
    ends: state.ends,
    turn: state.turn,
    boneyard: state.boneyard.length,
    counts: state.hands.map((h) => h.length),
    hand: seat == null ? [] : state.hands[seat] ?? [],
    moves: playing && seat != null && state.turn === seat ? legalMoves(state, seat) : [],
    mustOpen: playing && state.turn === seat ? state.mustOpen : null,
    result: state.result,
    hands: playing || state.phase === "waiting" ? null : state.hands,
    seq: state.seq,
    events: state.events,
  };
}
