import { randomBytes, randomInt } from 'crypto';
import { prisma } from '../../config/prisma';
import { env } from '../../config/env';
import { emitErpUpdate } from '../collaboration/socket';
import { hubApiService } from '../hub/hub.service';
import { visitorTypesForProfiles, type HubAdminProfile } from '../hub/hub-admins.service';
import { crmService } from '../crm/crm.service';
import { checkRateLimit } from '../push/rateLimit';
import {
  endOfKolkataDay,
  formatInKolkata,
  isWithinScheduleWindow,
  scheduleWindowRefusalMessage,
  normalizeIndianMobile,
  parseExpectedAt,
  startOfKolkataDay,
} from './visitorSchedule';
import { sendVisitorEntryCodeWhatsApp, sendVisitorCheckInWelcomeWhatsApp } from './visitorWhatsapp';
import { sendVisitorCheckInWelcomeEmail, sendVisitorScheduleEmail } from './visitorEmail';
import {
  normalizeVisitorMessageTemplates,
  VisitorMessageTemplateVars,
} from './visitorTemplates';
import {
  mergeVisitorWorkflows,
  normalizeWorkflowItem,
  resolveWorkflowForType,
  type VisitorTypeWorkflowConfig,
} from './visitorWorkflows';

const CP_VISITOR_TYPES = new Set([
  'CHANNEL_PARTNER',
  'VISITOR_CP',
  'VISITOR_CA',
  'VISITOR_DSA',
  'CP',
  'CA',
  'DSA',
]);
/** Types that require company + client name on the minimal walk-in form. */
const COMPANY_CLIENT_TYPES = new Set(['CHANNEL_PARTNER', 'VISITOR_CP']);
const ENTRY_CODE_ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

export type ScanVia = 'PUBLIC_FORM' | 'ENTRY_CODE';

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
  clientPhone?: string;
  photoUrl?: string;
  govIdType?: string;
  govIdNumber?: string;
  visitorType: string;
  customVisitorTypeText?: string;
  partnerRole?: string;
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
  referredByPartnerPhone?: string;
  crmLeadId?: string;
  cpMatchScore?: number;
  /** DESK | PUBLIC_FORM | ENTRY_CODE | QR_DESK | QR_LINK */
  checkInVia?: string;
  /** When true, send WhatsApp entry code after scheduling (default true for pre-register) */
  sendWhatsApp?: boolean;
}

