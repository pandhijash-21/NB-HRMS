import { prisma } from '../../config/prisma';
import { notifyUsers } from '../push/notifyUsers';
import {
  DIARY_RATINGS,
  DiaryActor,
  DiaryListQuery,
  normalizeMobile,
  normalizeRating,
} from './businessDiary.types';

function asPrisma() {
  return prisma as any;
}

async function nextSerialNo(): Promise<number> {
  const row = await asPrisma().businessDiaryEntry.findFirst({
    where: {},
    orderBy: { serialNo: 'desc' },
    select: { serialNo: true },
  });
  return Number(row?.serialNo || 0) + 1;
}

async function userIdForEmployee(employeeId: number | null | undefined): Promise<string | null> {
  if (employeeId == null || !Number.isFinite(Number(employeeId))) return null;
  const row = await prisma.user.findFirst({
    where: { employeeId: Number(employeeId), isActive: true, deletedAt: null },
    select: { id: true },
  });
  return row?.id ?? null;
}

async function resolveEmployee(ref: { employeeId?: number | null; name?: string | null; email?: string | null }) {
  if (ref.employeeId && Number.isFinite(Number(ref.employeeId))) {
    const byId = await prisma.employeeGeneralInfo.findFirst({
      where: { employeeId: Number(ref.employeeId) },
      select: { employeeId: true, fullName: true },
    });
    if (byId) return { employeeId: byId.employeeId, name: byId.fullName };
  }
  const name = String(ref.name || '').trim();
  const email = String(ref.email || '').trim().toLowerCase();
  if (email) {
    const byEmailAddr = await prisma.employeeAddress.findFirst({
      where: {
        OR: [
          { personalEmail: { equals: email, mode: 'insensitive' } },
          { instituteEmail: { equals: email, mode: 'insensitive' } },
        ],
      },
      select: { employeeId: true },
    });
    if (byEmailAddr?.employeeId != null) {
      const gi = await prisma.employeeGeneralInfo.findFirst({
        where: { employeeId: byEmailAddr.employeeId },
        select: { employeeId: true, fullName: true },
      });
      if (gi) return { employeeId: gi.employeeId, name: gi.fullName };
    }
  }
  if (name) {
    const byName = await prisma.employeeGeneralInfo.findFirst({
      where: { fullName: { equals: name, mode: 'insensitive' } },
      select: { employeeId: true, fullName: true },
    });
    if (byName) return { employeeId: byName.employeeId, name: byName.fullName };
  }
  return null;
}

function scopeWhere(actor: DiaryActor) {
  if (actor.viewAll || actor.manage) return {};
  const empId = actor.employeeId != null ? Number(actor.employeeId) : null;
  const ors: any[] = [];
  if (empId != null && Number.isFinite(empId)) {
    ors.push({ assignedToEmployeeId: empId });
    ors.push({ createdByEmployeeId: empId });
  }
  if (actor.userId) ors.push({ createdByUserId: actor.userId });
  if (!ors.length) return { id: '__none__' };
  return { OR: ors };
}

async function writeAudit(opts: {
  entryId: string;
  action: string;
  actor: DiaryActor;
  before?: unknown;
  after?: unknown;
  note?: string;
}) {
  await asPrisma().businessDiaryAudit.create({
    data: {
      entryId: opts.entryId,
      action: opts.action,
      actorId: opts.actor.userId || null,
      actorName: opts.actor.name || null,
      before: opts.before ?? undefined,
      after: opts.after ?? undefined,
      note: opts.note || null,
    },
  });
}

