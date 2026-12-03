/**
 * Cosmetics and levels. Cosmetic only: nothing here changes the game.
 * `level` unlocks an item, or `badge` (an achievement) does. Looks live in the 3D scene, keyed
 * by the same ids (assets/games/domino/scene.js).
 */
export const DOMINO_ITEMS = Object.freeze({
  tiles: [
    { id: "ivory", name: "عاجي", level: 1 },
    { id: "ebony", name: "أبنوس", level: 2 },
    { id: "emerald", name: "زمرد", level: 4 },
    { id: "sapphire", name: "ياقوت أزرق", level: 6 },
    { id: "ruby", name: "ياقوت أحمر", level: 9 },
    { id: "marble", name: "رخام", level: 12 },
    { id: "gold", name: "ذهب", level: 16 },
    { id: "night", name: "ليل بغداد", level: 20 },
    { id: "turquoise", name: "فيروز", badge: "wins10" },
    { id: "obsidian", name: "سبج", badge: "sweep" },
    { id: "rose", name: "ذهب وردي", badge: "streak5" },
    { id: "fire", name: "ناري", badge: "cup1" },
  ],
  table: [
    { id: "walnut", name: "جوز", level: 1 },
    { id: "oak", name: "بلوط", level: 2 },
    { id: "green", name: "جوخ أخضر", level: 3 },
    { id: "blue", name: "جوخ أزرق", level: 5 },
    { id: "velvet", name: "مخمل أحمر", level: 8 },
    { id: "mosaic", name: "فسيفساء بغدادية", level: 11 },
    { id: "marble", name: "رخام أبيض", level: 15 },
    { id: "ebony", name: "أبنوس ملكي", level: 19 },
    { id: "kilim", name: "بساط عراقي", badge: "gift7" },
  ],
  hand: [
    { id: "bare", name: "يد عادية", level: 1 },
    { id: "tan", name: "يد سمراء", level: 1 },
    { id: "watch", name: "ساعة وخاتم", level: 3 },
    { id: "wool", name: "كف صوف", level: 5 },
    { id: "leather", name: "كف جلد", level: 8 },
    { id: "white", name: "كف أبيض", level: 12 },
    { id: "gold", name: "كف ذهبي", level: 18 },
    { id: "henna", name: "حنّة", level: 10 },
    { id: "knight", name: "كف فارس", badge: "locks10" },
  ],
  reaction: [
    { id: "thumb", name: "عاشت إيدك", level: 1 },
    { id: "wave", name: "هلا", level: 1 },
    { id: "slam", name: "دقّة ميز", level: 2 },
    { id: "tea", name: "استكان چاي", level: 2 },
    { id: "point", name: "دورك", level: 3 },
    { id: "cigarette", name: "سيكارة", level: 4, adult: true },
    { id: "sibha", name: "سبحة", level: 7 },
    { id: "clap", name: "تصفيق", level: 5 },
    { id: "knock", name: "دكّة تحدي", level: 6 },
    { id: "coffee", name: "گهوة", level: 9 },
    { id: "shisha", name: "نرگيلة", level: 10, adult: true },
  ],
  phrase: [
    { id: "say_hala", name: "هلا والله", level: 1 },
    { id: "say_good", name: "عاشت إيدك", level: 1 },
    { id: "say_luck", name: "حظ يكسر الصخر", level: 1 },
    { id: "say_quick", name: "يلا عمي استعجل", level: 1 },
    { id: "say_sorry", name: "العفو منك", level: 1 },
    { id: "say_wait", name: "اصبر عليّ", level: 1 },
    { id: "say_lock", name: "راح أقفلها", level: 3 },
    { id: "say_king", name: "هاي لعبتي", level: 5 },
  ],
  back: [
    { id: "plain", name: "سادة", level: 1 },
    { id: "lines", name: "إطار مزدوج", level: 2 },
    { id: "star", name: "نجمة ثمانية", level: 5 },
    { id: "palm", name: "نخلة", level: 9 },
    { id: "sun", name: "شمس سومر", level: 14 },
  ],
  sleeve: [
    { id: "navy", name: "قميص كحلي", level: 1 },
    { id: "white", name: "دشداشة بيضاء", level: 2 },
    { id: "brown", name: "عباية بنية", level: 4 },
    { id: "jacket", name: "قمصلة جلد", level: 7 },
    { id: "red", name: "بلوز أحمر", level: 10 },
    { id: "stripe", name: "مقلّم", level: 13 },
    { id: "jersey", name: "أخضر الملعب", badge: "pairs10" },
  ],
  room: [
    { id: "cafe", name: "گهوة شعبية", level: 1 },
    { id: "roof", name: "سطح بالليل", level: 3 },
    { id: "sunset", name: "غروب دجلة", level: 7 },
    { id: "garden", name: "حديقة الصبح", level: 11 },
    { id: "palace", name: "ديوان ملكي", level: 17 },
  ],
  finish: [
    { id: "confetti", name: "قصاصات", level: 1 },
    { id: "spark", name: "شرار ذهبي", level: 4 },
    { id: "petals", name: "ورد جوري", level: 8 },
    { id: "fireworks", name: "ألعاب نارية", level: 13 },
    { id: "stars", name: "نجوم", badge: "online10" },
  ],
  person: [
    { id: "shab", name: "الشاب", level: 1 },
    { id: "khala", name: "أم علي", level: 1 },
    { id: "haji", name: "الحجي", level: 1 },
    { id: "sara", name: "سارة", level: 1 },
    { id: "noor", name: "نور", level: 1 },
    { id: "zahraa", name: "زهراء", level: 1 },
    { id: "maryam", name: "مريم", level: 1 },
    { id: "ali", name: "علي", level: 1 },
    { id: "hussein", name: "حسين", level: 1 },
    { id: "yousif", name: "يوسف", level: 1 },
    { id: "ustath", name: "الأستاذ", level: 2 },
    { id: "usta", name: "الأسطة", level: 4 },
    { id: "doctora", name: "الدكتورة", level: 5 },
    { id: "captain", name: "الكابتن", level: 7 },
    { id: "sheikh", name: "الشيخ", level: 10 },
    { id: "singer", name: "الفنان", level: 14 },
    { id: "pasha", name: "الباشا", level: 18 },
    { id: "champ", name: "البطل", badge: "tier4" },
  ],
});

