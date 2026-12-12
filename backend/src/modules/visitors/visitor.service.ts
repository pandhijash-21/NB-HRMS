import { randomBytes, randomInt, scryptSync, timingSafeEqual } from 'crypto';
import { prisma } from '../../config/prisma';
import { env } from '../../config/env';
import { emitErpUpdate } from '../collaboration/socket';
import { hubApiService } from '../hub/hub.service';
import { crmService } from '../crm/crm.service';
import { checkRateLimit } from '../push/rateLimit';
import {
  formatInKolkata,
  isWithinScheduleWindow,
  scheduleWindowRefusalMessage,
  normalizeIndianMobile,
  parseExpectedAt,
} from './visitorSchedule';
import { sendVisitorEntryCodeWhatsApp } from './visitorWhatsapp';

const CP_VISITOR_TYPES = new Set(['CHANNEL_PARTNER', 'VISITOR_CP']);
/** Types that require company + client name on the minimal walk-in form. */
const COMPANY_CLIENT_TYPES = new Set(['CHANNEL_PARTNER', 'VISITOR_CP', 'DSA', 'CP']);
const ENTRY_CODE_ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const SCANNER_SESSION_HOURS = 12;

export type ScanVia = 'QR_DESK' | 'QR_LINK' | 'PUBLIC_FORM' | 'ENTRY_CODE';

export class VisitorScanError extends Error {
  readonly status: number;
  readonly visitor?: any;
  constructor(message: string, visitor?: any, status = 400) {
    super(message);
    this.name = 'VisitorScanError';
    this.visitor = visitor;
    this.status = status;
    // Ensure `instanceof VisitorScanError` works across CJS/ES interop boundaries.
    Object.setPrototypeOf(this, VisitorScanError.prototype);
  }
}

function frontendBase() {
  return (env.FRONTEND_URL || 'http://localhost:3000').replace(/\/+$/, '');
}

function last10(value?: string | null) {
  const digits = (value || '').replace(/\D/g, '');
  return digits.length >= 10 ? digits.slice(-10) : digits;
}

function nameTokens(value?: string | null) {
  return (value || '')
    .toLowerCase()
    .replace(/[^a-z0-9 ]/g, ' ')
    .split(/\s+/)
    .filter((t) => t.length > 1);
}

function nameSimilarity(a?: string | null, b?: string | null) {
  const ta = new Set(nameTokens(a));
  const tb = new Set(nameTokens(b));
  if (ta.size === 0 || tb.size === 0) return 0;
  let common = 0;
  ta.forEach((t) => {
    if (tb.has(t)) common++;
  });
  return common / Math.max(ta.size, tb.size);
}

function hashPin(pin: string) {
  const salt = randomBytes(16).toString('hex');
  const hash = scryptSync(pin, salt, 32).toString('hex');
  return `${salt}:${hash}`;
}

function verifyPin(pin: string, stored: string) {
  const [salt, hash] = stored.split(':');
  if (!salt || !hash) return false;
  const candidate = scryptSync(pin, salt, 32);
  const expected = Buffer.from(hash, 'hex');
  return candidate.length === expected.length && timingSafeEqual(candidate, expected);
}

function normalizeMemberNames(value?: string | null) {
  const names = (value || '')
    .split(',')
    .map((n) => n.trim())
    .filter(Boolean);
  return names.length ? names.join(', ') : null;
}

export interface CheckInVisitorInput {
  visitorName: string;
  phoneNumber: string;
  email?: string;
  companyName?: string;
  clientName?: string;
  photoUrl?: string;
  govIdType?: string;
  govIdNumber?: string;
  visitorType: string;
  purpose: string;
  meetingLocation?: string;
  hostEmployeeId: number;
  assetsDeclared?: string;
  vehicleNumber?: string;
  remarks?: string;
  passNumber?: string;
  subOrganization?: string;
  buildingId?: string;
  buildingName?: string;
  assignedToEmployeeId?: number;
  assignedToName?: string;
  currentlyHandledById?: number;
  currentlyHandledByName?: string;
  hubPartnerId?: string;
  isNewCp?: boolean;
  membersCount?: number;
  memberNames?: string;
  /** false creates EXPECTED visit (schedule); true checks in immediately */
  checkInNow?: boolean;
  expectedAt?: string;
  referredByCpId?: string;
  referredByCpName?: string;
  crmLeadId?: string;
  cpMatchScore?: number;
  /** DESK | PUBLIC_FORM | ENTRY_CODE | QR_DESK | QR_LINK */
  checkInVia?: string;
  /** When true, send WhatsApp entry code after scheduling (default true for pre-register) */
  sendWhatsApp?: boolean;
}

function needsCompanyClient(visitorType: string) {
  return COMPANY_CLIENT_TYPES.has((visitorType || '').toUpperCase());
}

function assertMinimalWalkInFields(input: {
  visitorName?: string;
  phoneNumber?: string;
  hostEmployeeId?: number;
  purpose?: string;
  visitorType?: string;
  companyName?: string;
  clientName?: string;
}) {
  if (!String(input.visitorName || '').trim()) throw new Error('Visitor name is required');
  const phone = normalizeIndianMobile(input.phoneNumber);
  if (!phone) throw new Error('Valid 10-digit Indian mobile number is required');
  if (!input.hostEmployeeId || !Number.isFinite(Number(input.hostEmployeeId))) {
    throw new Error('Host employee (To meet) is required');
  }
  if (!String(input.purpose || '').trim()) throw new Error('Purpose is required');
  const type = (input.visitorType || 'CLIENT').toUpperCase();
  if (needsCompanyClient(type)) {
    if (!String(input.companyName || '').trim()) throw new Error('Company name is required for CP / DSA');
    if (!String(input.clientName || '').trim()) throw new Error('Client name is required for CP / DSA');
  }
  return { phone, visitorType: type };
}

