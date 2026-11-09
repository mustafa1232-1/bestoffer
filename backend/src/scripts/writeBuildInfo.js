/* eslint-disable no-console */
// Pre-deploy step: `railway up` uploads files without .git, so record the
// repo's commit here and ship it inside src/ (the Dockerfile copies src only).
// The output file is gitignored and read by config/env.js for /version.
import { execFileSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const outputPath = path.resolve(scriptDir, "..", "build-info.json");
const repoRoot = path.resolve(scriptDir, "..", "..", "..");

function git(args) {
  return execFileSync("git", ["-C", repoRoot, ...args], {
    encoding: "utf8",
    stdio: ["ignore", "pipe", "pipe"],
  }).trim();
}

const gitCommitSha = git(["rev-parse", "HEAD"]);
if (!/^[0-9a-f]{40}$/.test(gitCommitSha)) {
  throw new Error(`Unexpected git SHA from ${repoRoot}: ${gitCommitSha}`);
}
const gitBranch = git(["rev-parse", "--abbrev-ref", "HEAD"]);
const gitDirty = git(["status", "--porcelain", "--", "backend"]).length > 0;

const buildInfo = {
  gitCommitSha,
  gitBranch,
  gitDirty,
  builtAt: new Date().toISOString(),
};

writeFileSync(outputPath, `${JSON.stringify(buildInfo, null, 2)}\n`);
console.log(`[build-info] wrote ${outputPath}`);
console.log(`[build-info] ${JSON.stringify(buildInfo)}`);
if (gitDirty) {
  console.warn(
    "[build-info] warning: backend/ has uncommitted changes; the deployed code will not exactly match this SHA."
  );
}
