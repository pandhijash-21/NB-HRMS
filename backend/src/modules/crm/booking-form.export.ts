import PDFDocument from 'pdfkit';

type BankInfo = {
  beneficiary?: string;
  bankName?: string;
  branchName?: string;
  ifsc?: string;
  accountNo?: string;
};

export type BookingFormTncSettings = {
  page1?: string[];
  page2?: string[];
  otherInfo?: string[];
  declaration?: string[];
};

export type BookingFormExportInput = {
  lead: Record<string, any>;
  tnc?: BookingFormTncSettings;
};

const DEFAULT_TNC_PAGE1 = [
  'The Purchaser(s) shall pay Token Amount of {{TOKEN_AMOUNT}} at the time of booking.',
  'The Purchaser(s) shall pay 30% of the Banakhat Amount within 60 days of booking.',
  'Thereafter installments shall be paid as per Construction Stage.',
  'The Developer / Company reserves the right to charge interest if payments are not made as per the construction stage / payment schedule.',
  'The Purchaser is responsible for getting the loan sanctioned within 30 days of booking and must provide a copy of the sanction letter to the Developer.',
  'Legal charges, stamp duty, registration fees, GST, development Charges, PLC charges, floor charges, society maintenance expense & deposit and any other charges will be extra.',
  'The Developer has the liberty to cancel / rescind the booking without notice if the terms & conditions or payment schedule are not followed.',
];

const DEFAULT_TNC_PAGE2 = [
  'If the booking is cancelled, the Developer reserves the right to forfeit 10% of the original sale price. Any refund (if applicable) shall be issued only after a new customer books the same flat and pays.',
  'After serving a cancellation notice, the Developer may enter into a fresh booking with a new buyer. The Developer also reserves the right to make changes and charge separately for any additional work.',
  'The customer shall accept any future increase in government charges. Paid government duties are non-refundable.',
  'Prices are subject to changes without prior notice.',
  'Transfer of booking / allotment shall be at the sole discretion of the Developer.',
  'I / We hereby declare that I / We have read and understood all the terms and conditions stated herein and agree to abide by the same.',
];

const DEFAULT_OTHER_INFO = [
  'No deduction for any removal of partition wall, window, grill and bathroom & any other.',
  "I/We have read and understood the contents stated hereto and hereunto and spontaneously in free consent and spontaneously applied for booking of the flat described in the booking application form enclosed herewith duly signed by me/us. The said application shall not be as a final 'Agreement for Sale'.",
];

const DEFAULT_DECLARATION = [
  'I declare that I have fully read, heard and understood the project layout, plot plan and methodology and terms and conditions of the company. I agree with all the terms and conditions of the company.',
];

function parseStringList(raw: unknown, fallback: string[]): string[] {
  if (Array.isArray(raw)) {
    const list = raw.map((x) => String(x || '').trim()).filter(Boolean);
    return list.length ? list : fallback;
  }
  if (typeof raw === 'string' && raw.trim()) {
    try {
      const decoded = JSON.parse(raw);
      if (Array.isArray(decoded)) {
        const list = decoded.map((x) => String(x || '').trim()).filter(Boolean);
        return list.length ? list : fallback;
      }
    } catch (_) {}
  }
  return fallback;
}

function applyTokenPlaceholder(text: string, tokenLabel: string): string {
  return text
    .replace(/\{\{\s*TOKEN_AMOUNT\s*\}\}/gi, tokenLabel)
    .replace(/\{\{\s*TOKEN\s*\}\}/gi, tokenLabel);
}

function moneyInr(n: number): string {
  if (!Number.isFinite(n)) return '0';
  return new Intl.NumberFormat('en-IN', { maximumFractionDigits: 0 }).format(Math.round(n));
}

function fmtDateSlash(d?: Date | string | null): string {
  const dt = d ? new Date(d) : new Date();
  if (Number.isNaN(dt.getTime())) return '__ / __ / 20__';
  const dd = String(dt.getDate()).padStart(2, '0');
  const mm = String(dt.getMonth() + 1).padStart(2, '0');
  const yyyy = String(dt.getFullYear());
  return `${dd} / ${mm} / ${yyyy}`;
}

