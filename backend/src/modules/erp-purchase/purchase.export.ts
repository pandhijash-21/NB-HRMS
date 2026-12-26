import ExcelJS from 'exceljs';
import * as fs from 'fs';
import * as path from 'path';
import PDFDocument from 'pdfkit';
import { sealPurchaseOrder } from './purchase-doc-seal';

/** Default PO Terms & Conditions */
export const DEFAULT_PO_TERMS: string[] = [
  'Financial : 30-45 Days from the date of material received and Invoice date.',
  'Payment Terms : As agreed / quoted. Invoice must mention this PO number on every bill.',
  'General : Above mentioned AMOUNT is as per agreed GST treatment. Loading & Unloading as agreed. Freight / transport as per terms below. (Rate Validity 1 Year from the date of PO unless stated otherwise)',
  'Transport / Freight : Transport arrangement as agreed. Freight extra at actual unless quoted inclusive. Delivery challan / e-way bill mandatory with each consignment.',
  'Delivery Schedule : Supply as per site requirement / delivery schedule communicated by Project / Store. Delay may attract withholding without prejudice to other rights.',
  'Delivery - Place & Time : At the shipping / site address mentioned in this PO, during working hours, unless otherwise instructed in writing.',
  'General : Dispute if any, are subject to Ahmedabad Jurisdiction.',
  'General : NB Developer LLP reserves the right to terminate this PO without any prior notice and without assigning any reason thereof.',
  'Important Note : You have to get clearance for quality execution from NB Developer prior to dispatch of the material from the factory / yard.',
  'Note : Please mention Purchase Order Number in all transactions, invoices, challans and correspondence.',
  'Payment : Payment / Invoice amount shall be calculated as per actual qty received at site / measured by us / weighed at weigh bridge of our choice. ZERO qty tolerance unless agreed in writing.',
  'Every Load should be Quality / Quantity checked at site before unloading is completed.',
  'Rejection / Replacement : If the received material is in damaged/broken condition or not meeting the given specification then vendor have to take back the material at no extra cost to us and replace within agreed time.',
  'Safety Procedure : You shall be responsible for the safety of your as well as our workmen and machineries while unloading the material. Necessary safety gears to be provided by you for your unloading workmen.',
  'Specification : Specification shall be as per IS standards. Material supplied shall meet IS / approved brand / grade as stated. Collect detailed specs from project office if necessary.',
];

export function parseTerms(raw: unknown): string[] {
  if (Array.isArray(raw)) {
    return raw.map((t) => String(t ?? '').trim()).filter(Boolean);
  }
  if (typeof raw === 'string' && raw.trim()) {
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) {
        return parsed.map((t) => String(t ?? '').trim()).filter(Boolean);
      }
    } catch {
      return raw
        .split(/\r?\n/)
        .map((t) => t.trim())
        .filter(Boolean);
    }
  }
  return [...DEFAULT_PO_TERMS];
}

function fmtDate(d: Date | string | null | undefined): string {
  if (!d) return '';
  const dt = d instanceof Date ? d : new Date(d);
  if (Number.isNaN(dt.getTime())) return '';
  const dd = String(dt.getUTCDate()).padStart(2, '0');
  const mm = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const yyyy = dt.getUTCFullYear();
  return `${dd}/${mm}/${yyyy}`;
}

function money(n: number): number {
  return Math.round(n * 100) / 100;
}

function csVendorQuoteCell(
  line: { brand?: string | null; rate: unknown } | undefined,
  asPdf: boolean,
): string | number {
  if (!line) return asPdf ? '—' : '';
  const brand = String(line.brand ?? '').trim();
  const rate = money(Number(line.rate));
  if (!brand) return asPdf ? `₹${rate.toFixed(2)}` : rate;
  return asPdf ? `${brand}\n₹${rate.toFixed(2)}` : `${brand}\n${rate.toFixed(2)}`;
}

/**
 * PDFKit Helvetica / WinAnsi cannot encode many Unicode chars (em dash, middle dot, etc.).
 * Sanitize every string that goes into PDF text drawing.
 */
function pdfSafe(input: unknown): string {
  return String(input ?? '')
    .replace(/[\u2018\u2019\u201A\u201B]/g, "'")
    .replace(/[\u201C\u201D\u201E]/g, '"')
    .replace(/[\u2013\u2014\u2212]/g, '-')
    .replace(/\u2022/g, '*')
    .replace(/\u00B7/g, ' - ')
    .replace(/\u2026/g, '...')
    .replace(/\u00A0/g, ' ')
    .replace(/₹/g, 'Rs.')
    .replace(/[^\t\n\r\x20-\x7E]/g, '');
}

/** Wrap PDFKit so every measured/drawn string is WinAnsi-safe (prevents 400 on export). */
function bindPdfSafeText(doc: InstanceType<typeof PDFDocument>) {
  const originalText = doc.text.bind(doc);
  const originalHeight = doc.heightOfString.bind(doc);
  const originalWidth = doc.widthOfString.bind(doc);
  (doc as { text: typeof doc.text }).text = ((text: unknown, ...args: unknown[]) => {
    return (originalText as (...a: unknown[]) => unknown)(pdfSafe(text), ...args);
  }) as typeof doc.text;
  doc.heightOfString = ((text: string, options?: unknown) =>
    originalHeight(pdfSafe(text), options as Parameters<typeof originalHeight>[1])) as typeof doc.heightOfString;
  doc.widthOfString = ((text: string, options?: unknown) =>
    originalWidth(pdfSafe(text), options as Parameters<typeof originalWidth>[1])) as typeof doc.widthOfString;
}

/** PO commercial totals — mirrors quotation freight + GST rules. */
export function computePoCommercialTotals(input: {
  subtotal: number;
  gstMode?: string | null;
  gstTaxType?: string | null;
  cgstRate?: number | null;
  sgstRate?: number | null;
  igstRate?: number | null;
  freightMode?: string | null;
  freightAmount?: number | null;
  freightGstApplicable?: boolean | null;
}) {
  const subtotal = money(Math.max(0, input.subtotal));
  const gstMode = String(input.gstMode || 'EXCLUSIVE').toUpperCase() === 'INCLUSIVE'
    ? 'INCLUSIVE'
    : 'EXCLUSIVE';
  const gstTaxType =
    String(input.gstTaxType || '').toUpperCase() === 'IGST' ? 'IGST' : 'CGST_SGST';
  const freightMode =
    String(input.freightMode || 'INCLUSIVE').toUpperCase() === 'EXCLUSIVE'
      ? 'EXCLUSIVE'
      : 'INCLUSIVE';
  const freightAmount = money(Math.max(0, Number(input.freightAmount ?? 0)));
  const freightAdd = freightMode === 'EXCLUSIVE' ? freightAmount : 0;
  const freightGstApplicable = Boolean(input.freightGstApplicable);
  const gstOnFreight =
    gstMode === 'EXCLUSIVE' && freightMode === 'EXCLUSIVE' && freightGstApplicable;
  const taxableBase = gstOnFreight ? money(subtotal + freightAdd) : subtotal;

  const cgstRate = Number(input.cgstRate ?? 0);
  const sgstRate = Number(input.sgstRate ?? 0);
  const igstRate = Number(input.igstRate ?? 0);

  let cgst = 0;
  let sgst = 0;
  let igst = 0;
  if (gstMode === 'EXCLUSIVE') {
    if (gstTaxType === 'IGST') {
      igst = money((taxableBase * igstRate) / 100);
    } else {
      cgst = money((taxableBase * cgstRate) / 100);
      sgst = money((taxableBase * sgstRate) / 100);
    }
  }

  const grand = gstOnFreight
    ? money(taxableBase + cgst + sgst + igst)
    : money(subtotal + cgst + sgst + igst + freightAdd);

  const freightLabel =
    freightMode === 'INCLUSIVE'
      ? 'Freight: Inclusive (in item rates)'
      : gstOnFreight
        ? `Freight (extra, GST excluded): ${freightAmount.toFixed(2)} - added to taxable, then GST applied`
        : `Freight (extra, GST included): ${freightAmount.toFixed(2)} - added as-is to grand total`;

  /** Ordered money rows for PO Excel/PDF - always show freight when exclusive. */
  const totalRows: Array<{ label: string; value: number; emphasize?: boolean }> = [];
  if (gstOnFreight && freightAdd > 0) {
    totalRows.push({ label: 'Subtotal (freight excluded)', value: subtotal });
    totalRows.push({ label: 'Freight (extra, GST excluded)', value: freightAdd });
    totalRows.push({ label: 'Taxable Amount (subtotal + freight)', value: taxableBase });
  } else {
    totalRows.push({ label: 'Subtotal / Taxable Amount', value: subtotal });
  }
  if (gstMode === 'EXCLUSIVE') {
    if (gstTaxType === 'IGST') {
      totalRows.push({ label: `IGST @ ${igstRate}%`, value: igst });
    } else {
      totalRows.push({ label: `CGST @ ${cgstRate}%`, value: cgst });
      totalRows.push({ label: `SGST @ ${sgstRate}%`, value: sgst });
    }
  }
  if (freightAdd > 0 && !gstOnFreight) {
    totalRows.push({ label: 'Freight (extra, GST included - as-is)', value: freightAdd });
  }
  totalRows.push({ label: 'Grand Total', value: grand, emphasize: true });

  return {
    subtotal,
    taxableBase,
    gstMode,
    gstTaxType,
    useIgst: gstTaxType === 'IGST',
    cgstRate,
    sgstRate,
    igstRate,
    cgst,
    sgst,
    igst,
    freightMode,
    freightAmount,
    freightAdd,
    freightGstApplicable,
    gstOnFreight,
    grand,
    freightLabel,
    totalRows,
  };
}

