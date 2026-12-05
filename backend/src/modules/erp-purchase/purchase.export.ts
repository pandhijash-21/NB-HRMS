import ExcelJS from 'exceljs';
import * as fs from 'fs';
import * as path from 'path';
import PDFDocument from 'pdfkit';
import * as xlsx from 'xlsx';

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

function colWidths(widths: number[]) {
  return widths.map((wch) => ({ wch }));
}

export type CsExportInput = {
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
    rating?: number | null;
    lines: Array<{
      purchaseRequestLineId?: string | null;
      itemName: string;
      materialId?: string | null;
      qty: number;
      rate: number;
      amount: number;
      unitCode?: string | null;
    }>;
  }>;
};

export function buildComparisonSheetXlsx(input: CsExportInput): { buffer: Buffer; fileName: string } {
  const { purchaseRequest: pr, quotations } = input;
  const lineKeys: string[] = [];
  const lineLabels: Record<string, string> = {};

  for (const q of quotations) {
    for (const l of q.lines) {
      const key = l.purchaseRequestLineId || `${l.itemName}|${l.materialId ?? ''}`;
      if (!lineKeys.includes(key)) {
        lineKeys.push(key);
        lineLabels[key] =
          `${l.itemName}${l.unitCode ? ` (${l.unitCode})` : ''} · Qty ${l.qty}`;
      }
    }
  }
  // Prefer PR line order when available
  if (pr.lines.length) {
    const ordered: string[] = [];
    for (const l of pr.lines) {
      const key = l.id || `${l.itemName}|`;
      if (!ordered.includes(key)) {
        ordered.push(key);
        if (!lineLabels[key]) {
          lineLabels[key] =
            `${l.itemName}${l.unitCode ? ` (${l.unitCode})` : ''} · Qty ${l.qty}`;
        }
      }
    }
    for (const k of lineKeys) {
      if (!ordered.includes(k)) ordered.push(k);
    }
    lineKeys.length = 0;
    lineKeys.push(...ordered);
  }

  const header = [
    'Item / Qty',
    ...quotations.map((q) => `${q.vendorName} (${q.quotationNo})`),
  ];
  const aoa: (string | number)[][] = [
    ['COMPARISON SHEET'],
    [`PR No.: ${pr.prNumber}`, `Status: ${pr.status}`, pr.projectName ? `Project: ${pr.projectName}` : ''],
    [],
    header,
  ];

  for (const key of lineKeys) {
    const row: (string | number)[] = [lineLabels[key] ?? key];
    for (const q of quotations) {
      const line = q.lines.find(
        (l) => (l.purchaseRequestLineId || `${l.itemName}|${l.materialId ?? ''}`) === key,
      );
      row.push(line ? money(Number(line.rate)) : '');
    }
    aoa.push(row);
  }

  aoa.push([]);
  const subtotalRow: (string | number)[] = ['Subtotal'];
  for (const q of quotations) subtotalRow.push(money(Number(q.totalAmount)));
  aoa.push(subtotalRow);

  const gstModeRow: (string | number)[] = ['GST'];
  for (const q of quotations) {
    if ((q.gstMode ?? 'INCLUSIVE') === 'INCLUSIVE') {
      gstModeRow.push('Inclusive');
    } else if (q.gstTaxType === 'IGST') {
      gstModeRow.push(`Exclusive IGST ${q.igstRate ?? 0}% = ${money(Number(q.igstAmount ?? 0))}`);
    } else {
      gstModeRow.push(
        `Exclusive CGST ${q.cgstRate ?? 0}% (${money(Number(q.cgstAmount ?? 0))}) + SGST ${q.sgstRate ?? 0}% (${money(Number(q.sgstAmount ?? 0))})`,
      );
    }
  }
  aoa.push(gstModeRow);

  const freightRow: (string | number)[] = ['Freight'];
  for (const q of quotations) {
    if ((q.freightMode ?? 'INCLUSIVE') === 'INCLUSIVE') {
      freightRow.push('Inclusive');
    } else {
      freightRow.push(`Exclusive ${money(Number(q.freightAmount ?? 0))}`);
    }
  }
  aoa.push(freightRow);

  const finalRow: (string | number)[] = ['Final amount'];
  for (const q of quotations) {
    finalRow.push(money(Number(q.finalAmount ?? q.totalAmount)));
  }
  aoa.push(finalRow);

  const payRow: (string | number)[] = ['Payment terms'];
  for (const q of quotations) payRow.push(q.paymentTerms ?? '');
  aoa.push(payRow);

  const delRow: (string | number)[] = ['Delivery (days)'];
  for (const q of quotations) delRow.push(q.deliveryDays ?? '');
  aoa.push(delRow);

  const ratingRow: (string | number)[] = ['Rating'];
  for (const q of quotations) ratingRow.push(q.rating ?? '');
  aoa.push(ratingRow);

  const statusRow: (string | number)[] = ['Status'];
  for (const q of quotations) statusRow.push(q.status);
  aoa.push(statusRow);

  const gstRow: (string | number)[] = ['GST No.'];
  for (const q of quotations) gstRow.push(q.gstNo ?? '');
  aoa.push(gstRow);

  const ws = xlsx.utils.aoa_to_sheet(aoa);
  ws['!cols'] = colWidths([40, ...quotations.map(() => 22)]);
  const wb = xlsx.utils.book_new();
  xlsx.utils.book_append_sheet(wb, ws, 'Comparison Sheet');
  const buffer = xlsx.write(wb, { type: 'buffer', bookType: 'xlsx' }) as Buffer;
  const safePr = pr.prNumber.replace(/[^\w.-]+/g, '_');
  return { buffer, fileName: `CS_${safePr}.xlsx` };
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
    gstMode?: string | null;
    gstTaxType?: string | null;
    cgstRate?: number | null;
    sgstRate?: number | null;
    igstRate?: number | null;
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
  return null;
}

