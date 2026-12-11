import test from "node:test";
import assert from "node:assert/strict";

import {
  damerauLevenshtein,
  normalizeArabic,
  prepareDoc,
  prepareQuery,
  scoreMatch,
  stripArticle,
  synonymsFor,
  tokenize,
  tokenizeWithVariants,
} from "../modules/search/search.normalize.js";

function doc(name, extra = {}) {
  return prepareDoc({ name, ...extra });
}

function rank(query, names) {
  const prepared = prepareQuery(query);
  return names
    .map((name) => ({ name, score: scoreMatch(prepared, doc(name)) }))
    .filter((r) => r.score > 0)
    .sort((a, b) => b.score - a.score)
    .map((r) => r.name);
}

test("normalizeArabic folds letters, tashkeel, tatweel, digits and punctuation", () => {
  assert.equal(normalizeArabic("أرز"), "ارز");
  assert.equal(normalizeArabic("إبريق آلة ٱلماء"), "ابريق اله الماء");
  assert.equal(normalizeArabic("مستشفى"), "مستشفي");
  assert.equal(normalizeArabic("مؤسسة"), "موسسه");
  assert.equal(normalizeArabic("شاطئ"), "شاطي");
  assert.equal(normalizeArabic("جبنة"), "جبنه");
  assert.equal(normalizeArabic("جُبْنَةٌ"), "جبنه");
  assert.equal(normalizeArabic("جـــبن"), "جبن");
  assert.equal(normalizeArabic("بيبسي ٢٥٠ مل"), "بيبسي 250 مل");
  assert.equal(normalizeArabic("۱۲۳"), "123");
  assert.equal(normalizeArabic("  PEPSI,  Cola!! "), "pepsi cola");
  assert.equal(normalizeArabic("حليب-كامل/الدسم"), "حليب كامل الدسم");
  assert.equal(normalizeArabic("بيبسي250مل"), "بيبسي 250 مل");
  assert.equal(normalizeArabic(null), "");
});

test("tokenize and article stripping", () => {
  assert.deepEqual(tokenize("الجبن الأبيض"), ["الجبن", "الابيض"]);
  assert.equal(stripArticle("الجبن"), "جبن");
  assert.equal(stripArticle("والحليب"), "حليب");
  assert.equal(stripArticle("بالشوكولا"), "شوكولا");
  assert.equal(stripArticle("للبيع"), "بيع");
  assert.equal(stripArticle("ال"), null);
  assert.ok(tokenizeWithVariants("الجبنة").includes("جبن"));
});

test("damerauLevenshtein with early exit and transpositions", () => {
  assert.equal(damerauLevenshtein("جبن", "جبن", 2), 0);
  assert.equal(damerauLevenshtein("موزرلا", "موزريلا", 2), 1);
  assert.equal(damerauLevenshtein("ab", "ba", 2), 1);
  assert.equal(damerauLevenshtein("kitten", "sitting", 5), 3);
  assert.equal(damerauLevenshtein("kitten", "sitting", 1), 2); // max + 1
  assert.equal(damerauLevenshtein("a", "abcdef", 2), 3);
});

test("synonyms are bidirectional and normalized", () => {
  assert.ok(synonymsFor("rice").includes("رز"));
  assert.ok(synonymsFor("rice").includes("تمن"));
  assert.ok(synonymsFor("تمن").includes("rice"));
  assert.ok(synonymsFor("pepsi").includes("بيبسي"));
  assert.ok(synonymsFor(normalizeArabic("قهوة")).includes("coffee"));
});

const CATALOG = [
  "جبن موزريلا",
  "جبن حلوم",
  "جبنة بيضاء",
  "حليب كامل الدسم",
  "موز",
  "رز بسمتي",
  "تمن عنبر",
  "بيبسي 250 مل",
  "شيبس ليز",
];

test("prefix 'جب' suggests cheeses", () => {
  const out = rank("جب", CATALOG);
  assert.ok(out.includes("جبن موزريلا"));
  assert.ok(out.includes("جبن حلوم"));
  assert.ok(!out.includes("حليب كامل الدسم"));
  assert.ok(!out.includes("موز"));
});

test("'الجبن', 'جبنه' and 'جبنة' match جبن", () => {
  for (const q of ["الجبن", "جبنه", "جبنة"]) {
    const out = rank(q, CATALOG);
    assert.ok(out.includes("جبن موزريلا"), `${q} → جبن موزريلا`);
    assert.ok(out.includes("جبن حلوم"), `${q} → جبن حلوم`);
    assert.ok(out.includes("جبنة بيضاء"), `${q} → جبنة بيضاء`);
  }
});