/** Vendor title like "Darsh Corporation - Jigarbhai - 9998982103" — no separate contact rows. */
function formatVendorTitle(
  name: string,
  contactPerson?: string | null,
  contactNumber?: string | null,
): string {
  const parts = [String(name || '').trim()];
  const person = String(contactPerson || '').trim();
  const phone = String(contactNumber || '').trim();
  if (person && !parts[0].toLowerCase().includes(person.toLowerCase())) {
    parts.push(person);
  }
  if (phone && !parts.join(' ').includes(phone)) {
    parts.push(phone);
  }
  return parts.filter(Boolean).join(' - ');
}

/** NB HUB / CRM brand — matches Flutter AppColors (bronze + charcoal / blue). */
const BRAND = {
  navy: 'FF212F3D',
  navyHex: '#212F3D',
  gold: 'FFC5A059',
  goldHex: '#C5A059',
  goldDark: 'FFA37F3E',
  soft: 'FFF4F4F4',
  softBand: 'FFF8F1E3',
  final: 'FFE8F5E9',
  text: 'FF334155',
  textHex: '#334155',
  muted: 'FF64748B',
  mutedHex: '#64748B',
  border: 'FFE0E0E0',
  borderHex: '#E0E0E0',
  white: 'FFFFFFFF',
  whiteHex: '#FFFFFF',
  teal: 'FF0F766E',
  tealHex: '#0F766E',
} as const;

const ONES = [
  '',
  'One',
  'Two',
  'Three',
  'Four',
  'Five',
  'Six',
  'Seven',
  'Eight',
  'Nine',
  'Ten',
  'Eleven',
  'Twelve',
  'Thirteen',
  'Fourteen',
  'Fifteen',
  'Sixteen',
  'Seventeen',
  'Eighteen',
  'Nineteen',
];
const TENS = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];

function twoDigits(n: number): string {
  if (n < 20) return ONES[n];
  const t = Math.floor(n / 10);
  const o = n % 10;
  return `${TENS[t]}${o ? ` ${ONES[o]}` : ''}`.trim();
}

function amountInWords(amount: number): string {
  if (!Number.isFinite(amount) || amount < 0) return '';
  const rupees = Math.floor(amount);
  const paise = Math.round((amount - rupees) * 100);
  if (rupees === 0 && paise === 0) return 'Rupees Zero Only';

  const parts: string[] = [];
  let n = rupees;
  const crore = Math.floor(n / 10000000);
  n %= 10000000;
  const lakh = Math.floor(n / 100000);
  n %= 100000;
  const thousand = Math.floor(n / 1000);
  n %= 1000;
  const hundred = Math.floor(n / 100);
  const rest = n % 100;

  if (crore) parts.push(`${twoDigits(crore)} Crore`);
  if (lakh) parts.push(`${twoDigits(lakh)} Lakh`);
  if (thousand) parts.push(`${twoDigits(thousand)} Thousand`);
  if (hundred) parts.push(`${ONES[hundred]} Hundred`);
  if (rest) parts.push(twoDigits(rest));

  let words = `Rupees ${parts.join(' ')}`;
  if (paise > 0) words += ` and ${twoDigits(paise)} Paise`;
  return `${words} Only`;
}

export type CsExportInput = {
  companyName?: string | null;
  purchaseRequest: {
    prNumber: string;
    status: string;
    projectName?: string | null;
    lines: Array<{
      id?: string | null;
      itemName: string;
      unitCode?: string | null;
      qty: number;
      brand?: string | null;
      size?: string | null;
    }>;
  };
  quotations: Array<{
    quotationNo: string;
    vendorName: string;
    status: string;
    totalAmount: number;
    finalAmount?: number | null;
    gstNo?: string | null;
    gstMode?: string | null;
    gstTaxType?: string | null;
    cgstRate?: number | null;
    sgstRate?: number | null;
    igstRate?: number | null;
    cgstAmount?: number | null;
    sgstAmount?: number | null;
    igstAmount?: number | null;
    freightMode?: string | null;
    freightAmount?: number | null;
    paymentTerms?: string | null;
    deliveryDays?: number | null;
    warrantyMonths?: number | null;
    remarks?: string | null;
    rating?: string | number | null;
    comparisonRank?: string | null;
    contactPerson?: string | null;
    contactNumber?: string | null;
    contactEmail?: string | null;
    address?: string | null;
    panNo?: string | null;
    lines: Array<{
      purchaseRequestLineId?: string | null;
      itemName: string;
      materialId?: string | null;
      qty: number;
      rate: number;
      amount: number;
      unitCode?: string | null;
      brand?: string | null;
      size?: string | null;
    }>;
  }>;
};

type CsLineMeta = {
  itemLabel: string;
  make: string;
  uom: string;
  qty: number;
};

function buildCsLineRows(input: CsExportInput): {
  lineKeys: string[];
  lineMeta: Record<string, CsLineMeta>;
} {
  const { purchaseRequest: pr, quotations } = input;
  const prById = new Map<string, CsExportInput['purchaseRequest']['lines'][number]>();
  for (const l of pr.lines) {
    if (l.id) prById.set(l.id, l);
  }

  const lineKeys: string[] = [];
  const lineMeta: Record<string, CsLineMeta> = {};

  const recordLine = (
    key: string,
    itemName: string,
    makeRaw?: string | null,
    uomRaw?: string | null,
    qtyRaw?: number | null,
    sizeRaw?: string | null,
  ) => {
    if (lineMeta[key]) return;
    const size = String(sizeRaw ?? '').trim();
    lineMeta[key] = {
      itemLabel: size ? `${itemName} (Size: ${size})` : itemName,
      make: String(makeRaw ?? '').trim() || '—',
      uom: String(uomRaw ?? '').trim() || '—',
      qty: Number(qtyRaw ?? 0),
    };
  };

  for (const q of quotations) {
    for (const l of q.lines) {
      const key = l.purchaseRequestLineId || `${l.itemName}|${l.materialId ?? ''}`;
      if (!lineKeys.includes(key)) lineKeys.push(key);
      const prLine = l.purchaseRequestLineId ? prById.get(l.purchaseRequestLineId) : undefined;
      recordLine(
        key,
        l.itemName,
        prLine?.brand ?? l.brand,
        l.unitCode ?? prLine?.unitCode,
        l.qty ?? prLine?.qty,
        l.size ?? prLine?.size,
      );
    }
  }

  // Prefer PR line order when available
  if (pr.lines.length) {
    const ordered: string[] = [];
    for (const l of pr.lines) {
      const key = l.id || `${l.itemName}|`;
      if (!ordered.includes(key)) {
        ordered.push(key);
        recordLine(key, l.itemName, l.brand, l.unitCode, l.qty, l.size);
      }
      if (lineMeta[key]) {
        const requested = String(l.brand ?? '').trim();
        lineMeta[key].make = requested || '—';
      }
    }
    for (const k of lineKeys) {
      if (!ordered.includes(k)) ordered.push(k);
    }
    lineKeys.length = 0;
    lineKeys.push(...ordered);
  }

  return { lineKeys, lineMeta };
}