type PdfDoc = InstanceType<typeof PDFDocument>;

function drawRoundedRect(doc: PdfDoc, x: number, y: number, w: number, h: number, r = 6) {
  doc.roundedRect(x, y, w, h, r).stroke('#111111');
}

function sectionHeader(doc: PdfDoc, label: string, x: number, y: number, w: number) {
  const h = 18;
  doc.roundedRect(x, y, w, h, 4).fill('#111111');
  doc
    .fillColor('#FFFFFF')
    .font('Helvetica-Bold')
    .fontSize(10)
    .text(label, x, y + 4, { width: w, align: 'center' });
  return y + h;
}

function fieldLine(doc: PdfDoc, label: string, value: string, x: number, y: number, w: number) {
  doc.fillColor('#111111').font('Helvetica-Bold').fontSize(9).text(`${label} `, x, y, {
    continued: true,
    width: w,
  });
  doc.font('Helvetica').text(value || '—', { width: w });
  return doc.y + 4;
}

function bullet(
  doc: PdfDoc,
  text: string,
  x: number,
  y: number,
  w: number,
  opts?: { boldPrefix?: string },
) {
  const textX = x + 12;
  doc.fillColor('#111111').font('Helvetica').fontSize(8.5);
  doc.text('•', x, y);
  if (opts?.boldPrefix) {
    doc.font('Helvetica-Bold').text(opts.boldPrefix, textX, y, { width: w - 12 });
  } else {
    doc.text(text, textX, y, { width: w - 12, align: 'left' });
  }
  return doc.y + 3;
}

function bankTable(doc: PdfDoc, title: string, bank: BankInfo, x: number, y: number, w: number) {
  const rows: Array<[string, string]> = [
    ['Beneficiary', bank.beneficiary || ''],
    ['Bank Name', bank.bankName || ''],
    ['Branch Name', bank.branchName || ''],
    ['Ifsc Code', bank.ifsc || ''],
    ['Account No.', bank.accountNo || ''],
  ];
  const rowH = 18;
  const labelW = w * 0.32;
  doc.rect(x, y, w, rowH).fillAndStroke('#BFDBFE', '#111111');
  doc
    .fillColor('#111111')
    .font('Helvetica-Bold')
    .fontSize(9)
    .text(title, x + 4, y + 5, { width: w - 8, align: 'center' });
  let cy = y + rowH;
  for (const [label, value] of rows) {
    doc.rect(x, cy, labelW, rowH).stroke('#111111');
    doc.rect(x + labelW, cy, w - labelW, rowH).stroke('#111111');
    doc
      .fillColor('#111111')
      .font('Helvetica-Bold')
      .fontSize(8.5)
      .text(label, x + 4, cy + 5, { width: labelW - 8 });
    const isBeneficiary = label === 'Beneficiary';
    doc
      .fillColor(isBeneficiary ? '#B91C1C' : '#111111')
      .font(isBeneficiary ? 'Helvetica-Bold' : 'Helvetica')
      .fontSize(8.5)
      .text(value, x + labelW + 4, cy + 5, { width: w - labelW - 8 });
    cy += rowH;
  }
  return cy;
}

/**
 * Build the 3-page NB booking application PDF for a BOOKING_CONFIRMED lead.
 */
