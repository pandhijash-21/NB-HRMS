import fs from 'fs';
import path from 'path';
import { createCanvas, loadImage } from '@napi-rs/canvas';
import { renderVisitorPosterPng, POSTER_SIZES } from '../src/modules/visitors/visitorPoster';

const media =
  'C:/Users/DELL/AppData/Local/Cursor/AgentStores/cursor_agent_stores/bc-941bcb1f-eccc-459e-9d50-2e34afa77e9c/files/media';
const sampleUrl = 'https://crm.example.com/visitor-entry/sample-hq-tower';

async function main() {
  fs.mkdirSync(media, { recursive: true });

  const a4 = POSTER_SIZES.A4;
  const preview = await renderVisitorPosterPng({
    entryUrl: sampleUrl,
    size: a4,
    widthPx: Math.round((a4.widthMm / 25.4) * 150),
    heightPx: Math.round((a4.heightMm / 25.4) * 150),
  });
  const out1 = path.join(media, 'visitor-poster-preview.png');
  fs.writeFileSync(out1, preview);
  console.log('wrote', out1, preview.length, 'bytes');

  const a4Art = await renderVisitorPosterPng({
    entryUrl: sampleUrl,
    size: a4,
    widthPx: 420,
    heightPx: 594,
  });
  const stickerArt = await renderVisitorPosterPng({
    entryUrl: sampleUrl,
    size: POSTER_SIZES.STICKER,
    widthPx: 420,
    heightPx: 420,
  });
  const left = await loadImage(a4Art);
  const right = await loadImage(stickerArt);
  const pad = 36;
  const labelH = 48;
  const gap = 48;
  const W = pad * 2 + left.width + gap + right.width;
  const H = pad * 2 + labelH + Math.max(left.height, right.height) + 28;
  const canvas = createCanvas(W, H);
  const ctx = canvas.getContext('2d');
  ctx.fillStyle = '#E8E4DC';
  ctx.fillRect(0, 0, W, H);
  ctx.fillStyle = '#1C1917';
  ctx.font = 'bold 22px Arial';
  ctx.textAlign = 'center';
  const leftX = pad;
  const rightX = pad + left.width + gap;
  const artY = pad + labelH;
  ctx.fillText('A4 poster', leftX + left.width / 2, pad + 28);
  ctx.fillText('Sticker (80×80 mm)', rightX + right.width / 2, pad + 28);
  ctx.fillStyle = 'rgba(0,0,0,0.12)';
  ctx.fillRect(leftX + 6, artY + 6, left.width, left.height);
  ctx.fillRect(rightX + 6, artY + 6, right.width, right.height);
  ctx.drawImage(left, leftX, artY);
  ctx.drawImage(right, rightX, artY);
  const out2 = path.join(media, 'visitor-poster-preview-sizes.png');
  const buf2 = Buffer.from(canvas.toBuffer('image/png'));
  fs.writeFileSync(out2, buf2);
  console.log('wrote', out2, buf2.length, 'bytes');
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