function sanitizePatch(input: Record<string, any>) {
  const data: any = {};
  const str = (k: string, src?: string) => {
    const key = src || k;
    if (input[key] !== undefined) {
      const v = input[key];
      data[k] = v == null || v === '' ? null : String(v).trim() || null;
    }
  };
  str('officeBranch');
  str('departmentCategory');
  str('liaisonName');
  str('city');
  str('companyName');
  str('contactName');
  str('companyEmail');
  str('remarks');
  str('frontImageUrl');
  str('backImageUrl');
  str('assignedToName');
  if (input.mobileNumber !== undefined || input.mobile !== undefined) {
    data.mobileNumber = normalizeMobile(input.mobileNumber ?? input.mobile);
  }
  if (input.alternateNumber !== undefined) {
    data.alternateNumber = normalizeMobile(input.alternateNumber);
  }
  if (input.year !== undefined) {
    const y = Number(input.year);
    data.year = Number.isFinite(y) ? Math.trunc(y) : null;
  }
  if (input.rating !== undefined) {
    data.rating = normalizeRating(input.rating);
  }
  if (input.assignedToEmployeeId !== undefined) {
    const id = Number(input.assignedToEmployeeId);
    data.assignedToEmployeeId = Number.isFinite(id) ? id : null;
  }
  if (data.rating && !DIARY_RATINGS.includes(data.rating)) {
    throw new Error('Rating must be GOOD, BETTER, or BEST');
  }
  return data;
}

