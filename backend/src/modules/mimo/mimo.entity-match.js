import { normalizeMimoText } from "./mimo.normalize.js";

function editDistance(left, right) {
  const a = [...left];
  const b = [...right];
  const row = Array.from({ length: b.length + 1 }, (_, index) => index);
  for (let i = 1; i <= a.length; i += 1) {
    let diagonal = row[0];
    row[0] = i;
    for (let j = 1; j <= b.length; j += 1) {
      const above = row[j];
      row[j] = Math.min(
        row[j] + 1,
        row[j - 1] + 1,
        diagonal + Number(a[i - 1] !== b[j - 1]),
      );
      diagonal = above;
    }
  }
  return row[b.length];
}

export function mimoWordSimilarity(queryWord, candidateWord) {
  if (queryWord === candidateWord) return 1;
  if (candidateWord.includes(queryWord) || queryWord.includes(candidateWord)) {
    return Math.min(queryWord.length, candidateWord.length) /
      Math.max(queryWord.length, candidateWord.length);
  }
  // Swapping two adjacent letters is a common mobile-keyboard typo and should
  // count as one conservative spelling error.
  if (queryWord.length === candidateWord.length && queryWord.length >= 4) {
    for (let index = 0; index < queryWord.length - 1; index += 1) {
      const swapped = queryWord.slice(0, index) + queryWord[index + 1] +
        queryWord[index] + queryWord.slice(index + 2);
      if (swapped === candidateWord) return 0.9;
    }
  }
  const longest = Math.max(queryWord.length, candidateWord.length);
  if (longest < 3) return 0;
  return 1 - editDistance(queryWord, candidateWord) / longest;
}

export function mimoEntitySimilarity(query, candidate) {
  const queryWords = normalizeMimoText(query).split(" ").filter((word) => word.length >= 2);
  const candidateWords = normalizeMimoText(candidate).split(" ").filter((word) => word.length >= 2);
  if (!queryWords.length || !candidateWords.length) return 0;
  const scores = queryWords.map((queryWord) =>
    Math.max(0, ...candidateWords.map((candidateWord) => mimoWordSimilarity(queryWord, candidateWord))));
  return scores.reduce((sum, score) => sum + score, 0) / scores.length;
}

export function rankMimoEntities(query, candidates, { limit = 6, threshold = 0.68 } = {}) {
  return [...new Set((candidates || []).map((value) => String(value || "").trim()).filter(Boolean))]
    .map((value) => ({ value, score: mimoEntitySimilarity(query, value) }))
    .filter((item) => item.score >= threshold)
    .sort((a, b) => b.score - a.score || a.value.length - b.value.length)
    .slice(0, limit);
}
