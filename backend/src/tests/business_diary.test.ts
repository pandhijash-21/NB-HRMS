import assert from 'node:assert/strict';
import * as XLSX from 'xlsx';
import {
  DIARY_IMPORT_HEADERS,
  mapHeaderToField,
  normalizeHeader,
  normalizeMobile,
  normalizeRating,
} from '../modules/business-diary/businessDiary.types';

console.log('--- Running business diary tests ---');

assert.equal(normalizeMobile('9876543210'), '9876543210');
assert.equal(normalizeMobile('+91 98765-43210'), '9876543210');
assert.equal(normalizeMobile('09876543210'), '9876543210');
assert.equal(normalizeRating('good'), 'GOOD');
assert.equal(normalizeRating('Better'), 'BETTER');
assert.equal(normalizeRating('BEST'), 'BEST');
assert.equal(normalizeRating('nope'), null);
console.log('  ✓ mobile + rating normalization');

assert.equal(mapHeaderToField('SR.NO'), 'serialNo');
assert.equal(mapHeaderToField('Mobile Number'), 'mobileNumber');
assert.equal(mapHeaderToField('Good/Better/Best'), 'rating');
assert.equal(mapHeaderToField('ASSIGN TO'), 'assignedTo');
assert.equal(mapHeaderToField('Company Email ID'), 'companyEmail');
assert.equal(mapHeaderToField('MUMB'), null);
assert.equal(normalizeHeader('Department/Category'), 'department category');
assert.ok(DIARY_IMPORT_HEADERS.includes('Office/Branch'));
console.log('  ✓ header aliases (incl. MUMB banner skip)');

/** Local copies of pure import helpers (keeps this suite free of prisma/env). */
function parseCsvBuffer(buf: Buffer): string[][] {
  const text = buf.toString('utf8');
  const wb = XLSX.read(text, { type: 'string' });
  const sheet = wb.Sheets[wb.SheetNames[0]];
  return XLSX.utils.sheet_to_json(sheet, { header: 1, defval: '' }) as string[][];
}

function detectHeaderRow(matrix: string[][]): { headerIndex: number; mapping: Record<number, string> } {
  for (let i = 0; i < Math.min(matrix.length, 8); i++) {
    const row = matrix[i] || [];
    const mapping: Record<number, string> = {};
    let hits = 0;
    row.forEach((cell, idx) => {
      const field = mapHeaderToField(cell);
      if (field) {
        mapping[idx] = field;
        hits += 1;
      }
    });
    if (hits >= 3) return { headerIndex: i, mapping };
  }
  throw new Error('Could not find a header row matching Business Diary columns');
}

const csv = Buffer.from(
  [
    'MUMB',
    'SR.NO,Department/Category,ASSIGN TO,Liaison Name,City,YEAR,Company Name,Name,Mobile Number,Alternate Number,Company Email ID,Remarks,Front,Back,Good/Better/Best,Office/Branch',
    '1,Sales,Unknown Person,Liaison,Mumbai,2026,Acme,Jane,9876543210,,jane@acme.com,hi,,,GOOD,MUMB',
    '',
    '2,Ops,,Liaison,Pune,2026,Beta,John,9123456780,,john@beta.com,,,,BETTER,MUMB',
  ].join('\n'),
);
const matrix = parseCsvBuffer(csv);
const detected = detectHeaderRow(matrix);
assert.equal(detected.headerIndex, 1);
assert.equal(detected.mapping[8], 'mobileNumber');
console.log('  ✓ CSV parse + header detection under MUMB banner');

// RBAC scoping helper (mirrors service.scopeWhere)
function scopeWhere(actor: {
  viewAll: boolean;
  manage: boolean;
  employeeId?: number | null;
  userId?: string | null;
}) {
  if (actor.viewAll || actor.manage) return {};
  const ors: any[] = [];
  if (actor.employeeId != null) {
    ors.push({ assignedToEmployeeId: actor.employeeId });
    ors.push({ createdByEmployeeId: actor.employeeId });
  }
  if (actor.userId) ors.push({ createdByUserId: actor.userId });
  if (!ors.length) return { id: '__none__' };
  return { OR: ors };
}
assert.deepEqual(scopeWhere({ viewAll: true, manage: false }), {});
const scoped = scopeWhere({ viewAll: false, manage: false, employeeId: 42 });
assert.ok(Array.isArray((scoped as any).OR));
assert.equal((scoped as any).OR.length, 2);
const locked = scopeWhere({ viewAll: false, manage: false });
assert.equal((locked as any).id, '__none__');
console.log('  ✓ RBAC own-scope vs view-all');

const sparse = Buffer.from(
  [
    'Office/Branch',
    'SR.NO,Name,Mobile Number,YEAR,Company Name,Good/Better/Best,ASSIGN TO',
    ',, ,,,,',
    '3,Only Name,not-a-phone,abcd,Acme,meh,Nobody',
  ].join('\n'),
);
const sparseMatrix = parseCsvBuffer(sparse);
const sparseDetected = detectHeaderRow(sparseMatrix);
assert.equal(sparseDetected.headerIndex, 1);
const sparseRows = sparseMatrix.slice(sparseDetected.headerIndex + 1).filter((line) =>
  line.some((c) => String(c || '').trim() !== ''),
);
assert.equal(sparseRows.length, 1);
assert.equal(normalizeRating('meh'), null);
assert.equal(normalizeMobile('not-a-phone'), null);
console.log('  ✓ blank/banner skip + invalid rating/mobile edge cases');

assert.equal(mapHeaderToField('mobile number'), 'mobileNumber');
assert.equal(mapHeaderToField('company email id'), 'companyEmail');
assert.equal(mapHeaderToField('good / better / best'), 'rating');
assert.equal(mapHeaderToField('office / branch'), 'officeBranch');
console.log('  ✓ header alias case/spacing tolerance');

console.log('All business diary tests passed.');
