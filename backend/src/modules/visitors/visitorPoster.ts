import fs from 'fs';
import path from 'path';
import PDFDocument from 'pdfkit';
import QRCode from 'qrcode';
import { createCanvas, loadImage, GlobalFonts } from '@napi-rs/canvas';

/**
 * Printable art (content locked):
 *   "Self Check-IN" (top) · QR on white panel (centre) · NB logo (bottom centre)
 * No URL / building name on the sheet. Brand: charcoal + gold frame.
 */

export type PosterSizeId = 'A3' | 'A4' | 'A5' | 'A6' | 'TENT' | 'STICKER' | 'CUSTOM';
export type PosterUnit = 'mm' | 'cm' | 'inch';

export type PosterSizeSpec = {
  id: PosterSizeId;
  label: string;
  widthMm: number;
  heightMm: number;
  pngDpi: number;
};

/** Brand palette from NB logo (charcoal square + gold monogram). */
export const POSTER_BRAND = {
  charcoal: '#1A1A1C',
  charcoalDeep: '#121214',
  gold: '#C4A46A',
  goldSoft: '#D4BC88',
  goldDim: '#8F7644',
  white: '#FFFFFF',
  qrInk: '#000000',
  qrPanel: '#FFFFFF',
} as const;

/** Physical limits for custom / preset prints (mm). */
export const POSTER_DIM_MIN_MM = 40;
export const POSTER_DIM_MAX_MM = 1200;
export const POSTER_PRINT_DPI = 300;

export const POSTER_SIZES: Record<Exclude<PosterSizeId, 'CUSTOM'>, PosterSizeSpec> = {
  A3: { id: 'A3', label: 'A3 (297×420 mm)', widthMm: 297, heightMm: 420, pngDpi: POSTER_PRINT_DPI },
  A4: { id: 'A4', label: 'A4 (210×297 mm)', widthMm: 210, heightMm: 297, pngDpi: POSTER_PRINT_DPI },
  A5: { id: 'A5', label: 'A5 (148×210 mm)', widthMm: 148, heightMm: 210, pngDpi: POSTER_PRINT_DPI },
  A6: { id: 'A6', label: 'A6 (105×148 mm)', widthMm: 105, heightMm: 148, pngDpi: POSTER_PRINT_DPI },
  TENT: { id: 'TENT', label: 'Table tent (100×150 mm)', widthMm: 100, heightMm: 150, pngDpi: POSTER_PRINT_DPI },
  STICKER: { id: 'STICKER', label: 'Sticker (80×80 mm)', widthMm: 80, heightMm: 80, pngDpi: POSTER_PRINT_DPI },
};

export const POSTER_SIZE_LIST = Object.values(POSTER_SIZES);
export const POSTER_TITLE = 'Self Check-IN';

const MM_TO_PT = 72 / 25.4;

function mmToPx(mm: number, dpi: number) {
  return Math.max(1, Math.round((mm / 25.4) * dpi));
}

export function unitToMm(value: number, unit: PosterUnit): number {
  switch (unit) {
    case 'cm':
      return value * 10;
    case 'inch':
      return value * 25.4;
    case 'mm':
    default:
      return value;
  }
}

export function parsePosterUnit(raw?: string | null): PosterUnit {
  const u = String(raw || 'mm').trim().toLowerCase();
  if (u === 'cm' || u === 'centimeter' || u === 'centimetre') return 'cm';
  if (u === 'in' || u === 'inch' || u === 'inches' || u === '"') return 'inch';
  return 'mm';
}

export function validatePosterMm(widthMm: number, heightMm: number): { widthMm: number; heightMm: number } {
  if (!Number.isFinite(widthMm) || !Number.isFinite(heightMm)) {
    throw new Error('Width and height must be numbers');
  }
  if (widthMm < POSTER_DIM_MIN_MM || heightMm < POSTER_DIM_MIN_MM) {
    throw new Error(`Minimum dimension is ${POSTER_DIM_MIN_MM} mm`);
  }
  if (widthMm > POSTER_DIM_MAX_MM || heightMm > POSTER_DIM_MAX_MM) {
    throw new Error(`Maximum dimension is ${POSTER_DIM_MAX_MM} mm`);
  }
  return { widthMm: Math.round(widthMm * 1000) / 1000, heightMm: Math.round(heightMm * 1000) / 1000 };
}

