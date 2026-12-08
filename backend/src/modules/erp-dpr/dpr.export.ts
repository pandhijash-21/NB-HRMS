import ExcelJS from 'exceljs';
import PDFDocument from 'pdfkit';

/** Normalize labour label to Skilled / Unskilled when possible; else keep name. */
export function labourCategory(name: string): string {
  const n = String(name || '').trim();
  if (!n) return 'Labour';
  if (/unskilled|helper|naka/i.test(n)) return 'Unskilled';
  if (/skilled|^labour$|^labor$/i.test(n)) return 'Skilled';
  return n;
}

function fmtDate(d: Date | string): string {
  const dt = d instanceof Date ? d : new Date(d);
  if (Number.isNaN(dt.getTime())) return '';
  const dd = String(dt.getUTCDate()).padStart(2, '0');
  const mm = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const yyyy = dt.getUTCFullYear();
  return `${dd}-${mm}-${yyyy}`;
}

function sheetNameForDate(d: Date | string): string {
  const dt = d instanceof Date ? d : new Date(d);
  if (Number.isNaN(dt.getTime())) return 'DPR';
  return String(dt.getUTCDate()).padStart(2, '0');
}

function siteLabel(projectName?: string | null): string {
  return (projectName || 'Site').trim() || 'Site';
}

function blockLabel(line: { towerName?: string | null }): string {
  return line.towerName?.trim() || '—';
}

function floorLabel(line: { floorNo?: number | null }): string {
  // -999 = ALL floors (must not collide with basement -1,-2,…)
  if (line.floorNo === -999) return 'ALL';
  if (line.floorNo == null) return '—';
  if (line.floorNo === 0) return 'Ground';
  // Basements as -1, -2, -3
  if (line.floorNo < 0) return String(line.floorNo);
  return String(line.floorNo);
}

function unitLabel(line: { unitLabel?: string | null }): string {
  return line.unitLabel?.trim() || '—';
}

export type DprMaterialReportRow = {
  srNo: number;
  date: string;
  site: string;
  supplierName: string;
  challanNumber: string | null;
  material: string;
  detailGrade: string;
  vehicleNo: string | null;
  time: string | null;
  qtyReceived?: number;
  qtyAccepted?: number;
  unitCode?: string | null;
  poNumber?: string | null;
  qcStatus?: string;
};

export type DprExportSource = {
  dprNo: string;
  reportDate: Date;
  createdByName?: string | null;
  remarks?: string | null;
  project?: { name?: string | null; projectNo?: number | null } | null;
  materialReport?: {
    rows?: DprMaterialReportRow[];
    receiveByMaterial?: Record<string, number>;
  } | null;
  lines: Array<{
    contractorName?: string | null;
    activityName?: string | null;
    taskName?: string | null;
    towerName?: string | null;
    floorNo?: number | null;
    unitLabel?: string | null;
    unitCode?: string | null;
    consumedQty?: unknown;
    completionPct?: unknown;
    statusCode?: string | null;
    gradeCode?: string | null;
    remarks?: string | null;
    labour?: Array<{ name?: string | null; consumedQty?: unknown; remarks?: string | null }>;
    materials?: Array<{
      itemName?: string | null;
      brand?: string | null;
      size?: string | null;
      unitCode?: string | null;
      consumedQty?: unknown;
      remarks?: string | null;
    }>;
    machines?: Array<{
      itemName?: string | null;
      brand?: string | null;
      unitCode?: string | null;
      size?: string | null;
      consumedQty?: unknown;
      remarks?: string | null;
    }>;
  }>;
};

/** Combine task remarks with per-labour remarks for export columns. */
function lineRemarksWithLabour(line: {
  remarks?: string | null;
  labour?: Array<{ name?: string | null; remarks?: string | null }>;
}): string {
  const parts: string[] = [];
  const task = String(line.remarks ?? '').trim();
  if (task) parts.push(task);
  for (const lb of line.labour || []) {
    const r = String(lb.remarks ?? '').trim();
    if (!r) continue;
    const name = String(lb.name ?? '').trim();
    parts.push(name ? `${name}: ${r}` : r);
  }
  return parts.join(' · ');
}

