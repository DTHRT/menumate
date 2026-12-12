// Deterministic OCR grounding verifier for menu scans.
// Removes dishes whose names do not appear in the photo's OCR text, clears fabricated prices,
// remaps top_picks indices, and flags unreliable/hallucinated scans so the app asks to retake.

export interface GroundingOutcome<D = Record<string, unknown>, P = Record<string, unknown>> {
  dishes: D[];
  top_picks: P[];
  removed_dishes: number;
  cleared_prices: number;
  unreliable: boolean;
}

export function normalizeGroundingText(raw: string): string {
  return String(raw || "")
    .replace(/\([^)]*\)/g, " ")
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim()
    .replace(/\s+/g, " ");
}

function normalizePriceNumber(raw: string): string | null {
  const digitsOnly = raw.replace(/\D/g, "");
  if (!digitsOnly) return null;
  const dotIdx = raw.lastIndexOf(".");
  if (dotIdx !== -1 && raw.length - dotIdx <= 3) {
    return raw.replace(/,/g, "");
  }
  return digitsOnly;
}

function extractOcrPriceTokens(lines: string[]): Set<string> {
  const out = new Set<string>();
  const re = /\d+(?:[.,]\d+)*/g;
  for (const line of lines) {
    for (const m of line.matchAll(re)) {
      const norm = normalizePriceNumber(m[0]);
      if (norm) out.add(norm);
    }
  }
  return out;
}

function isPriceGrounded(price: string, ocrPrices: Set<string>, compactOcrDigits: string): boolean {
  const matches = [...String(price || "").matchAll(/\d+(?:[.,]\d+)*/g)];
  if (!matches.length) return true;
  for (const m of matches) {
    const norm = normalizePriceNumber(m[0]);
    if (!norm) continue;
    if (ocrPrices.has(norm)) return true;
    const digitsOnly = norm.replace(/\D/g, "");
    if (digitsOnly.length >= 3 && compactOcrDigits.includes(digitsOnly)) return true;
  }
  return false;
}

function containsNonLatinScript(text: string): boolean {
  for (const ch of text) {
    const code = ch.codePointAt(0) ?? 0;
    if (code > 0x024f && /\p{L}/u.test(ch)) return true;
  }
  return false;
}

function editDistance(a: string[], b: string[]): number {
  if (!a.length) return b.length;
  if (!b.length) return a.length;
  let prev = Array.from({ length: b.length + 1 }, (_, i) => i);
  let curr = new Array<number>(b.length + 1).fill(0);
  for (let i = 1; i <= a.length; i++) {
    curr[0] = i;
    for (let j = 1; j <= b.length; j++) {
      const cost = a[i - 1] === b[j - 1] ? 0 : 1;
      curr[j] = Math.min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost);
    }
    [prev, curr] = [curr, prev];
  }
  return prev[b.length];
}

function findMatchedLineIndices(
  dish: Record<string, unknown>,
  fullNormalizedOcr: string,
  compactOcr: string,
  normalizedLines: string[],
): number[] | null {
  const ocrHasNonLatin = containsNonLatinScript(compactOcr);
  const origNorm = normalizeGroundingText(typeof dish.original_name === "string" ? dish.original_name : "");
  const engNorm = normalizeGroundingText(typeof dish.english_name === "string" ? dish.english_name : "");

  // When both the dish and OCR use a non-Latin script (e.g. Korean/Japanese/Chinese),
  // ground strictly against original_name so English translations can't match unrelated Latin text.
  const candidates = origNorm && containsNonLatinScript(origNorm) && ocrHasNonLatin
    ? [origNorm]
    : [origNorm, engNorm].filter(Boolean);

  for (const candidate of candidates) {
    const compact = candidate.replace(/\s+/g, "");
    if (compact.length < 2) continue;

    const directIndices: number[] = [];
    for (let idx = 0; idx < normalizedLines.length; idx++) {
      const compactLine = normalizedLines[idx].replace(/\s+/g, "");
      if (compactLine.includes(compact) || normalizedLines[idx].includes(candidate)) {
        directIndices.push(idx);
      }
    }
    if (directIndices.length > 0) return directIndices;

    if (compactOcr.includes(compact) || fullNormalizedOcr.includes(candidate)) {
      return [];
    }

    const tokens = candidate.split(" ").filter((t) => t.length >= 2);
    if (tokens.length >= 2) {
      const matched = tokens.filter((t) => compactOcr.includes(t)).length;
      if (matched * 2 >= tokens.length) {
        const tokenIndices: number[] = [];
        for (let idx = 0; idx < normalizedLines.length; idx++) {
          const compactLine = normalizedLines[idx].replace(/\s+/g, "");
          if (tokens.some((t) => compactLine.includes(t))) tokenIndices.push(idx);
        }
        return tokenIndices;
      }
    }

    if (compact.length >= 3) {
      const targetChars = [...compact];
      const maxDist = targetChars.length >= 6 ? 2 : 1;
      const fuzzyIndices: number[] = [];
      for (let idx = 0; idx < normalizedLines.length; idx++) {
        const compactLine = normalizedLines[idx].replace(/\s+/g, "");
        if (compactLine.length < 2) continue;
        const lineChars = [...compactLine];
        if (Math.abs(lineChars.length - targetChars.length) > maxDist) continue;
        if (editDistance(targetChars, lineChars) <= maxDist) {
          fuzzyIndices.push(idx);
        }
      }
      if (fuzzyIndices.length > 0) return fuzzyIndices;
    }
  }
  return null;
}

