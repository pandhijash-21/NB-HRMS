import { prisma } from '../../config/prisma';
import { Prisma } from '@prisma/client';
import { emitErpUpdate } from '../collaboration/socket';

function str(v: unknown): string | null {
  if (v == null) return null;
  const s = String(v).trim();
  return s.length ? s : null;
}

function num(v: unknown): number | null {
  if (v == null || v === '') return null;
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
}

function dec(v: unknown): Prisma.Decimal | null {
  const n = num(v);
  return n == null ? null : new Prisma.Decimal(n);
}

function dateOnly(v: unknown): Date | null {
  const s = str(v);
  if (!s) return null;
  const d = new Date(s);
  return Number.isNaN(d.getTime()) ? null : d;
}

type DocInput = {
  id?: string;
  typeCode?: string | null;
  name: string;
  remarks?: string | null;
  fileUrl: string;
  fileName?: string | null;
  mimeType?: string | null;
  fileSize?: number | null;
  sortOrder?: number;
};

function parseDocuments(raw: unknown): DocInput[] {
  if (!Array.isArray(raw)) return [];
  const out: DocInput[] = [];
  for (let i = 0; i < raw.length; i++) {
    const r = (raw[i] ?? {}) as Record<string, unknown>;
    const fileUrl = str(r.fileUrl);
    if (!fileUrl) continue;
    out.push({
      id: str(r.id) ?? undefined,
      typeCode: str(r.typeCode),
      name: str(r.name) ?? str(r.fileName) ?? 'Document',
      remarks: str(r.remarks),
      fileUrl,
      fileName: str(r.fileName),
      mimeType: str(r.mimeType),
      fileSize: num(r.fileSize),
      sortOrder: num(r.sortOrder) ?? i,
    });
  }
  return out;
}

function multiCode(raw: unknown): string | null {
  if (Array.isArray(raw)) {
    const codes = raw.map((v) => str(v)).filter((v): v is string => Boolean(v));
    return codes.length ? codes.join(',') : null;
  }
  return str(raw);
}

function amenitiesCode(raw: unknown): string | null {
  return multiCode(raw);
}

function mapBody(body: Record<string, unknown>) {
  const purchaseCodeRaw = str(body.purchaseCode);
  const purchaseCode = purchaseCodeRaw
    ? purchaseCodeRaw.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 12)
    : null;
  const docSequenceStartRaw =
    body.docSequenceStart !== undefined ? num(body.docSequenceStart) : undefined;
  const docSequenceStart =
    docSequenceStartRaw == null
      ? undefined
      : Math.max(1, Math.min(9999, Math.floor(docSequenceStartRaw)));
  return {
    projectNo: num(body.projectNo),
    name: str(body.name),
    purchaseCode,
    docSequenceStart,
    organizationId: str(body.organizationId),
    instituteId: str(body.instituteId),
    categoryCode: str(body.categoryCode),
    subCategoryCode: multiCode(body.subCategoryCodes ?? body.subCategoryCode),
    structureCode: multiCode(body.structureCodes ?? body.structureCode),
    segmentCode: multiCode(body.segmentCodes ?? body.segmentCode),
    reraNo: str(body.reraNo),
    expectedCompletionDate: dateOnly(body.expectedCompletionDate),
    notes: str(body.notes),
    statusCode: str(body.statusCode) ?? 'ACTIVE',
    ownerEmployeeId: num(body.ownerEmployeeId),
    totalProjectArea: dec(body.totalProjectArea),
    areaUnitCode: str(body.areaUnitCode),
    estimatedCost: dec(body.estimatedCost),
    imageUrl: str(body.imageUrl),
    address: str(body.address),
    landmark: str(body.landmark),
    countryCode: str(body.countryCode),
    stateCode: str(body.stateCode),
    cityCode: str(body.cityCode),
    areaCode: str(body.areaCode),
    pincode: str(body.pincode),
    totalPlotArea: dec(body.totalPlotArea),
    amenitiesCode: multiCode(body.amenitiesCodes ?? body.amenitiesCode),
    livabilityCode: multiCode(body.livabilityCodes ?? body.livabilityCode),
    bankTieUpCode: multiCode(body.bankTieUpCodes ?? body.bankTieUpCode),
    developmentAuthorityCode: multiCode(
      body.developmentAuthorityCodes ?? body.devAuthorityCodes ?? body.developmentAuthorityCode,
    ),
    electricityProviderCode: multiCode(
      body.electricityProviderCodes ?? body.elecProviderCodes ?? body.electricityProviderCode,
    ),
    specNotes: str(body.specNotes),
  };
}

