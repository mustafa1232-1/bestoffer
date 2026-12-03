import assert from "node:assert/strict";
import test from "node:test";

import { deleteMimoAnswerMemory, isMimoCacheEligible, listMimoAnswerMemory, listMimoKnowledgeGaps, mimoSourceTrust, purgeMimoUserData, rankMimoCachedRows, rateMimoCachedAnswer, redactMimoText, recordMimoKnowledgeGap, reviewMimoAnswerMemory, reviewMimoKnowledgeGap, sanitizeMimoCacheUi } from "../modules/mimo/mimo.store.js";
import { analyzeMimoLearning, canonicalizeMimoQuestion, isMimoTimeSensitive, mimoLearningScope, mimoLearningTtlDays, structureMimoAnswer } from "../modules/mimo/mimo.learning.js";

test("Mimo canonicalizes Iraqi question wording and explains learned answers", () => {
  assert.equal(canonicalizeMimoQuestion("عمو ميمو شنو عاصمة العراق؟"), "عاصمه العراق");
  const learned = analyzeMimoLearning({
    question: "شنو عاصمة العراق؟",
    answer: "عاصمة العراق هي بغداد.",
    tools: [],
  });
  assert.equal(learned.intent, "general_question");
  assert.equal(learned.version, 4);
  assert.equal(learned.reusable, true);
  assert.equal(learned.sourceKind, "model_reasoning");
  assert.ok(learned.concepts.includes("العراق"));
  assert.deepEqual(learned.answerParts, ["عاصمة العراق هي بغداد."]);
  assert.deepEqual(learned.answerStructure, [{ role: "conclusion", text: "عاصمة العراق هي بغداد." }]);
  assert.match(learned.rationale, /فهم السؤال/);
});

test("Mimo stores visible answer roles without hidden chain-of-thought", () => {
  const structured = structureMimoAnswer(
    "الاتصال ضعيف. لأن سرعة الشبكة منخفضة. جرّب تبدّل إلى الواي فاي. لكن افحص الشبكة قبل ما تحكم.",
  );
  assert.deepEqual(structured.map((part) => part.role), [
    "conclusion",
    "support",
    "action",
    "caveat",
  ]);
  assert.ok(structured.every((part) => !Object.hasOwn(part, "reasoning")));
});

test("Iraqi normalization understands dialect but never drops negation", () => {
  assert.equal(canonicalizeMimoQuestion('ليش الموبايل ما يشتغل هسه؟'), 'هاتف لا يعمل الان');
  assert.equal(canonicalizeMimoQuestion('ما هي عاصمة العراق؟'), 'عاصمه العراق');
  assert.equal(canonicalizeMimoQuestion('العراق عاصمته شنو؟'), 'العراق عاصمه');
  assert.notEqual(
    canonicalizeMimoQuestion('الخدمة ما تشتغل'),
    canonicalizeMimoQuestion('الخدمة تشتغل'),
  );
});

test("Mimo never promotes uncertain or time-sensitive replies into reusable knowledge", () => {
  const uncertain = analyzeMimoLearning({
    question: "شكد سعر الدولار اليوم؟",
    answer: "يمكن 1500 دينار.",
  });
  assert.equal(uncertain.reusable, false);
  assert.ok(uncertain.qualityFlags.includes('uncertain'));
  assert.ok(uncertain.qualityFlags.includes('time_sensitive'));
  assert.match(uncertain.rationale, /تتغير مع الوقت/u);
  assert.equal(analyzeMimoLearning({
    question: "شنو رمز الدخول؟",
    answer: "رمز الدخول 1234",
  }).reusable, false);
  const approximate = analyzeMimoLearning({
    question: 'كم تستغرق دورة الأرض حول الشمس؟',
    answer: 'تقريباً سنة واحدة.',
  });
  assert.equal(approximate.reusable, true);
  assert.ok(approximate.qualityFlags.includes('approximate'));
  assert.ok(approximate.confidence < 0.9);
});