export async function buildComparisonSheetXlsx(
  input: CsExportInput,
): Promise<{ buffer: Buffer; fileName: string }> {
  const { purchaseRequest: pr, quotations } = input;
  const { lineKeys, lineMeta } = buildCsLineRows(input);

  const leftCols = 4; // Item, Make, UOM, Qty
  const colCount = leftCols + Math.max(quotations.length, 1);
  const currencyFmt = '₹#,##0.00';
  const headerFill: ExcelJS.Fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: BRAND.navy },
  };
  const goldFill: ExcelJS.Fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: BRAND.gold },
  };
  const altFill: ExcelJS.Fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: BRAND.soft },
  };
  const summaryFill: ExcelJS.Fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: BRAND.softBand },
  };
  const finalFill: ExcelJS.Fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: BRAND.final },
  };
  const thin: Partial<ExcelJS.Borders> = {
    top: { style: 'thin', color: { argb: BRAND.border } },
    left: { style: 'thin', color: { argb: BRAND.border } },
    bottom: { style: 'thin', color: { argb: BRAND.border } },
    right: { style: 'thin', color: { argb: BRAND.border } },
  };

  const wb = new ExcelJS.Workbook();
  wb.creator = 'NB CRM';
  wb.created = new Date();
  const ws = wb.addWorksheet('Comparison Sheet', {
    views: [{ state: 'frozen', ySplit: 6 }],
  });

  // Row 1: brand strip + logo (logo sits clear of the navy title band)
  const companyTitle = String(input.companyName || '').trim() || 'NB Developer LLP';
  ws.mergeCells(1, 1, 1, colCount);
  ws.getCell(1, 1).value = companyTitle;
  ws.getCell(1, 1).font = { bold: true, size: 12, color: { argb: BRAND.navy } };
  ws.getCell(1, 1).alignment = { horizontal: 'left', vertical: 'middle' };
  ws.getRow(1).height = 48;

  ws.mergeCells(2, 1, 2, colCount);
  const title = ws.getCell(2, 1);
  title.value = 'COMPARISON SHEET';
  title.font = { bold: true, size: 16, color: { argb: BRAND.white } };
  title.fill = headerFill;
  title.alignment = { horizontal: 'center', vertical: 'middle' };
  ws.getRow(2).height = 28;

  ws.mergeCells(3, 1, 3, colCount);
  ws.getCell(3, 1).value = [
    `PR No.: ${pr.prNumber}`,
    `Status: ${pr.status}`,
    pr.projectName ? `Project: ${pr.projectName}` : '',
  ]
    .filter(Boolean)
    .join('   |   ');
  ws.getCell(3, 1).font = { size: 10, color: { argb: BRAND.text }, bold: true };
  ws.getCell(3, 1).fill = goldFill;
  ws.getCell(3, 1).alignment = { vertical: 'middle' };
  ws.getRow(3).height = 20;

  ws.getRow(4).height = 8;

  const headerRow = ws.getRow(6);
  headerRow.values = [
    'Item',
    'Make',
    'UOM',
    'Qty',
    ...quotations.map((q) =>
      `${formatVendorTitle(q.vendorName, q.contactPerson, q.contactNumber)}\n(${q.quotationNo})`,
    ),
  ];
  headerRow.height = 62;
  for (let c = 1; c <= colCount; c++) {
    const cell = headerRow.getCell(c);
    cell.font = { bold: true, size: 10, color: { argb: 'FFFFFFFF' } };
    cell.fill = headerFill;
    cell.alignment = {
      horizontal: c === 1 ? 'left' : 'center',
      vertical: 'middle',
      wrapText: true,
    };
    cell.border = thin;
  }

  let rowIdx = 7;
  for (let i = 0; i < lineKeys.length; i++) {
    const key = lineKeys[i];
    const meta = lineMeta[key];
    const row = ws.getRow(rowIdx);
    const values: (string | number)[] = [
      meta?.itemLabel ?? key,
      meta?.make ?? '—',
      meta?.uom ?? '—',
      meta?.qty ?? 0,
    ];
    for (const q of quotations) {
      const line = q.lines.find(
        (l) => (l.purchaseRequestLineId || `${l.itemName}|${l.materialId ?? ''}`) === key,
      );
      values.push(csVendorQuoteCell(line, false));
    }
    row.values = values;
    for (let c = 1; c <= colCount; c++) {
      const cell = row.getCell(c);
      cell.border = thin;
      cell.alignment = {
        horizontal: c <= 2 ? 'left' : c <= 4 ? 'center' : 'right',
        vertical: 'middle',
        wrapText: true,
      };
      if (c > leftCols && typeof values[c - 1] === 'number') {
        cell.numFmt = currencyFmt;
      }
      if (i % 2 === 1) cell.fill = altFill;
    }
    rowIdx++;
  }

  rowIdx++; // blank spacer

  const pushSummary = (
    label: string,
    values: (string | number)[],
    opts?: { fill?: ExcelJS.Fill; bold?: boolean },
  ) => {
    const row = ws.getRow(rowIdx);
    row.values = [label, '', '', '', ...values];
    ws.mergeCells(rowIdx, 1, rowIdx, leftCols);
    for (let c = 1; c <= colCount; c++) {
      const cell = row.getCell(c);
      cell.border = thin;
      cell.font = { bold: !!opts?.bold || c === 1, size: 10 };
      cell.alignment = {
        horizontal: c <= leftCols ? 'left' : 'right',
        vertical: 'middle',
        wrapText: true,
      };
      if (opts?.fill) cell.fill = opts.fill;
      if (c > leftCols && typeof values[c - leftCols - 1] === 'number') {
        cell.numFmt = currencyFmt;
      }
    }
    rowIdx++;
  };

  pushSummary(
    'Subtotal',
    quotations.map((q) => money(Number(q.totalAmount))),
    { fill: summaryFill, bold: true },
  );

  pushSummary(
    'GST',
    quotations.map((q) => {
      if ((q.gstMode ?? 'INCLUSIVE') === 'INCLUSIVE') return 'Inclusive';
      if (q.gstTaxType === 'IGST') {
        return `Exclusive IGST ${q.igstRate ?? 0}% = ₹${money(Number(q.igstAmount ?? 0)).toFixed(2)}`;
      }
      return `Exclusive CGST ${q.cgstRate ?? 0}% (₹${money(Number(q.cgstAmount ?? 0)).toFixed(2)}) + SGST ${q.sgstRate ?? 0}% (₹${money(Number(q.sgstAmount ?? 0)).toFixed(2)})`;
    }),
    { fill: summaryFill },
  );

  pushSummary(
    'Freight',
    quotations.map((q) =>
      (q.freightMode ?? 'INCLUSIVE') === 'INCLUSIVE'
        ? 'Inclusive'
        : `Exclusive ₹${money(Number(q.freightAmount ?? 0)).toFixed(2)}`,
    ),
    { fill: summaryFill },
  );

  pushSummary(
    'Final amount',
    quotations.map((q) => money(Number(q.finalAmount ?? q.totalAmount))),
    { fill: finalFill, bold: true },
  );

  pushSummary(
    'Email',
    quotations.map((q) => q.contactEmail ?? ''),
  );
  pushSummary(
    'Address',
    quotations.map((q) => q.address ?? ''),
  );
  pushSummary(
    'GST No.',
    quotations.map((q) => q.gstNo ?? ''),
  );
  pushSummary(
    'PAN',
    quotations.map((q) => q.panNo ?? ''),
  );
  pushSummary(
    'Payment terms',
    quotations.map((q) => q.paymentTerms ?? ''),
  );
  pushSummary(
    'Delivery Day(s) / Work Period',
    quotations.map((q) => q.deliveryDays ?? ''),
  );
  pushSummary(
    'Warranty (months)',
    quotations.map((q) => q.warrantyMonths ?? ''),
  );
  pushSummary(
    'Vendor remarks',
    quotations.map((q) => q.remarks ?? ''),
  );
  pushSummary(
    'Status',
    quotations.map((q) => q.status),
  );
  pushSummary(
    'CS Rank',
    quotations.map((q) => q.comparisonRank ?? ''),
    { fill: summaryFill, bold: true },
  );

  ws.getColumn(1).width = 34;
  ws.getColumn(2).width = 18;
  ws.getColumn(3).width = 12;
  ws.getColumn(4).width = 12;
  for (let c = 5; c <= colCount; c++) {
    ws.getColumn(c).width = 30;
  }

  const logoBuf = loadLogoBuffer();
  if (logoBuf) {
    try {
      const imgId = wb.addImage({
        buffer: Buffer.from(logoBuf) as unknown as ExcelJS.Buffer,
        extension: 'png',
      });
      // Top-right of brand row (row 1) — clear of navy title band
      ws.addImage(imgId, {
        tl: { col: Math.max(colCount - 1.15, 0), row: 0.12 },
        ext: { width: 110, height: 48 },
        editAs: 'oneCell',
      });
    } catch (e) {
      console.warn('[purchase.export] CS logo embed failed:', e);
    }
  }

  const arrayBuf = await wb.xlsx.writeBuffer();
  const buffer = Buffer.from(arrayBuf);
  const safePr = pr.prNumber.replace(/[^\w.-]+/g, '_');
  return { buffer, fileName: `CS_${safePr}.xlsx` };
}

/**
 * Comparison Sheet PDF — landscape, same rows as Excel.
 */
