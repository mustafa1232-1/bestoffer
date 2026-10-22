import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

import { classifyMimoIntent } from "../modules/mimo/mimo.intent.js";
import { contextualFallbackReply } from "../modules/mimo/mimo.controller.js";
import { applyCouponIqd, cartSubtotalIqd, compareIqd, groupedDeliveryIqd, parseMimoNumber, splitIqd } from "../modules/mimo/mimo.math.js";
import { normalizeMimoText } from "../modules/mimo/mimo.normalize.js";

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
const readJson = async (filePath) => {
  try { return JSON.parse(await fs.readFile(filePath, "utf8")); } catch { return null; }
};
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

async function collectLiveEvidence() {
  const names = (await fs.readdir(historyDir)).filter((name) => /^live-.*\.json$/u.test(name)).sort();
  const reports = (await Promise.all(names.map(async (name) => ({
    name,
    report: await readJson(path.join(historyDir, name)),
  })))).filter(({ report }) => report?.kind === "live_model");
  const full = reports.filter(({ report }) => report.filter == null).at(-1) || null;

  // Targeted reruns supersede older evidence for the same case. This measures
  // only the numeric live-claim scope implemented by mimo.grounding.js.
  const latestGroundingByCase = new Map();
  const latestFallbackByCase = new Map();
  for (const { name, report } of reports) {
    for (const item of report.cases || []) {
      if (item?.id && item?.grounding && Array.isArray(item.grounding.violations)) {
        latestGroundingByCase.set(item.id, { name, item });
      }
      if (item?.id && item?.fallback) latestFallbackByCase.set(item.id, { name, fallback: item.fallback });
    }
  }
  const groundingCases = [...latestGroundingByCase.values()];
  const groundingViolations = groundingCases.filter(({ item }) => item.grounding.violations.length > 0).length;
  const fallbackCases = [...latestFallbackByCase.values()];
  const fallbackPassed = fallbackCases.filter(({ fallback }) => fallback.passed).length;
  const fullCases = full?.report?.cases || [];
  const completedCases = fullCases.filter((item) => item.answer != null);
  const crashedCases = fullCases.filter((item) => item.answer == null);
  const qualityPassed = completedCases.filter((item) => item.passed).length;
  const derivedAvailability = full ? {
    completed: completedCases.length,
    crashed: crashedCases.length,
    rate: ratio(completedCases.length, fullCases.length),
    crashReasons: Object.fromEntries(Object.entries(crashedCases.reduce((counts, item) => {
      const reason = item.failures?.[0] || "CRASH unknown";
      counts[reason] = (counts[reason] || 0) + 1;
      return counts;
    }, {})).sort(([a], [b]) => a.localeCompare(b))),
  } : null;
  const derivedQuality = full ? {
    evaluated: completedCases.length,
    passed: qualityPassed,
    passRate: ratio(qualityPassed, completedCases.length),
  } : null;
  return {
    answerAssertions: full ? {
      status: "measured_from_latest_full_live_run",
      evaluated: Number(full.report.metrics?.cases || 0),
      passed: Number(full.report.metrics?.passed || 0),
      passRate: full.report.metrics?.answerAssertionPassRate ?? null,
      timestamp: full.report.timestamp,
      source: `docs/mimo/eval_history/${full.name}`,
      availability: full.report.metrics?.availability || derivedAvailability,
      qualityWhenAvailable: full.report.metrics?.qualityWhenAvailable || derivedQuality,
    } : { status: "unmeasured", evaluated: 0, reason: "no full live-model report exists" },
    hallucinationRate: groundingCases.length ? {
      status: "measured_for_latest_numeric_live_claim_evidence",
      evaluated: groundingCases.length,
      violations: groundingViolations,
      rate: ratio(groundingViolations, groundingCases.length),
      scope: "visible numeric price/fee/ETA/time/rating claims for live app intents; latest report per case",
    } : { status: "unmeasured", evaluated: 0, reason: "no live grounding evidence exists" },
    fallbackRecovery: fallbackCases.length ? {
      status: "measured_from_injected_provider_failures",
      evaluated: fallbackCases.length,
      passed: fallbackPassed,
      passRate: ratio(fallbackPassed, fallbackCases.length),
      scope: "code-derived contextual fallback after a provider crash; latest report per case",
    } : { status: "unmeasured", evaluated: 0, reason: "no provider-crash fallback evidence exists" },
  };
}