/** Resolve preset or custom physical size from query params. */
export function resolvePosterSize(opts: {
  size?: string | null;
  width?: string | number | null;
  height?: string | number | null;
  unit?: string | null;
}): PosterSizeSpec {
  const id = String(opts.size || 'A4').trim().toUpperCase();
  if (id !== 'CUSTOM' && (POSTER_SIZES as Record<string, PosterSizeSpec>)[id]) {
    return (POSTER_SIZES as Record<string, PosterSizeSpec>)[id];
  }

  const unit = parsePosterUnit(opts.unit);
  const wRaw = Number(opts.width);
  const hRaw = Number(opts.height);
  if (!Number.isFinite(wRaw) || !Number.isFinite(hRaw) || wRaw <= 0 || hRaw <= 0) {
    if (id === 'CUSTOM') {
      throw new Error('Custom size requires width and height (with unit mm|cm|inch)');
    }
    throw new Error(`Unknown poster size. Use one of: ${POSTER_SIZE_LIST.map((s) => s.id).join(', ')}, CUSTOM`);
  }
  const dims = validatePosterMm(unitToMm(wRaw, unit), unitToMm(hRaw, unit));
  return {
    id: 'CUSTOM',
    label: `Custom (${dims.widthMm}×${dims.heightMm} mm)`,
    widthMm: dims.widthMm,
    heightMm: dims.heightMm,
    pngDpi: POSTER_PRINT_DPI,
  };
}