export async function buildComparisonSheetPdf(
  input: CsExportInput,
): Promise<{ buffer: Buffer; fileName: string }> {
  const { purchaseRequest: pr, quotations } = input;
  const { lineKeys, lineMeta } = buildCsLineRows(input);

  const doc = new PDFDocument({ margin: 36, size: 'A4', layout: 'landscape' });
  bindPdfSafeText(doc);
  const chunks: Buffer[] = [];
  doc.on('data', (c) => chunks.push(c as Buffer));
  const done = new Promise<Buffer>((resolve, reject) => {
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);
  });

  const pageW = doc.page.width;
  const left = 36;
  const right = pageW - 36;
  const contentW = pageW - 72;

  // Logo reserved on the right so the navy title never covers it (same idea as PO PDF)
  const logoW = 72;
  const logoH = 40;
  let hasLogo = false;
  const logoBuf = loadLogoBuffer();
  if (logoBuf) {
    try {
      doc.image(logoBuf, right - logoW, 22, { fit: [logoW, logoH], align: 'right' });
      hasLogo = true;
    } catch {
      /* optional */
    }
  }

  const companyTitle = String(input.companyName || '').trim() || 'NB Developer LLP';
  doc
    .fillColor(BRAND.navyHex)
    .font('Helvetica-Bold')
    .fontSize(12)
    .text(companyTitle, left, 28, {
      width: contentW - (hasLogo ? logoW + 12 : 0),
    });

  const bannerY = Math.max(doc.y, hasLogo ? 22 + logoH : 28) + 8;
  doc.rect(left, bannerY, contentW, 26).fill(BRAND.navyHex);
  doc
    .fillColor(BRAND.whiteHex)
    .font('Helvetica-Bold')
    .fontSize(16)
    .text('COMPARISON SHEET', left, bannerY + 6, { width: contentW, align: 'center' });
  doc.rect(left, bannerY + 26, contentW, 18).fill(BRAND.goldHex);
  doc
    .font('Helvetica-Bold')
    .fontSize(9)
    .fillColor(BRAND.navyHex)
    .text(
      [
        `PR No.: ${pr.prNumber}`,
        `Status: ${pr.status}`,
        pr.projectName ? `Project: ${pr.projectName}` : '',
      ]
        .filter(Boolean)
        .join('  |  '),
      left,
      bannerY + 30,
      { width: contentW, align: 'center' },
    );
  doc.y = bannerY + 52;

  const itemW = 135;
  const makeW = 60;
  const uomW = 38;
  const qtyW = 42;
  const leftColsW = itemW + makeW + uomW + qtyW;
  const vendorW = Math.max(80, (contentW - leftColsW) / Math.max(quotations.length, 1));
  const colW = [itemW, makeW, uomW, qtyW, ...quotations.map(() => vendorW)];

  const drawRowWithWidths = (
    cells: string[],
    widths: number[],
    opts?: { header?: boolean; total?: boolean },
  ) => {
    const startX = left;
    doc.font(opts?.header || opts?.total ? 'Helvetica-Bold' : 'Helvetica').fontSize(7.5);
    let rowH = opts?.header ? 28 : 16;
    for (let i = 0; i < cells.length; i++) {
      const w = widths[i] ?? 80;
      const hNeeded = doc.heightOfString(String(cells[i] ?? ''), { width: w - 6 }) + 10;
      if (hNeeded > rowH) rowH = hNeeded;
    }
    if (doc.y + rowH > doc.page.height - 36) {
      doc.addPage();
    }
    const drawY = doc.y;
    let x = startX;
    for (let i = 0; i < cells.length; i++) {
      const w = widths[i] ?? 80;
      doc.rect(x, drawY, w, rowH).fillAndStroke(
        opts?.header ? BRAND.navyHex : opts?.total ? '#E8F5E9' : BRAND.whiteHex,
        BRAND.borderHex,
      );
      // height matches measured rowH so wrap fits; reset y so sibling cells stay aligned
      doc
        .fillColor(opts?.header ? BRAND.whiteHex : BRAND.textHex)
        .font(opts?.header || opts?.total ? 'Helvetica-Bold' : 'Helvetica')
        .fontSize(7.5)
        .text(String(cells[i] ?? ''), x + 3, drawY + 4, {
          width: w - 6,
          height: rowH - 6,
          align: i === 0 ? 'left' : 'center',
        });
      doc.y = drawY;
      x += w;
    }
    doc.y = drawY + rowH;
    doc.x = startX;
  };

  drawRowWithWidths(
    [
      'Item',
      'Make',
      'UOM',
      'Qty',
      ...quotations.map(
        (q) =>
          `${formatVendorTitle(q.vendorName, q.contactPerson, q.contactNumber)}\n(${q.quotationNo})`,
      ),
    ],
    colW,
    { header: true },
  );

  for (const key of lineKeys) {
    const meta = lineMeta[key];
    drawRowWithWidths(
      [
        meta?.itemLabel ?? key,
        meta?.make ?? '—',
        meta?.uom ?? '—',
        meta ? String(meta.qty) : '—',
        ...quotations.map((q) => {
          const line = q.lines.find(
            (l) => (l.purchaseRequestLineId || `${l.itemName}|${l.materialId ?? ''}`) === key,
          );
          return String(csVendorQuoteCell(line, true));
        }),
      ],
      colW,
    );
  }

  const summaryWidths = [leftColsW, ...quotations.map(() => vendorW)];
  const summary = (
    label: string,
    values: string[],
    total?: boolean,
  ) => drawRowWithWidths([label, ...values], summaryWidths, { total });

  summary(
    'Subtotal',
    quotations.map((q) => `₹${money(Number(q.totalAmount)).toFixed(2)}`),
    true,
  );
  summary(
    'GST',
    quotations.map((q) => {
      if ((q.gstMode ?? 'INCLUSIVE') === 'INCLUSIVE') return 'Inclusive';
      if (q.gstTaxType === 'IGST') {
        return `IGST ${q.igstRate ?? 0}% = ₹${money(Number(q.igstAmount ?? 0)).toFixed(2)}`;
      }
      return `CGST ${q.cgstRate ?? 0}% + SGST ${q.sgstRate ?? 0}%`;
    }),
  );
  summary(
    'Freight',
    quotations.map((q) =>
      (q.freightMode ?? 'INCLUSIVE') === 'INCLUSIVE'
        ? 'Inclusive'
        : `Extra ₹${money(Number(q.freightAmount ?? 0)).toFixed(2)}`,
    ),
  );
  summary(
    'Final amount',
    quotations.map((q) => `₹${money(Number(q.finalAmount ?? q.totalAmount)).toFixed(2)}`),
    true,
  );
  summary(
    'Email',
    quotations.map((q) => q.contactEmail || '—'),
  );
  summary(
    'Address',
    quotations.map((q) => q.address || '—'),
  );
  summary(
    'GST No.',
    quotations.map((q) => q.gstNo || '—'),
  );
  summary(
    'PAN',
    quotations.map((q) => q.panNo || '—'),
  );
  summary(
    'Payment terms',
    quotations.map((q) => q.paymentTerms || '—'),
  );
  summary(
    'Delivery Day(s) / Work Period',
    quotations.map((q) => (q.deliveryDays != null ? String(q.deliveryDays) : '—')),
  );
  summary(
    'Warranty (months)',
    quotations.map((q) => (q.warrantyMonths != null ? String(q.warrantyMonths) : '—')),
  );
  summary(
    'Vendor remarks',
    quotations.map((q) => q.remarks || '—'),
  );
  summary(
    'Status',
    quotations.map((q) => q.status),
  );
  summary(
    'CS Rank',
    quotations.map((q) => q.comparisonRank || '—'),
    true,
  );

  doc.end();
  const buffer = await done;
  const safePr = pr.prNumber.replace(/[^\w.-]+/g, '_');
  return { buffer, fileName: `CS_${safePr}.pdf` };
}

export type PoExportInput = {
  po: {
    poNumber: string;
    orderDate: Date | string;
    vendorName: string;
    totalAmount?: number | null;
    remarks?: string | null;
    cgstRate?: number | null;
    sgstRate?: number | null;
    termsAndConditions?: unknown;
    shippingAddress?: string | null;
    billingAddress?: string | null;
    storeContactName?: string | null;
    storeContactPhone?: string | null;
  };
  quotation?: {
    quotationNo?: string | null;
    quotationDate?: Date | string | null;
    address?: string | null;
    gstNo?: string | null;
    panNo?: string | null;
    vendorName?: string | null;
    paymentTerms?: string | null;
    deliveryDays?: number | null;
    warrantyMonths?: number | null;
    remarks?: string | null;
    rating?: number | null;
    gstMode?: string | null;
    gstTaxType?: string | null;
    cgstRate?: number | null;
    sgstRate?: number | null;
    igstRate?: number | null;
    freightMode?: string | null;
    freightAmount?: number | null;
    freightGstApplicable?: boolean | null;
  } | null;
  vendor?: {
    name?: string | null;
    contactPerson?: string | null;
    phone?: string | null;
    email?: string | null;
    mobileNo?: string | null;
    alternateMobileNo?: string | null;
    paymentTerms?: string | null;
    address?: string | null;
    gstNo?: string | null;
    panNo?: string | null;
  } | null;
  project?: { name?: string | null; address?: string | null } | null;
  purchaseRequest?: {
    prNumber?: string | null;
    prDate?: Date | string | null;
  } | null;
  organization?: {
    name?: string | null;
    address1?: string | null;
    address2?: string | null;
    city?: string | null;
    state?: string | null;
    pinCode?: string | null;
    gstNo?: string | null;
    panNo?: string | null;
    contactPerson?: string | null;
    phone?: string | null;
  } | null;
  items: Array<{
    itemName: string;
    brand?: string | null;
    size?: string | null;
    hsnCode?: string | null;
    unitCode?: string | null;
    orderedQty: number;
    rate?: number | null;
    amount?: number | null;
  }>;
};

function orgAddress(org: PoExportInput['organization']): string {
  if (!org) return '';
  return [
    org.address1,
    org.address2,
    [org.city, org.state, org.pinCode].filter(Boolean).join(' '),
  ]
    .filter(Boolean)
    .join(', ');
}

function resolveLogoPath(): string | null {
  const candidates = [
    // Packaged next to the API (preferred for PDF/XLSX in prod + local)
    path.resolve(process.cwd(), 'assets/nb-logo.png'),
    path.resolve(__dirname, '../../../assets/nb-logo.png'),
    path.resolve(__dirname, '../../../../assets/nb-logo.png'),
    // Always-synced source tree (used by Dockerfile.prod to seed /app/assets)
    path.resolve(process.cwd(), 'src/assets/nb-logo.png'),
    path.resolve(__dirname, '../../assets/nb-logo.png'),
    path.resolve(process.cwd(), 'frontend/public/nb-logo.png'),
    path.resolve(process.cwd(), '../frontend/public/nb-logo.png'),
    path.resolve(process.cwd(), 'nb_crm_flutter/assets/images/nb-logo.png'),
    path.resolve(process.cwd(), '../nb_crm_flutter/assets/images/nb-logo.png'),
    path.resolve(__dirname, '../../../../frontend/public/nb-logo.png'),
    path.resolve(__dirname, '../../../../nb_crm_flutter/assets/images/nb-logo.png'),
  ];
  for (const p of candidates) {
    try {
      if (fs.existsSync(p)) return p;
    } catch {
      /* ignore */
    }
  }
  console.warn('[purchase.export] NB logo not found — PDF/XLSX will omit logo');
  return null;
}

function loadLogoBuffer(): Buffer | null {
  const p = resolveLogoPath();
  if (!p) return null;
  try {
    return fs.readFileSync(p);
  } catch (e) {
    console.warn('[purchase.export] Failed to read logo:', e);
    return null;
  }
}

const thinBorder: Partial<ExcelJS.Borders> = {
  top: { style: 'thin', color: { argb: BRAND.navy } },
  left: { style: 'thin', color: { argb: BRAND.navy } },
  bottom: { style: 'thin', color: { argb: BRAND.navy } },
  right: { style: 'thin', color: { argb: BRAND.navy } },
};

function boxRange(ws: ExcelJS.Worksheet, r1: number, c1: number, r2: number, c2: number) {
  for (let r = r1; r <= r2; r++) {
    for (let c = c1; c <= c2; c++) {
      ws.getCell(r, c).border = thinBorder;
    }
  }
}