test("time sensitivity distinguishes price education from a live price lookup", () => {
  assert.equal(isMimoTimeSensitive("شلون احسب سعر الوحدة؟"), false);
  assert.equal(isMimoTimeSensitive("كيف أحسب السعر بعد الخصم؟"), false);
  assert.equal(isMimoTimeSensitive("شنو معنى كلمة متوفر؟"), true);
  assert.equal(isMimoTimeSensitive("شكد سعر الدولار؟"), true);
  assert.equal(isMimoTimeSensitive("سعر الذهب اليوم شكد؟"), true);
  assert.equal(isMimoTimeSensitive("وين طلبي؟"), true);
  assert.equal(isMimoTimeSensitive("من هو رئيس الوزراء؟"), true);
  assert.equal(isMimoTimeSensitive("شنو عاصمة العراق؟", "عاصمة العراق هي بغداد."), false);
});

test("identity and precise location are redacted and never enter reusable learning", () => {
  const redacted = redactMimoText(
    'رقم البطاقة الوطنية A123456789 وموقعي 33.315241, 44.366067',
  );
  assert.equal(redacted.includes('A123456789'), false);
  assert.equal(redacted.includes('33.315241'), false);
  assert.match(redacted, /\[ID\]/u);
  assert.match(redacted, /\[LOCATION\]/u);
  assert.equal(isMimoCacheEligible('اسمي علي واني ساكن ببغداد'), false);
  assert.equal(isMimoCacheEligible('my address is 10 Example Street'), false);
  assert.equal(isMimoCacheEligible('ليش يصير ليل ونهار؟'), true);
});

test("unverified model answers stay private while grounded knowledge can be shared", () => {
  assert.equal(mimoLearningScope({ sourceKind: "model_reasoning" }), "user");
  assert.equal(mimoLearningScope({ sourceKind: "web_grounded", evidenceVerified: false }), "user");
  assert.equal(mimoLearningScope({ sourceKind: "web_grounded", evidenceVerified: true }), "global");
  assert.equal(mimoLearningScope({ sourceKind: "learned_knowledge" }), "global");
  assert.equal(mimoLearningScope({ sourceKind: "curated_foundation" }), "global");
  assert.equal(mimoLearningScope({ sourceKind: "admin_reviewed" }), "global");
  assert.equal(mimoLearningScope({ sourceKind: "web_grounded", evidenceVerified: true }, { personalized: true }), "user");
});

test("Mimo cache lifetime follows freshness and evidence quality", () => {
  assert.equal(mimoLearningTtlDays({ reusable: false, sourceKind: "model_reasoning" }), 0);
  assert.equal(mimoLearningTtlDays({ reusable: true, timeSensitive: true, sourceKind: "web_grounded" }), 0);
  assert.equal(mimoLearningTtlDays({ reusable: true, sourceKind: "app_database" }), 1);
  assert.equal(mimoLearningTtlDays({ reusable: true, sourceKind: "web_grounded", evidenceVerified: false }), 7);
  assert.equal(mimoLearningTtlDays({ reusable: true, sourceKind: "web_grounded", evidenceVerified: true }), 30);
  assert.equal(mimoLearningTtlDays({ reusable: true, sourceKind: "learned_knowledge" }), 180);
  assert.equal(mimoLearningTtlDays({ reusable: true, sourceKind: "admin_reviewed" }), 365);
  assert.equal(mimoLearningTtlDays({ reusable: true, sourceKind: "admin_reviewed" }, { maximum: 10 }), 10);
});

