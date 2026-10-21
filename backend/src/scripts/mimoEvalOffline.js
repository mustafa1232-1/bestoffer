import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

import { classifyMimoIntent } from "../modules/mimo/mimo.intent.js";
import { applyCouponIqd, cartSubtotalIqd, compareIqd, groupedDeliveryIqd, parseMimoNumber, splitIqd } from "../modules/mimo/mimo.math.js";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..", "..");
const datasetDir = path.join(root, "data", "mimo", "dataset");
const historyDir = path.join(root, "docs", "mimo", "eval_history");
const scoreboardPath = path.join(root, "docs", "mimo", "SCOREBOARD.md");
const variants = new Set([
  "fusha",
  "iraqi_baghdadi",
  "iraqi_south",
  "iraqi_mosuli",
  "mixed_en",
  "typo",
  "voice_transcript",
]);

const ratio = (a, b) => (b ? a / b : null);
const percent = (value) => (value == null ? "unmeasured" : `${(value * 100).toFixed(2)}%`);
const buckets = () => ({ total: 0, intentCorrect: 0, toolCorrect: 0 });
const add = (map, key, intentCorrect, toolCorrect) => {
  map[key] ??= buckets();
  map[key].total += 1;
  map[key].intentCorrect += intentCorrect ? 1 : 0;
  map[key].toolCorrect += toolCorrect ? 1 : 0;
};
const finish = (map) => Object.fromEntries(
  Object.entries(map).sort(([a], [b]) => a.localeCompare(b)).map(([key, row]) => [key, {
    ...row,
    intentAccuracy: ratio(row.intentCorrect, row.total),
    toolAccuracy: ratio(row.toolCorrect, row.total),
  }])
);

const calculationChecks = [
  () => cartSubtotalIqd([]) === 0,
  () => cartSubtotalIqd([{ unit_price: "١٢٥٠", quantity: "٢" }]) === 2500,
  () => groupedDeliveryIqd([1000]).total === 1000,
  () => groupedDeliveryIqd([1000, 1000]).total === 1500,
  () => groupedDeliveryIqd([1000, 1000, 1000]).total === 2000,
  () => applyCouponIqd({ subtotal: 1000, type: "fixed", value: 5000 }).total === 0,
  () => applyCouponIqd({ subtotal: 10000, type: "percent", value: 10 }).total === 9000,
  () => splitIqd(1000, 3).shares.join(",") === "334,333,333",
  () => compareIqd([3000, 2500]).difference === 500,
  () => parseMimoNumber("۱۲۵۰۰") === 12500,
];
const calculationPassed = calculationChecks.filter((check) => {
  try { return check(); } catch { return false; }
}).length;

await fs.mkdir(historyDir, { recursive: true });
const files = (await fs.readdir(datasetDir)).filter((name) => name.endsWith(".jsonl")).sort();
if (!files.length) throw new Error("No Mimo JSONL datasets found. Run npm run mimo:dataset first.");

let total = 0;
let intentCorrect = 0;
let toolCorrect = 0;
const byIntent = {};
const byVariant = {};
const errors = [];
for (const file of files) {
  const lines = (await fs.readFile(path.join(datasetDir, file), "utf8")).split(/\r?\n/).filter(Boolean);
  if (lines.length < 40) errors.push(`${file}: only ${lines.length} rows (minimum 40)`);
  const seen = new Set();
  for (let index = 0; index < lines.length; index += 1) {
    const row = JSON.parse(lines[index]);
    if (!row.q || !row.expected_intent || !variants.has(row.variant)) {
      errors.push(`${file}:${index + 1}: invalid required fields/variant`);
      continue;
    }
    if (seen.has(row.q)) errors.push(`${file}:${index + 1}: duplicate question`);
    seen.add(row.q);
    const actual = classifyMimoIntent(row.q);
    const intentOk = actual.intent === row.expected_intent;
    const expectedTool = row.expected_tool == null ? null : String(row.expected_tool);
    const toolOk = expectedTool == null
      ? actual.suggestedTools.length === 0
      : actual.suggestedTools.includes(expectedTool);
    total += 1;
    intentCorrect += intentOk ? 1 : 0;
    toolCorrect += toolOk ? 1 : 0;
    add(byIntent, row.expected_intent, intentOk, toolOk);
    add(byVariant, row.variant, intentOk, toolOk);
    if ((!intentOk || !toolOk) && errors.length < 100) {
      errors.push(`${file}:${index + 1}: expected ${row.expected_intent}/${expectedTool ?? "none"}, got ${actual.intent}/${actual.suggestedTools.join(",") || "none"}`);
    }
  }
}

