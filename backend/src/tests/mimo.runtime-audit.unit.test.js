import assert from "node:assert/strict";
import test from "node:test";

import { mimoDatabaseStatusFor } from "../config/mimo-db.js";

test("Mimo database status rejects a dedicated variable that points to the application database", () => {
  const status = mimoDatabaseStatusFor({
    mimoUrl: "postgresql://mimo:secret@db.example:5432/maslaki",
    appUrl: "postgresql://app:other@db.example:5432/maslaki",
  });

  assert.equal(status.dedicatedUrlConfigured, true);
  assert.equal(status.physicallySeparate, false);
});

test("Mimo database status accepts a distinct database on the same PostgreSQL host", () => {
  const status = mimoDatabaseStatusFor({
    mimoUrl: "postgresql://mimo:secret@db.example:5432/mimo",
    appUrl: "postgresql://app:other@db.example:5432/maslaki",
  });

  assert.equal(status.physicallySeparate, true);
});

test("Mimo database status does not claim separation when its URL is absent or invalid", () => {
  assert.equal(mimoDatabaseStatusFor({ appUrl: "postgresql://db.example/app" }).physicallySeparate, false);
  assert.equal(mimoDatabaseStatusFor({ mimoUrl: "not-a-url", appUrl: "postgresql://db.example/app" }).physicallySeparate, false);
});
