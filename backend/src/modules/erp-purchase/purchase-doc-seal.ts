import { createHmac, timingSafeEqual } from 'crypto';

/** Canonical fields used to seal a Purchase Order printout. */
export type PoDocSealInput = {
  poNumber: string;
  orderDate: Date | string;
  vendorName: string;
  /** Grand total as printed (2 dp). */
  grandTotal: number;
};

export type DocSeal = {
  /** Short admin-looking code printed as "Doc control: A7K2-9M3Q". */
  controlCode: string;
  /** Longer fingerprint for PDF/Excel metadata (not meant for casual reading). */
  fingerprint: string;
  /** Opaque producer tag for file Properties. */
  producerTag: string;
};

function sealSecret(): string {
  const fromEnv =
    process.env.PURCHASE_DOC_SEAL_SECRET ||
    process.env.JWT_SECRET ||
    process.env.ENCRYPTION_KEY ||
    '';
  const s = String(fromEnv).trim();
  if (s) return s;
  // Dev-only fallback — set PURCHASE_DOC_SEAL_SECRET in production.
  return 'nb-crm-purchase-doc-seal-dev-only';
}

function normalizePoNumber(v: string): string {
  return String(v || '')
    .trim()
    .toUpperCase()
    .replace(/\s+/g, '');
}

function normalizeVendor(v: string): string {
  return String(v || '')
    .trim()
    .toUpperCase()
    .replace(/\s+/g, ' ');
}

function normalizeDate(d: Date | string): string {
  const dt = d instanceof Date ? d : new Date(d);
  if (Number.isNaN(dt.getTime())) return '';
  const y = dt.getUTCFullYear();
  const m = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const day = String(dt.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function normalizeMoney(n: number): string {
  const v = Math.round(Number(n || 0) * 100) / 100;
  return v.toFixed(2);
}

/** Stable payload — change this and every existing seal becomes invalid. */
export function buildPoSealPayload(input: PoDocSealInput): string {
  return [
    'PO',
    'v1',
    normalizePoNumber(input.poNumber),
    normalizeDate(input.orderDate),
    normalizeVendor(input.vendorName),
    normalizeMoney(input.grandTotal),
  ].join('|');
}

/** Crockford Base32 without confusing I/L/O/U. */
const B32 = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

function toBase32(buf: Buffer, length: number): string {
  let bits = 0;
  let value = 0;
  let out = '';
  for (let i = 0; i < buf.length && out.length < length; i++) {
    value = (value << 8) | buf[i];
    bits += 8;
    while (bits >= 5 && out.length < length) {
      out += B32[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  while (out.length < length) out += '0';
  return out;
}

function formatControlCode(raw8: string): string {
  const s = raw8.toUpperCase().replace(/[^0-9A-Z]/g, '').slice(0, 8);
  return `${s.slice(0, 4)}-${s.slice(4, 8)}`;
}

export function sealPurchaseOrder(input: PoDocSealInput): DocSeal {
  const payload = buildPoSealPayload(input);
  const mac = createHmac('sha256', sealSecret()).update(payload, 'utf8').digest();
  const controlRaw = toBase32(mac, 8);
  const controlCode = formatControlCode(controlRaw);
  const fingerprint = mac.toString('hex').slice(0, 32);
  return {
    controlCode,
    fingerprint,
    producerTag: `NBCRM-PO/${controlCode}`,
  };
}

export function normalizeControlCode(raw: string): string {
  const cleaned = String(raw || '')
    .trim()
    .toUpperCase()
    .replace(/^DOC\s*CONTROL\s*:?\s*/i, '')
    .replace(/[^0-9A-Z]/g, '');
  if (cleaned.length < 8) return formatControlCode(cleaned.padEnd(8, '0'));
  return formatControlCode(cleaned.slice(0, 8));
}

export function verifyPurchaseOrderSeal(
  input: PoDocSealInput,
  controlCode: string,
): { valid: boolean; controlCode: string; expectedControlCode: string } {
  const expected = sealPurchaseOrder(input);
  const given = normalizeControlCode(controlCode);
  const a = Buffer.from(given);
  const b = Buffer.from(expected.controlCode);
  const valid = a.length === b.length && timingSafeEqual(a, b);
  return {
    valid,
    controlCode: given,
    expectedControlCode: expected.controlCode,
  };
}
