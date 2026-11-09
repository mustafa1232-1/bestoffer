import assert from "node:assert/strict";
import test from "node:test";

import {
  isRailwayPrivatePostgresUrl,
  postgresSslOptions,
} from "../config/postgres-ssl.js";

test("Railway private PostgreSQL uses the encrypted private mesh without fake TLS trust", () => {
  const url = "postgresql://app:secret@Postgres.railway.internal:5432/railway";
  assert.equal(isRailwayPrivatePostgresUrl(url), true);
  assert.equal(postgresSslOptions(url, { isProduction: true }), false);
});

test("public production PostgreSQL fails closed without a trusted CA", () => {
  assert.throws(
    () =>
      postgresSslOptions("postgresql://app:secret@db.example:5432/railway", {
        isProduction: true,
        ca: "",
      }),
    /DATABASE_CA_CERT_REQUIRED_FOR_PUBLIC_POSTGRES/
  );
});

test("public production PostgreSQL verifies an explicitly trusted CA", () => {
  assert.deepEqual(
    postgresSslOptions("postgresql://app:secret@db.example:5432/railway", {
      isProduction: true,
      ca: "-----BEGIN CERTIFICATE-----\\nabc\\n-----END CERTIFICATE-----",
    }),
    {
      ca: "-----BEGIN CERTIFICATE-----\nabc\n-----END CERTIFICATE-----",
      rejectUnauthorized: true,
    }
  );
});