/** @deprecated prefer resolvePosterSize — kept for older callers/tests. */
export function assertPosterSize(raw?: string | null): PosterSizeSpec {
  return resolvePosterSize({ size: raw || 'A4' });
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
  const pairs: Array<[string, string]> = [
    ['C:/Windows/Fonts/georgia.ttf', 'PosterSerif'],
    ['C:/Windows/Fonts/GEORGIA.TTF', 'PosterSerif'],
    ['C:/Windows/Fonts/arialbd.ttf', 'PosterSansBold'],
    ['C:/Windows/Fonts/ARIALBD.TTF', 'PosterSansBold'],
    ['/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf', 'PosterSerif'],
    ['/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 'PosterSansBold'],
    ['/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf', 'PosterSerif'],
    ['/System/Library/Fonts/Supplemental/Georgia.ttf', 'PosterSerif'],
    ['/System/Library/Fonts/Supplemental/Arial Bold.ttf', 'PosterSansBold'],
  ];
  for (const [p, name] of pairs) {
    try {
      if (fs.existsSync(p)) GlobalFonts.registerFromPath(p, name);
    } catch {
      /* ignore */
    }
  }
}

type Layout = {
  margin: number;
  framePad: number;
  frame: { x: number; y: number; w: number; h: number };
  titleY: number;
  titleSize: number;
  lineY: number;
  qrPanel: { x: number; y: number; size: number; radius: number; pad: number };
  qr: { x: number; y: number; size: number };
  logo: { maxW: number; maxH: number; cy: number };
  cornerLen: number;
  stroke: number;
  accentStroke: number;
};

/** Adaptive layout for any aspect ratio — QR maximised inside a white panel. */
export function computePosterLayout(width: number, height: number): Layout {
  const short = Math.min(width, height);
  const tall = Math.max(width, height);
  const landscape = width > height * 1.15;
  const square = Math.abs(width - height) / short < 0.08;

  const margin = Math.round(short * 0.055);
  const framePad = Math.round(short * 0.028);
  const stroke = Math.max(1.5, short * 0.0045);
  const accentStroke = Math.max(1, short * 0.0028);
  const cornerLen = Math.round(short * 0.07);

  const frame = {
    x: margin,
    y: margin,
    w: width - margin * 2,
    h: height - margin * 2,
  };
  const innerX = frame.x + framePad;
  const innerY = frame.y + framePad;
  const innerW = frame.w - framePad * 2;
  const innerH = frame.h - framePad * 2;

  // Band proportions adapt: landscape puts more horizontal room for QR.
  const titleBand = Math.round(innerH * (landscape ? 0.16 : square ? 0.14 : 0.12));
  const logoBand = Math.round(innerH * (landscape ? 0.18 : square ? 0.16 : 0.14));
  const midH = innerH - titleBand - logoBand;
  const panelPad = Math.round(short * 0.018);
  const qrMax = Math.min(innerW - panelPad * 2, midH - panelPad * 2);
  const qrSize = Math.max(48, Math.floor(qrMax * 0.92));
  const panelSize = qrSize + panelPad * 2;
  const panelX = Math.round(innerX + (innerW - panelSize) / 2);
  const panelY = Math.round(innerY + titleBand + (midH - panelSize) / 2);
  const radius = Math.max(6, Math.round(short * 0.022));

  const titleSize = Math.max(
    12,
    Math.round(short * (landscape ? 0.065 : square ? 0.072 : 0.055)),
  );
  // Cap title so it never exceeds ~85% of inner width.
  const cappedTitle = Math.min(titleSize, Math.round(innerW / (POSTER_TITLE.length * 0.52)));

  return {
    margin,
    framePad,
    frame,
    titleY: innerY + Math.round(titleBand * 0.52),
    titleSize: Math.max(11, cappedTitle),
    lineY: innerY + titleBand - Math.round(titleBand * 0.18),
    qrPanel: { x: panelX, y: panelY, size: panelSize, radius, pad: panelPad },
    qr: { x: panelX + panelPad, y: panelY + panelPad, size: qrSize },
    logo: {
      maxW: Math.round(innerW * (landscape ? 0.22 : 0.26)),
      maxH: Math.round(logoBand * 0.7),
      cy: innerY + titleBand + midH + Math.round(logoBand * 0.52),
    },
    cornerLen,
    stroke,
    accentStroke,
  };
}

async function qrPngBuffer(entryUrl: string, pixelSize: number): Promise<Buffer> {
  return QRCode.toBuffer(entryUrl, {
    errorCorrectionLevel: 'H',
    type: 'png',
    margin: 4,
    width: Math.max(128, Math.round(pixelSize)),
    color: { dark: POSTER_BRAND.qrInk, light: POSTER_BRAND.qrPanel },
  });
}

type DrawCtx = {
  beginPath(): void;
  moveTo(x: number, y: number): void;
  arcTo(x1: number, y1: number, x2: number, y2: number, radius: number): void;
  closePath(): void;
  lineTo(x: number, y: number): void;
  stroke(): void;
  fill(): void;
  strokeRect(x: number, y: number, w: number, h: number): void;
  fillRect(x: number, y: number, w: number, h: number): void;
  fillText(text: string, x: number, y: number): void;
  createRadialGradient(x0: number, y0: number, r0: number, x1: number, y1: number, r1: number): any;
  drawImage(image: unknown, dx: number, dy: number, dw: number, dh: number): void;
  strokeStyle: string;
  fillStyle: any;
  lineWidth: number;
  lineCap: string;
  font: string;
  textAlign: string;
  textBaseline: string;
};

function roundRect(ctx: DrawCtx, x: number, y: number, w: number, h: number, r: number) {
  const radius = Math.min(r, w / 2, h / 2);
  ctx.beginPath();
  ctx.moveTo(x + radius, y);
  ctx.arcTo(x + w, y, x + w, y + h, radius);
  ctx.arcTo(x + w, y + h, x, y + h, radius);
  ctx.arcTo(x, y + h, x, y, radius);
  ctx.arcTo(x, y, x + w, y, radius);
  ctx.closePath();
}

function drawCornerAccents(
  ctx: DrawCtx,
  frame: { x: number; y: number; w: number; h: number },
  len: number,
  stroke: number,
) {
  ctx.strokeStyle = POSTER_BRAND.gold;
  ctx.lineWidth = stroke;
  ctx.lineCap = 'square';
  const corners: Array<[number, number, number, number, number, number]> = [
    // x,y, dx1,dy1, dx2,dy2
    [frame.x, frame.y, len, 0, 0, len],
    [frame.x + frame.w, frame.y, -len, 0, 0, len],
    [frame.x, frame.y + frame.h, len, 0, 0, -len],
    [frame.x + frame.w, frame.y + frame.h, -len, 0, 0, -len],
  ];
  for (const [x, y, dx1, dy1, dx2, dy2] of corners) {
    ctx.beginPath();
    ctx.moveTo(x, y);
    ctx.lineTo(x + dx1, y + dy1);
    ctx.moveTo(x, y);
    ctx.lineTo(x + dx2, y + dy2);
    ctx.stroke();
  }
}

function drawBrandChrome(ctx: DrawCtx, width: number, height: number, L: Layout) {
  // Charcoal field
  ctx.fillStyle = POSTER_BRAND.charcoal;
  ctx.fillRect(0, 0, width, height);

  // Soft vignette (elegant depth without clutter)
  const g = ctx.createRadialGradient(
    width / 2,
    height * 0.42,
    Math.min(width, height) * 0.1,
    width / 2,
    height * 0.45,
    Math.max(width, height) * 0.72,
  );
  g.addColorStop(0, 'rgba(255,255,255,0.035)');
  g.addColorStop(1, 'rgba(0,0,0,0.35)');
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, width, height);

  // Outer gold frame
  ctx.strokeStyle = POSTER_BRAND.gold;
  ctx.lineWidth = L.stroke;
  ctx.strokeRect(
    L.frame.x + L.stroke / 2,
    L.frame.y + L.stroke / 2,
    L.frame.w - L.stroke,
    L.frame.h - L.stroke,
  );

  // Inner hairline
  const inset = L.framePad * 0.45;
  ctx.strokeStyle = POSTER_BRAND.goldDim;
  ctx.lineWidth = L.accentStroke;
  ctx.strokeRect(
    L.frame.x + inset,
    L.frame.y + inset,
    L.frame.w - inset * 2,
    L.frame.h - inset * 2,
  );

  drawCornerAccents(ctx, L.frame, L.cornerLen, L.stroke * 1.35);

  // Title
  ctx.fillStyle = POSTER_BRAND.goldSoft;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.font = `bold ${L.titleSize}px PosterSerif, PosterSansBold, Georgia, 'Times New Roman', serif`;
  ctx.fillText(POSTER_TITLE, width / 2, L.titleY);

  // Decorative gold rules under title
  const ruleW = Math.min(width * 0.28, L.qrPanel.size * 0.55);
  ctx.strokeStyle = POSTER_BRAND.gold;
  ctx.lineWidth = L.accentStroke;
  ctx.beginPath();
  ctx.moveTo(width / 2 - ruleW / 2, L.lineY);
  ctx.lineTo(width / 2 + ruleW / 2, L.lineY);
  ctx.stroke();
  ctx.strokeStyle = POSTER_BRAND.goldDim;
  ctx.beginPath();
  ctx.moveTo(width / 2 - ruleW / 3, L.lineY + L.accentStroke * 2.2);
  ctx.lineTo(width / 2 + ruleW / 3, L.lineY + L.accentStroke * 2.2);
  ctx.stroke();
}

