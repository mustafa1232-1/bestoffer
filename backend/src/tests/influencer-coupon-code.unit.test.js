import test from "node:test";
import assert from "node:assert/strict";

import { buildInfluencerCouponCode } from "../modules/coupons/coupons.service.js";

test("influencer marketing coupon code is always five compact characters", () => {
  for (let index = 0; index < 100; index += 1) {
    const code = buildInfluencerCouponCode();
    assert.match(code, /^[A-Z]{2}[0-9]{3}$/);
    assert.equal(code.length, 5);
  }
});

test("influencer marketing coupon preserves a short admin prefix", () => {
  assert.match(buildInfluencerCouponCode("ali"), /^ALI[0-9]{2}$/);
  assert.match(buildInfluencerCouponCode("y"), /^Y[0-9]{4}$/);
  assert.match(buildInfluencerCouponCode("a-b 9-extra"), /^AB9[0-9]{2}$/);
});
