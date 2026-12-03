/**
 * Purpose:
 * Pure «چاي وچذب» rules (family bluffing card game, the classic liar's deck with
 * tea instead of a revolver). No DB, no clock; every random choice goes through
 * an injected randomInt(n). docs/chathab_spec.md, section "v2".
 *
 * Rules implemented:
 * - 2–4 seats. Deck of 20: ace ×6, king ×6, queen ×6, joker ×2 (wild = any).
 *   Card ids c0..c19 keep their kind.
 * - A round deals 5 cards to every seat still in and picks the table card
 *   (ace|king|queen). The penalised player of the last round opens (or the
 *   next seat still in); the first round opens at a random seat.
 * - The turn holder puts 1–3 cards face down, claiming they are all the table
 *   card, or calls «چذّاب!» on the previous play. Seats with no cards are
 *   skipped. Playing one's last card triggers an automatic call by the next
 *   seat holding cards (owner rule, 2026-11-28).
 * - A call reveals the last play: any card that is neither the table card nor a
 *   joker is a lie and the player is penalised; otherwise the caller is.
 * - Penalty = «صينية الاستكانات»: every seat has its own tray of 6 glasses and
 *   exactly one is «الحامض». Its place (`sourAt`) is drawn per seat at game
 *   start and NEVER leaves the server (not in any view or event). A penalty
 *   drinks the next glass: the sour one = out, else «حلو» and stay in. So the
 *   chance is 1/6, 1/5 … 1/1. The round ends after every call.
 * - One seat left = game over. On a timed table (`finalRound`) the next call
 *   ends the game: fewest glasses drunk wins, then whoever was not penalised in
 *   that call, then the lowest seat.
 */

export const CHATHAB_SYMBOLS = Object.freeze(["ace", "king", "queen"]);
export const CHATHAB_WILD = "joker";
export const MAX_PLAY = 3;
export const HAND_SIZE = 5;
/** Glasses on every tray; exactly one of them is sour. */
export const GLASSES = 6;
const MAX_EVENTS = 40;

/** Kind of every card id, fixed by deck order: c0..c5 ace … c18,c19 joker. */
export const CHATHAB_DECK = Object.freeze(
  [...CHATHAB_SYMBOLS.flatMap((kind) => Array(6).fill(kind)), CHATHAB_WILD, CHATHAB_WILD].map(
    (kind, i) => Object.freeze({ id: `c${i}`, kind })
  )
);
const KIND = new Map(CHATHAB_DECK.map((c) => [c.id, c.kind]));
export const kindOf = (id) => KIND.get(id) ?? null;
/** True when [kind] honestly backs a claim of [symbol]. */
export const matches = (kind, symbol) => kind === symbol || kind === CHATHAB_WILD;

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

/** Where the sour glass sits on each tray: uniform, independent per seat. */
const drawTrays = (players, randomInt) => Array.from({ length: players }, () => randomInt(GLASSES));

/**
 * A new table. With [randomInt] the trays are drawn now, else at the first
 * deal (a lobby's placeholder state has none).
 */
export function newGame({ players, randomInt = null } = {}) {
  if (!Number.isInteger(players) || players < 2 || players > 4) throw new Error("CHATHAB_PLAYERS_INVALID");
  return {
    players,
    drunk: Array(players).fill(0), // glasses emptied per seat (the sour one too)
    out: Array(players).fill(false),
    left: Array(players).fill(false), // out by walking out (no drink), shown as such
    // SECRET: the sour glass's index per tray. Server only: never in a view or an event.
    sourAt: randomInt ? drawTrays(players, randomInt) : null,
    hands: Array.from({ length: players }, () => []),
    round: 0,
    symbol: null,
    turn: null,
    pile: [], // [{ seat, ids }] face down, this round only
    lastPlay: null, // { seat, ids } waiting to be judged
    loser: null, // who was penalised last, opens the next round
    phase: "waiting", // waiting | playing | round_over | game_over
    finalRound: false,
    winner: null,
    seq: 0,
    events: [],
  };
}

export const isAlive = (state, seat) => seat != null && seat >= 0 && seat < state.players && !state.out[seat];
export const aliveSeats = (state) => state.out.flatMap((o, s) => (o ? [] : [s]));

/** The next alive seat after [seat] (never [seat] itself unless it is alone). */
export function nextAlive(state, seat) {
  for (let i = 1; i <= state.players; i += 1) {
    const s = (seat + i) % state.players;
    if (isAlive(state, s)) return s;
  }
  return seat;
}