/** High-resolution print PNG (300 DPI by default) for any physical size / aspect. */
export async function renderVisitorPosterPng(opts: {
  entryUrl: string;
  size: PosterSizeSpec;
  widthPx?: number;
  heightPx?: number;
}): Promise<Buffer> {
  ensureFonts();
  const width = opts.widthPx ?? mmToPx(opts.size.widthMm, opts.size.pngDpi);
  const height = opts.heightPx ?? mmToPx(opts.size.heightMm, opts.size.pngDpi);
  if (width * height > 90_000_000) {
    throw new Error('Requested raster is too large; reduce dimensions or DPI');
  }
  const L = computePosterLayout(width, height);

  const canvas = createCanvas(width, height);
  const ctx = canvas.getContext('2d') as unknown as DrawCtx;
  drawBrandChrome(ctx, width, height, L);

  // White rounded QR panel (quiet zone lives inside QR + panel pad)
  const panel = L.qrPanel;
  roundRect(ctx, panel.x, panel.y, panel.size, panel.size, panel.radius);
  ctx.fillStyle = POSTER_BRAND.qrPanel;
  ctx.fill();
  ctx.strokeStyle = POSTER_BRAND.goldDim;
  ctx.lineWidth = L.accentStroke;
  ctx.stroke();

  const qrBuf = await qrPngBuffer(opts.entryUrl, L.qr.size);
  const qrImg = await loadImage(qrBuf);
  ctx.drawImage(qrImg, L.qr.x, L.qr.y, L.qr.size, L.qr.size);

  const logoPath = resolveLogoPath();
  if (logoPath) {
    const logo = await loadImage(logoPath);
    const scale = Math.min(L.logo.maxW / logo.width, L.logo.maxH / logo.height);
    const lw = Math.max(1, Math.round(logo.width * scale));
    const lh = Math.max(1, Math.round(logo.height * scale));
    const lx = Math.round((width - lw) / 2);
    const ly = Math.round(L.logo.cy - lh / 2);
    // Never let logo invade the QR panel.
    const minLy = panel.y + panel.size + Math.round(L.margin * 0.25);
    ctx.drawImage(logo, lx, Math.max(ly, minLy), lw, lh);
  }

  return Buffer.from(canvas.toBuffer('image/png'));
}

/** Vector PDF at the exact physical size (mm → points). */
export async function renderVisitorPosterPdf(opts: {
  entryUrl: string;
  size: PosterSizeSpec;
}): Promise<Buffer> {
  // Embed 300 DPI branded art into a page sized to exact physical dimensions.
  const art = await renderVisitorPosterPng({
    entryUrl: opts.entryUrl,
    size: opts.size,
  });

  const widthPt = opts.size.widthMm * MM_TO_PT;
  const heightPt = opts.size.heightMm * MM_TO_PT;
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

  doc.image(art, 0, 0, { width: widthPt, height: heightPt });
  doc.end();
  return done;
}

export function posterFilename(opts: {
  buildingId: string;
  size: PosterSizeSpec;
  format: 'png' | 'pdf';
}) {
  const safe = String(opts.buildingId).replace(/[^a-zA-Z0-9_-]+/g, '_').slice(0, 48) || 'building';
  const dim =
    opts.size.id === 'CUSTOM'
      ? `custom-${Math.round(opts.size.widthMm)}x${Math.round(opts.size.heightMm)}mm`
      : opts.size.id.toLowerCase();
  return `nb-visitor-self-check-in-${safe}-${dim}.${opts.format}`;
}
