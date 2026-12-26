const ACRONYMS = new Set([
  'HR',
  'HOD',
  'CEO',
  'CFO',
  'COO',
  'GM',
  'IT',
  'PO',
  'PR',
  'ERP',
  'CRM',
  'NB',
  'VC',
  'HOI',
  'MD',
  'CA',
]);

/** Canonical key so Admin / ADMIN / admin all match. */
export function canonicalRoleKey(name?: string | null): string {
  return String(name ?? '')
    .toUpperCase()
    .replace(/[\s_-]+/g, '');
}

/**
 * First letter of every word capital, with spaces.
 * Underscores, hyphens, and camelCase are split into words.
 */
export function toTitleCaseLabel(raw?: string | null): string {
  const spaced = String(raw ?? '')
    .replace(/[_-]+/g, ' ')
    .replace(/([a-z])([A-Z])/g, '$1 $2')
    .replace(/\s+/g, ' ')
    .trim();
  if (!spaced) return '';
  return spaced
    .split(' ')
    .filter(Boolean)
    .map((word) => {
      const upper = word.toUpperCase();
      if (ACRONYMS.has(upper)) return upper;
      if (word === upper && word.length <= 3 && /^[A-Z0-9]+$/.test(word)) return upper;
      return word.charAt(0).toUpperCase() + word.slice(1).toLowerCase();
    })
    .join(' ');
}

export function isReservedAdminRoleName(name?: string | null): boolean {
  const key = canonicalRoleKey(name);
  return key === 'SUPERADMIN' || key === 'SYSTEMADMIN' || key === 'SYSTEMADMINISTRATOR' || key === 'ADMIN';
}