test("web answers are grounded only when a valid citation is actually present", () => {
  const ungrounded = analyzeMimoLearning({
    question: 'شنو سبب الظاهرة؟',
    answer: 'هذا جواب بلا مصدر.',
    tools: ['web_search'],
    sources: [],
  });
  assert.equal(ungrounded.sourceKind, 'model_reasoning');
  assert.deepEqual(ungrounded.evidence, []);

  const grounded = analyzeMimoLearning({
    question: 'شنو سبب الظاهرة؟',
    answer: 'هذا جواب موثق.',
    tools: ['web_search'],
    sources: [
      { title: 'مصدر رسمي', url: 'https://example.org/fact' },
      { title: 'رابط خطر', url: 'javascript:alert(1)' },
    ],
  });
  assert.equal(grounded.sourceKind, 'web_grounded');
  assert.equal(grounded.evidenceVerified, false);
  assert.equal(grounded.globallyShareable, false);
  assert.deepEqual(grounded.evidence, [
    { title: 'مصدر رسمي', url: 'https://example.org/fact' },
  ]);
  assert.deepEqual(grounded.toolsUsed, ['web_search']);
  assert.equal(analyzeMimoLearning({
    question: 'شنو سبب الظاهرة؟',
    answer: 'جواب سبق توثيقه.',
    source: 'web_grounded',
    sources: [{ title: 'Official', url: 'https://example.org/source' }],
  }).sourceKind, 'web_grounded');
  const independentlyGrounded = analyzeMimoLearning({
    question: 'شنو سبب الظاهرة؟',
    answer: 'جواب تؤيده مصادر مستقلة.',
    tools: ['web_search'],
    sources: [
      { title: 'One', url: 'https://example.org/source' },
      { title: 'Two', url: 'https://example.net/source' },
    ],
  });
  assert.equal(independentlyGrounded.evidenceVerified, true);
  assert.equal(independentlyGrounded.globallyShareable, true);
  assert.equal(mimoLearningScope(independentlyGrounded), 'global');
  const sameOrganization = analyzeMimoLearning({
    question: 'شنو سبب الظاهرة؟',
    answer: 'جواب من صفحتين لنفس الموقع.',
    tools: ['web_search'],
    sources: [
      { title: 'News', url: 'https://news.example.org/source' },
      { title: 'Research', url: 'https://research.example.org/source' },
    ],
  });
  assert.deepEqual(sameOrganization.evidenceDomains, ['example.org']);
  assert.equal(sameOrganization.evidenceVerified, false);
  const official = analyzeMimoLearning({
    question: 'شنو المعلومة الرسمية؟',
    answer: 'جواب من موقع حكومي.',
    tools: ['web_search'],
    sources: [{ title: 'Official', url: 'https://data.gov.iq/fact' }],
  });
  assert.equal(official.evidenceVerified, true);
});

test("cached source cards retain safe evidence and drop executable links", () => {
  assert.deepEqual(sanitizeMimoCacheUi([
    {
      type: 'sources',
      items: [
        { title: 'Official', url: 'https://example.org/report' },
        { title: 'Unsafe', url: 'javascript:alert(1)' },
      ],
    },
    { type: 'mood', mood: 'happy', injected: true },
    { type: 'products', items: [{ id: 1 }] },
  ]), [
    {
      type: 'sources',
      items: [{ title: 'Official', url: 'https://example.org/report' }],
    },
    { type: 'mood', mood: 'happy' },
  ]);
});

test("concept recall understands paraphrases but keeps intents separated", () => {
  const rows = [{
    id: 9,
    actor_ref: null,
    intent: "general_question",
    keywords: ["عاصمه", "العراق"],
    concepts: ["عاصمه", "العراق", "بغداد"],
    confidence: 0.96,
  }];
  const match = rankMimoCachedRows(rows, {
    queryWords: ["مركز", "العراق"],
    queryConcepts: ["عاصمه", "العراق"],
    queryIntent: "general_question",
  });
  assert.equal(match?.id, 9);
  assert.equal(match?.match, "concepts");
  assert.equal(rankMimoCachedRows(rows, {
    queryWords: ["العراق"],
    queryConcepts: ["عاصمه", "العراق"],
    queryIntent: "order_status_eta",
  }), null);
});

test("keyword recall accepts a close paraphrase without requiring an embedding", () => {
  const out = rankMimoCachedRows(
    [
      {
        id: 1,
        actor_ref: null,
        keywords: ["واجب", "رياضيات", "كسور"],
        answer_redacted: "جواب محفوظ",
      },
    ],
    { queryWords: ["واجب", "كسور"] }
  );
  assert.equal(out?.id, 1);
  assert.equal(out?.match, "keywords");
});

test("keyword recall rejects weak overlap and another user's personalized answer", () => {
  const out = rankMimoCachedRows(
    [
      { id: 1, actor_ref: "actor-other", keywords: ["واجب", "كسور"] },
      { id: 2, actor_ref: null, keywords: ["واجب", "فيزياء", "جامعي"] },
    ],
    { queryWords: ["واجب", "كسور"], actorRef: "actor-current" }
  );
  assert.equal(out, null);
});