export async function buildBookingFormPdf(input: BookingFormExportInput): Promise<{
  buffer: Buffer;
  fileName: string;
}> {
  const lead = input.lead || {};
  const custom =
    lead.customFields && typeof lead.customFields === 'object' ? lead.customFields : {};
  const snap =
    custom.bookedProposalSnapshot && typeof custom.bookedProposalSnapshot === 'object'
      ? custom.bookedProposalSnapshot
      : {};
  const meta =
    custom.bookingFormMeta && typeof custom.bookingFormMeta === 'object'
      ? custom.bookingFormMeta
      : {};
  const co =
    custom.coApplicant && typeof custom.coApplicant === 'object' ? custom.coApplicant : null;
  const broker =
    custom.brokerDetails && typeof custom.brokerDetails === 'object'
      ? custom.brokerDetails
      : null;
  const token =
    custom.bookingToken && typeof custom.bookingToken === 'object' ? custom.bookingToken : {};

  const companyName = String(meta.companyName || 'NB INFRA PROJECTS LIMITED');
  const projectName = String(meta.projectName || snap.projectName || 'NB LEGACY TOWER');
  const projectAddress = String(
    meta.projectAddress ||
      `${projectName}, Behind Science City, Near Anantara Abode, Hebatpur, Ahmedabad - 380059`,
  );
  const reraNo = String(meta.reraNo || 'RAA16634');
  const bookingDate = custom.bookingConfirmedAt || lead.updatedAt || new Date().toISOString();

  const customerName = String(snap.clientName || lead.name || '');
  const customerEmail = String(snap.clientEmail || custom.email || '');
  const customerPhone = String(snap.clientPhone || lead.phone || '');
  const coName = co ? String(co.name || '') : '';

  const flatType = String(meta.flatType || snap.unitType || '');
  const tower = String(meta.tower || snap.towerName || '');
  const unitNo = String(meta.unitNumber || snap.unitNo || '');
  const floor = String(meta.floor || (snap.floorNo != null ? String(snap.floorNo) : ''));

  const tokenAmount = Number(token.amount) || 0;
  const tokenLabel = tokenAmount > 0 ? `Rs. ${moneyInr(tokenAmount)}/-` : 'Rs. ___________/-';

  const regularBank: BankInfo = meta.regularBank || {};
  const gstBank: BankInfo = meta.gstBank || {};

  const unitSafe = String(unitNo || 'unit').replace(/[^\w.-]+/g, '_');
  const fileName = `BookingForm_${unitSafe}_${Date.now()}.pdf`;

  const doc = new PDFDocument({
    margin: 36,
    size: 'A4',
    layout: 'portrait',
    autoFirstPage: true,
    info: {
      Title: `Booking Form — ${projectName}`,
      Author: companyName,
    },
  });
  const chunks: Buffer[] = [];
  doc.on('data', (c) => chunks.push(c as Buffer));
  const done = new Promise<Buffer>((resolve, reject) => {
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);
  });

  const pageW = doc.page.width;
  const pageH = doc.page.height;
  const left = 36;
  const right = pageW - 36;
  const contentW = right - left;

  const pageFooter = (pageNo: number) => {
    doc
      .fillColor('#111111')
      .font('Helvetica')
      .fontSize(9)
      .text(`Page ${pageNo} of 3`, left, pageH - 28, { width: contentW, align: pageNo === 3 ? 'right' : 'center' });
  };

  // ─── PAGE 1 ─────────────────────────────────────────────────────────────
  doc
    .fillColor('#111111')
    .font('Helvetica')
    .fontSize(10)
    .text(`Date: ${fmtDateSlash(bookingDate)}`, left, 36, { width: contentW, align: 'right' });

  const headerY = 54;
  const headerH = 78;
  drawRoundedRect(doc, left, headerY, contentW, headerH, 6);
  doc
    .fillColor('#111111')
    .font('Helvetica-Bold')
    .fontSize(13)
    .text(companyName, left + 10, headerY + 10, { width: contentW * 0.62 });
  doc
    .font('Helvetica-Bold')
    .fontSize(11)
    .text(projectName, left + 10, headerY + 28, { width: contentW * 0.62 });
  doc
    .font('Helvetica')
    .fontSize(8.5)
    .text(projectAddress, left + 10, headerY + 44, { width: contentW * 0.62 });

  // Logo / RERA block (right)
  const logoBoxX = left + contentW * 0.68;
  doc
    .fillColor('#B45309')
    .font('Helvetica-Bold')
    .fontSize(16)
    .text('NB', logoBoxX, headerY + 12, { width: contentW * 0.28, align: 'center' });
  doc
    .font('Helvetica')
    .fontSize(8)
    .fillColor('#111111')
    .text('Since 1946', logoBoxX, headerY + 30, { width: contentW * 0.28, align: 'center' });
  doc
    .font('Helvetica-Bold')
    .fontSize(9)
    .text(`RERA: ${reraNo}`, logoBoxX, headerY + 48, { width: contentW * 0.28, align: 'center' });
  doc
    .font('Helvetica')
    .fontSize(7)
    .fillColor('#64748B')
    .text('gujrera.gujarat.gov.in', logoBoxX, headerY + 62, {
      width: contentW * 0.28,
      align: 'center',
    });

  let y = headerY + headerH + 14;
  y = sectionHeader(doc, 'Booking Details', left, y, contentW) + 8;

  const colW = (contentW - 12) / 2;
  const boxH = 22;
  const drawLabeledBox = (label: string, value: string, bx: number, by: number, bw: number) => {
    doc.rect(bx, by, bw, boxH).stroke('#111111');
    doc
      .fillColor('#111111')
      .font('Helvetica-Bold')
      .fontSize(8)
      .text(label, bx + 4, by + 3, { width: bw - 8 });
    doc
      .font('Helvetica')
      .fontSize(9)
      .text(value || ' ', bx + 4, by + 12, { width: bw - 8 });
  };

  drawLabeledBox('Project Type', String(meta.projectType || 'Apartment'), left, y, colW);
  drawLabeledBox('Flat Type', flatType, left + colW + 12, y, colW);
  y += boxH + 6;
  drawLabeledBox('Tower', tower, left, y, colW);
  drawLabeledBox('Unit Number', unitNo, left + colW + 12, y, colW);
  y += boxH + 6;
  drawLabeledBox('Floor', floor, left, y, contentW);
  y += boxH + 12;

  // Customer / Broker side by side
  const pairH = broker ? 110 : 110;
  const halfW = (contentW - 12) / 2;
  let afterHeader = sectionHeader(doc, 'Customer Details', left, y, halfW);
  drawRoundedRect(doc, left, afterHeader, halfW, pairH - 18, 4);
  let cy = afterHeader + 8;
  cy = fieldLine(doc, 'Name:-', customerName, left + 8, cy, halfW - 16);
  cy = fieldLine(doc, 'Email:-', customerEmail, left + 8, cy, halfW - 16);
  cy = fieldLine(doc, 'Contact No :-', customerPhone, left + 8, cy, halfW - 16);
  fieldLine(doc, 'Co applicant Name:-', coName, left + 8, cy, halfW - 16);

  if (broker) {
    afterHeader = sectionHeader(doc, 'Broker Details', left + halfW + 12, y, halfW);
    drawRoundedRect(doc, left + halfW + 12, afterHeader, halfW, pairH - 18, 4);
    let by = afterHeader + 8;
    by = fieldLine(
      doc,
      'Firm Name:-',
      String(broker.firmName || ''),
      left + halfW + 20,
      by,
      halfW - 16,
    );
    by = fieldLine(
      doc,
      'Authorized Person Name :-',
      String(broker.authorizedPersonName || ''),
      left + halfW + 20,
      by,
      halfW - 16,
    );
    by = fieldLine(
      doc,
      'Email: -',
      String(broker.email || ''),
      left + halfW + 20,
      by,
      halfW - 16,
    );
    fieldLine(
      doc,
      'Contact No :-',
      String(broker.contactNo || ''),
      left + halfW + 20,
      by,
      halfW - 16,
    );
  }

  const tcs1 = parseStringList(input.tnc?.page1, DEFAULT_TNC_PAGE1).map((t) =>
    applyTokenPlaceholder(t, tokenLabel),
  );
  const tcs2 = parseStringList(input.tnc?.page2, DEFAULT_TNC_PAGE2).map((t) =>
    applyTokenPlaceholder(t, tokenLabel),
  );
  const otherInfo = parseStringList(input.tnc?.otherInfo, DEFAULT_OTHER_INFO).map((t) =>
    applyTokenPlaceholder(t, tokenLabel),
  );
  const declaration = parseStringList(input.tnc?.declaration, DEFAULT_DECLARATION).map((t) =>
    applyTokenPlaceholder(t, tokenLabel),
  );

  y = afterHeader + (pairH - 18) + 14;
  y = sectionHeader(doc, 'TERMS & CONDITIONS', left, y, contentW) + 8;

  for (const t of tcs1) {
    y = bullet(doc, t, left, y, contentW);
  }

  doc
    .fillColor('#111111')
    .font('Helvetica')
    .fontSize(10)
    .text('Sign: - ____________________', left, pageH - 52, { width: contentW, align: 'right' });
  pageFooter(1);

  // ─── PAGE 2 ─────────────────────────────────────────────────────────────
  doc.addPage();
  y = 40;
  for (const t of tcs2) {
    if (/prices are subject/i.test(t)) {
      y = bullet(doc, '', left, y, contentW, { boldPrefix: t });
    } else {
      y = bullet(doc, t, left, y, contentW);
    }
  }

  y += 16;
  y = bankTable(doc, 'For Regular Collection Payment', regularBank, left, y, contentW) + 16;
  y = bankTable(doc, 'For Gst Charges Payment', gstBank, left, y, contentW) + 20;

  doc
    .fillColor('#111111')
    .font('Helvetica')
    .fontSize(10)
    .text('Sign: - ____________________', left, pageH - 52, { width: contentW, align: 'right' });
  pageFooter(2);

  // ─── PAGE 3 ─────────────────────────────────────────────────────────────
  doc.addPage();
  y = 40;
  y = sectionHeader(doc, 'OTHER IMPORTANT INFORMATION', left, y, contentW) + 10;
  for (const t of otherInfo) {
    y = bullet(doc, t, left, y, contentW);
  }

  y += 14;
  y = sectionHeader(doc, 'DECLARATION', left, y, contentW) + 10;
  for (const t of declaration) {
    y = bullet(doc, t, left, y, contentW);
  }

  y += 28;
  const boxW = (contentW - 24) / 3;
  const signH = 120;

  // Photograph
  doc.rect(left, y, boxW, signH).stroke('#2563EB');
  doc
    .fillColor('#2563EB')
    .font('Helvetica-Bold')
    .fontSize(11)
    .text('PHOTOGRAPH', left, y + signH / 2 - 6, { width: boxW, align: 'center' });

  // Thumb
  doc
    .fillColor('#111111')
    .font('Helvetica-Bold')
    .fontSize(11)
    .text('Thumb', left + boxW + 12, y, { width: boxW, align: 'center' });
  doc.rect(left + boxW + 12, y + 20, boxW, signH - 20).stroke('#111111');

  // Sign on revenue ticket
  doc
    .fillColor('#111111')
    .font('Helvetica-Bold')
    .fontSize(10)
    .text('Sign (on revenue ticket)', left + (boxW + 12) * 2, y, {
      width: boxW,
      align: 'center',
    });
  doc.rect(left + (boxW + 12) * 2, y + 20, boxW, signH - 20).stroke('#111111');

  if (coName) {
    y += signH + 24;
    doc
      .fillColor('#111111')
      .font('Helvetica-Bold')
      .fontSize(10)
      .text(`Co-applicant: ${coName}`, left, y);
    y += 10;
    doc.rect(left, y, boxW, 80).stroke('#2563EB');
    doc
      .fillColor('#2563EB')
      .font('Helvetica-Bold')
      .fontSize(9)
      .text('CO-APPLICANT PHOTO', left, y + 34, { width: boxW, align: 'center' });
    doc.rect(left + boxW + 12, y, boxW, 80).stroke('#111111');
    doc
      .fillColor('#111111')
      .font('Helvetica')
      .fontSize(9)
      .text('Co-applicant Thumb', left + boxW + 12, y + 4, { width: boxW, align: 'center' });
    doc.rect(left + (boxW + 12) * 2, y, boxW, 80).stroke('#111111');
    doc
      .fillColor('#111111')
      .font('Helvetica')
      .fontSize(9)
      .text('Co-applicant Sign', left + (boxW + 12) * 2, y + 4, { width: boxW, align: 'center' });
  }

  pageFooter(3);

  doc.end();
  const buffer = await done;
  return { buffer, fileName };
}