export const visitorService = {
  async generatePassNumber(prefix?: string): Promise<string> {
    const configured = prefix || (await this.getConfig()).passNumberPrefix || 'NB-VIS-';
    const dateStr = new Date().toISOString().slice(0, 10).replace(/-/g, '');
    for (let attempt = 0; attempt < 8; attempt++) {
      const candidate = `${configured}${dateStr}-${randomInt(1000, 10000)}`;
      const clash = await (prisma as any).visitorLog.findUnique({ where: { passNumber: candidate } });
      if (!clash) return candidate;
    }
    return `${configured}${dateStr}-${randomBytes(3).toString('hex').toUpperCase()}`;
  },

  async generateEntryCode(): Promise<string> {
    for (let attempt = 0; attempt < 10; attempt++) {
      let code = '';
      for (let i = 0; i < 6; i++) code += ENTRY_CODE_ALPHABET[randomInt(ENTRY_CODE_ALPHABET.length)];
      const clash = await (prisma as any).visitorLog.findUnique({ where: { entryCode: code } });
      if (!clash) return code;
    }
    throw new Error('Could not generate a unique entry code, please retry');
  },

  passLink(qrToken: string) {
    return `${frontendBase()}/visitor-pass/${qrToken}`;
  },

  /** Lifetime, never-expiring public self check-in URL (poster QR) — building-specific only. */
  entryPosterUrl(buildingId: string) {
    const id = String(buildingId || '').trim();
    if (!id) throw new Error('buildingId is required for the entry poster URL');
    return `${frontendBase()}/visitor-entry/${id}`;
  },

  async enrichVisitors(rows: any[]) {
    const hostIds = Array.from(
      new Set(rows.map((r) => r.hostEmployeeId).filter((id: any) => typeof id === 'number')),
    ) as number[];
    const hosts = hostIds.length
      ? await prisma.employeeGeneralInfo.findMany({
          where: { employeeId: { in: hostIds } },
          select: { employeeId: true, fullName: true, department: true, designation: true },
        })
      : [];
    const byId = new Map(hosts.map((h) => [h.employeeId, h]));
    return rows.map((r) => {
      const host = byId.get(r.hostEmployeeId);
      return {
        ...r,
        hostName: host?.fullName ?? null,
        hostDepartment: host?.department ?? null,
        hostDesignation: host?.designation ?? null,
        passLink: r.qrToken ? this.passLink(r.qrToken) : null,
      };
    });
  },

  async enrichVisitor(row: any) {
    if (!row) return row;
    const [enriched] = await this.enrichVisitors([row]);
    return enriched;
  },

  requireBuildingForInOut(buildingId?: string | null, buildingName?: string | null) {
    const id = String(buildingId || '').trim();
    const name = String(buildingName || '').trim();
    if (id || (name && name !== '—')) return;
    throw new Error('Add a building before checking in');
  },

  async checkIn(input: CheckInVisitorInput, receptionistId?: string) {
    const passNumber = input.passNumber?.trim() || (await this.generatePassNumber());
    const visitorType = (input.visitorType || 'CLIENT').toUpperCase();
    const isCp = CP_VISITOR_TYPES.has(visitorType);
    const isCpCustomer = visitorType === 'CP_CUSTOMER';
    const checkInNow = input.checkInNow !== false;
    if (checkInNow) {
      this.requireBuildingForInOut(input.buildingId, input.buildingName);
    }
    const expectedAt = parseExpectedAt(input.expectedAt);
    if (!checkInNow && !expectedAt) {
      throw new Error('Scheduled visits require both date and time (expectedAt)');
    }
    const phone = normalizeIndianMobile(input.phoneNumber) || String(input.phoneNumber || '').trim();
    const effectiveHostId =
      input.currentlyHandledById ?? input.assignedToEmployeeId ?? input.hostEmployeeId;
    const assignedToId = isCp ? (input.assignedToEmployeeId ?? effectiveHostId) : null;
    const handledById = isCp ? (input.currentlyHandledById ?? assignedToId ?? effectiveHostId) : null;

    let isNewCp = Boolean(input.isNewCp) || visitorType === 'VISITOR_CP';
    if (isCp && !input.hubPartnerId) {
      const existingCp = await hubApiService.lookupChannelPartnerByPhone(phone).catch(() => null);
      if (!existingCp) {
        isNewCp = true;
      }
    }

    const membersCount = Math.max(1, Math.min(500, Math.floor(Number(input.membersCount) || 1)));
    const [qrToken, entryCode] = await Promise.all([
      Promise.resolve(randomBytes(16).toString('hex')),
      this.generateEntryCode(),
    ]);

    const via = checkInNow ? (input.checkInVia || 'DESK') : null;

    const row = await (prisma as any).visitorLog.create({
      data: {
        passNumber,
        qrToken,
        entryCode,
        membersCount,
        memberNames: normalizeMemberNames(input.memberNames),
        expectedAt: expectedAt,
        referredByCpId: isCpCustomer ? (input.referredByCpId?.trim() || null) : null,
        referredByCpName: isCpCustomer ? (input.referredByCpName?.trim() || null) : null,
        crmLeadId: input.crmLeadId?.trim() || null,
        cpMatchScore: isCpCustomer && Number.isFinite(Number(input.cpMatchScore))
          ? Math.round(Number(input.cpMatchScore))
          : null,
        checkInVia: via,
        visitorName: input.visitorName.trim(),
        phoneNumber: phone,
        email: input.email?.trim() || null,
        companyName: input.companyName?.trim() || null,
        clientName: input.clientName?.trim() || null,
        photoUrl: input.photoUrl || null,
        govIdType: input.govIdType || null,
        govIdNumber: input.govIdNumber?.trim() || null,
        visitorType,
        purpose: input.purpose.trim(),
        meetingLocation: input.meetingLocation?.trim() || null,
        hostEmployeeId: effectiveHostId,
        assetsDeclared: input.assetsDeclared?.trim() || null,
        vehicleNumber: input.vehicleNumber?.trim() || null,
        remarks: input.remarks?.trim() || null,
        status: checkInNow ? 'CHECKED_IN' : 'EXPECTED',
        checkInTime: checkInNow ? new Date() : (expectedAt || new Date()),
        receptionistId: receptionistId || null,
        subOrganization: input.subOrganization || null,
        buildingId: input.buildingId || null,
        buildingName: input.buildingName || null,
        assignedToEmployeeId: assignedToId,
        assignedToName: isCp ? (input.assignedToName?.trim() || null) : null,
        currentlyHandledById: handledById,
        currentlyHandledByName: isCp
          ? (input.currentlyHandledByName?.trim() || input.assignedToName?.trim() || null)
          : null,
        hubPartnerId: isCp ? (input.hubPartnerId?.trim() || null) : null,
        isNewCp: isCp ? isNewCp : false,
      },
    });

    if (isCp) {
      try {
        await hubApiService.upsertPartnerAssignment({
          hubPartnerId: input.hubPartnerId || null,
          email: input.email || null,
          phone,
          companyOrFirmName: input.companyName || null,
          contactPersonName: input.visitorName,
          assignedToEmployeeId: assignedToId,
          assignedToName: input.assignedToName || null,
          isNewCp,
        });
      } catch (_) {}
    }

    try {
      emitErpUpdate('visitors', 'desk', checkInNow ? 'check-in' : 'pre-register');
    } catch (_) {}

    try {
      const { notifyVisitorHost } = require('../push/visitorNotify') as typeof import('../push/visitorNotify');
      await notifyVisitorHost({
        hostEmployeeId: effectiveHostId,
        visitorName: row.visitorName,
        event: checkInNow ? 'CHECKED_IN' : 'EXPECTED',
        visitorId: row.id,
        expectedAt: row.expectedAt ?? null,
      });
    } catch (_) {}

    let whatsapp: any = null;
    if (!checkInNow && input.sendWhatsApp !== false && expectedAt && entryCode) {
      whatsapp = await this.dispatchEntryCodeWhatsApp(row);
    }

    const enriched = await this.enrichVisitor(row);
    return whatsapp ? { ...enriched, whatsapp } : enriched;
  },

  async dispatchEntryCodeWhatsApp(row: any) {
    if (!row?.entryCode || !row?.expectedAt) {
      return { success: false, error: 'Missing entry code or scheduled time' };
    }
    const result = await sendVisitorEntryCodeWhatsApp({
      phone: row.phoneNumber,
      visitorName: row.visitorName,
      entryCode: row.entryCode,
      expectedAt: new Date(row.expectedAt),
      buildingName: row.buildingName,
    });
    if (result.success) {
      try {
        await (prisma as any).visitorLog.update({
          where: { id: row.id },
          data: { codeSentAt: new Date() },
        });
      } catch (_) {}
    }
    return result;
  },

  /** Checkout recording retired — keep method for API compatibility; always reject new checkouts. */
  async checkOut(_id: string, _remarks?: string, _via?: string) {
    throw new VisitorScanError(
      'Visitor checkout recording has been removed. Entry-only mode is active; historical check-out data remains readable.',
      undefined,
      410,
    );
  },

  /** Desk check-in of a pre-registered (EXPECTED) visitor without scanning. */
  async checkInExpected(id: string, via = 'DESK') {
    const existing = await (prisma as any).visitorLog.findUnique({ where: { id } });
    if (!existing) throw new Error('Visitor log not found');
    if (existing.status !== 'EXPECTED') {
      throw new Error(
        existing.status === 'CHECKED_IN' ? 'Visitor is already checked in' : 'This pass has already been used',
      );
    }
    this.requireBuildingForInOut(existing.buildingId, existing.buildingName);
    const updated = await (prisma as any).visitorLog.update({
      where: { id },
      data: { status: 'CHECKED_IN', checkInTime: new Date(), checkInVia: via },
    });
    try {
      emitErpUpdate('visitors', 'desk', 'check-in');
    } catch (_) {}
    try {
      const { notifyVisitorHost } = require('../push/visitorNotify') as typeof import('../push/visitorNotify');
      await notifyVisitorHost({
        hostEmployeeId: updated.hostEmployeeId,
        visitorName: updated.visitorName,
        event: 'CHECKED_IN',
        visitorId: updated.id,
      });
    } catch (_) {}
    return this.enrichVisitor(updated);
  },

  async preRegister(input: CheckInVisitorInput, receptionistId?: string) {
    return this.checkIn({ ...input, checkInNow: false }, receptionistId);
  },

  async findByScanCode(code: string) {
    const raw = (code || '').trim();
    if (!raw) return null;
    let token = raw;
    if (raw.startsWith('{')) {
      try {
        const parsed = JSON.parse(raw);
        token = String(parsed.k || parsed.token || parsed.code || '');
      } catch {
        token = raw;
      }
    } else {
      const fromUrl = raw.match(/visitor-pass\/([a-f0-9]{32})/i);
      if (fromUrl) token = fromUrl[1];
    }
    if (/^[a-f0-9]{32}$/i.test(token)) {
      return (prisma as any).visitorLog.findUnique({ where: { qrToken: token.toLowerCase() } });
    }
    const entry = token.replace(/[\s-]/g, '').toUpperCase();
    if (/^[A-Z0-9]{6}$/.test(entry)) {
      return (prisma as any).visitorLog.findUnique({ where: { entryCode: entry } });
    }
    return null;
  },

  async desksShareLocation(a?: string | null, b?: string | null) {
    if (!a || !b || a === b) return true;
    const desks = await (prisma as any).visitorBuilding.findMany({
      where: { id: { in: [a, b] } },
      select: { id: true, attendanceLocationId: true },
    });
    if (desks.length < 2) return true;
    return Boolean(desks[0].attendanceLocationId) && desks[0].attendanceLocationId === desks[1].attendanceLocationId;
  },

  /**
   * Scan a visitor QR or entry code: EXPECTED -> check in only (entry-only mode).
   */
  async scan(code: string, ctx: { via: ScanVia; buildingId?: string | null }) {
    const visitor = await this.findByScanCode(code);
    if (!visitor) throw new VisitorScanError('Invalid or unknown visitor pass', undefined, 404);

    if (visitor.status === 'CANCELLED') {
      throw new VisitorScanError('This visit was cancelled', await this.enrichVisitor(visitor), 409);
    }

    if (ctx.buildingId && visitor.buildingId && !(await this.desksShareLocation(ctx.buildingId, visitor.buildingId))) {
      throw new VisitorScanError(
        `This pass belongs to ${visitor.buildingName || 'another building'}`,
        await this.enrichVisitor(visitor),
        409,
      );
    }

    try {
      this.requireBuildingForInOut(visitor.buildingId, visitor.buildingName);
    } catch (e: any) {
      throw new VisitorScanError(
        e?.message || 'Add a building before checking in',
        await this.enrichVisitor(visitor),
        400,
      );
    }

    if (visitor.status === 'EXPECTED') {
      if (visitor.expectedAt && !isWithinScheduleWindow(new Date(visitor.expectedAt))) {
        throw new VisitorScanError(
          scheduleWindowRefusalMessage(new Date(visitor.expectedAt)),
          await this.enrichVisitor(visitor),
          400,
        );
      }
      if (visitor.codeUsedAt) {
        throw new VisitorScanError('This entry code has already been used', await this.enrichVisitor(visitor), 409);
      }
      const updated = await this.checkInExpected(visitor.id, ctx.via);
      try {
        await (prisma as any).visitorLog.update({
          where: { id: updated.id },
          data: { codeUsedAt: new Date() },
        });
      } catch (_) {}
      return { action: 'CHECKED_IN' as const, visitor: await this.enrichVisitor({ ...updated, codeUsedAt: new Date() }) };
    }
    if (visitor.status === 'CHECKED_IN') {
      throw new VisitorScanError(
        'Visitor is already checked in (entry-only — checkout is not recorded)',
        await this.enrichVisitor(visitor),
        409,
      );
    }
    throw new VisitorScanError(
      visitor.status === 'CHECKED_OUT'
        ? 'This pass was already completed historically'
        : 'This pass is no longer valid',
      await this.enrichVisitor(visitor),
      409,
    );
  },

  /** Details shown on the visitor's own pass page (secret QR token only). */
  async publicPass(qrToken: string) {
    if (!/^[a-f0-9]{32}$/i.test(qrToken || '')) return null;
    const row = await (prisma as any).visitorLog.findUnique({ where: { qrToken: qrToken.toLowerCase() } });
    if (!row) return null;
    const v = await this.enrichVisitor(row);
    return {
      qrToken: v.qrToken,
      entryCode: v.entryCode,
      passNumber: v.passNumber,
      visitorName: v.visitorName,
      companyName: v.companyName,
      clientName: v.clientName,
      visitorType: v.visitorType,
      purpose: v.purpose,
      meetingLocation: v.meetingLocation,
      hostName: v.hostName,
      hostDepartment: v.hostDepartment,
      buildingName: v.buildingName,
      membersCount: v.membersCount,
      memberNames: v.memberNames,
      status: v.status,
      expectedAt: v.expectedAt,
      checkInTime: v.status === 'EXPECTED' ? null : v.checkInTime,
      checkOutTime: v.checkOutTime,
      referredByCpName: v.referredByCpName,
    };
  },

  /**
   * Guess which existing customer a CP customer visitor is, with a % score and the matching fields.
   */
  async matchCpCustomer(input: {
    phoneNumber?: string;
    visitorName?: string;
    email?: string;
    companyName?: string;
    cpId?: string;
  }) {
    const phone10 = last10(input.phoneNumber);
    const email = (input.email || '').trim().toLowerCase();
    const firstName = nameTokens(input.visitorName)[0];
    const orConds: any[] = [];
    if (phone10.length >= 10) orConds.push({ phone: { contains: phone10 } });
    if (firstName && firstName.length >= 3) orConds.push({ name: { contains: firstName, mode: 'insensitive' } });
    // CrmLead has no email column — email is scored from customFields on phone/name hits.
    if (orConds.length === 0) return { candidates: [] };

    const [leads, partners] = await Promise.all([
      prisma.crmLead.findMany({
        where: { isDeleted: false, OR: orConds },
        select: {
          id: true,
          name: true,
          phone: true,
          status: true,
          hubPartnerId: true,
          channelPartnerName: true,
          customFields: true,
          updatedAt: true,
        },
        orderBy: { updatedAt: 'desc' },
        take: 40,
      }),
      hubApiService.listChannelPartners().catch(() => []),
    ]);
    const partnerName = (id?: string | null) => {
      if (!id) return null;
      const p = partners.find((x) => x.id === id);
      return p ? p.contact_person_name || p.company_or_firm_name || null : null;
    };

    const leadEmail = (cf: any) =>
      String(cf?.email || cf?.Email || cf?.personalEmail || cf?.personal_email || '')
        .trim()
        .toLowerCase();

    const candidates = leads
      .map((lead) => {
        const cf = (lead.customFields as any) || {};
        const matched: { field: string; value: string; weight: number }[] = [];
        if (phone10.length >= 10 && last10(lead.phone) === phone10) {
          matched.push({ field: 'Phone', value: lead.phone || '', weight: 45 });
        }
        const leadMail = leadEmail(cf);
        if (email && leadMail && leadMail === email) {
          matched.push({ field: 'Email', value: leadMail, weight: 20 });
        }
        const sim = nameSimilarity(input.visitorName, lead.name);
        if (sim > 0) {
          matched.push({
            field: sim >= 0.99 ? 'Name' : 'Name (partial)',
            value: lead.name || '',
            weight: Math.round(25 * sim),
          });
        }
        const company = (input.companyName || '').trim().toLowerCase();
        const leadCompany = String(cf.companyName || cf.company || '')
          .trim()
          .toLowerCase();
        if (company && leadCompany && (company === leadCompany || leadCompany.includes(company) || company.includes(leadCompany))) {
          matched.push({ field: 'Company', value: leadCompany, weight: 10 });
        }
        const score = Math.min(100, matched.reduce((s, m) => s + m.weight, 0));
        const currentCpId = lead.hubPartnerId || null;
        const currentCpName = lead.channelPartnerName || partnerName(currentCpId);
        const sameCp = Boolean(input.cpId && currentCpId && currentCpId === input.cpId);
        return {
          leadId: lead.id,
          name: lead.name,
          phone: lead.phone,
          email: leadMail || null,
          status: lead.status,
          currentCpId,
          currentCpName,
          score,
          matchedFields: matched.map(({ field, value }) => ({ field, value })),
          sameCp,
          canTransfer: Boolean(input.cpId) && !sameCp && score >= 40,
        };
      })
      .filter((c) => c.score >= 20)
      .sort((a, b) => b.score - a.score)
      .slice(0, 5);

    return { candidates };
  },

  async transferCustomerToCp(
    leadId: string,
    dto: { toCpId: string; toCpName?: string; remarks?: string },
    userContext?: { userId?: string; employeeId?: number; role?: string },
  ) {
    const result = await crmService.transferLeadToCp(
      leadId,
      { ...dto, source: 'FRONT_DESK' },
      userContext,
    );
    try {
      emitErpUpdate('visitors', 'desk', 'cp-transfer');
    } catch (_) {}
    return result;
  },

  /** Unregistered CPs seen at the desk (VISITOR_CP), newest first, one per phone. */
  async listVisitorCps(search?: string) {
    const where: any = {
      OR: [{ visitorType: 'VISITOR_CP' }, { visitorType: 'CHANNEL_PARTNER', isNewCp: true }],
    };
    if (search?.trim()) {
      const q = search.trim();
      where.AND = [
        {
          OR: [
            { visitorName: { contains: q, mode: 'insensitive' } },
            { phoneNumber: { contains: q } },
            { companyName: { contains: q, mode: 'insensitive' } },
            { email: { contains: q, mode: 'insensitive' } },
          ],
        },
      ];
    }
    const rows = await (prisma as any).visitorLog.findMany({
      where,
      orderBy: { createdAt: 'desc' },
      take: 300,
    });
    const partners = await hubApiService.listChannelPartners().catch(() => []);
    const registered = new Set(partners.map((p) => last10(p.phone)).filter((p) => p.length >= 10));
    const byPhone = new Map<string, any>();
    for (const r of rows) {
      const key = last10(r.phoneNumber);
      if (!key || registered.has(key)) continue;
      const entry = byPhone.get(key);
      if (entry) {
        entry.visitCount++;
        continue;
      }
      byPhone.set(key, {
        phoneNumber: r.phoneNumber,
        visitorName: r.visitorName,
        email: r.email,
        companyName: r.companyName,
        lastVisitAt: r.checkInTime,
        lastBuildingName: r.buildingName,
        assignedToEmployeeId: r.assignedToEmployeeId,
        assignedToName: r.assignedToName,
        visitCount: 1,
      });
    }
    return Array.from(byPhone.values());
  },

  async lookupByPhone(phoneNumber: string) {
    const cleanPhone = phoneNumber.trim();
    const digits = cleanPhone.replace(/\D/g, '');
    const last10 = digits.length >= 10 ? digits.slice(-10) : digits;

    const [recent, cp, crmLead] = await Promise.all([
      (prisma as any).visitorLog.findFirst({
        where: { phoneNumber: cleanPhone },
        orderBy: { createdAt: 'desc' },
      }),
      hubApiService.lookupChannelPartnerByPhone(cleanPhone).catch(() => null),
      last10.length >= 6
        ? prisma.crmLead.findFirst({
            where: {
              phone: { contains: last10 },
            },
            include: {
              cpTransfers: { orderBy: { transferredAt: 'desc' } },
            },
            orderBy: { updatedAt: 'desc' },
          }).catch(() => null)
        : Promise.resolve(null),
    ]);

    if (!recent && !cp && !crmLead) return null;

    const totalVisits = recent
      ? await (prisma as any).visitorLog.count({
          where: { phoneNumber: cleanPhone },
        })
      : 0;

    const crmLeadFields = crmLead
      ? {
          crmLeadId: crmLead.id,
          crmLeadName: crmLead.name,
          crmLeadStatus: crmLead.status,
          crmLeadCpName: crmLead.channelPartnerName ?? null,
          crmLeadHubPartnerId: crmLead.hubPartnerId ?? null,
          crmLeadCpTransfers: crmLead.cpTransfers ?? [],
        }
      : {};

    if (cp) {
      return {
        visitorName: cp.contact_person_name || cp.company_or_firm_name || recent?.visitorName || '',
        phoneNumber: cp.phone || cleanPhone,
        email: cp.email || recent?.email || null,
        companyName: cp.company_or_firm_name || recent?.companyName || null,
        photoUrl: recent?.photoUrl || null,
        govIdType: recent?.govIdType || null,
        govIdNumber: recent?.govIdNumber || null,
        visitorType: 'CHANNEL_PARTNER',
        totalVisits,
        lastVisitDate: recent?.checkInTime ?? null,
        lastHostId: cp.assigned_to_employee_id ?? recent?.hostEmployeeId ?? null,
        isChannelPartner: true,
        hubPartnerId: cp.id,
        assignedToEmployeeId: cp.assigned_to_employee_id ?? null,
        assignedToName: cp.assigned_to_name ?? null,
        isNewCp: cp.is_new_cp === true,
        ...crmLeadFields,
      };
    }

    return {
      visitorName: recent?.visitorName || crmLead?.name || '',
      phoneNumber: recent?.phoneNumber || crmLead?.phone || cleanPhone,
      email: recent?.email || null,
      companyName: recent?.companyName || null,
      photoUrl: recent?.photoUrl || null,
      govIdType: recent?.govIdType || null,
      govIdNumber: recent?.govIdNumber || null,
      visitorType: recent?.visitorType || 'CLIENT',
      totalVisits,
      lastVisitDate: recent?.checkInTime ?? crmLead?.visitedAt ?? null,
      lastHostId: recent?.hostEmployeeId ?? crmLead?.assignedToId ?? null,
      isChannelPartner: recent?.visitorType === 'CHANNEL_PARTNER',
      isVisitorCp: recent?.visitorType === 'VISITOR_CP',
      hubPartnerId: recent?.hubPartnerId ?? null,
      assignedToEmployeeId: recent?.assignedToEmployeeId ?? null,
      assignedToName: recent?.assignedToName ?? null,
      isNewCp: recent?.isNewCp === true,
      referredByCpId: recent?.referredByCpId ?? null,
      referredByCpName: recent?.referredByCpName ?? null,
      ...crmLeadFields,
    };
  },

  async list(query?: {
    status?: string;
    search?: string;
    subOrganization?: string;
    buildingId?: string;
    limit?: number;
    offset?: number;
  }) {
    const where: any = {};

    if (query?.status && query.status !== 'ALL') {
      where.status = query.status;
    }

    if (query?.subOrganization) {
      where.subOrganization = query.subOrganization;
    }

    if (query?.buildingId) {
      where.buildingId = query.buildingId;
    }

    if (query?.search?.trim()) {
      const q = query.search.trim();
      where.OR = [
        { visitorName: { contains: q, mode: 'insensitive' } },
        { phoneNumber: { contains: q, mode: 'insensitive' } },
        { companyName: { contains: q, mode: 'insensitive' } },
        { clientName: { contains: q, mode: 'insensitive' } },
        { passNumber: { contains: q, mode: 'insensitive' } },
        { entryCode: { contains: q, mode: 'insensitive' } },
        { purpose: { contains: q, mode: 'insensitive' } },
        { referredByCpName: { contains: q, mode: 'insensitive' } },
      ];
    }

    const rows = await (prisma as any).visitorLog.findMany({
      where,
      orderBy: { checkInTime: 'desc' },
      take: query?.limit || 100,
      skip: query?.offset || 0,
    });
    return this.enrichVisitors(rows);
  },

  async getStats(subOrganization?: string, buildingId?: string) {
    const todayStart = new Date();
    todayStart.setHours(0, 0, 0, 0);
    const tomorrowStart = new Date(todayStart.getTime() + 24 * 60 * 60 * 1000);

    const whereBase: any = {};
    if (subOrganization) whereBase.subOrganization = subOrganization;
    if (buildingId) whereBase.buildingId = buildingId;

    const [inBuilding, expectedToday, checkedOutToday, totalToday, couriersPending] = await Promise.all([
      (prisma as any).visitorLog.count({
        where: { ...whereBase, status: 'CHECKED_IN' },
      }),
      (prisma as any).visitorLog.count({
        where: {
          ...whereBase,
          status: 'EXPECTED',
          checkInTime: { gte: todayStart, lt: tomorrowStart },
        },
      }),
      (prisma as any).visitorLog.count({
        where: {
          ...whereBase,
          status: 'CHECKED_OUT',
          checkOutTime: { gte: todayStart },
        },
      }),
      (prisma as any).visitorLog.count({
        where: {
          ...whereBase,
          status: { in: ['CHECKED_IN', 'CHECKED_OUT'] },
          checkInTime: { gte: todayStart, lt: tomorrowStart },
        },
      }),
      (prisma as any).courierLog.count({
        where: { ...whereBase, status: 'PENDING' },
      }),
    ]);

    // Overstay tracking retired — always 0 for new dashboards; historical rows stay readable.
    return {
      inBuilding,
      expectedToday,
      checkedOutToday,
      totalToday,
      overstayCount: 0,
      couriersPending,
    };
  },

  // ── Courier Management ───────────────────────────────────────────────────

  async createCourier(data: {
    courierCompany: string;
    trackingNumber?: string;
    senderName?: string;
    recipientId: number;
    remarks?: string;
    subOrganization?: string;
    receivedById?: string;
    buildingId?: string;
  }) {
    const row = await (prisma as any).courierLog.create({
      data: {
        courierCompany: data.courierCompany.trim(),
        trackingNumber: data.trackingNumber?.trim() || null,
        senderName: data.senderName?.trim() || null,
        recipientId: data.recipientId,
        remarks: data.remarks?.trim() || null,
        status: 'PENDING',
        receivedById: data.receivedById || null,
        subOrganization: data.subOrganization || null,
        buildingId: data.buildingId || null,
      },
    });

    try {
      emitErpUpdate('visitors', 'couriers', 'create');
    } catch (_) {}

    return row;
  },

  async collectCourier(id: string, remarks?: string) {
    const row = await (prisma as any).courierLog.update({
      where: { id },
      data: {
        status: 'COLLECTED',
        collectedAt: new Date(),
        remarks: remarks?.trim() || undefined,
      },
    });

    try {
      emitErpUpdate('visitors', 'couriers', 'collect');
    } catch (_) {}

    return row;
  },

  async listCouriers(query?: { status?: string; subOrganization?: string; buildingId?: string }) {
    const where: any = {};
    if (query?.status && query.status !== 'ALL') where.status = query.status;
    if (query?.subOrganization) where.subOrganization = query.subOrganization;
    if (query?.buildingId) where.buildingId = query.buildingId;

    return (prisma as any).courierLog.findMany({
      where,
      orderBy: { receivedAt: 'desc' },
      take: 100,
    });
  },

  // ── Building & Desk Operator Management ──────────────────────────────────

  async listBuildings(query?: { subOrganization?: string; includeInactive?: boolean }) {
    const where: any = {};
    if (!query?.includeInactive) where.isActive = true;
    if (query?.subOrganization) where.subOrganization = query.subOrganization;

    return (prisma as any).visitorBuilding.findMany({
      where,
      orderBy: { name: 'asc' },
    });
  },

  async getBuilding(id: string) {
    return (prisma as any).visitorBuilding.findUnique({
      where: { id },
    });
  },

  async assertAttendanceLocationActive(attendanceLocationId?: string | null) {
    if (!attendanceLocationId) return null;
    const loc = await prisma.attendanceLocation.findFirst({
      where: { id: attendanceLocationId, deletedAt: null },
      select: { id: true, name: true },
    });
    if (!loc) throw new Error('Attendance location not found or has been deleted');
    return loc;
  },

  async createBuilding(data: {
    name: string;
    code?: string;
    address?: string;
    gateName?: string;
    operatorEmployeeId?: number;
    operatorUserId?: string;
    operatorName?: string;
    subOrganization?: string;
    attendanceLocationId?: string | null;
  }) {
    const loc = await this.assertAttendanceLocationActive(data.attendanceLocationId);
    const row = await (prisma as any).visitorBuilding.create({
      data: {
        name: data.name.trim(),
        code: data.code?.trim() || null,
        address: data.address?.trim() || null,
        gateName: data.gateName?.trim() || null,
        operatorEmployeeId: data.operatorEmployeeId || null,
        operatorUserId: data.operatorUserId || null,
        operatorName: data.operatorName?.trim() || null,
        subOrganization: data.subOrganization || null,
        attendanceLocationId: loc?.id || null,
        isActive: true,
      },
    });

    try {
      emitErpUpdate('visitors', 'buildings', 'create');
    } catch (_) {}

    return row;
  },

  async updateBuilding(
    id: string,
    data: {
      name?: string;
      code?: string;
      address?: string;
      gateName?: string;
      operatorEmployeeId?: number | null;
      operatorUserId?: string | null;
      operatorName?: string | null;
      isActive?: boolean;
      attendanceLocationId?: string | null;
    }
  ) {
    let attendanceLocationId: string | null | undefined = undefined;
    if (data.attendanceLocationId !== undefined) {
      if (data.attendanceLocationId === null || data.attendanceLocationId === '') {
        attendanceLocationId = null;
      } else {
        const loc = await this.assertAttendanceLocationActive(data.attendanceLocationId);
        attendanceLocationId = loc?.id || null;
      }
    }

    const row = await (prisma as any).visitorBuilding.update({
      where: { id },
      data: {
        ...(data.name ? { name: data.name.trim() } : {}),
        ...(data.code !== undefined ? { code: data.code?.trim() || null } : {}),
        ...(data.address !== undefined ? { address: data.address?.trim() || null } : {}),
        ...(data.gateName !== undefined ? { gateName: data.gateName?.trim() || null } : {}),
        ...(data.operatorEmployeeId !== undefined ? { operatorEmployeeId: data.operatorEmployeeId } : {}),
        ...(data.operatorUserId !== undefined ? { operatorUserId: data.operatorUserId } : {}),
        ...(data.operatorName !== undefined ? { operatorName: data.operatorName } : {}),
        ...(data.isActive !== undefined ? { isActive: data.isActive } : {}),
        ...(attendanceLocationId !== undefined ? { attendanceLocationId } : {}),
      },
    });

    try {
      emitErpUpdate('visitors', 'buildings', 'update');
    } catch (_) {}

    return row;
  },

  async deleteBuilding(id: string) {
    // Non-destructive soft delete
    const row = await (prisma as any).visitorBuilding.update({
      where: { id },
      data: { isActive: false },
    });

    try {
      emitErpUpdate('visitors', 'buildings', 'delete');
    } catch (_) {}

    return row;
  },

  async getOperatorAssignment(userId?: string, employeeId?: number) {
    if (!userId && !employeeId) return null;
    const orConditions: any[] = [];
    if (userId) orConditions.push({ operatorUserId: userId });
    if (employeeId) orConditions.push({ operatorEmployeeId: employeeId });

    return (prisma as any).visitorBuilding.findFirst({
      where: {
        isActive: true,
        OR: orConditions,
      },
    });
  },

  // ── Scanner Links (QR desk on another device) ────────────────────────────

  scannerUrl(token: string) {
    return `${frontendBase()}/visitor-scanner/${token}`;
  },

  sanitizeScannerLink(row: any) {
    if (!row) return row;
    const { pinHash: _pinHash, ...rest } = row;
    return {
      ...rest,
      urlPath: `/visitor-scanner/${row.token}`,
      url: this.scannerUrl(row.token),
    };
  },

  async createScannerLink(input: {
    pin: string;
    label?: string;
    buildingId?: string | null;
    createdBy?: string;
  }) {
    const pin = String(input.pin || '').trim();
    if (!/^\d{4,8}$/.test(pin)) throw new Error('PIN must be 4–8 digits');

    if (input.buildingId) {
      const building = await (prisma as any).visitorBuilding.findFirst({
        where: { id: input.buildingId, isActive: true },
        select: { id: true },
      });
      if (!building) throw new Error('Building not found or inactive');
    }

    const token = randomBytes(24).toString('hex');
    const row = await (prisma as any).visitorScannerLink.create({
      data: {
        token,
        pinHash: hashPin(pin),
        label: input.label?.trim() || null,
        buildingId: input.buildingId || null,
        createdBy: input.createdBy || null,
        isActive: true,
      },
    });
    return this.sanitizeScannerLink(row);
  },

  async listScannerLinks(query?: { buildingId?: string; includeRevoked?: boolean }) {
    const where: any = {};
    if (!query?.includeRevoked) {
      where.isActive = true;
      where.revokedAt = null;
    }
    if (query?.buildingId) where.buildingId = query.buildingId;

    const rows = await (prisma as any).visitorScannerLink.findMany({
      where,
      orderBy: { createdAt: 'desc' },
    });
    return rows.map((r: any) => this.sanitizeScannerLink(r));
  },

  async revokeScannerLink(id: string) {
    const existing = await (prisma as any).visitorScannerLink.findUnique({ where: { id } });
    if (!existing) throw new Error('Scanner link not found');
    const row = await (prisma as any).visitorScannerLink.update({
      where: { id },
      data: { isActive: false, revokedAt: new Date() },
    });
    // Drop outstanding sessions for this link
    await (prisma as any).visitorScannerSession.deleteMany({ where: { linkId: id } });
    return this.sanitizeScannerLink(row);
  },

  async getScannerLinkPublic(token: string) {
    const link = await (prisma as any).visitorScannerLink.findFirst({
      where: { token: String(token || '').trim(), isActive: true, revokedAt: null },
    });
    if (!link) return null;
    let buildingName: string | null = null;
    if (link.buildingId) {
      const building = await (prisma as any).visitorBuilding.findUnique({
        where: { id: link.buildingId },
        select: { name: true, isActive: true },
      });
      buildingName = building?.isActive ? building.name : null;
    }
    return {
      token: link.token,
      label: link.label,
      buildingId: link.buildingId,
      buildingName,
      requiresPin: true,
      urlPath: `/visitor-scanner/${link.token}`,
    };
  },

  async unlockScannerSession(linkToken: string, pin: string) {
    const link = await (prisma as any).visitorScannerLink.findFirst({
      where: { token: String(linkToken || '').trim(), isActive: true, revokedAt: null },
    });
    if (!link) throw new VisitorScanError('Scanner link not found or revoked', undefined, 404);
    if (!verifyPin(String(pin || '').trim(), link.pinHash)) {
      throw new VisitorScanError('Incorrect PIN', undefined, 401);
    }

    const sessionToken = randomBytes(24).toString('hex');
    const expiresAt = new Date(Date.now() + SCANNER_SESSION_HOURS * 60 * 60 * 1000);
    const [session] = await Promise.all([
      (prisma as any).visitorScannerSession.create({
        data: { linkId: link.id, token: sessionToken, expiresAt },
      }),
      (prisma as any).visitorScannerLink.update({
        where: { id: link.id },
        data: { lastUsedAt: new Date() },
      }),
    ]);

    return {
      sessionToken: session.token,
      expiresAt: session.expiresAt,
      buildingId: link.buildingId,
      label: link.label,
      hoursValid: SCANNER_SESSION_HOURS,
    };
  },

  async resolveScannerSession(sessionToken: string) {
    const session = await (prisma as any).visitorScannerSession.findUnique({
      where: { token: String(sessionToken || '').trim() },
      include: { link: true },
    });
    if (!session) throw new VisitorScanError('Scanner session not found', undefined, 401);
    if (new Date(session.expiresAt).getTime() < Date.now()) {
      await (prisma as any).visitorScannerSession.delete({ where: { id: session.id } }).catch(() => {});
      throw new VisitorScanError('Scanner session expired — unlock with PIN again', undefined, 401);
    }
    if (!session.link?.isActive || session.link.revokedAt) {
      throw new VisitorScanError('Scanner link has been revoked', undefined, 403);
    }
    return session;
  },

  async scanWithSession(sessionToken: string, code: string) {
    const session = await this.resolveScannerSession(sessionToken);
    return this.scan(code, { via: 'QR_LINK', buildingId: session.link.buildingId });
  },

  // ── Desk Configuration ───────────────────────────────────────────────────

  async getConfig(subOrganization?: string) {
    const conf = await (prisma as any).visitorDeskConfig.findFirst({
      where: subOrganization ? { subOrganization } : {},
    });
    return conf || {
      requirePhoto: false,
      requireGovtId: false,
      requireVehicle: false,
      overstayThresholdHours: 4,
      passNumberPrefix: 'NB-VIS-',
      autoNotifyHost: true,
    };
  },

  async updateConfig(subOrganization: string | undefined, data: any) {
    return (prisma as any).visitorDeskConfig.upsert({
      where: { subOrganization: subOrganization || '__GLOBAL__' },
      create: {
        subOrganization: subOrganization || '__GLOBAL__',
        ...data,
      },
      update: data,
    });
  },

  // ── Public self check-in (lifetime poster QR — building-specific only) ────

  async getPublicEntryMeta(buildingId: string) {
    const id = String(buildingId || '').trim();
    if (!id) {
      throw new VisitorScanError(
        'A building-specific entry link is required (scan the poster for this building)',
        undefined,
        400,
      );
    }
    const building = await (prisma as any).visitorBuilding.findFirst({
      where: { id, isActive: true },
    });
    if (!building) throw new VisitorScanError('Building not found or inactive', undefined, 404);

    // Dynamic visitor types from reception-managed system_lookups (same source as desk).
    let visitorTypes: Array<{ code: string; label: string }> = [];
    try {
      const rows = await prisma.systemLookup.findMany({
        where: { category: 'VISITOR_TYPE', isActive: true },
        orderBy: [{ sortOrder: 'asc' }, { label: 'asc' }],
        select: { code: true, label: true },
      });
      visitorTypes = rows.map((r) => ({ code: r.code, label: r.label }));
    } catch {
      visitorTypes = [];
    }
    if (!visitorTypes.length) {
      visitorTypes = [
        { code: 'CLIENT', label: 'Client / Customer' },
        { code: 'CHANNEL_PARTNER', label: 'Channel Partner (Hub)' },
        { code: 'DSA', label: 'DSA' },
        { code: 'VISITOR_CP', label: 'Visitor CP (Unregistered)' },
        { code: 'VENDOR', label: 'Vendor / Partner' },
        { code: 'GUEST', label: 'Personal Guest' },
        { code: 'OTHER', label: 'Other' },
      ];
    }

    return {
      buildingId: building.id,
      buildingName: building.name,
      gateName: building.gateName ?? null,
      entryUrl: this.entryPosterUrl(building.id),
      neverExpires: true,
      buildingScoped: true,
      visitorTypes,
      timezone: 'Asia/Kolkata',
    };
  },

  async searchPublicHosts(opts: { query?: string; limit?: number; buildingId: string; rateKey?: string }) {
    const buildingId = String(opts.buildingId || '').trim();
    if (!buildingId) {
      throw new VisitorScanError('buildingId is required to list hosts for this entry desk', undefined, 400);
    }
    const rateKey = String(opts.rateKey || 'anon').slice(0, 128);
    const rl = checkRateLimit(`visitor-public-hosts:${rateKey}:${buildingId}`, 40, 60 * 1000);
    if (!rl.ok) {
      throw new VisitorScanError(`Too many host searches. Try again in ${rl.retryAfterSec}s`, undefined, 429);
    }

    const building = await (prisma as any).visitorBuilding.findFirst({
      where: { id: buildingId, isActive: true },
      select: { id: true, subOrganization: true },
    });
    if (!building) throw new VisitorScanError('Building not found or inactive', undefined, 404);

    const q = String(opts.query || '').trim();
    const take = Math.min(40, Math.max(1, Number(opts.limit) || 20));

    const textFilter = q
      ? {
          OR: [
            { fullName: { contains: q, mode: 'insensitive' as const } },
            { department: { contains: q, mode: 'insensitive' as const } },
            { designation: { contains: q, mode: 'insensitive' as const } },
            { employeeCode: { contains: q, mode: 'insensitive' as const } },
          ],
        }
      : null;

    const activeEmployee = { employee: { status: 'ACTIVE' as const } };

    const run = async (scopeSubOrg: boolean) => {
      const where: any = {
        AND: [activeEmployee, ...(textFilter ? [textFilter] : [])],
      };
      if (scopeSubOrg && building.subOrganization) {
        where.AND.push({ subOrganization: building.subOrganization });
      }
      return prisma.employeeGeneralInfo.findMany({
        where,
        select: {
          employeeId: true,
          fullName: true,
          department: true,
        },
        orderBy: { fullName: 'asc' },
        take,
      });
    };

    // Prefer building sub-org when set; fall back to org-wide so visitors can always find hosts.
    let rows = await run(true);
    if (!rows.length && building.subOrganization) {
      rows = await run(false);
    }

    // Public payload: name + department only (no phone / email / codes).
    return rows.map((r) => ({
      employeeId: r.employeeId,
      fullName: r.fullName,
      department: r.department || null,
    }));
  },

  async publicSelfCheckIn(
    input: {
      visitorName: string;
      phoneNumber: string;
      hostEmployeeId: number;
      purpose: string;
      visitorType?: string;
      companyName?: string;
      clientName?: string;
      buildingId?: string;
    },
    rateKey: string,
  ) {
    const { phone, visitorType } = assertMinimalWalkInFields(input);
    const buildingId = String(input.buildingId || '').trim();
    if (!buildingId) {
      throw new VisitorScanError(
        'A building-specific entry link is required. Scan the poster for this building.',
        undefined,
        400,
      );
    }
    const rl = checkRateLimit(`visitor-public-ci:${rateKey}:${buildingId}`, 8, 10 * 60 * 1000);
    if (!rl.ok) {
      throw new VisitorScanError(`Too many attempts. Try again in ${rl.retryAfterSec}s`, undefined, 429);
    }
    const building = await (prisma as any).visitorBuilding.findFirst({
      where: { id: buildingId, isActive: true },
    });
    if (!building) throw new VisitorScanError('Building not found or inactive', undefined, 404);

    const hostId = Number(input.hostEmployeeId);
    const host = await prisma.employeeGeneralInfo.findFirst({
      where: { employeeId: hostId, employee: { status: 'ACTIVE' } },
      select: { employeeId: true, fullName: true },
    });
    if (!host) {
      throw new VisitorScanError('Selected host employee was not found. Search again and pick a name.', undefined, 400);
    }

    // Soft duplicate guard: same phone + building already CHECKED_IN today.
    const todayStart = new Date();
    todayStart.setHours(0, 0, 0, 0);
    const dup = await (prisma as any).visitorLog.findFirst({
      where: {
        phoneNumber: { endsWith: phone },
        buildingId,
        status: 'CHECKED_IN',
        checkInTime: { gte: todayStart },
      },
      orderBy: { checkInTime: 'desc' },
    });
    if (dup) {
      throw new VisitorScanError(
        'You already checked in today at this building. Ask reception if you need help.',
        await this.enrichVisitor(dup),
        409,
      );
    }

    try {
      return await this.checkIn(
        {
          visitorName: input.visitorName,
          phoneNumber: phone,
          hostEmployeeId: hostId,
          purpose: input.purpose,
          visitorType,
          companyName: input.companyName,
          clientName: input.clientName,
          buildingId: building.id,
          buildingName: building.name,
          subOrganization: building.subOrganization || undefined,
          checkInNow: true,
          checkInVia: 'PUBLIC_FORM',
          sendWhatsApp: false,
        },
        undefined,
      );
    } catch (e: any) {
      if (e instanceof VisitorScanError) throw e;
      throw new VisitorScanError(e?.message || 'Check-in failed. Please try again or ask reception.', undefined, 400);
    }
  },

  async redeemEntryCode(code: string, opts: { buildingId: string; rateKey: string }) {
    const buildingId = String(opts.buildingId || '').trim();
    if (!buildingId) {
      throw new VisitorScanError('buildingId is required to redeem an entry code at this desk', undefined, 400);
    }
    const building = await (prisma as any).visitorBuilding.findFirst({
      where: { id: buildingId, isActive: true },
    });
    if (!building) throw new VisitorScanError('Building not found or inactive', undefined, 404);

    const rl = checkRateLimit(`visitor-redeem:${opts.rateKey}:${buildingId}`, 10, 10 * 60 * 1000);
    if (!rl.ok) {
      throw new VisitorScanError(`Too many code attempts. Try again in ${rl.retryAfterSec}s`, undefined, 429);
    }
    const entry = String(code || '').replace(/[\s-]/g, '').toUpperCase();
    if (!/^[A-Z0-9]{6}$/.test(entry)) {
      throw new VisitorScanError('Enter the 6-character entry code', undefined, 400);
    }

    const visitor = await this.findByScanCode(entry);
    if (!visitor) throw new VisitorScanError('Invalid or unknown entry code', undefined, 404);
    if (visitor.buildingId) {
      if (!(await this.desksShareLocation(buildingId, visitor.buildingId))) {
        throw new VisitorScanError(
          `This code belongs to ${visitor.buildingName || 'another building'}`,
          await this.enrichVisitor(visitor),
          409,
        );
      }
    } else {
      // Bind scheduled visit to this poster building on first redeem.
      await (prisma as any).visitorLog.update({
        where: { id: visitor.id },
        data: { buildingId: building.id, buildingName: building.name },
      });
    }

    return this.scan(entry, { via: 'ENTRY_CODE', buildingId });
  },

  async updateVisitor(id: string, patch: Record<string, any>) {
    const existing = await (prisma as any).visitorLog.findUnique({ where: { id } });
    if (!existing) throw new Error('Visitor log not found');

    const data: any = {};
    const str = (k: string, src?: string) => {
      const key = src || k;
      if (patch[key] !== undefined) data[k] = patch[key] == null ? null : String(patch[key]).trim() || null;
    };
    str('visitorName');
    if (patch.phoneNumber !== undefined || patch.phone !== undefined) {
      const raw = patch.phoneNumber ?? patch.phone;
      const phone = normalizeIndianMobile(raw);
      if (!phone) throw new Error('Valid 10-digit Indian mobile number is required');
      data.phoneNumber = phone;
    }
    str('email');
    str('companyName');
    str('clientName');
    str('photoUrl');
    str('govIdType');
    str('govIdNumber');
    if (patch.visitorType !== undefined) data.visitorType = String(patch.visitorType).toUpperCase();
    str('purpose');
    str('meetingLocation');
    if (patch.hostEmployeeId !== undefined) data.hostEmployeeId = Number(patch.hostEmployeeId);
    str('assetsDeclared');
    str('vehicleNumber');
    str('remarks');
    str('buildingId');
    str('buildingName');
    str('subOrganization');
    if (patch.assignedToEmployeeId !== undefined) {
      data.assignedToEmployeeId = patch.assignedToEmployeeId == null ? null : Number(patch.assignedToEmployeeId);
    }
    str('assignedToName');
    if (patch.currentlyHandledById !== undefined) {
      data.currentlyHandledById = patch.currentlyHandledById == null ? null : Number(patch.currentlyHandledById);
    }
    str('currentlyHandledByName');
    str('hubPartnerId');
    if (patch.isNewCp !== undefined) data.isNewCp = Boolean(patch.isNewCp);
    if (patch.membersCount !== undefined) {
      data.membersCount = Math.max(1, Math.min(500, Math.floor(Number(patch.membersCount) || 1)));
    }
    if (patch.memberNames !== undefined) data.memberNames = normalizeMemberNames(patch.memberNames);
    str('referredByCpId');
    str('referredByCpName');
    str('crmLeadId');
    if (patch.expectedAt !== undefined) {
      data.expectedAt = parseExpectedAt(patch.expectedAt);
    }
    if (patch.status !== undefined) {
      const st = String(patch.status).toUpperCase();
      const allowed = new Set(['EXPECTED', 'CHECKED_IN', 'CHECKED_OUT', 'CANCELLED', 'REJECTED']);
      if (!allowed.has(st)) throw new Error(`Invalid status ${st}`);
      data.status = st;
      if (st === 'CANCELLED') data.cancelledAt = new Date();
    }

    const updated = await (prisma as any).visitorLog.update({ where: { id }, data });
    try {
      emitErpUpdate('visitors', 'desk', 'update');
    } catch (_) {}
    return this.enrichVisitor(updated);
  },

  async cancelScheduled(id: string, remarks?: string) {
    const existing = await (prisma as any).visitorLog.findUnique({ where: { id } });
    if (!existing) throw new Error('Visitor log not found');
    if (existing.status !== 'EXPECTED') {
      throw new Error('Only scheduled (EXPECTED) visits can be cancelled');
    }
    const updated = await (prisma as any).visitorLog.update({
      where: { id },
      data: {
        status: 'CANCELLED',
        cancelledAt: new Date(),
        remarks: remarks?.trim() || existing.remarks,
      },
    });
    try {
      emitErpUpdate('visitors', 'desk', 'cancel');
    } catch (_) {}
    return this.enrichVisitor(updated);
  },

  async reschedule(id: string, expectedAtInput: string, opts?: { sendWhatsApp?: boolean }) {
    const existing = await (prisma as any).visitorLog.findUnique({ where: { id } });
    if (!existing) throw new Error('Visitor log not found');
    if (existing.status !== 'EXPECTED' && existing.status !== 'CANCELLED') {
      throw new Error('Only scheduled or cancelled visits can be rescheduled');
    }
    const expectedAt = parseExpectedAt(expectedAtInput);
    if (!expectedAt) throw new Error('A valid date and time is required');

    // New single-use code on reschedule
    const entryCode = await this.generateEntryCode();
    const updated = await (prisma as any).visitorLog.update({
      where: { id },
      data: {
        status: 'EXPECTED',
        expectedAt,
        checkInTime: expectedAt,
        entryCode,
        codeUsedAt: null,
        cancelledAt: null,
      },
    });

    let whatsapp: any = null;
    if (opts?.sendWhatsApp !== false) {
      whatsapp = await this.dispatchEntryCodeWhatsApp(updated);
    }
    try {
      emitErpUpdate('visitors', 'desk', 'reschedule');
    } catch (_) {}
    const enriched = await this.enrichVisitor(updated);
    return whatsapp ? { ...enriched, whatsapp } : enriched;
  },

  async resendEntryCode(id: string) {
    const existing = await (prisma as any).visitorLog.findUnique({ where: { id } });
    if (!existing) throw new Error('Visitor log not found');
    if (existing.status !== 'EXPECTED') throw new Error('Only scheduled visits can resend an entry code');
    if (!existing.entryCode) throw new Error('No entry code on this visit');
    if (!existing.expectedAt) throw new Error('Scheduled date/time is missing');
    const whatsapp = await this.dispatchEntryCodeWhatsApp(existing);
    return { visitor: await this.enrichVisitor(existing), whatsapp };
  },
};
