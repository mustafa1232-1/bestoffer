/**
 * «چاي وچذب» bot characters. `person` is the portrait
 * (assets/games/domino/p_<person>.webp); the look adds Maslaki cosmetics.
 * `persona` is how it plays (chooseMove in chathab.logic.js), drawn afresh
 * for every chair so a name never gives it away; it stays on the server
 * (present() shows only the look's cosmetics). The sharp persona also weighs
 * its own tray (glasses drunk, never where the sour one is).
 */
import { CHATHAB_PERSONAS } from "./chathab.logic.js";

const BOTS = Object.freeze([
  { name: "حجي كريم", person: "haji" },
  { name: "أم حسين", person: "khala" },
  { name: "الشيخ مهدي", person: "sheikh" },
  { name: "سيف", person: "shab" },
  { name: "حيدر", person: "singer" },
  { name: "باشا عباس", person: "pasha" },
  { name: "عمو جاسم", person: "ustath" },
  { name: "دكتورة هدى", person: "doctora" },
  { name: "كابتن رعد", person: "captain" },
  { name: "أبو علي", person: "usta" },
  { name: "سارة", person: "sara" },
  { name: "مريم", person: "maryam" },
  { name: "حسين", person: "hussein" },
  { name: "يوسف", person: "yousif" },
]);
export const CHATHAB_BOTS = BOTS;

/** Up to [n] different characters, avoiding names already seated. */
export function pickBots(n, randomInt, used = []) {
  const free = BOTS.filter((b) => !used.includes(b.name));
  const out = [];
  while (out.length < n && free.length) {
    const [bot] = free.splice(randomInt(free.length), 1);
    out.push({
      name: bot.name,
      look: {
        person: bot.person,
        frame: ["none", "maslaki"][randomInt(2)],
        hat: ["none", "maslaki"][randomInt(2)],
        scarf: ["none", "maslaki"][randomInt(2)],
        persona: CHATHAB_PERSONAS[randomInt(CHATHAB_PERSONAS.length)],
      },
    });
  }
  return out;
}

/** Kind words only: reaction ids the bots may send (the catalog must carry them). */
export const CHATHAB_BOT_SAYINGS = Object.freeze({
  caught: ["laugh", "clap", "thumb"], // the bot called and caught a bluff
  wrong: ["say_sorry", "tea"], // the bot called an honest play and drank
  busted: ["say_sorry", "laugh"], // the bot bluffed and was caught
  sweet: ["tea", "laugh"], // the bot drank and the glass was sweet: phew
  win: ["clap", "thumb", "say_good"],
});

/** One reaction to what has happened since [fromSeq], or (mostly) null. */
export function botReaction(state, seats, fromSeq, randomInt) {
  const bots = seats.filter((s) => !s.user_id);
  const moments = [];
  for (const e of state.events) {
    if (e.seq <= fromSeq) continue;
    if (e.type === "call") {
      const caller = bots.find((b) => b.seat === e.seat);
      if (caller) moments.push({ bot: caller, pool: e.lie ? CHATHAB_BOT_SAYINGS.caught : CHATHAB_BOT_SAYINGS.wrong });
      const target = bots.find((b) => b.seat === e.target);
      if (target && e.lie) moments.push({ bot: target, pool: CHATHAB_BOT_SAYINGS.busted });
    } else if (e.type === "drink" && !e.sour) {
      const bot = bots.find((b) => b.seat === e.seat);
      if (bot) moments.push({ bot, pool: CHATHAB_BOT_SAYINGS.sweet });
    } else if (e.type === "game_over") {
      const bot = bots.find((b) => b.seat === e.winner);
      if (bot) moments.push({ bot, pool: CHATHAB_BOT_SAYINGS.win });
    }
  }
  if (!moments.length) return null;
  const { bot, pool } = moments[randomInt(moments.length)];
  // The bluffer talks more.
  if (randomInt(bot.look?.persona === "bluffer" ? 3 : 5) !== 0) return null;
  return { seat: bot.seat, reaction: pool[randomInt(pool.length)] };
}
