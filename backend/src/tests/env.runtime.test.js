import assert from "node:assert/strict";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";

const ENV_KEYS = [
  "NODE_ENV",
  "APP_VERSION",
  "DATABASE_URL",
  "DATABASE_PUBLIC_URL",
  "JWT_SECRET",
  "JWT_SECRET_PREVIOUS",
  "CORS_ORIGINS",
  "AUTH_ALLOW_LEGACY_TOKENS",
  "BUILD_INFO_PATH",
  "GIT_COMMIT_SHA",
  "GLOBAL_RATE_LIMIT_FLOOR",
  "PORT",
  "RAILWAY_GIT_COMMIT_SHA",
  "RAILWAY_SERVICE_NAME",
  "SUPABASE_REALTIME_ENABLED",
  "SUPABASE_REALTIME_MODE",
  "SUPABASE_URL",
  "SUPABASE_ANON_KEY",
  "SUPABASE_SERVICE_ROLE_KEY",
  "SUPABASE_JWT_SECRET",
  "SECURITY_REQUEST_SIGNING_ENABLED",
  "SECURITY_REQUEST_SIGNING_TTL_SEC",
  "SECURITY_REQUEST_SIGNING_REFRESH_WINDOW_SEC",
  "SUPER_ADMIN_PHONE",
  "SUPER_ADMIN_PIN",
  "SERVICES_OPERATOR_PHONE",
  "SERVICES_OPERATOR_PIN",
];

async function withEnv(overrides, run) {
  const snapshot = {};
  for (const key of ENV_KEYS) snapshot[key] = process.env[key];
  try {
    for (const key of ENV_KEYS) delete process.env[key];
    const effectiveOverrides = {
      ...(overrides?.NODE_ENV === "production"
        ? {
            SUPER_ADMIN_PHONE: "07700000001",
            SUPER_ADMIN_PIN: "48261935",
            SERVICES_OPERATOR_PHONE: "07800000002",
            SERVICES_OPERATOR_PIN: "73518426",
          }
        : {}),
      ...(overrides || {}),
    };
    for (const [key, value] of Object.entries(effectiveOverrides)) {
      if (value !== undefined && value !== null) {
        process.env[key] = String(value);
      }
    }
    await run();
  } finally {
    for (const key of ENV_KEYS) {
      if (snapshot[key] === undefined) delete process.env[key];
      else process.env[key] = snapshot[key];
    }
  }
}

test("validateRuntimeEnv rejects missing privileged production secrets", async () => {
  await withEnv(
    {
      NODE_ENV: "production",
      DATABASE_URL: "postgres://user:pass@localhost:5432/db",
      JWT_SECRET: "x".repeat(32),
      CORS_ORIGINS: "https://example.com",
      AUTH_ALLOW_LEGACY_TOKENS: "false",
      SUPER_ADMIN_PIN: "",
      SERVICES_OPERATOR_PHONE: "",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.throws(
        () => mod.validateRuntimeEnv(),
        /SUPER_ADMIN_PIN.*SERVICES_OPERATOR_PHONE/
      );
    }
  );
});

async function loadEnvModule() {
  const salt = `${Date.now()}-${Math.random()}`;
  return import(`../config/env.js?test=${salt}`);
}

async function withArgvEntry(entry, run) {
  const previous = process.argv[1];
  try {
    process.argv[1] = entry;
    await run();
  } finally {
    process.argv[1] = previous;
  }
}

test("validateRuntimeEnv rejects production wildcard CORS", async () => {
  await withEnv(
    {
      NODE_ENV: "production",
      DATABASE_URL: "postgres://user:pass@localhost:5432/db",
      JWT_SECRET: "x".repeat(32),
      CORS_ORIGINS: "*",
      AUTH_ALLOW_LEGACY_TOKENS: "false",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.throws(
        () => mod.validateRuntimeEnv(),
        /CORS_ORIGINS must be explicitly configured in production/
      );
    }
  );
});

test("validateRuntimeEnv rejects short JWT secret", async () => {
  await withEnv(
    {
      NODE_ENV: "production",
      DATABASE_URL: "postgres://user:pass@localhost:5432/db",
      JWT_SECRET: "short-secret",
      CORS_ORIGINS: "https://example.com",
      AUTH_ALLOW_LEGACY_TOKENS: "false",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.throws(
        () => mod.validateRuntimeEnv(),
        /JWT_SECRET must be at least 32 characters/
      );
    }
  );
});

test("validateRuntimeEnv rejects legacy tokens enabled in production", async () => {
  await withEnv(
    {
      NODE_ENV: "production",
      DATABASE_URL: "postgres://user:pass@localhost:5432/db",
      JWT_SECRET: "x".repeat(32),
      CORS_ORIGINS: "https://example.com",
      AUTH_ALLOW_LEGACY_TOKENS: "true",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.throws(
        () => mod.validateRuntimeEnv(),
        /AUTH_ALLOW_LEGACY_TOKENS must be false in production/
      );
    }
  );
});