test("typo 'موزرلا' finds موزريلا, 'جبن موزرل' while typing too", () => {
  assert.equal(rank("موزرلا", CATALOG)[0], "جبن موزريلا");
  assert.equal(rank("جبن موزرل", CATALOG)[0], "جبن موزريلا");
  assert.equal(rank("mozzarella", CATALOG)[0], "جبن موزريلا");
});

test("synonyms: rice → رز / تمن, pepsi → بيبسي", () => {
  const rice = rank("rice", CATALOG);
  assert.ok(rice.includes("رز بسمتي"));
  assert.ok(rice.includes("تمن عنبر"));
  assert.ok(rank("تمن", CATALOG).includes("رز بسمتي"));
  assert.equal(rank("pepsi", CATALOG)[0], "بيبسي 250 مل");
  assert.equal(rank("بيبسي ٢٥٠", CATALOG)[0], "بيبسي 250 مل");
});

test("every query token must match; fallback fields are weaker", () => {
  const prepared = prepareQuery("جبن حلوم");
  assert.equal(scoreMatch(prepared, doc("جبن موزريلا")), 0);
  const inName = scoreMatch(prepareQuery("اجبان"), doc("اجبان مشكله"));
  const inCategory = scoreMatch(
    prepareQuery("اجبان"),
    doc("حلوم قبرصي", { categoryName: "أجبان" })
  );
  const inMerchant = scoreMatch(
    prepareQuery("مسلكي"),
    doc("حلوم قبرصي", { merchantName: "أسواق مسلكي" })
  );
  assert.ok(inName > inCategory);
  assert.ok(inCategory > 0);
  // Store-name-only matches are not product matches.
  assert.equal(inMerchant, 0);
  const mixed = scoreMatch(
    prepareQuery("حلوم مسلكي"),
    doc("حلوم قبرصي", { merchantName: "أسواق مسلكي" })
  );
  assert.ok(mixed > 0);
});

test("ranking order: exact first word > later word > substring > fuzzy", () => {
  const out = rank("حليب", [
    "شوكولاتة بالحليب",
    "حليب كامل الدسم",
    "حليب",
    "حلبب طازج",
  ]);
  assert.deepEqual(out.slice(0, 3), ["حليب", "حليب كامل الدسم", "شوكولاتة بالحليب"]);
  assert.equal(out[3], "حلبب طازج");
});

test("compact name matches joined words", () => {
  assert.ok(scoreMatch(prepareQuery("كوكاكولا"), doc("كوكا كولا 330 مل")) > 0);
  assert.ok(scoreMatch(prepareQuery("كوكا كولا"), doc("كوكاكولا زيرو")) > 0);
});

test("scoreMatch accepts raw strings and token arrays", () => {
  assert.ok(scoreMatch("جب", doc("جبن حلوم")) > 0);
  assert.ok(scoreMatch(["جبن", "حلوم"], doc("جبن حلوم")) > 0);
  assert.equal(scoreMatch("", doc("جبن حلوم")), 0);
});

test("review fixes: Iraqi letters, exact-only synonyms, dense short words", () => {
  assert.equal(normalizeArabic("چاي"), "جاي");
  assert.equal(normalizeArabic("پيبسي"), "بيبسي");
  assert.equal(normalizeArabic("گالكسي"), "كالكسي");
  // "ماء" synonyms must not reach mayonnaise; "بيض" must not hit "ابيض".
  assert.equal(scoreMatch(prepareQuery("ماء"), doc("مايونيز هاينز")), 0);
  assert.equal(scoreMatch(prepareQuery("بيض"), doc("سكر ابيض 1 كغم")), 0);
  assert.ok(scoreMatch(prepareQuery("بيض"), doc("بيض مائده 30 حبه")) > 0);
  // شيبس is not بيبسي; digits are never fuzzy.
  assert.equal(scoreMatch(prepareQuery("شيبس"), doc("بيبسي 250 مل")), 0);
  assert.equal(scoreMatch(prepareQuery("1000"), doc("سكر 2000 غم")), 0);
  // Typos still work.
  assert.ok(scoreMatch(prepareQuery("موزرلا"), doc("جبن موزريلا")) > 0);
});
