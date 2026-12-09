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
    select: { id: true, name: true, purchaseCode: true },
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

function normalizeStart(startFrom?: number | null): number {
  const n = Math.floor(Number(startFrom ?? 1));
  return Number.isFinite(n) && n >= 1 ? n : 1;
}

/**
 * Peek at the next PR number without consuming a sequence.
 * Used by the New PR form so Project → Date → PR No. can show the filled value.
 */
export async function previewNextPrNumber(
  projectId: string,
  docDate: Date,
  fyStartMonth: number,
  fyStartDay: number,
  sequenceStart = 1,
): Promise<{ prNumber: string; fy: FinancialYearInfo; sequence: number; purchaseCode: string }> {
  const { purchaseCode } = await resolveProjectPurchaseCode(projectId);
  const fy = resolveFinancialYear(docDate, fyStartMonth, fyStartDay);
  const startFrom = normalizeStart(sequenceStart);
  const seqRow = await prisma.erpPurchaseDocSequence.findUnique({
    where: {
      projectId_fyStartYear: { projectId, fyStartYear: fy.startYear },
    },
    select: { lastSequence: true },
  });
  const sequence = seqRow ? seqRow.lastSequence + 1 : startFrom;
  const prNumber = formatDocumentNumber({
    projectCode: purchaseCode,
    docType: 'PR',
    sequence,
    date: docDate,
    fyCode: fy.code,
  });
  return { prNumber, fy, sequence, purchaseCode };
}

/** Allocate next PR number for a project within the active financial year. */
export async function allocateNextPrNumber(
  tx: Prisma.TransactionClient,
  projectId: string,
  docDate: Date,
  fyStartMonth: number,
  fyStartDay: number,
  sequenceStart = 1,
): Promise<{ prNumber: string; fy: FinancialYearInfo; sequence: number }> {
  const { purchaseCode } = await resolveProjectPurchaseCode(projectId, tx);
  const fy = resolveFinancialYear(docDate, fyStartMonth, fyStartDay);
  const startFrom = normalizeStart(sequenceStart);

  const existing = await tx.erpPurchaseDocSequence.findUnique({
    where: {
      projectId_fyStartYear: { projectId, fyStartYear: fy.startYear },
    },
  });

  let sequence: number;
  if (!existing) {
    // First doc this project+FY — start from configured number (default 1 → 0001 on renewal).
    await tx.erpPurchaseDocSequence.create({
      data: {
        id: randomUUID(),
        projectId,
        fyStartYear: fy.startYear,
        lastSequence: startFrom,
      },
    });
    sequence = startFrom;
  } else {
    const updated = await tx.erpPurchaseDocSequence.update({
      where: { id: existing.id },
      data: { lastSequence: { increment: 1 } },
    });
    sequence = updated.lastSequence;
  }

  const prNumber = formatDocumentNumber({
    projectCode: purchaseCode,
    docType: 'PR',
    sequence,
    date: docDate,
    fyCode: fy.code,
  });
  return { prNumber, fy, sequence };
}