const thinBorder: Partial<ExcelJS.Borders> = {
  top: { style: 'thin', color: { argb: 'FF334155' } },
  left: { style: 'thin', color: { argb: 'FF334155' } },
  bottom: { style: 'thin', color: { argb: 'FF334155' } },
  right: { style: 'thin', color: { argb: 'FF334155' } },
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
  const useIgst = (q?.gstTaxType || '').toUpperCase() === 'IGST';
  const cgstRate = Number(q?.cgstRate ?? po.cgstRate ?? 9);
  const sgstRate = Number(q?.sgstRate ?? po.sgstRate ?? 9);
  const igstRate = Number(q?.igstRate ?? 0);
  const lineGstPct = useIgst ? igstRate : cgstRate + sgstRate;

  const subtotal = money(
    items.reduce((s, it) => {
      const amt =
        it.amount != null
          ? Number(it.amount)
          : Number(it.orderedQty || 0) * Number(it.rate || 0);
      return s + amt;
    }, 0),
  );
  const cgst = useIgst ? 0 : money((subtotal * cgstRate) / 100);
  const sgst = useIgst ? 0 : money((subtotal * sgstRate) / 100);
  const igst = useIgst ? money((subtotal * igstRate) / 100) : 0;
  const grand = money(subtotal + cgst + sgst + igst);

  const vendorName = input.vendor?.name || po.vendorName || q?.vendorName || '';
  const vendorAddr = input.vendor?.address || q?.address || '';
  const vendorGst = input.vendor?.gstNo || q?.gstNo || '';
  const vendorPan = input.vendor?.panNo || q?.panNo || '';
  const contactPerson = input.vendor?.contactPerson || '';
  const contactNumber =
    input.vendor?.mobileNo || input.vendor?.phone || input.vendor?.alternateMobileNo || '';
  const vendorEmail = input.vendor?.email || '';
  const shipTo =
    (po.shippingAddress || '').trim() ||
    [input.project?.name, input.project?.address].filter(Boolean).join('\n') ||
    companyAddr;
  const terms = parseTerms(po.termsAndConditions);
  const paymentTerms =
    q?.paymentTerms || input.vendor?.paymentTerms || '';
  const deliveryDays = q?.deliveryDays;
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

  const wb = new ExcelJS.Workbook();
  wb.creator = companyName;
  wb.created = new Date();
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

  const navy = 'FF1E3A5F';
  const teal = 'FF0F766E';
  const soft = 'FFF1F5F9';
  const headerFill: ExcelJS.Fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: navy } };
  const bandFill: ExcelJS.Fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: soft } };
  const totalFill: ExcelJS.Fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: 'FFDBEAFE' },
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
  const logoPath = resolveLogoPath();
  if (logoPath) {
    try {
      const imgId = wb.addImage({
        filename: logoPath,
        extension: 'png',
      });
      ws.addImage(imgId, {
        tl: { col: 8.1, row: 0.2 },
        ext: { width: 110, height: 52 },
        editAs: 'oneCell',
      });
    } catch {
      /* logo optional */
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
  ws.mergeCells(row, 1, row + 1, 10);
  ws.getCell(row, 1).value = shipTo;
  ws.getCell(row, 1).alignment = { wrapText: true, vertical: 'top' };
  ws.getCell(row, 1).font = { size: 10 };
  boxRange(ws, row, 1, row + 1, 10);
  ws.getRow(row).height = 18;
  ws.getRow(row + 1).height = 18;
  row += 3;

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
    vendorName,
    vendorAddr,
    contactPerson ? `Contact Person: ${contactPerson}` : '',
    contactNumber ? `Mobile: ${contactNumber}` : '',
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
    ws.getCell(row, 1).value = `Delivery schedule: within ${deliveryDays} day(s) from PO date / as per site requirement.`;
    ws.getCell(row, 1).font = { size: 9, color: { argb: 'FF0F766E' } };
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

  addTotal('Taxable Amount', subtotal);
  if (useIgst) {
    addTotal(`IGST @ ${igstRate}%`, igst);
  } else {
    addTotal(`CGST @ ${cgstRate}%`, cgst);
    addTotal(`SGST @ ${sgstRate}%`, sgst);
  }
  addTotal('Grand Total', grand, true);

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
  const useIgst = (q?.gstTaxType || '').toUpperCase() === 'IGST';
  const cgstRate = Number(q?.cgstRate ?? po.cgstRate ?? 9);
  const sgstRate = Number(q?.sgstRate ?? po.sgstRate ?? 9);
  const igstRate = Number(q?.igstRate ?? 0);
  const lineGstPct = useIgst ? igstRate : cgstRate + sgstRate;

  const subtotal = money(
    items.reduce((s, it) => {
      const amt =
        it.amount != null
          ? Number(it.amount)
          : Number(it.orderedQty || 0) * Number(it.rate || 0);
      return s + amt;
    }, 0),
  );
  const cgst = useIgst ? 0 : money((subtotal * cgstRate) / 100);
  const sgst = useIgst ? 0 : money((subtotal * sgstRate) / 100);
  const igst = useIgst ? money((subtotal * igstRate) / 100) : 0;
  const grand = money(subtotal + cgst + sgst + igst);

  const vendorName = input.vendor?.name || po.vendorName || q?.vendorName || '';
  const vendorAddr = input.vendor?.address || q?.address || '';
  const vendorGst = input.vendor?.gstNo || q?.gstNo || '';
  const vendorPan = input.vendor?.panNo || q?.panNo || '';
  const contactPerson = input.vendor?.contactPerson || '';
  const contactNumber =
    input.vendor?.mobileNo || input.vendor?.phone || input.vendor?.alternateMobileNo || '';
  const vendorEmail = input.vendor?.email || '';
  const shipTo =
    (po.shippingAddress || '').trim() ||
    [input.project?.name, input.project?.address].filter(Boolean).join('\n') ||
    companyAddr;
  const terms = parseTerms(po.termsAndConditions);
  const paymentTerms = q?.paymentTerms || input.vendor?.paymentTerms || '';
  const deliveryDays = q?.deliveryDays;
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

  const doc = new PDFDocument({ margin: 36, size: 'A4', layout: 'portrait' });
  const chunks: Buffer[] = [];
  doc.on('data', (c) => chunks.push(c as Buffer));
  const done = new Promise<Buffer>((resolve, reject) => {
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);
  });

  const pageW = doc.page.width;
  const left = 36;
  const right = pageW - 36;
  const contentW = right - left;

  const logoPath = resolveLogoPath();
  if (logoPath) {
    try {
      doc.image(logoPath, right - 72, 32, { width: 64, height: 32 });
    } catch {
      /* optional */
    }
  }

  doc
    .fillColor('#1E3A5F')
    .font('Helvetica-Bold')
    .fontSize(14)
    .text(companyName, left, 36, { width: contentW - 90 });
  doc
    .font('Helvetica')
    .fontSize(8)
    .fillColor('#475569')
    .text(companyAddr, left, doc.y + 2, { width: contentW - 90 });
  doc.text(
    [companyGst ? `GSTIN: ${companyGst}` : '', companyPan ? `PAN: ${companyPan}` : '']
      .filter(Boolean)
      .join('  |  '),
    left,
    doc.y + 2,
    { width: contentW - 90 },
  );

  doc.moveDown(0.8);
  const titleY = doc.y;
  doc.rect(left, titleY, contentW, 22).fill('#1E3A5F');
  doc
    .fillColor('#FFFFFF')
    .font('Helvetica-Bold')
    .fontSize(14)
    .text('PURCHASE ORDER', left, titleY + 5, { width: contentW, align: 'center' });
  doc.y = titleY + 28;

  const metaLeft = [
    `Project: ${input.project?.name || '—'}`,
    deliveryDays != null ? `Delivery: within ${deliveryDays} day(s)` : '',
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
    const y = doc.y;
    doc.rect(left, y, contentW, 16).fill('#0F766E');
    doc
      .fillColor('#FFFFFF')
      .font('Helvetica-Bold')
      .fontSize(9)
      .text(label, left + 6, y + 4, { width: contentW - 12 });
    doc.y = y + 20;
  };

  sectionBar('DELIVERY / SHIPPING ADDRESS');
  doc.fillColor('#0F172A').font('Helvetica').fontSize(9).text(shipTo || '—', left, doc.y, {
    width: contentW,
  });
  doc.moveDown(0.6);

  const colHalf = contentW / 2 - 6;
  const blockY = doc.y;
  doc.rect(left, blockY, colHalf, 16).fill('#1E3A5F');
  doc
    .fillColor('#FFFFFF')
    .font('Helvetica-Bold')
    .fontSize(9)
    .text('TO (AGENCY)', left + 6, blockY + 4);
  doc.rect(left + colHalf + 12, blockY, colHalf, 16).fill('#1E3A5F');
  doc
    .fillColor('#FFFFFF')
    .font('Helvetica-Bold')
    .fontSize(9)
    .text('BILLING ADDRESS', left + colHalf + 18, blockY + 4);

  const vendorLines = [
    vendorName,
    vendorAddr,
    contactPerson ? `Contact: ${contactPerson}` : '',
    contactNumber ? `Mobile: ${contactNumber}` : '',
    vendorEmail ? `Email: ${vendorEmail}` : '',
    vendorGst ? `GSTIN: ${vendorGst}` : '',
    vendorPan ? `PAN: ${vendorPan}` : '',
    paymentTerms ? `Payment Terms: ${paymentTerms}` : '',
  ].filter(Boolean);

  const bodyY = blockY + 20;
  doc.fillColor('#0F172A').font('Helvetica').fontSize(8);
  doc.text(vendorLines.join('\n'), left, bodyY, { width: colHalf });
  const vendorH = doc.y - bodyY;
  doc.text(billLines.join('\n'), left + colHalf + 12, bodyY, { width: colHalf });
  const billH = doc.y - bodyY;
  doc.y = bodyY + Math.max(vendorH, billH, 60) + 8;

  doc
    .fillColor('#1E3A5F')
    .font('Helvetica-Bold')
    .fontSize(10)
    .text('PO Subject: Purchase Order For Supply', left, doc.y);
  doc
    .font('Helvetica-Oblique')
    .fontSize(8)
    .fillColor('#334155')
    .text(
      'Please supply the undermentioned material(s) / spare parts subject to the conditions herein below.',
      left,
      doc.y + 2,
      { width: contentW },
    );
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
    if (doc.y > 720) doc.addPage();
    const y = doc.y;
    const h = opts?.header ? 18 : 16;
    let x = left;
    for (let i = 0; i < cols.length; i++) {
      const w = cols[i].w;
      doc
        .rect(x, y, w, h)
        .fillAndStroke(
          opts?.header ? '#1E3A5F' : opts?.total ? '#DBEAFE' : '#FFFFFF',
          '#334155',
        );
      doc
        .fillColor(opts?.header ? '#FFFFFF' : '#0F172A')
        .font(opts?.header || opts?.total ? 'Helvetica-Bold' : 'Helvetica')
        .fontSize(7)
        .text(cells[i] ?? '', x + 2, y + 4, { width: w - 4, height: h - 6, ellipsis: true });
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
  const totals: Array<[string, number]> = [['Taxable Amount', subtotal]];
  if (useIgst) totals.push([`IGST @ ${igstRate}%`, igst]);
  else {
    totals.push([`CGST @ ${cgstRate}%`, cgst]);
    totals.push([`SGST @ ${sgstRate}%`, sgst]);
  }
  totals.push(['Grand Total', grand]);
  for (const [label, value] of totals) {
    const isGrand = label === 'Grand Total';
    drawTableRow(
      ['', '', '', '', '', '', label, '', '', value.toFixed(2)],
      { total: isGrand },
    );
  }

  doc
    .moveDown(0.3)
    .font('Helvetica-Oblique')
    .fontSize(8)
    .fillColor('#1E3A5F')
    .text(`Amount in words: ${amountInWords(grand)}`, left, doc.y, { width: contentW });
  doc
    .moveDown(0.3)
    .font('Helvetica')
    .fillColor('#B45309')
    .text(
      'Note: Please mention our Purchase Order number on every invoice / challan / e-way bill.',
      left,
      doc.y,
      { width: contentW },
    );

  doc.moveDown(0.6);
  sectionBar('TERMS & CONDITIONS');
  doc.fillColor('#0F172A').font('Helvetica').fontSize(7.5);
  terms.forEach((t, i) => {
    if (doc.y > 760) doc.addPage();
    doc.text(`${i + 1}. ${t}`, left, doc.y, { width: contentW });
    doc.moveDown(0.15);
  });

  if (po.remarks) {
    doc.moveDown(0.4).font('Helvetica-Oblique').text(`Remarks: ${po.remarks}`, left, doc.y, {
      width: contentW,
    });
  }

  doc.moveDown(1.2);
  const sigY = doc.y;
  doc
    .font('Helvetica-Bold')
    .fontSize(9)
    .fillColor('#0F172A')
    .text('Prepared / Checked By', left, sigY)
    .text('Approved by Purchase Manager', left + contentW / 2, sigY, {
      width: contentW / 2,
      align: 'right',
    });
  doc
    .moveDown(2)
    .font('Helvetica')
    .text('________________________', left, doc.y)
    .text('________________________', left + contentW / 2, doc.y - 12, {
      width: contentW / 2,
      align: 'right',
    });

  doc.end();
  const buffer = await done;
  const safePo = po.poNumber.replace(/[^\w.-]+/g, '_');
  return { buffer, fileName: `PO_${safePo}.pdf` };
}