const timestamp = new Date().toISOString();
const result = {
  schemaVersion: 1,
  timestamp,
  dataset: { files: files.length, total, integrityErrors: errors.filter((e) => /only|invalid|duplicate/.test(e)).length },
  metrics: {
    intentAccuracy: ratio(intentCorrect, total),
    toolRoutingAccuracy: ratio(toolCorrect, total),
    byIntent: finish(byIntent),
    byVariant: finish(byVariant),
    answerAssertions: { status: "unmeasured", evaluated: 0, reason: "offline classifier evaluation does not generate model answers" },
    hallucinationRate: { status: "unmeasured", reason: "grounded visible-answer validator is not implemented yet" },
    calculations: { status: calculationPassed === calculationChecks.length ? "passed" : "failed", passed: calculationPassed, total: calculationChecks.length, passRate: ratio(calculationPassed, calculationChecks.length) },
    voice: { status: "unmeasured", reason: "requires callback instrumentation and physical acoustic evidence" },
  },
  failures: errors,
};

const priorFiles = (await fs.readdir(historyDir)).filter((name) => name.endsWith(".json")).sort();
if (priorFiles.length) {
  const previous = JSON.parse(await fs.readFile(path.join(historyDir, priorFiles.at(-1)), "utf8"));
  result.regression = {
    previous: priorFiles.at(-1),
    intentDelta: result.metrics.intentAccuracy - Number(previous?.metrics?.intentAccuracy || 0),
    toolDelta: result.metrics.toolRoutingAccuracy - Number(previous?.metrics?.toolRoutingAccuracy || 0),
  };
}

const stamp = timestamp.replace(/[:.]/g, "-");
const historyName = `${stamp}.json`;
await fs.writeFile(path.join(historyDir, historyName), `${JSON.stringify(result, null, 2)}\n`, "utf8");

const tableRows = Object.entries(result.metrics.byIntent)
  .map(([name, row]) => `| ${name} | ${row.total} | ${percent(row.intentAccuracy)} | ${percent(row.toolAccuracy)} |`)
  .join("\n");
const block = [
  "<!-- MIMO_EVAL_START -->",
  `## Latest deterministic evaluation — ${timestamp}`,
  "",
  `Dataset: ${files.length} files / ${total} questions. Intent accuracy: **${percent(result.metrics.intentAccuracy)}**. Suggested-tool accuracy: **${percent(result.metrics.toolRoutingAccuracy)}**.`,
  "",
  "| Intent | Cases | Intent | Tool |",
  "| --- | ---: | ---: | ---: |",
  tableRows,
  "",
  `Deterministic IQD calculations: **${calculationPassed}/${calculationChecks.length}**. Answer assertions, hallucination rate and acoustic voice metrics remain explicitly unmeasured; this run must not be used as evidence for them.`,
  "",
  `History: \`docs/mimo/eval_history/${historyName}\``,
  "<!-- MIMO_EVAL_END -->",
].join("\n");
let scoreboard = await fs.readFile(scoreboardPath, "utf8");
scoreboard = scoreboard.replace(/<!-- MIMO_EVAL_START -->[\s\S]*?<!-- MIMO_EVAL_END -->/u, block);
await fs.writeFile(scoreboardPath, scoreboard, "utf8");

console.log(JSON.stringify({
  timestamp,
  total,
  intentAccuracy: result.metrics.intentAccuracy,
  toolRoutingAccuracy: result.metrics.toolRoutingAccuracy,
  failures: errors.length,
  history: `docs/mimo/eval_history/${historyName}`,
}, null, 2));

const regressionFailed = result.regression && (
  result.regression.intentDelta < -0.02 || result.regression.toolDelta < -0.02
);
if (errors.length || calculationPassed !== calculationChecks.length || regressionFailed) process.exitCode = 1;

