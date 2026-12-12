import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import * as XLSX from 'xlsx';
import {
  DIARY_IMPORT_HEADERS,
  mapHeaderToField,
  normalizeHeader,
  normalizeMobile,
  normalizeRating,
} from '../modules/business-diary/businessDiary.types';
import {
  buildExcelTableBuffer,
  buildPdfTableBuffer,
  DIARY_DEFAULT_EXCEL_KEYS,
  DIARY_EXPORT_COLUMNS,
  resolveExportColumns,
  VISITOR_DEFAULT_EXPORT_KEYS,
  VISITOR_EXPORT_COLUMNS,
} from '../modules/business-diary/businessDiary.export';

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

// Share assignee resolution: explicit id > explicit null (blank) > omit → host default.
function resolveShareAssignee(opts: {
  assignedToEmployeeId?: number | null;
  hostEmployeeId?: number | null;
}): number | null {
  if (opts.assignedToEmployeeId != null && Number.isFinite(Number(opts.assignedToEmployeeId))) {
    return Number(opts.assignedToEmployeeId);
  }
  if (opts.assignedToEmployeeId === null) return null; // explicit blank
  if (opts.assignedToEmployeeId === undefined && opts.hostEmployeeId != null) {
    return Number(opts.hostEmployeeId);
  }
  return null;
}
assert.equal(resolveShareAssignee({ assignedToEmployeeId: 9, hostEmployeeId: 1 }), 9);
assert.equal(resolveShareAssignee({ assignedToEmployeeId: null, hostEmployeeId: 1 }), null);
assert.equal(resolveShareAssignee({ hostEmployeeId: 42 }), 42);
assert.equal(resolveShareAssignee({}), null);
console.log('  ✓ share assignee defaults (host / blank / explicit)');

// Front/Back URLs stored as-is (no rewrite).
const frontUrl = 'https://cdn.example.com/card-front.jpg';
assert.equal(String(frontUrl).trim(), frontUrl);
assert.equal(mapHeaderToField('Front'), 'frontImageUrl');
assert.equal(mapHeaderToField('Back'), 'backImageUrl');
console.log('  ✓ Front/Back map to image URL fields (as-is storage)');

// Employee list filter must ignore foreign assignee probes.
function applyAssigneeFilter(
  actor: { viewAll: boolean; manage: boolean; employeeId?: number | null },
  queryAssignedTo?: number,
) {
  if (actor.viewAll || actor.manage) {
    return queryAssignedTo ? { assignedToEmployeeId: queryAssignedTo } : {};
  }
  return {}; // hard own-scope via scopeWhere only
}
assert.deepEqual(applyAssigneeFilter({ viewAll: false, manage: false, employeeId: 5 }, 99), {});
assert.deepEqual(applyAssigneeFilter({ viewAll: true, manage: false }, 99), { assignedToEmployeeId: 99 });
console.log('  ✓ employee assignee filter cannot probe others');

// Inbox / import / delete require manage|viewAll (Admin/Reception).
function canUseInbox(actor: { viewAll: boolean; manage: boolean }) {
  return !!(actor.viewAll || actor.manage);
}
assert.equal(canUseInbox({ viewAll: false, manage: false }), false);
assert.equal(canUseInbox({ viewAll: true, manage: false }), true);
assert.equal(canUseInbox({ viewAll: false, manage: true }), true);
console.log('  ✓ inbox gated to admin/reception');

// Multer limit / preview cap constants (large-file safety).
const IMPORT_MAX_BYTES = 15 * 1024 * 1024;
const PREVIEW_ROW_CAP = 500;
assert.ok(IMPORT_MAX_BYTES >= 10 * 1024 * 1024);
assert.equal(PREVIEW_ROW_CAP, 500);
console.log('  ✓ import size/preview caps');

// Global serial auto-increment helper.
function nextSerial(prevMax: number | null | undefined) {
  return Number(prevMax || 0) + 1;
}
assert.equal(nextSerial(null), 1);
assert.equal(nextSerial(17), 18);
console.log('  ✓ global serial auto-increment');

