import fs from 'fs';
import path from 'path';
import PDFDocument from 'pdfkit';
import QRCode from 'qrcode';
import { createCanvas, loadImage, GlobalFonts } from '@napi-rs/canvas';

/** Printable art: "Self Check-IN" (top) · QR (centre) · NB logo (bottom). Nothing else. */

export type PosterSizeId = 'A3' | 'A4' | 'A5' | 'A6' | 'TENT' | 'STICKER';

export type PosterSizeSpec = {
  id: PosterSizeId;
  label: string;
  /** Physical width in millimetres (portrait). */
  widthMm: number;
  /** Physical height in millimetres (portrait). */
  heightMm: number;
  /** Raster PNG pixels at 300 DPI (print). */
  pngDpi: number;
};

/** ISO + desk sizes. TENT ≈ table-tent face; STICKER ≈ square door/desk sticker. */
export const POSTER_SIZES: Record<PosterSizeId, PosterSizeSpec> = {
  A3: { id: 'A3', label: 'A3 (297×420 mm)', widthMm: 297, heightMm: 420, pngDpi: 300 },
  A4: { id: 'A4', label: 'A4 (210×297 mm)', widthMm: 210, heightMm: 297, pngDpi: 300 },
  A5: { id: 'A5', label: 'A5 (148×210 mm)', widthMm: 148, heightMm: 210, pngDpi: 300 },
  A6: { id: 'A6', label: 'A6 (105×148 mm)', widthMm: 105, heightMm: 148, pngDpi: 300 },
  TENT: { id: 'TENT', label: 'Table tent (100×150 mm)', widthMm: 100, heightMm: 150, pngDpi: 300 },
  STICKER: { id: 'STICKER', label: 'Sticker (80×80 mm)', widthMm: 80, heightMm: 80, pngDpi: 300 },
};

export const POSTER_SIZE_LIST = Object.values(POSTER_SIZES);

export const POSTER_TITLE = 'Self Check-IN';

const MM_TO_PT = 72 / 25.4;

function mmToPx(mm: number, dpi: number) {
  return Math.round((mm / 25.4) * dpi);
}

