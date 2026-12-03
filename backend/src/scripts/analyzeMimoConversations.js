import { canonicalizeMimoQuestion } from "../modules/mimo/mimo.learning.js";
import { classifyMimoIntent } from "../modules/mimo/mimo.intent.js";

// Read-only, privacy-preserving conversation audit. It never emits actor,
// conversation or turn identifiers, and suppresses unique questions.
const MIN_OCCURRENCES = 2;

if (process.argv.includes("--public") && process.env.DATABASE_PUBLIC_URL) {
  process.env.MIMO_DATABASE_URL = process.env.DATABASE_PUBLIC_URL;
}
const { mimoPool, mq } = await import("../config/mimo-db.js");
const { redactMimoText } = await import("../modules/mimo/mimo.store.js");

const result = await mq(`SELECT content_redacted
      FROM mimo_ai.message
      WHERE role = 'user'
        AND created_at >= NOW() - INTERVAL '180 days'
      ORDER BY created_at DESC
      LIMIT 20000`);

const groups = new Map();
for (const row of result.rows) {
  const redacted = redactMimoText(row.content_redacted);
  const canonical = canonicalizeMimoQuestion(redacted);
  if (!canonical || canonical.includes("[secret]") || canonical.length < 3) continue;
  const current = groups.get(canonical) || { count: 0, sample: redacted };
  current.count += 1;
  groups.set(canonical, current);
}

const repeated = [...groups.entries()]
  .filter(([, value]) => value.count >= MIN_OCCURRENCES)
  .map(([canonical, value]) => ({
    count: value.count,
    intent: classifyMimoIntent(value.sample).intent,
    canonical,
    sample: value.sample,
  }))
  .sort((a, b) => b.count - a.count || a.canonical.localeCompare(b.canonical, "ar"))
  .slice(0, 200);

const intents = {};
for (const row of repeated) intents[row.intent] = (intents[row.intent] || 0) + row.count;

console.log(JSON.stringify({
  scannedMessages: result.rowCount,
  repeatedQuestionGroups: repeated.length,
  intents,
  questions: repeated,
}, null, 2));
await mimoPool.end();