/**
 * Professional Purchase Order workbook — logo, addresses, GST lines, full TnC.
 */
export async function buildPurchaseOrderXlsx(
  input: PoExportInput,
): Promise<{ buffer: Buffer; fileName: string }> {
  const { po, items } = input;
  const org = input.organization;
  const companyName = org?.name || 'NB Developer LLP';
  const companyAddr = orgAddress(org);
  const companyGst = org?.gstNo ?? '';
  const companyPan = org?.panNo ?? '';

  const q = input.quotation;
  const lineSubtotal = money(
    items.reduce((s, it) => {
      const amt =
        it.amount != null
          ? Number(it.amount)
          : Number(it.orderedQty || 0) * Number(it.rate || 0);
      return s + amt;
    }, 0),
  );
  const totals = computePoCommercialTotals({
    subtotal: lineSubtotal,
    gstMode: q?.gstMode,
    gstTaxType: q?.gstTaxType,
    cgstRate: Number(q?.cgstRate ?? po.cgstRate ?? 9),
    sgstRate: Number(q?.sgstRate ?? po.sgstRate ?? 9),
    igstRate: Number(q?.igstRate ?? 0),
    freightMode: q?.freightMode,
    freightAmount: q?.freightAmount,
    freightGstApplicable: q?.freightGstApplicable,
  });
  const { useIgst, cgstRate, sgstRate, igstRate, grand, freightLabel, totalRows } = totals;
  const lineGstPct = totals.gstMode === 'INCLUSIVE' ? 0 : useIgst ? igstRate : cgstRate + sgstRate;

  const vendorName = input.vendor?.name || po.vendorName || q?.vendorName || '';
  const vendorAddr = input.vendor?.address || q?.address || '';
  const vendorGst = input.vendor?.gstNo || q?.gstNo || '';
  const vendorPan = input.vendor?.panNo || q?.panNo || '';
  const contactPerson = input.vendor?.contactPerson || '';
  const contactNumber =
    input.vendor?.mobileNo || input.vendor?.phone || input.vendor?.alternateMobileNo || '';
  const vendorTitle = formatVendorTitle(vendorName, contactPerson, contactNumber);
  const vendorEmail = input.vendor?.email || '';
  const shipTo =
    (po.shippingAddress || '').trim() ||
    [input.project?.name, input.project?.address].filter(Boolean).join('\n') ||
    companyAddr;
  const terms = parseTerms(po.termsAndConditions);
  const paymentTerms =
    q?.paymentTerms || input.vendor?.paymentTerms || '';
  const deliveryDays = q?.deliveryDays;
  const warrantyMonths = q?.warrantyMonths;
  const vendorRemarks = q?.remarks || '';
  const vendorRating = q?.rating;
  const billingOverride = (po.billingAddress || '').trim();
  const billLines = billingOverride
    ? billingOverride.split(/\r?\n/).map((l) => l.trim()).filter(Boolean)
    : [
        companyName,
        companyAddr,
        org?.contactPerson ? `Contact: ${org.contactPerson}` : '',
        org?.phone ? `Phone: ${org.phone}` : '',
        companyGst ? `GSTIN: ${companyGst}` : '',
        companyPan ? `PAN: ${companyPan}` : '',
      ].filter(Boolean);

  const seal = sealPurchaseOrder({
    poNumber: po.poNumber,
    orderDate: po.orderDate,
    vendorName,
    grandTotal: grand,
  });

  const wb = new ExcelJS.Workbook();
  wb.creator = companyName;
  wb.lastModifiedBy = seal.producerTag;
  wb.keywords = `ctrl:${seal.controlCode};fp:${seal.fingerprint}`;
  wb.description = `Purchase Order ${po.poNumber}`;
  wb.category = 'Purchase Order';
  wb.created = new Date();
  wb.modified = new Date();
  const ws = wb.addWorksheet('Purchase Order', {
    pageSetup: {
      paperSize: 9,
      orientation: 'portrait',
      fitToPage: true,
      fitToWidth: 1,
      fitToHeight: 0,
      margins: { left: 0.4, right: 0.4, top: 0.5, bottom: 0.5, header: 0.2, footer: 0.2 },
    },
    views: [{ showGridLines: false }],
  });

  // A..J
  ws.columns = [
    { width: 5 },
    { width: 28 },
    { width: 14 },
    { width: 10 },
    { width: 10 },
    { width: 12 },
    { width: 12 },
    { width: 11 },
    { width: 12 },
    { width: 14 },
  ];

  const navy = BRAND.navy;
  const teal = BRAND.gold;
  const soft = BRAND.soft;
  const headerFill: ExcelJS.Fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: navy } };
  const bandFill: ExcelJS.Fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: soft } };
  const totalFill: ExcelJS.Fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: BRAND.softBand },
  };

  // ── Header: company (L) · title (C) · logo + meta (R) ─────────────────────
  ws.mergeCells(1, 1, 1, 6);
  const companyCell = ws.getCell(1, 1);
  companyCell.value = companyName;
  companyCell.font = { bold: true, size: 16, color: { argb: navy } };
  companyCell.alignment = { vertical: 'middle', horizontal: 'left' };
  ws.getRow(1).height = 22;

  ws.mergeCells(2, 1, 2, 6);
  ws.getCell(2, 1).value = companyAddr || '';
  ws.getCell(2, 1).font = { size: 9, color: { argb: 'FF475569' } };
  ws.getCell(2, 1).alignment = { wrapText: true };
  ws.getRow(2).height = 28;

  ws.mergeCells(3, 1, 3, 6);
  ws.getCell(3, 1).value = [
    companyGst ? `GSTIN: ${companyGst}` : '',
    companyPan ? `PAN: ${companyPan}` : '',
    org?.phone ? `Ph: ${org.phone}` : '',
  ]
    .filter(Boolean)
    .join('  |  ');
  ws.getCell(3, 1).font = { size: 9, color: { argb: 'FF475569' } };

  // Logo top-right
  const logoBuf = loadLogoBuffer();
  if (logoBuf) {
    try {
      const imgId = wb.addImage({
        buffer: Buffer.from(logoBuf) as unknown as ExcelJS.Buffer,
        extension: 'png',
      });
      ws.addImage(imgId, {
        tl: { col: 8.1, row: 0.2 },
        ext: { width: 110, height: 52 },
        editAs: 'oneCell',
      });
    } catch (e) {
      console.warn('[purchase.export] PO XLSX logo embed failed:', e);
    }
  }

  ws.mergeCells(5, 1, 5, 10);
  const title = ws.getCell(5, 1);
  title.value = 'PURCHASE ORDER';
  title.font = { bold: true, size: 18, color: { argb: 'FFFFFFFF' } };
  title.fill = headerFill;
  title.alignment = { horizontal: 'center', vertical: 'middle' };
  ws.getRow(5).height = 30;
  for (let c = 1; c <= 10; c++) {
    ws.getCell(5, c).fill = headerFill;
    ws.getCell(5, c).border = thinBorder;
  }

  // Meta block RHS under title
  const meta: Array<[string, string]> = [
    ['Order No.', po.poNumber],
    ['Order Date', fmtDate(po.orderDate)],
    ['Valid From', fmtDate(po.orderDate)],
    ['Indent Number', input.purchaseRequest?.prNumber || ''],
    ['Indent Date', fmtDate(input.purchaseRequest?.prDate)],
  ];
  if (q?.quotationNo) meta.push(['Quotation No.', q.quotationNo]);
  if (q?.quotationDate) meta.push(['Quotation Date', fmtDate(q.quotationDate)]);

  let row = 7;
  ws.mergeCells(row, 1, row, 5);
  ws.getCell(row, 1).value = `Project: ${input.project?.name || '—'}`;
  ws.getCell(row, 1).font = { bold: true, size: 11, color: { argb: navy } };

  let metaRow = row;
  for (const [label, value] of meta) {
    ws.getCell(metaRow, 7).value = label;
    ws.getCell(metaRow, 7).font = { bold: true, size: 9, color: { argb: 'FF64748B' } };
    ws.mergeCells(metaRow, 8, metaRow, 10);
    ws.getCell(metaRow, 8).value = value;
    ws.getCell(metaRow, 8).font = { bold: true, size: 10, color: { argb: navy } };
    ws.getCell(metaRow, 8).alignment = { horizontal: 'left' };
    boxRange(ws, metaRow, 7, metaRow, 10);
    metaRow += 1;
  }
  const afterMeta = Math.max(row + 1, metaRow);

  // Delivery / Shipping
  row = afterMeta + 1;
  ws.mergeCells(row, 1, row, 10);
  ws.getCell(row, 1).value = 'DELIVERY / SHIPPING ADDRESS';
  ws.getCell(row, 1).font = { bold: true, size: 10, color: { argb: 'FFFFFFFF' } };
  ws.getCell(row, 1).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: teal } };
  for (let c = 1; c <= 10; c++) {
    ws.getCell(row, c).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: teal } };
    ws.getCell(row, c).border = thinBorder;
  }
  row += 1;
  const storeContactLine = [
    po.storeContactName ? `Store contact: ${po.storeContactName}` : '',
    po.storeContactPhone ? `Ph: ${po.storeContactPhone}` : '',
  ]
    .filter(Boolean)
    .join('  ·  ');
  const shipBlock = [shipTo, storeContactLine].filter(Boolean).join('\n');
  ws.mergeCells(row, 1, row + 2, 10);
  ws.getCell(row, 1).value = shipBlock;
  ws.getCell(row, 1).alignment = { wrapText: true, vertical: 'top' };
  ws.getCell(row, 1).font = { size: 10 };
  boxRange(ws, row, 1, row + 2, 10);
  ws.getRow(row).height = 18;
  ws.getRow(row + 1).height = 18;
  ws.getRow(row + 2).height = 18;
  row += 4;

  // To (agency) | Billing
  const addrStart = row;
  ws.mergeCells(row, 1, row, 5);
  ws.getCell(row, 1).value = 'TO (AGENCY)';
  ws.getCell(row, 1).font = { bold: true, size: 10, color: { argb: 'FFFFFFFF' } };
  for (let c = 1; c <= 5; c++) {
    ws.getCell(row, c).fill = headerFill;
    ws.getCell(row, c).border = thinBorder;
  }
  ws.mergeCells(row, 6, row, 10);
  ws.getCell(row, 6).value = 'BILLING ADDRESS';
  ws.getCell(row, 6).font = { bold: true, size: 10, color: { argb: 'FFFFFFFF' } };
  for (let c = 6; c <= 10; c++) {
    ws.getCell(row, c).fill = headerFill;
    ws.getCell(row, c).border = thinBorder;
  }
  row += 1;

  const vendorLines = [
    vendorTitle,
    vendorAddr,
    vendorEmail ? `Email: ${vendorEmail}` : '',
    vendorGst ? `GSTIN: ${vendorGst}` : '',
    vendorPan ? `PAN: ${vendorPan}` : '',
    paymentTerms ? `Payment Terms: ${paymentTerms}` : '',
  ].filter(Boolean);

  const addrRows = Math.max(vendorLines.length, billLines.length, 5);
  for (let i = 0; i < addrRows; i++) {
    ws.mergeCells(row + i, 1, row + i, 5);
    ws.getCell(row + i, 1).value = vendorLines[i] || '';
    ws.getCell(row + i, 1).font = {
      size: i === 0 ? 11 : 9,
      bold: i === 0,
      color: { argb: navy },
    };
    ws.getCell(row + i, 1).alignment = { wrapText: true, vertical: 'middle' };
    ws.mergeCells(row + i, 6, row + i, 10);
    ws.getCell(row + i, 6).value = billLines[i] || '';
    ws.getCell(row + i, 6).font = {
      size: i === 0 ? 11 : 9,
      bold: i === 0,
      color: { argb: navy },
    };
    ws.getCell(row + i, 6).alignment = { wrapText: true, vertical: 'middle' };
  }
  boxRange(ws, addrStart + 1, 1, row + addrRows - 1, 5);
  boxRange(ws, addrStart + 1, 6, row + addrRows - 1, 10);
  row += addrRows + 1;

  // Subject + intro
  ws.mergeCells(row, 1, row, 10);
  ws.getCell(row, 1).value = 'PO Subject: Purchase Order For Supply';
  ws.getCell(row, 1).font = { bold: true, size: 11, color: { argb: navy } };
  ws.getCell(row, 1).fill = bandFill;
  for (let c = 1; c <= 10; c++) {
    ws.getCell(row, c).fill = bandFill;
    ws.getCell(row, c).border = thinBorder;
  }
  row += 1;
  ws.mergeCells(row, 1, row, 10);
  ws.getCell(row, 1).value =
    'Please supply the undermentioned material(s) / spare parts subject to the conditions herein below.';
  ws.getCell(row, 1).font = { size: 9, italic: true, color: { argb: 'FF334155' } };
  ws.getCell(row, 1).alignment = { wrapText: true };
  ws.getRow(row).height = 22;
  row += 1;
  if (deliveryDays != null) {
    ws.mergeCells(row, 1, row, 10);
    ws.getCell(row, 1).value =
      `Delivery Day(s) / Work Period: within ${deliveryDays} day(s) from PO date / as per site requirement.`;
    ws.getCell(row, 1).font = { size: 9, color: { argb: BRAND.goldDark }, bold: true };
    row += 1;
  }
  if (warrantyMonths != null) {
    ws.mergeCells(row, 1, row, 10);
    ws.getCell(row, 1).value = `Warranty: ${warrantyMonths} month(s)`;
    ws.getCell(row, 1).font = { size: 9, color: { argb: BRAND.navy }, bold: true };
    row += 1;
  }
  if (vendorRating != null) {
    ws.mergeCells(row, 1, row, 10);
    ws.getCell(row, 1).value = `Vendor rating: ${vendorRating}`;
    ws.getCell(row, 1).font = { size: 9, color: { argb: BRAND.text } };
    row += 1;
  }
  if (vendorRemarks) {
    ws.mergeCells(row, 1, row, 10);
    ws.getCell(row, 1).value = `Vendor remarks: ${vendorRemarks}`;
    ws.getCell(row, 1).font = { size: 9, color: { argb: BRAND.text } };
    ws.getCell(row, 1).alignment = { wrapText: true };
    row += 1;
  }
  {
    ws.mergeCells(row, 1, row, 10);
    ws.getCell(row, 1).value = freightLabel;
    ws.getCell(row, 1).font = { size: 9, color: { argb: BRAND.goldDark }, bold: true };
    row += 1;
  }
  row += 1;

  // Items table header
  const itemHeaderRow = row;
  const headers = [
    'Sr',
    'Item / Description',
    'HSN',
    'Qty',
    'Unit',
    'Rate',
    'Amount',
    'GST %',
    'GST Amt',
    'Line Total',
  ];
  headers.forEach((h, i) => {
    const cell = ws.getCell(row, i + 1);
    cell.value = h;
    cell.font = { bold: true, color: { argb: 'FFFFFFFF' }, size: 9 };
    cell.fill = headerFill;
    cell.alignment = { horizontal: 'center', vertical: 'middle', wrapText: true };
    cell.border = thinBorder;
  });
  ws.getRow(row).height = 24;
  row += 1;

  items.forEach((it, idx) => {
    const qty = Number(it.orderedQty || 0);
    const rate = Number(it.rate || 0);
    const amt = money(it.amount != null ? Number(it.amount) : qty * rate);
    const gstAmt = money((amt * lineGstPct) / 100);
    const lineTotal = money(amt + gstAmt);
    const desc = [it.itemName, it.brand, it.size].filter(Boolean).join(' / ');
    const vals: (string | number)[] = [
      idx + 1,
      desc,
      it.hsnCode || '',
      qty,
      it.unitCode || '',
      rate,
      amt,
      lineGstPct,
      gstAmt,
      lineTotal,
    ];
    vals.forEach((v, i) => {
      const cell = ws.getCell(row, i + 1);
      cell.value = v;
      cell.border = thinBorder;
      cell.alignment = {
        vertical: 'middle',
        wrapText: true,
        horizontal: i === 1 ? 'left' : 'center',
      };
      cell.font = { size: 9 };
      if (idx % 2 === 1) cell.fill = bandFill;
      if (i >= 5 && typeof v === 'number') {
        cell.numFmt = '#,##0.00';
      }
    });
    ws.getRow(row).height = 20;
    row += 1;
  });
  if (items.length === 0) {
    ws.mergeCells(row, 1, row, 10);
    ws.getCell(row, 1).value = 'No items';
    boxRange(ws, row, 1, row, 10);
    row += 1;
  }
  const itemEnd = row - 1;
  boxRange(ws, itemHeaderRow, 1, itemEnd, 10);

  // Totals box
  row += 1;
  const totalsLabelCol = 7;
  const totalsValCol = 10;
  const addTotal = (label: string, value: number, emphasize = false) => {
    ws.mergeCells(row, totalsLabelCol, row, 9);
    ws.getCell(row, totalsLabelCol).value = label;
    ws.getCell(row, totalsLabelCol).font = {
      bold: true,
      size: emphasize ? 11 : 9,
      color: { argb: navy },
    };
    ws.getCell(row, totalsLabelCol).alignment = { horizontal: 'right', vertical: 'middle' };
    ws.getCell(row, totalsValCol).value = value;
    ws.getCell(row, totalsValCol).numFmt = '₹#,##0.00';
    ws.getCell(row, totalsValCol).font = {
      bold: true,
      size: emphasize ? 11 : 9,
      color: { argb: navy },
    };
    ws.getCell(row, totalsValCol).fill = emphasize ? totalFill : bandFill;
    for (let c = totalsLabelCol; c <= totalsValCol; c++) {
      ws.getCell(row, c).border = thinBorder;
      if (emphasize) ws.getCell(row, c).fill = totalFill;
    }
    row += 1;
  };

  for (const line of totalRows) {
    addTotal(line.label, line.value, Boolean(line.emphasize));
  }

  ws.mergeCells(row, 1, row, 10);
  ws.getCell(row, 1).value = `Amount in words: ${amountInWords(grand)}`;
  ws.getCell(row, 1).font = { italic: true, bold: true, size: 9, color: { argb: navy } };
  ws.getCell(row, 1).fill = bandFill;
  boxRange(ws, row, 1, row, 10);
  row += 2;

  ws.mergeCells(row, 1, row, 10);
  ws.getCell(row, 1).value =
    'Note: Please mention our Purchase Order number on every invoice / challan / e-way bill.';
  ws.getCell(row, 1).font = { size: 9, color: { argb: 'FFB45309' } };
  row += 2;

  // TnC
  ws.mergeCells(row, 1, row, 10);
  ws.getCell(row, 1).value = 'TERMS & CONDITIONS';
  ws.getCell(row, 1).font = { bold: true, size: 11, color: { argb: 'FFFFFFFF' } };
  for (let c = 1; c <= 10; c++) {
    ws.getCell(row, c).fill = headerFill;
    ws.getCell(row, c).border = thinBorder;
  }
  row += 1;
  const tncStart = row;
  terms.forEach((t, i) => {
    ws.getCell(row, 1).value = i + 1;
    ws.getCell(row, 1).font = { bold: true, size: 8 };
    ws.getCell(row, 1).alignment = { horizontal: 'center', vertical: 'top' };
    ws.mergeCells(row, 2, row, 10);
    ws.getCell(row, 2).value = t;
    ws.getCell(row, 2).font = { size: 8, color: { argb: 'FF1E293B' } };
    ws.getCell(row, 2).alignment = { wrapText: true, vertical: 'top' };
    ws.getRow(row).height = Math.min(48, 14 + Math.ceil(t.length / 90) * 10);
    row += 1;
  });
  boxRange(ws, tncStart, 1, row - 1, 10);

  if (po.remarks) {
    row += 1;
    ws.mergeCells(row, 1, row, 10);
    ws.getCell(row, 1).value = `Remarks: ${po.remarks}`;
    ws.getCell(row, 1).font = { size: 9, italic: true };
    boxRange(ws, row, 1, row, 10);
    row += 1;
  }

  row += 2;
  ws.mergeCells(row, 1, row, 4);
  ws.getCell(row, 1).value = 'Prepared / Checked By';
  ws.getCell(row, 1).font = { bold: true, size: 9 };
  ws.mergeCells(row, 7, row, 10);
  ws.getCell(row, 7).value = 'Approved by Purchase Manager';
  ws.getCell(row, 7).font = { bold: true, size: 9 };
  ws.getCell(row, 7).alignment = { horizontal: 'right' };
  row += 3;
  ws.mergeCells(row, 1, row, 4);
  ws.getCell(row, 1).value = '________________________';
  ws.mergeCells(row, 7, row, 10);
  ws.getCell(row, 7).value = '________________________';
  ws.getCell(row, 7).alignment = { horizontal: 'right' };
  row += 2;
  ws.mergeCells(row, 1, row, 10);
  ws.getCell(row, 1).value = `Doc control: ${seal.controlCode}`;
  ws.getCell(row, 1).font = { size: 7, color: { argb: 'FF94A3B8' }, italic: true };
  ws.getCell(row, 1).alignment = { horizontal: 'right' };

  const buffer = Buffer.from(await wb.xlsx.writeBuffer());
  const safePo = po.poNumber.replace(/[^\w.-]+/g, '_');
  return { buffer, fileName: `PO_${safePo}.xlsx` };
}

