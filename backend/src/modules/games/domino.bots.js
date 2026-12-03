/**
 * Bot characters. `persona` is how it plays (see chooseMove), `person` is the
 * avatar at the table; the strength is always the room's bot level.
 */
const BOTS = Object.freeze([
  { name: "حجي كريم", person: "haji", persona: "haji" },
  { name: "أم حسين", person: "khala", persona: "haji" },
  { name: "سيف", person: "shab", persona: "fast" },
  { name: "أبو علي", person: "usta", persona: "fast" },
  { name: "كابتن رعد", person: "captain", persona: "fast" },
  { name: "عمو جاسم", person: "ustath", persona: "fox" },
  { name: "دكتورة هدى", person: "doctora", persona: "fox" },
  { name: "حيدر", person: "singer", persona: "joker" },
  { name: "أم زينب", person: "khala", persona: "joker" },
  { name: "نور", person: "noor", persona: "fox" },
  { name: "علي", person: "ali", persona: "fast" },
  { name: "زهراء", person: "zahraa", persona: "haji" },
  { name: "يوسف", person: "yousif", persona: "joker" },
]);

/** Up to [n] different characters, avoiding names already seated. */
export function pickBots(n, randomInt, used = []) {
  const free = BOTS.filter((b) => !used.includes(b.name));
  const out = [];
  while (out.length < n && free.length) {
    const [bot] = free.splice(randomInt(free.length), 1);
    out.push({
      name: bot.name,
      look: {
        hand: ["bare", "tan", "watch"][randomInt(3)],
        sleeve: ["navy", "white", "brown", "stripe"][randomInt(4)],
        back: ["plain", "lines", "star"][randomInt(3)],
        finish: ["confetti", "spark"][randomInt(2)],
        person: bot.person,
        persona: bot.persona,
      },
    });
  }
  return out;
}

const SAY = {
  out: ["say_king", "slam", "clap"],
  pass: ["tea", "point", "say_quick"],
  draw: ["say_luck", "say_wait", "say_sorry"],
  win: ["clap", "thumb", "say_good"],
};
const LONG_DRAW = 3;

/** One reaction to what has happened since [fromSeq], or (mostly) null. */
export function botReaction(state, seats, sideOf, fromSeq, randomInt) {
  const bots = seats.filter((s) => !s.user_id);
  const moments = [];
  for (const e of state.events) {
    if (e.seq <= fromSeq) continue;
    if (e.type === "pass") {
      for (const b of bots) {
        if (sideOf(b.seat) !== sideOf(e.seat)) moments.push({ bot: b, pool: SAY.pass });
      }
    } else if (e.type === "draw") {
      const bot = bots.find((b) => b.seat === e.seat);
      let run = 0;
      for (const x of state.events) {
        if (x.seq > e.seq || x.type === "react") continue;
        run = x.type === "draw" && x.seat === e.seat ? run + 1 : 0;
      }
      if (bot && run === LONG_DRAW) moments.push({ bot, pool: SAY.draw });
    } else if (e.type === "round_end" && e.side != null) {
      for (const b of bots) {
        if (e.reason === "domino" && b.seat === e.seat) moments.push({ bot: b, pool: SAY.out });
        else if (sideOf(b.seat) === e.side) moments.push({ bot: b, pool: SAY.win });
      }
    }
  }
  if (!moments.length) return null;
  const { bot, pool } = moments[randomInt(moments.length)];
  // The joker talks more.
  if (randomInt(bot.look?.persona === "joker" ? 4 : 6) !== 0) return null;
  return { seat: bot.seat, reaction: pool[randomInt(pool.length)] };
}
