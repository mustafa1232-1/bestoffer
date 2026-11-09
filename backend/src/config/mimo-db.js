import crypto from "node:crypto";
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

import pg from "pg";

import { env } from "./env.js";
import { postgresSslOptions } from "./postgres-ssl.js";

const databaseUrl = String(process.env.MIMO_DATABASE_URL || env.databaseUrl || "").trim();
const migrationDatabaseUrl = String(
  process.env.MIMO_MIGRATION_DATABASE_URL || databaseUrl
).trim();
const migrationsDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..", "mimo-sql");
const migrationLockKey = 719_244_982;

export const mimoPool = new pg.Pool({
  connectionString: databaseUrl,
  max: Math.max(1, Math.min(6, Number(process.env.MIMO_DB_POOL_MAX) || 3)),
  min: 0,
  idleTimeoutMillis: 30_000,
  connectionTimeoutMillis: 5_000,
  statement_timeout: 20_000,
  query_timeout: 20_000,
  keepAlive: true,
  application_name: `maslaki-mimo:pid${process.pid}`,
  ssl: postgresSslOptions(databaseUrl, { isProduction: env.isProduction }),
});

const mimoMigrationPool = new pg.Pool({
  connectionString: migrationDatabaseUrl,
  max: 1,
  min: 0,
  idleTimeoutMillis: 30_000,
  connectionTimeoutMillis: 10_000,
  statement_timeout: 120_000,
  query_timeout: 120_000,
  keepAlive: true,
  application_name: `maslaki-mimo-migrations:pid${process.pid}`,
  allowExitOnIdle: true,
  ssl: postgresSslOptions(migrationDatabaseUrl, {
    isProduction: env.isProduction,
  }),
});

mimoPool.on("error", (error) => {
  console.error("[mimo-db] unexpected idle client error:", error?.message || error);
});

export async function mq(text, params = []) {
  return mimoPool.query(text, params);
}

export async function withMimoTransaction(work) {
  const client = await mimoPool.connect();
  try {
    await client.query("BEGIN");
    const result = await work((text, params = []) => client.query(text, params));
    await client.query("COMMIT");
    return result;
  } catch (error) {
    await client.query("ROLLBACK").catch(() => {});
    throw error;
  } finally {
    client.release();
  }
}

let readyPromise = null;

export async function ensureMimoStore() {
  if (readyPromise) return readyPromise;
  readyPromise = (async () => {
    const client = await mimoMigrationPool.connect();
    try {
      await client.query("SELECT pg_advisory_lock($1)", [migrationLockKey]);
      await client.query("CREATE SCHEMA IF NOT EXISTS mimo_ai");
      await client.query(`
        CREATE TABLE IF NOT EXISTS mimo_ai.schema_migration (
          name TEXT PRIMARY KEY,
          applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        )
      `);
      const entries = (await fs.readdir(migrationsDir, { withFileTypes: true }))
        .filter((entry) => entry.isFile() && /^\d+.*\.sql$/i.test(entry.name))
        .map((entry) => entry.name)
        .sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
      for (const name of entries) {
        const exists = await client.query(
          "SELECT 1 FROM mimo_ai.schema_migration WHERE name = $1",
          [name]
        );
        if (exists.rowCount) continue;
        const sql = (await fs.readFile(path.join(migrationsDir, name), "utf8")).trim();
        await client.query("BEGIN");
        try {
          if (sql) await client.query(sql);
          await client.query(
            "INSERT INTO mimo_ai.schema_migration (name) VALUES ($1) ON CONFLICT DO NOTHING",
            [name]
          );
          await client.query("COMMIT");
          console.log(`[mimo-db] applied ${name}`);
        } catch (error) {
          await client.query("ROLLBACK");
          throw error;
        }
      }
      return true;
    } finally {
      try {
        await client.query("SELECT pg_advisory_unlock($1)", [migrationLockKey]);
      } catch {
        // The original connection error is more useful than an unlock error.
      }
      client.release();
    }
  })().catch((error) => {
    readyPromise = null;
    throw error;
  });
  return readyPromise;
}

export function mimoActorRef(userId) {
  const secret = String(process.env.MIMO_USER_REF_SECRET || env.jwtSecret || "mimo-local-secret");
  return crypto.createHmac("sha256", secret).update(String(userId || "anonymous")).digest("hex");
}

export function mimoDatabaseStatusFor({ mimoUrl = "", appUrl = "" } = {}) {
  mimoUrl = String(mimoUrl).trim();
  appUrl = String(appUrl).trim();
  const databaseIdentity = (value) => {
    try {
      const parsed = new URL(value);
      return `${parsed.hostname.toLowerCase()}:${parsed.port || "5432"}${parsed.pathname}`;
    } catch {
      return "";
    }
  };
  const mimoIdentity = databaseIdentity(mimoUrl);
  const appIdentity = databaseIdentity(appUrl);
  return {
    configured: Boolean(mimoUrl || appUrl),
    dedicatedUrlConfigured: Boolean(mimoUrl),
    physicallySeparate: Boolean(mimoIdentity && appIdentity && mimoIdentity !== appIdentity),
    schema: "mimo_ai",
  };
}

export function mimoDatabaseStatus() {
  return mimoDatabaseStatusFor({
    mimoUrl: process.env.MIMO_DATABASE_URL,
    appUrl: env.databaseUrl,
  });
}

export async function closeMimoStore() {
  await Promise.all([mimoPool.end(), mimoMigrationPool.end()]);
}

