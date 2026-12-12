import fs from 'fs';
import path from 'path';
import { createCanvas, loadImage } from '@napi-rs/canvas';
import jsQR from 'jsqr';
import {
  POSTER_SIZES,
  resolvePosterSize,
  renderVisitorPosterPng,
} from '../src/modules/visitors/visitorPoster';

const media =
  'C:/Users/DELL/AppData/Local/Cursor/AgentStores/cursor_agent_stores/bc-941bcb1f-eccc-459e-9d50-2e34afa77e9c/files/media';
const sampleUrl = 'https://crm.example.com/visitor-entry/sample-hq-tower';

async function decodePosterQr(png: Buffer, expectUrl: string, label: string) {
  const img = await loadImage(png);
  const canvas = createCanvas(img.width, img.height);
  const ctx = canvas.getContext('2d');
  ctx.drawImage(img, 0, 0);
  const data = ctx.getImageData(0, 0, img.width, img.height);
  const code = jsQR(data.data as unknown as Uint8ClampedArray, data.width, data.height, {
    inversionAttempts: 'dontInvert',
  });
  if (!code) throw new Error(`QR decode failed for ${label} (${img.width}×${img.height})`);
  if (code.data !== expectUrl) {
    throw new Error(`QR payload mismatch for ${label}: got ${code.data}`);
  }
  console.log(`  ✓ scannable ${label}: ${code.data}`);
}

async function main() {
  fs.mkdirSync(media, { recursive: true });

  const a4 = POSTER_SIZES.A4;
  const portrait = await renderVisitorPosterPng({
    entryUrl: sampleUrl,
    size: a4,
    widthPx: Math.round((a4.widthMm / 25.4) * 150),
    heightPx: Math.round((a4.heightMm / 25.4) * 150),
  });
  const outPortrait = path.join(media, 'visitor-poster-v2-a4.png');
  fs.writeFileSync(outPortrait, portrait);
  console.log('wrote', outPortrait, portrait.length);

  const landscape = resolvePosterSize({ size: 'CUSTOM', width: 297, height: 210, unit: 'mm' });
  const landscapePng = await renderVisitorPosterPng({
    entryUrl: sampleUrl,
    size: landscape,
    widthPx: Math.round((297 / 25.4) * 140),
    heightPx: Math.round((210 / 25.4) * 140),
  });
  const outLandscape = path.join(media, 'visitor-poster-v2-landscape.png');
  fs.writeFileSync(outLandscape, landscapePng);
  console.log('wrote', outLandscape, landscapePng.length);

  const sticker = POSTER_SIZES.STICKER;
  const stickerPng = await renderVisitorPosterPng({
    entryUrl: sampleUrl,
    size: sticker,
    widthPx: Math.round((80 / 25.4) * 200),
    heightPx: Math.round((80 / 25.4) * 200),
  });
  const outSticker = path.join(media, 'visitor-poster-v2-sticker.png');
  fs.writeFileSync(outSticker, stickerPng);
  console.log('wrote', outSticker, stickerPng.length);

  console.log('Decoding QR from rendered posters…');
  await decodePosterQr(portrait, sampleUrl, 'A4 portrait');
  await decodePosterQr(landscapePng, sampleUrl, 'landscape 297×210');
  await decodePosterQr(stickerPng, sampleUrl, 'sticker 80×80');

  // Extra aspect-ratio scannability checks (not saved)
  const wide = resolvePosterSize({ size: 'CUSTOM', width: 12, height: 5, unit: 'inch' });
  const widePng = await renderVisitorPosterPng({
    entryUrl: sampleUrl,
    size: wide,
    widthPx: 720,
    heightPx: 300,
  });
  await decodePosterQr(widePng, sampleUrl, 'custom 12×5 in');

  const tall = resolvePosterSize({ size: 'CUSTOM', width: 60, height: 120, unit: 'mm' });
  const tallPng = await renderVisitorPosterPng({
    entryUrl: sampleUrl,
    size: tall,
    widthPx: 240,
    heightPx: 480,
  });
  await decodePosterQr(tallPng, sampleUrl, 'custom 60×120 mm');
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