const thinBorder: Partial<ExcelJS.Borders> = {
  top: { style: 'thin', color: { argb: 'FF334155' } },
  left: { style: 'thin', color: { argb: 'FF334155' } },
  bottom: { style: 'thin', color: { argb: 'FF334155' } },
  right: { style: 'thin', color: { argb: 'FF334155' } },
};

const headerFill: ExcelJS.Fill = {
  type: 'pattern',
  pattern: 'solid',
  fgColor: { argb: 'FF1E3A5F' },
};
const sectionFill: ExcelJS.Fill = {
  type: 'pattern',
  pattern: 'solid',
  fgColor: { argb: 'FF0F766E' },
};
const totalFill: ExcelJS.Fill = {
  type: 'pattern',
  pattern: 'solid',
  fgColor: { argb: 'FFDBEAFE' },
};
const altRowFill: ExcelJS.Fill = {
  type: 'pattern',
  pattern: 'solid',
  fgColor: { argb: 'FFF8FAFC' },
};

function styleHeaderRow(row: ExcelJS.Row, colCount: number) {
  row.height = 28;
  for (let c = 1; c <= colCount; c++) {
    const cell = row.getCell(c);
    cell.fill = headerFill;
    cell.font = { bold: true, color: { argb: 'FFFFFFFF' }, size: 10 };
    cell.alignment = { vertical: 'middle', horizontal: 'center', wrapText: true };
    cell.border = thinBorder;
  }
}

function collectLabourCats(dpr: DprExportSource): string[] {
  const set = new Set<string>();
  for (const line of dpr.lines || []) {
    for (const lb of line.labour || []) {
      const qty = Number(lb.consumedQty ?? 0);
      if (qty <= 0) continue;
      set.add(labourCategory(String(lb.name || '')));
    }
  }
  // Prefer Skilled then Unskilled first when present
  const preferred = ['Skilled', 'Unskilled'];
  const ordered: string[] = [];
  for (const p of preferred) {
    if (set.has(p)) {
      ordered.push(p);
      set.delete(p);
    }
  }
  ordered.push(...[...set].sort((a, b) => a.localeCompare(b)));
  if (ordered.length === 0) ordered.push('Skilled', 'Unskilled');
  return ordered;
}

/**
 * Daily Report Excel — Site → Block → Floor → Unit → Activity → Task + labour cats.
 */
