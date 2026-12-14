import ExcelJS from 'exceljs';
import * as XLSX from 'xlsx';
import { businessDiaryService } from './businessDiary.service';
import {
  DIARY_IMPORT_HEADERS,
  DiaryActor,
  mapHeaderToField,
  normalizeHeader,
  normalizeMobile,
  normalizeRating,
} from './businessDiary.types';
import { prisma } from '../../config/prisma';

type ImportRow = {
  rowNumber: number;
  values: Record<string, any>;
  errors: string[];
  warnings: string[];
  matchedEmployeeId?: number | null;
  matchedEmployeeName?: string | null;
  duplicateId?: string | null;
};

function cellToString(v: unknown): string {
  if (v == null) return '';
  if (v instanceof Date) return String(v.getFullYear());
  if (typeof v === 'object' && v && 'text' in (v as any)) return String((v as any).text || '');
  return String(v).trim();
}

function isBlankRow(values: Record<string, any>) {
  return Object.values(values).every((v) => v == null || String(v).trim() === '');
}

/** Detect header row; skip a leading "MUMB" / branch banner row when present. */
export function detectHeaderRow(matrix: string[][]): { headerIndex: number; mapping: Record<number, string> } {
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

export function parseWorkbookBuffer(buf: Buffer, filename?: string): string[][] {
  const lower = String(filename || '').toLowerCase();
  if (lower.endsWith('.csv')) {
    const text = buf.toString('utf8');
    const wb = XLSX.read(text, { type: 'string' });
    const sheet = wb.Sheets[wb.SheetNames[0]];
    return XLSX.utils.sheet_to_json(sheet, { header: 1, defval: '' }) as string[][];
  }
  const wb = XLSX.read(buf, { type: 'buffer', cellDates: true });
  const sheet = wb.Sheets[wb.SheetNames[0]];
  return (XLSX.utils.sheet_to_json(sheet, { header: 1, defval: '' }) as any[][]).map((r) =>
    r.map((c) => cellToString(c)),
  );
}

export async function previewImport(opts: {
  buffer: Buffer;
  filename?: string;
  actor: DiaryActor;
  defaultOfficeBranch?: string | null;
}): Promise<{
  headers: string[];
  mapping: Record<string, string>;
  rows: ImportRow[];
  unmatchedAssignees: string[];
  stats: { total: number; valid: number; invalid: number; duplicates: number };
}> {
  if (!opts.actor.manage && !opts.actor.viewAll && !opts.actor.employeeId) {
    throw Object.assign(new Error('Only authenticated employees, HR, or Admin can import Business Diary rows'), { status: 403 });
  }
  const matrix = parseWorkbookBuffer(opts.buffer, opts.filename);
  if (!matrix.length) throw new Error('File is empty');
  const { headerIndex, mapping } = detectHeaderRow(matrix);
  const headers = matrix[headerIndex];
  const rows: ImportRow[] = [];
  const unmatched = new Set<string>();

  for (let r = headerIndex + 1; r < matrix.length; r++) {
    const line = matrix[r] || [];
    const values: Record<string, any> = {};
    Object.entries(mapping).forEach(([col, field]) => {
      values[field] = cellToString(line[Number(col)]);
    });
    if (opts.defaultOfficeBranch && !values.officeBranch) {
      values.officeBranch = opts.defaultOfficeBranch;
    }
    // Leading sheet banner like "MUMB" often appears alone — skip blank / banner-only.
    if (isBlankRow(values)) continue;
    if (Object.keys(values).length === 1 && normalizeHeader(String(values.officeBranch || '')) === 'mumb') {
      continue;
    }

    const errors: string[] = [];
    const warnings: string[] = [];
    const mobile = normalizeMobile(values.mobileNumber);
    if (!mobile) errors.push('Mobile Number is required (10-digit preferred)');
    else values.mobileNumber = mobile;
    if (values.alternateNumber) values.alternateNumber = normalizeMobile(values.alternateNumber);
    if (values.year) {
      const y = Number(String(values.year).replace(/\D/g, '').slice(0, 4));
      if (!Number.isFinite(y) || y < 1990 || y > 2100) errors.push('YEAR is invalid');
      else values.year = y;
    }
    if (values.rating) {
      const rating = normalizeRating(values.rating);
      if (!rating) errors.push('Good/Better/Best must be GOOD, BETTER, or BEST');
      else values.rating = rating;
    }
    if (!values.contactName && !values.companyName) {
      warnings.push('Name and Company Name are both empty');
    }
    // Front/Back: store provided URL/text as-is (no download/re-upload).
    if (values.frontImageUrl != null) {
      const u = String(values.frontImageUrl).trim();
      values.frontImageUrl = u || null;
    }
    if (values.backImageUrl != null) {
      const u = String(values.backImageUrl).trim();
      values.backImageUrl = u || null;
    }

    let matchedEmployeeId: number | null = null;
    let matchedEmployeeName: string | null = null;
    if (values.assignedTo) {
      const emp = await businessDiaryService.resolveEmployee({ name: values.assignedTo, email: values.assignedTo });
      if (emp) {
        matchedEmployeeId = emp.employeeId;
        matchedEmployeeName = emp.name;
      } else {
        unmatched.add(String(values.assignedTo));
        warnings.push(`ASSIGN TO not matched: ${values.assignedTo}`);
      }
    }

    let duplicateId: string | null = null;
    if (mobile) {
      const dup = await (prisma as any).businessDiaryEntry.findFirst({
        where: {
          deletedAt: null,
          mobileNumber: mobile,
          companyName: values.companyName || null,
          year: values.year ?? null,
        },
        select: { id: true },
      });
      if (dup) {
        duplicateId = dup.id;
        warnings.push('Possible duplicate (mobile + company + year)');
      }
    }

    rows.push({
      rowNumber: r + 1,
      values: {
        ...values,
        assignedToEmployeeId: matchedEmployeeId,
        assignedToName: matchedEmployeeName || values.assignedTo || null,
      },
      errors,
      warnings,
      matchedEmployeeId,
      matchedEmployeeName,
      duplicateId,
    });
  }

  const valid = rows.filter((r) => !r.errors.length).length;
  return {
    headers,
    mapping: Object.fromEntries(Object.entries(mapping).map(([k, v]) => [headers[Number(k)] || k, v])),
    rows: rows.slice(0, 500),
    unmatchedAssignees: [...unmatched],
    stats: {
      total: rows.length,
      valid,
      invalid: rows.length - valid,
      duplicates: rows.filter((r) => r.duplicateId).length,
    },
  };
}

export async function commitImport(opts: {
  rows: Array<{ values: Record<string, any>; duplicateId?: string | null; errors?: string[] }>;
  actor: DiaryActor;
  onDuplicate?: 'skip' | 'update';
}) {
  if (!opts.actor.manage && !opts.actor.viewAll && !opts.actor.employeeId) {
    throw Object.assign(new Error('Only authenticated employees, HR, or Admin can import Business Diary rows'), { status: 403 });
  }
  const onDuplicate = opts.onDuplicate === 'update' ? 'update' : 'skip';
  let created = 0;
  let updated = 0;
  let skipped = 0;
  const errors: Array<{ row: number; error: string }> = [];

  for (let i = 0; i < opts.rows.length; i++) {
    const row = opts.rows[i];
    if (row.errors?.length) {
      skipped += 1;
      continue;
    }
    try {
      const values = row.values || {};
      if (row.duplicateId) {
        if (onDuplicate === 'skip') {
          skipped += 1;
          continue;
        }
        await businessDiaryService.update(row.duplicateId, values, opts.actor);
        updated += 1;
        continue;
      }
      await businessDiaryService.create(
        {
          ...values,
          source: 'IMPORT',
        },
        opts.actor,
      );
      // create() always sets source MANUAL — patch source after create
      created += 1;
    } catch (e: any) {
      errors.push({ row: i + 1, error: e?.message || 'Import failed' });
      skipped += 1;
    }
  }

  // Mark imported sources (best-effort for newly created rows in this batch is hard without IDs;
  // create path sets MANUAL — override via sanitize: accept source in create for manage actors).
  return { created, updated, skipped, errors };
}

export async function buildTemplateBuffer(): Promise<Buffer> {
  const wb = new ExcelJS.Workbook();
  const ws = wb.addWorksheet('Business Diary');
  ws.addRow(['MUMB']);
  ws.addRow([...DIARY_IMPORT_HEADERS]);
  ws.getRow(2).font = { bold: true };
  ws.addRow([
    1,
    'Sales',
    '',
    'Liaison Example',
    'Mumbai',
    new Date().getFullYear(),
    'Example Co',
    'Jane Doe',
    '9876543210',
    '',
    'jane@example.com',
    'Sample import row',
    '',
    '',
    'GOOD',
    'MUMB',
  ]);
  const buf = await wb.xlsx.writeBuffer();
  return Buffer.from(buf);
}

export async function exportEntriesBuffer(rows: any[]): Promise<Buffer> {
  const wb = new ExcelJS.Workbook();
  const ws = wb.addWorksheet('Business Diary');
  ws.addRow([...DIARY_IMPORT_HEADERS]);
  ws.getRow(1).font = { bold: true };
  for (const r of rows) {
    ws.addRow([
      r.serialNo,
      r.departmentCategory || '',
      r.assignedToName || '',
      r.liaisonName || '',
      r.city || '',
      r.year || '',
      r.companyName || '',
      r.contactName || '',
      r.mobileNumber || '',
      r.alternateNumber || '',
      r.companyEmail || '',
      r.remarks || '',
      r.frontImageUrl || '',
      r.backImageUrl || '',
      r.rating || '',
      r.officeBranch || '',
    ]);
  }
  const buf = await wb.xlsx.writeBuffer();
  return Buffer.from(buf);
}
