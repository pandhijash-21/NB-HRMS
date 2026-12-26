import { Prisma, ErpPurchaseRequestStatus } from '@prisma/client';
import { prisma } from '../../config/prisma';
import { randomUUID } from 'crypto';
import {
  DEFAULT_PO_TERMS,
  parseTerms,
  buildComparisonSheetPdf,
  buildComparisonSheetXlsx,
  buildPurchaseOrderPdf,
  buildPurchaseOrderXlsx,
  type PoExportInput,
} from './purchase.export';
import { quotationService } from './quotation.service';
import { emitErpUpdate } from '../collaboration/socket';
import { formatDisplayDate, resolveFinancialYear } from './purchase-numbering';
import { allocateNextPrNumber } from './purchase-sequence';
import {
  normalizeControlCode,
  sealPurchaseOrder,
  verifyPurchaseOrderSeal,
} from './purchase-doc-seal';
import { computePoCommercialTotals } from './purchase.export';
import { uploadService } from '../personal-education/upload.service';

const str = (v: unknown) => {
  if (v == null) return null;
  const s = String(v).trim();
  return s.length ? s : null;
};

const num = (v: unknown) => {
  if (v == null || v === '') return null;
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
};

const dateOnly = (v: unknown) => {
  if (v == null || v === '') return null;
  const d = new Date(String(v));
  return Number.isNaN(d.getTime()) ? null : d;
};

function mimeFromPoFileName(fileName: string, fallback?: string | null) {
  const lower = String(fileName || '').toLowerCase();
  if (lower.endsWith('.pdf')) return 'application/pdf';
  if (lower.endsWith('.xlsx')) {
    return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  }
  if (lower.endsWith('.xls')) return 'application/vnd.ms-excel';
  const fb = String(fallback ?? '').trim();
  return fb || 'application/octet-stream';
}

function looksLikeStoredPoFile(buffer: Buffer, fileName: string) {
  if (!buffer || buffer.length < 4) return false;
  const start = buffer.subarray(0, 64).toString('utf8').trim().toLowerCase();
  if (start.startsWith('<!doctype') || start.startsWith('<html') || start.startsWith('{')) {
    return false;
  }
  const lower = String(fileName || '').toLowerCase();
  if (lower.endsWith('.pdf')) return buffer.subarray(0, 4).toString() === '%PDF';
  if (lower.endsWith('.xlsx')) return buffer[0] === 0x50 && buffer[1] === 0x4b;
  if (lower.endsWith('.xls')) return buffer[0] === 0xd0 && buffer[1] === 0xcf;
  return true;
}

const SETTINGS_KEY = 'DEFAULT';

function settingsFyMeta(
  fyStartMonth: number,
  fyStartDay: number,
  docSequenceStart = 1,
  now = new Date(),
) {
  const fy = resolveFinancialYear(now, fyStartMonth, fyStartDay);
  const startFrom = Math.max(1, Math.floor(docSequenceStart || 1));
  return {
    fyStartMonth,
    fyStartDay,
    docSequenceStart: startFrom,
    financialYear: fy.label,
    financialYearCode: fy.code,
    /** Current FY document-number reset date — e.g. 01 Apr 2026 */
    documentNumberResetDate: formatDisplayDate(fy.startDate),
    nextDocumentNumberResetDate: formatDisplayDate(fy.nextResetDate),
    financialYearStart: fy.startDate.toISOString().slice(0, 10),
    financialYearEnd: fy.endDate.toISOString().slice(0, 10),
  };
}

const prInclude = {
  project: { select: { id: true, name: true, projectNo: true } },
  activity: { select: { id: true, name: true } },
  vendor: { select: { id: true, name: true, contractorTypeCode: true } },
  store: {
    select: {
      id: true,
      name: true,
      location: true,
      propertyId: true,
      property: { select: { id: true, name: true } },
    },
  },
  requestedBy: {
    select: {
      id: true,
      generalInfo: { select: { fullName: true, employeeCode: true } },
    },
  },
  approver: {
    select: {
      id: true,
      generalInfo: { select: { fullName: true, employeeCode: true } },
    },
  },
  lines: {
    orderBy: { sortOrder: 'asc' as const },
    include: {
      material: {
        select: {
          id: true,
          name: true,
          qtyOnHand: true,
          itemCode: true,
          unitCode: true,
        },
      },
    },
  },
} satisfies Prisma.ErpPurchaseRequestInclude;

function mapEmployeeName(e: {
  id: number;
  generalInfo: { fullName: string; employeeCode: string | null } | null;
} | null) {
  if (!e) return null;
  return {
    id: e.id,
    employeeCode: e.generalInfo?.employeeCode,
    name: e.generalInfo?.fullName ?? e.generalInfo?.employeeCode ?? String(e.id),
  };
}

function serializePr(
  row: Prisma.ErpPurchaseRequestGetPayload<{ include: typeof prInclude }>,
  stock?: Map<string, { qtyTotal: number; qtyUsed: number; qtyAvailable: number }>,
) {
  return {
    ...row,
    requestedBy: mapEmployeeName(row.requestedBy),
    approver: mapEmployeeName(row.approver),
    lines: row.lines.map((l) => {
      const matId = l.materialId;
      const stockRow = matId && stock ? stock.get(matId) : undefined;
      const qtyOnHand = l.material ? Number(l.material.qtyOnHand) : null;
      return {
        ...l,
        qty: Number(l.qty),
        qtyOnHand,
        qtyAvailable: stockRow?.qtyAvailable ?? qtyOnHand,
        qtyTotal: stockRow?.qtyTotal ?? qtyOnHand,
        qtyUsed: stockRow?.qtyUsed ?? null,
        materialName: l.material?.name ?? l.itemName,
      };
    }),
  };
}

async function materialStockMap(): Promise<
  Map<string, { qtyTotal: number; qtyUsed: number; qtyAvailable: number }>
> {
  const [materials, uses] = await Promise.all([
    prisma.erpMaterial.findMany({
      where: { isActive: true },
      select: { id: true, qtyOnHand: true },
    }),
    prisma.erpMaterialProjectUse.groupBy({
      by: ['materialId'],
      _sum: { qtyUsed: true },
    }),
  ]);
  const usedById = new Map(
    uses.map((u) => [u.materialId, Number(u._sum.qtyUsed ?? 0)]),
  );
  const map = new Map<string, { qtyTotal: number; qtyUsed: number; qtyAvailable: number }>();
  for (const m of materials) {
    const total = Number(m.qtyOnHand);
    const used = usedById.get(m.id) ?? 0;
    map.set(m.id, {
      qtyTotal: total,
      qtyUsed: used,
      qtyAvailable: Math.max(0, total - used),
    });
  }
  return map;
}

/** Days until need-by (0 = today). Negative if overdue. */
function daysUntilNeedBy(needBy: Date): number {
  const today = new Date();
  const t0 = Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate());
  const t1 = Date.UTC(needBy.getUTCFullYear(), needBy.getUTCMonth(), needBy.getUTCDate());
  return Math.floor((t1 - t0) / (24 * 60 * 60 * 1000));
}

function autoPriorityCode(
  needBy: Date | null,
  highWithin: number,
  medWithin: number,
): string | null {
  if (!needBy) return null;
  const days = daysUntilNeedBy(needBy);
  if (days <= highWithin) return 'HIGH';
  if (days <= medWithin) return 'MEDIUM';
  return 'LOW';
}

