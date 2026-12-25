import PDFDocument from 'pdfkit';

const MONTH_NAMES = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const COLUMN_LABELS: Record<string, string> = {
  basic: 'Basic',
  dearness_pay: 'Dearness Pay',
  new_basic: 'New Basic',
  dearness_allowance: 'Dearness Allowance',
  house_rent_allowance: 'House Rent Allowance',
  city_compensatory_allowance: 'City Compensatory Allowance',
  medical_allowance: 'Medical Allowance',
  travel_allowance: 'Travel Allowance',
  academic_grade_pay: 'Academic Grade Pay',
  special_allowance: 'Special Allowance',
  other_allowance: 'Other Allowance',
  gratuity: 'Gratuity',
  provident_fund: 'Provident Fund',
  professional_tax: 'Professional Tax',
  tax_deducted_at_source: 'Tax Deducted at Source',
  tax_deducted_at_source_against_proof: 'TDS Against Proof',
  other_deductions: 'Other Deductions',
  gross_pay: 'Gross Pay',
  total_deductions: 'Total Deductions',
  net_pay: 'Net Pay',
};

export type SalarySlipPdfInput = {
  institutionName: string;
  monthYear: string;
  salaryMonth?: number;
  salaryYear?: number;
  employee: {
    id: number;
    name: string;
    designation: string;
    department: string;
  };
  earnings: Array<{
    columnIdentifier: string;
    displayName?: string | null;
    effectiveValue: unknown;
  }>;
  deductions: Array<{
    columnIdentifier: string;
    displayName?: string | null;
    effectiveValue: unknown;
  }>;
  grossPay: number;
  totalDeductions: number;
  netPay: number;
};

function columnLabel(identifier: string, displayName?: string | null): string {
  if (displayName && displayName.trim()) return displayName.trim();
  return COLUMN_LABELS[identifier] ?? identifier.replace(/_/g, ' ');
}

function formatInr(value: unknown): string {
  const n = Number(value ?? 0);
  const safe = Number.isFinite(n) ? n : 0;
  const negative = safe < 0;
  const abs = Math.round(Math.abs(safe)).toString();
  const withCommas = abs.replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  return `${negative ? '-' : ''}Rs ${withCommas}`;
}

function periodLabel(input: SalarySlipPdfInput): string {
  if (input.salaryMonth && input.salaryYear) {
    const month = MONTH_NAMES[input.salaryMonth - 1] ?? `Month ${input.salaryMonth}`;
    return `${month} ${input.salaryYear}`;
  }
  return input.monthYear;
}

function safeFilePart(value: string): string {
  return value.replace(/[^a-zA-Z0-9]+/g, '_').replace(/^_+|_+$/g, '').slice(0, 40) || 'Employee';
}

export async function buildSalarySlipPdf(
  input: SalarySlipPdfInput,
): Promise<{ buffer: Buffer; fileName: string }> {
  const period = periodLabel(input);
  const fileName = `Salary_Slip_${safeFilePart(input.employee.name)}_${input.employee.id}_${period.replace(/\s+/g, '_')}.pdf`;

  return new Promise((resolve, reject) => {
    const doc = new PDFDocument({ size: 'A4', margin: 42 });
    const chunks: Buffer[] = [];
    doc.on('data', (c) => chunks.push(c as Buffer));
    doc.on('end', () => resolve({ buffer: Buffer.concat(chunks), fileName }));
    doc.on('error', reject);

    doc.fillColor('#1E3A5F').font('Helvetica-Bold').fontSize(16).text(input.institutionName || 'Institution', {
      align: 'center',
    });
    doc.moveDown(0.25);
    doc.fillColor('#0F172A').fontSize(12).text(`Salary Slip — ${period}`, { align: 'center' });
    doc.moveDown(0.8);
    doc.strokeColor('#CBD5E1').moveTo(42, doc.y).lineTo(553, doc.y).stroke();
    doc.moveDown(0.8);

    const info = [
      ['Employee', input.employee.name || '—'],
      ['Employee ID', String(input.employee.id)],
      ['Designation', input.employee.designation || '—'],
      ['Department', input.employee.department || '—'],
    ];
    doc.font('Helvetica').fontSize(10).fillColor('#334155');
    for (const [label, value] of info) {
      doc.font('Helvetica-Bold').text(`${label}: `, { continued: true });
      doc.font('Helvetica').text(value);
    }

    doc.moveDown(1);
    const top = doc.y;
    const colW = 245;
    const leftX = 42;
    const rightX = 308;

    const drawColumn = (
      x: number,
      title: string,
      color: string,
      lines: SalarySlipPdfInput['earnings'],
    ) => {
      doc.font('Helvetica-Bold').fontSize(11).fillColor(color).text(title, x, top, { width: colW });
      let y = top + 18;
      doc.font('Helvetica').fontSize(9).fillColor('#0F172A');
      if (lines.length === 0) {
        doc.fillColor('#64748B').text('—', x, y, { width: colW });
        return y + 16;
      }
      for (const line of lines) {
        const label = columnLabel(line.columnIdentifier, line.displayName);
        const amount = formatInr(line.effectiveValue);
        doc.fillColor('#0F172A').text(label, x, y, { width: colW - 78 });
        doc.text(amount, x + colW - 78, y, { width: 78, align: 'right' });
        y += 16;
      }
      return y;
    };

    const leftEnd = drawColumn(leftX, 'Earnings', '#166534', input.earnings);
    const rightEnd = drawColumn(rightX, 'Deductions', '#991B1B', input.deductions);
    doc.y = Math.max(leftEnd, rightEnd) + 12;
    doc.strokeColor('#CBD5E1').moveTo(42, doc.y).lineTo(553, doc.y).stroke();
    doc.moveDown(0.8);

    const summary = [
      ['Gross Pay', formatInr(input.grossPay), false],
      ['Total Deductions', formatInr(input.totalDeductions), false],
      ['Net Pay', formatInr(input.netPay), true],
    ] as const;
    for (const [label, value, bold] of summary) {
      doc.font(bold ? 'Helvetica-Bold' : 'Helvetica').fontSize(bold ? 12 : 10).fillColor('#0F172A');
      doc.text(label, 42, doc.y, { continued: true, width: 400 });
      doc.text(value, { align: 'right' });
      doc.moveDown(0.25);
    }

    doc.moveDown(1.2);
    doc.font('Helvetica').fontSize(8).fillColor('#64748B').text(
      'This salary slip is issued after payroll for the month was confirmed as paid.',
      { align: 'center' },
    );

    doc.end();
  });
}
