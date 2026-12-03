import test from "node:test";
import assert from "node:assert/strict";

import { env } from "../config/env.js";
import {
  isReviewAccountPhone,
  isReviewDemoAccount,
} from "../shared/utils/review-accounts.js";

test("review accounts: empty list matches nothing", () => {
  const saved = env.reviewAccountPhones;
  env.reviewAccountPhones = [];
  try {
    assert.equal(isReviewAccountPhone("07722773237"), false);
  } finally {
    env.reviewAccountPhones = saved;
  }
});

test("review accounts: matches every Iraqi phone format, customers only", () => {
  const saved = env.reviewAccountPhones;
  env.reviewAccountPhones = ["07722773237"];
  try {
    for (const phone of ["07722773237", "+9647722773237", "9647722773237", "7722773237"]) {
      assert.equal(isReviewAccountPhone(phone), true, phone);
    }
    assert.equal(isReviewAccountPhone("07722773238"), false);
    assert.equal(isReviewDemoAccount({ role: "user", phone: "07722773237" }), true);
    assert.equal(isReviewDemoAccount({ role: "admin", phone: "07722773237" }), false);
    assert.equal(isReviewDemoAccount({ role: "owner", phone: "07722773237" }), false);
  } finally {
    env.reviewAccountPhones = saved;
  }
});