const include = {
  organization: { select: { id: true, code: true, name: true } },
  institute: {
    select: {
      id: true,
      code: true,
      name: true,
      isBranchCompany: true,
      parentInstitute: { select: { name: true } },
    },
  },
  owner: {
    select: {
      id: true,
      generalInfo: { select: { fullName: true, designation: true } },
    },
  },
  documents: { orderBy: { sortOrder: 'asc' as const } },
  _count: { select: { towers: true, documents: true } },
};

export const projectService = {
  async nextNumber() {
    const agg = await prisma.erpProject.aggregate({ _max: { projectNo: true } });
    const next = (agg._max.projectNo ?? 0) + 1;
    return { projectNo: next, displayId: String(next).padStart(4, '0') };
  },

  async list(opts?: { includeInactive?: boolean }) {
    return prisma.erpProject.findMany({
      where: opts?.includeInactive ? undefined : { isActive: true },
      include,
      orderBy: { projectNo: 'desc' },
    });
  },

  async getById(id: string) {
    const row = await prisma.erpProject.findUnique({ where: { id }, include });
    if (!row) throw new Error('Project not found');
    return row;
  },

  async create(body: Record<string, unknown>, actorId: string) {
    const data = mapBody(body);
    if (!data.projectNo || data.projectNo < 1) throw new Error('Project ID is required');
    const existingNo = await prisma.erpProject.findUnique({
      where: { projectNo: data.projectNo },
    });
    if (existingNo) throw new Error('Project ID already exists');
    if (!data.name) throw new Error('Project name is required');
    // Always ensure a purchase shortcut code (NBLT…) — generate from name when blank.
    let purchaseCode =
      data.purchaseCode ||
      String(data.name)
        .trim()
        .replace(/[^A-Za-z0-9\s]/g, ' ')
        .split(/\s+/)
        .filter(Boolean)
        .map((p) => (p.length <= 2 ? p.toUpperCase() : p[0].toUpperCase()))
        .join('')
        .slice(0, 12);
    if (!purchaseCode) purchaseCode = `P${data.projectNo}`;
    // Resolve uniqueness collisions: NBLT, NBLT2, NBLT3…
    let uniqueCode = purchaseCode;
    for (let i = 2; i < 50; i++) {
      const clash = await prisma.erpProject.findUnique({ where: { purchaseCode: uniqueCode } });
      if (!clash) break;
      uniqueCode = `${purchaseCode.slice(0, 10)}${i}`;
    }
    data.purchaseCode = uniqueCode;
    if (!data.categoryCode) throw new Error('Project category is required');
    if (!data.subCategoryCode) throw new Error('Project sub category is required');
    if (!data.structureCode) throw new Error('Project structure is required');
    if (!data.reraNo) throw new Error('RERA No. is required');
    if (!data.expectedCompletionDate) throw new Error('Expected completion date is required');
    if (!data.statusCode) throw new Error('Status is required');
    if (!data.ownerEmployeeId) throw new Error('Project owner is required');
    if (!data.organizationId) throw new Error('Organization is required');
    if (!data.instituteId) throw new Error('Sub organization is required');
    if (!data.address) throw new Error('Address is required');
    if (!data.countryCode) throw new Error('Country is required');
    if (!data.stateCode) throw new Error('State is required');
    if (!data.cityCode) throw new Error('City is required');
    if (!data.areaCode) throw new Error('Area is required');
    if (!data.pincode) throw new Error('Pincode is required');
    if (!data.developmentAuthorityCode) throw new Error('Development authority is required');
    if (!data.electricityProviderCode) throw new Error('Electricity provider is required');

    const documents = parseDocuments(body.documents);

    // New projects inherit global purchase default when start not provided.
    let docSequenceStart = data.docSequenceStart ?? 1;
    if (data.docSequenceStart == null) {
      const settings = await prisma.erpPurchaseSettings.findFirst({
        orderBy: { createdAt: 'asc' },
        select: { docSequenceStart: true },
      });
      if (settings?.docSequenceStart != null) {
        docSequenceStart = Math.max(1, Math.min(9999, settings.docSequenceStart));
      }
    }

    const row = await prisma.erpProject.create({
      data: {
        projectNo: data.projectNo,
        name: data.name,
        purchaseCode: data.purchaseCode,
        docSequenceStart,
        organizationId: data.organizationId,
        instituteId: data.instituteId,
        categoryCode: data.categoryCode,
        subCategoryCode: data.subCategoryCode,
        structureCode: data.structureCode,
        segmentCode: data.segmentCode,
        reraNo: data.reraNo,
        expectedCompletionDate: data.expectedCompletionDate,
        notes: data.notes,
        statusCode: data.statusCode,
        ownerEmployeeId: data.ownerEmployeeId,
        totalProjectArea: data.totalProjectArea,
        areaUnitCode: data.areaUnitCode,
        estimatedCost: data.estimatedCost,
        imageUrl: data.imageUrl,
        address: data.address,
        landmark: data.landmark,
        countryCode: data.countryCode,
        stateCode: data.stateCode,
        cityCode: data.cityCode,
        areaCode: data.areaCode,
        pincode: data.pincode,
        totalPlotArea: data.totalPlotArea,
        amenitiesCode: data.amenitiesCode,
        livabilityCode: data.livabilityCode,
        bankTieUpCode: data.bankTieUpCode,
        developmentAuthorityCode: data.developmentAuthorityCode,
        electricityProviderCode: data.electricityProviderCode,
        specNotes: data.specNotes,
        createdBy: actorId,
        updatedBy: actorId,
        documents: {
          create: documents.map((d, i) => ({
            typeCode: d.typeCode ?? null,
            name: d.name,
            remarks: d.remarks ?? null,
            fileUrl: d.fileUrl,
            fileName: d.fileName ?? null,
            mimeType: d.mimeType ?? null,
            fileSize: d.fileSize ?? null,
            sortOrder: d.sortOrder ?? i,
          })),
        },
      },
      include,
    });
    emitErpUpdate({ module: 'projects', id: row.id, action: 'created' });
    return row;
  },

  async update(id: string, body: Record<string, unknown>, actorId: string) {
    await this.getById(id);
    const data = mapBody(body);
    if (data.name === null) throw new Error('Project name is required');

    const documents = Array.isArray(body.documents) ? parseDocuments(body.documents) : null;

    return prisma.$transaction(async (tx) => {
      if (documents) {
        const keepIds = documents.map((d) => d.id).filter((x): x is string => Boolean(x));
        await tx.erpProjectDocument.deleteMany({
          where: {
            projectId: id,
            ...(keepIds.length ? { id: { notIn: keepIds } } : {}),
          },
        });
        for (const [i, d] of documents.entries()) {
          const payload = {
            typeCode: d.typeCode ?? null,
            name: d.name,
            remarks: d.remarks ?? null,
            fileUrl: d.fileUrl,
            fileName: d.fileName ?? null,
            mimeType: d.mimeType ?? null,
            fileSize: d.fileSize ?? null,
            sortOrder: d.sortOrder ?? i,
          };
          if (d.id) {
            await tx.erpProjectDocument.update({
              where: { id: d.id },
              data: payload,
            });
          } else {
            await tx.erpProjectDocument.create({
              data: { ...payload, projectId: id },
            });
          }
        }
      }

      if (data.purchaseCode) {
        const conflict = await tx.erpProject.findFirst({
          where: { purchaseCode: data.purchaseCode, NOT: { id } },
        });
        if (conflict) throw new Error(`Purchase code ${data.purchaseCode} already exists`);
      }

      if (data.docSequenceStart != null && data.docSequenceStart < 1) {
        throw new Error('PR/PO start number must be 1–9999');
      }

      const updated = await tx.erpProject.update({
        where: { id },
        data: {
          ...(data.name != null ? { name: data.name } : {}),
          ...(data.purchaseCode != null ? { purchaseCode: data.purchaseCode } : {}),
          ...(data.docSequenceStart != null ? { docSequenceStart: data.docSequenceStart } : {}),
          organizationId: data.organizationId,
          instituteId: data.instituteId,
          categoryCode: data.categoryCode,
          subCategoryCode: data.subCategoryCode,
          structureCode: data.structureCode,
          segmentCode: data.segmentCode,
          reraNo: data.reraNo,
          expectedCompletionDate: data.expectedCompletionDate,
          notes: data.notes,
          statusCode: data.statusCode,
          ownerEmployeeId: data.ownerEmployeeId,
          totalProjectArea: data.totalProjectArea,
          areaUnitCode: data.areaUnitCode,
          estimatedCost: data.estimatedCost,
          imageUrl: data.imageUrl,
          address: data.address,
          landmark: data.landmark,
          countryCode: data.countryCode,
          stateCode: data.stateCode,
          cityCode: data.cityCode,
          areaCode: data.areaCode,
          pincode: data.pincode,
          totalPlotArea: data.totalPlotArea,
          amenitiesCode: data.amenitiesCode,
          livabilityCode: data.livabilityCode,
          bankTieUpCode: data.bankTieUpCode,
          developmentAuthorityCode: data.developmentAuthorityCode,
          electricityProviderCode: data.electricityProviderCode,
          specNotes: data.specNotes,
          updatedBy: actorId,
        },
        include,
      });
      emitErpUpdate({ module: 'projects', id: updated.id, action: 'updated' });
      return updated;
    });
  },

  async remove(id: string) {
    await this.getById(id);
    await prisma.erpProject.delete({ where: { id } });
    emitErpUpdate({ module: 'projects', id, action: 'deleted' });
    return { id, deleted: true };
  },
};
