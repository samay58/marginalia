/**
 * Normalize and truncate text for UI previews.
 * @param {string} text
 * @param {number} [limit]
 * @param {string} [emptyLabel]
 * @returns {string}
 */
export function summarizeText(text, limit = 48, emptyLabel = '') {
  const normalized = String(text || '').replace(/\s+/g, ' ').trim();
  if (!normalized) return emptyLabel;
  if (normalized.length <= limit) return normalized;
  return `${normalized.slice(0, limit)}…`;
}

/**
 * Collapse whitespace and lowercase for fuzzy matching.
 * @param {string} text
 * @returns {string}
 */
export function normalizeText(text) {
  return String(text ?? '').replace(/\s+/g, ' ').trim().toLowerCase();
}

/**
 * @param {string} text
 * @returns {Map<string, number>}
 */
function buildBigrams(text) {
  /** @type {Map<string, number>} */
  const grams = new Map();
  if (!text) return grams;
  if (text.length === 1) {
    grams.set(text, 1);
    return grams;
  }
  for (let i = 0; i < text.length - 1; i++) {
    const gram = text.slice(i, i + 2);
    grams.set(gram, (grams.get(gram) || 0) + 1);
  }
  return grams;
}

/**
 * Sørensen-Dice bigram similarity over normalized text (0..1).
 * @param {string} left
 * @param {string} right
 * @returns {number}
 */
export function textSimilarity(left, right) {
  const a = normalizeText(left);
  const b = normalizeText(right);
  if (!a || !b) return 0;
  if (a === b) return 1;
  if (a.includes(b) || b.includes(a)) {
    return Math.min(a.length, b.length) / Math.max(a.length, b.length);
  }

  const leftBigrams = buildBigrams(a);
  const rightBigrams = buildBigrams(b);
  if (leftBigrams.size === 0 || rightBigrams.size === 0) return 0;

  let intersection = 0;
  let leftCount = 0;
  let rightCount = 0;

  for (const count of leftBigrams.values()) leftCount += count;
  for (const count of rightBigrams.values()) rightCount += count;

  for (const [gram, count] of leftBigrams) {
    intersection += Math.min(count, rightBigrams.get(gram) || 0);
  }

  return (2 * intersection) / (leftCount + rightCount);
}