test("semantic recall requires the same embedding model and a strong score", () => {
  const rows = [
    { id: 1, actor_ref: null, keywords: [], embedding: [1, 0], embedding_model: "model-a" },
  ];
  assert.equal(
    rankMimoCachedRows(rows, {
      queryWords: ["سؤال", "مختلف"],
      embedding: { vector: [1, 0], model: "model-b" },
    }),
    null
  );
  const out = rankMimoCachedRows(rows, {
    queryWords: ["سؤال", "مختلف"],
    embedding: { vector: [0.99, 0.01], model: "model-a" },
  });
  assert.equal(out?.id, 1);
  assert.equal(out?.match, "semantic");
});

test("reviewed global truth outranks an older private model answer", () => {
  assert.ok(mimoSourceTrust('admin_reviewed') > mimoSourceTrust('model_reasoning'));
  const best = rankMimoCachedRows(
    [
      {
        id: 1,
        actor_ref: 'actor-current',
        source_kind: 'model_reasoning',
        confidence: 0.9,
        keywords: ['عاصمه', 'العراق'],
        concepts: ['عاصمه', 'العراق'],
      },
      {
        id: 2,
        actor_ref: null,
        source_kind: 'admin_reviewed',
        confidence: 0.99,
        keywords: ['عاصمه', 'العراق'],
        concepts: ['عاصمه', 'العراق'],
      },
    ],
    {
      queryWords: ['عاصمه', 'العراق'],
      queryConcepts: ['عاصمه', 'العراق'],
      queryIntent: 'general_question',
      actorRef: 'actor-current',
    },
  );
  assert.equal(best?.id, 2);
});

test("semantic cache never crosses from a positive question into a negated one", () => {
  const rows = [{
    id: 31,
    actor_ref: null,
    intent: 'general_question',
    canonical_question: 'الخدمه تعمل',
    keywords: ['الخدمه', 'تعمل'],
    concepts: ['الخدمه', 'تعمل'],
    confidence: 0.99,
    source_kind: 'admin_reviewed',
  }];
  assert.equal(rankMimoCachedRows(rows, {
    queryWords: ['الخدمه', 'تعمل'],
    queryConcepts: ['الخدمه', 'تعمل'],
    queryIntent: 'general_question',
    queryPolarity: 'negative',
  }), null);
  assert.equal(rankMimoCachedRows(rows, {
    queryWords: ['الخدمه', 'تعمل'],
    queryConcepts: ['الخدمه', 'تعمل'],
    queryIntent: 'general_question',
    queryPolarity: 'positive',
  })?.id, 31);
});

test("feedback targets the semantic cache id while enforcing actor scope", async () => {
  const calls = [];
  const updated = await rateMimoCachedAnswer(
    {
      userId: 7,
      question: 'صياغة مختلفة',
      rating: 'down',
      cacheId: 81,
      reason: 'incorrect',
    },
    {
      ensure: async () => {},
      actorRefFor: () => 'actor-7',
      query: async (sql, params) => {
        calls.push({ sql: String(sql), params });
        return { rowCount: 1 };
      },
    },
  );
  assert.equal(updated, true);
  assert.match(calls[0].sql, /WHERE id = \$1 AND \(actor_ref IS NULL OR actor_ref = \$2\)/u);
  assert.deepEqual(calls[0].params, [81, 'actor-7', 0, 1, true, 'incorrect']);
  assert.match(calls[0].sql, /WHEN \$5::boolean AND actor_ref IS NOT NULL THEN 'review'/u);
  assert.match(calls[0].sql, /feedback_reasons/u);
});

test("requesting a human marks a cached answer for review immediately", async () => {
  const calls = [];
  await rateMimoCachedAnswer(
    { userId: 7, question: "ما فهمني", rating: "down", cacheId: 91, reason: "need_human" },
    {
      ensure: async () => {},
      actorRefFor: () => "actor-7",
      query: async (sql, params) => { calls.push({ sql, params }); return { rowCount: 1 }; },
    },
  );
  assert.deepEqual(calls[0].params, [91, "actor-7", 0, 1, true, "need_human"]);
  assert.match(calls[0].sql, /status = CASE/u);
});

test("live-answer feedback falls back to the normalized question", async () => {
  const calls = [];
  await rateMimoCachedAnswer(
    { userId: 8, question: 'شنو عاصمة العراق؟', rating: 'up' },
    {
      ensure: async () => {},
      actorRefFor: () => 'actor-8',
      query: async (sql, params) => {
        calls.push({ sql: String(sql), params });
        return { rowCount: 1 };
      },
    },
  );
  assert.match(calls[0].sql, /normalized_question = \$1/u);
  assert.deepEqual(calls[0].params.slice(1), ['actor-8', 1, 0, false, null]);
});