function resolveLogoPath(): string | null {
  const candidates = [
    path.resolve(process.cwd(), 'assets/nb-logo.png'),
    path.resolve(__dirname, '../../../assets/nb-logo.png'),
    path.resolve(__dirname, '../../assets/nb-logo.png'),
    path.resolve(process.cwd(), 'src/assets/nb-logo.png'),
    path.resolve(process.cwd(), '../nb_crm_flutter/assets/images/nb-logo.png'),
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

let fontsRegistered = false;
function ensureFonts() {
  if (fontsRegistered) return;
  fontsRegistered = true;
  const candidates = [
    'C:/Windows/Fonts/arialbd.ttf',
    'C:/Windows/Fonts/ARIALBD.TTF',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf',
    '/System/Library/Fonts/Supplemental/Arial Bold.ttf',
  ];
  for (const p of candidates) {
    try {
      if (fs.existsSync(p)) {
        GlobalFonts.registerFromPath(p, 'PosterSansBold');
        return;
      }
    } catch {
      /* ignore */
    }
  }
}

function layout(width: number, height: number) {
  const margin = Math.round(Math.min(width, height) * 0.07);
  const titleBand = Math.round(height * (width === height ? 0.16 : 0.13));
  const logoBand = Math.round(height * (width === height ? 0.18 : 0.15));
  const gap = Math.round(height * 0.035);
  const qrMaxW = width - margin * 2;
  const qrMaxH = height - titleBand - logoBand - gap - margin;
  const qrSize = Math.max(64, Math.min(qrMaxW, qrMaxH));
  const qrX = Math.round((width - qrSize) / 2);
  const qrY = titleBand + Math.round((height - titleBand - logoBand - gap - qrSize) / 2);
  const logoMaxH = Math.round(logoBand * 0.72);
  const logoMaxW = Math.round(width * 0.28);
  return { margin, titleBand, logoBand, gap, qrSize, qrX, qrY, logoMaxW, logoMaxH };
}

async function qrPngBuffer(entryUrl: string, pixelSize: number): Promise<Buffer> {
  // High error correction (H) + ≥4-module quiet zone so logo never needs to overlay the QR.
  return QRCode.toBuffer(entryUrl, {
    errorCorrectionLevel: 'H',
    type: 'png',
    margin: 4,
    width: Math.max(128, Math.round(pixelSize)),
    color: { dark: '#000000', light: '#FFFFFF' },
  });
}

export function assertPosterSize(raw?: string | null): PosterSizeSpec {
  const id = String(raw || 'A4').trim().toUpperCase() as PosterSizeId;
  const spec = POSTER_SIZES[id];
  if (!spec) {
    throw new Error(`Unknown poster size. Use one of: ${POSTER_SIZE_LIST.map((s) => s.id).join(', ')}`);
  }
  return spec;
}

/** High-resolution print PNG (300 DPI) for a given paper size. */
export async function renderVisitorPosterPng(opts: {
  entryUrl: string;
  size: PosterSizeSpec;
  /** Override pixel size (preview / custom). */
  widthPx?: number;
  heightPx?: number;
}): Promise<Buffer> {
  ensureFonts();
  const width = opts.widthPx ?? mmToPx(opts.size.widthMm, opts.size.pngDpi);
  const height = opts.heightPx ?? mmToPx(opts.size.heightMm, opts.size.pngDpi);
  const L = layout(width, height);

  const canvas = createCanvas(width, height);
  const ctx = canvas.getContext('2d');
  ctx.fillStyle = '#FFFFFF';
  ctx.fillRect(0, 0, width, height);

  // Title — top centre only
  const titleSize = Math.max(18, Math.round(Math.min(width, height) * (width === height ? 0.085 : 0.055)));
  ctx.fillStyle = '#111111';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.font = `bold ${titleSize}px PosterSansBold, Arial, Helvetica, sans-serif`;
  ctx.fillText(POSTER_TITLE, width / 2, L.titleBand / 2 + L.margin * 0.15);

  const qrBuf = await qrPngBuffer(opts.entryUrl, L.qrSize);
  const qrImg = await loadImage(qrBuf);
  ctx.drawImage(qrImg, L.qrX, L.qrY, L.qrSize, L.qrSize);

  const logoPath = resolveLogoPath();
  if (logoPath) {
    const logo = await loadImage(logoPath);
    const scale = Math.min(L.logoMaxW / logo.width, L.logoMaxH / logo.height);
    const lw = Math.round(logo.width * scale);
    const lh = Math.round(logo.height * scale);
    const lx = Math.round((width - lw) / 2);
    const ly = height - L.margin - lh - Math.round((L.logoBand - lh) * 0.35);
    // Hard gap: logo must sit below the QR quiet zone.
    if (ly < L.qrY + L.qrSize + L.gap * 0.5) {
      const adjusted = L.qrY + L.qrSize + Math.round(L.gap * 0.6);
      ctx.drawImage(logo, lx, Math.min(adjusted, height - lh - 4), lw, lh);
    } else {
      ctx.drawImage(logo, lx, ly, lw, lh);
    }
  }

  return Buffer.from(canvas.toBuffer('image/png'));
}

/** Vector PDF sized to the selected paper (embed PNG QR + logo; title is vector text). */
export async function renderVisitorPosterPdf(opts: {
  entryUrl: string;
  size: PosterSizeSpec;
}): Promise<Buffer> {
  const widthPt = opts.size.widthMm * MM_TO_PT;
  const heightPt = opts.size.heightMm * MM_TO_PT;
  const L = layout(widthPt, heightPt);

  const qrBuf = await qrPngBuffer(opts.entryUrl, Math.round(L.qrSize * 3)); // sharp QR inside PDF
  const logoPath = resolveLogoPath();

  const doc = new PDFDocument({
    size: [widthPt, heightPt],
    margin: 0,
    autoFirstPage: true,
    info: {
      Title: 'NB Visitor Self Check-IN',
      Author: 'NB Infra',
      Subject: 'Building-specific lifetime entry poster',
    },
  });

  const chunks: Buffer[] = [];
  doc.on('data', (c) => chunks.push(c as Buffer));

  const done = new Promise<Buffer>((resolve, reject) => {
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);
  });

  doc.fillColor('#111111');
  const titleSize = Math.max(14, Math.round(Math.min(widthPt, heightPt) * (widthPt === heightPt ? 0.08 : 0.05)));
  doc.font('Helvetica-Bold').fontSize(titleSize);
  doc.text(POSTER_TITLE, 0, L.titleBand / 2 - titleSize / 2, {
    width: widthPt,
    align: 'center',
    lineBreak: false,
  });

  doc.image(qrBuf, L.qrX, L.qrY, { width: L.qrSize, height: L.qrSize });

  if (logoPath) {
    // pdfkit will scale preserving aspect within the box.
    const logoW = L.logoMaxW;
    const logoH = L.logoMaxH;
    const lx = (widthPt - logoW) / 2;
    let ly = heightPt - L.margin - logoH - (L.logoBand - logoH) * 0.35;
    if (ly < L.qrY + L.qrSize + L.gap * 0.5) {
      ly = L.qrY + L.qrSize + L.gap * 0.6;
    }
    doc.image(logoPath, lx, ly, { fit: [logoW, logoH], align: 'center', valign: 'center' });
  }

  doc.end();
  return done;
}

export function posterFilename(opts: {
  buildingId: string;
  size: PosterSizeSpec;
  format: 'png' | 'pdf';
}) {
  const safe = String(opts.buildingId).replace(/[^a-zA-Z0-9_-]+/g, '_').slice(0, 48) || 'building';
  return `nb-visitor-self-check-in-${safe}-${opts.size.id.toLowerCase()}.${opts.format}`;
}
