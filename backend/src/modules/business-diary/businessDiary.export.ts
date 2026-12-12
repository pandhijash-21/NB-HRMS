import ExcelJS from 'exceljs';
import PDFDocument from 'pdfkit';
import { formatInKolkata } from '../visitors/visitorSchedule';

export type ExportColumnDef<T> = {
  key: string;
  label: string;
  weight: number;
  getValue: (row: T) => string | number;
};

export function resolveExportColumns<T>(
  catalog: readonly ExportColumnDef<T>[],
  defaultKeys: readonly string[],
  requested?: string | string[],
): ExportColumnDef<T>[] {
  const byKey = new Map(catalog.map((c) => [c.key, c]));
  const raw = Array.isArray(requested) ? requested.join(',') : String(requested || '');
  const picks = raw
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean)
    .map((k) => byKey.get(k))
    .filter((c): c is ExportColumnDef<T> => Boolean(c));

  if (picks.length > 0) {
    // Deduplicate while preserving requested order.
    const seen = new Set<string>();
    return picks.filter((c) => {
      if (seen.has(c.key)) return false;
      seen.add(c.key);
      return true;
    });
  }
  return defaultKeys.map((k) => byKey.get(k)).filter((c): c is ExportColumnDef<T> => Boolean(c));
}

export async function buildExcelTableBuffer<T>(
  sheetName: string,
  columns: readonly ExportColumnDef<T>[],
  rows: readonly T[],
): Promise<Buffer> {
  const wb = new ExcelJS.Workbook();
  wb.creator = 'NB HRMS & CRM';
  wb.created = new Date();
  const ws = wb.addWorksheet(sheetName, { views: [{ state: 'frozen', ySplit: 1 }] });

  const headerRow = ws.addRow(columns.map((c) => c.label));
  headerRow.font = { bold: true, color: { argb: 'FFFFFFFF' } };
  headerRow.fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: 'FF1F2937' },
  };
  headerRow.alignment = { vertical: 'middle' };
  headerRow.height = 24;

  const maxLens = columns.map((c) => Math.max(c.label.length + 2, 10));
  for (const r of rows) {
    const vals = columns.map((c, idx) => {
      const v = c.getValue(r);
      const s = String(v ?? '');
      if (s.length + 2 > maxLens[idx]) maxLens[idx] = Math.min(44, s.length + 2);
      return v;
    });
    ws.addRow(vals);
  }

  columns.forEach((_c, idx) => {
    ws.getColumn(idx + 1).width = Math.min(44, Math.max(12, maxLens[idx]));
  });

  const buf = await wb.xlsx.writeBuffer();
  return Buffer.from(buf);
}

