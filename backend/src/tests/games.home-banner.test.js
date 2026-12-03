import assert from "node:assert/strict";
import test from "node:test";

import { HOME_BANNER_DEFAULTS, normalizeHomeBanner } from "../modules/games/home-banner.js";

test("home banner: defaults fill a missing setting", () => {
  assert.deepEqual(normalizeHomeBanner({}), HOME_BANNER_DEFAULTS);
});

test("home banner: an admin edit keeps untouched fields and trims texts", () => {
  const out = normalizeHomeBanner(
    { title: "  بطولة   الدومينو ", date: "2026-12-05", color: "navy", game: "domino", eventId: 7 },
    { ...HOME_BANNER_DEFAULTS, subtitle: "قديم" },
  );
  assert.equal(out.title, "بطولة الدومينو");
  assert.equal(out.subtitle, "قديم");
  assert.equal(out.date, "2026-12-05");
  assert.equal(out.color, "navy");
  assert.equal(out.game, "domino");
  assert.equal(out.eventId, 7);
});

test("home banner: bad values are refused; a tournament needs its game", () => {
  assert.throws(() => normalizeHomeBanner({ color: "pink" }), /VALIDATION_ERROR/);
  assert.throws(() => normalizeHomeBanner({ game: "poker" }), /VALIDATION_ERROR/);
  assert.throws(() => normalizeHomeBanner({ date: "30-11-2026" }), /VALIDATION_ERROR/);
  assert.throws(() => normalizeHomeBanner({ title: "" }), /VALIDATION_ERROR/);
  assert.equal(normalizeHomeBanner({ game: "all", eventId: 4 }).eventId, null);
  assert.equal(normalizeHomeBanner({ date: null }).date, null);
  assert.equal(normalizeHomeBanner({ enabled: false }).enabled, false);
});
