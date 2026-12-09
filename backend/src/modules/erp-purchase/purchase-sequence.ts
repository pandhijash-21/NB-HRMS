import { randomUUID } from 'crypto';
import type { Prisma } from '@prisma/client';
import { prisma } from '../../config/prisma';
import {
  formatDocumentNumber,
  resolveFinancialYear,
  type FinancialYearInfo,
} from './purchase-numbering';

async function resolveProjectPurchaseCode(projectId: string) {
  const project = await prisma.erpProject.findUnique({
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

/**
 * Peek at the next PR number without consuming a sequence.
 * Used by the New PR form so Project → Date → PR No. can show the filled value.
 */
export async function previewNextPrNumber(
  projectId: string,
  docDate: Date,
  fyStartMonth: number,
  fyStartDay: number,
): Promise<{ prNumber: string; fy: FinancialYearInfo; sequence: number; purchaseCode: string }> {
  const { purchaseCode } = await resolveProjectPurchaseCode(projectId);
  const fy = resolveFinancialYear(docDate, fyStartMonth, fyStartDay);
  const seqRow = await prisma.erpPurchaseDocSequence.findUnique({
    where: {
      projectId_fyStartYear: { projectId, fyStartYear: fy.startYear },
    },
    select: { lastSequence: true },
  });
  const sequence = (seqRow?.lastSequence ?? 0) + 1;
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
): Promise<{ prNumber: string; fy: FinancialYearInfo; sequence: number }> {
  const project = await tx.erpProject.findUnique({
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

  const fy = resolveFinancialYear(docDate, fyStartMonth, fyStartDay);
  const seqRow = await tx.erpPurchaseDocSequence.upsert({
    where: {
      projectId_fyStartYear: { projectId, fyStartYear: fy.startYear },
    },
    create: {
      id: randomUUID(),
      projectId,
      fyStartYear: fy.startYear,
      lastSequence: 1,
    },
    update: { lastSequence: { increment: 1 } },
  });

  const prNumber = formatDocumentNumber({
    projectCode: purchaseCode,
    docType: 'PR',
    sequence: seqRow.lastSequence,
    date: docDate,
    fyCode: fy.code,
  });
  return { prNumber, fy, sequence: seqRow.lastSequence };
}