export async function buildPdfTableBuffer<T>(
  title: string,
  columns: readonly ExportColumnDef<T>[],
  rows: readonly T[],
  opts?: { filterSummary?: string },
): Promise<Buffer> {
  return new Promise<Buffer>((resolve, reject) => {
    const doc = new PDFDocument({
      size: 'A4',
      layout: 'landscape',
      margin: 28,
      bufferPages: true,
    });
    const chunks: Buffer[] = [];
    doc.on('data', (c: Buffer) => chunks.push(c));
    doc.on('error', reject);
    doc.on('end', () => resolve(Buffer.concat(chunks)));

    const pageLeft = doc.page.margins.left;
    const pageRight = doc.page.width - doc.page.margins.right;
    const usableW = pageRight - pageLeft;
    const bottomLimit = doc.page.height - doc.page.margins.bottom - 18;

    const totalWeight = columns.reduce((acc, c) => acc + c.weight, 0) || 1;
    const colWidths = columns.map((c) => (c.weight / totalWeight) * usableW);

    const drawBanner = () => {
      doc.fillColor('#1A1A1C').font('Helvetica-Bold').fontSize(15).text(title, pageLeft, doc.y);
      const stamp = `${formatInKolkata(new Date())} (Asia/Kolkata) • ${rows.length} record${rows.length === 1 ? '' : 's'}`;
      doc.fillColor('#555555').font('Helvetica').fontSize(8.5).text(stamp, pageLeft, doc.y + 2);
      if (opts?.filterSummary) {
        doc.fillColor('#6B7280').font('Helvetica').fontSize(8).text(`Filters: ${opts.filterSummary}`, pageLeft, doc.y + 2, {
          width: usableW,
        });
      }
      doc.moveDown(0.6);
    };

    const drawTableHeader = (y: number): number => {
      const hdrH = 22;
      doc.save();
      doc.rect(pageLeft, y, usableW, hdrH).fill('#1F2937');
      doc.fillColor('#FFFFFF').font('Helvetica-Bold').fontSize(8);
      let x = pageLeft;
      columns.forEach((c, idx) => {
        const w = colWidths[idx];
        doc.text(c.label, x + 4, y + 6, { width: Math.max(12, w - 8), lineBreak: false, ellipsis: true });
        x += w;
      });
      doc.restore();
      return y + hdrH;
    };

    drawBanner();
    let y = drawTableHeader(doc.y);

    if (rows.length === 0) {
      doc.fillColor('#6B7280').font('Helvetica').fontSize(10).text('No records matched the selected filters.', pageLeft, y + 14);
    } else {
      rows.forEach((row, rowIdx) => {
        const cellTexts = columns.map((c) => {
          const val = c.getValue(row);
          return val == null || val === '' ? '—' : String(val);
        });
        doc.font('Helvetica').fontSize(7.8);
        let maxTextH = 12;
        cellTexts.forEach((txt, idx) => {
          const w = Math.max(12, colWidths[idx] - 8);
          const h = doc.heightOfString(txt, { width: w });
          if (h > maxTextH) maxTextH = h;
        });
        const rowH = Math.min(46, Math.max(18, Math.ceil(maxTextH) + 8));

        if (y + rowH > bottomLimit) {
          doc.addPage({ size: 'A4', layout: 'landscape', margin: 28 });
          y = drawTableHeader(doc.page.margins.top);
        }

        if (rowIdx % 2 === 1) {
          doc.save();
          doc.rect(pageLeft, y, usableW, rowH).fill('#F8F7F4');
          doc.restore();
        }
        doc.save();
        doc.strokeColor('#E5E7EB').lineWidth(0.5).moveTo(pageLeft, y + rowH).lineTo(pageRight, y + rowH).stroke();
        doc.restore();

        doc.fillColor('#111827').font('Helvetica').fontSize(7.8);
        let x = pageLeft;
        cellTexts.forEach((txt, idx) => {
          const w = colWidths[idx];
          doc.text(txt, x + 4, y + 4, {
            width: Math.max(12, w - 8),
            height: rowH - 6,
            ellipsis: true,
          });
          x += w;
        });
        y += rowH;
      });
    }

    const range = doc.bufferedPageRange();
    for (let i = 0; i < range.count; i++) {
      doc.switchToPage(i);
      doc.fillColor('#9CA3AF').font('Helvetica').fontSize(7.5).text(
        `Page ${i + 1} of ${range.count}`,
        pageLeft,
        doc.page.height - doc.page.margins.bottom + 2,
        { width: usableW, align: 'right' },
      );
    }

    doc.end();
  });
}

export const DIARY_EXPORT_COLUMNS: readonly ExportColumnDef<any>[] = [
  { key: 'serialNo', label: 'SR.NO', weight: 6, getValue: (r) => r.serialNo ?? '' },
  { key: 'departmentCategory', label: 'Department/Category', weight: 12, getValue: (r) => r.departmentCategory || '' },
  { key: 'assignedToName', label: 'ASSIGN TO', weight: 12, getValue: (r) => r.assignedToName || '' },
  { key: 'liaisonName', label: 'Liaison Name', weight: 11, getValue: (r) => r.liaisonName || '' },
  { key: 'city', label: 'City', weight: 9, getValue: (r) => r.city || '' },
  { key: 'year', label: 'YEAR', weight: 6, getValue: (r) => r.year || '' },
  { key: 'companyName', label: 'Company Name', weight: 14, getValue: (r) => r.companyName || '' },
  { key: 'contactName', label: 'Name', weight: 12, getValue: (r) => r.contactName || '' },
  { key: 'mobileNumber', label: 'Mobile Number', weight: 11, getValue: (r) => r.mobileNumber || '' },
  { key: 'alternateNumber', label: 'Alternate Number', weight: 11, getValue: (r) => r.alternateNumber || '' },
  { key: 'companyEmail', label: 'Company Email ID', weight: 14, getValue: (r) => r.companyEmail || '' },
  { key: 'remarks', label: 'Remarks', weight: 15, getValue: (r) => r.remarks || '' },
  { key: 'frontImageUrl', label: 'Front', weight: 10, getValue: (r) => r.frontImageUrl || '' },
  { key: 'backImageUrl', label: 'Back', weight: 10, getValue: (r) => r.backImageUrl || '' },
  { key: 'rating', label: 'Good/Better/Best', weight: 9, getValue: (r) => r.rating || '' },
  { key: 'officeBranch', label: 'Office/Branch', weight: 9, getValue: (r) => r.officeBranch || '' },
];