export const purchaseService = {
  /** Active employees with phone for PO store-contact picker. */
  async listEmployeesForStoreContact() {
    const rows = await prisma.employee.findMany({
      where: {
        status: 'ACTIVE',
        generalInfo: { isNot: null },
      },
      select: {
        id: true,
        generalInfo: { select: { fullName: true, employeeCode: true } },
        addresses: {
          select: { addressType: true, mobileNo: true, phoneNo: true },
        },
      },
    });
    return rows
      .map((e) => {
        const local = e.addresses.find((a) => a.addressType === 'LOCAL');
        const any = e.addresses[0];
        const phone =
          str(local?.mobileNo) ||
          str(local?.phoneNo) ||
          str(any?.mobileNo) ||
          str(any?.phoneNo) ||
          null;
        const name = str(e.generalInfo?.fullName);
        if (!name) return null;
        return {
          id: e.id,
          fullName: name,
          employeeCode: e.generalInfo?.employeeCode ?? null,
          phone,
          displayLabel: [name, e.generalInfo?.employeeCode, phone].filter(Boolean).join(' · '),
        };
      })
      .filter(Boolean)
      .sort((a, b) =>
        String(a!.fullName).localeCompare(String(b!.fullName), undefined, {
          sensitivity: 'base',
        }),
      );
  },

  async getSettings() {
    const settingsInclude = {
      defaultApprover: {
        select: {
          id: true,
          generalInfo: { select: { fullName: true, employeeCode: true } },
        },
      },
      csApprover: {
        select: {
          id: true,
          generalInfo: { select: { fullName: true, employeeCode: true } },
        },
      },
    } as const;
    let row = await prisma.erpPurchaseSettings.findUnique({
      where: { key: SETTINGS_KEY },
      include: settingsInclude,
    });
    if (!row) {
      row = await prisma.erpPurchaseSettings.create({
        data: { id: randomUUID(), key: SETTINGS_KEY },
        include: settingsInclude,
      });
    }
    const fyStartMonth = row.fyStartMonth ?? 4;
    const fyStartDay = row.fyStartDay ?? 1;
    const docSequenceStart = row.docSequenceStart ?? 1;
    return {
      id: row.id,
      key: row.key,
      defaultApproverEmployeeId: row.defaultApproverEmployeeId,
      defaultApprover: mapEmployeeName(row.defaultApprover),
      csApproverEmployeeId: row.csApproverEmployeeId,
      csApprover: mapEmployeeName(row.csApprover),
      defaultPoTerms: parseTerms(row.defaultPoTerms),
      priorityHighWithinDays: row.priorityHighWithinDays ?? 3,
      priorityMedWithinDays: row.priorityMedWithinDays ?? 7,
      vendorPortalEnabled: row.vendorPortalEnabled ?? false,
      vendorPortalAutoEmail: row.vendorPortalAutoEmail ?? false,
      ...settingsFyMeta(fyStartMonth, fyStartDay, docSequenceStart),
    };
  },

  async updateSettings(body: Record<string, unknown>) {
    const data: Prisma.ErpPurchaseSettingsUpdateInput = {};
    if ('defaultApproverEmployeeId' in body) {
      const approverId = num(body.defaultApproverEmployeeId);
      if (approverId != null) {
        await prisma.employee.findUniqueOrThrow({ where: { id: approverId } });
      }
      data.defaultApprover =
        approverId == null ? { disconnect: true } : { connect: { id: approverId } };
    }
    if ('csApproverEmployeeId' in body) {
      const csId = num(body.csApproverEmployeeId);
      if (csId != null) {
        await prisma.employee.findUniqueOrThrow({ where: { id: csId } });
      }
      data.csApprover = csId == null ? { disconnect: true } : { connect: { id: csId } };
    }
    if ('defaultPoTerms' in body) {
      const terms = parseTerms(body.defaultPoTerms);
      data.defaultPoTerms = terms.length ? terms : DEFAULT_PO_TERMS;
    }
    if ('priorityHighWithinDays' in body) {
      const n = num(body.priorityHighWithinDays);
      if (n == null || n < 0 || n > 365) throw new Error('priorityHighWithinDays must be 0–365');
      data.priorityHighWithinDays = Math.floor(n);
    }
    if ('priorityMedWithinDays' in body) {
      const n = num(body.priorityMedWithinDays);
      if (n == null || n < 0 || n > 365) throw new Error('priorityMedWithinDays must be 0–365');
      data.priorityMedWithinDays = Math.floor(n);
    }
    if ('vendorPortalEnabled' in body) {
      data.vendorPortalEnabled = Boolean(body.vendorPortalEnabled);
    }
    if ('vendorPortalAutoEmail' in body) {
      data.vendorPortalAutoEmail = Boolean(body.vendorPortalAutoEmail);
    }
    if ('fyStartMonth' in body) {
      const n = num(body.fyStartMonth);
      if (n == null || n < 1 || n > 12) throw new Error('fyStartMonth must be 1–12');
      data.fyStartMonth = Math.floor(n);
    }
    if ('fyStartDay' in body) {
      const n = num(body.fyStartDay);
      if (n == null || n < 1 || n > 28) throw new Error('fyStartDay must be 1–28');
      data.fyStartDay = Math.floor(n);
    }
    if ('docSequenceStart' in body) {
      const n = num(body.docSequenceStart);
      if (n == null || n < 1 || n > 9999) throw new Error('PR/PO start number must be 1–9999');
      data.docSequenceStart = Math.floor(n);
    }
    await this.getSettings();
    const row = await prisma.erpPurchaseSettings.update({
      where: { key: SETTINGS_KEY },
      data,
      include: {
        defaultApprover: {
          select: {
            id: true,
            generalInfo: { select: { fullName: true, employeeCode: true } },
          },
        },
        csApprover: {
          select: {
            id: true,
            generalInfo: { select: { fullName: true, employeeCode: true } },
          },
        },
      },
    });
    const fyStartMonth = row.fyStartMonth ?? 4;
    const fyStartDay = row.fyStartDay ?? 1;
    const docSequenceStart = row.docSequenceStart ?? 1;
    return {
      id: row.id,
      key: row.key,
      defaultApproverEmployeeId: row.defaultApproverEmployeeId,
      defaultApprover: mapEmployeeName(row.defaultApprover),
      csApproverEmployeeId: row.csApproverEmployeeId,
      csApprover: mapEmployeeName(row.csApprover),
      defaultPoTerms: parseTerms(row.defaultPoTerms),
      priorityHighWithinDays: row.priorityHighWithinDays ?? 3,
      priorityMedWithinDays: row.priorityMedWithinDays ?? 7,
      vendorPortalEnabled: row.vendorPortalEnabled ?? false,
      vendorPortalAutoEmail: row.vendorPortalAutoEmail ?? false,
      ...settingsFyMeta(fyStartMonth, fyStartDay, docSequenceStart),
    };
  },

  /** Active projects with their own PR/PO sequence start (for purchase config UI). */
  async listProjectSequenceStarts() {
    const rows = await prisma.erpProject.findMany({
      where: { isActive: true },
      orderBy: [{ name: 'asc' }],
      select: {
        id: true,
        name: true,
        purchaseCode: true,
        projectNo: true,
        docSequenceStart: true,
      },
    });
    return rows.map((r) => ({
      id: r.id,
      name: r.name,
      purchaseCode: r.purchaseCode,
      projectNo: r.projectNo,
      docSequenceStart: r.docSequenceStart ?? 1,
    }));
  },

  /**
   * Verify a printed PO "Doc control" code against the live system PO.
   * Missing / unknown PO number ⇒ not authentic (cannot be a system-generated doc).
   */
  async verifyPoDocSeal(body: Record<string, unknown>) {
    const controlCode = str(body.controlCode) || str(body.docControl) || '';
    if (!controlCode) throw new Error('Doc control code is required');

    const poNumber = str(body.poNumber) || str(body.docNumber) || '';
    if (!poNumber) throw new Error('PO number is required');

    const normalizedCode = normalizeControlCode(controlCode);

    const po = await prisma.erpPurchaseOrder.findFirst({
      where: { poNumber: { equals: poNumber, mode: 'insensitive' } },
      include: {
        quotation: true,
        items: true,
        vendor: { select: { name: true } },
      },
    });

    if (!po) {
      return {
        valid: false,
        source: 'SYSTEM' as const,
        purchaseOrderId: null,
        poNumber,
        controlCode: normalizedCode,
        message: 'Not authentic — no such Purchase Order in the system.',
      };
    }

    const vendorName = po.vendor?.name || po.vendorName || '';
    const q = po.quotation;
    const lineSubtotal = po.items.reduce((s, it) => {
      const amt =
        it.amount != null
          ? Number(it.amount)
          : Number(it.orderedQty || 0) * Number(it.rate || 0);
      return s + amt;
    }, 0);
    const totals = computePoCommercialTotals({
      subtotal: lineSubtotal,
      gstMode: q?.gstMode,
      gstTaxType: q?.gstTaxType,
      cgstRate: Number(q?.cgstRate ?? po.cgstRate ?? 9),
      sgstRate: Number(q?.sgstRate ?? po.sgstRate ?? 9),
      igstRate: Number(q?.igstRate ?? 0),
      freightMode: q?.freightMode,
      freightAmount: q?.freightAmount != null ? Number(q.freightAmount) : 0,
      freightGstApplicable: Boolean(q?.freightGstApplicable),
    });

    const check = verifyPurchaseOrderSeal(
      {
        poNumber: po.poNumber,
        orderDate: po.orderDate,
        vendorName,
        grandTotal: totals.grand,
      },
      controlCode,
    );

    return {
      valid: check.valid,
      source: 'SYSTEM' as const,
      purchaseOrderId: po.id,
      poNumber: po.poNumber,
      controlCode: check.controlCode,
      ...(check.valid
        ? {
            expectedControlCode: check.expectedControlCode,
            message: 'Authentic — matches a system Purchase Order.',
          }
        : {
            message: 'Not authentic — control code does not match this system PO.',
          }),
    };
  },

  /** Recompute the control code for a known system PO (admin helper). */
  async previewPoDocSeal(poId: string) {
    const input = await this.buildPoExportInput(poId);
    const vendorName =
      input.vendor?.name || input.po.vendorName || input.quotation?.vendorName || '';
    const lineSubtotal = input.items.reduce((s, it) => {
      const amt =
        it.amount != null
          ? Number(it.amount)
          : Number(it.orderedQty || 0) * Number(it.rate || 0);
      return s + amt;
    }, 0);
    const q = input.quotation;
    const totals = computePoCommercialTotals({
      subtotal: lineSubtotal,
      gstMode: q?.gstMode,
      gstTaxType: q?.gstTaxType,
      cgstRate: Number(q?.cgstRate ?? input.po.cgstRate ?? 9),
      sgstRate: Number(q?.sgstRate ?? input.po.sgstRate ?? 9),
      igstRate: Number(q?.igstRate ?? 0),
      freightMode: q?.freightMode,
      freightAmount: q?.freightAmount,
      freightGstApplicable: q?.freightGstApplicable,
    });
    const seal = sealPurchaseOrder({
      poNumber: input.po.poNumber,
      orderDate: input.po.orderDate,
      vendorName,
      grandTotal: totals.grand,
    });
    return {
      poNumber: input.po.poNumber,
      controlCode: seal.controlCode,
      producerTag: seal.producerTag,
      grandTotal: totals.grand,
    };
  },

  async updateProjectSequenceStart(projectId: string, body: Record<string, unknown>) {
    const id = String(projectId || '').trim();
    if (!id) throw new Error('projectId is required');
    const n = num(body.docSequenceStart);
    if (n == null || n < 1 || n > 9999) throw new Error('PR/PO start number must be 1–9999');
    const start = Math.floor(n);
    const existing = await prisma.erpProject.findUnique({
      where: { id },
      select: { id: true },
    });
    if (!existing) throw new Error('Project not found');
    const row = await prisma.erpProject.update({
      where: { id },
      data: { docSequenceStart: start },
      select: {
        id: true,
        name: true,
        purchaseCode: true,
        projectNo: true,
        docSequenceStart: true,
      },
    });
    return {
      id: row.id,
      name: row.name,
      purchaseCode: row.purchaseCode,
      projectNo: row.projectNo,
      docSequenceStart: row.docSequenceStart ?? 1,
    };
  },

  async getPurchaseOrder(id: string) {
    const po = await prisma.erpPurchaseOrder.findUnique({
      where: { id },
      include: {
        items: { orderBy: { sortOrder: 'asc' } },
        vendor: {
          select: {
            id: true,
            name: true,
            contactPerson: true,
            phone: true,
            email: true,
            mobileNo: true,
            alternateMobileNo: true,
            paymentTerms: true,
            locations: {
              orderBy: { sortOrder: 'asc' },
              take: 1,
              select: {
                address1: true,
                address2: true,
                cityCode: true,
                stateCode: true,
                postCode: true,
                gstNo: true,
                panNo: true,
              },
            },
            contacts: {
              orderBy: { sortOrder: 'asc' },
              take: 1,
              select: {
                name: true,
                mobileNo: true,
                alternateMobileNo: true,
                email: true,
              },
            },
          },
        },
        quotation: true,
        purchaseRequest: {
          select: {
            id: true,
            prNumber: true,
            prDate: true,
            project: {
              select: {
                id: true,
                name: true,
                address: true,
                landmark: true,
                cityCode: true,
                stateCode: true,
                pincode: true,
              },
            },
          },
        },
      },
    });
    if (!po) throw new Error('Purchase order not found');
    const loc = po.vendor?.locations?.[0];
    const vendorContact = po.vendor?.contacts?.[0];
    const vendorAddress =
      (po.quotation?.address || '').trim() ||
      (loc
        ? [loc.address1, loc.address2, loc.cityCode, loc.stateCode, loc.postCode]
            .filter(Boolean)
            .join(', ')
        : '');
    const contactPerson =
      (po.vendor?.contactPerson || '').trim() ||
      (vendorContact?.name || '').trim() ||
      null;
    const contactMobile =
      (po.vendor?.mobileNo || '').trim() ||
      (po.vendor?.phone || '').trim() ||
      (po.vendor?.alternateMobileNo || '').trim() ||
      (vendorContact?.mobileNo || '').trim() ||
      (vendorContact?.alternateMobileNo || '').trim() ||
      null;
    const contactEmail =
      (po.vendor?.email || '').trim() ||
      (vendorContact?.email || '').trim() ||
      (po.quotation?.vendorEmail || '').trim() ||
      null;
    const project = po.purchaseRequest?.project;
    const projectAddress = project
      ? [project.address, project.landmark, project.cityCode, project.stateCode, project.pincode]
          .filter(Boolean)
          .join(', ')
      : null;
    const org = await prisma.organization.findFirst({
      where: { isActive: true, deletedAt: null },
      orderBy: { sortOrder: 'asc' },
    });
    const quotation = po.quotation
      ? {
          ...po.quotation,
          totalAmount: Number(po.quotation.totalAmount),
          finalAmount: Number(po.quotation.finalAmount),
          freightAmount: Number(po.quotation.freightAmount),
          freightMode: po.quotation.freightMode ?? 'INCLUSIVE',
          freightGstApplicable: Boolean(po.quotation.freightGstApplicable),
          gstMode: po.quotation.gstMode ?? 'INCLUSIVE',
          gstTaxType: po.quotation.gstTaxType,
          cgstRate: po.quotation.cgstRate != null ? Number(po.quotation.cgstRate) : null,
          sgstRate: po.quotation.sgstRate != null ? Number(po.quotation.sgstRate) : null,
          igstRate: po.quotation.igstRate != null ? Number(po.quotation.igstRate) : null,
          cgstAmount: Number(po.quotation.cgstAmount),
          sgstAmount: Number(po.quotation.sgstAmount),
          igstAmount: Number(po.quotation.igstAmount),
          rating: po.quotation.rating != null ? Number(po.quotation.rating) : null,
        }
      : null;

    return {
      ...po,
      quotation,
      totalAmount: po.totalAmount != null ? Number(po.totalAmount) : null,
      cgstRate: po.cgstRate != null ? Number(po.cgstRate) : 9,
      sgstRate: po.sgstRate != null ? Number(po.sgstRate) : 9,
      termsAndConditions: parseTerms(po.termsAndConditions),
      shippingAddress: po.shippingAddress ?? null,
      billingAddress: po.billingAddress ?? null,
      storeContactName: po.storeContactName ?? null,
      storeContactPhone: po.storeContactPhone ?? null,
      storeContactEmployeeId: po.storeContactEmployeeId ?? null,
      vendor: po.vendor
        ? {
            id: po.vendor.id,
            name: po.vendor.name,
            contactPerson,
            phone: contactMobile || po.vendor.phone,
            email: contactEmail,
            mobileNo: contactMobile || po.vendor.mobileNo,
            alternateMobileNo: po.vendor.alternateMobileNo,
            paymentTerms: po.vendor.paymentTerms,
            address: vendorAddress || null,
            gstNo: loc?.gstNo ?? po.quotation?.gstNo ?? null,
            panNo: loc?.panNo ?? po.quotation?.panNo ?? null,
          }
        : {
            // Direct / ad-hoc vendor on PO without contractor master
            id: null,
            name: po.vendorName,
            contactPerson: null,
            phone: null,
            email: po.quotation?.vendorEmail ?? null,
            mobileNo: null,
            alternateMobileNo: null,
            paymentTerms: po.quotation?.paymentTerms ?? null,
            address: po.quotation?.address ?? null,
            gstNo: po.quotation?.gstNo ?? null,
            panNo: po.quotation?.panNo ?? null,
          },
      project: project
        ? { id: project.id, name: project.name, address: projectAddress || project.name }
        : null,
      organization: org
        ? {
            name: org.name,
            address1: org.address1,
            address2: org.address2,
            city: org.city,
            state: org.state,
            pinCode: org.pinCode,
            gstNo: org.gstNo,
            panNo: org.panNo,
            contactPerson: org.contactPerson,
            phone: org.mobileNo || org.contactNo,
          }
        : null,
      items: po.items.map((i) => ({
        ...i,
        orderedQty: Number(i.orderedQty),
        rate: i.rate != null ? Number(i.rate) : null,
        amount: i.amount != null ? Number(i.amount) : null,
      })),
    };
  },

  async updatePurchaseOrder(id: string, body: Record<string, unknown>) {
    const existing = await prisma.erpPurchaseOrder.findUnique({
      where: { id },
      include: { items: { orderBy: { sortOrder: 'asc' } } },
    });
    if (!existing) throw new Error('Purchase order not found');

    const data: Prisma.ErpPurchaseOrderUpdateInput = {};
    if ('termsAndConditions' in body) {
      data.termsAndConditions = parseTerms(body.termsAndConditions);
    }
    if ('cgstRate' in body) {
      const r = num(body.cgstRate);
      if (r == null || r < 0) throw new Error('Invalid CGST rate');
      data.cgstRate = r;
    }
    if ('sgstRate' in body) {
      const r = num(body.sgstRate);
      if (r == null || r < 0) throw new Error('Invalid SGST rate');
      data.sgstRate = r;
    }
    if ('remarks' in body) data.remarks = str(body.remarks);
    if ('shippingAddress' in body) data.shippingAddress = str(body.shippingAddress);
    if ('billingAddress' in body) data.billingAddress = str(body.billingAddress);

    await prisma.$transaction(async (tx) => {
      if (Array.isArray(body.items) && body.items.length > 0) {
        let subtotal = 0;
        for (const rawItem of body.items) {
          const it = (rawItem ?? {}) as Record<string, unknown>;
          const itemId = str(it.id);
          if (!itemId) continue;
          const existingItem = existing.items.find((x) => x.id === itemId);
          if (!existingItem) continue;
          const qty = it.orderedQty !== undefined ? num(it.orderedQty) : Number(existingItem.orderedQty);
          const rate = it.rate !== undefined ? num(it.rate) : Number(existingItem.rate ?? 0);
          if (qty == null || qty <= 0) throw new Error('Ordered qty must be > 0');
          if (rate == null || rate < 0) throw new Error('Rate cannot be negative');
          const amount = Math.round(qty * rate * 100) / 100;
          subtotal += amount;
          await tx.erpPurchaseOrderItem.update({
            where: { id: itemId },
            data: { orderedQty: qty, rate, amount },
          });
        }
        const cgst = Number(data.cgstRate ?? existing.cgstRate ?? 0);
        const sgst = Number(data.sgstRate ?? existing.sgstRate ?? 0);
        const tax = Math.round(((subtotal * (cgst + sgst)) / 100) * 100) / 100;
        data.totalAmount = Math.round((subtotal + tax) * 100) / 100;
      }
      await tx.erpPurchaseOrder.update({ where: { id }, data });
    });
    return this.getPurchaseOrder(id);
  },

  async buildCsExportInput(purchaseRequestId: string, companyName?: string) {
    const sheet = await quotationService.getComparisonSheet(purchaseRequestId);
    const customCompany = str(companyName);
    return {
      companyName: customCompany ?? 'NB Developer LLP',
      purchaseRequest: {
        prNumber: sheet.purchaseRequest.prNumber,
        status: sheet.purchaseRequest.status,
        projectName: sheet.purchaseRequest.projectName,
        lines: sheet.purchaseRequest.lines.map((l) => ({
          ...l,
          size: str(l.size) ?? str(l.sizeCode),
        })),
      },
      quotations: sheet.quotations.map((q) => {
        const qx = q as typeof q & {
          contactPerson?: string | null;
          contactNumber?: string | null;
          contactEmail?: string | null;
          resolvedAddress?: string | null;
          address?: string | null;
          comparisonRank?: string | null;
        };
        return {
          quotationNo: q.quotationNo,
          vendorName: q.vendorName,
          status: q.status,
          totalAmount: Number(q.totalAmount),
          finalAmount: Number(q.finalAmount ?? q.totalAmount),
          gstNo: q.gstNo,
          gstMode: q.gstMode,
          gstTaxType: q.gstTaxType,
          cgstRate: q.cgstRate != null ? Number(q.cgstRate) : null,
          sgstRate: q.sgstRate != null ? Number(q.sgstRate) : null,
          igstRate: q.igstRate != null ? Number(q.igstRate) : null,
          cgstAmount: q.cgstAmount != null ? Number(q.cgstAmount) : null,
          sgstAmount: q.sgstAmount != null ? Number(q.sgstAmount) : null,
          igstAmount: q.igstAmount != null ? Number(q.igstAmount) : null,
          freightMode: q.freightMode,
          freightAmount: q.freightAmount != null ? Number(q.freightAmount) : null,
          paymentTerms: q.paymentTerms,
          deliveryDays: q.deliveryDays,
          warrantyMonths: (qx as { warrantyMonths?: number | null }).warrantyMonths ?? null,
          remarks: q.remarks ?? null,
          rating: q.rating != null ? Number(q.rating) : null,
          comparisonRank: qx.comparisonRank ?? null,
          contactPerson: qx.contactPerson ?? null,
          contactNumber: qx.contactNumber ?? null,
          contactEmail: qx.contactEmail ?? null,
          address: qx.resolvedAddress ?? qx.address ?? null,
          panNo: q.panNo ?? null,
          lines: q.lines.map((l) => ({
            purchaseRequestLineId: l.purchaseRequestLineId,
            itemName: l.itemName,
            materialId: l.materialId,
            qty: Number(l.qty),
            rate: Number(l.rate),
            amount: Number(l.amount),
            unitCode: l.unitCode,
            brand: l.brand ?? null,
            size: l.size ?? null,
          })),
        };
      }),
    };
  },

  async exportComparisonSheet(purchaseRequestId: string, companyName?: string) {
    return buildComparisonSheetXlsx(await this.buildCsExportInput(purchaseRequestId, companyName));
  },

  async exportComparisonSheetPdf(purchaseRequestId: string, companyName?: string) {
    return buildComparisonSheetPdf(await this.buildCsExportInput(purchaseRequestId, companyName));
  },

  async buildPoExportInput(id: string): Promise<PoExportInput> {
    const po = await this.getPurchaseOrder(id);
    const org = await prisma.organization.findFirst({
      where: { isActive: true, deletedAt: null },
      orderBy: { sortOrder: 'asc' },
    });
    return {
      po: {
        poNumber: po.poNumber,
        orderDate: po.orderDate,
        vendorName: po.vendorName,
        totalAmount: po.totalAmount,
        remarks: po.remarks,
        cgstRate: po.cgstRate,
        sgstRate: po.sgstRate,
        termsAndConditions: po.termsAndConditions,
        shippingAddress: po.shippingAddress ?? null,
        billingAddress: po.billingAddress ?? null,
        storeContactName: po.storeContactName ?? null,
        storeContactPhone: po.storeContactPhone ?? null,
      },
      quotation: po.quotation
        ? {
            quotationNo: po.quotation.quotationNo,
            quotationDate: po.quotation.quotationDate,
            address: po.quotation.address,
            gstNo: po.quotation.gstNo,
            panNo: po.quotation.panNo,
            vendorName: po.quotation.vendorName,
            paymentTerms: po.quotation.paymentTerms,
            deliveryDays: po.quotation.deliveryDays,
            warrantyMonths: po.quotation.warrantyMonths,
            remarks: po.quotation.remarks,
            rating: po.quotation.rating != null ? Number(po.quotation.rating) : null,
            gstMode: po.quotation.gstMode,
            gstTaxType: po.quotation.gstTaxType,
            cgstRate: po.quotation.cgstRate != null ? Number(po.quotation.cgstRate) : null,
            sgstRate: po.quotation.sgstRate != null ? Number(po.quotation.sgstRate) : null,
            igstRate: po.quotation.igstRate != null ? Number(po.quotation.igstRate) : null,
            freightMode: po.quotation.freightMode ?? 'INCLUSIVE',
            freightAmount:
              po.quotation.freightAmount != null ? Number(po.quotation.freightAmount) : 0,
            freightGstApplicable: Boolean(po.quotation.freightGstApplicable),
          }
        : null,
      vendor: po.vendor,
      project: po.project,
      purchaseRequest: po.purchaseRequest
        ? { prNumber: po.purchaseRequest.prNumber, prDate: po.purchaseRequest.prDate }
        : null,
      organization: org
        ? {
            name: org.name,
            address1: org.address1,
            address2: org.address2,
            city: org.city,
            state: org.state,
            pinCode: org.pinCode,
            gstNo: org.gstNo,
            panNo: org.panNo,
            contactPerson: org.contactPerson,
            phone: org.mobileNo || org.contactNo,
          }
        : null,
      items: po.items,
    };
  },

  async exportPurchaseOrderXlsx(id: string) {
    return buildPurchaseOrderXlsx(await this.buildPoExportInput(id));
  },

  async exportPurchaseOrderPdf(id: string) {
    return buildPurchaseOrderPdf(await this.buildPoExportInput(id));
  },

  async list(params: {
    status?: string;
    approverEmployeeId?: number;
    requestedByEmployeeId?: number;
  }) {
    const where: Prisma.ErpPurchaseRequestWhereInput = {};
    if (params.status) {
      where.status = params.status as ErpPurchaseRequestStatus;
    }
    if (params.approverEmployeeId != null) {
      where.approverEmployeeId = params.approverEmployeeId;
    }
    if (params.requestedByEmployeeId != null) {
      where.requestedByEmployeeId = params.requestedByEmployeeId;
    }
    const [rows, stock] = await Promise.all([
      prisma.erpPurchaseRequest.findMany({
        where,
        orderBy: [{ prDate: 'desc' }, { createdAt: 'desc' }],
        include: prInclude,
      }),
      materialStockMap(),
    ]);
    return rows.map((row) => serializePr(row, stock));
  },

  async getById(id: string) {
    const [row, stock] = await Promise.all([
      prisma.erpPurchaseRequest.findUniqueOrThrow({
        where: { id },
        include: prInclude,
      }),
      materialStockMap(),
    ]);
    return serializePr(row, stock);
  },

  async create(
    body: Record<string, unknown>,
    ctx: { userId?: string; employeeId?: number },
  ) {
    const prDate = dateOnly(body.prDate) ?? new Date();
    const projectId = str(body.projectId);
    if (!projectId) throw new Error('Project is required for PR numbering');

    const linesRaw = Array.isArray(body.lines) ? body.lines : [];
    if (!linesRaw.length) throw new Error('At least one material line is required');

    const submit = body.submit === true || body.status === 'PENDING';
    let approverEmployeeId: number | null = num(body.approverEmployeeId);
    let status: ErpPurchaseRequestStatus = 'DRAFT';

    const settingsForPriority = await this.getSettings();
    if (submit) {
      approverEmployeeId = settingsForPriority.defaultApproverEmployeeId;
      if (approverEmployeeId == null) {
        throw new Error('Set a default Purchase Request approver in Purchase settings before submitting');
      }
      status = 'PENDING';
    }

    const linesData = linesRaw.map((raw, i) => {
      const line = (raw ?? {}) as Record<string, unknown>;
      const itemName = str(line.itemName) ?? str(line.name);
      if (!itemName) throw new Error(`Line ${i + 1}: item name is required`);
      const qty = Number(line.qty ?? line.quantity ?? 0);
      if (!(qty > 0)) throw new Error(`Line ${i + 1}: quantity must be positive`);
      return {
        materialId: str(line.materialId) ?? str(line.inventoryItemId),
        itemCode: str(line.itemCode),
        categoryCode: str(line.categoryCode),
        brandCode: str(line.brandCode),
        brand: str(line.brand),
        itemName,
        unitCode: str(line.unitCode),
        sizeCode: str(line.sizeCode),
        size: str(line.size),
        qty,
        remark: str(line.remark),
        sortOrder: i,
      };
    });

    const requiredByDate = dateOnly(body.requiredByDate);
    const priorityCode =
      str(body.priorityCode) ??
      autoPriorityCode(
        requiredByDate,
        settingsForPriority.priorityHighWithinDays,
        settingsForPriority.priorityMedWithinDays,
      );

    const row = await prisma.$transaction(async (tx) => {
      const { prNumber } = await allocateNextPrNumber(
        tx,
        projectId,
        prDate,
        settingsForPriority.fyStartMonth ?? 4,
        settingsForPriority.fyStartDay ?? 1,
        settingsForPriority.docSequenceStart ?? 1,
      );
      return tx.erpPurchaseRequest.create({
        data: {
          id: randomUUID(),
          prNumber,
          prDate,
          prTypeCode: str(body.prTypeCode),
          projectId,
          activityId: str(body.activityId),
          vendorId: str(body.vendorId),
          requestedByEmployeeId: num(body.requestedByEmployeeId) ?? ctx.employeeId ?? null,
          requestedByUserId: str(body.requestedByUserId) ?? ctx.userId ?? null,
          requiredByDate,
          priorityCode,
          storeId: str(body.storeId),
          propertyId: str(body.propertyId),
          status,
          approverEmployeeId,
          remarks: str(body.remarks),
          createdBy: ctx.userId ?? null,
          lines: { create: linesData },
        },
        include: prInclude,
      });
    });
    emitErpUpdate({ module: 'purchase', id: row.id, action: 'created' });
    const stock = await materialStockMap();
    return serializePr(row, stock);
  },

  async update(id: string, body: Record<string, unknown>) {
    const existing = await prisma.erpPurchaseRequest.findUniqueOrThrow({ where: { id } });
    if (existing.status === 'APPROVED' || existing.status === 'REJECTED') {
      throw new Error('Approved/rejected purchase requests cannot be edited');
    }
    if (existing.status === 'PENDING' && body.lines != null) {
      throw new Error('Pending purchase requests cannot change lines; withdraw first');
    }

    const data: Prisma.ErpPurchaseRequestUpdateInput = {};
    // PR numbers are system-allocated (Proj/PR/####/MM-FY); do not allow client edits.
    if (body.prDate !== undefined) {
      const d = dateOnly(body.prDate);
      if (!d) throw new Error('Invalid PR date');
      data.prDate = d;
    }
    if (body.prTypeCode !== undefined) data.prTypeCode = str(body.prTypeCode);
    if (body.projectId !== undefined) {
      data.project = str(body.projectId) ? { connect: { id: str(body.projectId)! } } : { disconnect: true };
    }
    if (body.activityId !== undefined) {
      data.activity = str(body.activityId) ? { connect: { id: str(body.activityId)! } } : { disconnect: true };
    }
    if (body.vendorId !== undefined) {
      data.vendor = str(body.vendorId) ? { connect: { id: str(body.vendorId)! } } : { disconnect: true };
    }
    if (body.storeId !== undefined) {
      data.store = str(body.storeId) ? { connect: { id: str(body.storeId)! } } : { disconnect: true };
    }
    if (body.propertyId !== undefined) data.propertyId = str(body.propertyId);
    if (body.requiredByDate !== undefined) data.requiredByDate = dateOnly(body.requiredByDate);
    if (body.priorityCode !== undefined) {
      data.priorityCode = str(body.priorityCode);
    } else if (body.requiredByDate !== undefined) {
      const settings = await this.getSettings();
      data.priorityCode = autoPriorityCode(
        dateOnly(body.requiredByDate),
        settings.priorityHighWithinDays,
        settings.priorityMedWithinDays,
      );
    }
    if (body.remarks !== undefined) data.remarks = str(body.remarks);

    if (Array.isArray(body.lines) && existing.status === 'DRAFT') {
      const linesRaw = body.lines as unknown[];
      await prisma.$transaction(async (tx) => {
        await tx.erpPurchaseRequestLine.deleteMany({ where: { purchaseRequestId: id } });
        for (let i = 0; i < linesRaw.length; i++) {
          const line = (linesRaw[i] ?? {}) as Record<string, unknown>;
          const itemName = str(line.itemName) ?? str(line.name);
          if (!itemName) throw new Error(`Line ${i + 1}: item name is required`);
          const qty = Number(line.qty ?? line.quantity ?? 0);
          if (!(qty > 0)) throw new Error(`Line ${i + 1}: quantity must be positive`);
          await tx.erpPurchaseRequestLine.create({
            data: {
              purchaseRequestId: id,
              materialId: str(line.materialId) ?? str(line.inventoryItemId),
              itemCode: str(line.itemCode),
              categoryCode: str(line.categoryCode),
              brandCode: str(line.brandCode),
              brand: str(line.brand),
              itemName,
              unitCode: str(line.unitCode),
              sizeCode: str(line.sizeCode),
              size: str(line.size),
              qty,
              remark: str(line.remark),
              sortOrder: i,
            },
          });
        }
      });
    }

    const row = await prisma.erpPurchaseRequest.update({
      where: { id },
      data,
      include: prInclude,
    });
    const stock = await materialStockMap();
    return serializePr(row, stock);
  },

  async submit(id: string) {
    const existing = await prisma.erpPurchaseRequest.findUniqueOrThrow({
      where: { id },
      include: { lines: true },
    });
    if (existing.status !== 'DRAFT' && existing.status !== 'REJECTED') {
      throw new Error('Only draft or rejected PRs can be submitted');
    }
    if (!existing.lines.length) throw new Error('Add at least one material line before submit');
    const settings = await this.getSettings();
    if (settings.defaultApproverEmployeeId == null) {
      throw new Error('Set a default Purchase Request approver in Purchase settings before submitting');
    }
    const row = await prisma.erpPurchaseRequest.update({
      where: { id },
      data: {
        status: 'PENDING',
        approverEmployeeId: settings.defaultApproverEmployeeId,
        rejectionReason: null,
        approvedAt: null,
      },
      include: prInclude,
    });
    emitErpUpdate({ module: 'purchase', id: row.id, action: 'submitted' });
    try {
      const { notifyUsers } = require('../push/notifyUsers') as typeof import('../push/notifyUsers');
      const approver = await prisma.user.findFirst({
        where: { employeeId: settings.defaultApproverEmployeeId, isActive: true, deletedAt: null },
        select: { id: true },
      });
      if (approver?.id) {
        await notifyUsers({
          userIds: [approver.id],
          title: 'Purchase request submitted',
          body: `PR ${row.prNumber || row.id} needs your approval`,
          kind: 'purchase',
          path: `/erp/purchase?id=${encodeURIComponent(row.id)}`,
          persist: true,
          socket: true,
          push: true,
        skipPermissionFilter: true,
          id: row.id,
        });
      }
    } catch (_) {}
    const stock = await materialStockMap();
    return serializePr(row, stock);
  },

  async approve(id: string, actorEmployeeId?: number) {
    const existing = await prisma.erpPurchaseRequest.findUniqueOrThrow({ where: { id } });
    if (existing.status !== 'PENDING') throw new Error('Only pending PRs can be approved');
    if (
      existing.approverEmployeeId != null &&
      actorEmployeeId != null &&
      existing.approverEmployeeId !== actorEmployeeId
    ) {
      throw new Error('Only the assigned approver can approve this purchase request');
    }
    const row = await prisma.$transaction(async (tx) => {
      const updated = await tx.erpPurchaseRequest.update({
        where: { id },
        data: {
          status: 'APPROVED',
          approvedAt: new Date(),
          rejectionReason: null,
        },
        include: prInclude,
      });
      // Seed portal/agency remarks from PR-creation remarks when not already set.
      const linesNeedingSeed = updated.lines.filter(
        (l) => !(l.vendorRemark ?? '').trim() && !!(l.remark ?? '').trim(),
      );
      for (const l of linesNeedingSeed) {
        await tx.erpPurchaseRequestLine.update({
          where: { id: l.id },
          data: { vendorRemark: String(l.remark).trim() },
        });
      }
      if (!linesNeedingSeed.length) return updated;
      return tx.erpPurchaseRequest.findUniqueOrThrow({
        where: { id },
        include: prInclude,
      });
    });
    emitErpUpdate({ module: 'purchase', id: row.id, action: 'approved' });
    try {
      const { notifyUsers } = require('../push/notifyUsers') as typeof import('../push/notifyUsers');
      const requesterId =
        row.requestedByUserId ||
        (
          row.requestedByEmployeeId
            ? (
                await prisma.user.findFirst({
                  where: { employeeId: row.requestedByEmployeeId, isActive: true, deletedAt: null },
                  select: { id: true },
                })
              )?.id
            : null
        );
      if (requesterId) {
        await notifyUsers({
          userIds: [requesterId],
          title: 'Purchase request approved',
          body: `PR ${row.prNumber || row.id} was approved`,
          kind: 'purchase',
          path: `/erp/purchase?id=${encodeURIComponent(row.id)}`,
          persist: true,
          socket: true,
          push: true,
        skipPermissionFilter: true,
          id: row.id,
        });
      }
    } catch (_) {}
    const stock = await materialStockMap();
    return serializePr(row, stock);
  },

  async reject(id: string, reason?: string | null, actorEmployeeId?: number) {
    const existing = await prisma.erpPurchaseRequest.findUniqueOrThrow({ where: { id } });
    if (existing.status !== 'PENDING') throw new Error('Only pending PRs can be rejected');
    if (
      existing.approverEmployeeId != null &&
      actorEmployeeId != null &&
      existing.approverEmployeeId !== actorEmployeeId
    ) {
      throw new Error('Only the assigned approver can reject this purchase request');
    }
    const row = await prisma.erpPurchaseRequest.update({
      where: { id },
      data: {
        status: 'REJECTED',
        rejectionReason: str(reason) ?? 'Rejected',
        approvedAt: null,
      },
      include: prInclude,
    });
    emitErpUpdate({ module: 'purchase', id: row.id, action: 'rejected' });
    try {
      const { notifyUsers } = require('../push/notifyUsers') as typeof import('../push/notifyUsers');
      const requesterId =
        row.requestedByUserId ||
        (
          row.requestedByEmployeeId
            ? (
                await prisma.user.findFirst({
                  where: { employeeId: row.requestedByEmployeeId, isActive: true, deletedAt: null },
                  select: { id: true },
                })
              )?.id
            : null
        );
      if (requesterId) {
        await notifyUsers({
          userIds: [requesterId],
          title: 'Purchase request rejected',
          body: `PR ${row.prNumber || row.id} was rejected`,
          kind: 'purchase',
          path: `/erp/purchase?id=${encodeURIComponent(row.id)}`,
          persist: true,
          socket: true,
          push: true,
        skipPermissionFilter: true,
          id: row.id,
        });
      }
    } catch (_) {}
    const stock = await materialStockMap();
    return serializePr(row, stock);
  },

  async remove(id: string) {
    const existing = await prisma.erpPurchaseRequest.findUniqueOrThrow({ where: { id } });
    if (existing.status === 'APPROVED' || existing.status === 'PENDING') {
      throw new Error('Cannot delete pending or approved purchase requests');
    }
    await prisma.erpPurchaseRequest.delete({ where: { id } });
    emitErpUpdate({ module: 'purchase', id, action: 'deleted' });
    return { id, deleted: true };
  },

  /**
   * After PR approval, purchase team can set per-line remarks that vendors see on the portal.
   * Does not allow changing qty/items — remarks only.
   */
  async updateLineRemarks(id: string, body: Record<string, unknown>) {
    const existing = await prisma.erpPurchaseRequest.findUniqueOrThrow({
      where: { id },
      include: { lines: { select: { id: true } } },
    });
    if (existing.status !== 'APPROVED') {
      throw new Error('Line remarks for vendors can only be updated on approved purchase requests');
    }
    const raw = body.lines;
    if (!Array.isArray(raw) || raw.length === 0) {
      throw new Error('lines array with { id, remark } is required');
    }
    const allowed = new Set(existing.lines.map((l) => l.id));
    await prisma.$transaction(async (tx) => {
      for (const item of raw) {
        const row = (item ?? {}) as Record<string, unknown>;
        const lineId = str(row.id);
        if (!lineId || !allowed.has(lineId)) {
          throw new Error(`Invalid line id: ${lineId ?? '(empty)'}`);
        }
        // Accept remark or vendorRemark from client; store as vendor-only field.
        const vendorRemark = str(row.vendorRemark) ?? str(row.remark);
        await tx.erpPurchaseRequestLine.update({
          where: { id: lineId },
          data: { vendorRemark },
        });
      }
    });
    emitErpUpdate({ module: 'purchase', id, action: 'line-remarks-updated' });
    const stock = await materialStockMap();
    const row = await prisma.erpPurchaseRequest.findUniqueOrThrow({
      where: { id },
      include: prInclude,
    });
    return serializePr(row, stock);
  },

  async ensureUploadedPurchaseOrderTable() {
    await prisma.$executeRawUnsafe(`
      CREATE TABLE IF NOT EXISTS "erp_uploaded_purchase_orders" (
        "id" TEXT NOT NULL,
        "po_number" TEXT,
        "vendor_name" TEXT,
        "order_date" DATE,
        "file_name" TEXT NOT NULL,
        "file_url" TEXT NOT NULL,
        "file_bytes" BYTEA,
        "mime_type" TEXT,
        "remarks" TEXT,
        "uploaded_by" TEXT,
        "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
        "updated_at" TIMESTAMP(3) NOT NULL,
        CONSTRAINT "erp_uploaded_purchase_orders_pkey" PRIMARY KEY ("id")
      )
    `);
    await prisma.$executeRawUnsafe(`
      CREATE INDEX IF NOT EXISTS "erp_uploaded_purchase_orders_order_date_idx"
        ON "erp_uploaded_purchase_orders"("order_date")
    `);
    await prisma.$executeRawUnsafe(`
      ALTER TABLE "erp_uploaded_purchase_orders"
        ADD COLUMN IF NOT EXISTS "file_bytes" BYTEA
    `);
  },

  async listPurchaseOrderRegister() {
    await this.ensureUploadedPurchaseOrderTable();
    const [systemRows, uploadedRows] = await Promise.all([
      prisma.erpPurchaseOrder.findMany({
        include: {
          purchaseRequest: { select: { project: { select: { id: true, name: true } } } },
        },
        orderBy: [{ orderDate: 'desc' }, { createdAt: 'desc' }],
      }),
      prisma.erpUploadedPurchaseOrder.findMany({
        orderBy: [{ orderDate: 'desc' }, { createdAt: 'desc' }],
      }),
    ]);

    const projectIds = [
      ...new Set(systemRows.map((r) => r.projectId).filter((id): id is string => !!id)),
    ];
    const projects = projectIds.length
      ? await prisma.erpProject.findMany({
          where: { id: { in: projectIds } },
          select: { id: true, name: true },
        })
      : [];
    const projectNameById = new Map(projects.map((p) => [p.id, p.name]));

    const system = systemRows.map((r) => ({
      source: 'SYSTEM' as const,
      id: r.id,
      poNumber: r.poNumber,
      vendorName: r.vendorName,
      orderDate: r.orderDate,
      status: r.status,
      totalAmount: r.totalAmount,
      projectName: r.purchaseRequest?.project?.name ?? (r.projectId ? projectNameById.get(r.projectId) ?? null : null),
      fileUrl: null,
      fileName: null,
      mimeType: null,
      remarks: r.remarks,
      createdAt: r.createdAt,
    }));

    const uploaded = uploadedRows.map((r) => ({
      source: 'UPLOADED' as const,
      id: r.id,
      poNumber: r.poNumber,
      vendorName: r.vendorName,
      orderDate: r.orderDate,
      status: 'UPLOADED',
      totalAmount: null,
      projectName: null,
      fileUrl: r.fileUrl,
      fileName: r.fileName,
      mimeType: r.mimeType,
      remarks: r.remarks,
      createdAt: r.createdAt,
    }));

    return { system, uploaded, items: [...system, ...uploaded] };
  },

  async uploadHistoricalPurchaseOrder(
    file: { buffer: Buffer; originalname?: string; mimetype?: string },
    body: Record<string, unknown>,
    uploadedBy?: string,
  ) {
    await this.ensureUploadedPurchaseOrderTable();
    const original = String(file.originalname || 'purchase-order');
    const lower = original.toLowerCase();
    const allowed =
      lower.endsWith('.pdf') ||
      lower.endsWith('.xls') ||
      lower.endsWith('.xlsx');
    if (!allowed) {
      throw new Error('Upload an Excel (.xls, .xlsx) or PDF purchase order');
    }
    const mimeType = mimeFromPoFileName(original, file.mimetype);
    if (!file.buffer?.length) {
      throw new Error('Uploaded purchase order file is empty');
    }
    if (!looksLikeStoredPoFile(file.buffer, original)) {
      throw new Error('Uploaded file is not a valid Excel or PDF purchase order');
    }
    let fileUrl = `db://erp-uploaded-po/${randomUUID()}`;
    try {
      fileUrl = await uploadService.uploadRawOriginal(
        { ...file, originalname: original, mimetype: mimeType },
        'erp/purchase/uploaded-pos',
      );
    } catch {
      // Original bytes are stored in the database; Cloudinary is only a backup.
    }
    const orderDateRaw = str(body.orderDate);
    let orderDate: Date | null = null;
    if (orderDateRaw) {
      const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(orderDateRaw);
      orderDate = m
        ? new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])))
        : dateOnly(orderDateRaw);
    }
    const row = await prisma.erpUploadedPurchaseOrder.create({
      data: {
        poNumber: str(body.poNumber),
        vendorName: str(body.vendorName),
        orderDate,
        fileName: original,
        fileUrl,
        fileBytes: new Uint8Array(file.buffer),
        mimeType,
        remarks: str(body.remarks),
        uploadedBy: uploadedBy ?? null,
      },
    });
    emitErpUpdate({ module: 'purchase', id: row.id, action: 'uploaded-po' });
    return {
      source: 'UPLOADED' as const,
      id: row.id,
      poNumber: row.poNumber,
      vendorName: row.vendorName,
      orderDate: row.orderDate,
      status: 'UPLOADED',
      fileUrl: row.fileUrl,
      fileName: row.fileName,
      mimeType: row.mimeType,
      remarks: row.remarks,
      createdAt: row.createdAt,
    };
  },

  async downloadUploadedPurchaseOrder(id: string) {
    await this.ensureUploadedPurchaseOrderTable();
    const row = await prisma.erpUploadedPurchaseOrder.findUnique({ where: { id } });
    if (!row) throw new Error('Uploaded purchase order not found');
    const fileName = row.fileName || 'purchase-order';
    const mimeType = mimeFromPoFileName(fileName, row.mimeType);

    const stored = row.fileBytes ? Buffer.from(row.fileBytes) : null;
    if (stored && stored.length > 0) {
      if (!looksLikeStoredPoFile(stored, fileName)) {
        throw new Error('Stored purchase order file is not the original Excel or PDF');
      }
      return { buffer: stored, fileName, mimeType };
    }

    if (!row.fileUrl || row.fileUrl.startsWith('db://')) {
      throw new Error('Original purchase order file is missing');
    }

    const fetched = await uploadService.fetchRawOriginalBytes(row.fileUrl);
    if (!looksLikeStoredPoFile(fetched.buffer, fileName)) {
      throw new Error('Stored purchase order file could not be downloaded in its original format');
    }
    await prisma.erpUploadedPurchaseOrder.update({
      where: { id: row.id },
      data: { fileBytes: new Uint8Array(fetched.buffer) },
    });
    return { buffer: fetched.buffer, fileName, mimeType };
  },

  async deleteUploadedPurchaseOrder(id: string) {
    await this.ensureUploadedPurchaseOrderTable();
    const existing = await prisma.erpUploadedPurchaseOrder.findUnique({ where: { id } });
    if (!existing) throw new Error('Uploaded purchase order not found');
    await prisma.erpUploadedPurchaseOrder.delete({ where: { id } });
    emitErpUpdate({ module: 'purchase', id, action: 'uploaded-po-deleted' });
    return { id };
  },
};