export async function buildDprDailyReportXlsx(
  dpr: DprExportSource,
): Promise<{ buffer: Buffer; fileName: string }> {
  const projectName = siteLabel(dpr.project?.name);
  const labourCats = collectLabourCats(dpr);
  const showGrade = (dpr.lines || []).some((l) => String(l.gradeCode || '').trim());
  const wb = new ExcelJS.Workbook();
  wb.creator = 'NB CRM';
  wb.created = new Date();
  const ws = wb.addWorksheet(sheetNameForDate(dpr.reportDate), {
    views: [{ state: 'frozen', ySplit: 3 }],
  });

  const baseHeaders = [
    'Site',
    'Block',
    'Floor',
    'Unit',
    'Agency',
    'Activity',
    'Task',
  ];
  const headers = [
    ...baseHeaders,
    ...labourCats,
    'Remarks',
    'Completion %',
    'Status',
    ...(showGrade ? ['Grade'] : []),
  ];
  const colCount = headers.length;

  ws.mergeCells(1, 1, 1, colCount);
  const title = ws.getCell(1, 1);
  title.value = projectName;
  title.font = { bold: true, size: 16, color: { argb: 'FF1E3A5F' } };
  title.alignment = { horizontal: 'center', vertical: 'middle' };
  ws.getRow(1).height = 26;

  ws.mergeCells(2, 1, 2, colCount);
  const sub = ws.getCell(2, 1);
  sub.value = `DAILY REPORT  —  ${fmtDate(dpr.reportDate)}  —  ${dpr.dprNo}${
    dpr.createdByName ? `  —  By ${dpr.createdByName}` : ''
  }`;
  sub.font = { bold: true, size: 11 };
  sub.alignment = { horizontal: 'center', vertical: 'middle' };
  ws.getRow(2).height = 22;

  const headerRow = ws.addRow(headers);
  styleHeaderRow(headerRow, colCount);

  const labourTotals: Record<string, number> = {};
  for (const c of labourCats) labourTotals[c] = 0;
  let dataRowIdx = 0;

  for (const line of dpr.lines || []) {
    const cats: Record<string, number> = {};
    for (const c of labourCats) cats[c] = 0;
    for (const lb of line.labour || []) {
      const qty = Number(lb.consumedQty ?? 0);
      if (!qty) continue;
      const cat = labourCategory(String(lb.name || ''));
      if (cats[cat] == null) cats[cat] = 0;
      cats[cat] += qty;
      if (labourTotals[cat] == null) labourTotals[cat] = 0;
      labourTotals[cat] += qty;
    }

    const values = [
      projectName,
      blockLabel(line),
      floorLabel(line),
      unitLabel(line),
      line.contractorName || '',
      line.activityName || '',
      line.taskName || '',
      ...labourCats.map((c) => (cats[c] ? cats[c] : '')),
      lineRemarksWithLabour(line),
      line.completionPct != null && line.completionPct !== ''
        ? Number(line.completionPct)
        : '',
      line.statusCode || '',
      ...(showGrade ? [line.gradeCode || ''] : []),
    ];
    const row = ws.addRow(values);
    dataRowIdx += 1;
    row.eachCell((cell) => {
      cell.border = thinBorder;
      cell.alignment = { vertical: 'middle', wrapText: true };
      if (dataRowIdx % 2 === 0) cell.fill = altRowFill;
    });
  }

  const totalRow = ws.addRow([
    projectName.toUpperCase(),
    '',
    '',
    '',
    '',
    '',
    'TOTAL MANPOWER',
    ...labourCats.map((c) => labourTotals[c] || 0),
    '',
    '',
    '',
    ...(showGrade ? [''] : []),
  ]);
  totalRow.eachCell((cell) => {
    cell.border = thinBorder;
    cell.fill = totalFill;
    cell.font = { bold: true };
  });

  // Material consumption
  ws.addRow([]);
  const matTitle = ws.addRow(['MATERIAL CONSUMPTION']);
  ws.mergeCells(matTitle.number, 1, matTitle.number, Math.min(8, colCount));
  matTitle.getCell(1).fill = sectionFill;
  matTitle.getCell(1).font = { bold: true, color: { argb: 'FFFFFFFF' } };
  matTitle.getCell(1).border = thinBorder;

  const matHeader = ws.addRow([
    'Material',
    'Description',
    'Opening',
    'Today Receive',
    'Daily Consumption',
    'Closing',
    'Unit',
    'Remarks',
  ]);
  styleHeaderRow(matHeader, 8);

  type MatAgg = {
    itemName: string;
    description: string;
    unit: string;
    consumed: number;
    remarks: string;
  };
  const matMap = new Map<string, MatAgg>();
  for (const line of dpr.lines || []) {
    for (const m of line.materials || []) {
      const name = String(m.itemName || '').trim();
      if (!name) continue;
      const key = name.toLowerCase();
      const desc = [m.brand, m.size].filter(Boolean).join(' / ');
      const existing = matMap.get(key);
      const qty = Number(m.consumedQty ?? 0);
      if (existing) {
        existing.consumed += qty;
        if (!existing.description && desc) existing.description = desc;
        if (!existing.unit && m.unitCode) existing.unit = String(m.unitCode);
        if (m.remarks) {
          existing.remarks = existing.remarks
            ? `${existing.remarks}; ${m.remarks}`
            : String(m.remarks);
        }
      } else {
        matMap.set(key, {
          itemName: name,
          description: desc,
          unit: String(m.unitCode || ''),
          consumed: qty,
          remarks: String(m.remarks || ''),
        });
      }
    }
  }

  if (matMap.size === 0) {
    const empty = ws.addRow(['—', 'No materials logged on this DPR', '', '', '', '', '', '']);
    empty.eachCell((c) => {
      c.border = thinBorder;
    });
  } else {
    for (const m of matMap.values()) {
      const r = ws.addRow([
        m.itemName,
        m.description,
        '',
        '',
        m.consumed || '',
        '',
        m.unit,
        m.remarks,
      ]);
      r.eachCell((c) => {
        c.border = thinBorder;
      });
    }
  }

  // Machinery
  const macTitle = ws.addRow(['MACHINERY']);
  ws.mergeCells(macTitle.number, 1, macTitle.number, 7);
  macTitle.getCell(1).fill = sectionFill;
  macTitle.getCell(1).font = { bold: true, color: { argb: 'FFFFFFFF' } };

  type MacAgg = { itemName: string; unit: string; hours: number; remarks: string };
  const macMap = new Map<string, MacAgg>();
  for (const line of dpr.lines || []) {
    for (const m of line.machines || []) {
      const name = String(m.itemName || '').trim();
      if (!name) continue;
      const key = name.toLowerCase();
      const qty = Number(m.consumedQty ?? 0);
      const unit = String(m.unitCode || 'Hour');
      const existing = macMap.get(key);
      if (existing) existing.hours += qty;
      else {
        macMap.set(key, {
          itemName: name,
          unit,
          hours: qty,
          remarks: [m.brand, m.size, m.remarks].filter(Boolean).join(' / '),
        });
      }
    }
  }
  if (macMap.size === 0) {
    const r = ws.addRow(['—', '', '', '', '', '', 'Hour']);
    r.eachCell((c) => {
      c.border = thinBorder;
    });
  } else {
    for (const m of macMap.values()) {
      const r = ws.addRow([m.itemName, m.remarks, '', '', m.hours || '', '', m.unit]);
      r.eachCell((c) => {
        c.border = thinBorder;
      });
    }
  }

  // Material report (store inwards)
  ws.addRow([]);
  const mrTitle = ws.addRow(['MATERIAL REPORT (Store inwards / challans)']);
  ws.mergeCells(mrTitle.number, 1, mrTitle.number, 10);
  mrTitle.getCell(1).fill = sectionFill;
  mrTitle.getCell(1).font = { bold: true, color: { argb: 'FFFFFFFF' } };

  const mrHeader = ws.addRow([
    'Sr',
    'Date',
    'Site',
    'Supplier',
    'Challan',
    'Material',
    'Detail/Grade',
    'Vehicle',
    'Time',
    'Qty',
    'Unit',
  ]);
  styleHeaderRow(mrHeader, 11);

  const challanRows = dpr.materialReport?.rows || [];
  if (!challanRows.length) {
    const r = ws.addRow(['—', '', '', 'No store inwards for this date', '', '', '', '', '', '', '']);
    r.eachCell((c) => {
      c.border = thinBorder;
    });
  } else {
    for (const row of challanRows) {
      const r = ws.addRow([
        row.srNo,
        row.date,
        row.site,
        row.supplierName,
        row.challanNumber || '',
        row.material,
        row.detailGrade || '',
        row.vehicleNo || '',
        row.time || '',
        row.qtyAccepted ?? row.qtyReceived ?? '',
        row.unitCode || '',
      ]);
      r.eachCell((c) => {
        c.border = thinBorder;
      });
    }
  }

  ws.addRow([]);
  ws.addRow(['STORE INCHARGE :', '', '', 'ENGINEER (E) :', '', '', '', 'ENGINEER (E) :']);
  if (dpr.remarks) {
    ws.addRow([]);
    ws.addRow(['REMARKS', dpr.remarks]);
  }
  ws.addRow([]);
  ws.addRow([`Generated from ERP DPR ${dpr.dprNo}`, `By ${dpr.createdByName || '—'}`]);

  ws.columns = [
    { width: 18 },
    { width: 14 },
    { width: 10 },
    { width: 12 },
    { width: 18 },
    { width: 18 },
    { width: 22 },
    ...labourCats.map(() => ({ width: 12 })),
    { width: 28 },
    { width: 12 },
    { width: 14 },
    ...(showGrade ? [{ width: 10 }] : []),
  ];

  const buffer = Buffer.from(await wb.xlsx.writeBuffer());
  const safeProject = projectName.replace(/[^a-zA-Z0-9_\- ]/g, '').trim().replace(/\s+/g, '_');
  const fileName = `DPR_${safeProject || 'Project'}_${fmtDate(dpr.reportDate).replace(/-/g, '')}_${dpr.dprNo}.xlsx`;
  return { buffer, fileName };
}

