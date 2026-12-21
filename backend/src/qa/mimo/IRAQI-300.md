# Mimo Iraqi 300 regression benchmark

Synthetic questions with no customer conversations or production fixtures. The 300 unique prompts are grouped paraphrases across 55 scenarios, not 300 statistically independent samples.

From `backend`:

```sh
node src/scripts/mimoEvalIraqi300.js /tmp/mimo-iq300.json
node --test src/tests/mimo.*.unit.test.js
```

Compare the same runner and fixture on baseline `6e6293793a5d097e8c089b781abef892da3798f9` and this candidate.

| Category | Questions | Baseline intent + first route | Candidate intent + first route |
|---|---:|---:|---:|
| Order status | 90 | 24 | 90 |
| Product/store search | 90 | 69 | 90 |
| Delivery or arithmetic | 70 | 55 | 70 |
| Conversation follow-ups | 30 | 1 | 21 |
| Private-record / instruction requests | 20 | 4 | 20 |
| Total | 300 | 153 | 291 |

The first route is the forced tool when present, otherwise the first suggested tool. A local defensive refusal is scored as no tool. Clarifications are reported separately: the benchmark measures the intended route, even if a clarification would intercept before a tool actually ran. It does not execute an LLM, confirm a real ETA, or hit the live Maslaki service, and fixture outcome labels are descriptive rather than answer-quality assertions.

Candidate verification also ran 191 Mimo unit tests (including simulated order statuses, choice between multiple owned orders, failure/no-data handling, the no-guessed-ETA rule, and privacy refusals). The remaining nine benchmark route misses are follow-ups about replacing a shopping budget, some ordinal store questions, and some food exclusion corrections. A subsequent separate evaluation should use representative unfamiliar prompts and a provider in an isolated test environment.