test("validateRuntimeEnv accepts valid production settings", async () => {
  await withEnv(
    {
      NODE_ENV: "production",
      DATABASE_URL: "postgres://user:pass@localhost:5432/db",
      JWT_SECRET: "x".repeat(32),
      CORS_ORIGINS: "https://example.com,https://app.example.com",
      AUTH_ALLOW_LEGACY_TOKENS: "false",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.doesNotThrow(() => mod.validateRuntimeEnv());
    }
  );
});

test("readNumber uses fallback when env var is unset or blank", async () => {
  await withEnv(
    {
      NODE_ENV: "production",
      DATABASE_URL: "postgres://user:pass@localhost:5432/db",
      JWT_SECRET: "x".repeat(32),
      CORS_ORIGINS: "https://example.com",
      AUTH_ALLOW_LEGACY_TOKENS: "false",
      GLOBAL_RATE_LIMIT_FLOOR: "",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.equal(mod.env.globalRateLimitFloor, 20000);
    }
  );
});

test("env prefers explicit git commit sha over railway deployment sha", async () => {
  await withEnv(
    {
      RAILWAY_GIT_COMMIT_SHA: "railway-sha",
      GIT_COMMIT_SHA: "explicit-sha",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.equal(mod.env.gitCommitSha, "explicit-sha");
    }
  );
});

test("env falls back to railway commit sha when explicit git sha is missing", async () => {
  await withEnv(
    {
      RAILWAY_GIT_COMMIT_SHA: "railway-sha",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.equal(mod.env.gitCommitSha, "railway-sha");
    }
  );
});