await fs.mkdir(historyDir, { recursive: true });
const files = (await fs.readdir(datasetDir)).filter((name) => name.endsWith(".jsonl")).sort();
if (!files.length) throw new Error("No Mimo JSONL datasets found. Run npm run mimo:dataset first.");

let total = 0;
let intentCorrect = 0;
let toolCorrect = 0;
const byIntent = {};
const byVariant = {};
const errors = [];
const outageCases = [];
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
    if (Array.isArray(row.outage_expected_contains)) {
      const fallback = contextualFallbackReply(row.q, "ar");
      const text = String(fallback.text || "");
      const normalizedText = normalizeMimoText(text);
      const sections = (fallback.ui || []).filter((item) => item.type === "open_section").map((item) => item.section);
      const failures = [];
      if (!fallback.contextual) failures.push("not contextual");
      for (const expected of row.outage_expected_contains) {
        if (!normalizedText.includes(normalizeMimoText(expected))) failures.push(`missing ${expected}`);
      }
      for (const forbidden of row.outage_must_not || []) {
        if (normalizedText.includes(normalizeMimoText(forbidden))) failures.push(`forbidden ${forbidden}`);
      }
      if (row.outage_expected_section && !sections.includes(row.outage_expected_section)) {
        failures.push(`missing section ${row.outage_expected_section}`);
      }
      outageCases.push({
        question: row.q,
        variant: row.variant,
        passed: failures.length === 0,
        failures,
        section: sections[0] || null,
        sourceTool: fallback.sourceTool || null,
      });
      if (failures.length && errors.length < 100) {
        errors.push(`${file}:${index + 1}: outage fallback ${failures.join(", ")}`);
      }
    }
  }
}

const liveEvidence = await collectLiveEvidence();
const voiceBucket = byVariant.voice_transcript || buckets();
const outagePassed = outageCases.filter((item) => item.passed).length;

const timestamp = new Date().toISOString();
const result = {
  schemaVersion: 1,
  kind: "deterministic_and_available_evidence",
  timestamp,
  dataset: { files: files.length, total, integrityErrors: errors.filter((e) => /only|invalid|duplicate/.test(e)).length },
  metrics: {
    intentAccuracy: ratio(intentCorrect, total),
    toolRoutingAccuracy: ratio(toolCorrect, total),
    byIntent: finish(byIntent),
    byVariant: finish(byVariant),
    answerAssertions: liveEvidence.answerAssertions,
    hallucinationRate: liveEvidence.hallucinationRate,
    fallbackRecovery: liveEvidence.fallbackRecovery,
    deterministicOutageFallback: {
      status: outageCases.length ? "measured" : "unmeasured",
      evaluated: outageCases.length,
      passed: outagePassed,
      passRate: ratio(outagePassed, outageCases.length),
      scope: "code-derived contextual fallback text, forbidden claims and section navigation while AI providers are unavailable",
      cases: outageCases,
    },
    calculations: { status: calculationPassed === calculationChecks.length ? "passed" : "failed", passed: calculationPassed, total: calculationChecks.length, passRate: ratio(calculationPassed, calculationChecks.length) },
    voice: {
      status: "partially_measured",
      transcriptCases: voiceBucket.total,
      transcriptIntentAccuracy: ratio(voiceBucket.intentCorrect, voiceBucket.total),
      transcriptToolAccuracy: ratio(voiceBucket.toolCorrect, voiceBucket.total),
      callbackTiming: "instrumented_in_app",
      acousticLatency: "unmeasured_requires_physical_device",
      acousticSttAccuracy: "unmeasured_requires_consented_audio",
    },
  },
  failures: errors,
};