test("account deletion purges user-scoped rows from the dedicated Mimo database", async () => {
  const calls = [];
  let released = false;
  const client = {
    async query(sql, params = []) {
      calls.push({ sql: String(sql), params });
      if (/DELETE FROM mimo_ai\.message/.test(sql)) return { rowCount: 4 };
      if (/DELETE FROM mimo_ai\.conversation/.test(sql)) return { rowCount: 2 };
      if (/DELETE FROM mimo_ai\.answer_cache/.test(sql)) return { rowCount: 3 };
      return { rowCount: 0 };
    },
    release() {
      released = true;
    },
  };
  let ensured = false;
  const out = await purgeMimoUserData(42, {
    ensure: async () => {
      ensured = true;
    },
    pool: { connect: async () => client },
    actorRefFor: (id) => `actor-${id}`,
  });

  assert.equal(ensured, true);
  assert.deepEqual(out, { conversations: 2, messages: 4, cachedAnswers: 3 });
  assert.equal(released, true);
  assert.equal(calls[0].sql, "BEGIN");
  assert.equal(calls.at(-1).sql, "COMMIT");
  assert.equal(calls.filter((call) => call.params[0] === "actor-42").length, 3);
});

test("Mimo purge rolls back and releases its connection after a database error", async () => {
  const calls = [];
  let released = false;
  const client = {
    async query(sql) {
      calls.push(String(sql));
      if (/DELETE FROM mimo_ai\.message/.test(sql)) throw new Error("database unavailable");
      return { rowCount: 0 };
    },
    release() {
      released = true;
    },
  };

  await assert.rejects(
    purgeMimoUserData(7, {
      ensure: async () => {},
      pool: { connect: async () => client },
      actorRefFor: () => "actor-7",
    }),
    /database unavailable/
  );
  assert.deepEqual(calls, ["BEGIN", "DELETE FROM mimo_ai.message WHERE actor_ref = $1", "ROLLBACK"]);
  assert.equal(released, true);
});

test("Mimo purge rejects invalid account ids before touching either database", async () => {
  let touched = false;
  await assert.rejects(
    purgeMimoUserData("not-an-id", {
      ensure: async () => {
        touched = true;
      },
    }),
    /valid user id/
  );
  assert.equal(touched, false);
});

test("admin lists only redacted global or reviewable answer memory", async () => {
  const calls = [];
  const rows = [{ id: 1, question: "سؤال", answer: "جواب", scope: "global" }];
  const out = await listMimoAnswerMemory(
    { status: "review", search: "سؤال", limit: 500, offset: -4 },
    {
      ensure: async () => {},
      query: async (sql, params) => {
        calls.push({ sql: String(sql), params });
        return { rows };
      },
    }
  );
  assert.deepEqual(out, rows);
  assert.match(calls[0].sql, /actor_ref IS NULL OR status = 'review'/);
  assert.match(calls[0].sql, /answerStructure.*answer_structure/);
  assert.doesNotMatch(calls[0].sql, /SELECT[^]*actor_ref AS/u);
  assert.equal(calls[0].params[0], "review");
  assert.equal(calls[0].params[3], 100);
  assert.equal(calls[0].params[4], 0);
});

test("admin review rebuilds concepts and marks the answer as reviewed", async () => {
  const calls = [];
  const query = async (sql, params) => {
    calls.push({ sql: String(sql), params });
    if (/^SELECT id, lang/u.test(String(sql).trim())) {
      return { rows: [{ id: 7, lang: "ar", question_redacted: "شنو عاصمة العراق", answer_redacted: "قديم", status: "review" }] };
    }
    return { rows: [{ id: 7, answer: params[1], status: params[2], source_kind: "admin_reviewed" }] };
  };
  const item = await reviewMimoAnswerMemory(
    7,
    { status: "active", answer: "عاصمة العراق هي بغداد." },
    { ensure: async () => {}, query }
  );
  assert.equal(item.source_kind, "admin_reviewed");
  assert.equal(calls[1].params[1], "عاصمة العراق هي بغداد.");
  assert.ok(calls[1].params[5].includes("العراق"));
  assert.match(calls[1].params[7], /راجع الأدمن/);
});

