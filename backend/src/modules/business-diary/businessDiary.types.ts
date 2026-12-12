export const DIARY_RATINGS = ['GOOD', 'BETTER', 'BEST'] as const;
export type DiaryRating = (typeof DIARY_RATINGS)[number];

export type DiaryActor = {
  userId?: string | null;
  employeeId?: number | null;
  name?: string | null;
  role?: string | null;
  /** True when actor may see/edit every record. */
  viewAll: boolean;
  manage: boolean;
};

export type DiaryListQuery = {
  search?: string;
  department?: string;
  city?: string;
  year?: number;
  rating?: string;
  assignedToEmployeeId?: number;
  officeBranch?: string;
  page?: number;
  pageSize?: number;
  sort?: string;
  order?: 'asc' | 'desc';
};

export const DIARY_IMPORT_HEADERS = [
  'SR.NO',
  'Department/Category',
  'ASSIGN TO',
  'Liaison Name',
  'City',
  'YEAR',
  'Company Name',
  'Name',
  'Mobile Number',
  'Alternate Number',
  'Company Email ID',
  'Remarks',
  'Front',
  'Back',
  'Good/Better/Best',
  'Office/Branch',
] as const;

/** Normalize header text for fuzzy matching. */
export function normalizeHeader(raw: string): string {
  return String(raw || '')
    .trim()
    .toLowerCase()
    .replace(/[_./\\-]+/g, ' ')
    .replace(/\s+/g, ' ');
}

const HEADER_ALIASES: Record<string, string[]> = {
  serialNo: ['sr no', 'sr.no', 's no', 'serial', 'serial no', 'sno'],
  departmentCategory: ['department category', 'department', 'category', 'dept'],
  assignedTo: ['assign to', 'assigned to', 'assignee', 'employee'],
  liaisonName: ['liaison name', 'liaison'],
  city: ['city'],
  year: ['year'],
  companyName: ['company name', 'company'],
  contactName: ['name', 'contact name', 'visitor name', 'person name'],
  mobileNumber: ['mobile number', 'mobile', 'phone', 'phone number'],
  alternateNumber: ['alternate number', 'alt number', 'alternate mobile', 'alt mobile'],
  companyEmail: ['company email id', 'company email', 'email', 'email id'],
  remarks: ['remarks', 'remark', 'notes', 'note'],
  frontImageUrl: ['front', 'front image', 'card front'],
  backImageUrl: ['back', 'back image', 'card back'],
  rating: ['good better best', 'rating', 'grade'],
  officeBranch: ['office branch', 'office', 'branch', 'mumb', 'location'],
};

export function mapHeaderToField(header: string): string | null {
  const n = normalizeHeader(header);
  if (!n || n === 'mumb') return null;
  for (const [field, aliases] of Object.entries(HEADER_ALIASES)) {
    if (aliases.includes(n)) return field;
  }
  return null;
}

export function normalizeRating(raw: unknown): DiaryRating | null {
  const s = String(raw || '')
    .trim()
    .toUpperCase()
    .replace(/[\s/-]+/g, '');
  if (!s) return null;
  if (s === 'GOOD' || s === 'G') return 'GOOD';
  if (s === 'BETTER' || s === 'B') return 'BETTER';
  if (s === 'BEST' || s === 'BST') return 'BEST';
  if (s.includes('BEST')) return 'BEST';
  if (s.includes('BETTER')) return 'BETTER';
  if (s.includes('GOOD')) return 'GOOD';
  return null;
}

export function normalizeMobile(raw: unknown): string | null {
  const digits = String(raw || '').replace(/\D/g, '');
  if (digits.length === 12 && digits.startsWith('91')) return digits.slice(2);
  if (digits.length === 11 && digits.startsWith('0')) return digits.slice(1);
  if (digits.length === 10) return digits;
  return digits.length >= 8 ? digits : null;
}
