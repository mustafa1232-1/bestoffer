/* eslint-disable no-console */
// Production deploy: stamp src/build-info.json with the current commit, run
// `railway up --ci --service bestoffer` from the repo root (.railwayignore
// limits the upload to backend/), then remove the stamp so local runs and
// tests never report a stale deployed SHA.
import { spawnSync } from "node:child_process";
import { existsSync, rmSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(scriptDir, "..", "..", "..");
const buildInfoPath = path.resolve(scriptDir, "..", "build-info.json");
const service = String(process.env.RAILWAY_DEPLOY_SERVICE || "bestoffer").trim();

function run(command, args, cwd) {
  let executable = command;
  let spawnArgs = args;
  if (process.platform === "win32" && command === "railway") {
    const configuredCli = String(process.env.RAILWAY_CLI_PATH || "").trim();
    const portableCli = path.join(
      process.env.LOCALAPPDATA || "",
      "MaslakiDevTools",
      "npm-global",
      "node_modules",
      "@railway",
      "cli",
      "bin",
      "railway.exe",
    );
    const npmCli = path.join(
      process.env.APPDATA || "",
      "npm",
      "node_modules",
      "@railway",
      "cli",
      "bin",
      "railway.js",
    );
    if (configuredCli && existsSync(configuredCli)) {
      executable = configuredCli;
      spawnArgs = args;
    } else if (existsSync(portableCli)) {
      executable = portableCli;
      spawnArgs = args;
    } else if (existsSync(npmCli)) {
      // npm's railway.cmd shim needs cmd.exe, while shell mode breaks quoted
      // Node paths. Invoke the CLI entry point with Node directly instead.
      executable = process.execPath;
      spawnArgs = [npmCli, ...args];
    }
  }
  const result = spawnSync(executable, spawnArgs, {
    cwd,
    stdio: "inherit",
    // Direct spawning preserves executable paths containing spaces (for
    // example C:\Program Files\nodejs\node.exe) and avoids shell quoting.
    shell: false,
  });
  if (result.error) throw result.error;
  return result.status ?? 1;
}

let status = 1;
try {
  status = run(process.execPath, [path.join(scriptDir, "writeBuildInfo.js")], repoRoot);
  if (status === 0) {
    console.log(`[deploy] railway up --ci --service ${service} (cwd ${repoRoot})`);
    status = run("railway", ["up", "--ci", "--service", service], repoRoot);
  }
} finally {
  rmSync(buildInfoPath, { force: true });
}

if (status === 0) {
  console.log(
    "[deploy] done. Confirm with: curl https://bestoffer-production.up.railway.app/version"
  );
}
process.exit(status);
