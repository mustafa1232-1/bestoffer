import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";

test("shared devices do not block a second influencer attribution", () => {
  const repoSource = fs.readFileSync(
    new URL("../modules/coupons/coupons.repo.js", import.meta.url),
    "utf8",
  );
  const migration = fs.readFileSync(
    new URL("../../sql/242_allow_multi_account_referrals_per_device.sql", import.meta.url),
    "utf8",
  );

  assert.doesNotMatch(repoSource, /WHERE device_fingerprint = \$1[\s\S]{0,300}REFERRAL_DEVICE_ALREADY_ATTRIBUTED/);
  assert.doesNotMatch(repoSource, /influencer_referral_attribution_device_unique/);
  assert.match(
    migration,
    /DROP CONSTRAINT IF EXISTS influencer_referral_attribution_device_unique/,
  );
});
