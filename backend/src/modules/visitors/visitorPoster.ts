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

/** Bundled OFL fonts (Playfair Display / Cormorant) — same files for PNG canvas + Flutter preview. */
export function resolvePosterFontPaths(): { bold?: string; semibold?: string; regular?: string; ornament?: string } {
  const roots = [
    path.resolve(process.cwd(), 'assets/fonts'),
    path.resolve(process.cwd(), 'src/assets/fonts'),
    path.resolve(__dirname, '../../../assets/fonts'),
    path.resolve(__dirname, '../../../src/assets/fonts'),
    path.resolve(__dirname, '../../assets/fonts'),
    path.resolve(__dirname, '../../src/assets/fonts'),
    path.resolve(process.cwd(), '../nb_crm_flutter/assets/fonts'),
    path.resolve(__dirname, '../../../../nb_crm_flutter/assets/fonts'),
  ];
  const pick = (name: string) => {
    for (const root of roots) {
      const p = path.join(root, name);
      try {
        if (fs.existsSync(p)) return p;
      } catch {
        /* ignore */
      }
    }
    return undefined;
  };
  return {
    bold: pick('PlayfairDisplay-Bold.ttf'),
    semibold: pick('PlayfairDisplay-SemiBold.ttf'),
    regular: pick('PlayfairDisplay-Regular.ttf'),
    ornament: pick('CormorantGaramond-SemiBold.ttf'),
  };
}

let fontsRegistered = false;
/** First successfully registered family used for the title (napi-rs does not CSS-fallback font lists). */
let titleFontFamily = 'sans-serif';
function ensureFonts() {
  if (fontsRegistered) return;
  fontsRegistered = true;
  const bundled = resolvePosterFontPaths();
  const pairs: Array<[string | undefined, string]> = [
    [bundled.semibold, 'PlayfairSemiBold'],
    [bundled.bold, 'PlayfairBold'],
    [bundled.regular, 'PlayfairRegular'],
    [bundled.ornament, 'CormorantSemiBold'],
    // Fallbacks if assets missing on a sparse checkout / broken image
    ['C:/Windows/Fonts/georgia.ttf', 'PlayfairBold'],
    ['C:/Windows/Fonts/georgiab.ttf', 'PlayfairBold'],
    ['/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf', 'PlayfairBold'],
    ['/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf', 'PlayfairBold'],
  ];
  const registered: string[] = [];
  for (const [p, name] of pairs) {
    if (!p) continue;
    try {
      if (fs.existsSync(p)) {
        GlobalFonts.registerFromPath(p, name);
        registered.push(name);
      }
    } catch {
      /* ignore */
    }
  }
  titleFontFamily =
    registered.find((n) => n === 'PlayfairSemiBold') ||
    registered.find((n) => n === 'PlayfairBold') ||
    registered.find((n) => n === 'PlayfairRegular') ||
    registered.find((n) => n === 'CormorantSemiBold') ||
    'sans-serif';
  if (!registered.length) {
    console.warn('[visitorPoster] No poster fonts registered — title may be blank in PNG output');
  }
}

type Layout = {
  margin: number;
  framePad: number;
  frame: { x: number; y: number; w: number; h: number };
  titleY: number;
  titleSize: number;
  titleTracking: number;
  lineY: number;
  qrPanel: { x: number; y: number; size: number; radius: number; pad: number };
  qr: { x: number; y: number; size: number };
  logo: { maxW: number; maxH: number; cy: number };
  cornerLen: number;
  stroke: number;
  accentStroke: number;
  short: number;
};