function extractLocalLinePrices(matchedIndices: number[], cleanedLines: string[]): Set<string> {
  const localLines: string[] = [];
  for (const idx of matchedIndices) {
    // Check the matched line itself first; only include immediate neighbor line if it is a pure price line
    // (avoiding stealing a price printed on a neighboring dish's row).
    if (cleanedLines[idx]) localLines.push(cleanedLines[idx]);
    for (const neighbor of [idx + 1, idx - 1]) {
      const line = cleanedLines[neighbor];
      if (!line) continue;
      const letters = line.replace(/[^\p{L}]/gu, "");
      if (letters.length <= 2 && /\d{2,}/.test(line)) {
        localLines.push(line);
      }
    }
  }
  return extractOcrPriceTokens(localLines);
}

export function verifyDishesAgainstOcr<
  D extends Record<string, unknown>,
  P extends Record<string, unknown>,
>(dishes: D[], topPicks: P[], ocrLines: string[]): GroundingOutcome<D, P> {
  const cleanedLines = Array.isArray(ocrLines)
    ? ocrLines.map((l) => String(l || "").trim()).filter(Boolean).slice(0, 250)
    : [];
  const pairedLines = cleanedLines
    .map((raw) => ({ raw, norm: normalizeGroundingText(raw) }))
    .filter((p) => p.norm.length > 0);
  const rawLines = pairedLines.map((p) => p.raw);
  const normalizedLines = pairedLines.map((p) => p.norm);
  const fullNormalizedOcr = normalizedLines.join(" ");
  const compactOcr = fullNormalizedOcr.replace(/\s+/g, "");

  if (normalizedLines.length < 3 || compactOcr.length < 24) {
    return {
      dishes,
      top_picks: topPicks,
      removed_dishes: 0,
      cleared_prices: 0,
      unreliable: dishes.length === 0,
    };
  }

  const ocrPrices = extractOcrPriceTokens(rawLines);
  const compactOcrDigits = rawLines.join(" ").replace(/\D/g, "");

  const groundedDishes: D[] = [];
  const indexMap = new Map<number, number>();
  let removedDishes = 0;
  let clearedPrices = 0;

  for (let i = 0; i < dishes.length; i++) {
    const dish = dishes[i];
    const matchedIndices = findMatchedLineIndices(dish, fullNormalizedOcr, compactOcr, normalizedLines);
    if (matchedIndices === null) {
      removedDishes++;
      continue;
    }

    let nextDish = dish;
    const rawPrice = typeof dish.price === "string" ? dish.price.trim() : "";
    if (rawPrice && ocrPrices.size >= 2) {
      const localPrices = extractLocalLinePrices(matchedIndices, rawLines);
      if (localPrices.size > 0) {
        if (!isPriceGrounded(rawPrice, localPrices, [...localPrices].join(" "))) {
          nextDish = { ...dish, price: "" };
          clearedPrices++;
        }
      } else if (!isPriceGrounded(rawPrice, ocrPrices, compactOcrDigits)) {
        nextDish = { ...dish, price: "" };
        clearedPrices++;
      }
    }

    indexMap.set(i, groundedDishes.length);
    groundedDishes.push(nextDish);
  }

  const remappedPicks: P[] = [];
  for (const pick of topPicks) {
    const oldIdx = typeof pick.index === "number" ? pick.index : -1;
    const newIdx = indexMap.get(oldIdx);
    if (newIdx !== undefined) {
      remappedPicks.push({ ...pick, index: newIdx });
    }
  }

  const originalCount = dishes.length;
  const tooManyHallucinations = originalCount >= 4 && removedDishes * 100 >= originalCount * 60;
  const tooFewGrounded = groundedDishes.length === 0 || (originalCount >= 3 && groundedDishes.length < 2);
  const unreliable = tooManyHallucinations || tooFewGrounded;

  return {
    dishes: unreliable ? [] : groundedDishes,
    top_picks: unreliable ? [] : remappedPicks,
    removed_dishes: removedDishes,
    cleared_prices: clearedPrices,
    unreliable,
  };
}