export const DIARY_DEFAULT_EXCEL_KEYS = DIARY_EXPORT_COLUMNS.map((c) => c.key);

export const DIARY_DEFAULT_PDF_KEYS = [
  'serialNo',
  'contactName',
  'companyName',
  'mobileNumber',
  'departmentCategory',
  'city',
  'year',
  'assignedToName',
  'rating',
  'remarks',
] as const;

export const VISITOR_EXPORT_COLUMNS: readonly ExportColumnDef<any>[] = [
  { key: 'passNumber', label: 'Pass No', weight: 11, getValue: (r) => r.passNumber || '' },
  { key: 'visitorName', label: 'Visitor Name', weight: 13, getValue: (r) => r.visitorName || '' },
  { key: 'phoneNumber', label: 'Mobile', weight: 10, getValue: (r) => r.phoneNumber || '' },
  { key: 'email', label: 'Email', weight: 13, getValue: (r) => r.email || '' },
  { key: 'companyName', label: 'Company', weight: 12, getValue: (r) => r.companyName || '' },
  { key: 'clientName', label: 'Client', weight: 11, getValue: (r) => r.clientName || '' },
  { key: 'visitorType', label: 'Visitor Type', weight: 10, getValue: (r) => r.visitorType || '' },
  { key: 'status', label: 'Status', weight: 9, getValue: (r) => r.status || '' },
  { key: 'buildingName', label: 'Building', weight: 11, getValue: (r) => r.buildingName || '' },
  { key: 'hostName', label: 'Host', weight: 12, getValue: (r) => r.hostName || '' },
  { key: 'hostDepartment', label: 'Host Dept', weight: 10, getValue: (r) => r.hostDepartment || '' },
  { key: 'purpose', label: 'Purpose', weight: 12, getValue: (r) => r.purpose || '' },
  { key: 'meetingLocation', label: 'Location', weight: 10, getValue: (r) => r.meetingLocation || '' },
  {
    key: 'checkInTime',
    label: 'Check-In / Expected (IST)',
    weight: 14,
    getValue: (r) => {
      const dt = r.status === 'EXPECTED' && r.expectedAt ? r.expectedAt : r.checkInTime;
      return dt ? formatInKolkata(new Date(dt)) : '';
    },
  },
  { key: 'entryCode', label: 'Entry Code', weight: 8, getValue: (r) => r.entryCode || '' },
  { key: 'checkInVia', label: 'Check-In Via', weight: 9, getValue: (r) => r.checkInVia || '' },
  { key: 'membersCount', label: 'Members', weight: 6, getValue: (r) => r.membersCount ?? 1 },
  { key: 'vehicleNumber', label: 'Vehicle', weight: 9, getValue: (r) => r.vehicleNumber || '' },
  { key: 'remarks', label: 'Remarks', weight: 13, getValue: (r) => r.remarks || '' },
];

export const VISITOR_DEFAULT_EXPORT_KEYS = [
  'passNumber',
  'visitorName',
  'phoneNumber',
  'companyName',
  'visitorType',
  'status',
  'buildingName',
  'hostName',
  'purpose',
  'checkInTime',
  'entryCode',
] as const;
