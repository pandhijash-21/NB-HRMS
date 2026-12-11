import { randomUUID } from 'crypto';
import type { Prisma } from '@prisma/client';
import { prisma } from '../../config/prisma';
import {
  formatDocumentNumber,
  resolveFinancialYear,
  type FinancialYearInfo,
} from './purchase-numbering';

async function resolveProjectPurchaseCode(
  projectId: string,
  db: Prisma.TransactionClient | typeof prisma = prisma,
) {
  const project = await db.erpProject.findUnique({
    where: { id: projectId },
    select: { id: true, name: true, purchaseCode: true, docSequenceStart: true },
  });
  if (!project) throw new Error('Project not found');
  const purchaseCode = String(project.purchaseCode || '')
    .trim()
    .toUpperCase();
  if (!purchaseCode) {
    throw new Error(
      `Set Purchase Code on project "${project.name}" (e.g. NBLT) before creating PR/PO numbers`,
    );
  }
  return { project, purchaseCode };
}

/** Prefer project-level start; fall back to global settings default. */
function resolveSequenceStart(
  projectStart: number | null | undefined,
  globalFallback: number | null | undefined,
): number {
  if (projectStart != null && Number.isFinite(Number(projectStart)) && Number(projectStart) >= 1) {
    return normalizeStart(projectStart);
  }
  return normalizeStart(globalFallback);
}

function normalizeStart(startFrom?: number | null): number {
  const n = Math.floor(Number(startFrom ?? 1));
  return Number.isFinite(n) && n >= 1 ? n : 1;
}

function escapeRegExp(s: string): string {
  return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

/**
 * Pull #### from ProjCode/PR|PO/####/MM-YYYY-YY for the given purchase code + FY.
 * Shared across PR and PO so a direct PO #### blocks that number for the next PR.
 */
export function extractSharedDocSequence(
  docNumber: string,
  purchaseCode: string,
  fyCode: string,
): number | null {
  const code = String(purchaseCode || '')
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, '');
  const fy = String(fyCode || '').trim();
  if (!code || !fy) return null;
  const re = new RegExp(
    `^${escapeRegExp(code)}/(?:PR|PO)/(\\d{4})/\\d{2}-${escapeRegExp(fy)}$`,
    'i',
  );
  const m = String(docNumber || '').trim().match(re);
  if (!m) return null;
  const n = parseInt(m[1], 10);
  return Number.isFinite(n) && n >= 1 ? n : null;
}

/** Highest #### already used by PR or PO for this project + FY (from live docs). */
async function maxUsedSharedSequence(
  db: Prisma.TransactionClient | typeof prisma,
  projectId: string,
  purchaseCode: string,
  fyCode: string,
): Promise<number> {
  const [prs, pos] = await Promise.all([
    db.erpPurchaseRequest.findMany({
      where: { projectId },
      select: { prNumber: true },
    }),
    db.erpPurchaseOrder.findMany({
      where: { projectId },
      select: { poNumber: true },
    }),
  ]);

  let maxSeq = 0;
  for (const row of prs) {
    const n = extractSharedDocSequence(row.prNumber, purchaseCode, fyCode);
    if (n != null && n > maxSeq) maxSeq = n;
  }
  for (const row of pos) {
    const n = extractSharedDocSequence(row.poNumber, purchaseCode, fyCode);
    if (n != null && n > maxSeq) maxSeq = n;
  }
  return maxSeq;
}

async function peekNextSequence(
  db: Prisma.TransactionClient | typeof prisma,
  projectId: string,
  purchaseCode: string,
  fy: FinancialYearInfo,
  sequenceStart: number,
): Promise<{ sequence: number; lastSequence: number | null; seqRowId: string | null }> {
  const startFrom = normalizeStart(sequenceStart);
  const seqRow = await db.erpPurchaseDocSequence.findUnique({
    where: {
      projectId_fyStartYear: { projectId, fyStartYear: fy.startYear },
    },
    select: { id: true, lastSequence: true },
  });
  const used = await maxUsedSharedSequence(db, projectId, purchaseCode, fy.code);
  const fromTable = seqRow?.lastSequence ?? 0;
  // Integrity: never reuse a #### already taken by PR or PO (e.g. direct PO without PR workflow).
  const sequence = Math.max(startFrom, fromTable + 1, used + 1);
  return {
    sequence,
    lastSequence: seqRow?.lastSequence ?? null,
    seqRowId: seqRow?.id ?? null,
  };
}

/**
 * Peek at the next shared PR/PO sequence without consuming it.
 * Used by New PR and Direct PO forms.
 */
export async function previewNextPrNumber(
  projectId: string,
  docDate: Date,
  fyStartMonth: number,
  fyStartDay: number,
  /** Global default used only when the project has no start set. */
  sequenceStartFallback = 1,
): Promise<{
  prNumber: string;
  poNumber: string;
  fy: FinancialYearInfo;
  sequence: number;
  purchaseCode: string;
  sequenceStart: number;
}> {
  const { project, purchaseCode } = await resolveProjectPurchaseCode(projectId);
  const sequenceStart = resolveSequenceStart(project.docSequenceStart, sequenceStartFallback);
  const fy = resolveFinancialYear(docDate, fyStartMonth, fyStartDay);
  const { sequence } = await peekNextSequence(
    prisma,
    projectId,
    purchaseCode,
    fy,
    sequenceStart,
  );
  const prNumber = formatDocumentNumber({
    projectCode: purchaseCode,
    docType: 'PR',
    sequence,
    date: docDate,
    fyCode: fy.code,
  });
  const poNumber = formatDocumentNumber({
    projectCode: purchaseCode,
    docType: 'PO',
    sequence,
    date: docDate,
    fyCode: fy.code,
  });
  return { prNumber, poNumber, fy, sequence, purchaseCode, sequenceStart };
}

/**
 * Allocate next shared PR/PO sequence for a project within the active financial year.
 * Direct PO and New PR both call this — one #### pool, no gaps/collisions.
 */
export async function allocateNextPrNumber(
  tx: Prisma.TransactionClient,
  projectId: string,
  docDate: Date,
  fyStartMonth: number,
  fyStartDay: number,
  /** Global default used only when the project has no start set. */
  sequenceStartFallback = 1,
): Promise<{ prNumber: string; poNumber: string; fy: FinancialYearInfo; sequence: number }> {
  const { project, purchaseCode } = await resolveProjectPurchaseCode(projectId, tx);
  const sequenceStart = resolveSequenceStart(project.docSequenceStart, sequenceStartFallback);
  const fy = resolveFinancialYear(docDate, fyStartMonth, fyStartDay);
  const peeked = await peekNextSequence(tx, projectId, purchaseCode, fy, sequenceStart);
  const sequence = peeked.sequence;

  if (!peeked.seqRowId) {
    await tx.erpPurchaseDocSequence.create({
      data: {
        id: randomUUID(),
        projectId,
        fyStartYear: fy.startYear,
        lastSequence: sequence,
      },
    });
  } else {
    await tx.erpPurchaseDocSequence.update({
      where: { id: peeked.seqRowId },
      data: { lastSequence: sequence },
    });
  }

  const prNumber = formatDocumentNumber({
    projectCode: purchaseCode,
    docType: 'PR',
    sequence,
    date: docDate,
    fyCode: fy.code,
  });
  const poNumber = formatDocumentNumber({
    projectCode: purchaseCode,
    docType: 'PO',
    sequence,
    date: docDate,
    fyCode: fy.code,
  });
  return { prNumber, poNumber, fy, sequence };
}
