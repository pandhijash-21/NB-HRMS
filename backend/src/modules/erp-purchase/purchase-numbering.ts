/**
 * Purchase document numbering + Indian FY helpers.
 *
 * Format: {PROJECT_CODE}/{PR|PO}/{####}/{MM}-{YYYY-YY}
 * Example: NBLT/PR/0001/12-2026-27  (Dec, FY 2026-27)
 */

export type FinancialYearInfo = {
  /** Calendar year when FY starts (e.g. 2026 for Apr 2026–Mar 2027) */
  startYear: number;
  endYear: number;
  /** Code used in document numbers: 2026-27 */
  code: string;
  /** Display label: 2026-2027 */
  label: string;
  /** Reset / start date of this FY (local calendar date at 00:00) */
  startDate: Date;
  /** Inclusive end date of this FY */
  endDate: Date;
  /** Next reset date (start of following FY) */
  nextResetDate: Date;
};

const MONTH_SHORT = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/** e.g. 01 Apr 2026 */
export function formatDisplayDate(d: Date): string {
  return `${pad2(d.getDate())} ${MONTH_SHORT[d.getMonth()]} ${d.getFullYear()}`;
}

export function pad2(n: number): string {
  return String(n).padStart(2, '0');
}

export function pad4(n: number): string {
  return String(n).padStart(4, '0');
}

/** Suggest project purchase code from name: "NB Legacy Tower" → "NBLT" */
export function suggestPurchaseCode(name: string): string {
  const cleaned = String(name || '')
    .trim()
    .replace(/[^A-Za-z0-9\s]/g, ' ')
    .replace(/\s+/g, ' ');
  if (!cleaned) return '';
  const parts = cleaned.split(' ').filter(Boolean);
  if (parts.length === 1) {
    return parts[0].slice(0, 6).toUpperCase();
  }
  // Prefer first letter of each word, keep short tokens fully if 2 chars (NB)
  const code = parts
    .map((p) => (p.length <= 2 ? p.toUpperCase() : p[0].toUpperCase()))
    .join('');
  return code.slice(0, 12);
}

/**
 * Resolve FY for a document date.
 * Default Indian FY: 1 April → 31 March.
 */
export function resolveFinancialYear(
  date: Date,
  fyStartMonth = 4,
  fyStartDay = 1,
): FinancialYearInfo {
  const month = Math.min(12, Math.max(1, Math.floor(fyStartMonth) || 4));
  const day = Math.min(28, Math.max(1, Math.floor(fyStartDay) || 1));
  const y = date.getFullYear();
  const m = date.getMonth() + 1;
  const d = date.getDate();

  const pastReset =
    m > month || (m === month && d >= day);
  const startYear = pastReset ? y : y - 1;
  const endYear = startYear + 1;

  const startDate = new Date(startYear, month - 1, day);
  const nextResetDate = new Date(endYear, month - 1, day);
  const endDate = new Date(nextResetDate.getTime() - 24 * 60 * 60 * 1000);

  const code = `${startYear}-${String(endYear).slice(-2)}`;
  const label = `${startYear}-${endYear}`;

  return { startYear, endYear, code, label, startDate, endDate, nextResetDate };
}

export function formatDocumentNumber(input: {
  projectCode: string;
  docType: 'PR' | 'PO';
  sequence: number;
  date: Date;
  fyCode: string;
}): string {
  const code = String(input.projectCode || '')
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, '');
  if (!code) throw new Error('Project purchase code is required for document numbering');
  const mm = pad2(input.date.getMonth() + 1);
  return `${code}/${input.docType}/${pad4(input.sequence)}/${mm}-${input.fyCode}`;
}

/** Convert NBLT/PR/0001/12-202627 → NBLT/PO/0001/12-202627 */
export function prNumberToPoNumber(prNumber: string): string {
  const s = String(prNumber || '').trim();
  if (!s) throw new Error('PR number is required to derive PO number');
  if (s.includes('/PO/')) return s;
  if (s.includes('/PR/')) return s.replace('/PR/', '/PO/');
  // Legacy / non-standard PR numbers
  return `PO-${s}`;
}

/**
 * Comparison Sheet ranking from final amounts.
 * Lowest distinct amount → L1, next → L2, next → L3 (top 3 tiers only).
 * Ties within a tier → L2-A, L2-B (stable by createdAt then id).
 */
export function computeComparisonRanks(
  quotations: Array<{
    id: string;
    finalAmount: number;
    createdAt?: Date | string | null;
  }>,
): Map<string, string> {
  const ranks = new Map<string, string>();
  if (!quotations.length) return ranks;

  const sorted = [...quotations].sort((a, b) => {
    const da = Number(a.finalAmount) || 0;
    const db = Number(b.finalAmount) || 0;
    if (da !== db) return da - db;
    const ta = a.createdAt ? new Date(a.createdAt).getTime() : 0;
    const tb = b.createdAt ? new Date(b.createdAt).getTime() : 0;
    if (ta !== tb) return ta - tb;
    return String(a.id).localeCompare(String(b.id));
  });

  // Group by amount (2-decimal)
  const groups: Array<{ amount: number; items: typeof sorted }> = [];
  for (const q of sorted) {
    const amount = Math.round((Number(q.finalAmount) || 0) * 100) / 100;
    const last = groups[groups.length - 1];
    if (last && last.amount === amount) {
      last.items.push(q);
    } else {
      groups.push({ amount, items: [q] });
    }
  }

  const top = groups.slice(0, 3);
  top.forEach((group, tierIdx) => {
    const base = `L${tierIdx + 1}`;
    if (group.items.length === 1) {
      ranks.set(group.items[0].id, base);
      return;
    }
    group.items.forEach((item, i) => {
      const letter = String.fromCharCode(65 + i); // A, B, C...
      ranks.set(item.id, `${base}-${letter}`);
    });
  });

  return ranks;
}