export const DOMINO_DEFAULTS = Object.freeze({
  tiles: "ivory",
  table: "walnut",
  hand: "bare",
  back: "plain",
  sleeve: "navy",
  room: "cafe",
  finish: "confetti",
  person: "shab",
});

/** Achievements: `stat` reaches `n`, once and for good. */
export const DOMINO_BADGES = Object.freeze([
  { id: "wins10", name: "عشر انتصارات", stat: "wins", n: 10 },
  { id: "sweep", name: "فوز والخصم صفر", stat: "sweeps", n: 1 },
  { id: "streak5", name: "5 انتصارات متتالية", stat: "bestStreak", n: 5 },
  { id: "locks10", name: "10 قفلات لصالحك", stat: "locks", n: 10 },
  { id: "pairs10", name: "10 انتصارات فريقين", stat: "pairsWins", n: 10 },
  { id: "online10", name: "10 انتصارات ضد الناس", stat: "onlineWins", n: 10 },
  { id: "gift7", name: "7 أيام متتالية", stat: "bestGift", n: 7 },
  { id: "tier4", name: "وصل درجة الأسطورة", stat: "bestTier", n: 4 },
  { id: "cup1", name: "فاز ببطولة", stat: "cups", n: 1 },
]);

const TASKS = [
  { id: "g2", name: "العب لعبتين", metric: "games", n: 2, xp: 30 },
  { id: "w1", name: "اربح لعبة", metric: "wins", n: 1, xp: 30 },
  { id: "r4", name: "اربح 4 جولات", metric: "rounds", n: 4, xp: 35 },
  { id: "o2", name: "خلّص إيدك مرتين", metric: "outs", n: 2, xp: 35 },
  { id: "d8", name: "انزل 8 دوشات", metric: "doubles", n: 8, xp: 30 },
  { id: "l1", name: "اربح جولة بقفلة", metric: "locks", n: 1, xp: 40 },
  { id: "f1", name: "العب لعبة مع ناس", metric: "online", n: 1, xp: 45 },
  { id: "p1", name: "العب لعبة فريقين", metric: "pairs", n: 1, xp: 35 },
];
export const DOMINO_GIFTS = Object.freeze([20, 25, 30, 35, 40, 50, 80]);

/** Baghdad day, YYYY-MM-DD. */
export const dominoDay = (at = Date.now()) => new Date(at + 3 * 3600_000).toISOString().slice(0, 10);

/** Everyone gets the same three tasks on a day; they rotate through the list. */
export function tasksFor(day) {
  const d = Math.floor(Date.parse(`${day}T00:00:00Z`) / 86_400_000);
  return [0, 3, 5].map((step) => TASKS[(d * 3 + step) % TASKS.length]);
}

export const badgesEarned = (stats) =>
  DOMINO_BADGES.filter((b) => (stats[b.stat] || 0) >= b.n).map((b) => b.id);

export const isUnlocked = (item, level, badges) =>
  item.badge ? badges.includes(item.badge) : level >= item.level;

export const badgeItems = (ids) =>
  Object.entries(DOMINO_ITEMS).flatMap(([kind, items]) =>
    items.filter((i) => i.badge && ids.includes(i.badge)).map((i) => ({ kind, ...i })));

/** XP needed to reach [level]: 0, 100, 250, 450, 700 ... */
export function xpForLevel(level) {
  const n = Math.max(1, Math.trunc(level)) - 1;
  return 25 * n * (n + 3);
}

export function levelForXp(xp) {
  let level = 1;
  while (level < 60 && xp >= xpForLevel(level + 1)) level += 1;
  return level;
}

export function findItem(kind, id) {
  return DOMINO_ITEMS[kind]?.find((item) => item.id === id) || null;
}

export function unlockedBetween(fromLevel, toLevel) {
  return Object.entries(DOMINO_ITEMS).flatMap(([kind, items]) =>
    items
      .filter((item) => !item.badge && item.level > fromLevel && item.level <= toLevel)
      .map((item) => ({ kind, ...item }))
  );
}