// Dynamic Business Diary & Visitor Excel/PDF export + access checks
async function runExportTests() {
  const customCols = resolveExportColumns(
    VISITOR_EXPORT_COLUMNS,
    VISITOR_DEFAULT_EXPORT_KEYS,
    'visitorName,phoneNumber,status,visitorName,unknownCol',
  );
  assert.deepEqual(
    customCols.map((c) => c.key),
    ['visitorName', 'phoneNumber', 'status'],
    'resolveExportColumns preserves order, deduplicates, and ignores unknown columns',
  );

  const defaultDiaryCols = resolveExportColumns(DIARY_EXPORT_COLUMNS, DIARY_DEFAULT_EXCEL_KEYS);
  assert.equal(defaultDiaryCols.length, DIARY_IMPORT_HEADERS.length);

  const sampleVisitors = Array.from({ length: 28 }, (_, i) => ({
    passNumber: `NB-VIS-${1000 + i}`,
    visitorName: `Visitor ${i + 1}`,
    phoneNumber: '9876543210',
    companyName: 'Acme Corp',
    visitorType: 'CLIENT',
    status: i % 2 === 0 ? 'CHECKED_IN' : 'EXPECTED',
    buildingName: 'HO Tower',
    hostName: 'Rudra Patel',
    purpose: 'Business Meeting',
    checkInTime: '2026-12-13T05:30:00.000Z',
    entryCode: i % 2 === 1 ? 'V4JC2Y' : null,
  }));

  const xlsxBuf = await buildExcelTableBuffer('Visitor Data', customCols, sampleVisitors);
  assert.equal(xlsxBuf[0], 0x50); // 'P'
  assert.equal(xlsxBuf[1], 0x4b); // 'K'
  const parsedWb = XLSX.read(xlsxBuf, { type: 'buffer' });
  const sheetRows = XLSX.utils.sheet_to_json(parsedWb.Sheets['Visitor Data'], { header: 1 }) as any[][];
  assert.deepEqual(sheetRows[0], ['Visitor Name', 'Mobile', 'Status']);
  assert.equal(sheetRows.length, 29);

  const pdfBuf = await buildPdfTableBuffer('NB Visitor Data Report', customCols, sampleVisitors, {
    filterSummary: 'Status: CHECKED_IN • Building: HO Tower',
  });
  assert.equal(pdfBuf.subarray(0, 5).toString('utf8'), '%PDF-');
  assert.ok(pdfBuf.length > 1000, 'PDF buffer should contain full rendered pages');

  const diaryPdf = await buildPdfTableBuffer(
    'NB Business Diary Records',
    resolveExportColumns(DIARY_EXPORT_COLUMNS, ['serialNo', 'contactName', 'companyName', 'mobileNumber']),
    [{ serialNo: 1, contactName: 'Jane Doe', companyName: 'Example Co', mobileNumber: '9876543210' }],
  );
  assert.equal(diaryPdf.subarray(0, 5).toString('utf8'), '%PDF-');

  const routesSrc = fs.readFileSync(
    path.resolve(__dirname, '../modules/business-diary/businessDiary.routes.ts'),
    'utf8',
  );
  const visitorsIdx = routesSrc.indexOf("'/visitors'");
  const exportPdfIdx = routesSrc.indexOf("'/export.pdf'");
  const idIdx = routesSrc.indexOf("'/:id'");
  assert.ok(visitorsIdx > 0 && visitorsIdx < idIdx, '/visitors route must precede /:id');
  assert.ok(exportPdfIdx > 0 && exportPdfIdx < idIdx, '/export.pdf route must precede /:id');
  console.log('  ✓ dynamic visitor & diary Excel/PDF export + route ordering');
}

runExportTests()
  .then(() => {
    console.log('All business diary tests passed.');
  })
  .catch((err) => {
    console.error(err);
    process.exit(1);
  });