function needsCompanyClient(visitorType: string, workflows?: VisitorTypeWorkflowConfig[]) {
  if (workflows && workflows.length) {
    return resolveWorkflowForType(workflows, visitorType).requiresCompanyClient;
  }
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
}, workflows?: VisitorTypeWorkflowConfig[]) {
  if (!String(input.visitorName || '').trim()) throw new Error('Visitor name is required');
  const phone = normalizeIndianMobile(input.phoneNumber);
  if (!phone) throw new Error('Valid 10-digit Indian mobile number is required');
  if (!input.hostEmployeeId || !Number.isFinite(Number(input.hostEmployeeId))) {
    throw new Error('Host employee (To meet) is required');
  }
  if (!String(input.purpose || '').trim()) throw new Error('Purpose is required');
  const type = (input.visitorType || 'CLIENT').toUpperCase();
  if (needsCompanyClient(type, workflows)) {
    if (!String(input.companyName || '').trim()) throw new Error('Company name is required for this visitor type');
    if (!String(input.clientName || '').trim()) throw new Error('Client name is required for this visitor type');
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
        passLink: null,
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

  async getVisitorWorkflows(subOrganization?: string): Promise<VisitorTypeWorkflowConfig[]> {
    const [conf, lookupRows] = await Promise.all([
      (prisma as any).visitorDeskConfig
        .findFirst({ where: subOrganization ? { subOrganization } : {} })
        .catch(() => null),
      prisma.systemLookup
        .findMany({
          where: { category: 'VISITOR_TYPE' },
          orderBy: [{ sortOrder: 'asc' }, { label: 'asc' }],
          select: { code: true, label: true, isActive: true, sortOrder: true },
        })
        .catch(() => []),
    ]);
    return mergeVisitorWorkflows(conf?.visitorWorkflows, lookupRows);
  },

  async syncVisitorCheckinToCrmAndHub(params: {
    customerName: string;
    customerPhone: string;
    email?: string | null;
    companyName?: string | null;
    assignedToId: number;
    handledById?: number | null;
    hubPartnerId?: string | null;
    channelPartnerName?: string | null;
    partnerRole?: string | null;
    crmLeadId?: string | null;
    remarks?: string | null;
    receptionistId?: string | null;
    allowsCpTransfer?: boolean;
  }): Promise<string | null> {
    const cleanDigits = params.customerPhone.replace(/\D/g, '');
    const phone10 = last10(cleanDigits);
    const now = new Date();
    const emp = await prisma.employee.findUnique({
      where: { id: params.assignedToId },
      include: { generalInfo: { select: { fullName: true } } },
    });
    if (!emp) return null;
    const salesRepName = emp.generalInfo?.fullName || `Employee #${emp.id}`;

    const effectiveHandledId = params.handledById ?? emp.id;
    const handledEmp =
      effectiveHandledId !== emp.id
        ? await prisma.employee.findUnique({
            where: { id: effectiveHandledId },
            include: { generalInfo: { select: { fullName: true } } },
          })
        : emp;
    const handledById = handledEmp?.id ?? emp.id;
    const handledByName = handledEmp?.generalInfo?.fullName || salesRepName;
    const handledRemark = `Handled by ${handledByName}`;
    const userRemark = params.remarks?.trim() || '';
    const checkInRemark = userRemark ? `${userRemark} | ${handledRemark}` : handledRemark;

    let existing = params.crmLeadId
      ? await prisma.crmLead.findUnique({ where: { id: params.crmLeadId } })
      : null;

    if (!existing && phone10.length >= 10) {
      existing = await prisma.crmLead.findFirst({
        where: { isDeleted: false, phone: { contains: phone10 } },
        orderBy: { updatedAt: 'desc' },
      });
    }

    const cpId = params.hubPartnerId?.trim() || null;
    const cpName = params.channelPartnerName?.trim() || null;
    const leadSource = cpId ? 'Channel Partner' : 'Walk IN';

    if (existing) {
      const custom = (existing.customFields as Record<string, any>) || {};
      const previousVisits: any[] = Array.isArray(custom.siteVisits) ? [...custom.siteVisits] : [];
      const pastCount = typeof custom.siteVisitCount === 'number' ? custom.siteVisitCount : previousVisits.length;
      const visitNum = pastCount + 1;
      previousVisits.push({
        visitNumber: visitNum,
        visitedAt: now.toISOString(),
        salesRepId: handledById,
        salesRepName: handledByName,
        remarks: checkInRemark,
      });

      const shouldAssignCpDirectly = Boolean(cpId && !existing.hubPartnerId);
      const isDifferentCp = Boolean(
        cpId &&
          existing.hubPartnerId &&
          existing.hubPartnerId !== cpId,
      );

      // Plan rule: if customer comes with a DIFFERENT CP/CA/DSA, create a duplicate lead and show to Admin in Hub
      if (isDifferentCp && cpId) {
        const defaultCamp = await crmService.ensureDefaultCampaign('PRE_SALES');
        const dupLead = await prisma.crmLead.create({
          data: {
            campaignId: defaultCamp.id,
            phone: cleanDigits || params.customerPhone,
            name: params.customerName.trim(),
            status: 'NOT_STARTED',
            assignedToId: emp.id,
            leadSource: 'Channel Partner',
            hubPartnerId: cpId,
            channelPartnerName: cpName,
            referenceType: params.partnerRole || 'CHANNEL_PARTNER',
            referenceName: cpName,
            createdById: params.receptionistId || null,
            customFields: {
              source: 'Channel Partner',
              partnerRole: params.partnerRole || 'CP',
              isDuplicate: true,
              duplicateOfLeadId: existing.id,
              duplicateOfLeadName: existing.name,
              duplicateOfPhone: existing.phone,
              duplicateOfCpId: existing.hubPartnerId,
              duplicateOfCpName: existing.channelPartnerName || null,
              duplicateReason: `Customer visited with different ${params.partnerRole || 'CP'} (${cpName || cpId}); existing lead belongs to ${existing.channelPartnerName || existing.hubPartnerId}`,
              duplicateMarkedAt: now.toISOString(),
              siteVisitCount: 1,
              lastVisitWording: 'once',
              lastVisitOrdinal: '1st',
              currentlyHandledById: handledById,
              currentlyHandledByName: handledByName,
              remarks: checkInRemark,
              siteVisits: [
                {
                  visitNumber: 1,
                  wording: 'once',
                  ordinal: '1st',
                  visitedAt: now.toISOString(),
                  salesRepId: handledById,
                  salesRepName: handledByName,
                  remarks: checkInRemark,
                },
              ],
              ...(params.email ? { email: params.email } : {}),
              ...(params.companyName ? { companyName: params.companyName } : {}),
              hub_partner_id: cpId,
              channel_partner: cpName,
            },
          },
        });

        await prisma.crmFollowUp.create({
          data: {
            leadId: dupLead.id,
            scheduledDate: now,
            scheduledTime: `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`,
            status: 'COMPLETED',
            remarks: `Visitor Desk check-in with different ${params.partnerRole || 'CP'} (${cpName || cpId}) [DUPLICATE DETECTED]. ${handledRemark}. Assigned to ${salesRepName}.${userRemark ? ` Notes: ${userRemark}` : ''}`,
            assignedToId: handledById,
            createdById: params.receptionistId || null,
          },
        });

        try {
          emitErpUpdate('crm', 'leads', 'duplicate-detected');
        } catch (_) {}
        try {
          const { notifyHubAdminsDuplicateLead } = require('../push/visitorNotify') as typeof import('../push/visitorNotify');
          void notifyHubAdminsDuplicateLead({
            leadId: dupLead.id,
            customerName: params.customerName.trim(),
            partnerName: cpName,
            partnerRole: params.partnerRole,
            assignedToEmployeeId: emp.id,
          });
        } catch (_) {}
        return dupLead.id;
      }

      const prevRemark = typeof custom.remarks === 'string' ? custom.remarks.trim() : '';
      const mergedLeadRemarks = prevRemark
        ? (prevRemark.toLowerCase().includes(handledRemark.toLowerCase()) ? prevRemark : `${prevRemark} | ${checkInRemark}`)
        : checkInRemark;

      await prisma.crmLead.update({
        where: { id: existing.id },
        data: {
          assignedToId: existing.assignedToId ?? emp.id,
          ...(shouldAssignCpDirectly
            ? {
                hubPartnerId: cpId,
                channelPartnerName: cpName,
                leadSource: existing.leadSource && existing.leadSource !== 'Walk IN' ? existing.leadSource : 'Channel Partner',
              }
            : {}),
          customFields: {
            ...custom,
            siteVisitCount: visitNum,
            siteVisits: previousVisits,
            currentlyHandledById: handledById,
            currentlyHandledByName: handledByName,
            remarks: mergedLeadRemarks,
            ...(params.email && !custom.email ? { email: params.email } : {}),
            ...(params.companyName && !custom.companyName ? { companyName: params.companyName } : {}),
            ...(shouldAssignCpDirectly ? { hub_partner_id: cpId, channel_partner: cpName } : {}),
          },
        },
      });

      await prisma.crmFollowUp.create({
        data: {
          leadId: existing.id,
          scheduledDate: now,
          scheduledTime: `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`,
          status: 'COMPLETED',
          remarks: `Visitor Desk check-in (#${visitNum}). ${handledRemark}. Assigned to ${salesRepName}.${userRemark ? ` Notes: ${userRemark}` : ''}`,
          assignedToId: handledById,
          createdById: params.receptionistId || null,
        },
      });

      try {
        emitErpUpdate('crm', 'leads', 'visitor-checkin');
      } catch (_) {}
      return existing.id;
    }

    const defaultCamp = await crmService.ensureDefaultCampaign('PRE_SALES');
    const newLead = await prisma.crmLead.create({
      data: {
        campaignId: defaultCamp.id,
        phone: cleanDigits || params.customerPhone,
        name: params.customerName.trim(),
        status: 'NOT_STARTED',
        assignedToId: emp.id,
        leadSource,
        hubPartnerId: cpId,
        channelPartnerName: cpName,
        referenceType: params.partnerRole || (cpId ? 'CHANNEL_PARTNER' : null),
        referenceName: cpName,
        createdById: params.receptionistId || null,
        customFields: {
          source: leadSource,
          ...(params.partnerRole ? { partnerRole: params.partnerRole } : {}),
          siteVisitCount: 1,
          lastVisitWording: 'once',
          lastVisitOrdinal: '1st',
          currentlyHandledById: handledById,
          currentlyHandledByName: handledByName,
          remarks: checkInRemark,
          siteVisits: [
            {
              visitNumber: 1,
              wording: 'once',
              ordinal: '1st',
              visitedAt: now.toISOString(),
              salesRepId: handledById,
              salesRepName: handledByName,
              remarks: checkInRemark,
            },
          ],
          ...(params.email ? { email: params.email } : {}),
          ...(params.companyName ? { companyName: params.companyName } : {}),
          ...(cpId ? { hub_partner_id: cpId, channel_partner: cpName } : {}),
        },
      },
    });

    await prisma.crmFollowUp.create({
      data: {
        leadId: newLead.id,
        scheduledDate: now,
        scheduledTime: `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`,
        status: 'COMPLETED',
        remarks: `Visitor Desk check-in (1st visit)${cpName ? ` via CP ${cpName}` : ''}. ${handledRemark}. Assigned to ${salesRepName}.${userRemark ? ` Notes: ${userRemark}` : ''}`,
        assignedToId: handledById,
        createdById: params.receptionistId || null,
      },
    });

    try {
      emitErpUpdate('crm', 'leads', 'visitor-checkin');
    } catch (_) {}
    return newLead.id;
  },

  /**
   * For Visitor CP (unregistered CP) check-ins with a customer:
   * Always creates a new CRM lead, and if an existing lead matches the customer's
   * phone/name, flags the new lead as a duplicate so it is highlighted in CRM
   * with an option to mark it unique.
   */
  async createVisitorCpLeadWithDuplicateCheck(params: {
    customerName: string;
    customerPhone: string;
    email?: string | null;
    companyName?: string | null;
    cpName: string;
    partnerRole?: string | null;
    referredByPartnerPhone?: string | null;
    assignedToId: number;
    handledById?: number | null;
    remarks?: string | null;
    receptionistId?: string | null;
  }): Promise<string | null> {
    const cleanDigits = params.customerPhone.replace(/\D/g, '');
    const phone10 = last10(cleanDigits);
    const now = new Date();
    const emp = await prisma.employee.findUnique({
      where: { id: params.assignedToId },
      include: { generalInfo: { select: { fullName: true } } },
    });
    if (!emp) return null;
    const salesRepName = emp.generalInfo?.fullName || `Employee #${emp.id}`;
    const effectiveHandledId = params.handledById ?? emp.id;
    const handledEmp =
      effectiveHandledId !== emp.id
        ? await prisma.employee.findUnique({
            where: { id: effectiveHandledId },
            include: { generalInfo: { select: { fullName: true } } },
          })
        : emp;
    const handledById = handledEmp?.id ?? emp.id;
    const handledByName = handledEmp?.generalInfo?.fullName || salesRepName;
    const handledRemark = `Handled by ${handledByName}`;
    const userRemark = params.remarks?.trim() || '';
    const checkInRemark = userRemark ? `${userRemark} | ${handledRemark}` : handledRemark;

    let duplicateOf: { id: string; name: string | null; phone: string } | null = null;
    if (phone10.length >= 10) {
      duplicateOf = await prisma.crmLead.findFirst({
        where: { isDeleted: false, phone: { contains: phone10 } },
        select: { id: true, name: true, phone: true },
        orderBy: { updatedAt: 'desc' },
      });
    }
    if (!duplicateOf && params.customerName.trim().length >= 3) {
      duplicateOf = await prisma.crmLead.findFirst({
        where: { isDeleted: false, name: { equals: params.customerName.trim(), mode: 'insensitive' } },
        select: { id: true, name: true, phone: true },
        orderBy: { updatedAt: 'desc' },
      });
    }

    const defaultCamp = await crmService.ensureDefaultCampaign('PRE_SALES');
    const isDuplicate = Boolean(duplicateOf);
    const newLead = await prisma.crmLead.create({
      data: {
        campaignId: defaultCamp.id,
        phone: cleanDigits || params.customerPhone,
        name: params.customerName.trim(),
        status: 'NOT_STARTED',
        assignedToId: emp.id,
        leadSource: 'Visitor CP',
        hubPartnerId: null,
        channelPartnerName: params.cpName,
        referenceType: params.partnerRole || 'VISITOR_CP',
        referenceName: params.cpName,
        createdById: params.receptionistId || null,
        customFields: {
          source: 'Visitor CP',
          partnerRole: params.partnerRole || 'CP',
          ...(params.referredByPartnerPhone ? { referredByPartnerPhone: params.referredByPartnerPhone } : {}),
          isVisitorCpLead: true,
          isDuplicate,
          ...(duplicateOf
            ? {
                duplicateOfLeadId: duplicateOf.id,
                duplicateOfLeadName: duplicateOf.name,
                duplicateOfPhone: duplicateOf.phone,
                duplicateReason: `Visitor CP check-in matched existing lead (${duplicateOf.name})`,
                duplicateMarkedAt: now.toISOString(),
              }
            : {}),
          siteVisitCount: 1,
          lastVisitWording: 'once',
          lastVisitOrdinal: '1st',
          currentlyHandledById: handledById,
          currentlyHandledByName: handledByName,
          remarks: checkInRemark,
          siteVisits: [
            {
              visitNumber: 1,
              wording: 'once',
              ordinal: '1st',
              visitedAt: now.toISOString(),
              salesRepId: handledById,
              salesRepName: handledByName,
              remarks: checkInRemark,
            },
          ],
          ...(params.email ? { email: params.email } : {}),
          ...(params.companyName ? { companyName: params.companyName } : {}),
        },
      },
    });

    await prisma.crmFollowUp.create({
      data: {
        leadId: newLead.id,
        scheduledDate: now,
        scheduledTime: `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`,
        status: 'COMPLETED',
        remarks: `Visitor CP check-in (${params.cpName})${isDuplicate ? ' [DUPLICATE DETECTED]' : ''}. ${handledRemark}. Assigned to ${salesRepName}.${userRemark ? ` Notes: ${userRemark}` : ''}`,
        assignedToId: handledById,
        createdById: params.receptionistId || null,
      },
    });

    try {
      emitErpUpdate('crm', 'leads', 'visitor-checkin');
    } catch (_) {}
    if (isDuplicate) {
      try {
        const { notifyHubAdminsDuplicateLead } = require('../push/visitorNotify') as typeof import('../push/visitorNotify');
        void notifyHubAdminsDuplicateLead({
          leadId: newLead.id,
          customerName: params.customerName.trim(),
          partnerName: params.cpName,
          partnerRole: params.partnerRole,
          assignedToEmployeeId: emp.id,
        });
      } catch (_) {}
    }
    return newLead.id;
  },

  async checkIn(input: CheckInVisitorInput, receptionistId?: string) {
    if (!String(input.visitorName || '').trim()) {
      throw new Error('Visitor name is required');
    }
    const phone = normalizeIndianMobile(input.phoneNumber);
    if (!phone) {
      throw new Error('Valid 10-digit Indian mobile number is required');
    }
    if (!String(input.purpose || '').trim()) {
      throw new Error('Purpose is required');
    }
    const passNumber = input.passNumber?.trim() || (await this.generatePassNumber());
    const visitorType = (input.visitorType || 'CLIENT').toUpperCase();
    const workflows = await this.getVisitorWorkflows(input.subOrganization);
    const wf = resolveWorkflowForType(workflows, visitorType);

    if (wf.requiresCompanyClient) {
      if (!String(input.companyName || '').trim()) throw new Error('Company name is required for this visitor type');
      if (!String(input.clientName || '').trim()) throw new Error('Client name is required for this visitor type');
    }
    const isCp =
      wf.workflowMode === 'REGISTERED_CP' ||
      wf.workflowMode === 'UNREGISTERED_CP' ||
      wf.showHubCpPicker ||
      wf.isUnregisteredCp ||
      CP_VISITOR_TYPES.has(visitorType);
    const isCpCustomer =
      wf.workflowMode === 'CP_CUSTOMER' ||
      wf.showReferringCpPicker ||
      visitorType === 'CP_CUSTOMER' ||
      visitorType === 'CA_CUSTOMER' ||
      visitorType === 'DSA_CUSTOMER';
    const checkInNow = input.checkInNow !== false;
    if (checkInNow) {
      this.requireBuildingForInOut(input.buildingId, input.buildingName);
    }
    const expectedAt = parseExpectedAt(input.expectedAt);
    if (!checkInNow && !expectedAt) {
      throw new Error('Scheduled visits require both date and time (expectedAt)');
    }
    if (!checkInNow && expectedAt && startOfKolkataDay(expectedAt).getTime() < startOfKolkataDay(new Date()).getTime()) {
      throw new Error('Scheduled date cannot be in the past');
    }
    const rawHostId = input.currentlyHandledById ?? input.assignedToEmployeeId ?? input.hostEmployeeId;
    const effectiveHostId = Number(rawHostId);
    if (!Number.isFinite(effectiveHostId) || effectiveHostId <= 0) {
      throw new Error('Host employee (To meet) is required');
    }
    const hostExists = await prisma.employeeGeneralInfo.findUnique({
      where: { employeeId: effectiveHostId },
      select: { employeeId: true },
    });
    if (!hostExists) {
      throw new Error('Selected host employee was not found');
    }
    const needsAssigned = wf.requiresAssignedStaff;
    const assignedToId = needsAssigned ? (input.assignedToEmployeeId ?? effectiveHostId) : null;
    const handledById = input.currentlyHandledById ?? (needsAssigned ? assignedToId : null) ?? effectiveHostId;

    const partnerRole = (input.partnerRole?.trim().toUpperCase() ||
      wf.partnerRole ||
      (isCp || isCpCustomer ? 'CP' : null)) as 'CP' | 'CA' | 'DSA' | null;
    const referredByPartnerPhone = input.referredByPartnerPhone
      ? normalizeIndianMobile(input.referredByPartnerPhone) || input.referredByPartnerPhone.trim()
      : null;

    let resolvedHubPartnerId = input.hubPartnerId?.trim() || null;
    let resolvedCpName = input.companyName?.trim() || input.visitorName.trim();
    let isNewCp =
      Boolean(input.isNewCp) ||
      wf.isUnregisteredCp ||
      visitorType === 'VISITOR_CP' ||
      visitorType === 'VISITOR_CA' ||
      visitorType === 'VISITOR_DSA';

    if (isCp && !wf.isUnregisteredCp && !resolvedHubPartnerId) {
      const existingCp = await this.findMatchingHubPartner({
        phoneNumber: phone,
        email: input.email,
        visitorName: input.visitorName,
        companyName: input.companyName,
        partnerRole: partnerRole || undefined,
      });
      if (existingCp) {
        resolvedHubPartnerId = existingCp.id;
        resolvedCpName = existingCp.company_or_firm_name || existingCp.contact_person_name || resolvedCpName;
        isNewCp = false;
      } else {
        isNewCp = true;
      }
    } else if (resolvedHubPartnerId) {
      isNewCp = false;
    }

    if (
      (visitorType === 'CP' ||
        visitorType === 'CA' ||
        visitorType === 'DSA' ||
        visitorType === 'CHANNEL_PARTNER') &&
      !resolvedHubPartnerId
    ) {
      throw new Error(`Please select an existing registered ${partnerRole || 'Partner'}`);
    }

    if (isCp && isNewCp && !String(input.companyName || '').trim()) {
      throw new Error(`Company name is required for unregistered ${partnerRole || 'CP'}`);
    }

    const effectiveCustomerCpId = isCpCustomer
      ? (input.referredByCpId?.trim() || null)
      : (isCp && !isNewCp ? resolvedHubPartnerId : null);
    const effectiveCustomerCpName = isCpCustomer
      ? (input.referredByCpName?.trim() || input.companyName?.trim() || null)
      : (isCp && !isNewCp ? resolvedCpName : null);

    let linkedCrmLeadId = input.crmLeadId?.trim() || null;
    if (checkInNow) {
      linkedCrmLeadId = await this.resolveLeadForCheckIn({
        wf,
        isCp,
        isCpCustomer,
        isNewCp,
        partnerRole,
        effectiveCustomerCpId,
        effectiveCustomerCpName,
        resolvedCpName,
        referredByPartnerPhone,
        phone,
        visitorName: input.visitorName,
        clientName: input.clientName,
        clientPhone: input.clientPhone,
        email: input.email,
        companyName: input.companyName,
        assignedToId,
        handledById,
        effectiveHostId,
        crmLeadId: linkedCrmLeadId,
        remarks: input.remarks,
        receptionistId,
      });
    }

    const membersCount = Math.max(1, Math.min(500, Math.floor(Number(input.membersCount) || 1)));
    // Only scheduled (EXPECTED) visits receive an entry code; walk-ins and QR tokens do not generate passes.
    const entryCode = !checkInNow ? await this.generateEntryCode() : null;

    const via = checkInNow ? (input.checkInVia || 'DESK') : null;

    const row = await (prisma as any).visitorLog.create({
      data: {
        passNumber,
        qrToken: null,
        entryCode,
        membersCount,
        memberNames: normalizeMemberNames(input.memberNames),
        expectedAt: expectedAt,
        referredByCpId: isCpCustomer ? (input.referredByCpId?.trim() || null) : null,
        referredByCpName: isCpCustomer ? (effectiveCustomerCpName || null) : null,
        referredByPartnerPhone: isCpCustomer ? referredByPartnerPhone : null,
        crmLeadId: linkedCrmLeadId,
        cpMatchScore: isCpCustomer && Number.isFinite(Number(input.cpMatchScore))
          ? Math.round(Number(input.cpMatchScore))
          : null,
        checkInVia: via,
        visitorName: input.visitorName.trim(),
        phoneNumber: phone,
        email: input.email?.trim() || null,
        companyName: input.companyName?.trim() || null,
        clientName: input.clientName?.trim() || null,
        clientPhone: normalizeIndianMobile(input.clientPhone) || input.clientPhone?.trim() || null,
        photoUrl: input.photoUrl || null,
        govIdType: input.govIdType || null,
        govIdNumber: input.govIdNumber?.trim() || null,
        visitorType,
        customVisitorTypeText: input.customVisitorTypeText?.trim() || null,
        partnerRole,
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
        assignedToName: needsAssigned ? (input.assignedToName?.trim() || null) : null,
        currentlyHandledById: handledById,
        currentlyHandledByName:
          input.currentlyHandledByName?.trim() ||
          (needsAssigned ? input.assignedToName?.trim() : null) ||
          null,
        hubPartnerId: isCp ? resolvedHubPartnerId : null,
        isNewCp: isCp ? isNewCp : false,
      },
    });

    if (isCp) {
      try {
        await hubApiService.upsertPartnerAssignment({
          hubPartnerId: resolvedHubPartnerId,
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
    } else if (checkInNow) {
      void this.dispatchCheckInWelcomeComms(row);
    }

    const enriched = await this.enrichVisitor(row);
    return whatsapp ? { ...enriched, whatsapp } : enriched;
  },

  async resolveCommsContext(row: any) {
    const [building, conf] = await Promise.all([
      row?.buildingId
        ? (prisma as any).visitorBuilding
            .findUnique({ where: { id: row.buildingId } })
            .catch(() => null)
        : Promise.resolve(null),
      (prisma as any).visitorDeskConfig
        .findFirst({
          where: row?.subOrganization ? { subOrganization: row.subOrganization } : {},
        })
        .catch(() => null),
    ]);

    const globalTpl = normalizeVisitorMessageTemplates(conf?.messageTemplates);
    const vars: VisitorMessageTemplateVars = {
      visitorName: row?.visitorName,
      phone: row?.phoneNumber,
      email: row?.email,
      visitorType: row?.visitorCategory,
      companyName: row?.companyName,
      clientName: row?.clientName,
      buildingName: building?.name || row?.buildingName || 'NB Since 1946',
      gateName: building?.gateName || row?.gateName || 'Reception',
      buildingAddress: building?.address || '',
      hostName: row?.hostName,
      handledByName: row?.handledByName || row?.hostName,
      purpose: row?.purpose,
      passNumber: row?.passNumber,
      entryCode: row?.entryCode,
      scheduledTime: row?.expectedAt ? formatInKolkata(new Date(row.expectedAt)) : '',
      checkInTime: row?.checkInTime ? formatInKolkata(new Date(row.checkInTime)) : formatInKolkata(new Date()),
    };

    return { building, globalTpl, vars };
  },

  async dispatchCheckInWelcomeComms(row: any) {
    try {
      const { building, globalTpl, vars } = await this.resolveCommsContext(row);
      const tasks: Promise<unknown>[] = [];

      if (building?.whatsappEnabled !== false && globalTpl.whatsappCheckInEnabled && row?.phoneNumber) {
        tasks.push(
          sendVisitorCheckInWelcomeWhatsApp({
            phone: row.phoneNumber,
            templateOverride: building?.checkInWhatsappTemplate || globalTpl.whatsappCheckInTemplate,
            vars,
          }).catch(() => {}),
        );
      }

      if (building?.emailEnabled !== false && globalTpl.emailCheckInEnabled && row?.email) {
        tasks.push(
          sendVisitorCheckInWelcomeEmail({
            to: row.email,
            subjectTemplate: building?.checkInEmailSubject || globalTpl.emailCheckInSubject,
            bodyTemplate: building?.checkInEmailBody || globalTpl.emailCheckInBody,
            vars,
          }).catch(() => {}),
        );
      }

      await Promise.all(tasks);
    } catch (_) {}
  },

  async dispatchEntryCodeWhatsApp(row: any) {
    if (!row?.entryCode || !row?.expectedAt) {
      return { success: false, error: 'Missing entry code or scheduled time' };
    }
    const { building, globalTpl, vars } = await this.resolveCommsContext(row);

    let result: any = { success: false, skipped: true };
    if (building?.whatsappEnabled !== false && globalTpl.whatsappScheduleEnabled) {
      result = await sendVisitorEntryCodeWhatsApp({
        phone: row.phoneNumber,
        visitorName: row.visitorName,
        entryCode: row.entryCode,
        expectedAt: new Date(row.expectedAt),
        buildingName: vars.buildingName,
        templateOverride: building?.scheduleWhatsappTemplate || globalTpl.whatsappScheduleTemplate,
        vars,
      });
    }

    if (building?.emailEnabled !== false && globalTpl.emailScheduleEnabled && row?.email) {
      void sendVisitorScheduleEmail({
        to: row.email,
        subjectTemplate: building?.scheduleEmailSubject || globalTpl.emailScheduleSubject,
        bodyTemplate: building?.scheduleEmailBody || globalTpl.emailScheduleBody,
        vars,
      }).catch(() => {});
    }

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

  async resolveLeadForCheckIn(params: {
    wf: VisitorTypeWorkflowConfig;
    isCp: boolean;
    isCpCustomer: boolean;
    isNewCp: boolean;
    partnerRole: 'CP' | 'CA' | 'DSA' | null;
    effectiveCustomerCpId: string | null;
    effectiveCustomerCpName: string | null;
    resolvedCpName: string;
    referredByPartnerPhone: string | null;
    phone: string;
    visitorName: string;
    clientName?: string | null;
    clientPhone?: string | null;
    email?: string | null;
    companyName?: string | null;
    assignedToId: number | null;
    handledById: number | null;
    effectiveHostId: number;
    crmLeadId: string | null;
    remarks?: string | null;
    receptionistId?: string | null;
  }): Promise<string | null> {
    const { wf, isCp, isCpCustomer, isNewCp } = params;
    let linkedCrmLeadId = params.crmLeadId;
    const shouldCreateLead =
      wf.createsLeadOnCheckIn &&
      !isNewCp &&
      (wf.workflowMode === 'CP_CUSTOMER' ||
        (wf.workflowMode === 'REGISTERED_CP' && Boolean(params.clientName?.trim())) ||
        (!wf.syncsLeadToHub && Boolean(params.clientName?.trim() || params.visitorName.trim())));

    if (shouldCreateLead && (!wf.syncsLeadToHub || Boolean(params.effectiveCustomerCpId))) {
      const leadCustomerName =
        wf.workflowMode === 'REGISTERED_CP'
          ? String(params.clientName || '').trim()
          : (String(params.clientName || '').trim() || params.visitorName.trim());
      const leadCustomerPhone =
        wf.workflowMode === 'REGISTERED_CP'
          ? (normalizeIndianMobile(params.clientPhone) || params.phone)
          : params.phone;
      const leadAssigneeId = params.assignedToId ?? params.handledById ?? params.effectiveHostId;
      if (leadCustomerName) {
        linkedCrmLeadId = await this.syncVisitorCheckinToCrmAndHub({
          customerName: leadCustomerName,
          customerPhone: leadCustomerPhone,
          email: params.email,
          companyName: params.companyName,
          assignedToId: leadAssigneeId,
          handledById: params.handledById ?? leadAssigneeId,
          hubPartnerId: wf.syncsLeadToHub ? params.effectiveCustomerCpId : null,
          channelPartnerName: wf.syncsLeadToHub ? params.effectiveCustomerCpName : null,
          partnerRole: params.partnerRole,
          crmLeadId: linkedCrmLeadId,
          remarks: params.remarks,
          receptionistId: params.receptionistId,
          allowsCpTransfer: wf.allowsCpTransfer,
        });
      }
    } else if (
      (isCp && isNewCp && Boolean(params.clientName?.trim())) ||
      (isCpCustomer && !params.effectiveCustomerCpId && Boolean(params.effectiveCustomerCpName || params.referredByPartnerPhone))
    ) {
      const leadAssigneeId = params.assignedToId ?? params.handledById ?? params.effectiveHostId;
      const customerName = isCpCustomer
        ? (String(params.clientName || '').trim() || params.visitorName.trim())
        : String(params.clientName || '').trim();
      const customerPhone = isCpCustomer
        ? params.phone
        : (normalizeIndianMobile(params.clientPhone) || params.phone);
      linkedCrmLeadId = await this.createVisitorCpLeadWithDuplicateCheck({
        customerName,
        customerPhone,
        email: params.email,
        companyName: params.companyName,
        cpName: params.effectiveCustomerCpName || params.resolvedCpName,
        partnerRole: params.partnerRole,
        referredByPartnerPhone: params.referredByPartnerPhone,
        assignedToId: leadAssigneeId,
        handledById: params.handledById ?? leadAssigneeId,
        remarks: params.remarks,
        receptionistId: params.receptionistId,
      });
    }
    return linkedCrmLeadId;
  },

  /** Desk check-in of a pre-registered (EXPECTED) visitor without scanning. */
  async checkInExpected(
    id: string,
    via = 'DESK',
    opts?: { buildingId?: string | null; buildingName?: string | null },
  ) {
    const existing = await (prisma as any).visitorLog.findUnique({ where: { id } });
    if (!existing) throw new Error('Visitor log not found');
    if (existing.status !== 'EXPECTED') {
      throw new Error(
        existing.status === 'CHECKED_IN' ? 'Visitor is already checked in' : 'This visit is no longer expected',
      );
    }
    const effectiveBuildingId = existing.buildingId || opts?.buildingId || null;
    const effectiveBuildingName = existing.buildingName || opts?.buildingName || null;
    this.requireBuildingForInOut(effectiveBuildingId, effectiveBuildingName);

    const visitorType = String(existing.visitorType || 'CLIENT').toUpperCase();
    const workflows = await this.getVisitorWorkflows(existing.subOrganization ?? undefined);
    const wf = resolveWorkflowForType(workflows, visitorType);
    const isCp =
      wf.workflowMode === 'REGISTERED_CP' ||
      wf.workflowMode === 'UNREGISTERED_CP' ||
      wf.showHubCpPicker ||
      wf.isUnregisteredCp ||
      CP_VISITOR_TYPES.has(visitorType);
    const isCpCustomer =
      wf.workflowMode === 'CP_CUSTOMER' ||
      wf.showReferringCpPicker ||
      visitorType === 'CP_CUSTOMER' ||
      visitorType === 'CA_CUSTOMER' ||
      visitorType === 'DSA_CUSTOMER';
    const partnerRole = (existing.partnerRole?.trim().toUpperCase() ||
      wf.partnerRole ||
      (isCp || isCpCustomer ? 'CP' : null)) as 'CP' | 'CA' | 'DSA' | null;
    const isNewCp = Boolean(existing.isNewCp) || wf.isUnregisteredCp;
    const resolvedCpName = existing.companyName?.trim() || existing.visitorName?.trim() || '';
    const effectiveCustomerCpId = isCpCustomer
      ? (existing.referredByCpId?.trim() || null)
      : (isCp && !isNewCp ? (existing.hubPartnerId?.trim() || null) : null);
    const effectiveCustomerCpName = isCpCustomer
      ? (existing.referredByCpName?.trim() || existing.companyName?.trim() || null)
      : (isCp && !isNewCp ? resolvedCpName : null);

    const linkedCrmLeadId = await this.resolveLeadForCheckIn({
      wf,
      isCp,
      isCpCustomer,
      isNewCp,
      partnerRole,
      effectiveCustomerCpId,
      effectiveCustomerCpName,
      resolvedCpName,
      referredByPartnerPhone: existing.referredByPartnerPhone || null,
      phone: normalizeIndianMobile(existing.phoneNumber) || String(existing.phoneNumber || ''),
      visitorName: existing.visitorName || '',
      clientName: existing.clientName,
      clientPhone: existing.clientPhone,
      email: existing.email,
      companyName: existing.companyName,
      assignedToId: existing.assignedToEmployeeId ?? null,
      handledById: existing.currentlyHandledById ?? null,
      effectiveHostId: Number(existing.hostEmployeeId),
      crmLeadId: existing.crmLeadId ?? null,
      remarks: existing.remarks,
      receptionistId: existing.receptionistId ?? null,
    });

    const now = new Date();
    const updated = await (prisma as any).visitorLog.update({
      where: { id },
      data: {
        status: 'CHECKED_IN',
        checkInTime: now,
        checkInVia: via,
        ...(linkedCrmLeadId && linkedCrmLeadId !== existing.crmLeadId ? { crmLeadId: linkedCrmLeadId } : {}),
        ...(existing.buildingId ? {} : { buildingId: effectiveBuildingId, buildingName: effectiveBuildingName }),
        ...(existing.codeUsedAt ? {} : { codeUsedAt: now }),
      },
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
    void this.dispatchCheckInWelcomeComms(updated);
    return this.enrichVisitor(updated);
  },

  async preRegister(input: CheckInVisitorInput, receptionistId?: string) {
    return this.checkIn({ ...input, checkInNow: false }, receptionistId);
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

  /**
   * Match an NB Hub Channel Partner using phone, email, contact/visitor name, or company/firm name.
   */
  async findMatchingHubPartner(input: {
    phoneNumber?: string;
    email?: string;
    visitorName?: string;
    companyName?: string;
    partnerRole?: string;
  }) {
    const roleFilter = input.partnerRole ? input.partnerRole.trim().toUpperCase() : null;
    const phone10 = last10(input.phoneNumber);
    if (phone10.length >= 10) {
      const byPhone = await hubApiService.lookupChannelPartnerByPhone(phone10).catch(() => null);
      if (byPhone && (!roleFilter || String((byPhone as any).role || 'CP').toUpperCase() === roleFilter)) {
        return byPhone;
      }
    }
    const allPartners = await hubApiService.listChannelPartners().catch(() => []);
    const partners = roleFilter
      ? allPartners.filter((p) => String((p as any).role || 'CP').toUpperCase() === roleFilter)
      : allPartners;
    if (!partners.length) return null;

    const email = (input.email || '').trim().toLowerCase();
    const company = (input.companyName || '').trim().toLowerCase();
    const vName = (input.visitorName || '').trim();

    let best: { partner: any; score: number } | null = null;
    for (const p of partners) {
      let score = 0;
      if (phone10.length >= 10 && last10(p.phone) === phone10) score += 60;
      const pEmail = (p.email || '').trim().toLowerCase();
      if (email && pEmail && email === pEmail) score += 45;
      const pFirm = (p.company_or_firm_name || '').trim().toLowerCase();
      if (company && pFirm) {
        if (company === pFirm) score += 40;
        else if (pFirm.includes(company) || company.includes(pFirm)) score += 25;
      }
      const pContact = (p.contact_person_name || '').trim();
      const sim = Math.max(
        nameSimilarity(vName, pContact),
        nameSimilarity(vName, p.company_or_firm_name || ''),
        nameSimilarity(vName, p.username || ''),
      );
      if (sim > 0) score += Math.round(35 * sim);

      if (score >= 40 && (!best || score > best.score)) {
        best = { partner: p, score };
      }
    }
    return best ? best.partner : null;
  },

  /**
   * Comprehensive multi-field lookup comparing phone, name, email, company, and client details
   * across NB Hub Channel Partners, past VisitorLogs, and CRM Leads.
   */
  async lookupVisitorOrCp(input: {
    phoneNumber?: string;
    visitorName?: string;
    email?: string;
    companyName?: string;
    clientName?: string;
  }) {
    const cleanPhone = (input.phoneNumber || '').trim();
    const phone10 = last10(cleanPhone);
    const email = (input.email || '').trim().toLowerCase();
    const vName = (input.visitorName || '').trim();
    const company = (input.companyName || '').trim().toLowerCase();
    const firstToken = nameTokens(vName)[0];
    const companyToken = nameTokens(company)[0];

    const logOr: any[] = [];
    if (phone10.length >= 10) logOr.push({ phoneNumber: { endsWith: phone10 } });
    if (email) logOr.push({ email: { equals: email, mode: 'insensitive' } });
    if (firstToken && firstToken.length >= 3) logOr.push({ visitorName: { contains: firstToken, mode: 'insensitive' } });
    if (companyToken && companyToken.length >= 3) logOr.push({ companyName: { contains: companyToken, mode: 'insensitive' } });

    const leadOr: any[] = [];
    if (phone10.length >= 6) leadOr.push({ phone: { contains: phone10 } });
    if (firstToken && firstToken.length >= 3) leadOr.push({ name: { contains: firstToken, mode: 'insensitive' } });
    if (companyToken && companyToken.length >= 3) leadOr.push({ channelPartnerName: { contains: companyToken, mode: 'insensitive' } });

    const [recentLogs, partners, crmLeads] = await Promise.all([
      logOr.length
        ? (prisma as any).visitorLog.findMany({
            where: { OR: logOr },
            orderBy: { createdAt: 'desc' },
            take: 25,
          }).catch(() => [])
        : Promise.resolve([]),
      hubApiService.listChannelPartners().catch(() => []),
      leadOr.length
        ? prisma.crmLead.findMany({
            where: { isDeleted: false, OR: leadOr },
            include: { cpTransfers: { orderBy: { transferredAt: 'desc' } } },
            orderBy: { updatedAt: 'desc' },
            take: 15,
          }).catch(() => [])
        : Promise.resolve([]),
    ]);

    // Score NB Hub Partners
    const cpCandidates = partners
      .map((p) => {
        const matched: string[] = [];
        let score = 0;
        if (phone10.length >= 10 && last10(p.phone) === phone10) {
          score += 55;
          matched.push('Phone');
        }
        const pEmail = (p.email || '').trim().toLowerCase();
        if (email && pEmail && pEmail === email) {
          score += 30;
          matched.push('Email');
        }
        const pFirm = (p.company_or_firm_name || '').trim().toLowerCase();
        if (company && pFirm && (company === pFirm || pFirm.includes(company) || company.includes(pFirm))) {
          score += 30;
          matched.push('Company');
        }
        const sim = Math.max(
          nameSimilarity(vName, p.contact_person_name),
          nameSimilarity(vName, p.company_or_firm_name),
        );
        if (sim > 0) {
          score += Math.round(25 * sim);
          matched.push('Name');
        }
        return { partner: p, score: Math.min(100, score), matchedFields: matched };
      })
      .filter((x) => x.score >= 25)
      .sort((a, b) => b.score - a.score);

    // Score VisitorLogs
    const scoredLogs = (recentLogs as any[])
      .map((r) => {
        const matched: string[] = [];
        let score = 0;
        if (phone10.length >= 10 && last10(r.phoneNumber) === phone10) {
          score += 55;
          matched.push('Phone');
        }
        if (email && r.email && r.email.trim().toLowerCase() === email) {
          score += 25;
          matched.push('Email');
        }
        if (company && r.companyName) {
          const rc = r.companyName.trim().toLowerCase();
          if (rc === company || rc.includes(company) || company.includes(rc)) {
            score += 25;
            matched.push('Company');
          }
        }
        const sim = nameSimilarity(vName, r.visitorName);
        if (sim > 0) {
          score += Math.round(25 * sim);
          matched.push('Name');
        }
        return { log: r, score: Math.min(100, score), matchedFields: matched };
      })
      .filter((x) => x.score >= 25)
      .sort((a, b) => b.score - a.score);

    // Score CrmLeads
    const scoredLeads = (crmLeads as any[])
      .map((l) => {
        const cf = (l.customFields as any) || {};
        const matched: string[] = [];
        let score = 0;
        if (phone10.length >= 10 && last10(l.phone) === phone10) {
          score += 55;
          matched.push('Phone');
        }
        const lEmail = String(cf.email || cf.Email || '').trim().toLowerCase();
        if (email && lEmail && lEmail === email) {
          score += 25;
          matched.push('Email');
        }
        const sim = nameSimilarity(vName, l.name);
        if (sim > 0) {
          score += Math.round(25 * sim);
          matched.push('Name');
        }
        return { lead: l, score: Math.min(100, score), matchedFields: matched };
      })
      .filter((x) => x.score >= 25)
      .sort((a, b) => b.score - a.score);

    const bestCp = cpCandidates[0] || null;
    const recent = scoredLogs[0]?.log || null;
    const crmLead = scoredLeads[0]?.lead || null;

    if (!bestCp && !recent && !crmLead) return null;

    const totalVisits = recent && last10(recent.phoneNumber).length >= 10
      ? await (prisma as any).visitorLog.count({
          where: { phoneNumber: { endsWith: last10(recent.phoneNumber) } },
        })
      : recent
        ? 1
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

    const serializedCpCandidates = cpCandidates.slice(0, 5).map((c) => ({
      hubPartnerId: c.partner.id,
      contactPersonName: c.partner.contact_person_name || null,
      companyName: c.partner.company_or_firm_name || null,
      phone: c.partner.phone || null,
      email: c.partner.email || null,
      assignedToEmployeeId: c.partner.assigned_to_employee_id ?? null,
      assignedToName: c.partner.assigned_to_name ?? null,
      score: c.score,
      matchedFields: c.matchedFields,
    }));

    if (bestCp) {
      const cp = bestCp.partner;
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
        matchScore: bestCp.score,
        matchedFields: bestCp.matchedFields,
        cpCandidates: serializedCpCandidates,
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
      lastHostId: crmLead?.assignedToId ?? recent?.hostEmployeeId ?? null,
      isChannelPartner: Boolean(bestCp),
      isVisitorCp: recent?.visitorType === 'VISITOR_CP' && !recent?.clientName,
      hubPartnerId: recent?.hubPartnerId ?? null,
      assignedToEmployeeId: crmLead?.assignedToId ?? recent?.assignedToEmployeeId ?? null,
      assignedToName: recent?.assignedToName ?? null,
      isNewCp: recent?.isNewCp === true,
      referredByCpId: recent?.referredByCpId ?? null,
      referredByCpName: recent?.referredByCpName ?? null,
      matchScore: scoredLogs[0]?.score ?? scoredLeads[0]?.score ?? 0,
      matchedFields: scoredLogs[0]?.matchedFields ?? scoredLeads[0]?.matchedFields ?? [],
      cpCandidates: serializedCpCandidates,
      ...crmLeadFields,
    };
  },

  async lookupByPhone(phoneNumber: string) {
    return this.lookupVisitorOrCp({ phoneNumber });
  },

  async list(query?: {
    status?: string;
    search?: string;
    subOrganization?: string;
    buildingId?: string;
    partnerAdminProfiles?: HubAdminProfile[];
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

    const partnerTypes = query?.partnerAdminProfiles?.length
      ? visitorTypesForProfiles(query.partnerAdminProfiles)
      : [];

    if (query?.buildingId && partnerTypes.length) {
      where.AND = [
        ...(Array.isArray(where.AND) ? where.AND : []),
        { OR: [{ buildingId: query.buildingId }, { visitorType: { in: partnerTypes } }] },
      ];
    } else if (query?.buildingId) {
      where.buildingId = query.buildingId;
    } else if (partnerTypes.length) {
      where.visitorType = { in: partnerTypes };
    }

    if (query?.search?.trim()) {
      const q = query.search.trim();
      where.AND = [
        ...(Array.isArray(where.AND) ? where.AND : []),
        {
          OR: [
            { visitorName: { contains: q, mode: 'insensitive' } },
            { phoneNumber: { contains: q, mode: 'insensitive' } },
            { companyName: { contains: q, mode: 'insensitive' } },
            { clientName: { contains: q, mode: 'insensitive' } },
            { passNumber: { contains: q, mode: 'insensitive' } },
            { entryCode: { contains: q, mode: 'insensitive' } },
            { purpose: { contains: q, mode: 'insensitive' } },
            { referredByCpName: { contains: q, mode: 'insensitive' } },
          ],
        },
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

  async getStats(subOrganization?: string, buildingId?: string, partnerAdminProfiles?: HubAdminProfile[]) {
    const todayStart = startOfKolkataDay(new Date());
    const tomorrowStart = new Date(endOfKolkataDay(todayStart).getTime() + 1);

    const whereBase: any = { isTest: false };
    if (subOrganization) whereBase.subOrganization = subOrganization;
    const partnerTypes = partnerAdminProfiles?.length
      ? visitorTypesForProfiles(partnerAdminProfiles)
      : [];
    if (buildingId && partnerTypes.length) {
      whereBase.OR = [{ buildingId }, { visitorType: { in: partnerTypes } }];
    } else if (buildingId) {
      whereBase.buildingId = buildingId;
    } else if (partnerTypes.length) {
      whereBase.visitorType = { in: partnerTypes };
    }

    const courierWhere: any = { status: 'PENDING' };
    if (subOrganization) courierWhere.subOrganization = subOrganization;
    if (buildingId) courierWhere.buildingId = buildingId;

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
        where: courierWhere,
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
    whatsappEnabled?: boolean;
    checkInWhatsappTemplate?: string | null;
    scheduleWhatsappTemplate?: string | null;
    emailEnabled?: boolean;
    checkInEmailSubject?: string | null;
    checkInEmailBody?: string | null;
    scheduleEmailSubject?: string | null;
    scheduleEmailBody?: string | null;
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
        whatsappEnabled: data.whatsappEnabled !== false,
        checkInWhatsappTemplate: data.checkInWhatsappTemplate?.trim() || null,
        scheduleWhatsappTemplate: data.scheduleWhatsappTemplate?.trim() || null,
        emailEnabled: data.emailEnabled !== false,
        checkInEmailSubject: data.checkInEmailSubject?.trim() || null,
        checkInEmailBody: data.checkInEmailBody?.trim() || null,
        scheduleEmailSubject: data.scheduleEmailSubject?.trim() || null,
        scheduleEmailBody: data.scheduleEmailBody?.trim() || null,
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
      whatsappEnabled?: boolean;
      checkInWhatsappTemplate?: string | null;
      scheduleWhatsappTemplate?: string | null;
      emailEnabled?: boolean;
      checkInEmailSubject?: string | null;
      checkInEmailBody?: string | null;
      scheduleEmailSubject?: string | null;
      scheduleEmailBody?: string | null;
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
        ...(data.whatsappEnabled !== undefined ? { whatsappEnabled: Boolean(data.whatsappEnabled) } : {}),
        ...(data.checkInWhatsappTemplate !== undefined
          ? { checkInWhatsappTemplate: data.checkInWhatsappTemplate?.trim() || null }
          : {}),
        ...(data.scheduleWhatsappTemplate !== undefined
          ? { scheduleWhatsappTemplate: data.scheduleWhatsappTemplate?.trim() || null }
          : {}),
        ...(data.emailEnabled !== undefined ? { emailEnabled: Boolean(data.emailEnabled) } : {}),
        ...(data.checkInEmailSubject !== undefined
          ? { checkInEmailSubject: data.checkInEmailSubject?.trim() || null }
          : {}),
        ...(data.checkInEmailBody !== undefined
          ? { checkInEmailBody: data.checkInEmailBody?.trim() || null }
          : {}),
        ...(data.scheduleEmailSubject !== undefined
          ? { scheduleEmailSubject: data.scheduleEmailSubject?.trim() || null }
          : {}),
        ...(data.scheduleEmailBody !== undefined
          ? { scheduleEmailBody: data.scheduleEmailBody?.trim() || null }
          : {}),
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

  // ── Desk Configuration ───────────────────────────────────────────────────

  async getConfig(subOrganization?: string) {
    const [conf, visitorWorkflows] = await Promise.all([
      (prisma as any).visitorDeskConfig.findFirst({
        where: subOrganization ? { subOrganization } : {},
      }),
      this.getVisitorWorkflows(subOrganization),
    ]);
    return {
      requirePhoto: false,
      requireGovtId: false,
      requireVehicle: false,
      overstayThresholdHours: 4,
      passNumberPrefix: 'NB-VIS-',
      autoNotifyHost: true,
      ...(conf || {}),
      messageTemplates: normalizeVisitorMessageTemplates(conf?.messageTemplates),
      visitorWorkflows,
    };
  },

  async updateConfig(subOrganization: string | undefined, data: any) {
    const patch: any = { ...data };
    if (data?.messageTemplates && typeof data.messageTemplates === 'object') {
      patch.messageTemplates = normalizeVisitorMessageTemplates(data.messageTemplates);
    }
    if (Array.isArray(data?.visitorWorkflows)) {
      const normalized = data.visitorWorkflows
        .map((w: any, idx: number) => normalizeWorkflowItem(w, idx))
        .filter((w: VisitorTypeWorkflowConfig | null): w is VisitorTypeWorkflowConfig => Boolean(w));
      patch.visitorWorkflows = normalized;

      // Keep SystemLookup VISITOR_TYPE in sync for labels, active state, and sort order
      for (const wf of normalized) {
        await prisma.systemLookup
          .upsert({
            where: { category_code: { category: 'VISITOR_TYPE', code: wf.code } },
            create: {
              category: 'VISITOR_TYPE',
              code: wf.code,
              label: wf.label,
              isActive: wf.isActive,
              sortOrder: wf.sortOrder,
            },
            update: {
              label: wf.label,
              isActive: wf.isActive,
              sortOrder: wf.sortOrder,
            },
          })
          .catch(() => {});
      }
    }
    const saved = await (prisma as any).visitorDeskConfig.upsert({
      where: { subOrganization: subOrganization || '__GLOBAL__' },
      create: {
        subOrganization: subOrganization || '__GLOBAL__',
        ...patch,
      },
      update: patch,
    });
    const visitorWorkflows = await this.getVisitorWorkflows(subOrganization);
    try {
      emitErpUpdate('visitors', 'workflows', 'updated');
    } catch (_) {}
    return {
      ...saved,
      messageTemplates: normalizeVisitorMessageTemplates(saved?.messageTemplates),
      visitorWorkflows,
    };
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

    const allWorkflows = await this.getVisitorWorkflows(building.subOrganization ?? undefined);
    const activeWorkflows = allWorkflows.filter((w) => w.isActive);
    const visitorTypes = activeWorkflows.map((w) => ({
      code: w.code,
      label: w.label,
      requiresCompanyClient: w.requiresCompanyClient,
      requiresAssignedStaff: w.requiresAssignedStaff,
      showHubCpPicker: w.showHubCpPicker,
      showReferringCpPicker: w.showReferringCpPicker,
      isUnregisteredCp: w.isUnregisteredCp,
      autoDetectPartner: w.autoDetectPartner,
      requiresCustomText: w.requiresCustomText,
      partnerRole: w.partnerRole ?? null,
      workflowMode: w.workflowMode,
      showInPublicForm: w.showInPublicForm,
    }));

    // Dynamic visitor purposes from reception-managed system_lookups (same source as desk).
    let purposes: Array<{ code: string; label: string }> = [];
    try {
      const rows = await prisma.systemLookup.findMany({
        where: { category: 'VISITOR_PURPOSE', isActive: true },
        orderBy: [{ sortOrder: 'asc' }, { label: 'asc' }],
        select: { code: true, label: true },
      });
      purposes = rows.map((r) => ({ code: r.code, label: r.label }));
    } catch {
      purposes = [];
    }
    if (!purposes.length) {
      purposes = [
        { code: 'BUSINESS_MEETING', label: 'Business Meeting' },
        { code: 'JOB_INTERVIEW', label: 'Job Interview' },
        { code: 'VENDOR_MEET', label: 'Vendor Discussion' },
        { code: 'MAINTENANCE_SERVICE', label: 'Maintenance / Service' },
        { code: 'SITE_INSPECTION', label: 'Site Inspection / Audit' },
        { code: 'DELIVERY_PICKUP', label: 'Delivery / Pickup' },
        { code: 'OTHER', label: 'Other' },
      ];
    }

    let channelPartners: Array<{
      id: string;
      company_or_firm_name?: string | null;
      contact_person_name?: string | null;
      username?: string | null;
      assigned_to_employee_id?: number | null;
      assigned_to_name?: string | null;
    }> = [];
    try {
      const cps = await hubApiService.listChannelPartners();
      channelPartners = (Array.isArray(cps) ? cps : []).map((cp: any) => ({
        id: String(cp.id),
        role: String(cp.role || 'CP').toUpperCase(),
        company_or_firm_name: cp.company_or_firm_name ?? cp.companyOrFirmName ?? null,
        contact_person_name: cp.contact_person_name ?? cp.contactPersonName ?? null,
        username: cp.username ?? null,
        assigned_to_employee_id: cp.assigned_to_employee_id ?? cp.assignedToEmployeeId ?? null,
        assigned_to_name: cp.assigned_to_name ?? cp.assignedToName ?? null,
      }));
    } catch {
      channelPartners = [];
    }

    return {
      buildingId: building.id,
      buildingName: building.name,
      gateName: building.gateName ?? null,
      entryUrl: this.entryPosterUrl(building.id),
      neverExpires: true,
      buildingScoped: true,
      visitorTypes,
      purposes,
      channelPartners,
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
    if (!q) return [];
    const take = Math.min(25, Math.max(1, Number(opts.limit) || 20));

    const textFilter = {
      OR: [
        { fullName: { contains: q, mode: 'insensitive' as const } },
        { department: { contains: q, mode: 'insensitive' as const } },
        { designation: { contains: q, mode: 'insensitive' as const } },
        { employeeCode: { contains: q, mode: 'insensitive' as const } },
      ],
    };

    const activeEmployee = { employee: { status: 'ACTIVE' as const } };

    const run = async (scopeSubOrg: boolean) => {
      const where: any = {
        AND: [activeEmployee, textFilter],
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

  async publicLookupPartner(
    input: {
      buildingId: string;
      phoneNumber?: string;
      visitorName?: string;
      companyName?: string;
      partnerRole?: string;
    },
    rateKey: string,
  ) {
    const buildingId = String(input.buildingId || '').trim();
    if (!buildingId) throw new VisitorScanError('buildingId is required', undefined, 400);
    const rl = checkRateLimit(`visitor-public-lookup:${rateKey}:${buildingId}`, 30, 10 * 60 * 1000);
    if (!rl.ok) {
      throw new VisitorScanError(`Too many lookup attempts. Try again in ${rl.retryAfterSec}s`, undefined, 429);
    }
    const building = await (prisma as any).visitorBuilding.findFirst({
      where: { id: buildingId, isActive: true },
      select: { id: true },
    });
    if (!building) throw new VisitorScanError('Building not found or inactive', undefined, 404);

    const matched = await this.findMatchingHubPartner({
      phoneNumber: input.phoneNumber,
      visitorName: input.visitorName,
      companyName: input.companyName,
      partnerRole: input.partnerRole,
    });
    if (!matched) {
      return { matched: false, status: 'UNREGISTERED' as const };
    }
    return {
      matched: true,
      status: 'REGISTERED' as const,
      partnerId: matched.id,
      role: String((matched as any).role || 'CP').toUpperCase(),
      companyName: matched.company_or_firm_name || null,
      contactPersonName: matched.contact_person_name || null,
      assignedToEmployeeId: matched.assigned_to_employee_id ?? null,
      assignedToName: matched.assigned_to_name ?? null,
    };
  },

  async publicSelfCheckIn(
    input: {
      visitorName: string;
      phoneNumber: string;
      hostEmployeeId: number;
      purpose: string;
      visitorType?: string;
      customVisitorTypeText?: string;
      partnerRole?: string;
      companyName?: string;
      clientName?: string;
      clientPhone?: string;
      hubPartnerId?: string;
      referredByCpId?: string;
      referredByCpName?: string;
      referredByPartnerPhone?: string;
      remarks?: string;
      assignedToEmployeeId?: number;
      currentlyHandledById?: number;
      buildingId?: string;
    },
    rateKey: string,
  ) {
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
    const workflows = await this.getVisitorWorkflows(building.subOrganization ?? undefined);
    const { phone, visitorType } = assertMinimalWalkInFields(input, workflows);

    const hostId = Number(input.hostEmployeeId);
    const host = await prisma.employeeGeneralInfo.findFirst({
      where: { employeeId: hostId, employee: { status: 'ACTIVE' } },
      select: { employeeId: true, fullName: true },
    });
    if (!host) {
      throw new VisitorScanError('Selected host employee was not found. Search again and pick a name.', undefined, 400);
    }

    try {
      return await this.checkIn(
        {
          visitorName: input.visitorName,
          phoneNumber: phone,
          hostEmployeeId: hostId,
          purpose: input.purpose,
          visitorType,
          customVisitorTypeText: input.customVisitorTypeText,
          partnerRole: input.partnerRole,
          companyName: input.companyName,
          clientName: input.clientName,
          clientPhone: input.clientPhone,
          hubPartnerId: input.hubPartnerId,
          referredByCpId: input.referredByCpId,
          referredByCpName: input.referredByCpName,
          referredByPartnerPhone: input.referredByPartnerPhone,
          remarks: input.remarks,
          assignedToEmployeeId: input.assignedToEmployeeId,
          currentlyHandledById: input.currentlyHandledById ?? hostId,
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

    const visitor = await (prisma as any).visitorLog.findUnique({ where: { entryCode: entry } });
    if (!visitor) throw new VisitorScanError('Invalid or unknown entry code', undefined, 404);
    if (visitor.status === 'CANCELLED') {
      throw new VisitorScanError('This visit was cancelled', await this.enrichVisitor(visitor), 409);
    }
    if (visitor.buildingId) {
      if (!(await this.desksShareLocation(buildingId, visitor.buildingId))) {
        throw new VisitorScanError(
          `This code belongs to ${visitor.buildingName || 'another building'}`,
          await this.enrichVisitor(visitor),
          409,
        );
      }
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
      // Bind poster building on successful redeem if the scheduled visit had none.
      if (!visitor.buildingId) {
        await (prisma as any).visitorLog.update({
          where: { id: visitor.id },
          data: { buildingId: building.id, buildingName: building.name },
        });
      }
      const updated = await this.checkInExpected(visitor.id, 'ENTRY_CODE');
      const codeUsedAt = new Date();
      try {
        await (prisma as any).visitorLog.update({
          where: { id: updated.id },
          data: { codeUsedAt },
        });
      } catch (_) {}
      return { action: 'CHECKED_IN' as const, visitor: await this.enrichVisitor({ ...updated, codeUsedAt }) };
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
        ? 'This code was already completed historically'
        : 'This code is no longer valid',
      await this.enrichVisitor(visitor),
      409,
    );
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
    if (patch.visitorName !== undefined && !data.visitorName) {
      throw new Error('Visitor name is required');
    }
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
    if (patch.purpose !== undefined && !data.purpose) {
      throw new Error('Purpose is required');
    }
    const effectiveType = data.visitorType ?? existing.visitorType;
    const workflows = await this.getVisitorWorkflows(existing.subOrganization ?? undefined);
    if (needsCompanyClient(effectiveType, workflows)) {
      const effectiveCompany = data.companyName !== undefined ? data.companyName : existing.companyName;
      const effectiveClient = data.clientName !== undefined ? data.clientName : existing.clientName;
      if (!String(effectiveCompany || '').trim()) throw new Error('Company name is required for this visitor type');
      if (!String(effectiveClient || '').trim()) throw new Error('Client name is required for this visitor type');
    }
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
    if (patch.isTest !== undefined) data.isTest = Boolean(patch.isTest);
    if (patch.membersCount !== undefined) {
      data.membersCount = Math.max(1, Math.min(500, Math.floor(Number(patch.membersCount) || 1)));
    }
    if (patch.memberNames !== undefined) data.memberNames = normalizeMemberNames(patch.memberNames);
    str('referredByCpId');
    str('referredByCpName');
    str('crmLeadId');
    if (patch.expectedAt !== undefined) {
      const parsedExp = parseExpectedAt(patch.expectedAt);
      data.expectedAt = parsedExp;
      if (parsedExp && (data.status ?? existing.status) === 'EXPECTED') {
        data.checkInTime = parsedExp;
      }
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
    if (startOfKolkataDay(expectedAt).getTime() < startOfKolkataDay(new Date()).getTime()) {
      throw new Error('Scheduled date cannot be in the past');
    }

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

  async addComment(
    id: string,
    textInput: string,
    actor?: { userId?: string; employeeId?: number; authorName?: string },
  ) {
    const cleanText = String(textInput || '').trim();
    if (!cleanText) throw new Error('Comment text is required');
    const existing = await (prisma as any).visitorLog.findUnique({ where: { id } });
    if (!existing) throw new Error('Visitor entry not found');

    let authorName = String(actor?.authorName || '').trim();
    if (!authorName && actor?.employeeId != null && Number.isFinite(Number(actor.employeeId))) {
      const info = await prisma.employeeGeneralInfo.findUnique({
        where: { employeeId: Number(actor.employeeId) },
        select: { fullName: true },
      });
      authorName = String(info?.fullName || '').trim();
    }
    if (!authorName && actor?.userId) {
      const u = await prisma.user.findUnique({
        where: { id: String(actor.userId) },
        select: { username: true, employee: { select: { generalInfo: { select: { fullName: true } } } } },
      });
      authorName = String(u?.employee?.generalInfo?.fullName || u?.username || '').trim();
    }
    if (!authorName) authorName = 'Staff';

    const nowIso = new Date().toISOString();
    const commentEntry = {
      id: randomBytes(8).toString('hex'),
      text: cleanText,
      by: authorName,
      at: nowIso,
    };
    const prevComments = Array.isArray(existing.comments) ? [...existing.comments] : [];
    const nextComments = [commentEntry, ...prevComments];

    const updated = await (prisma as any).visitorLog.update({
      where: { id },
      data: { comments: nextComments },
    });

    if (existing.crmLeadId) {
      try {
        const lead = await prisma.crmLead.findUnique({
          where: { id: existing.crmLeadId },
          select: { id: true, scope: true, customFields: true },
        });
        if (lead) {
          const cf = (lead.customFields as Record<string, any>) || {};
          const events = Array.isArray(cf.leadEventHistory) ? [...cf.leadEventHistory] : [];
          events.push({
            type: 'COMMENT',
            summary: cleanText,
            by: authorName,
            at: nowIso,
          });
          await prisma.crmLead.update({
            where: { id: lead.id },
            data: { customFields: { ...cf, leadEventHistory: events } },
          });
          try {
            const { emitCrmUpdate } = await import('../collaboration/socket');
            emitCrmUpdate({ leadId: lead.id, reason: 'comment', scope: lead.scope });
          } catch (_) {}
        }
      } catch (_) {}
    }

    try {
      emitErpUpdate('visitors', 'desk', 'comment');
    } catch (_) {}

    return { comment: commentEntry, visitor: await this.enrichVisitor(updated) };
  },
};