test("env prefers the deploy-time build-info sha over stale env vars", async () => {
  const dir = mkdtempSync(path.join(os.tmpdir(), "build-info-"));
  const file = path.join(dir, "build-info.json");
  const sha = "0123456789abcdef0123456789abcdef01234567";
  writeFileSync(
    file,
    JSON.stringify({ gitCommitSha: sha, gitDirty: false, builtAt: "2026-10-20T00:00:00.000Z" })
  );
  try {
    await withEnv(
      {
        BUILD_INFO_PATH: file,
        GIT_COMMIT_SHA: "stale-explicit-sha",
        RAILWAY_GIT_COMMIT_SHA: "railway-sha",
      },
      async () => {
        const mod = await loadEnvModule();
        assert.equal(mod.env.gitCommitSha, sha);
        assert.equal(mod.env.gitCommitSource, "build-info");
        assert.equal(mod.env.gitDirty, false);
        assert.equal(mod.env.buildTime, "2026-10-20T00:00:00.000Z");
      }
    );
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test("env ignores a malformed build-info sha", async () => {
  const dir = mkdtempSync(path.join(os.tmpdir(), "build-info-"));
  const file = path.join(dir, "build-info.json");
  writeFileSync(file, JSON.stringify({ gitCommitSha: "not-a-sha" }));
  try {
    await withEnv({ BUILD_INFO_PATH: file, RAILWAY_GIT_COMMIT_SHA: "railway-sha" }, async () => {
      const mod = await loadEnvModule();
      assert.equal(mod.env.gitCommitSha, "railway-sha");
      assert.equal(mod.env.gitCommitSource, "RAILWAY_GIT_COMMIT_SHA");
    });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test("env leaves git commit sha blank when no deployment sha is configured", async () => {
  await withEnv({}, async () => {
    const mod = await loadEnvModule();
    assert.equal(mod.env.gitCommitSha, "");
  });
});

test("env falls back to the backend package version", async () => {
  await withEnv({}, async () => {
    const mod = await loadEnvModule();
    assert.equal(mod.env.appVersion, "1.0.0");
  });
});

test("env prefers public database url for railway cli runs outside private network", async () => {
  await withEnv(
    {
      NODE_ENV: "production",
      DATABASE_URL: "postgres://user:pass@postgres.railway.internal:5432/db",
      DATABASE_PUBLIC_URL: "postgres://user:pass@hopper.proxy.rlwy.net:12345/db",
      JWT_SECRET: "x".repeat(32),
      CORS_ORIGINS: "https://example.com",
      AUTH_ALLOW_LEGACY_TOKENS: "false",
      RAILWAY_SERVICE_NAME: "bestoffer",
      PORT: "",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.equal(
        mod.env.databaseUrl,
        "postgres://user:pass@hopper.proxy.rlwy.net:12345/db"
      );
      assert.equal(
        mod.env.databaseUrlRaw,
        "postgres://user:pass@postgres.railway.internal:5432/db"
      );
    }
  );
});

test("env keeps private railway database url inside deployed runtime", async () => {
  await withEnv(
    {
      NODE_ENV: "production",
      DATABASE_URL: "postgres://user:pass@postgres.railway.internal:5432/db",
      DATABASE_PUBLIC_URL: "postgres://user:pass@hopper.proxy.rlwy.net:12345/db",
      JWT_SECRET: "x".repeat(32),
      CORS_ORIGINS: "https://example.com",
      AUTH_ALLOW_LEGACY_TOKENS: "false",
      RAILWAY_SERVICE_NAME: "bestoffer",
      PORT: "3000",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.equal(
        mod.env.databaseUrl,
        "postgres://user:pass@postgres.railway.internal:5432/db"
      );
    }
  );
});

test("env prefers public railway database url for script entrypoints even with local PORT", async () => {
  await withArgvEntry("D:/repo/backend/src/scripts/orderE2ECheck.js", async () => {
    await withEnv(
      {
        NODE_ENV: "production",
        DATABASE_URL: "postgres://user:pass@postgres.railway.internal:5432/db",
        DATABASE_PUBLIC_URL: "postgres://user:pass@hopper.proxy.rlwy.net:12345/db",
        JWT_SECRET: "x".repeat(32),
        CORS_ORIGINS: "https://example.com",
        AUTH_ALLOW_LEGACY_TOKENS: "false",
        RAILWAY_SERVICE_NAME: "bestoffer",
        PORT: "3000",
      },
      async () => {
        const mod = await loadEnvModule();
        assert.equal(
          mod.env.databaseUrl,
          "postgres://user:pass@hopper.proxy.rlwy.net:12345/db"
        );
      }
    );
  });
});

test("env keeps private database url for scripts running inside a railway replica", async () => {
  await withArgvEntry("/app/src/scripts/realtimeRuntimeCheck.js", async () => {
    await withEnv(
      {
        NODE_ENV: "production",
        DATABASE_URL: "postgres://user:pass@postgres.railway.internal:5432/db",
        DATABASE_PUBLIC_URL: "postgres://user:pass@hopper.proxy.rlwy.net:12345/db",
        JWT_SECRET: "x".repeat(32),
        CORS_ORIGINS: "https://example.com",
        AUTH_ALLOW_LEGACY_TOKENS: "false",
        RAILWAY_SERVICE_NAME: "bestoffer",
        RAILWAY_REPLICA_ID: "replica-1",
        RAILWAY_DEPLOYMENT_ID: "deployment-1",
        PORT: "3000",
      },
      async () => {
        const mod = await loadEnvModule();
        assert.equal(
          mod.env.databaseUrl,
          "postgres://user:pass@postgres.railway.internal:5432/db"
        );
      }
    );
  });
});

test("validateRuntimeEnv rejects invalid supabase realtime mode", async () => {
  await withEnv(
    {
      NODE_ENV: "production",
      DATABASE_URL: "postgres://user:pass@localhost:5432/db",
      JWT_SECRET: "x".repeat(32),
      CORS_ORIGINS: "https://example.com",
      AUTH_ALLOW_LEGACY_TOKENS: "false",
      SUPABASE_REALTIME_MODE: "broken",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.throws(
        () => mod.validateRuntimeEnv(),
        /SUPABASE_REALTIME_MODE must be one of dual\|supabase_only\|sse_only/
      );
    }
  );
});

test("validateRuntimeEnv rejects enabled supabase realtime when required keys are missing", async () => {
  await withEnv(
    {
      NODE_ENV: "production",
      DATABASE_URL: "postgres://user:pass@localhost:5432/db",
      JWT_SECRET: "x".repeat(32),
      CORS_ORIGINS: "https://example.com",
      AUTH_ALLOW_LEGACY_TOKENS: "false",
      SUPABASE_REALTIME_ENABLED: "true",
      SUPABASE_REALTIME_MODE: "dual",
      SUPABASE_URL: "https://demo.supabase.co",
      SUPABASE_ANON_KEY: "anon",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.throws(
        () => mod.validateRuntimeEnv(),
        /SUPABASE_SERVICE_ROLE_KEY is required/
      );
    }
  );
});

test("validateRuntimeEnv accepts sse_only mode without supabase keys", async () => {
  await withEnv(
    {
      NODE_ENV: "production",
      DATABASE_URL: "postgres://user:pass@localhost:5432/db",
      JWT_SECRET: "x".repeat(32),
      CORS_ORIGINS: "https://example.com",
      AUTH_ALLOW_LEGACY_TOKENS: "false",
      SUPABASE_REALTIME_ENABLED: "true",
      SUPABASE_REALTIME_MODE: "sse_only",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.doesNotThrow(() => mod.validateRuntimeEnv());
    }
  );
});

test("validateRuntimeEnv rejects request signing refresh window greater than ttl", async () => {
  await withEnv(
    {
      NODE_ENV: "production",
      DATABASE_URL: "postgres://user:pass@localhost:5432/db",
      JWT_SECRET: "x".repeat(32),
      CORS_ORIGINS: "https://example.com",
      AUTH_ALLOW_LEGACY_TOKENS: "false",
      SECURITY_REQUEST_SIGNING_ENABLED: "true",
      SECURITY_REQUEST_SIGNING_TTL_SEC: "120",
      SECURITY_REQUEST_SIGNING_REFRESH_WINDOW_SEC: "240",
    },
    async () => {
      const mod = await loadEnvModule();
      assert.throws(
        () => mod.validateRuntimeEnv(),
        /SECURITY_REQUEST_SIGNING_REFRESH_WINDOW_SEC must be lower than SECURITY_REQUEST_SIGNING_TTL_SEC/
      );
    }
  );
});