/** Printable Purchase Order PDF — same content as Excel layout. */
export async function buildPurchaseOrderPdf(
  input: PoExportInput,
): Promise<{ buffer: Buffer; fileName: string }> {
  const { po, items } = input;
  const org = input.organization;
  const companyName = org?.name || 'NB Developer LLP';
  const companyAddr = orgAddress(org);
  const companyGst = org?.gstNo ?? '';
  const companyPan = org?.panNo ?? '';
  const q = input.quotation;
  const lineSubtotal = money(
    items.reduce((s, it) => {
      const amt =
        it.amount != null
          ? Number(it.amount)
          : Number(it.orderedQty || 0) * Number(it.rate || 0);
      return s + amt;
    }, 0),
  );
  const totals = computePoCommercialTotals({
    subtotal: lineSubtotal,
    gstMode: q?.gstMode,
    gstTaxType: q?.gstTaxType,
    cgstRate: Number(q?.cgstRate ?? po.cgstRate ?? 9),
    sgstRate: Number(q?.sgstRate ?? po.sgstRate ?? 9),
    igstRate: Number(q?.igstRate ?? 0),
    freightMode: q?.freightMode,
    freightAmount: q?.freightAmount,
    freightGstApplicable: q?.freightGstApplicable,
  });
  const { useIgst, cgstRate, sgstRate, igstRate, grand, freightLabel, totalRows } = totals;
  const lineGstPct = totals.gstMode === 'INCLUSIVE' ? 0 : useIgst ? igstRate : cgstRate + sgstRate;

  const vendorName = input.vendor?.name || po.vendorName || q?.vendorName || '';
  const vendorAddr = input.vendor?.address || q?.address || '';
  const vendorGst = input.vendor?.gstNo || q?.gstNo || '';
  const vendorPan = input.vendor?.panNo || q?.panNo || '';
  const contactPerson = input.vendor?.contactPerson || '';
  const contactNumber =
    input.vendor?.mobileNo || input.vendor?.phone || input.vendor?.alternateMobileNo || '';
  const vendorTitle = formatVendorTitle(vendorName, contactPerson, contactNumber);
  const vendorEmail = input.vendor?.email || '';
  const shipTo =
    (po.shippingAddress || '').trim() ||
    [input.project?.name, input.project?.address].filter(Boolean).join('\n') ||
    companyAddr;
  const terms = parseTerms(po.termsAndConditions);
  const paymentTerms = q?.paymentTerms || input.vendor?.paymentTerms || '';
  const deliveryDays = q?.deliveryDays;
  const warrantyMonths = q?.warrantyMonths;
  const vendorRemarks = q?.remarks || '';
  const vendorRating = q?.rating;
  const billingOverride = (po.billingAddress || '').trim();
  const billLines = billingOverride
    ? billingOverride.split(/\r?\n/).map((l) => l.trim()).filter(Boolean)
    : [
        companyName,
        companyAddr,
        org?.contactPerson ? `Contact: ${org.contactPerson}` : '',
        org?.phone ? `Phone: ${org.phone}` : '',
        companyGst ? `GSTIN: ${companyGst}` : '',
        companyPan ? `PAN: ${companyPan}` : '',
      ].filter(Boolean);

  const seal = sealPurchaseOrder({
    poNumber: po.poNumber,
    orderDate: po.orderDate,
    vendorName,
    grandTotal: grand,
  });

  const doc = new PDFDocument({ margin: 36, size: 'A4', layout: 'portrait', autoFirstPage: true });
  bindPdfSafeText(doc);
  // Merge — never replace doc.info (PDFKit needs CreationDate for XMP metadata on end).
  Object.assign(doc.info, {
    Title: `Purchase Order ${po.poNumber}`,
    Author: companyName,
    Subject: `PO ${po.poNumber}`,
    Keywords: `ctrl:${seal.controlCode};fp:${seal.fingerprint}`,
    Creator: companyName,
    Producer: seal.producerTag,
  });
  const chunks: Buffer[] = [];
  doc.on('data', (c) => chunks.push(c as Buffer));
  const done = new Promise<Buffer>((resolve, reject) => {
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);
  });

  const ensureSpace = (needed: number) => {
    if (doc.y + needed > doc.page.height - 36) {
      doc.addPage();
      doc.y = 36;
    }
  };

  const pageW = doc.page.width;
  const left = 36;
  const right = pageW - 36;
  const contentW = right - left;

  // Logo sits in a reserved right column so company text never overlaps it
  const logoW = 70;
  const logoH = 70;
  const logoGap = 14;
  let hasLogo = false;
  const logoBuf = loadLogoBuffer();
  if (logoBuf) {
    try {
      doc.image(logoBuf, right - logoW, 30, { fit: [logoW, logoH], align: 'right' });
      hasLogo = true;
    } catch (e) {
      console.warn('[purchase.export] PDF logo embed failed:', e);
    }
  }
  const textW = contentW - (hasLogo ? logoW + logoGap : 0);
  const headerTop = 36;

  doc
    .fillColor(BRAND.navyHex)
    .font('Helvetica-Bold')
    .fontSize(14)
    .text(companyName, left, headerTop, { width: textW });
  doc
    .font('Helvetica')
    .fontSize(8)
    .fillColor(BRAND.mutedHex)
    .text(companyAddr, left, doc.y + 2, { width: textW });
  doc.text(
    [companyGst ? `GSTIN: ${companyGst}` : '', companyPan ? `PAN: ${companyPan}` : '']
      .filter(Boolean)
      .join('  |  '),
    left,
    doc.y + 2,
    { width: textW },
  );

  // Drop below whichever is taller: company block or logo
  doc.y = Math.max(doc.y, headerTop + (hasLogo ? logoH : 0)) + 10;
  const titleY = doc.y;
  doc.rect(left, titleY, contentW, 22).fill(BRAND.navyHex);
  doc
    .fillColor(BRAND.whiteHex)
    .font('Helvetica-Bold')
    .fontSize(14)
    .text('PURCHASE ORDER', left, titleY + 5, { width: contentW, align: 'center' });
  doc.rect(left, titleY + 22, contentW, 4).fill(BRAND.goldHex);
  doc.y = titleY + 32;

  const metaLeft = [
    `Project: ${input.project?.name || '—'}`,
    deliveryDays != null
      ? `Delivery Day(s) / Work Period: within ${deliveryDays} day(s)`
      : '',
    warrantyMonths != null ? `Warranty: ${warrantyMonths} month(s)` : '',
    freightLabel,
    vendorRating != null ? `Vendor rating: ${vendorRating}` : '',
  ].filter(Boolean);
  const metaRight = [
    `Order No.: ${po.poNumber}`,
    `Order Date: ${fmtDate(po.orderDate)}`,
    `Valid From: ${fmtDate(po.orderDate)}`,
    `Indent No.: ${input.purchaseRequest?.prNumber || '—'}`,
    `Indent Date: ${fmtDate(input.purchaseRequest?.prDate)}`,
    q?.quotationNo ? `Quot No.: ${q.quotationNo}` : '',
    q?.quotationDate ? `Quot Date: ${fmtDate(q.quotationDate)}` : '',
  ].filter(Boolean);

  const metaY = doc.y;
  doc.fillColor('#0F172A').font('Helvetica').fontSize(8);
  doc.text(metaLeft.join('\n'), left, metaY, { width: contentW * 0.48 });
  doc.text(metaRight.join('\n'), left + contentW * 0.52, metaY, {
    width: contentW * 0.48,
    align: 'left',
  });
  doc.y = metaY + Math.max(metaLeft.length, metaRight.length) * 11 + 8;

  const sectionBar = (label: string) => {
    ensureSpace(24);
    const y = doc.y;
    doc.rect(left, y, contentW, 16).fill(BRAND.goldHex);
    doc
      .fillColor(BRAND.navyHex)
      .font('Helvetica-Bold')
      .fontSize(9)
      .text(label, left + 6, y + 4, { width: contentW - 12 });
    doc.y = y + 20;
  };

  sectionBar('DELIVERY / SHIPPING ADDRESS');
  {
    const storeContactLine = [
      po.storeContactName ? `Store contact: ${po.storeContactName}` : '',
      po.storeContactPhone ? `Ph: ${po.storeContactPhone}` : '',
    ]
      .filter(Boolean)
      .join('  ·  ');
    const shipText = [shipTo || '—', storeContactLine].filter(Boolean).join('\n');
    const shipH = doc.heightOfString(shipText, { width: contentW }) + 4;
    ensureSpace(shipH + 8);
    doc.fillColor(BRAND.textHex).font('Helvetica').fontSize(9).text(shipText, left, doc.y, {
      width: contentW,
    });
    doc.moveDown(0.6);
  }

  const colHalf = contentW / 2 - 6;
  ensureSpace(40);
  const blockY = doc.y;
  doc.rect(left, blockY, colHalf, 16).fill(BRAND.navyHex);
  doc
    .fillColor(BRAND.whiteHex)
    .font('Helvetica-Bold')
    .fontSize(9)
    .text('TO (AGENCY)', left + 6, blockY + 4);
  doc.rect(left + colHalf + 12, blockY, colHalf, 16).fill(BRAND.navyHex);
  doc
    .fillColor(BRAND.whiteHex)
    .font('Helvetica-Bold')
    .fontSize(9)
    .text('BILLING ADDRESS', left + colHalf + 18, blockY + 4);

  const vendorLines = [
    vendorTitle,
    vendorAddr,
    vendorEmail ? `Email: ${vendorEmail}` : '',
    vendorGst ? `GSTIN: ${vendorGst}` : '',
    vendorPan ? `PAN: ${vendorPan}` : '',
    paymentTerms ? `Payment Terms: ${paymentTerms}` : '',
  ].filter(Boolean);

  const bodyY = blockY + 20;
  doc.fillColor('#0F172A').font('Helvetica').fontSize(8);
  const vendorText = vendorLines.join('\n') || '—';
  const billText = billLines.join('\n') || '—';
  const vendorH = doc.heightOfString(vendorText, { width: colHalf });
  const billH = doc.heightOfString(billText, { width: colHalf });
  const blockH = Math.max(vendorH, billH, 48);
  ensureSpace(blockH + 28);
  const startY = Math.max(doc.y, bodyY);
  doc.text(vendorText, left, startY, { width: colHalf });
  doc.text(billText, left + colHalf + 12, startY, { width: colHalf });
  doc.y = startY + blockH + 8;

  doc
    .fillColor(BRAND.navyHex)
    .font('Helvetica-Bold')
    .fontSize(10)
    .text('PO Subject: Purchase Order For Supply', left, doc.y);
  doc
    .font('Helvetica-Oblique')
    .fontSize(8)
    .fillColor(BRAND.textHex)
    .text(
      'Please supply the undermentioned material(s) / spare parts subject to the conditions herein below.',
      left,
      doc.y + 2,
      { width: contentW },
    );
  if (vendorRemarks) {
    doc
      .font('Helvetica')
      .fontSize(8)
      .fillColor(BRAND.mutedHex)
      .text(`Vendor remarks: ${vendorRemarks}`, left, doc.y + 4, { width: contentW });
  }
  doc
    .font('Helvetica-Bold')
    .fontSize(8)
    .fillColor(BRAND.goldDark.replace('FF', '#'))
    .text(freightLabel, left, doc.y + 2, { width: contentW });
  doc.moveDown(0.5);

  const cols = [
    { h: 'Sr', w: 22 },
    { h: 'Item / Description', w: 150 },
    { h: 'HSN', w: 42 },
    { h: 'Qty', w: 36 },
    { h: 'Unit', w: 32 },
    { h: 'Rate', w: 48 },
    { h: 'Amount', w: 52 },
    { h: 'GST%', w: 32 },
    { h: 'GST Amt', w: 48 },
    { h: 'Total', w: 52 },
  ];
  const drawTableRow = (cells: string[], opts?: { header?: boolean; total?: boolean }) => {
    doc.font(opts?.header || opts?.total ? 'Helvetica-Bold' : 'Helvetica').fontSize(7);
    let h = opts?.header ? 16 : 14;
    for (let i = 0; i < cols.length; i++) {
      const needed = doc.heightOfString(String(cells[i] ?? ''), { width: cols[i].w - 4 }) + 8;
      if (needed > h) h = needed;
    }
    ensureSpace(h + 4);
    const y = doc.y;
    let x = left;
    for (let i = 0; i < cols.length; i++) {
      const w = cols[i].w;
      doc
        .rect(x, y, w, h)
        .fillAndStroke(
          opts?.header ? BRAND.navyHex : opts?.total ? '#F8F1E3' : BRAND.whiteHex,
          BRAND.navyHex,
        );
      doc
        .fillColor(opts?.header ? BRAND.whiteHex : BRAND.textHex)
        .font(opts?.header || opts?.total ? 'Helvetica-Bold' : 'Helvetica')
        .fontSize(7)
        .text(String(cells[i] ?? ''), x + 2, y + 3, { width: w - 4, height: h - 4 });
      doc.y = y;
      x += w;
    }
    doc.y = y + h;
  };

  drawTableRow(
    cols.map((c) => c.h),
    { header: true },
  );
  items.forEach((it, idx) => {
    const qty = Number(it.orderedQty || 0);
    const rate = Number(it.rate || 0);
    const amt = money(it.amount != null ? Number(it.amount) : qty * rate);
    const gstAmt = money((amt * lineGstPct) / 100);
    const lineTotal = money(amt + gstAmt);
    const desc = [it.itemName, it.brand, it.size].filter(Boolean).join(' / ');
    drawTableRow([
      String(idx + 1),
      desc,
      it.hsnCode || '',
      String(qty),
      it.unitCode || '',
      rate.toFixed(2),
      amt.toFixed(2),
      String(lineGstPct),
      gstAmt.toFixed(2),
      lineTotal.toFixed(2),
    ]);
  });
  if (items.length === 0) {
    drawTableRow(['', 'No items', '', '', '', '', '', '', '', '']);
  }

  doc.moveDown(0.4);
  for (const line of totalRows) {
    drawTableRow(
      ['', '', '', '', '', '', line.label, '', '', line.value.toFixed(2)],
      { total: Boolean(line.emphasize) },
    );
  }

  ensureSpace(40);
  doc
    .moveDown(0.3)
    .font('Helvetica-Oblique')
    .fontSize(8)
    .fillColor(BRAND.navyHex)
    .text(`Amount in words: ${amountInWords(grand)}`, left, doc.y, { width: contentW });
  doc.moveDown(0.4);
  doc
    .font('Helvetica')
    .fillColor(BRAND.goldDark.replace('FF', '#'))
    .text(
      'Note: Please mention our Purchase Order number on every invoice / challan / e-way bill.',
      left,
      doc.y,
      { width: contentW },
    );
  doc.moveDown(0.6);

  ensureSpace(48);
  sectionBar('TERMS & CONDITIONS');
  doc.fillColor(BRAND.textHex).font('Helvetica').fontSize(6.5);
  for (let i = 0; i < terms.length; i++) {
    const line = `${i + 1}. ${terms[i]}`;
    const needed = doc.heightOfString(line, { width: contentW }) + 2;
    ensureSpace(needed + 4);
    doc.fillColor('#0F172A').font('Helvetica').fontSize(6.5).text(line, left, doc.y, {
      width: contentW,
    });
    doc.y += needed;
  }

  if (po.remarks) {
    const rem = `Remarks: ${po.remarks}`;
    const remH = doc.heightOfString(rem, { width: contentW }) + 4;
    ensureSpace(remH + 8);
    doc.moveDown(0.2).font('Helvetica-Oblique').fontSize(6.5).text(rem, left, doc.y, {
      width: contentW,
    });
    doc.y += remH;
  }

  ensureSpace(70);
  const sigY = doc.y + 16;
  doc
    .font('Helvetica-Bold')
    .fontSize(8)
    .fillColor('#0F172A')
    .text('Prepared / Checked By', left, sigY, { width: contentW / 2 - 8 })
    .text('Approved by Purchase Manager', left + contentW / 2, sigY, {
      width: contentW / 2,
      align: 'right',
    });
  doc
    .font('Helvetica')
    .fontSize(8)
    .text('________________________', left, sigY + 28, { width: contentW / 2 - 8 })
    .text('________________________', left + contentW / 2, sigY + 28, {
      width: contentW / 2,
      align: 'right',
    });

  ensureSpace(22);
  doc
    .font('Helvetica-Oblique')
    .fontSize(6.5)
    .fillColor('#94A3B8')
    .text(`Doc control: ${seal.controlCode}`, left, sigY + 48, {
      width: contentW,
      align: 'right',
    });

  doc.end();
  const buffer = await done;
  const safePo = po.poNumber.replace(/[^\w.-]+/g, '_');
  return { buffer, fileName: `PO_${safePo}.pdf` };
}