export const businessDiaryService = {
  async listInbox(actor: DiaryActor) {
    if (!actor.viewAll && !actor.manage) {
      throw Object.assign(new Error('Only reception/admin can view the visitor inbox'), { status: 403 });
    }
    const linked = await asPrisma().businessDiaryEntry.findMany({
      where: { visitorLogId: { not: null }, deletedAt: null },
      select: { visitorLogId: true },
    });
    const linkedIds = new Set(linked.map((r: any) => r.visitorLogId).filter(Boolean));
    const visitors = await asPrisma().visitorLog.findMany({
      where: { status: 'CHECKED_IN' },
      orderBy: { checkInTime: 'desc' },
      take: 200,
    });
    return visitors
      .filter((v: any) => !linkedIds.has(v.id))
      .map((v: any) => ({
        visitorId: v.id,
        visitorName: v.visitorName,
        phoneNumber: v.phoneNumber,
        companyName: v.companyName,
        purpose: v.purpose,
        hostEmployeeId: v.hostEmployeeId,
        buildingName: v.buildingName,
        checkInTime: v.checkInTime,
        visitorType: v.visitorType,
      }));
  },

  async shareVisitor(
    visitorId: string,
    opts: {
      assignedToEmployeeId?: number | null;
      officeBranch?: string | null;
      note?: string | null;
    },
    actor: DiaryActor,
  ) {
    if (!actor.manage && !actor.viewAll) {
      throw Object.assign(new Error('Only reception/admin can share visitors into Business Diary'), { status: 403 });
    }
    const visitor = await asPrisma().visitorLog.findUnique({ where: { id: visitorId } });
    if (!visitor) throw Object.assign(new Error('Visitor not found'), { status: 404 });
    if (String(visitor.status) !== 'CHECKED_IN') {
      throw Object.assign(new Error('Only checked-in visitors can be shared to Business Diary'), { status: 400 });
    }
    const existing = await asPrisma().businessDiaryEntry.findFirst({
      where: { visitorLogId: visitorId, deletedAt: null },
    });
    if (existing) {
      throw Object.assign(new Error('This visitor is already in Business Diary'), { status: 409, entry: existing });
    }

    // Default to host when caller omits assignee; explicit null keeps unassigned.
    let emp: { employeeId: number; name: string } | null = null;
    if (opts.assignedToEmployeeId != null && Number.isFinite(Number(opts.assignedToEmployeeId))) {
      emp = await resolveEmployee({ employeeId: opts.assignedToEmployeeId });
      if (!emp) throw Object.assign(new Error('Assigned employee not found'), { status: 400 });
    } else if (opts.assignedToEmployeeId === undefined && visitor.hostEmployeeId != null) {
      emp = await resolveEmployee({ employeeId: Number(visitor.hostEmployeeId) });
    }

    const serialNo = await nextSerialNo();
    const entry = await asPrisma().businessDiaryEntry.create({
      data: {
        serialNo,
        officeBranch: opts.officeBranch?.trim() || 'MUMB',
        assignedToEmployeeId: emp?.employeeId ?? null,
        assignedToName: emp?.name ?? null,
        contactName: visitor.visitorName,
        mobileNumber: normalizeMobile(visitor.phoneNumber),
        companyName: visitor.companyName || null,
        companyEmail: visitor.email || null,
        remarks: visitor.purpose || null,
        visitorLogId: visitor.id,
        source: 'VISITOR',
        status: emp ? 'SHARED' : 'OPEN',
        createdByUserId: actor.userId || null,
        createdByEmployeeId: actor.employeeId != null ? Number(actor.employeeId) : null,
        sharedAt: new Date(),
        sharedByUserId: actor.userId || null,
        year: new Date().getFullYear(),
      },
    });
    await writeAudit({
      entryId: entry.id,
      action: 'SHARE_VISITOR',
      actor,
      after: entry,
      note: opts.note || undefined,
    });

    if (emp) {
      const userId = await userIdForEmployee(emp.employeeId);
      if (userId) {
        await notifyUsers({
          userIds: [userId],
          title: 'Business Diary assignment',
          body: `${visitor.visitorName} was shared to your Business Diary`,
          kind: 'business_diary_assigned',
          path: `/business-diary?id=${encodeURIComponent(entry.id)}`,
          persist: true,
          socket: true,
          push: true,
          id: `business-diary:${entry.id}:share`,
          skipPermissionFilter: true,
          catalogKey: null,
        });
      }
    }
    return entry;
  },

  async list(query: DiaryListQuery, actor: DiaryActor) {
    const page = Math.max(1, Number(query.page) || 1);
    const pageSize = Math.min(100, Math.max(1, Number(query.pageSize) || 25));
    const where: any = { deletedAt: null, ...scopeWhere(actor) };
    if (query.department) where.departmentCategory = { contains: query.department, mode: 'insensitive' };
    if (query.city) where.city = { contains: query.city, mode: 'insensitive' };
    if (query.year) where.year = Number(query.year);
    if (query.rating) where.rating = normalizeRating(query.rating) || query.rating;
    // Hard own-scope: employees cannot probe other assignees via filter.
    if (actor.viewAll || actor.manage) {
      if (query.assignedToEmployeeId) where.assignedToEmployeeId = Number(query.assignedToEmployeeId);
    } else if (actor.employeeId != null) {
      // Keep scopeWhere OR; ignore client assignee filter to prevent enumeration.
    } else {
      where.id = '__none__';
    }
    if (query.officeBranch) where.officeBranch = { contains: query.officeBranch, mode: 'insensitive' };
    if (query.search?.trim()) {
      const q = query.search.trim();
      where.AND = [
        ...(where.AND || []),
        {
          OR: [
            { contactName: { contains: q, mode: 'insensitive' } },
            { companyName: { contains: q, mode: 'insensitive' } },
            { mobileNumber: { contains: q } },
            { companyEmail: { contains: q, mode: 'insensitive' } },
            { liaisonName: { contains: q, mode: 'insensitive' } },
            { city: { contains: q, mode: 'insensitive' } },
            { assignedToName: { contains: q, mode: 'insensitive' } },
          ],
        },
      ];
    }

    const sortMap: Record<string, string> = {
      serialNo: 'serialNo',
      companyName: 'companyName',
      contactName: 'contactName',
      city: 'city',
      year: 'year',
      rating: 'rating',
      createdAt: 'createdAt',
      assignedToName: 'assignedToName',
    };
    const sortKey = sortMap[String(query.sort || 'serialNo')] || 'serialNo';
    const order = query.order === 'asc' ? 'asc' : 'desc';

    const [total, rows] = await Promise.all([
      asPrisma().businessDiaryEntry.count({ where }),
      asPrisma().businessDiaryEntry.findMany({
        where,
        orderBy: { [sortKey]: order },
        skip: (page - 1) * pageSize,
        take: pageSize,
      }),
    ]);
    return { total, page, pageSize, rows };
  },

  async get(id: string, actor: DiaryActor) {
    const entry = await asPrisma().businessDiaryEntry.findFirst({
      where: { id, deletedAt: null, ...scopeWhere(actor) },
    });
    if (!entry) throw Object.assign(new Error('Business Diary entry not found'), { status: 404 });
    const audits = await asPrisma().businessDiaryAudit.findMany({
      where: { entryId: id },
      orderBy: { createdAt: 'desc' },
      take: 50,
    });
    return { ...entry, audits };
  },

  async create(input: Record<string, any>, actor: DiaryActor) {
    if (!actor.manage && !actor.viewAll && !actor.employeeId) {
      throw Object.assign(new Error('Not allowed to create Business Diary entries'), { status: 403 });
    }
    const data = sanitizePatch(input);
    // Store Front/Back as provided URL/text (no download/re-upload on create/import).
    if (!actor.manage && !actor.viewAll) {
      // Employees may only create rows assigned to themselves.
      data.assignedToEmployeeId = Number(actor.employeeId);
      data.assignedToName = actor.name || data.assignedToName || null;
    } else if (data.assignedToEmployeeId) {
      const emp = await resolveEmployee({ employeeId: data.assignedToEmployeeId, name: data.assignedToName });
      if (emp) {
        data.assignedToEmployeeId = emp.employeeId;
        data.assignedToName = emp.name;
      }
    }
    const serialNo = await nextSerialNo();
    const sourceRaw = String(input.source || 'MANUAL').toUpperCase();
    const source = sourceRaw === 'IMPORT' || sourceRaw === 'VISITOR' ? sourceRaw : 'MANUAL';
    const entry = await asPrisma().businessDiaryEntry.create({
      data: {
        ...data,
        serialNo,
        source,
        status: 'OPEN',
        createdByUserId: actor.userId || null,
        createdByEmployeeId: actor.employeeId != null ? Number(actor.employeeId) : null,
        year: data.year ?? new Date().getFullYear(),
      },
    });
    await writeAudit({ entryId: entry.id, action: 'CREATE', actor, after: entry });
    return entry;
  },

  async update(id: string, input: Record<string, any>, actor: DiaryActor) {
    const existing = await asPrisma().businessDiaryEntry.findFirst({
      where: { id, deletedAt: null, ...scopeWhere(actor) },
    });
    if (!existing) throw Object.assign(new Error('Business Diary entry not found'), { status: 404 });
    const canEdit =
      actor.manage ||
      actor.viewAll ||
      (actor.employeeId != null &&
        (existing.assignedToEmployeeId === Number(actor.employeeId) ||
          existing.createdByEmployeeId === Number(actor.employeeId)));
    if (!canEdit) throw Object.assign(new Error('Not allowed to edit this record'), { status: 403 });

    const data = sanitizePatch(input);
    if (data.assignedToEmployeeId != null) {
      if (!actor.manage && !actor.viewAll) {
        throw Object.assign(new Error('Only reception/admin can reassign records'), { status: 403 });
      }
      const emp = await resolveEmployee({ employeeId: data.assignedToEmployeeId, name: data.assignedToName });
      if (!emp) throw Object.assign(new Error('Assigned employee not found'), { status: 400 });
      data.assignedToEmployeeId = emp.employeeId;
      data.assignedToName = emp.name;
    }
    data.updatedByUserId = actor.userId || null;
    const updated = await asPrisma().businessDiaryEntry.update({ where: { id }, data });
    await writeAudit({ entryId: id, action: 'UPDATE', actor, before: existing, after: updated });
    return updated;
  },

  async remove(id: string, actor: DiaryActor) {
    if (!actor.manage) {
      throw Object.assign(new Error('Only reception/admin can delete Business Diary records'), { status: 403 });
    }
    const existing = await asPrisma().businessDiaryEntry.findFirst({ where: { id, deletedAt: null } });
    if (!existing) throw Object.assign(new Error('Business Diary entry not found'), { status: 404 });
    const updated = await asPrisma().businessDiaryEntry.update({
      where: { id },
      data: { deletedAt: new Date(), updatedByUserId: actor.userId || null },
    });
    await writeAudit({ entryId: id, action: 'DELETE', actor, before: existing, after: updated });
    return { ok: true };
  },

  resolveEmployee,
  nextSerialNo,
  sanitizePatch,
  scopeWhere,
  writeAudit,
};