/**
 * Daily Report PDF — same hierarchy as Excel preview.
 */
export async function buildDprDailyReportPdf(
  dpr: DprExportSource,
): Promise<{ buffer: Buffer; fileName: string }> {
  const projectName = siteLabel(dpr.project?.name);
  const labourCats = collectLabourCats(dpr);
  const showGrade = (dpr.lines || []).some((l) => String(l.gradeCode || '').trim());
  const doc = new PDFDocument({ margin: 36, size: 'A4', layout: 'landscape' });
  const chunks: Buffer[] = [];
  doc.on('data', (c) => chunks.push(c as Buffer));

  const done = new Promise<Buffer>((resolve, reject) => {
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);
  });

  doc.fillColor('#1E3A5F').fontSize(16).font('Helvetica-Bold').text(projectName, { align: 'center' });
  doc.moveDown(0.3);
  doc
    .fillColor('#0F172A')
    .fontSize(12)
    .text(`DAILY REPORT — ${fmtDate(dpr.reportDate)} — ${dpr.dprNo}`, { align: 'center' });
  if (dpr.createdByName) {
    doc.fontSize(9).fillColor('#64748B').text(`By ${dpr.createdByName}`, { align: 'center' });
  }
  doc.moveDown(0.8);

  // Landscape A4 usable ~770pt; give Remarks the largest share so text is not clipped
  const labourW = labourCats.length > 4 ? 30 : 36;
  const remarksW = Math.max(
    140,
    770 -
      (58 + 44 + 36 + 36 + 52 + 52 + 58 + labourCats.length * labourW + 32 + 44 + (showGrade ? 32 : 0)),
  );
  const colW = [
    58,
    44,
    36,
    36,
    52,
    52,
    58,
    ...labourCats.map(() => labourW),
    remarksW,
    32,
    44,
    ...(showGrade ? [32] : []),
  ];
  const headers = [
    'Site',
    'Block',
    'Floor',
    'Unit',
    'Agency',
    'Activity',
    'Task',
    ...labourCats,
    'Remarks',
    '%',
    'Status',
    ...(showGrade ? ['Grade'] : []),
  ];

  const drawRow = (cells: string[], opts?: { header?: boolean; total?: boolean }) => {
    const startX = doc.x;
    const pageBottom = doc.page.height - 36;
    doc.font(opts?.header || opts?.total ? 'Helvetica-Bold' : 'Helvetica').fontSize(7);
    let h = opts?.header ? 22 : 16;
    if (!opts?.header) {
      for (let i = 0; i < cells.length; i++) {
        const w = colW[i] ?? 50;
        // Full content height — do not cap/clip remarks
        const needed = doc.heightOfString(cells[i] ?? '', { width: w - 4 }) + 8;
        if (needed > h) h = needed;
      }
    }
    if (doc.y + h > pageBottom) {
      doc.addPage();
    }
    const drawY = doc.y;
    let x = startX;
    for (let i = 0; i < cells.length; i++) {
      const w = colW[i] ?? 50;
      doc
        .rect(x, drawY, w, h)
        .fillAndStroke(
          opts?.header ? '#1E3A5F' : opts?.total ? '#DBEAFE' : '#FFFFFF',
          '#334155',
        );
      doc
        .fillColor(opts?.header ? '#FFFFFF' : '#0F172A')
        .font(opts?.header || opts?.total ? 'Helvetica-Bold' : 'Helvetica')
        .fontSize(7)
        // No height clamp — full remarks must remain visible
        .text(cells[i] ?? '', x + 2, drawY + 3, {
          width: w - 4,
          height: h - 4,
          ellipsis: false,
        });
      x += w;
    }
    doc.y = drawY + h;
    doc.x = startX;
  };

  drawRow(headers, { header: true });

  const labourTotals: Record<string, number> = {};
  for (const c of labourCats) labourTotals[c] = 0;

  for (const line of dpr.lines || []) {
    const cats: Record<string, number> = {};
    for (const c of labourCats) cats[c] = 0;
    for (const lb of line.labour || []) {
      const qty = Number(lb.consumedQty ?? 0);
      if (!qty) continue;
      const cat = labourCategory(String(lb.name || ''));
      cats[cat] = (cats[cat] || 0) + qty;
      labourTotals[cat] = (labourTotals[cat] || 0) + qty;
    }
    const rowCells = [
      projectName,
      blockLabel(line),
      floorLabel(line),
      unitLabel(line),
      line.contractorName || '',
      line.activityName || '',
      line.taskName || '',
      ...labourCats.map((c) => (cats[c] ? String(cats[c]) : '')),
      lineRemarksWithLabour(line),
      line.completionPct != null && line.completionPct !== '' ? String(line.completionPct) : '',
      line.statusCode || '',
      ...(showGrade ? [line.gradeCode || ''] : []),
    ];
    // Pre-measure so we can put header + full remarks row on a new page together
    doc.font('Helvetica').fontSize(7);
    let rowH = 16;
    for (let i = 0; i < rowCells.length; i++) {
      const w = colW[i] ?? 50;
      const needed = doc.heightOfString(rowCells[i] ?? '', { width: w - 4 }) + 8;
      if (needed > rowH) rowH = needed;
    }
    if (doc.y + rowH > doc.page.height - 36) {
      doc.addPage();
      drawRow(headers, { header: true });
    }
    drawRow(rowCells);
  }

  drawRow(
    [
      projectName.toUpperCase(),
      '',
      '',
      '',
      '',
      '',
      'TOTAL MANPOWER',
      ...labourCats.map((c) => String(labourTotals[c] || 0)),
      '',
      '',
      '',
      ...(showGrade ? [''] : []),
    ],
    { total: true },
  );

  doc.moveDown(1);
  doc.fontSize(10).fillColor('#0F766E').font('Helvetica-Bold').text('Material Consumption');
  doc.moveDown(0.3);
  doc.font('Helvetica').fontSize(8).fillColor('#0F172A');
  let anyMat = false;
  for (const line of dpr.lines || []) {
    for (const m of line.materials || []) {
      if (!m.itemName) continue;
      anyMat = true;
      doc.text(
        `• ${m.itemName} — ${Number(m.consumedQty ?? 0)} ${m.unitCode || ''} ${m.remarks ? `(${m.remarks})` : ''}`,
      );
    }
  }
  if (!anyMat) doc.text('No materials logged on this DPR');

  doc.moveDown(0.8);
  doc.fontSize(9).fillColor('#64748B').text(`Generated from ERP DPR ${dpr.dprNo}`);

  doc.end();
  const buffer = await done;
  const safeProject = projectName.replace(/[^a-zA-Z0-9_\- ]/g, '').trim().replace(/\s+/g, '_');
  const fileName = `DPR_${safeProject || 'Project'}_${fmtDate(dpr.reportDate).replace(/-/g, '')}_${dpr.dprNo}.pdf`;
  return { buffer, fileName };
}