export function dealRound(state, randomInt) {
  if (state.phase === "game_over") fail("CHATHAB_GAME_OVER");
  if (state.phase === "playing") fail("CHATHAB_ROUND_RUNNING");
  // Game start: every tray gets its sour glass.
  if (!Array.isArray(state.sourAt)) state.sourAt = drawTrays(state.players, randomInt);
  const alive = aliveSeats(state);
  const deck = shuffled(CHATHAB_DECK.map((c) => c.id), randomInt);
  state.round += 1;
  state.hands = state.out.map(() => []);
  alive.forEach((s, i) => {
    state.hands[s] = deck.slice(i * HAND_SIZE, i * HAND_SIZE + HAND_SIZE);
  });
  state.symbol = CHATHAB_SYMBOLS[randomInt(CHATHAB_SYMBOLS.length)];
  state.pile = [];
  state.lastPlay = null;
  if (state.loser == null) state.turn = alive[randomInt(alive.length)];
  else state.turn = isAlive(state, state.loser) ? state.loser : nextAlive(state, state.loser);
  state.phase = "playing";
  pushEvent(state, { type: "deal", round: state.round, symbol: state.symbol, opener: state.turn });
  return state;
}

function fail(code) {
  const error = new Error(code);
  error.chathab = true;
  throw error;
}

function assertTurn(state, seat) {
  if (state.phase !== "playing") fail("CHATHAB_NOT_PLAYING");
  if (state.turn !== seat) fail("CHATHAB_NOT_YOUR_TURN");
}

/** A pending claim [seat] may judge. */
const canJudge = (state, seat) => state.lastPlay != null && state.lastPlay.seat !== seat;

/** Calling is the only move: every alive seat but the last player is empty (auto-call). */
export function mustCall(state, seat) {
  if (!canJudge(state, seat)) return false;
  return aliveSeats(state).every((s) => s === state.lastPlay.seat || !state.hands[s].length);
}

/**
 * Who judges a play by [seat]: the next alive seat still holding cards (empty
 * seats are skipped). Nobody else holds any: the next alive seat, which must call.
 */
function nextJudge(state, seat) {
  for (let i = 1; i < state.players; i += 1) {
    const s = (seat + i) % state.players;
    if (isAlive(state, s) && state.hands[s].length) return s;
  }
  return nextAlive(state, seat);
}

/**
 * Legal moves of [seat] right now: `{kind:"call"}` and/or one `{kind:"play", size}`
 * per allowed number of cards (any of the held cards may be chosen).
 */
export function legalMoves(state, seat) {
  if (state.phase !== "playing" || state.turn !== seat || seat == null) return [];
  const moves = canJudge(state, seat) ? [{ kind: "call" }] : [];
  if (mustCall(state, seat)) return moves;
  const max = Math.min(MAX_PLAY, state.hands[seat].length);
  for (let size = 1; size <= max; size += 1) moves.push({ kind: "play", size });
  return moves;
}

export function play(state, seat, cardIds) {
  assertTurn(state, seat);
  if (mustCall(state, seat)) fail("CHATHAB_MUST_CALL");
  const ids = Array.isArray(cardIds) ? cardIds : [];
  if (ids.length < 1 || ids.length > MAX_PLAY) fail("CHATHAB_PLAY_SIZE");
  if (new Set(ids).size !== ids.length) fail("CHATHAB_CARD_TWICE");
  const hand = state.hands[seat];
  if (!ids.every((id) => hand.includes(id))) fail("CHATHAB_CARD_NOT_HELD");
  state.hands[seat] = hand.filter((id) => !ids.includes(id));
  state.pile.push({ seat, ids: [...ids] });
  state.lastPlay = { seat, ids: [...ids] };
  pushEvent(state, { type: "play", seat, count: ids.length, left: state.hands[seat].length });
  // Empty hands are skipped; when all others are empty the next seat must call.
  state.turn = nextJudge(state, seat);
  // Owner rule: a player who plays their last card is called at once — the
  // next seat shouts «چذّاب!» automatically (nothing is left to bluff with).
  if (state.autoCallEmpty !== false && !state.hands[seat].length && state.turn !== seat) return call(state, state.turn, { auto: true });
  return state;
}