test("admin deletion validates ids and reports whether a row was removed", async () => {
  let called = false;
  assert.equal(await deleteMimoAnswerMemory("bad", { ensure: async () => {}, query: async () => { called = true; } }), false);
  assert.equal(called, false);
  assert.equal(await deleteMimoAnswerMemory(8, {
    ensure: async () => {},
    query: async () => ({ rowCount: 1 }),
  }), true);
});

test("knowledge gaps are redacted, normalized and aggregated without storing identity", async () => {
  const calls = [];
  const out = await recordMimoKnowledgeGap(
    {
      question: "Contact me on 07730111111 or test@example.com and explain gravity",
      lang: "en",
      errorCode: "MIMO_PROVIDER_UNAVAILABLE",
    },
    {
      ensure: async () => {},
      query: async (sql, params) => {
        calls.push({ sql: String(sql), params });
        return { rows: [{ id: 12, status: "open", occurrences: 2 }] };
      },
    }
  );

  assert.deepEqual(out, { id: 12, status: "open", occurrences: 2 });
  assert.match(calls[0].sql, /ON CONFLICT \(question_hash, lang\) DO UPDATE/u);
  assert.equal(calls[0].params[1].includes("07730111111"), false);
  assert.equal(calls[0].params[1].includes("test@example.com"), false);
  assert.match(calls[0].params[1], /\[PHONE\]/u);
  assert.match(calls[0].params[1], /\[EMAIL\]/u);
  assert.equal(calls[0].params[6], "open");
  assert.equal(calls[0].params[7], null);
});

test("knowledge gaps keep AI answers as candidates until a grounded source resolves them", async () => {
  const statuses = [];
  const query = async (_sql, params) => {
    statuses.push({ status: params[6], answer: params[7], source: params[8] });
    return { rows: [{ id: statuses.length, status: params[6], occurrences: 1 }] };
  };

  await recordMimoKnowledgeGap(
    {
      question: "Why is the sky blue?",
      lang: "en",
      candidateAnswer: "A model-generated explanation",
      candidateSource: "model_reasoning",
    },
    { ensure: async () => {}, query }
  );
  await recordMimoKnowledgeGap(
    {
      question: "Why is the sky blue?",
      lang: "en",
      candidateAnswer: "A grounded explanation",
      candidateSource: "web_grounded",
      resolved: true,
    },
    { ensure: async () => {}, query }
  );

  assert.deepEqual(statuses, [
    { status: "candidate", answer: "A model-generated explanation", source: "model_reasoning" },
    { status: "resolved", answer: "A grounded explanation", source: "web_grounded" },
  ]);
});

test("an unverified later candidate cannot overwrite a resolved knowledge gap", async () => {
  let sql = '';
  await recordMimoKnowledgeGap(
    {
      question: 'Why is the sky blue?',
      lang: 'en',
      candidateAnswer: 'Unverified later answer',
      candidateSource: 'model_reasoning',
    },
    {
      ensure: async () => {},
      query: async (statement) => {
        sql = String(statement);
        return { rows: [{ id: 2, status: 'resolved', occurrences: 4 }] };
      },
    },
  );
  assert.match(sql, /knowledge_gap\.status = 'resolved' AND EXCLUDED\.status <> 'resolved'/u);
  assert.match(sql, /THEN mimo_ai\.knowledge_gap\.candidate_answer/u);
  assert.match(sql, /THEN mimo_ai\.knowledge_gap\.candidate_source/u);
});

test("Iraqi and formal paraphrases share one canonical knowledge-gap hash", async () => {
  const hashes = [];
  const query = async (_sql, params) => {
    hashes.push(params[3]);
    return { rows: [{ id: hashes.length, status: 'open', occurrences: hashes.length }] };
  };
  await recordMimoKnowledgeGap(
    { question: 'عمو ميمو شنو عاصمة العراق؟', lang: 'ar' },
    { ensure: async () => {}, query },
  );
  await recordMimoKnowledgeGap(
    { question: 'ما هي عاصمة العراق؟', lang: 'ar' },
    { ensure: async () => {}, query },
  );
  await recordMimoKnowledgeGap(
    { question: 'العراق عاصمته شنو؟', lang: 'ar' },
    { ensure: async () => {}, query },
  );
  assert.equal(hashes.length, 3);
  assert.equal(hashes[0], hashes[1]);
  assert.equal(hashes[1], hashes[2]);
});