/** Adaptive layout for any aspect ratio — QR maximised inside a white panel. */
export function computePosterLayout(width: number, height: number): Layout {
  const short = Math.min(width, height);
  const landscape = width > height * 1.15;
  const square = Math.abs(width - height) / short < 0.08;
  const tiny = short < 520; // ~ sticker / A6-ish at preview DPI

  const margin = Math.round(short * (tiny ? 0.048 : 0.052));
  const framePad = Math.round(short * (tiny ? 0.032 : 0.036));
  const stroke = Math.max(1.25, short * 0.0038);
  const accentStroke = Math.max(0.85, short * 0.0022);
  const cornerLen = Math.round(short * (tiny ? 0.055 : 0.062));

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

  // Vertical rhythm: title / mid (QR) / logo — QR stays dominant.
  const titleBand = Math.round(innerH * (landscape ? 0.15 : square ? 0.135 : tiny ? 0.135 : 0.125));
  const logoBand = Math.round(innerH * (landscape ? 0.165 : square ? 0.15 : tiny ? 0.15 : 0.135));
  const midH = innerH - titleBand - logoBand;
  const panelPad = Math.round(short * (tiny ? 0.022 : 0.02));
  const qrMax = Math.min(innerW - panelPad * 2, midH - panelPad * 2);
  const qrSize = Math.max(56, Math.floor(qrMax * (tiny ? 0.9 : 0.93)));
  const panelSize = qrSize + panelPad * 2;
  const panelX = Math.round(innerX + (innerW - panelSize) / 2);
  const panelY = Math.round(innerY + titleBand + (midH - panelSize) / 2);
  const radius = Math.max(5, Math.round(short * 0.018));

  // Title scales with short side; tracking keeps premium letter-spaced look without overflow.
  const titleTracking = tiny ? 0.06 : 0.1;
  let titleSize = Math.round(short * (landscape ? 0.058 : square ? 0.062 : tiny ? 0.058 : 0.052));
  titleSize = Math.max(tiny ? 13 : 15, titleSize);
  const avgGlyph = 0.55 + titleTracking;
  const maxByWidth = Math.floor(innerW * 0.88 / (POSTER_TITLE.length * avgGlyph));
  titleSize = Math.min(titleSize, Math.max(12, maxByWidth));

  return {
    margin,
    framePad,
    frame,
    titleY: innerY + Math.round(titleBand * 0.46),
    titleSize,
    titleTracking,
    lineY: innerY + titleBand - Math.round(titleBand * 0.2),
    qrPanel: { x: panelX, y: panelY, size: panelSize, radius, pad: panelPad },
    qr: { x: panelX + panelPad, y: panelY + panelPad, size: qrSize },
    logo: {
      maxW: Math.round(innerW * (landscape ? 0.2 : tiny ? 0.28 : 0.24)),
      maxH: Math.round(logoBand * (tiny ? 0.62 : 0.58)),
      cy: innerY + titleBand + midH + Math.round(logoBand * 0.5),
    },
    cornerLen,
    stroke,
    accentStroke,
    short,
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
  measureText(text: string): { width: number };
  createRadialGradient(x0: number, y0: number, r0: number, x1: number, y1: number, r1: number): any;
  createLinearGradient(x0: number, y0: number, x1: number, y1: number): any;
  drawImage(image: unknown, dx: number, dy: number, dw: number, dh: number): void;
  save(): void;
  restore(): void;
  strokeStyle: string;
  fillStyle: any;
  lineWidth: number;
  lineCap: string;
  font: string;
  textAlign: string;
  textBaseline: string;
  shadowColor?: string;
  shadowBlur?: number;
  shadowOffsetX?: number;
  shadowOffsetY?: number;
  globalAlpha?: number;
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
  ctx.strokeStyle = POSTER_BRAND.goldSoft;
  ctx.lineWidth = stroke;
  ctx.lineCap = 'square';
  const corners: Array<[number, number, number, number, number, number]> = [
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

/** Letter-spaced title with metallic gold fill (Playfair). Uses a single registered family. */
function drawPremiumTitle(ctx: DrawCtx, width: number, L: Layout) {
  const fontSize = L.titleSize;
  // Single family only — @napi-rs/canvas ignores CSS comma-fallback lists.
  ctx.font = `bold ${fontSize}px ${titleFontFamily}`;
  ctx.textAlign = 'left';
  ctx.textBaseline = 'middle';

  const chars = Array.from(POSTER_TITLE);
  let widths = chars.map((ch) => (ch === ' ' ? fontSize * 0.28 : ctx.measureText(ch).width));
  // If the font failed to bind, measureText can return 0 — force a readable advance.
  if (widths.every((w, i) => chars[i] === ' ' || w < 1)) {
    widths = chars.map((ch) => (ch === ' ' ? fontSize * 0.28 : fontSize * 0.62));
  }
  const gap = fontSize * L.titleTracking;
  const total = widths.reduce((a, b) => a + b, 0) + gap * Math.max(0, chars.length - 1);
  let x = width / 2 - total / 2;

  const grad = ctx.createLinearGradient(0, L.titleY - fontSize * 0.55, 0, L.titleY + fontSize * 0.55);
  grad.addColorStop(0, '#E8D5A8');
  grad.addColorStop(0.45, POSTER_BRAND.goldSoft);
  grad.addColorStop(0.75, POSTER_BRAND.gold);
  grad.addColorStop(1, POSTER_BRAND.goldDim);

  // Soft gold glow + solid fill first (guarantees visible glyphs even if gradient fill is flaky),
  // then overpaint with the metallic gradient.
  ctx.save();
  ctx.shadowColor = 'rgba(196,164,106,0.35)';
  ctx.shadowBlur = Math.max(2, fontSize * 0.12);
  ctx.shadowOffsetX = 0;
  ctx.shadowOffsetY = 0;
  ctx.fillStyle = POSTER_BRAND.goldSoft;
  let solidX = x;
  for (let i = 0; i < chars.length; i++) {
    ctx.fillText(chars[i], solidX, L.titleY);
    solidX += widths[i] + gap;
  }
  ctx.shadowBlur = 0;
  ctx.fillStyle = grad;
  for (let i = 0; i < chars.length; i++) {
    ctx.fillText(chars[i], x, L.titleY);
    x += widths[i] + gap;
  }
  ctx.restore();
}

function drawOrnamentDivider(ctx: DrawCtx, cx: number, y: number, halfWidth: number, stroke: number) {
  const diamond = Math.max(2.5, stroke * 2.2);
  ctx.strokeStyle = POSTER_BRAND.gold;
  ctx.fillStyle = POSTER_BRAND.goldSoft;
  ctx.lineWidth = stroke;
  ctx.lineCap = 'butt';

  // Twin hairlines with a diamond centre
  ctx.beginPath();
  ctx.moveTo(cx - halfWidth, y);
  ctx.lineTo(cx - diamond * 1.8, y);
  ctx.moveTo(cx + diamond * 1.8, y);
  ctx.lineTo(cx + halfWidth, y);
  ctx.stroke();

  ctx.beginPath();
  ctx.moveTo(cx, y - diamond);
  ctx.lineTo(cx + diamond, y);
  ctx.lineTo(cx, y + diamond);
  ctx.lineTo(cx - diamond, y);
  ctx.closePath();
  ctx.fill();

  // Finer secondary rule
  ctx.strokeStyle = POSTER_BRAND.goldDim;
  ctx.lineWidth = Math.max(0.6, stroke * 0.55);
  ctx.beginPath();
  ctx.moveTo(cx - halfWidth * 0.62, y + stroke * 2.4);
  ctx.lineTo(cx + halfWidth * 0.62, y + stroke * 2.4);
  ctx.stroke();
}

function drawBrandChrome(ctx: DrawCtx, width: number, height: number, L: Layout) {
  ctx.fillStyle = POSTER_BRAND.charcoalDeep;
  ctx.fillRect(0, 0, width, height);

  // Layered charcoal + warm centre glow
  const base = ctx.createRadialGradient(
    width / 2,
    height * 0.4,
    L.short * 0.08,
    width / 2,
    height * 0.48,
    Math.max(width, height) * 0.7,
  );
  base.addColorStop(0, POSTER_BRAND.charcoal);
  base.addColorStop(0.55, '#17171A');
  base.addColorStop(1, POSTER_BRAND.charcoalDeep);
  ctx.fillStyle = base;
  ctx.fillRect(0, 0, width, height);

  const sheen = ctx.createLinearGradient(0, 0, width, height);
  sheen.addColorStop(0, 'rgba(212,188,136,0.045)');
  sheen.addColorStop(0.5, 'rgba(255,255,255,0.02)');
  sheen.addColorStop(1, 'rgba(0,0,0,0.28)');
  ctx.fillStyle = sheen;
  ctx.fillRect(0, 0, width, height);

  // Outer gold frame (slightly metallic: double stroke)
  ctx.strokeStyle = POSTER_BRAND.goldDim;
  ctx.lineWidth = L.stroke * 1.15;
  ctx.strokeRect(
    L.frame.x + L.stroke * 0.2,
    L.frame.y + L.stroke * 0.2,
    L.frame.w - L.stroke * 0.4,
    L.frame.h - L.stroke * 0.4,
  );
  ctx.strokeStyle = POSTER_BRAND.goldSoft;
  ctx.lineWidth = L.stroke * 0.55;
  ctx.strokeRect(
    L.frame.x + L.stroke * 1.15,
    L.frame.y + L.stroke * 1.15,
    L.frame.w - L.stroke * 2.3,
    L.frame.h - L.stroke * 2.3,
  );

  // Inner hairline frame
  const inset = L.framePad * 0.55;
  ctx.strokeStyle = 'rgba(196,164,106,0.55)';
  ctx.lineWidth = L.accentStroke;
  ctx.strokeRect(L.frame.x + inset, L.frame.y + inset, L.frame.w - inset * 2, L.frame.h - inset * 2);

  drawCornerAccents(ctx, L.frame, L.cornerLen, L.stroke * 1.15);
  drawPremiumTitle(ctx, width, L);
  drawOrnamentDivider(
    ctx,
    width / 2,
    L.lineY,
    Math.min(width * 0.22, L.qrPanel.size * 0.42),
    L.accentStroke,
  );
}

function drawQrPanel(ctx: DrawCtx, L: Layout, qrImg: unknown) {
  const panel = L.qrPanel;
  // Soft drop shadow under the white plate
  ctx.save();
  ctx.shadowColor = 'rgba(0,0,0,0.45)';
  ctx.shadowBlur = Math.max(6, L.short * 0.035);
  ctx.shadowOffsetX = 0;
  ctx.shadowOffsetY = Math.max(2, L.short * 0.01);
  roundRect(ctx, panel.x, panel.y, panel.size, panel.size, panel.radius);
  ctx.fillStyle = POSTER_BRAND.qrPanel;
  ctx.fill();
  ctx.restore();

  // Inner border (quiet gold) + crisp white plate
  roundRect(ctx, panel.x, panel.y, panel.size, panel.size, panel.radius);
  ctx.fillStyle = POSTER_BRAND.qrPanel;
  ctx.fill();
  ctx.strokeStyle = 'rgba(196,164,106,0.55)';
  ctx.lineWidth = L.accentStroke;
  ctx.stroke();

  const inset = Math.max(1.5, L.accentStroke * 1.6);
  roundRect(
    ctx,
    panel.x + inset,
    panel.y + inset,
    panel.size - inset * 2,
    panel.size - inset * 2,
    Math.max(3, panel.radius - inset),
  );
  ctx.strokeStyle = 'rgba(26,26,28,0.08)';
  ctx.lineWidth = Math.max(0.8, L.accentStroke * 0.7);
  ctx.stroke();

  ctx.drawImage(qrImg, L.qr.x, L.qr.y, L.qr.size, L.qr.size);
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

  const qrBuf = await qrPngBuffer(opts.entryUrl, L.qr.size);
  const qrImg = await loadImage(qrBuf);
  drawQrPanel(ctx, L, qrImg);

  const logoPath = resolveLogoPath();
  if (logoPath) {
    const logo = await loadImage(logoPath);
    const scale = Math.min(L.logo.maxW / logo.width, L.logo.maxH / logo.height);
    const lw = Math.max(1, Math.round(logo.width * scale));
    const lh = Math.max(1, Math.round(logo.height * scale));
    const lx = Math.round((width - lw) / 2);
    const ly = Math.round(L.logo.cy - lh / 2);
    const minLy = L.qrPanel.y + L.qrPanel.size + Math.round(L.margin * 0.3);
    ctx.drawImage(logo, lx, Math.max(ly, minLy), lw, lh);
  }

  return Buffer.from(canvas.toBuffer('image/png'));
}

/** PDF at exact physical size — embeds the 300 DPI PNG so fonts/art match the raster exactly. */
export async function renderVisitorPosterPdf(opts: {
  entryUrl: string;
  size: PosterSizeSpec;
}): Promise<Buffer> {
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
      Subject: 'Building-specific lifetime entry poster (Playfair Display)',
    },
  });

  // Register bundled fonts into the PDF file (available for future vector overlays; art is raster-identical).
  const fonts = resolvePosterFontPaths();
  try {
    if (fonts.bold) doc.registerFont('PlayfairBold', fonts.bold);
    if (fonts.semibold) doc.registerFont('PlayfairSemiBold', fonts.semibold);
    if (fonts.regular) doc.registerFont('PlayfairRegular', fonts.regular);
    if (fonts.ornament) doc.registerFont('CormorantSemiBold', fonts.ornament);
  } catch {
    /* ignore register failures — PNG already embeds glyphs */
  }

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