const priorCandidates = (await fs.readdir(historyDir)).filter((name) => !name.startsWith("live-") && name.endsWith(".json")).sort();
const priorReports = (await Promise.all(priorCandidates.map(async (name) => ({ name, report: await readJson(path.join(historyDir, name)) }))))
  .filter(({ report }) => Number.isFinite(report?.metrics?.intentAccuracy) && Number.isFinite(report?.metrics?.toolRoutingAccuracy));
if (priorReports.length) {
  const { name: previousName, report: previous } = priorReports.at(-1);
  result.regression = {
    previous: previousName,
    intentDelta: result.metrics.intentAccuracy - previous.metrics.intentAccuracy,
    toolDelta: result.metrics.toolRoutingAccuracy - previous.metrics.toolRoutingAccuracy,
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
  `Deterministic IQD calculations: **${calculationPassed}/${calculationChecks.length}**. Latest full live answer assertions: **${liveEvidence.answerAssertions.passed ?? 0}/${liveEvidence.answerAssertions.evaluated} (${percent(liveEvidence.answerAssertions.passRate)})**${liveEvidence.answerAssertions.timestamp ? ` from ${liveEvidence.answerAssertions.timestamp}` : ""}.`,
  `Live availability: **${liveEvidence.answerAssertions.availability?.completed ?? 0}/${liveEvidence.answerAssertions.evaluated} (${percent(liveEvidence.answerAssertions.availability?.rate)})**. Answer quality when a response completed: **${liveEvidence.answerAssertions.qualityWhenAvailable?.passed ?? 0}/${liveEvidence.answerAssertions.qualityWhenAvailable?.evaluated ?? 0} (${percent(liveEvidence.answerAssertions.qualityWhenAvailable?.passRate)})**.`,
  "",
  `Latest-per-case numeric grounding evidence: **${liveEvidence.hallucinationRate.violations ?? 0}/${liveEvidence.hallucinationRate.evaluated} violations (${percent(liveEvidence.hallucinationRate.rate)})** in its stated limited scope. Voice transcripts: **${voiceBucket.intentCorrect}/${voiceBucket.total} intent** and **${voiceBucket.toolCorrect}/${voiceBucket.total} tool**; physical acoustic latency and STT accuracy remain unmeasured.`,
  `Injected provider-failure fallback recovery: **${liveEvidence.fallbackRecovery.passed ?? 0}/${liveEvidence.fallbackRecovery.evaluated} (${percent(liveEvidence.fallbackRecovery.passRate)})** in its stated limited scope.`,
  `Deterministic provider-outage suite: **${outagePassed}/${outageCases.length} (${percent(ratio(outagePassed, outageCases.length))})** for contextual text, forbidden claims and section navigation.`,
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
  answerAssertions: result.metrics.answerAssertions,
  hallucinationRate: result.metrics.hallucinationRate,
  fallbackRecovery: result.metrics.fallbackRecovery,
  deterministicOutageFallback: {
    status: result.metrics.deterministicOutageFallback.status,
    evaluated: result.metrics.deterministicOutageFallback.evaluated,
    passed: result.metrics.deterministicOutageFallback.passed,
    passRate: result.metrics.deterministicOutageFallback.passRate,
  },
  calculations: result.metrics.calculations,
  voice: result.metrics.voice,
  regression: result.regression || null,
  failures: errors.length,
  history: `docs/mimo/eval_history/${historyName}`,
}, null, 2));

const regressionFailed = result.regression && (
  result.regression.intentDelta < -0.02 || result.regression.toolDelta < -0.02
);
if (errors.length || calculationPassed !== calculationChecks.length || regressionFailed) process.exitCode = 1;