test("positive and negated questions never share a knowledge-gap hash", async () => {
  const hashes = [];
  const query = async (_sql, params) => {
    hashes.push(params[3]);
    return { rows: [{ id: hashes.length, status: 'open', occurrences: 1 }] };
  };
  await recordMimoKnowledgeGap(
    { question: 'الخدمة تشتغل', lang: 'ar' },
    { ensure: async () => {}, query },
  );
  await recordMimoKnowledgeGap(
    { question: 'الخدمة ما تشتغل', lang: 'ar' },
    { ensure: async () => {}, query },
  );
  assert.notEqual(hashes[0], hashes[1]);
});

test("knowledge gaps ignore empty or too-short questions before querying", async () => {
  let queried = false;
  const result = await recordMimoKnowledgeGap(
    { question: "ok", lang: "en" },
    {
      ensure: async () => {},
      query: async () => {
        queried = true;
        return { rows: [] };
      },
    }
  );
  assert.equal(result, null);
  assert.equal(queried, false);
});

test("admin knowledge gaps are prioritized by open status and occurrence count", async () => {
  const calls = [];
  const rows = [{ id: 4, question: "A repeated question", occurrences: 8, status: "open" }];
  const result = await listMimoKnowledgeGaps(
    { status: "open", search: "repeated", limit: 999 },
    {
      ensure: async () => {},
      query: async (sql, params) => {
        calls.push({ sql: String(sql), params });
        return { rows };
      },
    }
  );
  assert.deepEqual(result, rows);
  assert.match(calls[0].sql, /occurrences DESC/u);
  assert.deepEqual(calls[0].params, ["open", "repeated", 100, 0]);
});

test("admin-resolved knowledge gaps become globally reviewed answer memory", async () => {
  const calls = [];
  const query = async (sql, params) => {
    calls.push({ sql: String(sql), params });
    if (/^SELECT id, lang, question_redacted/u.test(String(sql).trim())) {
      return { rows: [{
        id: 5,
        lang: "en",
        question_redacted: "Why is the sky blue?",
        normalized_question: "why is the sky blue",
        question_hash: "a".repeat(64),
        candidate_answer: "Old candidate",
        status: "candidate",
      }] };
    }
    if (/^UPDATE mimo_ai\.knowledge_gap/u.test(String(sql).trim())) {
      return { rows: [{ id: 5, status: "resolved", candidate_answer: params[2] }] };
    }
    return { rows: [], rowCount: 1 };
  };
  const item = await reviewMimoKnowledgeGap(
    5,
    { status: "resolved", answer: "Because shorter blue wavelengths scatter more in the atmosphere." },
    { ensure: async () => {}, query }
  );
  assert.equal(item.status, "resolved");
  assert.equal(calls.length, 3);
  assert.match(calls[1].sql, /INSERT INTO mimo_ai\.answer_cache/u);
  assert.match(calls[1].sql, /'admin_reviewed'/u);
  assert.equal(calls[2].params[1], "resolved");
});

test("knowledge-gap moderation uses one transaction in production mode", async () => {
  let transactionCalls = 0;
  const statements = [];
  const item = await reviewMimoKnowledgeGap(
    9,
    { status: 'ignored' },
    {
      ensure: async () => {},
      transaction: async (work) => {
        transactionCalls += 1;
        return work(async (sql, params) => {
          statements.push(String(sql));
          if (/^SELECT id, lang, question_redacted/u.test(String(sql).trim())) {
            return { rows: [{
              id: 9,
              lang: 'ar',
              question_redacted: 'سؤال غير مناسب',
              normalized_question: 'سؤال غير مناسب',
              question_hash: 'b'.repeat(64),
              candidate_answer: null,
              status: 'open',
            }] };
          }
          return { rows: [{ id: 9, status: params[1] }] };
        });
      },
    },
  );
  assert.equal(transactionCalls, 1);
  assert.equal(statements.length, 2);
  assert.equal(item.status, 'ignored');
});