export function call(state, seat, { auto = false } = {}) {
  assertTurn(state, seat);
  if (!canJudge(state, seat)) fail("CHATHAB_NOTHING_TO_CALL");
  const target = state.lastPlay.seat;
  const cards = state.lastPlay.ids.map(kindOf);
  const lie = cards.some((kind) => !matches(kind, state.symbol));
  const drinker = lie ? target : seat;
  // symbol: the table card of THIS round (a late client may already see the next deal).
  pushEvent(state, { type: "call", seat, target, cards, lie, drinker, symbol: state.symbol, ...(auto ? { auto: true } : {}) });
  drink(state, drinker);
  state.loser = drinker;
  state.lastPlay = null;
  state.turn = null;
  const alive = aliveSeats(state);
  if (alive.length <= 1) return endGame(state, alive[0] ?? drinker);
  if (state.finalRound === true) {
    const least = Math.min(...alive.map((s) => state.drunk[s]));
    let tied = alive.filter((s) => state.drunk[s] === least);
    if (tied.length > 1 && tied.some((s) => s !== drinker)) tied = tied.filter((s) => s !== drinker);
    return endGame(state, Math.min(...tied));
  }
  state.phase = "round_over";
  return state;
}

/**
 * The penalty: [seat] drinks the next glass of its own tray. The sour one puts
 * it out. The event tells only what happened, never where the sour glass is.
 */
export function drink(state, seat) {
  const glass = state.drunk[seat];
  const sour = glass >= GLASSES - 1 || state.sourAt?.[seat] === glass;
  state.drunk[seat] = glass + 1;
  pushEvent(state, { type: "drink", seat, drunk: state.drunk[seat], sour });
  if (sour) {
    state.out[seat] = true;
    state.hands[seat] = [];
    pushEvent(state, { type: "out", seat });
  }
  return sour;
}

/**
 * A seat leaves for good (a tournament walk-out): out without drinking. A running round is
 * dropped without a drink and dealt again; one seat left wins.
 */
export function retire(state, seat) {
  if (state.phase === "game_over" || !isAlive(state, seat)) return state;
  state.out[seat] = true;
  state.hands[seat] = [];
  state.left = state.out.map((_, s) => s === seat || state.left?.[s] === true);
  pushEvent(state, { type: "out", seat, left: true });
  const alive = aliveSeats(state);
  if (alive.length <= 1) return endGame(state, alive[0] ?? seat);
  if (state.phase === "playing") {
    state.loser = seat; // the next alive seat after them opens
    state.lastPlay = null;
    state.turn = null;
    state.phase = "round_over";
  }
  return state;
}

function endGame(state, winner) {
  state.winner = winner;
  state.turn = null;
  state.lastPlay = null;
  state.phase = "game_over";
  pushEvent(state, { type: "game_over", winner });
  return state;
}

/**
 * What one seat may know (null = a watcher): never other hands, face-down kinds
 * or where any sour glass is (`sourAt` is not copied, not even the own tray).
 */
export function viewFor(state, seat) {
  const mine = seat != null && state.hands[seat] ? state.hands[seat] : [];
  const playing = state.phase === "playing";
  return {
    phase: state.phase,
    round: state.round,
    symbol: state.symbol,
    turn: state.turn,
    drunk: [...state.drunk],
    out: [...state.out],
    left: state.out.map((_, s) => state.left?.[s] === true),
    glasses: GLASSES,
    counts: state.hands.map((h) => h.length),
    pile: state.pile.reduce((sum, p) => sum + p.ids.length, 0),
    lastPlay: state.lastPlay ? { seat: state.lastPlay.seat, count: state.lastPlay.ids.length } : null,
    canCall: playing && seat != null && state.turn === seat && canJudge(state, seat),
    mustCall: playing && seat != null && state.turn === seat && mustCall(state, seat),
    hand: mine.map((id) => ({ id, kind: kindOf(id) })),
    seq: state.seq,
    events: state.events.map((e) => ({ ...e, ...(e.cards ? { cards: [...e.cards] } : {}) })),
    lastRound: state.finalRound === true,
    winner: state.winner ?? null,
  };
}

const PERSONAS = Object.freeze({
  // [lie chance when holding good cards, call threshold, random call chance,
  //  how much its own sour risk makes it careful (0 = not at all)]
  honest: { lie: 0.05, threshold: 0.12, whim: 0.04, care: 0 },
  bluffer: { lie: 0.55, threshold: 0.03, whim: 0.06, care: 0 },
  sharp: { lie: 0.18, threshold: 0.35, whim: 0, care: 0.6 },
});
export const CHATHAB_PERSONAS = Object.freeze(Object.keys(PERSONAS));

const chance = (randomInt, p) => randomInt(1000) < Math.round(p * 1000);

/** P(at least [k] good cards in [n] drawn from [total] cards of which [good] are good). */
function atLeast(k, n, total, good) {
  if (k <= 0) return 1;
  if (good < k || n < k || total <= 0) return 0;
  const comb = (a, b) => {
    if (b < 0 || b > a) return 0;
    let r = 1;
    for (let i = 1; i <= b; i += 1) r = (r * (a - b + i)) / i;
    return r;
  };
  let p = 0;
  for (let x = k; x <= Math.min(n, good); x += 1) p += comb(good, x) * comb(total - good, n - x);
  return p / comb(total, n);
}

/**
 * How likely the pending claim is true, from what [seat] can see: its own hand,
 * its own face-down cards this round and the public counts.
 */
export function claimOdds(state, seat) {
  const view = viewFor(state, seat);
  if (!view.lastPlay) return 1;
  const own = [...state.hands[seat], ...state.pile.filter((p) => p.seat === seat).flatMap((p) => p.ids)];
  const unknown = CHATHAB_DECK.length - own.length;
  let good = 8 - own.filter((id) => matches(kindOf(id), view.symbol)).length;
  // Earlier accepted claims by others probably used up some good cards too.
  const othersEarlier = view.pile - view.lastPlay.count - state.pile.filter((p) => p.seat === seat).reduce((n, p) => n + p.ids.length, 0);
  good = Math.max(0, good - Math.floor(Math.max(0, othersEarlier) / 2));
  const k = view.lastPlay.count;
  // The claimer chose from a hand of (what is left + what was played).
  const held = Math.min(unknown, view.counts[view.lastPlay.seat] + k);
  return atLeast(k, held, unknown, good);
}

/**
 * The chance [seat]'s next glass is the sour one, from public facts only (its
 * glasses drunk): 1/6, 1/5 … 1/1. Never reads `sourAt`.
 */
export const sourRisk = (state, seat) => 1 / Math.max(1, GLASSES - state.drunk[seat]);

/**
 * One bot decision: `{kind:"call"}` or `{kind:"play", cardIds}`. Uses only what
 * [seat] can see; deterministic for a given randomInt.
 */
export function chooseMove(state, seat, { persona = "sharp", randomInt } = {}) {
  const rnd = randomInt ?? ((n) => Math.floor(Math.random() * n));
  const moves = legalMoves(state, seat);
  if (!moves.length) return null;
  const canCallNow = moves.some((m) => m.kind === "call");
  if (!moves.some((m) => m.kind === "play")) return { kind: "call" };
  const style = PERSONAS[persona] ?? PERSONAS.sharp;
  const view = viewFor(state, seat);
  const good = view.hand.filter((c) => matches(c.kind, view.symbol));
  const bad = view.hand.filter((c) => !matches(c.kind, view.symbol));
  // A wrong call or a caught lie costs a glass: with a risky tray the sharp one
  // calls only on stronger doubt and bluffs less (1/6 → ×0.9 … last glass → ×0.4).
  const careful = 1 - style.care * sourRisk(state, seat);
  if (canCallNow) {
    const odds = claimOdds(state, seat);
    // With nothing honest to play, a doubtful claim is worth a call.
    const threshold = careful * (good.length ? style.threshold : Math.max(style.threshold, persona === "bluffer" ? 0.2 : 0.5));
    if (odds <= 0 || odds < threshold || chance(rnd, style.whim)) return { kind: "call" };
  }
  // Wild cards are kept for last; the true symbol goes first.
  good.sort((a, b) => (a.kind === CHATHAB_WILD) - (b.kind === CHATHAB_WILD));
  let pick = [];
  if (good.length) {
    const most = Math.min(MAX_PLAY, good.length);
    const size = persona === "honest" ? 1 + rnd(most) : persona === "bluffer" ? most : Math.max(1, most - rnd(2));
    pick = good.slice(0, size);
    if (bad.length && pick.length < MAX_PLAY && chance(rnd, style.lie * careful)) {
      pick.push(bad[rnd(bad.length)]);
    }
  } else {
    // Forced to bluff: honest and sharp keep it small, the bluffer goes big.
    const size = persona === "bluffer" ? 1 + rnd(Math.min(MAX_PLAY, bad.length)) : 1;
    pick = shuffled(bad, rnd).slice(0, size);
  }
  return { kind: "play", cardIds: pick.map((c) => c.id) };
}
