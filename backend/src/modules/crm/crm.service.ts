import type { Request, Response } from 'express';
import { CrmLeadStatus } from '@prisma/client';
import { prisma } from '../../config/prisma';
import { emitErpUpdate } from '../collaboration/socket';
import * as crypto from 'crypto';
import * as path from 'path';
import * as fs from 'fs';
import * as xlsx from 'xlsx';
// @ts-ignore
import * as archiverModule from 'archiver';

function initZipArchive(options: any = { zlib: { level: 9 } }): any {
  const mod: any = archiverModule;
  if (mod.ZipArchive) {
    return new mod.ZipArchive(options);
  }
  if (mod.default?.ZipArchive) {
    return new mod.default.ZipArchive(options);
  }
  if (typeof mod.default === 'function') {
    return mod.default('zip', options);
  }
  if (typeof mod === 'function') {
    return mod('zip', options);
  }
  try {
    const directReq = require('archiver');
    if (directReq.ZipArchive) return new directReq.ZipArchive(options);
    if (directReq.default?.ZipArchive) return new directReq.default.ZipArchive(options);
    if (typeof directReq === 'function') return directReq('zip', options);
    if (typeof directReq.default === 'function') return directReq.default('zip', options);
  } catch (_) {}
  throw new Error('Unable to initialize zip archive stream');
}
import { uploadService } from '../personal-education/upload.service';
import { whatsappService } from './whatsapp.service';
import { hubApiService } from '../hub/hub.service';
import { telephonyService } from './telephony.service';
import { notifyNewOrAllocatedLead, notifyLeadsBatch } from './crmLeadNotify';
import { telecallerIdForDirectSalesAssign } from './directSalesTelecaller';

let directSalesTelecallerBackfillDone = false;
import { sendFinserveClientOtpEmail } from '../../utils/mailer';
import { effectiveCompanyAdminRoleName, isAdminRole, isItAdminRole, isSuperAdminRole } from '../auth/permissions-map';
import { deriveDayInOut } from '../attendance/dayPunch.rules';
import {
  normalizePhoneWithCountryCode,
  isCountryCodeHeader,
  isDummyOrPlaceholderPhone,
  isNriPhone,
  assertIndianMobileTenDigits,
} from './phone.util';
import {
  clearPortalOtp,
  ensureLoanApplication,
  findLoanByPortalToken,
  getHydratedLeadById,
  getPortalOtp,
  getPortalOtpRateLimit,
  hydrateLeadsWithLoanApplications,
  migrateLoanDataFromCustomFields,
  setPortalOtp,
  setPortalOtpRateLimit,
  stripLoanKeysFromCustomFields,
  syncBankApplications,
  syncTentativeDates,
} from './loanApplication.helpers';

interface TelecallerPresence {
  employeeId: number;
  lastActiveAt: number;
  status: 'ACTIVE' | 'ON_BREAK';
  subOrganization?: string | null;
}

const telecallerPresenceMap = new Map<number, TelecallerPresence>();

const PHONE_FIELD_KEY_RE = /phone|mobile|whatsapp|landline|contact.?no|alternate.?no/i;

/** Mask phone for display: keep last 4 digits, e.g. 9876543210 → ******3210 */
export function maskPhoneNumber(raw?: string | null): string {
  if (raw == null || raw === '') return '';
  const chars = Array.from(String(raw));
  const digitIdxs: number[] = [];
  for (let i = 0; i < chars.length; i++) {
    if (/\d/.test(chars[i])) digitIdxs.push(i);
  }
  if (digitIdxs.length === 0) return String(raw);
  if (digitIdxs.length <= 4) {
    return chars.map((c) => (/\d/.test(c) ? '*' : c)).join('');
  }
  const keep = new Set(digitIdxs.slice(-4));
  return chars.map((c, i) => (/\d/.test(c) && !keep.has(i) ? '*' : c)).join('');
}

function maskPhoneLikeRecord(fields: Record<string, any>): Record<string, any> {
  const out: Record<string, any> = { ...fields };
  for (const [key, value] of Object.entries(out)) {
    if (typeof value !== 'string' || !value) continue;
    if (PHONE_FIELD_KEY_RE.test(key) || (value.replace(/\D/g, '').length >= 8 && /phone|mobile/i.test(key))) {
      out[key] = maskPhoneNumber(value);
    }
  }
  return out;
}

/** Redact phone / phone-like custom fields on a lead payload (API response only). */
export function maskLeadPhones<T extends Record<string, any>>(lead: T): T {
  if (!lead || typeof lead !== 'object') return lead;
  const out: any = { ...lead };
  if (typeof out.phone === 'string') out.phone = maskPhoneNumber(out.phone);
  if (typeof out.channelPartnerPhone === 'string') {
    out.channelPartnerPhone = maskPhoneNumber(out.channelPartnerPhone);
  }
  if (out.customFields && typeof out.customFields === 'object' && !Array.isArray(out.customFields)) {
    out.customFields = maskPhoneLikeRecord({ ...(out.customFields as Record<string, any>) });
  }
  if (out.lead && typeof out.lead === 'object') {
    out.lead = maskLeadPhones(out.lead);
  }
  if (typeof out.leadPhone === 'string') out.leadPhone = maskPhoneNumber(out.leadPhone);
  return out as T;
}

/** Append a timeline event onto lead.customFields (arrived / worked / status / transfers / bin). */
function appendLeadEvent(
  custom: Record<string, any>,
  entry: {
    type: string;
    summary: string;
    by?: string | null;
    fromStatus?: string | null;
    toStatus?: string | null;
    meta?: Record<string, any>;
    at?: string;
  },
): Record<string, any> {
  const at = entry.at || new Date().toISOString();
  const history = Array.isArray(custom.leadEventHistory) ? [...custom.leadEventHistory] : [];
  history.push({
    at,
    type: entry.type,
    summary: entry.summary,
    by: entry.by ?? null,
    fromStatus: entry.fromStatus ?? null,
    toStatus: entry.toStatus ?? null,
    ...(entry.meta ? { meta: entry.meta } : {}),
  });
  const next: Record<string, any> = {
    ...custom,
    leadEventHistory: history.length > 120 ? history.slice(-120) : history,
  };
  if (entry.type === 'ARRIVED' || entry.type === 'CREATED') {
    next.arrivedAt = next.arrivedAt || at;
  }
  if (
    entry.type === 'STATUS_CHANGE' ||
    entry.type === 'WORKED' ||
    entry.type === 'CALL' ||
    entry.type === 'FOLLOW_UP'
  ) {
    if (!next.firstWorkedAt) next.firstWorkedAt = at;
    next.lastWorkedAt = at;
  }
  if (entry.type === 'STATUS_CHANGE' && entry.toStatus) {
    next.lastStatusToggledAt = at;
    next.lastStatusToggledTo = entry.toStatus;
  }
  return next;
}

/** Hide raw webhook / import JSON from non-admin API consumers. */
function stripAdminOnlyLeadCustomFields(custom: Record<string, any>, isAdmin: boolean): Record<string, any> {
  if (isAdmin) return custom;
  const out = { ...custom };
  delete out.webhookRawPayload;
  delete out.rawWebhookJson;
  delete out.webhookPayloadHistory;
  delete out.importRawRows;
  return out;
}

import {
  CreateProjectDto,
  UpdateProjectDto,
  CreateCampaignDto,
  UpdateCampaignDto,
  MergeColumnsDto,
  CreateColumnDto,
  UpdateColumnDto,
  CreateLeadDto,
  UpdateLeadDto,
  ScheduleFollowUpDto,
  UpdateCrmSettingsDto,
  UpdateLeadApplicationDetailsDto,
  UpdateFinservePipelineDto,
  BankApplicationItem,
  FinalBankDetails,
  BankQueryItem,
  DisbursementDetails,
} from './crm.types';
import {
  DEFAULT_KPI_ANALYSIS_CATALOG,
  KpiAnalysisEntry,
} from './kpiAnalysis.defaults';

/** Full CRM lead visibility: real admin roles, IT Admin, or company-admin grant. */
function isCrmLeadAdmin(role?: string | null, companyAdminGranted?: boolean): boolean {
  if (companyAdminGranted === true) return true;
  return isAdminRole(role) || isItAdminRole(role);
}

function hasViewAllLeadsPermission(permissions?: Record<string, string[]> | null): boolean {
  const actions = permissions?.CRM_VIEW_ALL_LEADS ?? [];
  return actions.includes('READ') || actions.includes('WRITE');
}

/** Superadmin, ITADMIN, company-admin grant, or RBAC "Allow seeing all leads". */
function canSeeAllCrmLeads(opts: {
  role?: string | null;
  companyAdminGranted?: boolean;
  permissions?: Record<string, string[]> | null;
  employeeId?: number | null;
}): boolean {
  if (isSuperAdminRole(opts.role)) return true;
  if (isItAdminRole(opts.role)) return true;
  if (opts.employeeId === 1) return true;
  if (opts.companyAdminGranted === true) return true;
  return hasViewAllLeadsPermission(opts.permissions);
}

function leadAllocatedToViewer(
  lead: { telecallerId?: number | null; assignedToId?: number | null; createdById?: string | null },
  employeeId: number | null,
  userId?: string | null,
): boolean {
  if (userId && lead.createdById === userId) return true;
  if (employeeId != null && employeeId > 0) {
    if (lead.telecallerId === employeeId || lead.assignedToId === employeeId) return true;
  }
  return false;
}

function allocatedLeadVisibility(employeeId: number | null, userId?: string | null) {
  const or: any[] = [];
  if (employeeId != null && employeeId > 0) {
    or.push({ telecallerId: employeeId }, { assignedToId: employeeId });
  }
  if (userId) or.push({ createdById: userId });
  return or.length > 0 ? { OR: or } : null;
}

async function userIsHubPartnerAdmin(opts: {
  userId?: string | null;
  employeeId?: number | null;
  email?: string | null;
  employeeCode?: string | null;
  role?: string | null;
  companyAdminGranted?: boolean;
}): Promise<boolean> {
  try {
    const { hubAdminsService } = await import('../hub/hub-admins.service');
    const profiles = await hubAdminsService.getHubAdminProfilesForUser({
      id: opts.userId,
      employeeId: opts.employeeId,
      email: opts.email,
      employeeCode: opts.employeeCode,
      role: opts.role,
      companyAdminGranted: opts.companyAdminGranted === true,
    });
    // System/company admins already get every Hub profile; only treat granted Hub admins as partner admins here.
    if (
      opts.companyAdminGranted === true ||
      isSuperAdminRole(opts.role) ||
      isAdminRole(opts.role) ||
      isItAdminRole(opts.role)
    ) {
      return false;
    }
    return profiles.length > 0;
  } catch {
    return false;
  }
}

function isCpLeadRecord(lead: {
  channelPartnerName?: string | null;
  leadSource?: string | null;
  hubPartnerId?: string | null;
  customFields?: unknown;
}): boolean {
  if (lead.hubPartnerId) return true;
  if (String(lead.channelPartnerName || '').trim()) return true;
  const source = String(lead.leadSource || '').trim().toUpperCase();
  if (source === 'CP' || source === 'CHANNEL_PARTNER' || source === 'CHANNEL PARTNER') return true;
  const cf = lead.customFields && typeof lead.customFields === 'object' ? (lead.customFields as Record<string, unknown>) : {};
  const values = [cf.lead_source_type, cf.leadSource, cf.Source, cf.source, cf.partnerRole].map((v) =>
    String(v || '').trim().toUpperCase(),
  );
  return values.some((v) => v === 'CP' || v === 'CHANNEL PARTNER' || v === 'CHANNEL_PARTNER');
}

function andWhere(where: any, block: any) {
  if (where.AND) where.AND.push(block);
  else if (where.OR) {
    where.AND = [{ OR: where.OR }, block];
    delete where.OR;
  } else {
    where.AND = [block];
  }
}

function mergeKpiAnalysisCatalog(raw: unknown): KpiAnalysisEntry[] {
  let stored: KpiAnalysisEntry[] = [];
  try {
    const parsed = typeof raw === 'string' ? JSON.parse(raw) : raw;
    if (Array.isArray(parsed)) {
      stored = parsed
        .filter((e) => e && typeof e === 'object' && (e as any).key)
        .map((e: any) => ({
          key: String(e.key),
          title: String(e.title ?? e.key),
          definition: String(e.definition ?? ''),
          calculation: String(e.calculation ?? ''),
          action: String(e.action ?? ''),
        }));
    }
  } catch {
    stored = [];
  }
  const byKey = new Map(stored.map((e) => [e.key, e]));
  return DEFAULT_KPI_ANALYSIS_CATALOG.map((def) => {
    const override = byKey.get(def.key);
    if (!override) return { ...def };
    return {
      key: def.key,
      title: override.title?.trim() || def.title,
      definition: override.definition?.trim() || def.definition,
      calculation: override.calculation?.trim() || def.calculation,
      action: override.action?.trim() || def.action,
    };
  });
}

const DEFAULT_PRE_SALES_COLUMNS: Array<{
  columnKey: string;
  label: string;
  dataType: string;
  options?: string[];
  isRequired: boolean;
  isSystem: boolean;
  displayOrder: number;
}> = [
  { columnKey: 'Client_Name', label: 'Client Name', dataType: 'TEXT', isRequired: true, isSystem: true, displayOrder: 1 },
  { columnKey: 'Phone', label: 'Phone Number', dataType: 'PHONE', isRequired: true, isSystem: true, displayOrder: 2 },
  { columnKey: 'Email', label: 'Email Address', dataType: 'EMAIL', isRequired: false, isSystem: false, displayOrder: 3 },
  { columnKey: 'Project_Type', label: 'Requirement / Project', dataType: 'TEXT', isRequired: false, isSystem: false, displayOrder: 4 },
  { columnKey: 'Budget', label: 'Budget', dataType: 'TEXT', isRequired: false, isSystem: false, displayOrder: 5 },
  { columnKey: 'Location', label: 'Location / City', dataType: 'TEXT', isRequired: false, isSystem: false, displayOrder: 6 },
  {
    columnKey: 'Source',
    label: 'Lead Source',
    dataType: 'SELECT',
    options: ['Walk-in', 'Channel Partner', 'Reference', 'Direct Call', 'Website', 'Social Media', 'Meta Ads', 'Google Ads', 'Excel Import', 'Other'],
    isRequired: false,
    isSystem: false,
    displayOrder: 7,
  },
  { columnKey: 'Notes', label: 'Remarks / Notes', dataType: 'TEXT', isRequired: false, isSystem: false, displayOrder: 8 },
];

const DEFAULT_FINSERVE_PRE_SALES_COLUMNS: Array<{
  columnKey: string;
  label: string;
  dataType: string;
  options?: string[];
  isRequired: boolean;
  isSystem: boolean;
  displayOrder: number;
}> = [
  { columnKey: 'Client_Name', label: 'Client Name', dataType: 'TEXT', isRequired: true, isSystem: true, displayOrder: 1 },
  { columnKey: 'Phone', label: 'Phone Number', dataType: 'PHONE', isRequired: true, isSystem: true, displayOrder: 2 },
  { columnKey: 'Email', label: 'Email Address', dataType: 'EMAIL', isRequired: false, isSystem: false, displayOrder: 3 },
  {
    columnKey: 'Loan_Type',
    label: 'Type of Loan',
    dataType: 'SELECT',
    options: ['Home Loan', 'Personal Loan', 'Business Loan', 'Mortgage / LAP', 'Auto Loan', 'Education Loan'],
    isRequired: false,
    isSystem: false,
    displayOrder: 4,
  },
  { columnKey: 'Amount', label: 'Amount', dataType: 'TEXT', isRequired: false, isSystem: false, displayOrder: 5 },
  { columnKey: 'Location', label: 'Location / City', dataType: 'TEXT', isRequired: false, isSystem: false, displayOrder: 6 },
  {
    columnKey: 'Source',
    label: 'Lead Source',
    dataType: 'SELECT',
    options: ['Walk-in', 'Channel Partner', 'Reference', 'Direct Call', 'Website', 'Social Media', 'Meta Ads', 'Google Ads', 'Excel Import', 'Other'],
    isRequired: false,
    isSystem: false,
    displayOrder: 7,
  },
  { columnKey: 'Notes', label: 'Remarks / Notes', dataType: 'TEXT', isRequired: false, isSystem: false, displayOrder: 8 },
];

export const crmService = {
  // ---------------------------------------------------------------------------
  // Key Normalization Helper
  // Rule 1: Always first letter capitalized for each word (e.g. name -> Name, client name -> Client_Name)
  // Rule 2: Spacing stored as underscores (e.g. follow up -> Follow_Up)
  // ---------------------------------------------------------------------------
  normalizeHeaderKey(rawKey: string): string {
    if (!rawKey) return '';
    const parts = String(rawKey)
      .trim()
      .replace(/[\s\-.]+/g, '_')
      .split('_')
      .filter((p) => p.length > 0);

    return parts
      .map((part) => part.charAt(0).toUpperCase() + part.slice(1))
      .join('_');
  },

  // ---------------------------------------------------------------------------
  // Projects Management
  // ---------------------------------------------------------------------------
  async getProjects(scope: string = 'NB_DEVELOPER') {
    return prisma.crmProject.findMany({
      where: { scope },
      orderBy: { createdAt: 'desc' },
      include: {
        campaigns: {
          where: { isActive: true, scope },
          select: {
            id: true,
            name: true,
            code: true,
            adId: true,
            webhookToken: true,
            startDate: true,
            isActive: true,
            _count: { select: { leads: { where: { isDeleted: false, scope } } } },
          },
        },
        _count: {
          select: { campaigns: { where: { isActive: true, scope } } },
        },
      },
    });
  },

  async createProject(dto: CreateProjectDto, scope: string = 'NB_DEVELOPER') {
    const code = (dto.code && dto.code.trim())
      ? dto.code.trim().toUpperCase().replace(/[^A-Z0-9_]/g, '_')
      : dto.name.trim().toUpperCase().replace(/[^A-Z0-9_]/g, '_') + '_' + Date.now().toString().slice(-4);

    return prisma.crmProject.create({
      data: {
        name: dto.name.trim(),
        code,
        scope,
        description: dto.description?.trim() || null,
        location: dto.location?.trim() || null,
        startDate: dto.startDate ? new Date(dto.startDate) : null,
        isActive: true,
      },
    });
  },

  async updateProject(id: string, dto: UpdateProjectDto) {
    return prisma.crmProject.update({
      where: { id },
      data: {
        ...(dto.name && { name: dto.name.trim() }),
        ...(dto.description !== undefined && { description: dto.description?.trim() || null }),
        ...(dto.location !== undefined && { location: dto.location?.trim() || null }),
        ...(dto.startDate !== undefined && { startDate: dto.startDate ? new Date(dto.startDate) : null }),
        ...(dto.isActive !== undefined && { isActive: dto.isActive }),
      },
    });
  },

  async deleteProject(id: string) {
    return prisma.crmProject.delete({
      where: { id },
    });
  },

  // ---------------------------------------------------------------------------
  // Campaigns Management & Webhook Token Generation
  // ---------------------------------------------------------------------------
  async ensureDefaultCampaign(module = 'PRE_SALES', scope: string = 'NB_DEVELOPER') {
    const isFinserve = scope === 'NB_FINSERVE';
    const defaultCode = isFinserve
      ? (module === 'PRE_SALES' ? 'FINSERVE_DEFAULT' : `FINSERVE_DEFAULT_${module}`)
      : (module === 'PRE_SALES' ? 'DEFAULT' : `DEFAULT_${module}`);

    let campaign = await prisma.crmCampaign.findUnique({
      where: { code: defaultCode },
    });

    // Legacy rows may have code DEFAULT but a mismatched / empty module value.
    if (!campaign && defaultCode === 'DEFAULT') {
      campaign = await prisma.crmCampaign.findFirst({
        where: { code: 'DEFAULT' },
      });
    }

    if (!campaign) {
      const webhookToken = crypto.randomBytes(12).toString('hex');
      try {
        campaign = await prisma.crmCampaign.create({
          data: {
            name: isFinserve ? 'NB Capital Primary Campaign' : 'Default Campaign',
            code: defaultCode,
            description: isFinserve
              ? 'Primary NB Capital Campaign'
              : (module === 'PRE_SALES'
                ? 'Primary Pre-Sales Campaign'
                : `Primary ${module} Campaign`),
            webhookToken,
            module,
            scope,
            isActive: true,
          },
        });
      } catch (err: any) {
        // Concurrent ensure / leftover unique code — re-fetch instead of failing the leads list.
        if (err?.code === 'P2002') {
          campaign = await prisma.crmCampaign.findUnique({
            where: { code: defaultCode },
          });
          if (!campaign && defaultCode === 'DEFAULT') {
            campaign = await prisma.crmCampaign.findFirst({
              where: { code: 'DEFAULT' },
            });
          }
          if (!campaign) throw err;
        } else {
          throw err;
        }
      }
    }

    // Ensure default "Visitor Desk Leads" campaign exists in PRE_SALES
    if (module === 'PRE_SALES') {
      const vdCode = isFinserve ? 'FINSERVE_VISITOR_DESK_LEADS' : 'VISITOR_DESK_LEADS';
      let vdCamp = await prisma.crmCampaign.findUnique({ where: { code: vdCode } }).catch(() => null);
      if (!vdCamp) {
        try {
          vdCamp = await prisma.crmCampaign.create({
            data: {
              name: 'Visitor Desk Leads',
              code: vdCode,
              description: 'Leads generated in CRM from Visitor Desk entries',
              webhookToken: crypto.randomBytes(12).toString('hex'),
              module: 'PRE_SALES',
              scope,
              isActive: true,
            },
          });
        } catch (err: any) {
          if (err?.code === 'P2002') {
            vdCamp = await prisma.crmCampaign.findUnique({ where: { code: vdCode } }).catch(() => null);
          }
        }
      }
      if (vdCamp) {
        const existingCols = await prisma.crmColumnConfig.count({
          where: { campaignId: vdCamp.id, scope },
        });
        if (existingCols === 0) {
          const vdCols = [
            { columnKey: 'Client_Name', label: 'Client Name', dataType: 'TEXT', isRequired: true, displayOrder: 1, options: [] as string[] },
            { columnKey: 'Phone', label: 'Phone', dataType: 'PHONE', isRequired: true, displayOrder: 2, options: [] as string[] },
            { columnKey: 'Location', label: 'Location', dataType: 'TEXT', isRequired: false, displayOrder: 3, options: [] as string[] },
            { columnKey: 'Purpose_of_Buying', label: 'Purpose of Buying', dataType: 'SELECT', isRequired: false, displayOrder: 4, options: ['Self Use', 'Investment'] },
            { columnKey: 'Source', label: 'Source', dataType: 'SELECT', isRequired: false, displayOrder: 5, options: ['With CP', 'Walk-in', 'WhatsApp Lead', 'Hoardings', 'Newspaper', 'Meta'] },
            { columnKey: 'CP_Firm_Name', label: 'CP Firm Name', dataType: 'TEXT', isRequired: false, displayOrder: 6, options: [] as string[] },
            { columnKey: 'Configuration', label: 'Configuration', dataType: 'SELECT', isRequired: false, displayOrder: 7, options: ['4BHK', '5BHK', '5BHK Penthouse'] },
            { columnKey: 'Occupation', label: 'Occupation', dataType: 'TEXT', isRequired: false, displayOrder: 8, options: [] as string[] },
            { columnKey: 'Budget_Range', label: 'Budget Range', dataType: 'TEXT', isRequired: false, displayOrder: 9, options: [] as string[] },
            { columnKey: 'Purchase_Timeline', label: 'Purchase Timeline', dataType: 'TEXT', isRequired: false, displayOrder: 10, options: [] as string[] },
            { columnKey: 'Notes', label: 'Notes', dataType: 'TEXT', isRequired: false, displayOrder: 11, options: [] as string[] },
          ];
          for (const col of vdCols) {
            await prisma.crmColumnConfig.create({
              data: {
                scope,
                module: 'PRE_SALES',
                campaignId: vdCamp.id,
                columnKey: col.columnKey,
                label: col.label,
                dataType: col.dataType,
                options: col.options,
                isRequired: col.isRequired,
                isSystem: false,
                isVisibleInTable: true,
                displayOrder: col.displayOrder,
                isActive: true,
              },
            }).catch(() => {});
          }
        }
      }
    }

    if (campaign.scope !== scope) {
      campaign = await prisma.crmCampaign.update({
        where: { id: campaign.id },
        data: { scope },
      });
    }

    if (campaign.module !== module && campaign.code === defaultCode) {
      campaign = await prisma.crmCampaign.update({
        where: { id: campaign.id },
        data: { module },
      });
    }

    if (!campaign.webhookToken) {
      const webhookToken = crypto.randomBytes(12).toString('hex');
      campaign = await prisma.crmCampaign.update({
        where: { id: campaign.id },
        data: { webhookToken },
      });
    }

    // Attach any orphan columns/leads with null campaignId to this default campaign if same scope
    await prisma.crmColumnConfig.updateMany({
      where: { module, campaignId: null, scope },
      data: { campaignId: campaign.id },
    });

    await prisma.crmLead.updateMany({
      where: { campaignId: null, scope },
      data: { campaignId: campaign.id },
    });

    // Check if columns exist for this campaign
    if (module === 'PRE_SALES') {
      const existingColKeys = new Set(
        (
          await prisma.crmColumnConfig.findMany({
            where: { module, campaignId: campaign.id, scope },
            select: { columnKey: true },
          })
        ).map((c) => c.columnKey)
      );

      const defaultCols = isFinserve ? DEFAULT_FINSERVE_PRE_SALES_COLUMNS : DEFAULT_PRE_SALES_COLUMNS;
      for (const col of defaultCols) {
        if (!existingColKeys.has(col.columnKey)) {
          try {
            await prisma.crmColumnConfig.create({
              data: {
                scope,
                module,
                campaignId: campaign.id,
                columnKey: col.columnKey,
                label: col.label,
                dataType: col.dataType,
                options: col.options || [],
                isRequired: col.isRequired,
                isSystem: col.isSystem,
                displayOrder: col.displayOrder,
                isVisibleInTable: true,
                isActive: true,
              },
            });
          } catch (err: any) {
            if (err?.code !== 'P2002') {
              throw err;
            }
          }
        }
      }
    }

    return campaign;
  },

  async getCampaigns(module = 'PRE_SALES', projectId?: string, scope: string = 'NB_DEVELOPER') {
    if (!projectId) {
      await this.ensureDefaultCampaign(module, scope);
    }
    const where: any = { module, isActive: true, scope };
    if (projectId) {
      where.projectId = projectId;
    }

    const campaigns = await prisma.crmCampaign.findMany({
      where,
      include: {
        project: {
          select: { id: true, name: true, code: true },
        },
        _count: {
          select: {
            columns: { where: { isActive: true, scope } },
            leads: { where: { isDeleted: false, scope } },
          },
        },
      },
      orderBy: { createdAt: 'asc' },
    });

    const campaignIds = campaigns.map((c) => c.id);
    const binGroups =
      campaignIds.length > 0
        ? await prisma.crmLead.groupBy({
            by: ['campaignId'],
            where: {
              campaignId: { in: campaignIds },
              isDeleted: true,
              scope,
            },
            _count: { id: true },
          })
        : [];
    const binByCampaign = new Map(
      binGroups
        .filter((g) => g.campaignId != null)
        .map((g) => [g.campaignId as string, g._count.id]),
    );

    return campaigns.map((c) => {
      const activeLeads = c._count.leads;
      const binLeads = binByCampaign.get(c.id) || 0;
      return {
        id: c.id,
        projectId: c.projectId,
        projectName: c.project?.name || null,
        name: c.name,
        code: c.code,
        adId: c.adId,
        platform: (c as any).platform || 'WEBHOOK',
        webhookToken: c.webhookToken,
        description: c.description,
        startDate: c.startDate,
        module: c.module,
        assignedTelecallerIds: (c as any).assignedTelecallerIds || [],
        nriTelecallerIds: (c as any).nriTelecallerIds || [],
        assignmentMode: (c as any).assignmentMode || 'ROUND_ROBIN',
        isActive: c.isActive,
        columnsCount: c._count.columns,
        // Active pipeline (matches Pre-Sales list). totalLeadsCount does not shrink on bin.
        leadsCount: activeLeads,
        activeLeadsCount: activeLeads,
        binLeadsCount: binLeads,
        totalLeadsCount: activeLeads + binLeads,
        createdAt: c.createdAt,
        updatedAt: c.updatedAt,
      };
    });
  },

  _normalizeCampaignPlatform(raw?: string | null): 'META' | 'GOOGLE' | 'WEBHOOK' {
    const p = String(raw || '').trim().toUpperCase();
    if (p === 'META' || p === 'FACEBOOK' || p === 'FB') return 'META';
    if (p === 'GOOGLE' || p === 'GOOGLE_ADS' || p === 'ADS') return 'GOOGLE';
    return 'WEBHOOK';
  },

  _inferCampaignPlatformFromAdId(adId?: string | null): 'META' | 'GOOGLE' | 'WEBHOOK' | null {
    const id = String(adId || '').trim().toUpperCase();
    if (!id) return null;
    if (id.startsWith('AW-') || id.startsWith('G-') || id.startsWith('GTM-') || id.startsWith('GT-')) {
      return 'GOOGLE';
    }
    return null;
  },

  async createCampaign(dto: CreateCampaignDto, scope: string = 'NB_DEVELOPER') {
    const module = dto.module || 'PRE_SALES';
    await this.ensureDefaultCampaign(module, scope);

    const generatedCode = (dto.code && dto.code.trim())
      ? dto.code.trim().toUpperCase().replace(/[^A-Z0-9_]/g, '_')
      : dto.name.trim().toUpperCase().replace(/[^A-Z0-9_]/g, '_') + '_' + Date.now().toString().slice(-4);

    const webhookToken = crypto.randomBytes(12).toString('hex');
    const platform = this._normalizeCampaignPlatform(
      dto.platform || this._inferCampaignPlatformFromAdId(dto.adId) || 'WEBHOOK',
    );

    const created = await prisma.crmCampaign.create({
      data: {
        projectId: dto.projectId || null,
        name: dto.name.trim(),
        code: generatedCode,
        adId: dto.adId?.trim() || null,
        platform,
        webhookToken,
        description: dto.description?.trim() || null,
        startDate: dto.startDate ? new Date(dto.startDate) : null,
        module,
        scope,
        assignedTelecallerIds: (dto.assignedTelecallerIds || []).map(Number).filter((n) => !isNaN(n) && n > 0),
        nriTelecallerIds: (dto.nriTelecallerIds || []).map(Number).filter((n) => !isNaN(n) && n > 0),
        assignmentMode: dto.assignmentMode || 'ROUND_ROBIN',
        isActive: true,
      },
      include: {
        project: { select: { id: true, name: true } },
      },
    });

    // Keep campaigns bifurcated: only clone headers when explicitly requested.
    // Otherwise start empty — Excel/webhook/manual headers are owned per campaign.
    if (dto.copyFromCampaignId) {
      const sourceColumns = await prisma.crmColumnConfig.findMany({
        where: { campaignId: dto.copyFromCampaignId, isActive: true, scope },
        orderBy: { displayOrder: 'asc' },
      });
      for (const col of sourceColumns) {
        await prisma.crmColumnConfig.create({
          data: {
            scope,
            module,
            campaignId: created.id,
            columnKey: col.columnKey,
            label: col.label,
            dataType: col.dataType,
            options: col.options,
            isRequired: col.isRequired,
            isSystem: col.isSystem,
            isVisibleInTable: col.isVisibleInTable,
            displayOrder: col.displayOrder,
            isActive: true,
          },
        });
      }
    }
    // Note: do NOT seed DEFAULT_PRE_SALES_COLUMNS here — that made every campaign identical.

    return created;
  },

  async updateCampaign(id: string, dto: UpdateCampaignDto) {
    const platformUpdate =
      dto.platform !== undefined
        ? this._normalizeCampaignPlatform(dto.platform)
        : dto.adId !== undefined
          ? this._inferCampaignPlatformFromAdId(dto.adId) || undefined
          : undefined;

    return prisma.crmCampaign.update({
      where: { id },
      data: {
        ...(dto.name && { name: dto.name.trim() }),
        ...(dto.adId !== undefined && { adId: dto.adId?.trim() || null }),
        ...(platformUpdate !== undefined && { platform: platformUpdate }),
        ...(dto.projectId !== undefined && { projectId: dto.projectId }),
        ...(dto.description !== undefined && { description: dto.description?.trim() || null }),
        ...(dto.startDate !== undefined && { startDate: dto.startDate ? new Date(dto.startDate) : null }),
        ...(dto.isActive !== undefined && { isActive: dto.isActive }),
        ...(dto.assignedTelecallerIds !== undefined && {
          assignedTelecallerIds: (dto.assignedTelecallerIds || []).map(Number).filter((n) => !isNaN(n) && n > 0),
        }),
        ...(dto.nriTelecallerIds !== undefined && {
          nriTelecallerIds: (dto.nriTelecallerIds || []).map(Number).filter((n) => !isNaN(n) && n > 0),
        }),
        ...(dto.assignmentMode !== undefined && { assignmentMode: dto.assignmentMode }),
      },
      include: {
        project: { select: { id: true, name: true } },
      },
    });
  },

  async deleteCampaign(id: string) {
    const existing = await prisma.crmCampaign.findUnique({ where: { id } });
    if (!existing) throw new Error('Campaign not found');
    if (existing.code === 'DEFAULT') {
      throw new Error('Default campaign cannot be deleted');
    }
    await prisma.crmLead.updateMany({
      where: { campaignId: id },
      data: { campaignId: null },
    });
    await prisma.crmCampaign.delete({ where: { id } });
    return { deleted: true, id };
  },

  /**
   * Fire a sample Meta / Google / Website payload at this campaign's webhook
   * so ops can verify Ad ID + webhook wiring before sharing with the ads person.
   */
  async testCampaignWebhook(campaignId: string) {
    const campaign = await prisma.crmCampaign.findUnique({
      where: { id: campaignId },
      select: {
        id: true,
        name: true,
        adId: true,
        platform: true,
        webhookToken: true,
        isActive: true,
      },
    });
    if (!campaign) throw new Error('Campaign not found');
    if (!campaign.isActive) throw new Error('Campaign is inactive');
    if (!campaign.webhookToken) throw new Error('Campaign has no webhook token yet');

    const platform = this._normalizeCampaignPlatform(
      (campaign as any).platform || this._inferCampaignPlatformFromAdId(campaign.adId),
    );
    const stamp = Date.now().toString().slice(-8);
    const testPhone = `9${stamp.padStart(9, '0')}`.slice(0, 10);
    const adId = (campaign.adId || '').trim() || `TEST_AD_${stamp}`;
    // Prefer crm-public (VPN-exempt). /api/crm/.../webhook also works (mounted before auth).
    const webhookUrl = `https://crm.nbsince1946.com/api/crm-public/campaigns/${campaign.webhookToken}/webhook`;

    let requestPayload: Record<string, any>;
    if (platform === 'META') {
      requestPayload = {
        id: `test_leadgen_${stamp}`,
        created_time: new Date().toISOString(),
        ad_id: adId,
        form_id: `test_form_${stamp}`,
        source: 'META',
        is_test_ping: true,
        field_data: [
          { name: 'full_name', values: [`TEST PING Meta ${stamp}`] },
          { name: 'phone_number', values: [testPhone] },
          { name: 'email', values: [`test.ping.${stamp}@nbsince1946.com`] },
          { name: 'ad_id', values: [adId] },
        ],
      };
    } else if (platform === 'GOOGLE') {
      requestPayload = {
        name: `TEST PING Google ${stamp}`,
        phone: testPhone,
        email: `test.ping.${stamp}@nbsince1946.com`,
        gclid: `test_gclid_${stamp}`,
        google_key: adId,
        ad_id: adId,
        source: 'GOOGLE',
        is_test_ping: true,
      };
    } else {
      requestPayload = {
        name: `TEST PING Webhook ${stamp}`,
        phone: testPhone,
        email: `test.ping.${stamp}@nbsince1946.com`,
        ad_id: adId,
        source: 'WEBHOOK',
        is_test_ping: true,
      };
    }

    const started = Date.now();
    let response: any;
    let okFlag = false;
    let errorMessage: string | null = null;
    try {
      response = await this.handleCampaignWebhook(campaign.webhookToken, requestPayload);
      okFlag = response?.status === 'success';
    } catch (err: any) {
      errorMessage = err?.message || 'Webhook test failed';
      response = { status: 'error', message: errorMessage };
      okFlag = false;
    }

    return {
      success: okFlag,
      platform,
      adId,
      campaignId: campaign.id,
      campaignName: campaign.name,
      webhookUrl,
      webhookToken: campaign.webhookToken,
      requestPayload,
      response,
      error: errorMessage,
      elapsedMs: Date.now() - started,
      testedAt: new Date().toISOString(),
    };
  },

  // ---------------------------------------------------------------------------
  // Inbound Campaign Webhook Ingestion
  // ---------------------------------------------------------------------------
  async handleCampaignWebhook(token: string, payload: any) {
    const campaign = await prisma.crmCampaign.findFirst({
      where: {
        OR: [
          { webhookToken: token },
          { id: token },
        ],
      },
      include: { project: true },
    });
    if (!campaign) {
      throw new Error(`Invalid campaign webhook token: ${token}`);
    }

    if (!payload || typeof payload !== 'object') {
      throw new Error('Invalid JSON payload');
    }

    let sourceData: Record<string, any> = { ...payload };

    // Support Meta Graph API field_data array format (from n8n / Graph API)
    if (Array.isArray(payload.field_data)) {
      for (const item of payload.field_data) {
        if (item && item.name && Array.isArray(item.values) && item.values.length > 0) {
          sourceData[item.name] = item.values[0];
        }
      }
    }

    // Support Meta Webhook raw entry format
    if (Array.isArray(payload.entry) && payload.entry.length > 0) {
      const entry = payload.entry[0];
      if (Array.isArray(entry.changes) && entry.changes.length > 0) {
        const val = entry.changes[0].value;
        if (val && typeof val === 'object') {
          sourceData = { ...sourceData, ...val };
        }
      }
    }

    // Preserve Meta IDs explicitly if present
    if (payload.id && !sourceData.leadgen_id) {
      sourceData.leadgen_id = payload.id;
    }

    // Normalize all keys in payload
    const normalizedPayload: Record<string, any> = {};
    for (const [rawK, rawV] of Object.entries(sourceData)) {
      if (rawK === 'field_data' || rawK === 'entry') continue;
      const normKey = this.normalizeHeaderKey(rawK);
      if (normKey) {
        normalizedPayload[normKey] = rawV;
      }
    }

    // Auto-discover and register any new headers in crm_column_configs for this campaign
    const existingColumns = await prisma.crmColumnConfig.findMany({
      where: {
        campaignId: campaign.id,
        module: campaign.module,
        scope: campaign.scope || 'NB_DEVELOPER',
      },
    });
    const existingKeys = new Set(existingColumns.map((c) => c.columnKey));

    let displayOrder = existingColumns.length;
    for (const key of Object.keys(normalizedPayload)) {
      if (!existingKeys.has(key)) {
        const label = key.replace(/_/g, ' ');
        await prisma.crmColumnConfig.create({
          data: {
            scope: campaign.scope || 'NB_DEVELOPER',
            campaignId: campaign.id,
            module: campaign.module,
            columnKey: key,
            label,
            dataType:
              key.toLowerCase().includes('phone') || key.toLowerCase().includes('mobile')
                ? 'PHONE'
                : key.toLowerCase().includes('email')
                ? 'EMAIL'
                : key.toLowerCase().includes('date')
                ? 'DATE'
                : 'TEXT',
            isVisibleInTable: true,
            isActive: true,
            displayOrder: ++displayOrder,
          },
        });
        existingKeys.add(key);
      }
    }

    // Extract phone & name
    const rawPhone = String(
      normalizedPayload['Phone'] ||
      normalizedPayload['Mobile'] ||
      normalizedPayload['Phone_Number'] ||
      normalizedPayload['Mobile_Number'] ||
      normalizedPayload['Contact'] ||
      normalizedPayload['Contact_Number'] ||
      normalizedPayload['Customer_No'] ||
      ''
    ).replace(/[^0-9]/g, '');

    const name = String(
      normalizedPayload['Name'] ||
      normalizedPayload['Full_Name'] ||
      normalizedPayload['Client_Name'] ||
      normalizedPayload['Customer_Name'] ||
      (rawPhone ? `Lead (${rawPhone})` : 'New Inbound Lead')
    ).trim();

    const campaignScope = campaign.scope || 'NB_DEVELOPER';

    const rawCountryCode =
      normalizedPayload['Country_Code'] ||
      normalizedPayload['country_code'] ||
      normalizedPayload['countryCode'] ||
      normalizedPayload['ISD'] ||
      normalizedPayload['isd'] ||
      '';
    const norm = normalizePhoneWithCountryCode(rawPhone, rawCountryCode);
    const isNriInbound = isNriPhone(rawPhone, rawCountryCode);

    // Campaign assignee routing (any role — not telecaller-only):
    // 1 person  → all leads to them, never Waiting List
    // 2+ people → round-robin / least-loaded among them (capacity + punch); else WL
    // 0 people  → global telecaller waiting-list pool
    // If lead is NRI and campaign has nriTelecallerIds configured, route to nriTelecallerIds instead.
    let webhookAssignedTelecallerId: number | null = null;
    const baseCampaignAssignedIds = Array.isArray((campaign as any).assignedTelecallerIds)
      ? (campaign as any).assignedTelecallerIds.map(Number).filter((n: number) => !isNaN(n) && n > 0)
      : [];
    const nriCampaignAssignedIds = Array.isArray((campaign as any).nriTelecallerIds)
      ? (campaign as any).nriTelecallerIds.map(Number).filter((n: number) => !isNaN(n) && n > 0)
      : [];
    const campaignAssignedIds =
      isNriInbound && nriCampaignAssignedIds.length > 0
        ? nriCampaignAssignedIds
        : baseCampaignAssignedIds;
    const isSingleCampaignAssignee = campaignAssignedIds.length === 1;
    const isMultiCampaignAssignees = campaignAssignedIds.length > 1;
    // Sticky / no-WL only when exactly one person owns the campaign
    const isCampaignDedicatedAllocation = isSingleCampaignAssignee;

    if (isSingleCampaignAssignee) {
      const active = await this.resolveActiveAssigneeIds(campaignAssignedIds);
      webhookAssignedTelecallerId = active[0] || campaignAssignedIds[0];
    } else if (isMultiCampaignAssignees) {
      const activeAssignees = await this.resolveActiveAssigneeIds(campaignAssignedIds);
      const punched: number[] = [];
      for (const id of activeAssignees) {
        if (await this.isPunchedInToday(id)) punched.push(id);
      }
      const pool = punched.length > 0 ? punched : [];
      // Only assign now if someone in the campaign pool is punched-in with free capacity;
      // otherwise leave on Waiting List for later campaign-scoped dispatch.
      if (pool.length > 0) {
        const settings = await this.getSettings(campaignScope);
        const withCapacity: number[] = [];
        for (const id of pool) {
          const cap = await this.getTelecallerCapacity(id, campaignScope, settings);
          if (cap.availableCapacity > 0) withCapacity.push(id);
        }
        const rrPool = withCapacity.length > 0 ? withCapacity : pool;
        if (rrPool.length > 0) {
          const counts = await prisma.crmLead.groupBy({
            by: ['telecallerId'],
            where: {
              campaignId: campaign.id,
              telecallerId: { in: rrPool },
              isDeleted: false,
            },
            _count: { id: true },
          });
          const countMap = new Map<number, number>();
          for (const c of counts) {
            if (c.telecallerId) countMap.set(c.telecallerId, c._count.id);
          }
          let minCount = Infinity;
          let selectedId = rrPool[0];
          for (const id of rrPool) {
            const count = countMap.get(id) || 0;
            if (count < minCount) {
              minCount = count;
              selectedId = id;
            }
          }
          webhookAssignedTelecallerId = selectedId;
        }
      }
    }

    const campaignPlatform = this._normalizeCampaignPlatform(
      (campaign as any).platform || this._inferCampaignPlatformFromAdId((campaign as any).adId),
    );
    const payloadSource = String(
      payload.source || payload.leadSource || payload.platform || sourceData.source || '',
    ).toUpperCase();
    const isMetaWebhook =
      campaignPlatform === 'META' ||
      Boolean(
        payload.leadgen_id ||
          payload.field_data ||
          payload.entry ||
          sourceData.leadgen_id ||
          payloadSource.includes('META') ||
          payloadSource.includes('FACEBOOK') ||
          payloadSource.includes('FB'),
      );
    const isGoogleWebhook =
      !isMetaWebhook &&
      (campaignPlatform === 'GOOGLE' ||
        payloadSource.includes('GOOGLE') ||
        Boolean(payload.gclid || payload.google_key || sourceData.gclid || sourceData.google_key));
    const inboundSourceLabel = isMetaWebhook
      ? 'Meta Ads'
      : isGoogleWebhook
        ? 'Google Ads'
        : 'Webhook Integration';
    const inboundLeadSource = isMetaWebhook ? 'META' : isGoogleWebhook ? 'GOOGLE' : 'WEBHOOK';

    // Smart Deduplication for incoming Webhook / Meta / Google Ads with Country Code awareness:
    // If an active lead with the same canonical phone already exists in this scope,
    // do NOT create a duplicate lead row! Instead, append the new inquiry into the existing lead's
    // activity history and notify/log follow-up for the telecaller.
    let existingLead: any = null;

    if (norm.isStandard && norm.nationalNumber.length >= 7) {
      const candidates = await prisma.crmLead.findMany({
        where: {
          scope: campaignScope,
          isDeleted: false,
          phone: { contains: norm.nationalNumber },
        },
        include: {
          campaign: { select: { id: true, name: true, project: { select: { name: true } } } },
          telecaller: { include: { generalInfo: true } },
          assignedTo: { include: { generalInfo: true } },
        },
        orderBy: { createdAt: 'desc' },
        take: 10,
      });
      existingLead =
        candidates.find((cand) => {
          const candCf = (cand.customFields as Record<string, any>) || {};
          const candNorm = normalizePhoneWithCountryCode(cand.phone, candCf.countryCode || candCf.isd);
          return candNorm.dedupeKey === norm.dedupeKey;
        }) || null;

      if (existingLead) {
        const existingCustom = (existingLead.customFields && typeof existingLead.customFields === 'object')
          ? (existingLead.customFields as Record<string, any>)
          : {};

        const reInquiryAt = new Date().toISOString();
        const reInquiries = Array.isArray(existingCustom.reInquiries) ? [...existingCustom.reInquiries] : [];
        reInquiries.push({
          timestamp: reInquiryAt,
          source: inboundSourceLabel,
          campaignName: campaign.name,
          campaignId: campaign.id,
          payload: normalizedPayload,
        });
        const webhookPayloadHistory = Array.isArray(existingCustom.webhookPayloadHistory)
          ? [...existingCustom.webhookPayloadHistory]
          : [];
        webhookPayloadHistory.push({ at: reInquiryAt, source: inboundSourceLabel, payload });

        // Merge newly arriving payload values into existing customFields
        let mergedCustom: Record<string, any> = {
          ...existingCustom,
          ...normalizedPayload,
          reInquiries,
          lastReInquiryAt: reInquiryAt,
          reInquiryCount: reInquiries.length + 1,
          webhookRawPayload: payload,
          webhookPayloadHistory:
            webhookPayloadHistory.length > 30
              ? webhookPayloadHistory.slice(-30)
              : webhookPayloadHistory,
        };
        mergedCustom = appendLeadEvent(mergedCustom, {
          type: 'ARRIVED',
          summary: `Re-inquiry via ${inboundSourceLabel} on "${campaign.name}"`,
          by: 'WEBHOOK',
          at: reInquiryAt,
          meta: { campaignId: campaign.id, campaignName: campaign.name },
        });

        const updatedLead = await prisma.crmLead.update({
          where: { id: existingLead.id },
          data: {
            customFields: mergedCustom,
            updatedAt: new Date(),
          },
          include: {
            campaign: { select: { id: true, name: true, project: { select: { name: true } } } },
            telecaller: { include: { generalInfo: true } },
            assignedTo: { include: { generalInfo: true } },
          },
        });

        // Log follow-up notice so telecaller/sales agent is aware of the re-inquiry
        const summaryFields = Object.entries(normalizedPayload)
          .filter(([k]) => !['phone', 'name', 'mobile', 'Phone', 'Name', 'Mobile'].includes(k))
          .map(([k, v]) => `${k}: ${v}`)
          .slice(0, 5)
          .join(', ');

        await prisma.crmFollowUp.create({
          data: {
            leadId: existingLead.id,
            scheduledDate: new Date(),
            scheduledTime: `${String(new Date().getHours()).padStart(2, '0')}:${String(new Date().getMinutes()).padStart(2, '0')}`,
            status: 'PENDING',
            remarks: `Customer re-inquired via ${inboundSourceLabel} on "${campaign.name}". Details: ${summaryFields || 'Re-submitted inquiry'}`,
            assignedToId: existingLead.assignedToId || null,
          },
        });

        // WhatsApp Automation on re-inquiry
        whatsappService
          .triggerEvent('LEAD_CREATED', updatedLead, {
            projectName: campaign.project?.name || (campaign.scope === 'NB_FINSERVE' ? 'NB Capital' : 'Legacy Tower'),
          })
          .catch((err) => console.error('[CRM WhatsApp Hook Error - Re-inquiry]:', err));

        void notifyNewOrAllocatedLead({
          leadId: existingLead.id,
          leadName: existingLead.name || name,
          phone: existingLead.phone || rawPhone,
          telecallerEmployeeId: existingLead.telecallerId,
          scope: campaignScope,
          campaignName: campaign.name,
          reason: 're_inquiry',
        });

        return {
          status: 'success',
          message: `Re-inquiry logged for existing lead (${existingLead.name || norm.nationalNumber || rawPhone})`,
          leadId: existingLead.id,
          campaignId: campaign.id,
          campaignName: campaign.name,
          projectName: campaign.project?.name || null,
          deduplicated: true,
          reInquiryCount: reInquiries.length,
          headersDiscovered: Object.keys(normalizedPayload),
        };
      }
    }

    const arrivedAt = new Date().toISOString();
    let webhookCustom: Record<string, any> = {
      ...normalizedPayload,
      leadSourceType: inboundSourceLabel,
      campaignPlatform,
      campaignTagId: (campaign as any).adId || null,
      arrivedAt,
      webhookRawPayload: payload,
      webhookPayloadHistory: [{ at: arrivedAt, source: inboundSourceLabel, payload }],
      ...(webhookAssignedTelecallerId
        ? {
            allocatedAt: arrivedAt,
            assignedAt: arrivedAt,
            ...(isCampaignDedicatedAllocation
              ? {
                  skipUntouchedRecovery: true,
                  manualAllocation: true,
                  adminAllocated: true,
                  campaignDedicatedAllocation: true,
                  dedicatedTelecallerId: webhookAssignedTelecallerId,
                }
              : {}),
          }
        : {}),
    };
    webhookCustom = appendLeadEvent(webhookCustom, {
      type: 'ARRIVED',
      summary: `Lead received via ${inboundSourceLabel} (${campaign.name})`,
      by: 'WEBHOOK',
      at: arrivedAt,
      meta: { campaignId: campaign.id, campaignName: campaign.name, leadSource: inboundLeadSource },
    });
    if (webhookAssignedTelecallerId) {
      webhookCustom = appendLeadEvent(webhookCustom, {
        type: 'ALLOCATED',
        summary: isCampaignDedicatedAllocation
          ? `Dedicated campaign allocation to telecaller #${webhookAssignedTelecallerId}`
          : `Auto-allocated to telecaller #${webhookAssignedTelecallerId}`,
        by: 'WEBHOOK',
        at: arrivedAt,
      });
    }

    if (isMultiCampaignAssignees && webhookAssignedTelecallerId) {
      (webhookCustom as any).autoAllocated = true;
    }

    const lead = await prisma.crmLead.create({
      data: {
        scope: campaignScope,
        campaignId: campaign.id,
        phone: rawPhone || '0000000000',
        name,
        status: CrmLeadStatus.NOT_STARTED,
        customFields: webhookCustom,
        telecallerId: webhookAssignedTelecallerId,
        assignedToId: null,
        leadSource: inboundLeadSource,
      },
    });

    // If no campaign-specific telecaller was configured, use waiting queue / global auto-dispatch
    if (!webhookAssignedTelecallerId) {
      await this.dispatchWaitingQueue(campaignScope);
    }

    // WhatsApp Automation: Auto-welcome message with brochure on new webhook lead
    whatsappService
      .triggerEvent('LEAD_CREATED', lead, {
        projectName: campaign.project?.name || (campaign.scope === 'NB_FINSERVE' ? 'NB Capital' : 'Legacy Tower'),
      })
      .catch((err) => console.error('[CRM WhatsApp Hook Error - Webhook]:', err));

    // Staff notify: allocated telecaller (if any) + admins.
    // When unallocated, dispatchWaitingQueue will also notify once it assigns.
    void notifyNewOrAllocatedLead({
      leadId: lead.id,
      leadName: lead.name,
      phone: lead.phone,
      telecallerEmployeeId: webhookAssignedTelecallerId,
      scope: campaignScope,
      campaignName: campaign.name,
      reason: 'webhook',
    });

    return {
      status: 'success',
      message: 'Lead received and registered under campaign',
      leadId: lead.id,
      campaignId: campaign.id,
      campaignName: campaign.name,
      projectName: campaign.project?.name || null,
      headersDiscovered: Object.keys(normalizedPayload),
    };
  },

  // ---------------------------------------------------------------------------
  // Column Visibility Toggle & Merging
  // ---------------------------------------------------------------------------
  async toggleColumnVisibility(id: string, isVisibleInTable: boolean) {
    return prisma.crmColumnConfig.update({
      where: { id },
      data: { isVisibleInTable },
    });
  },

  async mergeColumns(dto: MergeColumnsDto) {
    const module = dto.module || 'PRE_SALES';
    const defaultCamp = await this.ensureDefaultCampaign(module);
    const campaignId = dto.campaignId || defaultCamp.id;

    const sourceKey = this.normalizeHeaderKey(dto.sourceKey);
    const targetKey = this.normalizeHeaderKey(dto.targetKey);

    if (sourceKey === targetKey) {
      throw new Error('Source and target columns cannot be the same');
    }

    // Find all leads for this campaign/module
    const leads = await prisma.crmLead.findMany({
      where: { campaignId },
    });

    let updatedCount = 0;
    for (const lead of leads) {
      const custom = (lead.customFields && typeof lead.customFields === 'object')
        ? { ...(lead.customFields as Record<string, any>) }
        : {};

      if (custom[sourceKey] !== undefined) {
        // If target key is empty, copy source value
        if (custom[targetKey] === undefined || custom[targetKey] === null || custom[targetKey] === '') {
          custom[targetKey] = custom[sourceKey];
        }
        delete custom[sourceKey];
        await prisma.crmLead.update({
          where: { id: lead.id },
          data: { customFields: custom },
        });
        updatedCount++;
      }
    }

    // Delete or mark source column config as merged
    await prisma.crmColumnConfig.deleteMany({
      where: {
        campaignId,
        module,
        columnKey: sourceKey,
      },
    });

    // Update target label if requested
    if (dto.targetLabel && dto.targetLabel.trim()) {
      await prisma.crmColumnConfig.updateMany({
        where: {
          campaignId,
          module,
          columnKey: targetKey,
        },
        data: {
          label: dto.targetLabel.trim(),
        },
      });
    }

    return {
      status: 'success',
      message: `Merged column "${sourceKey}" into "${targetKey}" across ${updatedCount} leads`,
      sourceKey,
      targetKey,
      updatedLeadsCount: updatedCount,
    };
  },

  // ---------------------------------------------------------------------------
  // Column Configuration (Campaign-Scoped)
  // ---------------------------------------------------------------------------
  async ensureDefaultColumns(module = 'PRE_SALES', scope: string = 'NB_DEVELOPER') {
    await this.ensureDefaultCampaign(module, scope);
  },

  async getColumns(module = 'PRE_SALES', campaignId?: string, scope: string = 'NB_DEVELOPER') {
    const isFinserve = scope === 'NB_FINSERVE';
    const defaultCamp = await this.ensureDefaultCampaign(module, scope);
    const targetCampaignId = campaignId || defaultCamp.id;

    // For Finserve Pre-Sales, dynamically migrate and sync Type of Loan and Amount
    if (isFinserve && module === 'PRE_SALES') {
      const settings = await this.getSettings('NB_FINSERVE');
      let loanTypeOptions = ['Home Loan', 'Personal Loan', 'Business Loan', 'Mortgage / LAP', 'Auto Loan', 'Education Loan'];
      try {
        if (settings.loan_types) {
          const parsed = typeof settings.loan_types === 'string' ? JSON.parse(settings.loan_types) : settings.loan_types;
          if (Array.isArray(parsed) && parsed.length > 0) loanTypeOptions = parsed;
        }
      } catch (_) {}

      // Safely migrate and deduplicate Project_Type and Budget columns without unique constraint collisions
      try {
        const existingCols = await prisma.crmColumnConfig.findMany({
          where: {
            scope: 'NB_FINSERVE',
            module: 'PRE_SALES',
            campaignId: targetCampaignId,
          },
        });

        const hasLoanType = existingCols.some((c) => c.columnKey === 'Loan_Type');
        const hasAmount = existingCols.some((c) => c.columnKey === 'Amount');

        for (const col of existingCols) {
          const isProjectCol = col.columnKey === 'Project_Type' || col.label.includes('Requirement') || col.label.includes('Project');
          if (isProjectCol) {
            if (!hasLoanType) {
              await prisma.crmColumnConfig.update({
                where: { id: col.id },
                data: { columnKey: 'Loan_Type', label: 'Type of Loan', dataType: 'SELECT', options: loanTypeOptions },
              });
            } else if (col.columnKey !== 'Loan_Type') {
              await prisma.crmColumnConfig.delete({ where: { id: col.id } });
            }
          } else if (col.columnKey === 'Loan_Type') {
            await prisma.crmColumnConfig.update({
              where: { id: col.id },
              data: { label: 'Type of Loan', dataType: 'SELECT', options: loanTypeOptions },
            });
          }

          const isBudgetCol = col.columnKey === 'Budget' || col.label === 'Budget';
          if (isBudgetCol) {
            if (!hasAmount) {
              await prisma.crmColumnConfig.update({
                where: { id: col.id },
                data: { columnKey: 'Amount', label: 'Amount' },
              });
            } else if (col.columnKey !== 'Amount') {
              await prisma.crmColumnConfig.delete({ where: { id: col.id } });
            }
          }
        }
      } catch (err: any) {
        console.warn('[CRM Finserve Column Sync Warning]:', err?.message || err);
      }
    }

    // Only the DEFAULT campaign auto-seeds shared Manual columns.
    // Other campaigns stay empty until Excel/webhook/manual headers are added — keeps them bifurcated.
    const count = await prisma.crmColumnConfig.count({
      where: { module, campaignId: targetCampaignId, isActive: true, scope },
    });

    const targetCamp = await prisma.crmCampaign.findUnique({
      where: { id: targetCampaignId },
      select: { code: true },
    });
    const isDefaultCampaign = !targetCamp || targetCamp.code === 'DEFAULT';
    const defaultCols = isFinserve ? DEFAULT_FINSERVE_PRE_SALES_COLUMNS : DEFAULT_PRE_SALES_COLUMNS;

    if (count === 0 && module === 'PRE_SALES' && isDefaultCampaign) {
      for (const col of defaultCols) {
        try {
          await prisma.crmColumnConfig.create({
            data: {
              scope,
              module,
              campaignId: targetCampaignId,
              columnKey: col.columnKey,
              label: col.label,
              dataType: col.dataType,
              options: col.options || [],
              isRequired: col.isRequired,
              isSystem: col.isSystem,
              displayOrder: col.displayOrder,
              isActive: true,
            },
          });
        } catch (err: any) {
          if (err?.code !== 'P2002') {
            throw err;
          }
        }
      }
    }

    return prisma.crmColumnConfig.findMany({
      where: { module, campaignId: targetCampaignId, isActive: true, scope },
      orderBy: { displayOrder: 'asc' },
    });
  },

  async createColumn(dto: CreateColumnDto, scope: string = 'NB_DEVELOPER') {
    const module = dto.module || 'PRE_SALES';
    const defaultCamp = await this.ensureDefaultCampaign(module, scope);
    const campaignId = dto.campaignId || defaultCamp.id;

    const key = dto.columnKey
      .trim()
      .toLowerCase()
      .replace(/[^a-z0-9_]/g, '_');

    // Determine max order
    const last = await prisma.crmColumnConfig.findFirst({
      where: { module, campaignId, scope },
      orderBy: { displayOrder: 'desc' },
    });
    const nextOrder = dto.displayOrder ?? (last ? last.displayOrder + 1 : 1);

    return prisma.crmColumnConfig.upsert({
      where: {
        module_campaignId_columnKey_scope: {
          module,
          campaignId,
          columnKey: key,
          scope,
        },
      },
      update: {
        label: dto.label,
        dataType: dto.dataType || 'TEXT',
        options: dto.options || [],
        isRequired: dto.isRequired ?? false,
        isActive: true,
        displayOrder: nextOrder,
      },
      create: {
        scope,
        module,
        campaignId,
        columnKey: key,
        label: dto.label,
        dataType: dto.dataType || 'TEXT',
        options: dto.options || [],
        isRequired: dto.isRequired ?? false,
        isSystem: dto.isSystem ?? false,
        displayOrder: nextOrder,
        isActive: true,
      },
    });
  },

  async updateColumn(id: string, dto: UpdateColumnDto) {
    return prisma.crmColumnConfig.update({
      where: { id },
      data: {
        ...(dto.label !== undefined && { label: dto.label }),
        ...(dto.dataType !== undefined && { dataType: dto.dataType }),
        ...(dto.options !== undefined && { options: dto.options }),
        ...(dto.isRequired !== undefined && { isRequired: dto.isRequired }),
        ...(dto.displayOrder !== undefined && { displayOrder: dto.displayOrder }),
        ...(dto.isActive !== undefined && { isActive: dto.isActive }),
      },
    });
  },

  async deleteColumn(id: string) {
    const col = await prisma.crmColumnConfig.findUnique({ where: { id } });
    if (!col) throw new Error('Column not found');
    if (col.isSystem) {
      throw new Error('System columns cannot be deleted');
    }
    return prisma.crmColumnConfig.delete({ where: { id } });
  },

  // ---------------------------------------------------------------------------
  // Leads Management (Campaign-Scoped)
  // ---------------------------------------------------------------------------
  /**
   * True when CRM Settings masking is ON and the user does not have
   * CRM_VIEW_PHONE_NUMBERS on the RBAC matrix. Admin role is not a bypass.
   */
  async shouldMaskPhones(opts: {
    role?: string | null;
    permissions?: Record<string, string[]> | null;
    scope?: string;
  }): Promise<boolean> {
    const settings = await this.getSettings(opts.scope || 'NB_DEVELOPER');
    if (String(settings.crm_number_masking_enabled) !== 'true') return false;
    const phoneActions = opts.permissions?.['CRM_VIEW_PHONE_NUMBERS'] ?? [];
    if (phoneActions.includes('READ') || phoneActions.includes('WRITE')) return false;
    return true;
  },

  /**
   * Turning masking on hides numbers for everyone. Full-number access is then
   * granted only from the RBAC matrix (role or employee override).
   */
  async revokeFullPhoneNumberAccess() {
    const moduleKey = 'CRM_VIEW_PHONE_NUMBERS';
    const roleRows = await prisma.rolePermission.findMany({
      where: { moduleKey },
      select: { roleId: true },
    });
    await prisma.rolePermission.updateMany({
      where: { moduleKey },
      data: {
        canRead: false,
        canWrite: false,
        canApprove: false,
        canDelete: false,
        canExport: false,
        canAssign: false,
        canConfig: false,
      },
    });
    await prisma.organizationAdminPermission.updateMany({
      where: { moduleKey },
      data: {
        canRead: false,
        canWrite: false,
        canApprove: false,
        canDelete: false,
        canExport: false,
        canAssign: false,
        canConfig: false,
      },
    });
    const allowUsers = await prisma.userPermission.findMany({
      where: {
        moduleKey,
        OR: [{ readEffect: 'ALLOW' }, { writeEffect: 'ALLOW' }],
      },
      select: { userId: true },
    });
    await prisma.userPermission.updateMany({
      where: { moduleKey, readEffect: 'ALLOW' },
      data: { readEffect: 'INHERIT' },
    });
    await prisma.userPermission.updateMany({
      where: { moduleKey, writeEffect: 'ALLOW' },
      data: { writeEffect: 'INHERIT' },
    });

    const { notifyRolePermissionsUpdated, notifyUserPermissionsUpdated } = await import(
      '../user-management/permission.service'
    );
    const roleIds = [...new Set(roleRows.map((r) => r.roleId))];
    for (const roleId of roleIds) {
      await notifyRolePermissionsUpdated(roleId, moduleKey);
    }
    const userIds = [...new Set(allowUsers.map((u) => u.userId))];
    for (const userId of userIds) {
      await notifyUserPermissionsUpdated(userId, moduleKey);
    }
  },

  /** Prisma filter: lead is Channel Partner (CP) sourced / referenced */
  buildCpLeadCondition(): any {
    return {
      OR: [
        {
          AND: [
            { channelPartnerName: { not: null } },
            { NOT: { channelPartnerName: '' } },
          ],
        },
        { customFields: { path: ['lead_source_type'], equals: 'Channel Partner' } },
        { customFields: { path: ['leadSource'], equals: 'Channel Partner' } },
        { customFields: { path: ['Source'], equals: 'Channel Partner' } },
        { customFields: { path: ['Source'], equals: 'CP' } },
        { customFields: { path: ['source'], equals: 'Channel Partner' } },
        { customFields: { path: ['source'], equals: 'CP' } },
      ],
    };
  },

  /**
   * When cp_leads_viewer_employee_id is set:
   * - that employee sees all CP leads (+ their normal assigned leads)
   * - other non-admins never see CP leads
   * - admins are unaffected (caller skips this for admins)
   */
  async applyCpLeadVisibility(
    where: any,
    visibilityBlock: any,
    opts: { scope: string; userEmployeeId: number },
  ) {
    const settings = await this.getSettings(opts.scope);
    const cpViewerId = parseInt(String(settings.cp_leads_viewer_employee_id || ''), 10);
    const cpConfigured = Number.isFinite(cpViewerId) && cpViewerId > 0;
    const cpCond = this.buildCpLeadCondition();

    if (cpConfigured) {
      if (opts.userEmployeeId === cpViewerId) {
        where.AND = [{ OR: [visibilityBlock, cpCond] }];
      } else {
        // Always allow leads directly assigned or transferred to this employee,
        // even if the lead is a CP lead.
        where.AND = [
          visibilityBlock,
          {
            OR: [
              { NOT: cpCond },
              { assignedToId: opts.userEmployeeId },
              { telecallerId: opts.userEmployeeId },
            ],
          },
        ];
      }
      return;
    }

    if (visibilityBlock.AND) {
      where.AND = visibilityBlock.AND;
    } else if (visibilityBlock.OR) {
      where.OR = visibilityBlock.OR;
    }
  },

  async backfillDirectSalesTelecallers() {
    if (directSalesTelecallerBackfillDone) return;
    directSalesTelecallerBackfillDone = true;
    try {
      await prisma.$executeRaw`
        UPDATE crm_leads
        SET telecaller_id = assigned_to_id
        WHERE telecaller_id IS NULL
          AND assigned_to_id IS NOT NULL
          AND is_deleted = false
      `;
    } catch (_) {
      directSalesTelecallerBackfillDone = false;
    }
  },

  async getLeads(query: {
    projectId?: string;
    campaignId?: string;
    status?: string;
    search?: string;
    assignedToId?: number;
    telecallerId?: number;
    leadFlow?: string;
    userRole?: string;
    /** Company-admin grant keeps designation role but must still see all CRM leads. */
    companyAdminGranted?: boolean;
    userEmployeeId?: number;
    userId?: string;
    userEmail?: string;
    userEmployeeCode?: string;
    userPermissions?: Record<string, string[]>;
    page?: number;
    limit?: number;
    scope?: string;
    inWaitingQueue?: boolean;
    fromDate?: string;
    toDate?: string;
    startDate?: string;
    endDate?: string;
  }) {
    const scope = query.scope || 'NB_DEVELOPER';
    const page = Math.max(1, Number(query.page) || 1);
    // Default 2000 so Pre-Sales / admin lists are not silently truncated at 50/100.
    const rawLimit = Number(query.limit);
    const limit = Math.min(5000, Number.isFinite(rawLimit) && rawLimit > 0 ? rawLimit : 2000);
    const skip = (page - 1) * limit;
    await this.backfillDirectSalesTelecallers();

    const where: any = {
      isDeleted: false,
      scope,
    };

    const rawRole =
      typeof query.userRole === 'string'
        ? query.userRole
        : (query.userRole as any)?.name || '';
    const effectiveRole = effectiveCompanyAdminRoleName(rawRole, query.companyAdminGranted === true);
    const viewerEmployeeId = Number(query.userEmployeeId);
    const rbacSeeAll =
      canSeeAllCrmLeads({
        role: rawRole,
        companyAdminGranted: query.companyAdminGranted === true,
        permissions: query.userPermissions,
        employeeId: Number.isFinite(viewerEmployeeId) ? viewerEmployeeId : null,
      }) ||
      canSeeAllCrmLeads({
        role: effectiveRole,
        companyAdminGranted: query.companyAdminGranted === true,
        permissions: query.userPermissions,
        employeeId: Number.isFinite(viewerEmployeeId) ? viewerEmployeeId : null,
      });
    const isHubPartnerAdmin = rbacSeeAll
      ? false
      : await userIsHubPartnerAdmin({
          userId: query.userId,
          employeeId: Number.isFinite(viewerEmployeeId) ? viewerEmployeeId : null,
          email: query.userEmail,
          employeeCode: query.userEmployeeCode,
          role: rawRole,
          companyAdminGranted: query.companyAdminGranted === true,
        });
    // Hub Partner Admins keep the previous rule: they can see all CP / partner leads
    // (and the rest of the allocated pipeline), independent of the RBAC all-leads toggle.
    const canSeeAll = rbacSeeAll || isHubPartnerAdmin;
    const isAdmin = rbacSeeAll;

    // RBAC "Allow seeing all leads" = Yes sees every lead.
    // Hub Partner Admins keep seeing all partner/CP leads as before.
    // Everyone else sees only leads allocated to them or entered by them.
    if (!canSeeAll) {
      const employeeIdNum = Number(query.userEmployeeId);
      const empId = Number.isFinite(employeeIdNum) && employeeIdNum > 0 ? employeeIdNum : null;
      const visibilityBlock = allocatedLeadVisibility(empId, query.userId);
      if (!visibilityBlock) {
        return { total: 0, page, limit, totalPages: 0, items: [] };
      }
      if (empId) {
        await this.applyCpLeadVisibility(where, visibilityBlock, {
          scope,
          userEmployeeId: empId,
        });
      } else {
        andWhere(where, visibilityBlock);
      }
    }

    if (query.leadFlow && query.leadFlow !== 'ALL') {
      const flow = query.leadFlow.toUpperCase();
      if (flow === 'MANUAL') {
        const manualCond = [{ leadSource: 'MANUAL' }];
        if (where.AND) {
          where.AND.push({ OR: manualCond });
        } else if (where.OR) {
          where.AND = [{ OR: where.OR }, { OR: manualCond }];
          delete where.OR;
        } else {
          where.OR = manualCond;
        }
      } else if (flow === 'EXCEL') {
        const excelCond = [{ leadSource: 'EXCEL' }, { leadSource: null }];
        if (where.AND) {
          where.AND.push({ OR: excelCond });
        } else if (where.OR) {
          where.AND = [{ OR: where.OR }, { OR: excelCond }];
          delete where.OR;
        } else {
          where.OR = excelCond;
        }
      } else if (flow === 'WEBHOOK' || flow === 'META' || flow === 'GOOGLE') {
        if (where.AND) {
          where.AND.push({ leadSource: { in: ['WEBHOOK', 'META', 'GOOGLE'] } });
        } else {
          where.leadSource = { in: ['WEBHOOK', 'META', 'GOOGLE'] };
        }
      }
    }

    if (query.campaignId && query.campaignId !== 'ALL') {
      where.campaignId = query.campaignId;
    } else if (query.projectId && query.projectId !== 'ALL') {
      where.campaign = { projectId: query.projectId, scope };
    }

    const waitingListQuery =
      query.status === 'WL' ||
      query.status === 'WAITING_LIST' ||
      (query as any).inWaitingQueue === true ||
      (query as any).inWaitingQueue === 'true';

    // Waiting list is admin-only (telecallers never browse unallocated queue).
    if (waitingListQuery && !isAdmin) {
      return { total: 0, page, limit, totalPages: 0, items: [] };
    }

    if (waitingListQuery) {
      where.telecallerId = null;
      where.assignedToId = null;
    } else if (query.status && query.status !== 'ALL') {
      where.status = query.status as CrmLeadStatus;
    }

    if (!isAdmin) {
      const assignedOnly = {
        OR: [
          { telecallerId: { not: null } },
          { assignedToId: { not: null } },
          ...(query.userId ? [{ createdById: query.userId }] : []),
        ],
      };
      if (where.AND) {
        where.AND.push(assignedOnly);
      } else if (where.OR) {
        where.AND = [{ OR: where.OR }, assignedOnly];
        delete where.OR;
      } else {
        where.AND = [assignedOnly];
      }
    }

    if (query.assignedToId) {
      where.assignedToId = query.assignedToId;
    }

    if (query.telecallerId) {
      where.telecallerId = query.telecallerId;
    }

    if (query.search && query.search.trim()) {
      const s = query.search.trim();
      const searchCond = [
        { name: { contains: s, mode: 'insensitive' } },
        { phone: { contains: s, mode: 'insensitive' } },
      ];
      if (where.OR) {
        where.AND = [{ OR: where.OR }, { OR: searchCond }];
        delete where.OR;
      } else {
        where.OR = searchCond;
      }
    }

    const from = query.fromDate || query.startDate;
    const to = query.toDate || query.endDate;
    if (from || to) {
      where.createdAt = {};
      if (from) {
        const start = new Date(from);
        start.setHours(0, 0, 0, 0);
        where.createdAt.gte = start;
      }
      if (to) {
        const end = new Date(to);
        end.setHours(23, 59, 59, 999);
        where.createdAt.lte = end;
      }
    }

    const [total, items] = await Promise.all([
      prisma.crmLead.count({ where }),
      prisma.crmLead.findMany({
        where,
        skip,
        take: limit,
        orderBy: { createdAt: 'desc' },
        include: {
          campaign: { select: { id: true, name: true, code: true, projectId: true } },
          assignedTo: {
            include: { generalInfo: { select: { fullName: true, designation: true } } },
          },
          telecaller: {
            include: { generalInfo: { select: { fullName: true } } },
          },
          followUps: {
            where: { status: 'PENDING' },
            orderBy: { scheduledDate: 'desc' },
            take: 1,
          },
        },
      }),
    ]);

    // Resolve creator display names for manual leads
    const creatorIds = Array.from(new Set(items.map((i) => i.createdById).filter(Boolean))) as string[];
    const creators = creatorIds.length > 0
      ? await prisma.user.findMany({
          where: { id: { in: creatorIds } },
          select: {
            id: true,
            username: true,
            employee: { select: { generalInfo: { select: { fullName: true } } } },
            role: { select: { name: true } },
          },
        })
      : [];
    const creatorMap = new Map<string, string>();
    for (const c of creators) {
      const name = c.employee?.generalInfo?.fullName || c.username || c.role?.name || 'Admin';
      creatorMap.set(c.id, name);
    }

    let enrichedItems = items.map((item) => {
      let custom = (item.customFields && typeof item.customFields === 'object')
        ? { ...(item.customFields as Record<string, any>) }
        : {};
      // Heal: Excel often stored Remarks/Comments while UI column is Notes
      const notesVal =
        custom.Notes ||
        custom.notes ||
        custom.Remarks ||
        custom.remarks ||
        custom.Comments ||
        custom.comments ||
        custom.Remark ||
        custom.remark ||
        '';
      if (notesVal && !custom.Notes) {
        custom.Notes = notesVal;
      }
      if (notesVal && !custom.Remarks) {
        custom.Remarks = notesVal;
      }
      custom = stripAdminOnlyLeadCustomFields(custom, isAdmin);
      const creatorName = custom.createdByName || (item.createdById ? creatorMap.get(item.createdById) : undefined);
      const phoneNorm = normalizePhoneWithCountryCode(item.phone, custom.countryCode || custom.isd);
      const isNri = isNriPhone(item.phone, custom.countryCode || custom.isd);
      return {
        ...item,
        customFields: custom,
        createdByName: creatorName,
        isNri,
        countryCode: phoneNorm.isStandard ? phoneNorm.countryCode : '',
      };
    });

    if (scope === 'NB_FINSERVE') {
      enrichedItems = await hydrateLeadsWithLoanApplications(enrichedItems);
    }

    const maskPhones = await this.shouldMaskPhones({
      role: query.userRole,
      permissions: query.userPermissions,
      scope,
    });
    if (maskPhones) {
      enrichedItems = enrichedItems.map((item) => maskLeadPhones(item));
    }

    return {
      total,
      page,
      limit,
      totalPages: Math.ceil(total / limit),
      items: enrichedItems,
    };
  },

  async exportLeadsExcel(query: {
    projectId?: string;
    campaignId?: string;
    status?: string;
    search?: string;
    assignedToId?: number;
    telecallerId?: number;
    leadFlow?: string;
    userRole?: string;
    companyAdminGranted?: boolean;
    userEmployeeId?: number;
    userId?: string;
    userEmail?: string;
    userEmployeeCode?: string;
    userPermissions?: Record<string, string[]>;
    scope?: string;
    fromDate?: string;
    toDate?: string;
    startDate?: string;
    endDate?: string;
    includeFollowUps?: boolean | string;
  }): Promise<Buffer> {
    const scope = query.scope || 'NB_DEVELOPER';

    const where: any = {
      isDeleted: false,
      scope,
    };

    const exportRawRole =
      typeof query.userRole === 'string'
        ? query.userRole
        : (query.userRole as any)?.name || '';
    const exportEffectiveRole = effectiveCompanyAdminRoleName(
      exportRawRole,
      query.companyAdminGranted === true,
    );
    const exportEmployeeId = Number(query.userEmployeeId);
    const rbacSeeAll =
      canSeeAllCrmLeads({
        role: exportRawRole,
        companyAdminGranted: query.companyAdminGranted === true,
        permissions: query.userPermissions,
        employeeId: Number.isFinite(exportEmployeeId) ? exportEmployeeId : null,
      }) ||
      canSeeAllCrmLeads({
        role: exportEffectiveRole,
        companyAdminGranted: query.companyAdminGranted === true,
        permissions: query.userPermissions,
        employeeId: Number.isFinite(exportEmployeeId) ? exportEmployeeId : null,
      });
    const isHubPartnerAdmin = rbacSeeAll
      ? false
      : await userIsHubPartnerAdmin({
          userId: query.userId,
          employeeId: Number.isFinite(exportEmployeeId) ? exportEmployeeId : null,
          email: query.userEmail,
          employeeCode: query.userEmployeeCode,
          role: exportRawRole,
          companyAdminGranted: query.companyAdminGranted === true,
        });
    const canSeeAll = rbacSeeAll || isHubPartnerAdmin;
    const isAdmin = rbacSeeAll;

    if (!canSeeAll) {
      const employeeIdNum = Number(query.userEmployeeId);
      const empId = Number.isFinite(employeeIdNum) && employeeIdNum > 0 ? employeeIdNum : null;
      const visibilityBlock = allocatedLeadVisibility(empId, query.userId);
      if (!visibilityBlock) {
        where.id = '__none__';
      } else if (empId) {
        await this.applyCpLeadVisibility(where, visibilityBlock, {
          scope,
          userEmployeeId: empId,
        });
      } else {
        andWhere(where, visibilityBlock);
      }
    }

    if (query.leadFlow && query.leadFlow !== 'ALL') {
      const flow = query.leadFlow.toUpperCase();
      if (flow === 'MANUAL') {
        const manualCond = [{ leadSource: 'MANUAL' }];
        if (where.AND) where.AND.push({ OR: manualCond });
        else where.OR = manualCond;
      } else if (flow === 'EXCEL') {
        const excelCond = [{ leadSource: 'EXCEL' }, { leadSource: null }];
        if (where.AND) where.AND.push({ OR: excelCond });
        else where.OR = excelCond;
      } else if (flow === 'WEBHOOK' || flow === 'META' || flow === 'GOOGLE') {
        if (where.AND) where.AND.push({ leadSource: { in: ['WEBHOOK', 'META', 'GOOGLE'] } });
        else where.leadSource = { in: ['WEBHOOK', 'META', 'GOOGLE'] };
      }
    }

    if (query.campaignId && query.campaignId !== 'ALL') {
      where.campaignId = query.campaignId;
    } else if (query.projectId && query.projectId !== 'ALL') {
      where.campaign = { projectId: query.projectId, scope };
    }

    if (query.status && query.status !== 'ALL') {
      where.status = query.status as CrmLeadStatus;
    }

    if (query.assignedToId) {
      where.assignedToId = query.assignedToId;
    }
    if (query.telecallerId) {
      where.telecallerId = query.telecallerId;
    }

    if (query.search && query.search.trim()) {
      const s = query.search.trim();
      const searchCond = [
        { name: { contains: s, mode: 'insensitive' } },
        { phone: { contains: s, mode: 'insensitive' } },
      ];
      if (where.OR) {
        where.AND = [{ OR: where.OR }, { OR: searchCond }];
        delete where.OR;
      } else {
        where.OR = searchCond;
      }
    }

    const from = query.fromDate || query.startDate;
    const to = query.toDate || query.endDate;
    if (from || to) {
      where.createdAt = {};
      if (from) {
        const start = new Date(from);
        start.setHours(0, 0, 0, 0);
        where.createdAt.gte = start;
      }
      if (to) {
        const end = new Date(to);
        end.setHours(23, 59, 59, 999);
        where.createdAt.lte = end;
      }
    }

    const leads = await prisma.crmLead.findMany({
      where,
      orderBy: { createdAt: 'desc' },
      take: 5000,
      include: {
        campaign: { select: { id: true, name: true, projectId: true } },
        assignedTo: {
          include: { generalInfo: { select: { fullName: true } } },
        },
        telecaller: {
          include: { generalInfo: { select: { fullName: true } } },
        },
        followUps: {
          where: { status: 'PENDING' },
          orderBy: { scheduledDate: 'desc' },
          take: 1,
        },
      },
    });

    const maskPhones = await this.shouldMaskPhones({
      role: query.userRole,
      permissions: query.userPermissions,
      scope,
    });

    const rows = leads.map((lead, idx) => {
      const custom = (lead.customFields && typeof lead.customFields === 'object') ? (lead.customFields as Record<string, any>) : {};
      const createdStr = lead.createdAt ? new Date(lead.createdAt).toLocaleString('en-IN', { timeZone: 'Asia/Kolkata' }) : '';
      const lastCallStr = lead.lastCallAt ? new Date(lead.lastCallAt).toLocaleString('en-IN', { timeZone: 'Asia/Kolkata' }) : '';
      const scheduledVisitStr = lead.scheduledVisitAt ? new Date(lead.scheduledVisitAt).toLocaleString('en-IN', { timeZone: 'Asia/Kolkata' }) : '';
      const visitedStr = lead.visitedAt ? new Date(lead.visitedAt).toLocaleString('en-IN', { timeZone: 'Asia/Kolkata' }) : '';
      const pendingFollowUp = lead.followUps?.[0]
        ? `${lead.followUps[0].scheduledDate.toISOString().split('T')[0]} ${lead.followUps[0].scheduledTime}`
        : '';

      const isManual = lead.leadSource === 'MANUAL' || custom.isManual === true;
      const flow = isManual ? 'Manual' : (lead.leadSource || 'Excel');
      const source = lead.channelPartnerName
        ? `CP: ${lead.channelPartnerName}`
        : (lead.referenceName ? `Ref: ${lead.referenceName}` : (custom.lead_source_type || custom.leadSource || flow));

      const phoneOut = maskPhones ? maskPhoneNumber(lead.phone || '') : (lead.phone || '');

      const rowData: Record<string, any> = {
        'S.No': idx + 1,
        'Lead Date': createdStr,
        'Flow': flow,
        'Source': source,
        'Client Name': lead.name || '',
        'Phone Number': phoneOut,
        'Status': lead.status || '',
        'Allocated Telecaller': lead.telecaller?.generalInfo?.fullName || 'Unallocated',
        'Assigned Sales Manager': lead.assignedTo?.generalInfo?.fullName || 'Unassigned',
        'Project': lead.campaign?.projectId || '',
        'Campaign': lead.campaign?.name || '',
        'Pending Follow-up': pendingFollowUp,
        'Last Call At': lastCallStr,
        'Scheduled Visit At': scheduledVisitStr,
        'Visited At': visitedStr,
      };

      if (custom.budget || custom.Budget || custom.amount || custom.Amount) {
        rowData['Budget / Amount'] = custom.budget || custom.Budget || custom.amount || custom.Amount;
      }
      if (custom.requirement || custom.Requirement || custom.loan_type || custom.Loan_Type) {
        rowData['Requirement / Type'] = custom.requirement || custom.Requirement || custom.loan_type || custom.Loan_Type;
      }
      if (custom.city || custom.City) {
        rowData['City'] = custom.city || custom.City;
      }
      if (custom.email || custom.Email) {
        rowData['Email'] = custom.email || custom.Email;
      }
      const remarksOut =
        custom.Notes ||
        custom.notes ||
        custom.Remarks ||
        custom.remarks ||
        custom.Comments ||
        custom.comments ||
        custom.Remark ||
        custom.remark ||
        '';
      if (remarksOut) {
        rowData['Remarks / Notes'] = remarksOut;
      }

      if (query.includeFollowUps === true || query.includeFollowUps === 'true') {
        const f = lead.followUps?.[0];
        const dateStr = f?.scheduledDate
          ? (f.scheduledDate instanceof Date ? f.scheduledDate.toISOString().split('T')[0] : String(f.scheduledDate).split('T')[0])
          : '';
        rowData['Followup Date'] = dateStr;
        rowData['Followup Time'] = f?.scheduledTime || (dateStr ? '10:00' : '');
        rowData['Followup Remarks'] = f?.remarks || '';
        rowData['Followup Status'] = f?.status || (dateStr ? 'PENDING' : '');
      }

      return rowData;
    });

    const wb = xlsx.utils.book_new();
    const ws = xlsx.utils.json_to_sheet(rows.length > 0 ? rows : [{ Message: 'No leads found for selected filters' }]);
    ws['!cols'] = [
      { wch: 6 },
      { wch: 20 },
      { wch: 12 },
      { wch: 18 },
      { wch: 22 },
      { wch: 16 },
      { wch: 16 },
      { wch: 22 },
      { wch: 22 },
      { wch: 18 },
      { wch: 20 },
      { wch: 22 },
      { wch: 20 },
      { wch: 20 },
      { wch: 20 },
      { wch: 18 },
      { wch: 20 },
    ];
    xlsx.utils.book_append_sheet(wb, ws, 'Pre-Sales Leads');
    return xlsx.write(wb, { type: 'buffer', bookType: 'xlsx' });
  },

  async createLead(
    dto: CreateLeadDto,
    createdById?: string,
    telecallerId?: number,
    scope: string = 'NB_DEVELOPER',
    subOrganization?: string | null,
    creatorFallbackEmployeeId?: number | null,
  ) {
    const custom = (dto.customFields && typeof dto.customFields === 'object') ? dto.customFields : {};
    const phone = (dto.phone || custom.phone || custom.Phone || custom.Phone_Number || custom.phone_number || '').toString().trim();
    const name = (dto.name || custom.client_name || custom.Client_Name || custom.full_name || custom.Full_Name || custom.Name || custom.name || 'Unnamed Lead').toString().trim();
    const defaultCamp = await this.ensureDefaultCampaign('PRE_SALES', scope);
    const campaignId = dto.campaignId || defaultCamp.id;

    const requestedSource = (dto.leadSource || custom.leadSource || custom.lead_source || 'MANUAL').toString().toUpperCase();
    const finalSource = requestedSource.includes('META')
      ? 'META'
      : (requestedSource.includes('GOOGLE')
          ? 'GOOGLE'
          : (requestedSource.includes('WEBHOOK')
              ? 'WEBHOOK'
              : (requestedSource === 'EXCEL' ? 'EXCEL' : 'MANUAL')));

    // Preserve business source (Walk IN, Channel Partner, Reference, etc.) separately from technical flow
    const rawBusinessSource =
      dto.channelPartnerName || custom.channelPartnerName
        ? 'Channel Partner'
        : (dto.referenceName || custom.referenceName
            ? 'Reference'
            : (custom.lead_source_type || custom.leadSource || (dto.leadSource && !['MANUAL', 'EXCEL', 'WEBHOOK', 'META', 'GOOGLE'].includes(dto.leadSource.toUpperCase()) ? dto.leadSource : 'Walk IN')));
    if (!custom.lead_source_type && !custom.leadSource) {
      custom.lead_source_type = rawBusinessSource;
    }

    let creatorName = 'Admin';
    let creatorEmployeeId: number | null =
      creatorFallbackEmployeeId != null && Number.isFinite(Number(creatorFallbackEmployeeId))
        ? Number(creatorFallbackEmployeeId)
        : null;
    if (createdById) {
      const creatorUser = await prisma.user.findUnique({
        where: { id: createdById },
        include: { employee: { include: { generalInfo: true } }, role: true },
      });
      if (creatorUser) {
        creatorName = creatorUser.employee?.generalInfo?.fullName || creatorUser.username || creatorUser.role?.name || 'Admin';
        creatorEmployeeId = creatorUser.employeeId || creatorUser.employee?.id || creatorEmployeeId;
      }
    }
    custom.createdByName = creatorName;
    if (finalSource === 'MANUAL') {
      custom.isManual = true;
      custom.manualAllocation = true;
      custom.skipUntouchedRecovery = true;
    }

    // Manual Allocation Rule:
    // 1. If explicit telecallerId was provided, honor it.
    // 2. If MANUAL lead and creator has an employeeId, allocate to themselves
    //    until explicitly transferred.
    let allocatedTelecallerId = dto.telecallerId || telecallerId;
    let isSelfAllocated = false;

    if (!allocatedTelecallerId && finalSource === 'MANUAL' && creatorEmployeeId) {
      allocatedTelecallerId = creatorEmployeeId;
      isSelfAllocated = true;
    }

    if (allocatedTelecallerId) {
      custom.allocatedAt = new Date().toISOString();
      if (isSelfAllocated) {
        custom.selfAllocated = true;
        custom.selfAllocatedAt = new Date().toISOString();
        custom.creatorEmployeeId = creatorEmployeeId;
      }
    }

    const initialStatus = (dto.status as CrmLeadStatus) ||
      (dto.assignedToId ? CrmLeadStatus.ASSIGNED : CrmLeadStatus.NOT_STARTED);

    if (dto.channelPartnerPhone || custom.channelPartnerPhone) {
      custom.channelPartnerPhone = dto.channelPartnerPhone || custom.channelPartnerPhone;
    }
    const finalCpName = dto.channelPartnerName || custom.channelPartnerName || custom.cpName || null;
    const finalRefType = dto.referenceType || custom.referenceType || null;
    const finalRefName = dto.referenceName || custom.referenceName || null;

    assertIndianMobileTenDigits(phone, dto.countryCode || custom.countryCode || custom.isd);
    custom.originalName = custom.originalName || name;
    custom.originalPhone = custom.originalPhone || phone;

    // Duplicate Lead Prevention for Manual / API Creation with Country Code awareness:
    const norm = normalizePhoneWithCountryCode(phone, dto.countryCode || custom.countryCode || custom.isd);
    if (norm.isStandard && norm.nationalNumber.length >= 7 && !dto.allowDuplicate) {
      const candidates = await prisma.crmLead.findMany({
        where: {
          scope,
          isDeleted: false,
          phone: { contains: norm.nationalNumber },
        },
        include: {
          telecaller: { include: { generalInfo: true } },
          assignedTo: { include: { generalInfo: true } },
        },
        take: 10,
      });

      const matchedExisting = candidates.find((cand) => {
        const candCf = (cand.customFields as Record<string, any>) || {};
        const candNorm = normalizePhoneWithCountryCode(cand.phone, candCf.countryCode || candCf.isd);
        return candNorm.dedupeKey === norm.dedupeKey;
      });

      if (matchedExisting) {
        const assignedStaff =
          matchedExisting.telecaller?.generalInfo?.fullName ||
          matchedExisting.assignedTo?.generalInfo?.fullName ||
          'Unassigned';
        throw new Error(
          `DUPLICATE_LEAD: A lead with phone ${norm.e164 || phone} already exists ("${matchedExisting.name || 'Unnamed'}", Status: ${matchedExisting.status}, Assigned to: ${assignedStaff}). ID: ${matchedExisting.id}`
        );
      }
    }
    if (norm.isStandard) {
      custom.countryCode = norm.countryCode;
    }

    const finalHubPartnerId = (dto as any).hubPartnerId || custom.hubPartnerId || null;
    const visitorLogId = String((dto as any).visitorLogId || custom.visitorLogId || '').trim() || null;

    const newLead = await prisma.crmLead.create({
      data: {
        scope,
        campaignId,
        phone: phone || '0000000000',
        name,
        status: initialStatus,
        customFields: custom,
        leadSource: finalSource,
        channelPartnerName: finalCpName,
        hubPartnerId: finalHubPartnerId,
        referenceType: finalRefType,
        referenceName: finalRefName,
        assignedToId: dto.assignedToId || null,
        telecallerId: telecallerIdForDirectSalesAssign(allocatedTelecallerId, dto.assignedToId),
        createdById,
      },
      include: {
        campaign: {
          select: {
            id: true,
            name: true,
            code: true,
            projectId: true,
            project: { select: { name: true } },
          },
        },
        assignedTo: {
          include: { generalInfo: { select: { fullName: true } } },
        },
      },
    });

    if (visitorLogId) {
      await (prisma as any).visitorLog
        .update({
          where: { id: visitorLogId },
          data: { crmLeadId: newLead.id },
        })
        .catch(() => {});
    }

    // WhatsApp Automation: Auto-welcome message with brochure on manual lead creation
    whatsappService
      .triggerEvent('LEAD_CREATED', newLead, {
        projectName: (newLead.campaign as any)?.project?.name || (scope === 'NB_FINSERVE' ? 'NB Capital' : 'Legacy Tower'),
        agentName: newLead.assignedTo?.generalInfo?.fullName,
      })
      .catch((err) => console.error('[CRM WhatsApp Hook Error - Manual Lead]:', err));

    void notifyNewOrAllocatedLead({
      leadId: newLead.id,
      leadName: newLead.name,
      phone: newLead.phone,
      telecallerEmployeeId: allocatedTelecallerId || null,
      scope,
      campaignName: (newLead.campaign as any)?.name || null,
      reason: 'manual',
    });

    // Only auto-dispatch non-MANUAL leads; MANUAL leads stay with whoever added them until transferred
    if (!allocatedTelecallerId && finalSource !== 'MANUAL') {
      await this.dispatchWaitingQueue(scope, subOrganization);
    }

    return newLead;
  },

  /**
   * Force-allocate MANUAL leads to whoever added them — even if currently
   * assigned to someone else (e.g. Harsh created → was on Apeksha → back to Harsh).
   */
  async searchVisitorDeskMatches(query: string) {
    const q = String(query || '').trim();
    if (q.length < 2) return [];
    const digits = q.replace(/\D/g, '');
    const phoneQuery = digits.length >= 7 ? digits.slice(-10) : (digits.length >= 3 ? digits : '');

    const orFilters: any[] = [
      { visitorName: { contains: q, mode: 'insensitive' } },
      { clientName: { contains: q, mode: 'insensitive' } },
      { companyName: { contains: q, mode: 'insensitive' } },
      { referredByCpName: { contains: q, mode: 'insensitive' } },
    ];
    if (phoneQuery) {
      orFilters.push({ phoneNumber: { contains: phoneQuery } });
      orFilters.push({ clientPhone: { contains: phoneQuery } });
    }

    const rows = await (prisma as any).visitorLog.findMany({
      where: {
        isTest: false,
        OR: orFilters,
      },
      orderBy: { checkInTime: 'desc' },
      take: 12,
      select: {
        id: true,
        visitorName: true,
        phoneNumber: true,
        email: true,
        companyName: true,
        clientName: true,
        clientPhone: true,
        visitorType: true,
        purpose: true,
        isSiteVisit: true,
        siteVisitNumber: true,
        referredByCpId: true,
        referredByCpName: true,
        referredByPartnerPhone: true,
        buildingName: true,
        remarks: true,
        checkInTime: true,
        status: true,
        crmLeadId: true,
      },
    });
    return rows;
  },

  async backfillManualLeadSelfAllocation(): Promise<{
    scanned: number;
    updated: number;
    alreadyOk: number;
    skipped: number;
    reassignedFromOther: number;
  }> {
    const normName = (s: string) => s.toLowerCase().replace(/\s+/g, ' ').trim();
    const technicalSources = new Set(['EXCEL', 'META', 'GOOGLE', 'WEBHOOK']);

    const users = await prisma.user.findMany({
      select: {
        id: true,
        employeeId: true,
        username: true,
        employee: {
          select: {
            id: true,
            generalInfo: { select: { fullName: true } },
          },
        },
      },
    });

    const empByUserId = new Map<string, number>();
    const empByName = new Map<string, number>();
    for (const u of users) {
      const empId = u.employeeId ?? u.employee?.id ?? null;
      if (!empId) continue;
      empByUserId.set(u.id, empId);
      const fullName = u.employee?.generalInfo?.fullName;
      if (fullName) empByName.set(normName(fullName), empId);
      if (u.username) empByName.set(normName(u.username), empId);
    }

    // Also index active employees by name (covers creators resolved only by createdByName)
    const employees = await prisma.employee.findMany({
      where: { status: 'ACTIVE' },
      select: { id: true, generalInfo: { select: { fullName: true } } },
    });
    for (const e of employees) {
      const fullName = e.generalInfo?.fullName;
      if (fullName) empByName.set(normName(fullName), e.id);
    }

    // Scan all leads — filter manual in JS (UI treats more than leadSource=MANUAL as manual)
    const leads = await prisma.crmLead.findMany({
      where: { isDeleted: false },
      select: {
        id: true,
        telecallerId: true,
        createdById: true,
        leadSource: true,
        customFields: true,
      },
    });

    let updated = 0;
    let alreadyOk = 0;
    let skipped = 0;
    let reassignedFromOther = 0;

    for (const lead of leads) {
      const custom = (lead.customFields && typeof lead.customFields === 'object'
        ? { ...(lead.customFields as Record<string, unknown>) }
        : {}) as Record<string, any>;

      const ls = String(lead.leadSource || '').toUpperCase().trim();
      const businessSource = String(
        custom.lead_source_type || custom.leadSource || custom.Source || custom.source || '',
      )
        .trim()
        .toLowerCase();
      const manualBusinessSources = new Set([
        'walk in',
        'walk-in',
        'channel partner',
        'reference',
        'referral',
        'direct call',
        'direct call / other',
        'website',
        'social media',
        'other',
      ]);

      const storedCreatorName =
        typeof custom.createdByName === 'string' ? custom.createdByName.trim() : '';
      const isManual =
        ls === 'MANUAL' ||
        custom.isManual === true ||
        custom.is_manual === true ||
        (!technicalSources.has(ls) &&
          storedCreatorName !== '' &&
          !['system', 'webhook', 'admin'].includes(storedCreatorName.toLowerCase())) ||
        (!technicalSources.has(ls) && manualBusinessSources.has(businessSource));

      if (!isManual) {
        skipped += 1;
        continue;
      }

      // Prefer live createdById → employee; then stored name; then creatorEmployeeId last
      // (creatorEmployeeId may be stale / wrong from older logic)
      let creatorEmpId: number | null = null;
      if (lead.createdById && empByUserId.has(lead.createdById)) {
        creatorEmpId = empByUserId.get(lead.createdById)!;
      } else if (storedCreatorName) {
        creatorEmpId = empByName.get(normName(storedCreatorName)) ?? null;
      } else if (custom.creatorEmployeeId && Number.isFinite(Number(custom.creatorEmployeeId))) {
        creatorEmpId = Number(custom.creatorEmployeeId);
      }

      if (!creatorEmpId) {
        skipped += 1;
        continue;
      }

      if (lead.telecallerId === creatorEmpId && custom.selfAllocated === true) {
        alreadyOk += 1;
        continue;
      }

      if (lead.telecallerId && lead.telecallerId !== creatorEmpId) {
        custom.previousTelecallerId = lead.telecallerId;
        custom.reassignedFromTelecallerId = lead.telecallerId;
        reassignedFromOther += 1;
      }

      custom.isManual = true;
      custom.selfAllocated = true;
      custom.selfAllocatedAt = new Date().toISOString();
      custom.creatorEmployeeId = creatorEmpId;
      custom.allocatedAt = new Date().toISOString();
      custom.selfAllocBackfillAt = new Date().toISOString();
      custom.selfAllocBackfillVersion = 2;

      await prisma.crmLead.update({
        where: { id: lead.id },
        data: {
          telecallerId: creatorEmpId,
          customFields: custom,
        },
      });
      updated += 1;
    }

    return { scanned: leads.length, updated, alreadyOk, skipped, reassignedFromOther };
  },

  _excelIsNameHeader(lower: string): boolean {
    const l = lower.trim();
    if (!l) return false;
    // Avoid false positives: Campaign Name, File Name, Plan Name, Username, etc.
    if (
      /(campaign|file|plan|project|user|agent|advisor|company|scheme|tower|wing)\s*name/.test(l) ||
      l.includes('username') ||
      l.includes('filename')
    ) {
      return false;
    }
    return (
      l === 'name' ||
      l === 'client' ||
      l === 'client name' ||
      l === 'client_name' ||
      l === 'customer name' ||
      l === 'customer_name' ||
      l === 'full name' ||
      l === 'full_name' ||
      l === 'lead name' ||
      l === 'lead_name' ||
      l === 'applicant name' ||
      (l.includes('name') && (l.includes('client') || l.includes('customer') || l.includes('lead') || l.includes('full')))
    );
  },

  _excelIsPhoneHeader(lower: string): boolean {
    const l = lower.trim();
    if (!l) return false;
    // Exclude ESP / plot / unit / amount style "number" columns
    if (
      l.includes('esp') ||
      l.includes('plot') ||
      l.includes('unit') ||
      l.includes('flat') ||
      l.includes('amount') ||
      l.includes('price') ||
      l.includes('sqft') ||
      l.includes('gst') ||
      l.includes('aadhaar') ||
      l.includes('aadhar') ||
      l.includes('pan')
    ) {
      return false;
    }
    return (
      l === 'phone' ||
      l === 'mobile' ||
      l === 'mobile no' ||
      l === 'mobile_no' ||
      l === 'mobile number' ||
      l === 'phone number' ||
      l === 'phone_number' ||
      l === 'contact' ||
      l === 'contact no' ||
      l === 'contact_no' ||
      l === 'contact number' ||
      l === 'whatsapp' ||
      l === 'cell' ||
      l === 'cellphone' ||
      l === 'number' || // common Excel header for mobile
      l.includes('phone') ||
      l.includes('mobile') ||
      (l.includes('contact') && l.includes('no')) ||
      (l.includes('whatsapp'))
    );
  },

  _excelIsEmailHeader(lower: string): boolean {
    const l = lower.trim().toLowerCase();
    if (!l) return false;
    return l === 'email' || l === 'email id' || l === 'email_id' || l === 'email address' || l.includes('email');
  },

  _excelIsCountryCodeHeader(lower: string): boolean {
    return isCountryCodeHeader(lower);
  },

  _isDummyOrPlaceholderPhone(digits: string): boolean {
    return isDummyOrPlaceholderPhone(digits);
  },

  /** Excel headers that mean remarks/notes (canonical columnKey: Notes). */
  _excelIsRemarksHeader(lower: string): boolean {
    const l = lower
      .trim()
      .toLowerCase()
      .replace(/[_/\-]+/g, ' ')
      .replace(/\s+/g, ' ')
      .trim();
    if (!l) return false;
    if (
      l === 'remarks' ||
      l === 'remark' ||
      l === 'notes' ||
      l === 'note' ||
      l === 'comments' ||
      l === 'comment' ||
      l === 'remarks notes' ||
      l === 'remark notes' ||
      l === 'remarks note' ||
      l === 'additional remarks' ||
      l === 'additional notes' ||
      l === 'call notes' ||
      l === 'call remarks' ||
      l === 'observation' ||
      l === 'observations' ||
      l === 'feedback'
    ) {
      return true;
    }
    // "Remarks / Notes", "Client Remarks", etc. — but not "denotes" style false positives
    if (/\bremarks?\b/.test(l) || /\bnotes?\b/.test(l) || /\bcomments?\b/.test(l)) {
      if (l.includes('quotation') || l.includes('invoice') || l.includes('username')) return false;
      return true;
    }
    return false;
  },

  /** Coerce Excel cell values to stable strings (numbers, dates, booleans). */
  _excelCellToString(val: unknown): string {
    if (val === null || val === undefined) return '';
    if (typeof val === 'string') return val.trim();
    if (typeof val === 'boolean') return val ? 'true' : 'false';
    if (typeof val === 'number') {
      if (!Number.isFinite(val)) return '';
      // Avoid scientific notation for phone-like / large ints
      if (Number.isInteger(val) || Math.abs(val - Math.round(val)) < 1e-9) {
        return String(Math.round(val));
      }
      return String(val);
    }
    if (val instanceof Date && !Number.isNaN(val.getTime())) {
      return val.toISOString();
    }
    // xlsx sometimes returns Date-like objects
    if (typeof val === 'object' && val && 'toISOString' in (val as any) && typeof (val as any).toISOString === 'function') {
      try {
        return (val as Date).toISOString();
      } catch {
        /* fall through */
      }
    }
    return String(val).trim();
  },

  _excelIsFollowUpDateHeader(lower: string): boolean {
    const l = lower
      .trim()
      .toLowerCase()
      .replace(/[_/\-]+/g, ' ')
      .replace(/\s+/g, ' ')
      .trim();
    if (!l) return false;
    if (
      l.includes('lead date') ||
      l.includes('created') ||
      l.includes('last call') ||
      l.includes('visit') ||
      l.includes('site visit') ||
      l.includes('dob') ||
      l.includes('birth')
    ) {
      return false;
    }
    return (
      l === 'followup date' ||
      l === 'follow up date' ||
      l === 'follow update' ||
      l === 'next followup date' ||
      l === 'next follow up date' ||
      l === 'next call date' ||
      l === 'next action date' ||
      l === 'callback date' ||
      l === 'call back date' ||
      l === 'pending follow up' ||
      l === 'pending followup' ||
      l === 'scheduled call date' ||
      l === 'followup' ||
      l === 'follow up' ||
      (l.includes('follow') && l.includes('date')) ||
      (l.includes('next') && l.includes('call') && l.includes('date')) ||
      (l.includes('callback') && l.includes('date'))
    );
  },

  _excelIsFollowUpTimeHeader(lower: string): boolean {
    const l = lower
      .trim()
      .toLowerCase()
      .replace(/[_/\-]+/g, ' ')
      .replace(/\s+/g, ' ')
      .trim();
    if (!l) return false;
    if (l.includes('created') || l.includes('visit') || l.includes('last call')) return false;
    return (
      l === 'followup time' ||
      l === 'follow up time' ||
      l === 'follow uptime' ||
      l === 'next followup time' ||
      l === 'next follow up time' ||
      l === 'next call time' ||
      l === 'callback time' ||
      l === 'call back time' ||
      l === 'scheduled time' ||
      l === 'call time' ||
      (l.includes('follow') && l.includes('time')) ||
      (l.includes('callback') && l.includes('time'))
    );
  },

  _excelIsFollowUpRemarksHeader(lower: string): boolean {
    const l = lower
      .trim()
      .toLowerCase()
      .replace(/[_/\-]+/g, ' ')
      .replace(/\s+/g, ' ')
      .trim();
    if (!l) return false;
    return (
      l === 'followup remarks' ||
      l === 'follow up remarks' ||
      l === 'followup notes' ||
      l === 'follow up notes' ||
      l === 'followup comment' ||
      l === 'follow up comments' ||
      l === 'next action remarks' ||
      l === 'callback remarks' ||
      l === 'callback notes' ||
      (l.includes('follow') && (l.includes('remark') || l.includes('note') || l.includes('comment')))
    );
  },

  _parseExcelDate(val: unknown): Date | null {
    if (val === null || val === undefined || val === '') return null;
    if (val instanceof Date && !isNaN(val.getTime())) {
      return val;
    }
    if (typeof val === 'number') {
      if (val > 10000 && val < 100000) {
        // Excel serial date to JS Date
        const ms = Math.round((val - 25569) * 86400 * 1000);
        const d = new Date(ms);
        if (!isNaN(d.getTime())) return d;
      }
      return null;
    }
    const str = String(val).trim();
    if (!str) return null;

    // YYYY-MM-DD or YYYY-MM-DDTHH:mm:ss
    const ymdMatch = str.match(/^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})/);
    if (ymdMatch) {
      const y = parseInt(ymdMatch[1], 10);
      const m = parseInt(ymdMatch[2], 10) - 1;
      const d = parseInt(ymdMatch[3], 10);
      const dateObj = new Date(Date.UTC(y, m, d, 0, 0, 0));
      if (!isNaN(dateObj.getTime())) return dateObj;
    }

    // DD-MM-YYYY or DD/MM/YYYY
    const dmyMatch = str.match(/^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})/);
    if (dmyMatch) {
      const d = parseInt(dmyMatch[1], 10);
      const m = parseInt(dmyMatch[2], 10) - 1;
      const y = parseInt(dmyMatch[3], 10);
      const dateObj = new Date(Date.UTC(y, m, d, 0, 0, 0));
      if (!isNaN(dateObj.getTime())) return dateObj;
    }

    const parsed = new Date(str);
    if (!isNaN(parsed.getTime())) {
      return parsed;
    }
    return null;
  },

  _parseExcelTime(val: unknown): string {
    if (val === null || val === undefined || val === '') return '10:00';
    if (typeof val === 'number') {
      if (val >= 0 && val < 1) {
        const totalMinutes = Math.round(val * 24 * 60);
        const hrs = Math.floor(totalMinutes / 60) % 24;
        const mins = totalMinutes % 60;
        return `${String(hrs).padStart(2, '0')}:${String(mins).padStart(2, '0')}`;
      }
    }
    const str = String(val).trim();
    if (!str) return '10:00';

    // 12-hour format e.g. "10:30 AM", "2:45 pm"
    const ampmMatch = str.match(/^(\d{1,2}):(\d{2})(?::\d{2})?\s*(am|pm)$/i);
    if (ampmMatch) {
      let hrs = parseInt(ampmMatch[1], 10);
      const mins = parseInt(ampmMatch[2], 10);
      const isPm = ampmMatch[3].toLowerCase() === 'pm';
      if (isPm && hrs < 12) hrs += 12;
      if (!isPm && hrs === 12) hrs = 0;
      return `${String(hrs).padStart(2, '0')}:${String(mins).padStart(2, '0')}`;
    }

    // 24-hour format e.g. "14:30" or "09:15:00"
    const hmsMatch = str.match(/^(\d{1,2}):(\d{2})/);
    if (hmsMatch) {
      const hrs = parseInt(hmsMatch[1], 10) % 24;
      const mins = parseInt(hmsMatch[2], 10) % 60;
      return `${String(hrs).padStart(2, '0')}:${String(mins).padStart(2, '0')}`;
    }

    return '10:00';
  },

  _excelIsAllocatedHeader(lowerHeader: string): boolean {
    const h = String(lowerHeader || '').toLowerCase().trim();
    return (
      h.includes('allocated') ||
      h.includes('telecaller') ||
      h.includes('caller') ||
      h.includes('attended')
    );
  },

  _excelIsAssignedHeader(lowerHeader: string): boolean {
    const h = String(lowerHeader || '').toLowerCase().trim();
    return (
      h.includes('assigned') ||
      h.includes('assisted') ||
      h.includes('sales rep') ||
      h.includes('manager') ||
      h.includes('advisor')
    );
  },

  _excelIsStatusHeader(lowerHeader: string): boolean {
    const h = String(lowerHeader || '').toLowerCase().trim();
    return (
      h === 'status' ||
      h === 'lead status' ||
      h === 'lead_status' ||
      h === 'call status' ||
      h === 'stage' ||
      h === 'disposition'
    );
  },

  _excelMapStatus(rawStatus: string, rawReason?: string): CrmLeadStatus {
    const normalize = (s?: string) =>
      String(s || '')
        .toLowerCase()
        .replace(/[_-]+/g, ' ')
        .replace(/\s+/g, ' ')
        .trim();

    const tryMatch = (val: string): CrmLeadStatus | null => {
      if (!val || val === 'blank' || val === 'new' || val === 'fresh' || val === 'not started') {
        return null;
      }
      if (val.includes('book') || val === 'won' || val.includes('closed won') || val.includes('deal closed') || val === 'sold') {
        return CrmLeadStatus.BOOKING_CONFIRMED;
      }
      if (val.includes('not interested') || val === 'ni' || val === 'negative' || val === 'lost' || val === 'dropped' || val === 'dead' || val === 'junk') {
        return CrmLeadStatus.NOT_INTERESTED;
      }
      if (val.includes('site visit done') || val.includes('visit done') || val === 'visited' || val === 'sv done') {
        return CrmLeadStatus.SITE_VISIT_DONE;
      }
      if (val.includes('scheduled visit') || val.includes('visit scheduled') || val.includes('schedule visit') || val.includes('revisit') || val.includes('re visit')) {
        return CrmLeadStatus.SCHEDULED_VISIT;
      }
      if (val.includes('proposal') || val.includes('quotation') || val.includes('quote sent')) {
        return CrmLeadStatus.PROPOSAL_SENT;
      }
      if (val === 'cnr' || val.includes('call not received') || val.includes('no answer') || val.includes('not reachable') || val.includes('ringing')) {
        return CrmLeadStatus.CNR;
      }
      if (val.includes('follow up') || val.includes('followup') || val.includes('callback') || val.includes('call back')) {
        return CrmLeadStatus.FOLLOW_UP;
      }
      if (val === 'interested' || val === 'positive' || val === 'hot') {
        return CrmLeadStatus.INTERESTED;
      }
      if (val === 'average' || val === 'warm') {
        return CrmLeadStatus.FOLLOW_UP;
      }
      if (val === 'assigned' || val === 'allocated') {
        return CrmLeadStatus.ASSIGNED;
      }
      if (val === 'rejected' || val === 'reject' || val === 'cancelled' || val === 'canceled') {
        return CrmLeadStatus.REJECTED;
      }
      return null;
    };

    // Prefer explicit specific status from Reason (e.g. "Follow-up Required", "Not Interested", "Site Visit Done")
    const reasonNorm = normalize(rawReason);
    const reasonMatch = tryMatch(reasonNorm);
    if (reasonMatch) return reasonMatch;

    const statusNorm = normalize(rawStatus);
    const statusMatch = tryMatch(statusNorm);
    if (statusMatch) return statusMatch;

    return CrmLeadStatus.NOT_STARTED;
  },

  _excelMapProspect(rawVal: string): 'HOT' | 'WARM' | 'COLD' | null {
    const v = String(rawVal || '').toLowerCase().trim();
    if (!v) return null;
    if (v === 'hot' || v === 'positive') return 'HOT';
    if (v === 'warm' || v === 'average') return 'WARM';
    if (v === 'cold' || v === 'negative') return 'COLD';
    return null;
  },

  _buildExcelEmployeeMatcher(
    activeEmployees: Array<{
      id: number;
      abbreviation?: string | null;
      generalInfo?: { fullName?: string | null; employeeCode?: string | null } | null;
      user?: { username?: string | null } | null;
    }>,
  ) {
    type EmpCandidate = {
      id: number;
      fullName: string;
      lowerFullName: string;
      tokens: string[];
    };
    const exactMap = new Map<string, { id: number; fullName: string }>();
    const candidates: EmpCandidate[] = [];

    for (const e of activeEmployees) {
      const fullName = String(e.generalInfo?.fullName || e.user?.username || `Employee #${e.id}`).trim();
      const entry = { id: e.id, fullName };
      exactMap.set(String(e.id), entry);
      if (e.generalInfo?.employeeCode) {
        exactMap.set(e.generalInfo.employeeCode.toLowerCase().trim(), entry);
      }
      if (e.abbreviation) {
        exactMap.set(e.abbreviation.toLowerCase().trim(), entry);
      }
      if (e.user?.username) {
        exactMap.set(e.user.username.toLowerCase().trim(), entry);
      }
      const lowerFullName = fullName.toLowerCase().trim();
      if (lowerFullName) {
        exactMap.set(lowerFullName, entry);
        const tokens = lowerFullName
          .replace(/[^a-z0-9\s]/g, ' ')
          .split(/\s+/)
          .filter(Boolean);
        candidates.push({ id: e.id, fullName, lowerFullName, tokens });
      }
    }

    const resolve = (
      rawVal: string,
    ): { employeeId: number; fullName: string; matchType: 'exact' | 'name_match' } | null => {
      const cleaned = String(rawVal || '').trim();
      if (!cleaned) return null;
      const lower = cleaned.toLowerCase();

      const exact = exactMap.get(lower);
      if (exact) {
        return { employeeId: exact.id, fullName: exact.fullName, matchType: 'exact' };
      }

      // Normalize query tokens (e.g. "Harsh", "Mehul", "Vishit")
      const qTokens = lower
        .replace(/[^a-z0-9\s]/g, ' ')
        .split(/\s+/)
        .filter(Boolean);
      if (qTokens.length === 0) return null;
      const firstQ = qTokens[0];

      // 1) Exact first-name match (e.g., "Harsh" -> "Harsh Patel")
      const firstNameHit = candidates.find((c) => c.tokens[0] === firstQ);
      if (firstNameHit) {
        return { employeeId: firstNameHit.id, fullName: firstNameHit.fullName, matchType: 'name_match' };
      }

      // 2) Exact word token match anywhere in full name
      const tokenHit = candidates.find((c) => c.tokens.includes(firstQ));
      if (tokenHit) {
        return { employeeId: tokenHit.id, fullName: tokenHit.fullName, matchType: 'name_match' };
      }

      // 3) Prefix / substring match (for >= 3 chars)
      if (lower.length >= 3) {
        const prefixHit = candidates.find((c) => c.lowerFullName.startsWith(lower));
        if (prefixHit) {
          return { employeeId: prefixHit.id, fullName: prefixHit.fullName, matchType: 'name_match' };
        }
        const subHit = candidates.find((c) => c.lowerFullName.includes(lower));
        if (subHit) {
          return { employeeId: subHit.id, fullName: subHit.fullName, matchType: 'name_match' };
        }
      }

      return null;
    };

    return { resolve };
  },

  async getCpDealsClosedBy(scope: string = 'NB_DEVELOPER') {
    const settings = await this.getSettings(scope);
    const rawId = settings.all_cp_deals_closed_by_employee_id;
    const employeeId =
      rawId != null && String(rawId).trim() !== '' && Number.isFinite(Number(rawId))
        ? Number(rawId)
        : null;
    const employeeName = settings.all_cp_deals_closed_by_name
      ? String(settings.all_cp_deals_closed_by_name).trim() || null
      : null;
    return { employeeId, employeeName };
  },

  async setCpDealsClosedBy(
    input: { employeeId?: number | null; employeeName?: string | null },
    updatedBy?: string,
    scope: string = 'NB_DEVELOPER',
  ) {
    const employeeId =
      input.employeeId != null && Number.isFinite(Number(input.employeeId))
        ? Number(input.employeeId)
        : null;
    let employeeName = input.employeeName ? String(input.employeeName).trim() : null;
    if (employeeId != null) {
      const emp = await prisma.employee.findUnique({
        where: { id: employeeId },
        include: { generalInfo: { select: { fullName: true } }, user: { select: { username: true } } },
      });
      if (!emp) throw new Error('Selected employee not found');
      employeeName = emp.generalInfo?.fullName || emp.user?.username || employeeName || `Employee #${employeeId}`;
    }
    await this.updateSettings(
      {
        all_cp_deals_closed_by_employee_id: employeeId != null ? String(employeeId) : '',
        all_cp_deals_closed_by_name: employeeName || '',
      } as any,
      updatedBy,
      scope,
    );
    return { employeeId, employeeName };
  },

  async _attachCpClosureDetails(
    lead: {
      id: string;
      scope?: string | null;
      leadSource?: string | null;
      hubPartnerId?: string | null;
      channelPartnerName?: string | null;
      assignedToId?: number | null;
      assignedTo?: { generalInfo?: { fullName?: string | null } | null } | null;
    },
    customFields: Record<string, any>,
  ): Promise<Record<string, any>> {
    const cf = { ...(customFields || {}) };

    // Only apply CP Deals Closed By auto-assignment & lock to CP leads
    if (!isCpLeadRecord({ ...lead, customFields: cf })) {
      return cf;
    }

    let assignedToName: string | null =
      lead.assignedTo?.generalInfo?.fullName ||
      (cf.assignedToName ? String(cf.assignedToName).trim() : null) ||
      null;
    if (!assignedToName && lead.assignedToId) {
      const emp = await prisma.employee.findUnique({
        where: { id: lead.assignedToId },
        include: { generalInfo: { select: { fullName: true } } },
      });
      assignedToName = emp?.generalInfo?.fullName || null;
    }

    const assistedByName: string | null =
      (cf.assistedByName ? String(cf.assistedByName).trim() : null) ||
      (cf.Assisted_By ? String(cf.Assisted_By).trim() : null) ||
      (cf.assistedBy ? String(cf.assistedBy).trim() : null) ||
      null;

    cf.closedAssignedToName = cf.closedAssignedToName || assignedToName;
    cf.closedAssistedByName = cf.closedAssistedByName || assistedByName;

    // Once locked on close, never overwrite even if the employee leaves the company
    if (cf.closedByLocked === true && (cf.closedByName || cf.cpDealsClosedByName)) {
      cf.closedAt = cf.closedAt || new Date().toISOString();
      return cf;
    }

    let partnerMeta: any = null;
    if (lead.hubPartnerId) {
      partnerMeta = await (prisma as any).hubPartnerAssignment.findUnique({
        where: { hubPartnerId: lead.hubPartnerId },
      });
    } else if (lead.channelPartnerName) {
      const cpName = String(lead.channelPartnerName).trim();
      if (cpName) {
        partnerMeta = await (prisma as any).hubPartnerAssignment.findFirst({
          where: {
            OR: [
              { companyOrFirmName: { equals: cpName, mode: 'insensitive' } },
              { contactPersonName: { equals: cpName, mode: 'insensitive' } },
            ],
          },
        });
      }
    }

    const globalCloser = await this.getCpDealsClosedBy(lead.scope || 'NB_DEVELOPER');

    const cpDealsClosedByEmployeeId: number | null =
      partnerMeta?.dealsClosedByEmployeeId ?? globalCloser.employeeId ?? cf.cpDealsClosedByEmployeeId ?? null;
    const cpDealsClosedByName: string | null =
      partnerMeta?.dealsClosedByName || globalCloser.employeeName || cf.cpDealsClosedByName || null;
    const fixedClosedByName: string | null =
      cpDealsClosedByName || cf.closedByName || null;

    if (cpDealsClosedByEmployeeId != null) {
      cf.cpDealsClosedByEmployeeId = cpDealsClosedByEmployeeId;
    }
    if (cpDealsClosedByName) {
      cf.cpDealsClosedByName = cpDealsClosedByName;
    }
    if (fixedClosedByName) {
      cf.closedByName = fixedClosedByName;
      cf.closedByLocked = true;
      cf.closedByLockedAt = cf.closedByLockedAt || new Date().toISOString();
      cf.closedByAutoAssigned = true;
    }
    cf.closedAt = cf.closedAt || new Date().toISOString();

    return cf;
  },

  async updateLeadClosedBy(
    leadId: string,
    input: { employeeId?: number | null; closedByName?: string | null; reason?: string },
    userContext?: { userId?: string; employeeId?: number; role?: string; companyAdminGranted?: boolean; name?: string },
  ) {
    if (!isCrmLeadAdmin(userContext?.role, userContext?.companyAdminGranted)) {
      throw new Error('Only administrators can change the locked Closed By name on CP leads');
    }
    const existing = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!existing) throw new Error('Lead not found');

    const prevCf =
      existing.customFields && typeof existing.customFields === 'object'
        ? { ...(existing.customFields as Record<string, any>) }
        : {};
    if (!isCpLeadRecord({ ...existing, customFields: prevCf })) {
      throw new Error('Closed By lock override is only applicable to CP leads');
    }

    let resolvedEmpId: number | null =
      input.employeeId != null && Number.isFinite(Number(input.employeeId))
        ? Number(input.employeeId)
        : null;
    let resolvedName = input.closedByName ? String(input.closedByName).trim() : '';

    if (resolvedEmpId != null) {
      const emp = await prisma.employee.findUnique({
        where: { id: resolvedEmpId },
        include: { generalInfo: { select: { fullName: true } }, user: { select: { username: true } } },
      });
      if (!emp) throw new Error('Selected employee not found');
      resolvedName = emp.generalInfo?.fullName || emp.user?.username || resolvedName || `Employee #${resolvedEmpId}`;
    }
    if (!resolvedName) {
      throw new Error('Closed By employee or name is required');
    }

    const nowIso = new Date().toISOString();
    const actorLabel =
      userContext?.name ||
      (userContext?.employeeId ? `Employee #${userContext.employeeId}` : null) ||
      userContext?.userId ||
      'ADMIN';

    const previousClosedBy = prevCf.closedByName || prevCf.cpDealsClosedByName || null;
    let nextCf: Record<string, any> = {
      ...prevCf,
      closedByName: resolvedName,
      cpDealsClosedByName: resolvedName,
      ...(resolvedEmpId != null ? { cpDealsClosedByEmployeeId: resolvedEmpId } : {}),
      closedByLocked: true,
      closedByLockedAt: prevCf.closedByLockedAt || nowIso,
      closedByAdminUpdatedAt: nowIso,
      closedByAdminUpdatedBy: String(actorLabel),
    };
    nextCf = appendLeadEvent(nextCf, {
      type: 'CLOSED_BY_ADMIN_UPDATED',
      summary: `Admin updated locked Closed By from "${previousClosedBy || 'Unset'}" to "${resolvedName}"${input.reason ? ` (${input.reason})` : ''}`,
      by: String(actorLabel),
      at: nowIso,
      meta: {
        previousClosedBy,
        newClosedBy: resolvedName,
        employeeId: resolvedEmpId,
        reason: input.reason || null,
      },
    });

    return prisma.crmLead.update({
      where: { id: leadId },
      data: { customFields: nextCf, updatedAt: new Date() },
      include: {
        assignedTo: { include: { generalInfo: { select: { fullName: true } } } },
        telecaller: { include: { generalInfo: { select: { fullName: true } } } },
      },
    });
  },

  async previewExcelLeads(
    fileBuffer: Buffer,
    campaignId?: string,
    scope: string = 'NB_DEVELOPER',
    options?: {
      sheetName?: string;
      allocatedHeader?: string;
      assignedHeader?: string;
    },
  ) {
    const workbook = xlsx.read(fileBuffer, { type: 'buffer' });
    const sheetNames = workbook.SheetNames || [];
    if (sheetNames.length === 0) {
      return {
        sheetNames: [],
        activeSheet: '',
        totalRows: 0,
        headers: [],
        duplicates: { duplicateCount: 0, duplicateList: [] },
        previewRows: [],
        validRowsCount: 0,
        message: 'No sheets found in workbook',
      };
    }

    const activeSheetName = options?.sheetName && sheetNames.includes(options.sheetName)
      ? options.sheetName
      : sheetNames[0];

    const worksheet = workbook.Sheets[activeSheetName];
    const rows: Array<Record<string, any>> = xlsx.utils.sheet_to_json(worksheet, { defval: '' });

    const defaultCamp = await this.ensureDefaultCampaign('PRE_SALES', scope);
    const targetCampaignId = campaignId || defaultCamp.id;
    const targetCampaign = await prisma.crmCampaign.findUnique({
      where: { id: targetCampaignId },
      include: { project: true },
    });
    const campaignScope = targetCampaign?.scope || scope;

    // Get current campaign columns
    const cols = await this.getColumns('PRE_SALES', targetCampaignId, campaignScope);
    const colMap: Record<string, string> = {};
    const existingKeys = new Set(cols.map((c) => c.columnKey));

    for (const c of cols) {
      colMap[c.label.toLowerCase().trim()] = c.columnKey;
      colMap[c.columnKey.toLowerCase().trim()] = c.columnKey;
      colMap[c.columnKey.replace(/_/g, ' ').toLowerCase().trim()] = c.columnKey;
    }

    // Standard remarks/notes aliases
    colMap['notes'] = 'Notes';
    colMap['remarks'] = 'Notes';
    colMap['remark'] = 'Notes';
    colMap['comments'] = 'Notes';
    colMap['comment'] = 'Notes';
    colMap['remarks / notes'] = 'Notes';

    // Scan headers in order from sheet
    const orderedHeaders: string[] = [];
    const seenHeaders = new Set<string>();
    for (const row of rows) {
      for (const h of Object.keys(row)) {
        const clean = String(h || '').trim();
        if (clean && !seenHeaders.has(clean)) {
          seenHeaders.add(clean);
          orderedHeaders.push(clean);
        }
      }
    }

    // Build header metadata with existing vs new detection
    const headers = orderedHeaders.map((header) => {
      const lower = header.toLowerCase().trim();
      const isRemarks = this._excelIsRemarksHeader(lower);
      const isPhone = this._excelIsPhoneHeader(lower);
      const isName = this._excelIsNameHeader(lower);
      const normalizedKey = this.normalizeHeaderKey(header);

      let matchedColKey: string | null = null;
      let isExisting = false;

      if (isRemarks) {
        matchedColKey = 'Notes';
        isExisting = existingKeys.has('Notes');
      } else if (colMap[lower]) {
        matchedColKey = colMap[lower];
        isExisting = true;
      } else if (normalizedKey && existingKeys.has(normalizedKey)) {
        matchedColKey = normalizedKey;
        isExisting = true;
      }

      // Collect sample values (up to 3 unique non-empty)
      const samples: string[] = [];
      for (const r of rows) {
        const v = r[header];
        const str = this._excelCellToString(v);
        if (str && !samples.includes(str)) {
          samples.push(str);
          if (samples.length >= 3) break;
        }
      }

      return {
        header,
        normalizedKey: matchedColKey || normalizedKey || lower.replace(/[^a-z0-9_]/g, '_'),
        isExisting,
        matchedColumn: matchedColKey,
        isPhone,
        isName,
        sampleValues: samples,
      };
    });

    // Check duplicate phone numbers & emails against DB and within sheet
    // Prioritize checking against the target campaign where Excel is being imported
    const existingLeads = await prisma.crmLead.findMany({
      where: {
        scope: campaignScope,
        isDeleted: false,
      },
      select: {
        id: true,
        name: true,
        phone: true,
        status: true,
        customFields: true,
        campaignId: true,
        leadSource: true,
        createdAt: true,
        lastCallAt: true,
        notInterestedReason: true,
        notInterestedRemark: true,
        campaign: { select: { id: true, name: true, code: true, project: { select: { name: true } } } },
        telecaller: { select: { id: true, generalInfo: { select: { fullName: true } } } },
        assignedTo: { select: { id: true, generalInfo: { select: { fullName: true } } } },
        followUps: {
          orderBy: { scheduledDate: 'desc' },
          take: 15,
          select: { id: true, scheduledDate: true, scheduledTime: true, remarks: true, status: true, createdAt: true },
        },
        callLogs: {
          orderBy: { callTime: 'desc' },
          take: 15,
          select: { id: true, callTime: true, duration: true, callStatus: true, agentNumber: true, recordingUrl: true },
        },
      },
    });

    interface EnrichedCrmLeadMatch {
      id: string;
      name: string;
      phone: string;
      email?: string;
      status: string;
      campaignId?: string;
      campaignName?: string;
      projectName?: string;
      telecallerName?: string;
      assignedToName?: string;
      leadSource?: string;
      createdAt: Date;
      lastCallAt?: Date | null;
      notInterestedReason?: string | null;
      notInterestedRemark?: string | null;
      deletedAt?: Date | null;
      latestFollowUp?: { scheduledDate: Date; scheduledTime?: string | null; remarks?: string | null; status?: string | null } | null;
      followUps?: any[];
      callLogs?: any[];
      leadEventHistory?: any[];
      transferHistory?: any[];
      customFields: Record<string, any>;
    }

    const dbPhoneMap = new Map<string, EnrichedCrmLeadMatch>();
    const dbEmailMap = new Map<string, EnrichedCrmLeadMatch>();

    for (const el of existingLeads) {
      const cf = (el.customFields as Record<string, any>) || {};
      const elCc = cf.countryCode || cf.CountryCode || cf.isd || cf.isdCode || '';
      const norm = normalizePhoneWithCountryCode(el.phone, elCc);
      const key = norm.dedupeKey;
      const isTargetCamp = el.campaignId === targetCampaignId;
      const events = Array.isArray(cf.leadEventHistory) ? cf.leadEventHistory : [];
      const transfers = Array.isArray(cf.transferHistory) ? cf.transferHistory : [];
      const leadMatch: EnrichedCrmLeadMatch = {
        id: el.id,
        name: el.name || 'Unnamed',
        phone: norm.e164 || el.phone || '',
        status: String(el.status || 'NOT_STARTED'),
        campaignId: el.campaignId || undefined,
        campaignName: el.campaign?.name,
        projectName: el.campaign?.project?.name,
        telecallerName: el.telecaller?.generalInfo?.fullName,
        assignedToName: el.assignedTo?.generalInfo?.fullName,
        leadSource: el.leadSource || undefined,
        createdAt: el.createdAt,
        lastCallAt: el.lastCallAt,
        notInterestedReason: el.notInterestedReason,
        notInterestedRemark: el.notInterestedRemark,
        latestFollowUp: el.followUps?.[0] || null,
        followUps: el.followUps || [],
        callLogs: el.callLogs || [],
        leadEventHistory: events,
        transferHistory: transfers,
        customFields: cf,
      };

      if (key && !this._isDummyOrPlaceholderPhone(norm.nationalNumber)) {
        // If not mapped yet, or if this lead belongs to the target campaign, store/override it
        if (!dbPhoneMap.has(key) || isTargetCamp) {
          dbPhoneMap.set(key, leadMatch);
        }
      }
      const elEmail = String(cf.email || cf.Email || cf.Email_Id || cf.email_id || '').trim().toLowerCase();
      if (elEmail && elEmail.includes('@')) {
        leadMatch.email = elEmail;
        if (!dbEmailMap.has(elEmail) || isTargetCamp) {
          dbEmailMap.set(elEmail, leadMatch);
        }
      }
    }

    const seenInSheetPhones = new Map<string, { rowIdx: number; name: string; rowData: Record<string, any> }>();
    const seenInSheetEmails = new Map<string, { rowIdx: number; name: string; rowData: Record<string, any> }>();
    const duplicateList: Array<{
      rowNumber: number;
      name: string;
      phone: string;
      email?: string;
      duplicateType: 'EXISTING_IN_CRM' | 'DUPLICATE_IN_SHEET';
      isSameCampaign: boolean;
      campaignName?: string;
      telecallerName?: string;
      details: string;
      defaultAction: 'SKIP' | 'UPDATE' | 'KEEP';
      existingLead?: any;
      incomingRow?: Record<string, any>;
      priorRow?: { rowNumber: number; name: string; incomingRow?: Record<string, any> };
    }> = [];

    rows.forEach((row, idx) => {
      let phone = '';
      let name = '';
      let email = '';
      let countryCode = '';

      for (const [h, v] of Object.entries(row)) {
        const lower = h.toLowerCase().trim();
        const strVal = this._excelCellToString(v);
        if (!strVal) continue;
        if (this._excelIsPhoneHeader(lower) && !phone) {
          phone = strVal;
        }
        if (this._excelIsNameHeader(lower) && !name) {
          name = strVal;
        }
        if (this._excelIsEmailHeader(lower) && !email && strVal.includes('@')) {
          email = strVal.trim().toLowerCase();
        }
        if (this._excelIsCountryCodeHeader(lower) && !countryCode) {
          countryCode = strVal;
        }
      }

      const norm = normalizePhoneWithCountryCode(phone, countryCode);
      const phoneKey = norm.dedupeKey;
      const isDummyPhone = this._isDummyOrPlaceholderPhone(norm.nationalNumber);

      let isDuplicateFound = false;

      // 1. Phone number deduplication with Country Code awareness
      if (phoneKey && !isDummyPhone && norm.nationalNumber.length >= 7) {
        if (seenInSheetPhones.has(phoneKey)) {
          const prior = seenInSheetPhones.get(phoneKey)!;
          const sameName = prior.name.toLowerCase().trim() === (name || '').toLowerCase().trim();
          duplicateList.push({
            rowNumber: idx + 1,
            name: name || 'Unnamed Lead',
            phone: norm.e164 || phone,
            email,
            duplicateType: 'DUPLICATE_IN_SHEET',
            isSameCampaign: true,
            details: sameName
              ? `Duplicate of Row #${prior.rowIdx + 1} ("${prior.name || 'Unnamed'}") in this sheet`
              : `Shared phone (${norm.e164 || phone}) with Row #${prior.rowIdx + 1} ("${prior.name || 'Unnamed'}") - Different name`,
            defaultAction: 'SKIP',
            incomingRow: row,
            priorRow: {
              rowNumber: prior.rowIdx + 1,
              name: prior.name,
              incomingRow: prior.rowData,
            },
          });
          isDuplicateFound = true;
        } else if (dbPhoneMap.has(phoneKey)) {
          const match = dbPhoneMap.get(phoneKey)!;
          const isSameCamp = match.campaignId === targetCampaignId;
          const callerInfo = match.telecallerName ? ` (Telecaller: ${match.telecallerName})` : '';
          const campInfo = match.campaignName ? ` [${match.campaignName}]` : '';
          duplicateList.push({
            rowNumber: idx + 1,
            name: name || 'Unnamed Lead',
            phone: norm.e164 || phone,
            email,
            duplicateType: 'EXISTING_IN_CRM',
            isSameCampaign: isSameCamp,
            campaignName: match.campaignName,
            telecallerName: match.telecallerName,
            details: isSameCamp
              ? `Already in this campaign: "${match.name}"${callerInfo}`
              : `Already in CRM${campInfo}: "${match.name}"${callerInfo}`,
            defaultAction: 'SKIP',
            existingLead: {
              id: match.id,
              name: match.name,
              phone: match.phone,
              email: match.email,
              status: match.status,
              campaignId: match.campaignId,
              campaignName: match.campaignName,
              projectName: match.projectName,
              telecallerName: match.telecallerName,
              assignedToName: match.assignedToName,
              leadSource: match.leadSource,
              createdAt: match.createdAt,
              lastCallAt: match.lastCallAt,
              notInterestedReason: match.notInterestedReason,
              notInterestedRemark: match.notInterestedRemark,
              deletedAt: match.deletedAt,
              latestFollowUp: match.latestFollowUp,
              followUps: match.followUps,
              callLogs: match.callLogs,
              leadEventHistory: match.leadEventHistory,
              transferHistory: match.transferHistory,
              customFields: match.customFields,
            },
            incomingRow: row,
          });
          seenInSheetPhones.set(phoneKey, { rowIdx: idx, name, rowData: row });
          isDuplicateFound = true;
        } else {
          seenInSheetPhones.set(phoneKey, { rowIdx: idx, name, rowData: row });
        }
      }

      // 2. Email deduplication (catches duplicates even if phone was missed or alternate)
      if (!isDuplicateFound && email && email.includes('@')) {
        if (seenInSheetEmails.has(email)) {
          const prior = seenInSheetEmails.get(email)!;
          duplicateList.push({
            rowNumber: idx + 1,
            name: name || 'Unnamed Lead',
            phone,
            email,
            duplicateType: 'DUPLICATE_IN_SHEET',
            isSameCampaign: true,
            details: `Duplicate email (${email}) with Row #${prior.rowIdx + 1} in this sheet`,
            defaultAction: 'SKIP',
            incomingRow: row,
            priorRow: {
              rowNumber: prior.rowIdx + 1,
              name: prior.name,
              incomingRow: prior.rowData,
            },
          });
        } else if (dbEmailMap.has(email)) {
          const match = dbEmailMap.get(email)!;
          const isSameCamp = match.campaignId === targetCampaignId;
          const callerInfo = match.telecallerName ? ` (Telecaller: ${match.telecallerName})` : '';
          const campInfo = match.campaignName ? ` [${match.campaignName}]` : '';
          duplicateList.push({
            rowNumber: idx + 1,
            name: name || 'Unnamed Lead',
            phone,
            email,
            duplicateType: 'EXISTING_IN_CRM',
            isSameCampaign: isSameCamp,
            campaignName: match.campaignName,
            telecallerName: match.telecallerName,
            details: isSameCamp
              ? `Already in this campaign by email: "${match.name}"${callerInfo}`
              : `Already in CRM${campInfo} by email: "${match.name}"${callerInfo}`,
            defaultAction: 'SKIP',
            existingLead: {
              id: match.id,
              name: match.name,
              phone: match.phone,
              email: match.email,
              status: match.status,
              campaignId: match.campaignId,
              campaignName: match.campaignName,
              projectName: match.projectName,
              telecallerName: match.telecallerName,
              assignedToName: match.assignedToName,
              leadSource: match.leadSource,
              createdAt: match.createdAt,
              lastCallAt: match.lastCallAt,
              notInterestedReason: match.notInterestedReason,
              notInterestedRemark: match.notInterestedRemark,
              deletedAt: match.deletedAt,
              latestFollowUp: match.latestFollowUp,
              followUps: match.followUps,
              callLogs: match.callLogs,
              leadEventHistory: match.leadEventHistory,
              transferHistory: match.transferHistory,
              customFields: match.customFields,
            },
            incomingRow: row,
          });
          seenInSheetEmails.set(email, { rowIdx: idx, name, rowData: row });
        } else {
          seenInSheetEmails.set(email, { rowIdx: idx, name, rowData: row });
        }
      }
    });

    // Detect scheduled follow-up headers
    let detectedFollowUpDateHeader: string | undefined;
    let detectedFollowUpTimeHeader: string | undefined;
    let detectedFollowUpRemarksHeader: string | undefined;

    for (const h of orderedHeaders) {
      const lower = h.toLowerCase().trim();
      if (!detectedFollowUpDateHeader && this._excelIsFollowUpDateHeader(lower)) {
        detectedFollowUpDateHeader = h;
      }
      if (!detectedFollowUpTimeHeader && this._excelIsFollowUpTimeHeader(lower)) {
        detectedFollowUpTimeHeader = h;
      }
      if (!detectedFollowUpRemarksHeader && this._excelIsFollowUpRemarksHeader(lower)) {
        detectedFollowUpRemarksHeader = h;
      }
    }

    const followUpPreviewList: Array<{
      rowNumber: number;
      leadName: string;
      phone: string;
      scheduledDate: string;
      scheduledTime: string;
      remarks: string;
      enabled: boolean;
    }> = [];

    if (detectedFollowUpDateHeader) {
      rows.forEach((row, idx) => {
        const rawDateVal = row[detectedFollowUpDateHeader!];
        const parsedDate = this._parseExcelDate(rawDateVal);
        if (!parsedDate) return;

        const dateStr = parsedDate.toISOString().split('T')[0];
        let timeStr = '10:00';
        if (detectedFollowUpTimeHeader && row[detectedFollowUpTimeHeader]) {
          timeStr = this._parseExcelTime(row[detectedFollowUpTimeHeader]);
        } else if (typeof rawDateVal === 'string' && rawDateVal.includes(':')) {
          timeStr = this._parseExcelTime(rawDateVal);
        }

        let remStr = '';
        if (detectedFollowUpRemarksHeader && row[detectedFollowUpRemarksHeader]) {
          remStr = this._excelCellToString(row[detectedFollowUpRemarksHeader]);
        } else {
          for (const [h, v] of Object.entries(row)) {
            if (this._excelIsRemarksHeader(h.toLowerCase().trim()) && v) {
              remStr = this._excelCellToString(v);
              break;
            }
          }
        }

        let name = '';
        let phone = '';
        for (const [h, v] of Object.entries(row)) {
          const lower = h.toLowerCase().trim();
          const strVal = this._excelCellToString(v);
          if (!name && this._excelIsNameHeader(lower)) name = strVal;
          if (!phone && this._excelIsPhoneHeader(lower)) phone = strVal;
        }

        followUpPreviewList.push({
          rowNumber: idx + 1,
          leadName: name || `Lead #${idx + 1}`,
          phone: phone || '',
          scheduledDate: dateStr,
          scheduledTime: timeStr,
          remarks: remStr || '',
          enabled: true,
        });
      });
    }

    // Fetch active employees to dynamically preview Allocated To & Assigned To matches
    const activeEmployees = await prisma.employee.findMany({
      where: { status: 'ACTIVE' },
      include: { generalInfo: true, user: true },
    });
    const empMatcher = this._buildExcelEmployeeMatcher(activeEmployees);

    const explicitAllocatedHeader = options?.allocatedHeader?.trim() || '';
    const explicitAssignedHeader = options?.assignedHeader?.trim() || '';
    const detectedAllocatedHeader =
      explicitAllocatedHeader ||
      orderedHeaders.find((h) => this._excelIsAllocatedHeader(h.toLowerCase().trim())) ||
      null;
    const detectedAssignedHeader =
      explicitAssignedHeader ||
      orderedHeaders.find((h) => this._excelIsAssignedHeader(h.toLowerCase().trim())) ||
      null;

    const resolveRowStaff = (r: Record<string, any>) => {
      let allocRaw = explicitAllocatedHeader ? this._excelCellToString(r[explicitAllocatedHeader]) : '';
      let assignRaw = explicitAssignedHeader ? this._excelCellToString(r[explicitAssignedHeader]) : '';
      let assignWasAssisted = explicitAssignedHeader
        ? explicitAssignedHeader.toLowerCase().includes('assisted')
        : false;
      for (const h of orderedHeaders) {
        const lower = h.toLowerCase().trim();
        const val = this._excelCellToString(r[h]);
        if (!val) continue;
        if (!explicitAllocatedHeader && !allocRaw && this._excelIsAllocatedHeader(lower)) {
          allocRaw = val;
        }
        if (!explicitAssignedHeader && this._excelIsAssignedHeader(lower)) {
          // Prefer explicit Assisted By / Assigned To
          if (!assignRaw || lower.includes('assisted') || lower.includes('assigned')) {
            assignRaw = val;
            assignWasAssisted = lower.includes('assisted');
          }
        }
      }
      const allocMatch = allocRaw ? empMatcher.resolve(allocRaw) : null;
      const assignMatch = assignRaw ? empMatcher.resolve(assignRaw) : null;

      // Backwards compatibility: single "Assigned To" / "Manager" column without Attended/Telecaller
      const effectiveAllocMatch =
        allocMatch || (!explicitAllocatedHeader && !allocRaw && assignMatch && !assignWasAssisted ? assignMatch : null);
      const effectiveAllocRaw = allocRaw || (!explicitAllocatedHeader && !allocRaw && !assignWasAssisted ? assignRaw : '');

      return {
        allocRaw: effectiveAllocRaw,
        allocMatch: effectiveAllocMatch,
        assignRaw,
        assignMatch,
      };
    };

    let totalMatchedAllocated = 0;
    let totalMatchedAssigned = 0;
    const unmatchedSet = new Set<string>();
    const matchCountMap = new Map<string, { excelName: string; employeeId: number; fullName: string; role: string; count: number }>();

    for (const r of rows) {
      const staff = resolveRowStaff(r);
      if (staff.allocMatch) {
        totalMatchedAllocated++;
        const k = `ALLOC:${staff.allocMatch.employeeId}:${staff.allocRaw.toLowerCase()}`;
        const existingEntry = matchCountMap.get(k);
        if (existingEntry) {
          existingEntry.count++;
        } else {
          matchCountMap.set(k, {
            excelName: staff.allocRaw,
            employeeId: staff.allocMatch.employeeId,
            fullName: staff.allocMatch.fullName,
            role: 'ALLOCATED',
            count: 1,
          });
        }
      } else if (staff.allocRaw) {
        unmatchedSet.add(staff.allocRaw);
      }

      if (staff.assignMatch) {
        totalMatchedAssigned++;
        const k = `ASSIGN:${staff.assignMatch.employeeId}:${staff.assignRaw.toLowerCase()}`;
        const existingEntry = matchCountMap.get(k);
        if (existingEntry) {
          existingEntry.count++;
        } else {
          matchCountMap.set(k, {
            excelName: staff.assignRaw,
            employeeId: staff.assignMatch.employeeId,
            fullName: staff.assignMatch.fullName,
            role: 'ASSIGNED',
            count: 1,
          });
        }
      } else if (staff.assignRaw) {
        unmatchedSet.add(staff.assignRaw);
      }
    }

    // Preview first 10 rows
    const previewRows = rows.slice(0, 10).map((r, i) => {
      const staff = resolveRowStaff(r);
      const sanitized: Record<string, string> = {
        _rowNumber: String(i + 1),
        _allocatedToId: staff.allocMatch ? String(staff.allocMatch.employeeId) : '',
        _allocatedToName: staff.allocMatch ? staff.allocMatch.fullName : '',
        _allocatedSourceValue: staff.allocRaw,
        _assignedToId: staff.assignMatch ? String(staff.assignMatch.employeeId) : '',
        _assignedToName: staff.assignMatch ? staff.assignMatch.fullName : '',
        _assignedSourceValue: staff.assignRaw,
      };
      for (const h of orderedHeaders) {
        sanitized[h] = this._excelCellToString(r[h]);
      }
      return sanitized;
    });

    return {
      sheetNames,
      activeSheet: activeSheetName,
      totalRows: rows.length,
      destination: {
        campaignId: targetCampaignId,
        campaignName: targetCampaign?.name || 'Default Pre-Sales Campaign',
        campaignCode: targetCampaign?.code || 'DEFAULT',
        projectName: targetCampaign?.project?.name || 'NB Infra Projects',
        scope: campaignScope,
      },
      headers,
      duplicates: {
        duplicateCount: duplicateList.length,
        duplicateList: duplicateList.slice(0, 100),
      },
      followUpInfo: {
        detected: followUpPreviewList.length > 0,
        totalDetectedCount: followUpPreviewList.length,
        dateHeader: detectedFollowUpDateHeader,
        timeHeader: detectedFollowUpTimeHeader,
        remarksHeader: detectedFollowUpRemarksHeader,
        previewList: followUpPreviewList,
      },
      allocationSummary: {
        totalMatchedAllocated,
        totalMatchedAssigned,
        detectedAllocatedHeader,
        detectedAssignedHeader,
        matchedEmployees: Array.from(matchCountMap.values()),
        unmatchedNames: Array.from(unmatchedSet),
      },
      previewRows,
      validRowsCount: Math.max(0, rows.length - duplicateList.length),
    };
  },

  async importExcelLeads(
    fileBuffer: Buffer,
    createdById?: string,
    telecallerId?: number,
    campaignId?: string,
    scope: string = 'NB_DEVELOPER',
    subOrganization?: string | null,
    options?: {
      assignmentMode?: 'SPECIFIC' | 'ROUND_ROBIN' | 'UNASSIGNED';
      assignedTelecallerIds?: number[];
      skipDuplicates?: boolean;
      fileName?: string;
      sheetName?: string;
      allocatedHeader?: string;
      assignedHeader?: string;
      selectedHeaders?: string[];
      excludedRowNumbers?: number[];
      keepRowNumbers?: number[];
      updateRowNumbers?: number[];
      scheduleFollowUps?: boolean;
      customFollowUps?: Array<{
        rowNumber: number;
        scheduledDate: string;
        scheduledTime?: string;
      remindBeforeMinutes?: number | null;
        remarks?: string;
        enabled?: boolean;
      }>;
    },
  ) {
    const workbook = xlsx.read(fileBuffer, { type: 'buffer' });
    const targetSheetName = options?.sheetName && workbook.SheetNames.includes(options.sheetName)
      ? options.sheetName
      : workbook.SheetNames[0];
    const worksheet = workbook.Sheets[targetSheetName];
    const rows: Array<Record<string, any>> = xlsx.utils.sheet_to_json(worksheet, { defval: '' });

    if (!rows || rows.length === 0) {
      return { count: 0, message: 'No rows found in Excel sheet' };
    }

    const defaultCamp = await this.ensureDefaultCampaign('PRE_SALES', scope);
    const targetCampaignId = campaignId || defaultCamp.id;

    const targetCampaign = await prisma.crmCampaign.findUnique({
      where: { id: targetCampaignId },
      include: { project: true },
    });
    const campaignScope = targetCampaign?.scope || scope;

    // Campaign columns — Excel stays bifurcated for most headers.
    // Remarks/Notes/Comments synonyms always collapse into canonical `Notes`.
    const allowedHeadersSet =
      options?.selectedHeaders && options.selectedHeaders.length > 0
        ? new Set(options.selectedHeaders.map((h) => h.trim().toLowerCase()))
        : null;

    const cols = await this.getColumns('PRE_SALES', targetCampaignId, campaignScope);
    const colMap: Record<string, string> = {};
    const existingKeys = new Set(cols.map((c) => c.columnKey));
    for (const c of cols) {
      colMap[c.label.toLowerCase().trim()] = c.columnKey;
      colMap[c.columnKey.toLowerCase().trim()] = c.columnKey;
      colMap[c.columnKey.replace(/_/g, ' ').toLowerCase().trim()] = c.columnKey;
    }

    // Ensure canonical Notes column exists so Remarks/Comments never land in a dead field
    if (!existingKeys.has('Notes')) {
      const maxOrder = cols.reduce((m, c) => Math.max(m, c.displayOrder || 0), 0);
      await prisma.crmColumnConfig.create({
        data: {
          scope: campaignScope,
          module: 'PRE_SALES',
          campaignId: targetCampaignId,
          columnKey: 'Notes',
          label: 'Remarks / Notes',
          dataType: 'TEXT',
          isRequired: false,
          isSystem: false,
          isVisibleInTable: true,
          displayOrder: maxOrder + 1,
          isActive: true,
        },
      });
      existingKeys.add('Notes');
      colMap['notes'] = 'Notes';
      colMap['remarks / notes'] = 'Notes';
      colMap['remarks'] = 'Notes';
      colMap['remark'] = 'Notes';
      colMap['comments'] = 'Notes';
      colMap['comment'] = 'Notes';
    } else {
      // Always alias common remarks headers onto Notes when present
      for (const alias of [
        'remarks',
        'remark',
        'notes',
        'note',
        'comments',
        'comment',
        'remarks / notes',
        'remark / notes',
        'remarks notes',
        'additional remarks',
        'additional notes',
        'call notes',
        'call remarks',
        'observation',
        'observations',
        'feedback',
      ]) {
        colMap[alias] = 'Notes';
      }
    }

    // Discover headers from sheet → register as campaign columns when new
    const sheetHeaders = new Set<string>();
    for (const row of rows) {
      for (const h of Object.keys(row)) {
        if (String(h || '').trim()) sheetHeaders.add(String(h).trim());
      }
    }
    let displayOrder = Math.max(cols.length, existingKeys.size);
    for (const header of sheetHeaders) {
      const lower = header.toLowerCase().trim();
      if (allowedHeadersSet && !allowedHeadersSet.has(lower)) {
        continue;
      }
      if (colMap[lower]) continue;

      // Remarks synonyms → Notes (never create a separate Remarks column)
      if (this._excelIsRemarksHeader(lower)) {
        colMap[lower] = 'Notes';
        continue;
      }

      const excelKey = this.normalizeHeaderKey(header);
      if (!excelKey || existingKeys.has(excelKey)) {
        if (excelKey) colMap[lower] = excelKey;
        continue;
      }
      // Keep Excel header as its own column — do not collapse into Manual defaults
      await prisma.crmColumnConfig.create({
        data: {
          scope: campaignScope,
          module: 'PRE_SALES',
          campaignId: targetCampaignId,
          columnKey: excelKey,
          label: header,
          dataType: this._excelIsPhoneHeader(lower)
            ? 'PHONE'
            : lower.includes('email')
              ? 'EMAIL'
              : lower.includes('date')
                ? 'DATE'
                : 'TEXT',
          isRequired: false,
          isSystem: false,
          isVisibleInTable: true,
          displayOrder: ++displayOrder,
          isActive: true,
        },
      });
      existingKeys.add(excelKey);
      colMap[lower] = excelKey;
      colMap[excelKey.toLowerCase()] = excelKey;
    }

    // Pre-fetch active employees to dynamically match Allocated To & Assigned To columns in Excel
    const activeEmployees = await prisma.employee.findMany({
      where: { status: 'ACTIVE' },
      include: { generalInfo: true, user: true },
    });
    const empMatcher = this._buildExcelEmployeeMatcher(activeEmployees);

    const shouldSkipDuplicates = options?.skipDuplicates !== false;
    let skippedDuplicatesCount = 0;
    const existingPhonesSet = new Set<string>();
    const existingEmailsSet = new Set<string>();

    if (shouldSkipDuplicates) {
      const existingLeads = await prisma.crmLead.findMany({
        where: {
          campaignId: targetCampaignId,
          isDeleted: false,
        },
        select: { phone: true, customFields: true },
      });
      for (const el of existingLeads) {
        const cf = (el.customFields as Record<string, any>) || {};
        const elCc = cf.countryCode || cf.CountryCode || cf.isd || cf.isdCode || '';
        const norm = normalizePhoneWithCountryCode(el.phone, elCc);
        const key = norm.dedupeKey;
        if (key && !this._isDummyOrPlaceholderPhone(norm.nationalNumber)) {
          existingPhonesSet.add(key);
        }
        const elEmail = String(cf.email || cf.Email || cf.Email_Id || cf.email_id || '').trim().toLowerCase();
        if (elEmail && elEmail.includes('@')) {
          existingEmailsSet.add(elEmail);
        }
      }
    }

    const excludedRowsSet =
      options?.excludedRowNumbers && options.excludedRowNumbers.length > 0
        ? new Set(options.excludedRowNumbers)
        : null;
    const keepRowsSet =
      options?.keepRowNumbers && options.keepRowNumbers.length > 0
        ? new Set(options.keepRowNumbers)
        : null;
    const updateRowsSet =
      options?.updateRowNumbers && options.updateRowNumbers.length > 0
        ? new Set(options.updateRowNumbers)
        : null;

    let updatedCount = 0;

    const importBatchId = crypto.randomUUID();
    const importedAt = new Date().toISOString();
    const importFileName = options?.fileName || targetSheetName || 'excel-import.xlsx';

    // Follow-up detection and custom follow-up mapping
    let detectedFollowUpDateHeader: string | undefined;
    let detectedFollowUpTimeHeader: string | undefined;
    let detectedFollowUpRemarksHeader: string | undefined;

    for (const h of sheetHeaders) {
      const lower = h.toLowerCase().trim();
      if (!detectedFollowUpDateHeader && this._excelIsFollowUpDateHeader(lower)) {
        detectedFollowUpDateHeader = h;
      }
      if (!detectedFollowUpTimeHeader && this._excelIsFollowUpTimeHeader(lower)) {
        detectedFollowUpTimeHeader = h;
      }
      if (!detectedFollowUpRemarksHeader && this._excelIsFollowUpRemarksHeader(lower)) {
        detectedFollowUpRemarksHeader = h;
      }
    }

    const followUpMap = new Map<number, { scheduledDate: string; scheduledTime?: string; remarks?: string; enabled: boolean }>();
    if (options?.customFollowUps && options.customFollowUps.length > 0) {
      for (const fu of options.customFollowUps) {
        if (fu && fu.rowNumber && fu.enabled !== false) {
          followUpMap.set(fu.rowNumber, {
            scheduledDate: fu.scheduledDate,
            scheduledTime: fu.scheduledTime,
            remarks: fu.remarks,
            enabled: true,
          });
        }
      }
    }

    let insertedCount = 0;
    const leadsToInsert: any[] = [];
    const importedLeadsForNotify: Array<{
      leadId: string;
      leadName?: string | null;
      phone?: string | null;
      telecallerEmployeeId?: number | null;
      campaignName?: string | null;
    }> = [];
    const seenInSheetPhones = new Set<string>();
    const seenInSheetEmails = new Set<string>();

    for (let idx = 0; idx < rows.length; idx++) {
      const row = rows[idx];
      const rowNumber = idx + 1;

      // 1. If user explicitly chose to exclude this duplicate row from preview, skip it!
      if (excludedRowsSet && excludedRowsSet.has(rowNumber)) {
        skippedDuplicatesCount++;
        continue;
      }

      let customFields: Record<string, any> = {
        isExcelImport: true,
        isManual: false,
        leadSourceType: 'Excel Import',
        importBatchId,
        importedAt,
        importFileName,
      };
      let phone = '';
      let name = '';
      let email = '';
      let countryCode = '';
      let phoneScore = -1;
      let nameScore = -1;
      let allocatedHeaderValue = options?.allocatedHeader?.trim()
        ? this._excelCellToString(row[options.allocatedHeader.trim()])
        : '';
      let assignedHeaderValue = options?.assignedHeader?.trim()
        ? this._excelCellToString(row[options.assignedHeader.trim()])
        : '';
      let assignedWasAssisted = options?.assignedHeader?.trim()
        ? options.assignedHeader.toLowerCase().includes('assisted')
        : false;
      let statusHeaderValue = '';
      let reasonHeaderValue = '';
      let prospectHeaderValue = '';

      for (const [header, val] of Object.entries(row)) {
        const cleanHeader = header.trim();
        if (!cleanHeader) continue;
        const lowerHeader = cleanHeader.toLowerCase().trim();
        // Exact campaign alias OR Excel-normalized key (bifurcated from Manual defaults)
        let mappedKey =
          colMap[lowerHeader] || this.normalizeHeaderKey(cleanHeader) || lowerHeader.replace(/[^a-z0-9_]/g, '_');
        // Force remarks synonyms onto Notes even if a stale Remarks column exists
        if (this._excelIsRemarksHeader(lowerHeader)) {
          mappedKey = 'Notes';
        }
        const strVal = this._excelCellToString(val);

        if (this._excelIsCountryCodeHeader(lowerHeader) && !countryCode) {
          countryCode = strVal;
        }

        if (this._excelIsPhoneHeader(lowerHeader)) {
          const score =
            /^(phone|mobile|mobile no|mobile_no|mobile number|phone number|whatsapp)$/.test(lowerHeader)
              ? 3
              : lowerHeader.includes('mobile') || lowerHeader.includes('phone')
                ? 2
                : 1;
          if (score >= phoneScore) {
            phone = strVal;
            phoneScore = score;
          }
        }
        if (this._excelIsNameHeader(lowerHeader)) {
          const score =
            /^(name|client name|customer name|full name|lead name)$/.test(lowerHeader) ? 3 : 2;
          if (score >= nameScore) {
            name = strVal;
            nameScore = score;
          }
        }

        if (this._excelIsEmailHeader(lowerHeader) && strVal.includes('@') && !email) {
          email = strVal.trim().toLowerCase();
        }

        if (!options?.allocatedHeader?.trim() && !allocatedHeaderValue && this._excelIsAllocatedHeader(lowerHeader) && strVal) {
          allocatedHeaderValue = strVal;
        }

        if (this._excelIsStatusHeader(lowerHeader) && strVal && !statusHeaderValue) {
          statusHeaderValue = strVal;
        }
        if ((lowerHeader === 'reason' || lowerHeader === 'sub status' || lowerHeader === 'sub_status') && strVal && !reasonHeaderValue) {
          reasonHeaderValue = strVal;
        }
        if ((lowerHeader === 'prospect' || lowerHeader === 'priority' || lowerHeader === 'lead status') && strVal && !prospectHeaderValue) {
          prospectHeaderValue = strVal;
        }

        if (!options?.assignedHeader?.trim() && this._excelIsAssignedHeader(lowerHeader) && strVal) {
          if (!assignedHeaderValue || lowerHeader.includes('assisted') || lowerHeader.includes('assigned')) {
            assignedHeaderValue = strVal;
            assignedWasAssisted = lowerHeader.includes('assisted');
          }
        }

        // Only store in customFields if header is allowed/selected
        if (!allowedHeadersSet || allowedHeadersSet.has(lowerHeader)) {
          if (!strVal) {
            customFields[mappedKey] = strVal;
            continue;
          }
          customFields[mappedKey] = strVal;
          // Mirror onto Notes so UI/export always find remarks
          if (mappedKey === 'Notes') {
            customFields.Notes = strVal;
            customFields.Remarks = strVal;
          }
        }
      }

      // Fallbacks from common excel keys already stored
      if (!phone) {
        phone = String(
          customFields.Phone ||
            customFields.Mobile ||
            customFields.Mobile_No ||
            customFields.Mobile_Number ||
            customFields.Number ||
            customFields.Contact_No ||
            '',
        ).trim();
      }
      if (!countryCode) {
        countryCode = String(
          customFields.CountryCode ||
            customFields.countryCode ||
            customFields.country_code ||
            customFields.isd ||
            customFields.ISD ||
            '',
        ).trim();
      }
      if (!name) {
        name = String(
          customFields.Name ||
            customFields.Client_Name ||
            customFields.Customer_Name ||
            customFields.Full_Name ||
            '',
        ).trim();
      }
      if (!email && customFields.Email) {
        const em = String(customFields.Email).trim().toLowerCase();
        if (em.includes('@')) email = em;
      }

      if (phone || name || email) {
        const norm = normalizePhoneWithCountryCode(phone, countryCode);
        const phoneKey = norm.dedupeKey;
        const isDummyPhone = this._isDummyOrPlaceholderPhone(norm.nationalNumber);

        // If user explicitly chose to KEEP this row in the preview (with Right tick), bypass deduplication!
        const isExplicitlyKept = keepRowsSet && keepRowsSet.has(rowNumber);
        const isExplicitlyUpdated = updateRowsSet && updateRowsSet.has(rowNumber);

        if (isExplicitlyUpdated) {
          const searchPhone = norm.nationalNumber || phone;
          if (searchPhone || email) {
            const phoneFilter = searchPhone && searchPhone.length >= 7 ? searchPhone.slice(-10) : searchPhone;
            let existing = await prisma.crmLead.findFirst({
              where: {
                campaignId: targetCampaignId,
                isDeleted: false,
                ...(phoneFilter ? { phone: { contains: phoneFilter } } : {}),
              },
            });
            if (!existing && phoneFilter) {
              existing = await prisma.crmLead.findFirst({
                where: {
                  scope: campaignScope,
                  isDeleted: false,
                  phone: { contains: phoneFilter },
                },
              });
            }
            if (existing) {
              const currentCustom = (existing.customFields as Record<string, any>) || {};
              const mergedCustom = { ...currentCustom };
              const addedFields: string[] = [];

              for (const [k, v] of Object.entries(customFields)) {
                if (v !== null && v !== undefined && String(v).trim() !== '') {
                  const existingVal = mergedCustom[k];
                  if (existingVal === null || existingVal === undefined || String(existingVal).trim() === '') {
                    mergedCustom[k] = v;
                    addedFields.push(k);
                  } else if (String(existingVal).trim() !== String(v).trim()) {
                    mergedCustom[k] = v;
                    addedFields.push(k);
                  }
                }
              }

              // Also preserve email / countryCode if existing didn't have it
              if (email && (!currentCustom.email && !currentCustom.Email)) {
                mergedCustom.email = email;
                addedFields.push('email');
              }
              if (countryCode && !mergedCustom.countryCode) {
                mergedCustom.countryCode = countryCode;
              }

              // Append audit trail to leadEventHistory
              const events = Array.isArray(mergedCustom.leadEventHistory) ? [...mergedCustom.leadEventHistory] : [];
              const fieldSummary = addedFields.length > 0 ? addedFields.slice(0, 5).join(', ') : 'fields';
              events.push({
                at: new Date().toISOString(),
                type: 'MERGED_DATA',
                summary: `Merged extra data from Excel import (Row #${rowNumber}): added/updated ${addedFields.length} field(s) (${fieldSummary})`,
                by: createdById || 'SYSTEM',
              });
              mergedCustom.leadEventHistory = events;

              await prisma.crmLead.update({
                where: { id: existing.id },
                data: {
                  name: (name && name.trim()) ? name.trim() : existing.name,
                  customFields: mergedCustom,
                  updatedAt: new Date(),
                },
              });
              updatedCount++;
              continue;
            }
          }
        }

        // When duplicate lead from another campaign is explicitly KEPT to import into current campaign,
        // delete it from that other campaign and import freshly into this campaign!
        if (isExplicitlyKept && (phone || email)) {
          const searchPhone = norm.nationalNumber || phone;
          const phoneFilter = searchPhone && searchPhone.length >= 7 ? searchPhone.slice(-10) : searchPhone;
          const otherCampaignLead = await prisma.crmLead.findFirst({
            where: {
              scope: campaignScope,
              campaignId: { not: targetCampaignId },
              isDeleted: false,
              OR: [
                ...(phoneFilter ? [{ phone: { contains: phoneFilter } }] : []),
                ...(email ? [{ customFields: { path: ['email'], string_contains: email } }] : []),
              ],
            },
            include: {
              campaign: { select: { id: true, name: true } },
            },
          });

          if (otherCampaignLead) {
            const otherCustom = (otherCampaignLead.customFields as Record<string, any>) || {};
            const events = Array.isArray(otherCustom.leadEventHistory) ? [...otherCustom.leadEventHistory] : [];
            events.push({
              at: new Date().toISOString(),
              type: 'MOVED_TO_CAMPAIGN',
              summary: `Moved to campaign "${targetCampaign?.name || targetCampaignId}" via Excel import (Row #${rowNumber}). Deleted from "${otherCampaignLead.campaign?.name || 'Previous Campaign'}".`,
              by: createdById || 'SYSTEM',
            });

            await prisma.crmLead.delete({ where: { id: otherCampaignLead.id } });

            // In new imported lead, link previous lead & campaign
            customFields.transferredFromLeadId = otherCampaignLead.id;
            customFields.transferredFromCampaign = otherCampaignLead.campaign?.name || otherCampaignLead.campaignId;
            customFields = appendLeadEvent(customFields, {
              type: 'IMPORTED_FROM_ANOTHER_CAMPAIGN',
              summary: `Imported into "${targetCampaign?.name || targetCampaignId}" from previous campaign "${otherCampaignLead.campaign?.name || 'Previous'}". (Old lead #${otherCampaignLead.id.slice(0, 8)} deleted).`,
              by: createdById || 'SYSTEM',
              at: new Date().toISOString(),
            });
          }
        }

        if (!isExplicitlyKept && shouldSkipDuplicates) {
          let isDup = false;
          if (phoneKey && !isDummyPhone && norm.nationalNumber.length >= 7) {
            if (seenInSheetPhones.has(phoneKey) || existingPhonesSet.has(phoneKey)) {
              isDup = true;
            } else {
              seenInSheetPhones.add(phoneKey);
              existingPhonesSet.add(phoneKey);
            }
          }
          if (!isDup && email && email.includes('@')) {
            if (seenInSheetEmails.has(email) || existingEmailsSet.has(email)) {
              isDup = true;
            } else {
              seenInSheetEmails.add(email);
              existingEmailsSet.add(email);
            }
          }

          if (isDup) {
            skippedDuplicatesCount++;
            continue;
          }
        } else {
          if (phoneKey && !isDummyPhone && norm.nationalNumber.length >= 7) {
            seenInSheetPhones.add(phoneKey);
            existingPhonesSet.add(phoneKey);
          }
          if (email && email.includes('@')) {
            seenInSheetEmails.add(email);
            existingEmailsSet.add(email);
          }
        }

        if (norm.isStandard) {
          // Standardize stored phone: E.164 for international; for domestic 91, keep input formatting or 10-digit
          phone = norm.countryCode !== '91' ? norm.e164 : (phone.startsWith('+91') ? norm.e164 : norm.nationalNumber);
          customFields.countryCode = norm.countryCode;
        }

        let rowTelecallerId = telecallerId;
        let rowAssignedToId: number | undefined = undefined;

        // Custom allocation options passed from upload dialog (ignore capacity — sticky Excel assignment)
        const stampAlloc = (opts?: { dedicated?: boolean }) => {
          const nowIso = new Date().toISOString();
          customFields.allocatedAt = nowIso;
          customFields.assignedAt = nowIso;
          customFields.skipUntouchedRecovery = true;
          customFields.manualAllocation = true;
          customFields.adminAllocated = true;
          customFields.capacityOverride = true;
          // Full Excel / single-person assignment must never return to Waiting List
          if (
            opts?.dedicated ||
            options?.assignmentMode === 'SPECIFIC' ||
            (options?.assignedTelecallerIds && options.assignedTelecallerIds.length === 1)
          ) {
            customFields.campaignDedicatedAllocation = true;
            customFields.excelDedicatedAllocation = true;
            customFields.dedicatedTelecallerId =
              rowTelecallerId || options?.assignedTelecallerIds?.[0] || null;
          }
        };
        if (options?.assignmentMode === 'ROUND_ROBIN' && options.assignedTelecallerIds && options.assignedTelecallerIds.length > 0) {
          const targetId = options.assignedTelecallerIds[leadsToInsert.length % options.assignedTelecallerIds.length];
          rowTelecallerId = targetId;
          stampAlloc({ dedicated: options.assignedTelecallerIds.length === 1 });
        } else if (options?.assignmentMode === 'SPECIFIC' && options.assignedTelecallerIds && options.assignedTelecallerIds.length > 0) {
          const targetId = options.assignedTelecallerIds[0];
          rowTelecallerId = targetId;
          stampAlloc({ dedicated: true });
        } else if (options?.assignmentMode === 'UNASSIGNED') {
          rowTelecallerId = undefined;
        }

        // Dynamic name matching from Excel columns (Attended By / Telecaller -> Allocated To, Assisted By / Assigned To -> Assigned To)
        if (allocatedHeaderValue && !rowTelecallerId) {
          const matched = empMatcher.resolve(allocatedHeaderValue);
          if (matched) {
            rowTelecallerId = matched.employeeId;
            customFields.attendedByName = matched.fullName;
            stampAlloc();
          }
        }

        if (assignedHeaderValue) {
          const matched = empMatcher.resolve(assignedHeaderValue);
          if (matched) {
            rowAssignedToId = matched.employeeId;
            customFields.assignedToName = matched.fullName;
            if (assignedWasAssisted) {
              customFields.assistedById = matched.employeeId;
              customFields.assistedByName = matched.fullName;
            }
            if (!rowTelecallerId && !allocatedHeaderValue && !assignedWasAssisted && options?.assignmentMode !== 'UNASSIGNED') {
              rowTelecallerId = matched.employeeId;
            }
            stampAlloc();
          } else if (assignedWasAssisted) {
            customFields.assistedByName = assignedHeaderValue;
          }
        }

        // Any Excel row that lands on a telecaller (incl. default telecallerId) must stick.
        if (rowTelecallerId || rowAssignedToId) {
          stampAlloc();
        }

        const arrivedAt = new Date().toISOString();
        customFields.arrivedAt = customFields.arrivedAt || arrivedAt;
        customFields = appendLeadEvent(customFields, {
          type: 'ARRIVED',
          summary: rowTelecallerId
            ? `Excel import allocated to telecaller #${rowTelecallerId}${rowAssignedToId ? ` (Assigned #${rowAssignedToId})` : ''}`
            : rowAssignedToId
              ? `Excel import assigned to #${rowAssignedToId}`
              : 'Excel import (waiting list)',
          by: createdById || 'ADMIN',
          at: arrivedAt,
        });

        const rowStatus = this._excelMapStatus(statusHeaderValue, reasonHeaderValue);
        const rowProspect = this._excelMapProspect(prospectHeaderValue || statusHeaderValue);

        leadsToInsert.push({
          rowNumber,
          rawRow: row,
          data: {
            campaignId: targetCampaignId,
            scope: campaignScope,
            phone: phone || 'N/A',
            name: name || 'Unnamed Lead',
            status: rowStatus,
            ...(rowProspect ? { prospect: rowProspect } : {}),
            customFields,
            leadSource: 'EXCEL',
            telecallerId: rowTelecallerId || null,
            assignedToId: rowAssignedToId || null,
            createdById,
          },
        });
      }
    }

    const campaignProjectName = targetCampaign?.project?.name || (campaignScope === 'NB_FINSERVE' ? 'NB Capital' : 'Legacy Tower');

    let scheduledFollowUpsCount = 0;
    if (leadsToInsert.length > 0) {
      for (const item of leadsToInsert) {
        const createdLead = await prisma.crmLead.create({ data: item.data });
        insertedCount++;

        // Schedule follow-up if requested
        if (options?.scheduleFollowUps === true) {
          let fuData = followUpMap.get(item.rowNumber);
          if (!fuData && detectedFollowUpDateHeader && item.rawRow[detectedFollowUpDateHeader]) {
            const parsedD = this._parseExcelDate(item.rawRow[detectedFollowUpDateHeader]);
            if (parsedD) {
              const dateStr = parsedD.toISOString().split('T')[0];
              const timeStr = detectedFollowUpTimeHeader ? this._parseExcelTime(item.rawRow[detectedFollowUpTimeHeader]) : '10:00';
              const remStr = detectedFollowUpRemarksHeader ? this._excelCellToString(item.rawRow[detectedFollowUpRemarksHeader]) : '';
              fuData = { scheduledDate: dateStr, scheduledTime: timeStr, remarks: remStr, enabled: true };
            }
          }

          if (fuData && fuData.enabled !== false && fuData.scheduledDate) {
            const scheduledD = this._parseExcelDate(fuData.scheduledDate);
            if (scheduledD) {
              const scheduledT = this._parseExcelTime(fuData.scheduledTime || '10:00');
              await prisma.crmFollowUp.create({
                data: {
                  leadId: createdLead.id,
                  scheduledDate: scheduledD,
                  scheduledTime: scheduledT,
                  remarks: fuData.remarks ? String(fuData.remarks).trim() : null,
                  status: 'PENDING',
                  assignedToId: createdLead.telecallerId || createdLead.assignedToId || null,
                  createdById,
                },
              });
              await prisma.crmLead.update({
                where: { id: createdLead.id },
                data: { status: CrmLeadStatus.FOLLOW_UP },
              });
              scheduledFollowUpsCount++;
            }
          }
        }

        // WhatsApp Automation: Auto-welcome message with brochure on Excel imported lead
        whatsappService
          .triggerEvent('LEAD_CREATED', createdLead, {
            projectName: campaignProjectName,
          })
          .catch((err) => console.error('[CRM WhatsApp Hook Error - Excel]:', err));

        importedLeadsForNotify.push({
          leadId: createdLead.id,
          leadName: createdLead.name,
          phone: createdLead.phone,
          telecallerEmployeeId: createdLead.telecallerId,
          campaignName: targetCampaign?.name || null,
        });
      }
    }

    if (importedLeadsForNotify.length > 0) {
      void notifyLeadsBatch(importedLeadsForNotify, {
        scope: campaignScope,
        reason: 'excel',
      });
    }

    const dispatchResult = await this.dispatchWaitingQueue(campaignScope, subOrganization);

    return {
      count: insertedCount,
      updatedCount,
      skippedDuplicates: skippedDuplicatesCount,
      scheduledFollowUpsCount,
      totalRows: rows.length,
      importBatchId: insertedCount > 0 ? importBatchId : null,
      importFileName,
      sheetName: targetSheetName,
      campaignId: targetCampaignId,
      dispatchedCount: dispatchResult.dispatchedCount,
      queuedCount: dispatchResult.remainingQueuedCount,
      message: `${insertedCount} leads imported${updatedCount > 0 ? `, ${updatedCount} existing leads updated` : ''}${skippedDuplicatesCount > 0 ? `, ${skippedDuplicatesCount} duplicates skipped` : ''}. Batch: ${importBatchId.slice(0, 8)}…`,
    };
  },

  async bulkMoveLeadsToBin(
    leadIds: string[],
    userContext?: { userId?: string; employeeId?: number; role?: string },
  ) {
    const ids = [...new Set((leadIds || []).map(String).filter(Boolean))];
    if (!ids.length) throw new Error('No leads selected');
    const roleUpper = String(userContext?.role || '').toUpperCase();
    const isAdmin =
      isAdminRole(userContext?.role) ||
      ['ADMIN', 'SUPER_ADMIN', 'SUPERADMIN', 'SYSTEM_ADMIN', 'ITADMIN'].some((r) =>
        roleUpper.includes(r),
      );
    if (!isAdmin) throw new Error('Only admins can bulk-delete leads');

    let moved = 0;
    const errors: string[] = [];
    for (const id of ids) {
      try {
        await this.moveToBin(id, userContext);
        moved += 1;
      } catch (err: any) {
        errors.push(`${id}: ${err?.message || err}`);
      }
    }
    return { moved, failed: ids.length - moved, errors: errors.slice(0, 10) };
  },

  async bulkMoveLeadsToCampaign(
    input: {
      leadIds: string[];
      targetCampaignId: string;
      preserveAllocation?: boolean;
      syncColumns?: boolean;
      remarks?: string;
      reason?: string;
    },
    userContext?: { userId?: string; employeeId?: number; role?: string; name?: string },
  ) {
    const ids = [...new Set((input.leadIds || []).map(String).filter(Boolean))];
    if (!ids.length) throw new Error('No leads selected');
    const targetCampaignId = String(input.targetCampaignId || '').trim();
    if (!targetCampaignId) throw new Error('Target campaign is required');

    const roleUpper = String(userContext?.role || '').toUpperCase();
    const isAdmin =
      isAdminRole(userContext?.role) ||
      ['ADMIN', 'SUPER_ADMIN', 'SUPERADMIN', 'SYSTEM_ADMIN', 'ITADMIN'].some((r) =>
        roleUpper.includes(r),
      );
    if (!isAdmin) throw new Error('Only admins can move leads across campaigns');

    const targetCampaign = await prisma.crmCampaign.findUnique({
      where: { id: targetCampaignId },
      include: { project: { select: { name: true } } },
    });
    if (!targetCampaign || !targetCampaign.isActive) {
      throw new Error('Target campaign not found or inactive');
    }

    const leads = await prisma.crmLead.findMany({
      where: { id: { in: ids }, isDeleted: false },
      include: { campaign: { select: { id: true, name: true, code: true } } },
    });

    const preserveAllocation = input.preserveAllocation !== false;
    const syncColumns = input.syncColumns !== false;
    const actorLabel =
      userContext?.name ||
      (userContext?.employeeId ? `Employee #${userContext.employeeId}` : null) ||
      userContext?.userId ||
      'ADMIN';

    let syncedColumnsCount = 0;
    if (syncColumns && leads.length > 0) {
      const sourceCampaignIds = [
        ...new Set(leads.map((l) => l.campaignId).filter((cid): cid is string => Boolean(cid && cid !== targetCampaignId))),
      ];
      const existingTargetCols = await prisma.crmColumnConfig.findMany({
        where: { campaignId: targetCampaignId, module: targetCampaign.module || 'PRE_SALES' },
        select: { columnKey: true, displayOrder: true },
      });
      const targetKeys = new Set(existingTargetCols.map((c) => c.columnKey));
      let maxOrder = existingTargetCols.reduce((m, c) => Math.max(m, c.displayOrder || 0), 0);

      if (sourceCampaignIds.length > 0) {
        const sourceCols = await prisma.crmColumnConfig.findMany({
          where: {
            campaignId: { in: sourceCampaignIds },
            module: targetCampaign.module || 'PRE_SALES',
            isActive: true,
          },
          orderBy: { displayOrder: 'asc' },
        });
        for (const sc of sourceCols) {
          if (targetKeys.has(sc.columnKey)) continue;
          await prisma.crmColumnConfig.create({
            data: {
              scope: targetCampaign.scope,
              module: targetCampaign.module || 'PRE_SALES',
              campaignId: targetCampaignId,
              columnKey: sc.columnKey,
              label: sc.label,
              dataType: sc.dataType,
              options: sc.options ?? undefined,
              isRequired: false,
              isSystem: sc.isSystem,
              isVisibleInTable: sc.isVisibleInTable,
              displayOrder: ++maxOrder,
              isActive: true,
            },
          });
          targetKeys.add(sc.columnKey);
          syncedColumnsCount++;
        }
      }
    }

    const now = new Date();
    const nowIso = now.toISOString();
    let movedCount = 0;
    let skippedSameCampaign = 0;

    for (const lead of leads) {
      if (lead.campaignId === targetCampaignId) {
        skippedSameCampaign++;
        continue;
      }

      const prevCf =
        lead.customFields && typeof lead.customFields === 'object'
          ? { ...(lead.customFields as Record<string, any>) }
          : {};
      const fromCampaignName = lead.campaign?.name || 'Unassigned Campaign';
      const moveReason = input.reason || input.remarks || null;

      let nextCf = appendLeadEvent(prevCf, {
        type: 'CAMPAIGN_MOVED',
        summary: `Moved from "${fromCampaignName}" to "${targetCampaign.name}"${moveReason ? ` (${moveReason})` : ''}`,
        by: String(actorLabel),
        at: nowIso,
        meta: {
          fromCampaignId: lead.campaignId,
          fromCampaignName,
          toCampaignId: targetCampaign.id,
          toCampaignName: targetCampaign.name,
          reason: input.reason || null,
          remarks: input.remarks || null,
          preserveAllocation,
        },
      });

      const moveHistory = Array.isArray(nextCf.campaignMoveHistory) ? [...nextCf.campaignMoveHistory] : [];
      moveHistory.unshift({
        at: nowIso,
        by: String(actorLabel),
        fromCampaignId: lead.campaignId,
        fromCampaignName,
        toCampaignId: targetCampaign.id,
        toCampaignName: targetCampaign.name,
        reason: input.reason || null,
        remarks: input.remarks || null,
      });
      nextCf.campaignMoveHistory = moveHistory.slice(0, 25);
      nextCf.lastCampaignMovedAt = nowIso;
      nextCf.lastCampaignMovedBy = String(actorLabel);

      if (!preserveAllocation) {
        delete nextCf.allocatedAt;
        delete nextCf.campaignDedicatedAllocation;
        delete nextCf.excelDedicatedAllocation;
        delete nextCf.dedicatedTelecallerId;
      }

      await prisma.crmLead.update({
        where: { id: lead.id },
        data: {
          campaignId: targetCampaignId,
          scope: targetCampaign.scope,
          ...(!preserveAllocation && lead.status !== 'BOOKING_CONFIRMED'
            ? {
                telecallerId: null,
                assignedToId: null,
                status: CrmLeadStatus.NOT_STARTED,
              }
            : {}),
          customFields: nextCf,
          updatedAt: now,
        },
      });
      movedCount++;
    }

    return {
      movedCount,
      skippedSameCampaign,
      skippedNotFound: Math.max(0, ids.length - leads.length),
      syncedColumnsCount,
      targetCampaign: {
        id: targetCampaign.id,
        name: targetCampaign.name,
        code: targetCampaign.code,
        projectName: targetCampaign.project?.name || null,
      },
    };
  },

  async revertExcelImportBatch(
    importBatchId: string,
    userContext?: { userId?: string; employeeId?: number; role?: string },
    scope: string = 'NB_DEVELOPER',
  ) {
    const batchId = String(importBatchId || '').trim();
    if (!batchId) throw new Error('importBatchId is required');
    const roleUpper = String(userContext?.role || '').toUpperCase();
    const isAdmin =
      isAdminRole(userContext?.role) ||
      ['ADMIN', 'SUPER_ADMIN', 'SUPERADMIN', 'SYSTEM_ADMIN', 'ITADMIN'].some((r) =>
        roleUpper.includes(r),
      );
    if (!isAdmin) throw new Error('Only admins can revert an Excel upload');

    const leads = await prisma.crmLead.findMany({
      where: {
        scope,
        isDeleted: false,
        leadSource: 'EXCEL',
      },
      select: { id: true, customFields: true, status: true },
      take: 20000,
    });
    const matchIds = leads
      .filter((l) => {
        const cf =
          l.customFields && typeof l.customFields === 'object'
            ? (l.customFields as Record<string, any>)
            : {};
        return String(cf.importBatchId || '') === batchId;
      })
      .filter((l) => l.status !== 'BOOKING_CONFIRMED')
      .map((l) => l.id);

    if (!matchIds.length) {
      return { reverted: 0, message: 'No active Excel leads found for this batch' };
    }

    await prisma.crmFollowUp.updateMany({
      where: { leadId: { in: matchIds }, status: 'PENDING' },
      data: { status: 'CANCELLED' },
    });
    const upd = await prisma.crmLead.updateMany({
      where: { id: { in: matchIds } },
      data: { isDeleted: true, deletedAt: new Date() },
    });
    return {
      reverted: upd.count,
      importBatchId: batchId,
      message: `Reverted Excel upload — ${upd.count} lead(s) moved to Bin`,
    };
  },

  async listExcelImportBatches(scope: string = 'NB_DEVELOPER', limit = 20) {
    const leads = await prisma.crmLead.findMany({
      where: {
        scope,
        isDeleted: false,
        leadSource: 'EXCEL',
      },
      select: { id: true, customFields: true, createdAt: true, createdById: true },
      orderBy: { createdAt: 'desc' },
      take: 5000,
    });
    const map = new Map<
      string,
      { importBatchId: string; importFileName: string; count: number; importedAt: string; createdById?: string | null }
    >();
    for (const l of leads) {
      const cf =
        l.customFields && typeof l.customFields === 'object'
          ? (l.customFields as Record<string, any>)
          : {};
      const batchId = String(cf.importBatchId || '').trim();
      if (!batchId) continue;
      const existing = map.get(batchId);
      if (existing) {
        existing.count += 1;
      } else {
        map.set(batchId, {
          importBatchId: batchId,
          importFileName: String(cf.importFileName || 'excel-import.xlsx'),
          count: 1,
          importedAt: String(cf.importedAt || l.createdAt.toISOString()),
          createdById: l.createdById,
        });
      }
    }
    return Array.from(map.values())
      .sort((a, b) => String(b.importedAt).localeCompare(String(a.importedAt)))
      .slice(0, Math.max(1, Math.min(limit, 50)));
  },

  async updateLeadStatus(
    leadId: string,
    status: 'NOT_STARTED' | 'ASSIGNED' | 'CNR' | 'SCHEDULED_VISIT' | 'NOT_INTERESTED' | 'SITE_VISIT_DONE' | 'FOLLOW_UP' | 'INTERESTED',
    payload: {
      scheduledDate?: string;
      scheduledTime?: string;
      remindBeforeMinutes?: number | null;
      scheduledVisitAt?: string | Date;
      remarks?: string;
      assignedToId?: number;
      telecallerId?: number;
      notInterestedReason?: string;
      notInterestedRemark?: string;
      prospect?: string;
    },
    userContext?: { userId?: string; employeeId?: number; role?: string; companyAdminGranted?: boolean },
  ) {
    const existing = await prisma.crmLead.findUnique({
      where: { id: leadId },
      include: { assignedTo: true },
    });
    if (!existing) throw new Error('Lead not found');

    const isSuperAdmin = ['ADMIN', 'SUPER_ADMIN', 'SYSTEM_ADMIN'].includes(userContext?.role?.toUpperCase() || '');
    const isAssignedSalesRep = userContext?.employeeId != null && userContext?.employeeId === existing.assignedToId;
    const isFinserve = existing.scope === 'NB_FINSERVE';

    // Booking Confirmed Rule:
    if (existing.status === 'BOOKING_CONFIRMED') {
      throw new Error('This lead has a Confirmed Booking and is locked. Status modifications are blocked.');
    }

    // In Real Estate CRM, once assigned to sales, telecallers have view-only access.
    // In Finserve CRM, telecallers can assign and manage leads with sales managers freely.
    if (!isFinserve && existing.assignedToId && !isSuperAdmin && !isAssignedSalesRep) {
      throw new Error('This lead is assigned to a sales representative. Telecallers have view-only access.');
    }

    const prospect = this.normalizeProspect(payload.prospect);
    const skipProspect = String(status).toUpperCase() === 'NOT_INTERESTED';
    if (!prospect && !skipProspect) {
      throw new Error('Prospect (Cold / Warm / Hot) is required whenever lead status is updated.');
    }

    const updateData: any = {
      status: status as CrmLeadStatus,
      ...(prospect ? { prospect } : {}),
    };

    let nextCustom: Record<string, any> =
      existing.customFields && typeof existing.customFields === 'object'
        ? { ...(existing.customFields as Record<string, any>) }
        : {};

    const actorLabel =
      userContext?.role ||
      (userContext?.employeeId != null ? `Employee #${userContext.employeeId}` : null) ||
      userContext?.userId ||
      'User';

    if (status === 'NOT_INTERESTED') {
      updateData.notInterestedAt = new Date();
      updateData.isDeleted = true;
      updateData.deletedAt = new Date();
      if (payload.notInterestedReason) {
        updateData.notInterestedReason = payload.notInterestedReason;
      }
      if (payload.notInterestedRemark) {
        updateData.notInterestedRemark = payload.notInterestedRemark;
      }
    } else {
      updateData.notInterestedAt = null;
    }

    if (status === 'SCHEDULED_VISIT') {
      if (payload.scheduledVisitAt) {
        updateData.scheduledVisitAt = new Date(payload.scheduledVisitAt);
      } else if (payload.scheduledDate) {
        updateData.scheduledVisitAt = new Date(payload.scheduledDate);
      }
      // New / changed visit slot → allow a fresh day-of visit_reminder
      delete nextCustom.visitReminderFor;
      delete nextCustom.visitReminderSentAt;
      delete nextCustom.visit_reminder_sent_at;
      delete nextCustom.visitReminderDay;
    }

    if (status === 'SITE_VISIT_DONE') {
      updateData.visitedAt = new Date();
      if (!payload.scheduledDate) {
        await prisma.crmFollowUp.updateMany({
          where: { leadId, status: 'PENDING' },
          data: { status: 'COMPLETED' },
        });
      }
    }

    let safeAssignedId = existing.assignedToId;
    if (payload.assignedToId !== undefined) {
      if (payload.assignedToId === null || payload.assignedToId === 0) {
        updateData.assignedToId = null;
      } else {
        const emp = await prisma.employee.findUnique({ where: { id: payload.assignedToId } });
        if (emp) {
          updateData.assignedToId = emp.id;
          safeAssignedId = emp.id;
        }
      }
    } else if ((isFinserve || status === 'ASSIGNED' || status === 'INTERESTED' || status === 'SITE_VISIT_DONE') && safeAssignedId) {
      updateData.assignedToId = safeAssignedId;
    }

    if (payload.telecallerId !== undefined) {
      updateData.telecallerId = payload.telecallerId && payload.telecallerId > 0 ? payload.telecallerId : null;
    } else if (!existing.telecallerId && userContext?.employeeId) {
      updateData.telecallerId = userContext.employeeId;
    }

    // Schedule or reschedule single active follow-up if date and time provided
    if (payload.scheduledDate && payload.scheduledTime) {
      let scheduledDateTime: Date;
      if (payload.scheduledDate.includes('T')) {
        scheduledDateTime = new Date(payload.scheduledDate);
      } else {
        const [year, month, day] = payload.scheduledDate.split('-').map(Number);
        scheduledDateTime = new Date(Date.UTC(year, month - 1, day, 0, 0, 0, 0));
      }

      const existingPending = await prisma.crmFollowUp.findFirst({
        where: { leadId, status: 'PENDING' },
        orderBy: { createdAt: 'desc' },
      });

      const defaultRemark = status === 'CNR'
          ? 'CNR - Call rescheduled (Call Not Received)'
          : (status === 'SCHEDULED_VISIT'
              ? 'Site Visit Scheduled'
              : (status === 'INTERESTED'
                  ? 'Interested client sales meeting scheduled'
                  : 'Follow-up call requested by client'));

      const followUpAssignedId = safeAssignedId || existing.telecallerId || userContext?.employeeId || null;
      const remindBeforeMinutes =
        payload.remindBeforeMinutes === null
          ? null
          : payload.remindBeforeMinutes !== undefined && Number.isFinite(Number(payload.remindBeforeMinutes))
            ? Math.max(0, Math.min(1440, Math.round(Number(payload.remindBeforeMinutes))))
            : 10;

      if (existingPending) {
        await prisma.crmFollowUp.update({
          where: { id: existingPending.id },
          data: {
            scheduledDate: scheduledDateTime,
            scheduledTime: payload.scheduledTime,
            remindBeforeMinutes,
            remindedAt: null,
            remarks: payload.remarks || defaultRemark,
            assignedToId: followUpAssignedId,
            ...(userContext?.userId && { createdById: userContext.userId }),
          },
        });
      } else {
        await prisma.crmFollowUp.create({
          data: {
            leadId,
            scheduledDate: scheduledDateTime,
            scheduledTime: payload.scheduledTime,
            remindBeforeMinutes,
            remindedAt: null,
            remarks: payload.remarks || defaultRemark,
            assignedToId: followUpAssignedId,
            createdById: userContext?.userId,
          },
        });
      }
    }

    nextCustom = appendLeadEvent(nextCustom, {
      type: 'STATUS_CHANGE',
      summary: `Status changed from ${existing.status} to ${status}`,
      by: String(actorLabel),
      fromStatus: String(existing.status),
      toStatus: status,
      meta: {
        remarks: payload.remarks || null,
        notInterestedReason: payload.notInterestedReason || null,
        notInterestedRemark: payload.notInterestedRemark || null,
        scheduledDate: payload.scheduledDate || null,
        scheduledTime: payload.scheduledTime || null,
      },
    });
    if (status === 'NOT_INTERESTED') {
      nextCustom = appendLeadEvent(nextCustom, {
        type: 'MOVED_TO_BIN',
        summary: `Moved to Bin (Not Interested${payload.notInterestedReason ? `: ${payload.notInterestedReason}` : ''})`,
        by: String(actorLabel),
        meta: {
          reason: payload.notInterestedReason || null,
          remark: payload.notInterestedRemark || null,
        },
      });
    }
    if (String(status) === 'BOOKING_CONFIRMED') {
      nextCustom = await this._attachCpClosureDetails(
        {
          id: existing.id,
          scope: existing.scope,
          leadSource: existing.leadSource,
          hubPartnerId: existing.hubPartnerId,
          channelPartnerName: existing.channelPartnerName,
          assignedToId: safeAssignedId ?? existing.assignedToId,
        },
        nextCustom,
      );
    }
    updateData.customFields = isFinserve ? stripLoanKeysFromCustomFields(nextCustom) : nextCustom;

    // Cancel pending follow-ups when lead is binned via Not Interested
    if (status === 'NOT_INTERESTED') {
      await prisma.crmFollowUp.updateMany({
        where: { leadId, status: 'PENDING' },
        data: { status: 'CANCELLED' },
      });
    }

    const updatedLead = await prisma.crmLead.update({
      where: { id: leadId },
      data: updateData,
      include: {
        campaign: {
          select: {
            id: true,
            name: true,
            code: true,
            projectId: true,
            project: { select: { name: true, location: true } },
          },
        },
        assignedTo: {
          include: { generalInfo: { select: { fullName: true } } },
        },
        followUps: {
          where: { status: 'PENDING' },
          orderBy: { scheduledDate: 'desc' },
          take: 1,
        },
      },
    });

    // WhatsApp Automation: Trigger event on status changes (e.g. SCHEDULED_VISIT with calendar reminder & map, SITE_VISIT_DONE, FOLLOW_UP, etc.)
    const projectName = (updatedLead.campaign as any)?.project?.name || 'Legacy Tower';
    whatsappService
      .triggerEvent(status, updatedLead, {
        projectName,
        visitDate: payload.scheduledVisitAt || payload.scheduledDate,
        visitTime: payload.scheduledTime,
        remarks: payload.remarks,
        agentName: updatedLead.assignedTo?.generalInfo?.fullName,
      })
      .catch((err) => console.error('[CRM WhatsApp Hook Error - Status Update]:', err));

    try {
      const { visitorService } = await import('../visitors/visitor.service');
      if (status === 'SCHEDULED_VISIT') {
        await visitorService.ensureExpectedVisitFromCrmLead(updatedLead);
      } else if (status === 'NOT_INTERESTED' || status === 'SITE_VISIT_DONE') {
        await visitorService.cancelExpectedVisitsForLead(leadId);
      }
    } catch (deskErr) {
      console.error('[Visitor Desk] Failed to sync scheduled visit to Expected:', deskErr);
    }

    if (prospect) {
      await this.recordProspectHistory(leadId, prospect, existing.prospect, status, 'STATUS', userContext);
    }

    if (existing.scope === 'NB_FINSERVE') {
      const [hydrated] = await hydrateLeadsWithLoanApplications([updatedLead]);
      return hydrated;
    }
    return updatedLead;
  },

  async updateLead(
    leadId: string,
    dto: UpdateLeadDto & {
      notInterestedReason?: string;
      notInterestedRemark?: string;
      scheduledVisitAt?: string | Date;
      visitedAt?: string | Date;
      leadSource?: string;
      channelPartnerName?: string;
      referenceType?: string;
      referenceName?: string;
      prospect?: string;
    },
    userContext?: { userId?: string; employeeId?: number; role?: string; companyAdminGranted?: boolean },
  ) {
    const existing = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!existing) throw new Error('Lead not found');

    // Telecaller Edit Lock Rule:
    // If lead is already assigned to a sales user (`assignedToId != null`),
    // and current user is a telecaller (not ADMIN, and not the assigned sales employee),
    // they can only VIEW and cannot alter customFields or name/phone.
    const isSuperAdmin = ['ADMIN', 'SUPER_ADMIN', 'SYSTEM_ADMIN'].includes(userContext?.role?.toUpperCase() || '');
    const isAssignedSalesRep = userContext?.employeeId != null && userContext?.employeeId === existing.assignedToId;
    const isFinserve = existing.scope === 'NB_FINSERVE';

    // Booking Confirmed Rule:
    // Once booking is confirmed, the lead cannot be modified by anyone.
    if (existing.status === 'BOOKING_CONFIRMED') {
      throw new Error('This lead has a Confirmed Booking and is locked. Modifications are blocked.');
    }

    if (!isFinserve && existing.assignedToId && !isSuperAdmin && !isAssignedSalesRep) {
      throw new Error('This lead is assigned to a sales representative. Telecallers have view-only access.');
    }

    let safeAssignedToId: number | null | undefined = undefined;
    if (dto.assignedToId !== undefined) {
      if (dto.assignedToId && dto.assignedToId > 0) {
        const emp = await prisma.employee.findUnique({ where: { id: dto.assignedToId } });
        safeAssignedToId = emp ? emp.id : null;
      } else {
        safeAssignedToId = null;
      }
    }

    if (dto.status === 'SITE_VISIT_DONE' || dto.status === 'PROPOSAL_SENT' || dto.status === 'BOOKING_CONFIRMED' || dto.visitedAt) {
      await prisma.crmFollowUp.updateMany({
        where: {
          leadId,
          status: 'PENDING',
        },
        data: { status: 'COMPLETED' },
      });
    }

    const validPrismaStatuses = [
      ...Object.values(CrmLeadStatus || {}),
      'ASSIGNED',
    ] as string[];
    const isStatusValid = dto.status && validPrismaStatuses.includes(dto.status);
    const targetStatus = isStatusValid
      ? (dto.status as CrmLeadStatus)
      : (safeAssignedToId && safeAssignedToId > 0 && !dto.status ? ('ASSIGNED' as any) : undefined);

    // Never persist masked display values (e.g. ******3210) back into the DB.
    const rawPhoneCandidate =
      dto.phone ||
      (dto.customFields &&
        (dto.customFields['Phone'] ||
          dto.customFields['phone'] ||
          dto.customFields['phoneNumber'] ||
          dto.customFields['mobile']));
    const rawPhoneVal =
      rawPhoneCandidate && !String(rawPhoneCandidate).includes('*') ? rawPhoneCandidate : undefined;
    let resolvedPhone: string | undefined = undefined;
    let resolvedCountryCode: string | undefined = undefined;
    if (rawPhoneVal) {
      const explicitCc = dto.customFields?.countryCode || dto.customFields?.isd;
      const norm = normalizePhoneWithCountryCode(rawPhoneVal, explicitCc);
      if (norm.isStandard) {
        resolvedCountryCode = norm.countryCode;
        resolvedPhone = norm.countryCode === '91' && !String(rawPhoneVal).startsWith('+')
          ? norm.nationalNumber
          : norm.e164;
      } else {
        const d = String(rawPhoneVal).replace(/\D/g, '');
        resolvedPhone = d.length === 10 ? d : String(rawPhoneVal).trim();
      }
    }

    const rawNameVal = dto.name || (dto.customFields && (dto.customFields['Client_Name'] || dto.customFields['client_name'] || dto.customFields['name'] || dto.customFields['customer_name']));
    const resolvedName = rawNameVal ? String(rawNameVal).trim() : undefined;
    const identityAdmin = this.isCrmAdminUser(userContext);
    if (!identityAdmin) {
      const originalName = String(
        (existing.customFields as any)?.originalName || existing.name || '',
      ).trim();
      const originalPhone = String(
        (existing.customFields as any)?.originalPhone || existing.phone || '',
      ).replace(/\D/g, '');
      if (resolvedName && originalName && resolvedName !== originalName && resolvedName !== String(existing.name || '').trim()) {
        throw new Error('Main name can be changed by admins only.');
      }
      if (resolvedPhone) {
        const nextPhone = String(resolvedPhone).replace(/\D/g, '');
        const currentPhone = String(existing.phone || '').replace(/\D/g, '');
        if (originalPhone && nextPhone && nextPhone !== originalPhone && nextPhone !== currentPhone && !nextPhone.endsWith(originalPhone.slice(-10))) {
          throw new Error('Main mobile number can be changed by admins only.');
        }
        if (currentPhone && nextPhone && nextPhone.slice(-10) !== currentPhone.slice(-10)) {
          throw new Error('Main mobile number can be changed by admins only.');
        }
      }
    }
    if (resolvedPhone) {
      assertIndianMobileTenDigits(
        resolvedPhone,
        dto.customFields?.countryCode || dto.customFields?.isd || (existing.customFields as any)?.countryCode,
      );
    }

    const shouldWriteCustom =
      !!(dto.customFields || (!isStatusValid && dto.status) || resolvedPhone || resolvedName);
    let nextCustomFields: Record<string, any> | undefined;
    if (shouldWriteCustom) {
      nextCustomFields = {
        ...((existing.customFields as Record<string, any>) || {}),
        ...(dto.customFields || {}),
        ...(resolvedPhone ? { Phone: resolvedPhone, phone: resolvedPhone } : {}),
        ...(resolvedCountryCode ? { countryCode: resolvedCountryCode } : {}),
        ...(resolvedName ? { Client_Name: resolvedName, client_name: resolvedName } : {}),
        ...(!isStatusValid && dto.status ? { status: dto.status } : {}),
      };
      if (dto.customFields && typeof dto.customFields === 'object') {
        for (const [k, v] of Object.entries(dto.customFields)) {
          if (v === null) {
            delete nextCustomFields[k];
          }
        }
      }
      if (isFinserve) {
        nextCustomFields = stripLoanKeysFromCustomFields(nextCustomFields);
      }
      // Enforce admin-only lock on Closed By fields for locked CP leads
      const prevCf = (existing.customFields as Record<string, any>) || {};
      if (
        prevCf.closedByLocked === true &&
        !isCrmLeadAdmin(userContext?.role, userContext?.companyAdminGranted)
      ) {
        for (const k of [
          'closedByName',
          'cpDealsClosedByName',
          'cpDealsClosedByEmployeeId',
          'closedByLocked',
          'closedByLockedAt',
          'closedByAutoAssigned',
        ]) {
          if (prevCf[k] !== undefined) nextCustomFields[k] = prevCf[k];
          else delete nextCustomFields[k];
        }
      }
    }

    if (targetStatus === 'BOOKING_CONFIRMED') {
      const baseCf =
        nextCustomFields ??
        (existing.customFields && typeof existing.customFields === 'object'
          ? { ...(existing.customFields as Record<string, any>) }
          : {});
      nextCustomFields = await this._attachCpClosureDetails(
        {
          id: existing.id,
          scope: existing.scope,
          leadSource: dto.leadSource ?? existing.leadSource,
          hubPartnerId: existing.hubPartnerId,
          channelPartnerName: dto.channelPartnerName ?? existing.channelPartnerName,
          assignedToId: safeAssignedToId !== undefined ? safeAssignedToId : existing.assignedToId,
        },
        baseCf,
      );
      if (isFinserve) {
        nextCustomFields = stripLoanKeysFromCustomFields(nextCustomFields);
      }
    }

    const updated = await prisma.crmLead.update({
      where: { id: leadId },
      data: {
        ...(resolvedName ? { name: resolvedName } : {}),
        ...(resolvedPhone ? { phone: resolvedPhone } : {}),
        ...(targetStatus ? { status: targetStatus } : {}),
        ...(this.normalizeProspect((dto as any).prospect)
          ? { prospect: this.normalizeProspect((dto as any).prospect)! }
          : {}),
        ...(nextCustomFields ? { customFields: nextCustomFields } : {}),
        ...(safeAssignedToId !== undefined && { assignedToId: safeAssignedToId }),
        ...(safeAssignedToId && !existing.telecallerId
          ? { telecallerId: telecallerIdForDirectSalesAssign(existing.telecallerId, safeAssignedToId) }
          : {}),
        ...(dto.notInterestedReason !== undefined && { notInterestedReason: dto.notInterestedReason }),
        ...(dto.notInterestedRemark !== undefined && { notInterestedRemark: dto.notInterestedRemark }),
        ...(dto.scheduledVisitAt !== undefined && { scheduledVisitAt: dto.scheduledVisitAt ? new Date(dto.scheduledVisitAt) : null }),
        ...(dto.visitedAt !== undefined && { visitedAt: dto.visitedAt ? new Date(dto.visitedAt) : null }),
        ...(dto.leadSource !== undefined && { leadSource: dto.leadSource }),
        ...(dto.channelPartnerName !== undefined && { channelPartnerName: dto.channelPartnerName }),
        ...(dto.referenceType !== undefined && { referenceType: dto.referenceType }),
        ...(dto.referenceName !== undefined && { referenceName: dto.referenceName }),
      },
      include: {
        assignedTo: {
          include: { generalInfo: { select: { fullName: true } } },
        },
        telecaller: {
          include: { generalInfo: { select: { fullName: true } } },
        },
        followUps: {
          where: { status: 'PENDING' },
          orderBy: { scheduledDate: 'desc' },
          take: 1,
        },
        campaign: {
          select: { project: { select: { name: true } } },
        },
      },
    });

    const prospectOnUpdate = this.normalizeProspect((dto as any).prospect);
    if (prospectOnUpdate) {
      await this.recordProspectHistory(
        leadId,
        prospectOnUpdate,
        existing.prospect,
        updated.status,
        targetStatus && targetStatus !== existing.status ? 'STATUS' : 'UPDATE',
        userContext,
      );
    }

    // WhatsApp Automation: Triggers for Lead Updates
    try {
      const projectName = (updated.campaign as any)?.project?.name || 'Legacy Tower';
      const agentName = updated.assignedTo?.generalInfo?.fullName;
      const agentPhone = '';

      if (dto.status === 'BOOKING_CONFIRMED') {
        import('./commission.service')
          .then(({ commissionService }) => commissionService.createDealCommissionsForBooking(updated.id))
          .catch((err) => console.error('[CRM Commission Hook Error - Booking Confirmed]:', err));
        whatsappService
          .triggerEvent('BOOKING_CONFIRMED', updated, { projectName, agentName, agentPhone })
          .catch((err) => console.error('[CRM WhatsApp Hook Error - Booking Confirmed]:', err));
      } else if (dto.status === 'SITE_VISIT_DONE' && existing.status !== 'SITE_VISIT_DONE') {
        whatsappService
          .triggerEvent('SITE_VISIT_DONE', updated, { projectName, agentName, agentPhone })
          .catch((err) => console.error('[CRM WhatsApp Hook Error - Site Visit Done]:', err));
      }

      if (safeAssignedToId && safeAssignedToId !== existing.assignedToId) {
        whatsappService
          .triggerEvent('LEAD_ASSIGNED', updated, { projectName, agentName, agentPhone })
          .catch((err) => console.error('[CRM WhatsApp Hook Error - Lead Assigned]:', err));
      }

      if (dto.scheduledVisitAt && String(dto.scheduledVisitAt) !== String(existing.scheduledVisitAt)) {
        const visitEvent = existing.scheduledVisitAt ? 'SITE_VISIT_RESCHEDULED' : 'SITE_VISIT_SCHEDULED';
        whatsappService
          .triggerEvent(visitEvent, updated, {
            projectName,
            agentName,
            agentPhone,
            visitDate: dto.scheduledVisitAt,
          })
          .catch((err) => console.error(`[CRM WhatsApp Hook Error - ${visitEvent}]:`, err));
      }
    } catch (whErr) {
      console.error('[CRM WhatsApp Hook Error in updateLead]:', whErr);
    }

    try {
      const { visitorService } = await import('../visitors/visitor.service');
      const nextStatus = String(updated.status || '');
      if (nextStatus === 'SCHEDULED_VISIT') {
        await visitorService.ensureExpectedVisitFromCrmLead(updated);
      } else if (nextStatus === 'NOT_INTERESTED' || nextStatus === 'SITE_VISIT_DONE') {
        await visitorService.cancelExpectedVisitsForLead(leadId);
      }
    } catch (deskErr) {
      console.error('[Visitor Desk] Failed to sync lead visit to Expected:', deskErr);
    }

    if (existing.scope === 'NB_FINSERVE') {
      const [hydrated] = await hydrateLeadsWithLoanApplications([updated]);
      return hydrated;
    }
    return updated;
  },

  async transferLead(
    leadId: string,
    targetTelecallerId: number,
    remarks?: string,
    userContext?: { userId?: string; employeeId?: number; role?: string; username?: string },
  ) {
    const existing = await prisma.crmLead.findUnique({
      where: { id: leadId },
      include: {
        telecaller: { include: { generalInfo: true } },
        assignedTo: { include: { generalInfo: true } },
      },
    });
    if (!existing) throw new Error('Lead not found');
    if (existing.status === 'BOOKING_CONFIRMED') {
      throw new Error('This lead has a Confirmed Booking and is locked. Transfers are blocked.');
    }

    const roleUpper = String(userContext?.role || '').toUpperCase();
    const roleCompact = roleUpper.replace(/[\s_-]+/g, '');
    const isAdmin =
      isAdminRole(userContext?.role) ||
      ['ADMIN', 'SUPER_ADMIN', 'SUPERADMIN', 'SYSTEM_ADMIN', 'SYSTEMADMIN', 'ITADMIN'].some(
        (r) => roleUpper === r || roleCompact === r.replace(/_/g, '') || roleUpper.includes(r),
      );
    const isCurrentTelecaller = userContext?.employeeId != null && (
      userContext.employeeId === existing.telecallerId ||
      userContext.employeeId === existing.assignedToId
    );

    let isHubLeadAdmin = false;
    if (!isAdmin && !isCurrentTelecaller) {
      try {
        const { hubAdminsService, normalizePartnerRole } = await import('../hub/hub-admins.service');
        const cf = (existing.customFields as Record<string, any>) || {};
        const partnerRole =
          normalizePartnerRole(cf.partnerRole || existing.leadSource) ||
          (existing.hubPartnerId ? 'CP' : null);
        if (partnerRole) {
          isHubLeadAdmin = await hubAdminsService.isPartnerRoleAdmin(
            { id: userContext?.userId, employeeId: userContext?.employeeId, role: userContext?.role },
            partnerRole,
          );
        }
      } catch (_) {}
    }

    if (!isAdmin && !isCurrentTelecaller && !isHubLeadAdmin) {
      throw new Error('You do not have permission to transfer this lead. Only the currently allocated telecaller or an Admin can transfer it.');
    }

    if (existing.telecallerId === targetTelecallerId) {
      throw new Error('Lead is already allocated to this telecaller.');
    }

    const targetEmp = await prisma.employee.findUnique({
      where: { id: targetTelecallerId },
      include: { generalInfo: true, user: true },
    });
    if (!targetEmp) throw new Error('Target telecaller employee not found');

    // Admin (and ITADMIN) transfers intentionally ignore max telecaller capacity.
    // Auto-dispatch still enforces capacity; manual override must stick.

    const fromName = existing.telecaller?.generalInfo?.fullName || (existing.telecallerId ? `Telecaller #${existing.telecallerId}` : 'Waiting List / Unallocated');
    const toName = targetEmp.generalInfo?.fullName || targetEmp.user?.username || `Telecaller #${targetTelecallerId}`;

    const existingCustom = (existing.customFields as Record<string, any>) || {};
    const transferHistory = Array.isArray(existingCustom.transferHistory) ? [...existingCustom.transferHistory] : [];
    transferHistory.push({
      fromEmployeeId: existing.telecallerId || null,
      fromName,
      toEmployeeId: targetTelecallerId,
      toName,
      transferredBy: userContext?.userId || 'SYSTEM',
      transferredByName: userContext?.username || userContext?.role || 'Admin',
      transferredAt: new Date().toISOString(),
      remarks: remarks?.trim() || null,
      capacityOverride: isAdmin,
    });

    const nowIso = new Date().toISOString();
    const updated = await prisma.crmLead.update({
      where: { id: leadId },
      data: {
        telecallerId: targetTelecallerId,
        customFields: {
          ...existingCustom,
          transferHistory,
          allocatedAt: nowIso,
          assignedAt: nowIso,
          lastTransferredAt: nowIso,
          lastTransferredFrom: fromName,
          lastTransferredTo: toName,
          // Keep admin/manual transfers out of untouched-recovery reclaim
          ...(isAdmin
            ? {
                skipUntouchedRecovery: true,
                manualAllocation: true,
                adminAllocated: true,
                capacityOverride: true,
                campaignDedicatedAllocation: true,
                dedicatedTelecallerId: targetTelecallerId,
              }
            : {
                skipUntouchedRecovery: true,
                manualAllocation: true,
              }),
          returnedToQueueAt: null,
          unassignedReason: null,
          previousTelecallerId: null,
          leadEventHistory: appendLeadEvent(
            {
              ...existingCustom,
              transferHistory,
            },
            {
              type: 'TRANSFER',
              summary: `Transferred from ${fromName} to ${toName}`,
              by: userContext?.username || userContext?.role || 'Admin',
              at: nowIso,
              meta: { remarks: remarks?.trim() || null, capacityOverride: isAdmin },
            },
          ).leadEventHistory,
        },
      },
      include: {
        telecaller: { include: { generalInfo: true } },
        assignedTo: { include: { generalInfo: true } },
      },
    });

    try {
      const now = new Date();
      await prisma.crmFollowUp.create({
        data: {
          leadId,
          scheduledDate: now,
          scheduledTime: `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`,
          remarks: `[LEAD TRANSFERRED] Transferred from ${fromName} to ${toName}. Reason: ${remarks?.trim() || 'Internal re-allocation'}`,
          status: 'COMPLETED',
          createdById: userContext?.userId || null,
          assignedToId: targetTelecallerId,
        },
      });
    } catch (e) {
      console.error('[CRM Lead Transfer Note Error]:', e);
    }

    void notifyNewOrAllocatedLead({
      leadId,
      leadName: updated.name || existing.name,
      phone: updated.phone || existing.phone,
      telecallerEmployeeId: targetTelecallerId,
      scope: existing.scope || 'NB_DEVELOPER',
      campaignName: null,
      reason: 'transfer',
    });

    return updated;
  },

  /**
   * Admin-only: transfer many leads to one telecaller.
   * Reuses single-lead transfer so history notes stay consistent.
   */
  async bulkTransferLeads(
    leadIds: string[],
    targetTelecallerId: number,
    remarks?: string,
    userContext?: { userId?: string; employeeId?: number; role?: string; username?: string },
  ) {
    const role = userContext?.role;
    const roleUpper = String(role || '').toUpperCase();
    const roleCompact = roleUpper.replace(/[\s_-]+/g, '');
    const bulkAdmin =
      isAdminRole(role) ||
      ['ADMIN', 'SUPER_ADMIN', 'SUPERADMIN', 'SYSTEM_ADMIN', 'SYSTEMADMIN', 'ITADMIN'].some(
        (r) => roleUpper === r || roleCompact === r.replace(/_/g, '') || roleUpper.includes(r),
      );
    if (!bulkAdmin) {
      throw new Error('Bulk lead transfer is restricted to Admins only.');
    }
    const uniqueIds = Array.from(new Set((leadIds || []).map((id) => String(id).trim()).filter(Boolean)));
    if (uniqueIds.length === 0) {
      throw new Error('Select at least one lead to transfer.');
    }
    if (!targetTelecallerId || Number.isNaN(Number(targetTelecallerId))) {
      throw new Error('Target telecaller ID is required');
    }

    const results: { leadId: string; ok: boolean; error?: string }[] = [];
    let transferred = 0;
    for (const leadId of uniqueIds) {
      try {
        await this.transferLead(leadId, targetTelecallerId, remarks, userContext);
        results.push({ leadId, ok: true });
        transferred += 1;
      } catch (err: any) {
        results.push({ leadId, ok: false, error: err?.message || 'Transfer failed' });
      }
    }

    return {
      total: uniqueIds.length,
      transferred,
      failed: uniqueIds.length - transferred,
      results,
    };
  },

  async checkPhone(phone: string, scope: string = 'NB_DEVELOPER', countryCode?: string) {
    const norm = normalizePhoneWithCountryCode(phone, countryCode);
    if (!norm.isStandard || norm.nationalNumber.length < 7) {
      return { exists: false };
    }
    const candidates = await prisma.crmLead.findMany({
      where: {
        scope,
        isDeleted: false,
        phone: { contains: norm.nationalNumber },
      },
      include: {
        telecaller: { include: { generalInfo: true } },
        assignedTo: { include: { generalInfo: true } },
        campaign: { select: { id: true, name: true } },
      },
      orderBy: { createdAt: 'desc' },
      take: 10,
    });
    const matchedLead = candidates.find((cand) => {
      const candCf = (cand.customFields as Record<string, any>) || {};
      const candNorm = normalizePhoneWithCountryCode(cand.phone, candCf.countryCode || candCf.isd);
      return candNorm.dedupeKey === norm.dedupeKey;
    });
    if (!matchedLead) {
      return { exists: false };
    }
    return {
      exists: true,
      lead: {
        id: matchedLead.id,
        name: matchedLead.name,
        phone: matchedLead.phone,
        status: matchedLead.status,
        scope: matchedLead.scope,
        campaignName: matchedLead.campaign?.name,
        telecallerName: matchedLead.telecaller?.generalInfo?.fullName,
        assignedToName: matchedLead.assignedTo?.generalInfo?.fullName,
        createdAt: matchedLead.createdAt,
        customFields: matchedLead.customFields,
      },
    };
  },

  async mergeLeads(
    primaryLeadId: string,
    duplicateLeadId: string,
    userContext?: { userId?: string; employeeId?: number },
    remarks?: string,
  ) {
    if (!primaryLeadId || !duplicateLeadId) {
      throw new Error('Both primaryLeadId and duplicateLeadId are required');
    }
    if (primaryLeadId === duplicateLeadId) {
      throw new Error('Cannot merge a lead into itself');
    }

    const [primaryLead, duplicateLead] = await Promise.all([
      prisma.crmLead.findUnique({
        where: { id: primaryLeadId },
        include: {
          campaign: true,
          telecaller: { include: { generalInfo: true } },
          assignedTo: { include: { generalInfo: true } },
        },
      }),
      prisma.crmLead.findUnique({
        where: { id: duplicateLeadId },
        include: {
          campaign: true,
          telecaller: { include: { generalInfo: true } },
          assignedTo: { include: { generalInfo: true } },
        },
      }),
    ]);

    if (!primaryLead || primaryLead.isDeleted) {
      throw new Error('Primary lead not found or already deleted');
    }
    if (!duplicateLead || duplicateLead.isDeleted) {
      throw new Error('Duplicate lead not found or already deleted');
    }

    // 1. Move all follow-ups from duplicate to primary
    await prisma.crmFollowUp.updateMany({
      where: { leadId: duplicateLeadId },
      data: { leadId: primaryLeadId },
    });

    // 2. Move all call logs from duplicate to primary
    await prisma.crmCallLog.updateMany({
      where: { leadId: duplicateLeadId },
      data: { leadId: primaryLeadId },
    });

    // 3. Merge custom fields
    const pCustom = (primaryLead.customFields && typeof primaryLead.customFields === 'object')
      ? (primaryLead.customFields as Record<string, any>)
      : {};
    const dCustom = (duplicateLead.customFields && typeof duplicateLead.customFields === 'object')
      ? (duplicateLead.customFields as Record<string, any>)
      : {};

    const mergedCustom: Record<string, any> = { ...dCustom, ...pCustom };

    const mergeHistory = Array.isArray(pCustom.mergeHistory) ? [...pCustom.mergeHistory] : [];
    mergeHistory.push({
      mergedLeadId: duplicateLead.id,
      mergedLeadName: duplicateLead.name,
      mergedLeadPhone: duplicateLead.phone,
      mergedAt: new Date().toISOString(),
      mergedBy: userContext?.userId || 'Admin',
      duplicateCustomFields: dCustom,
      remarks: remarks || 'Merged duplicate lead',
    });
    mergedCustom.mergeHistory = mergeHistory;

    // Preserve any critical fields from duplicate if primary was empty
    if (!primaryLead.channelPartnerName && duplicateLead.channelPartnerName) {
      mergedCustom.channelPartnerName = duplicateLead.channelPartnerName;
    }
    if (!primaryLead.referenceName && duplicateLead.referenceName) {
      mergedCustom.referenceName = duplicateLead.referenceName;
    }

    // 4. Update primary lead
    const updatedPrimary = await prisma.crmLead.update({
      where: { id: primaryLeadId },
      data: {
        customFields: mergedCustom,
        updatedAt: new Date(),
      },
      include: {
        campaign: { select: { id: true, name: true, project: { select: { name: true } } } },
        telecaller: { include: { generalInfo: true } },
        assignedTo: { include: { generalInfo: true } },
        followUps: { orderBy: { scheduledDate: 'desc' } },
      },
    });

    await prisma.crmLead.delete({ where: { id: duplicateLeadId } });

    // 6. Log follow-up entry on primary lead
    await prisma.crmFollowUp.create({
      data: {
        leadId: primaryLeadId,
        scheduledDate: new Date(),
        scheduledTime: `${String(new Date().getHours()).padStart(2, '0')}:${String(new Date().getMinutes()).padStart(2, '0')}`,
        status: 'COMPLETED',
        remarks: `Merged duplicate lead "${duplicateLead.name || 'Unnamed'}" (${duplicateLead.phone}). Requirements and history combined. ${remarks ? `Note: ${remarks}` : ''}`,
        createdById: userContext?.userId,
        assignedToId: primaryLead.assignedToId || null,
      },
    });

    return updatedPrimary;
  },

  async moveToBin(
    leadId: string,
    userContext?: { userId?: string; employeeId?: number; role?: string; companyAdminGranted?: boolean },
  ) {
    const existing = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!existing) throw new Error('Lead not found');

    if (!this.isCrmAdminUser(userContext)) {
      throw new Error('Only admins can delete leads.');
    }

    const isSuperAdmin = ['ADMIN', 'SUPER_ADMIN', 'SYSTEM_ADMIN'].includes(userContext?.role?.toUpperCase() || '');
    const isAssignedSalesRep = userContext?.employeeId != null && userContext?.employeeId === existing.assignedToId;
    const isFinserve = existing.scope === 'NB_FINSERVE';

    if (existing.status === 'BOOKING_CONFIRMED') {
      throw new Error('This lead has a Confirmed Booking and is locked. It cannot be moved to Bin.');
    }

    if (!isFinserve && existing.assignedToId && !isSuperAdmin && !isAssignedSalesRep) {
      throw new Error('This lead is assigned to a sales representative. Telecallers have view-only access.');
    }

    // Cancel all pending follow-ups for this binned lead
    await prisma.crmFollowUp.updateMany({
      where: { leadId, status: 'PENDING' },
      data: { status: 'CANCELLED' },
    });

    const actor =
      userContext?.role ||
      (userContext?.employeeId != null ? `Employee #${userContext.employeeId}` : null) ||
      userContext?.userId ||
      'User';
    const existingCustom =
      existing.customFields && typeof existing.customFields === 'object'
        ? { ...(existing.customFields as Record<string, any>) }
        : {};
    const customFields = appendLeadEvent(existingCustom, {
      type: 'MOVED_TO_BIN',
      summary: 'Moved to Bin',
      by: String(actor),
    });

    // Keep the row: the UI promises a restore. Real deletion only happens from the Bin
    // (permanentlyDeleteFromBin / purgeExpiredBinLeads).
    return prisma.crmLead.update({
      where: { id: leadId },
      data: { isDeleted: true, deletedAt: new Date(), customFields },
    });
  },

  /** Permanently delete binned leads past retention when auto-delete is enabled (default off). */
  async purgeExpiredBinLeads(scope: string = 'NB_DEVELOPER'): Promise<{
    deletedCount: number;
    enabled: boolean;
    days: number;
  }> {
    const settings = await this.getSettings(scope);
    const enabled = String(settings.bin_auto_delete_enabled || 'false').toLowerCase() === 'true';
    const days = Math.max(1, parseInt(String(settings.bin_retention_days || '30'), 10) || 30);
    if (!enabled) {
      return { deletedCount: 0, enabled: false, days };
    }
    const threshold = new Date();
    threshold.setDate(threshold.getDate() - days);
    const result = await prisma.crmLead.deleteMany({
      where: {
        scope,
        isDeleted: true,
        deletedAt: { lte: threshold },
      },
    });
    return { deletedCount: result.count, enabled: true, days };
  },

  async restoreFromBin(leadId: string) {
    const existing = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!existing) throw new Error('Lead not found');
    if (!existing.isDeleted && existing.status !== CrmLeadStatus.NOT_INTERESTED) {
      throw new Error('Lead is not in the Bin');
    }
    return prisma.crmLead.update({
      where: { id: leadId },
      data: {
        isDeleted: false,
        deletedAt: null,
        notInterestedAt: null,
        notInterestedReason: null,
        notInterestedRemark: null,
        status: CrmLeadStatus.NOT_STARTED,
      },
    });
  },

  async bulkRestoreFromBin(leadIds: string[]) {
    const ids = [...new Set((leadIds || []).map((id) => String(id).trim()).filter(Boolean))];
    if (!ids.length) throw new Error('Select at least one lead to restore');
    let restored = 0;
    const results: { leadId: string; ok: boolean; error?: string }[] = [];
    for (const id of ids) {
      try {
        await this.restoreFromBin(id);
        restored++;
        results.push({ leadId: id, ok: true });
      } catch (e: any) {
        results.push({ leadId: id, ok: false, error: e?.message || 'Restore failed' });
      }
    }
    return { total: ids.length, restored, failed: ids.length - restored, results };
  },

  /** Hard-delete a lead that is already in the Bin (manual permanent delete). */
  async permanentlyDeleteFromBin(leadId: string, scope?: string) {
    const existing = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!existing) throw new Error('Lead not found');
    if (scope && existing.scope !== scope) {
      throw new Error('Lead scope mismatch');
    }
    const inBin =
      existing.isDeleted === true || existing.status === CrmLeadStatus.NOT_INTERESTED;
    if (!inBin) {
      throw new Error('Only leads in the Bin can be permanently deleted. Move to Bin first.');
    }
    if (existing.status === CrmLeadStatus.BOOKING_CONFIRMED) {
      throw new Error('Booking Confirmed leads cannot be permanently deleted.');
    }
    // Follow-ups cascade; call logs set null via schema
    await prisma.dealCommission.deleteMany({ where: { leadId } }).catch(() => null);
    await prisma.crmLead.delete({ where: { id: leadId } });
    return { deleted: true, leadId };
  },

  async bulkPermanentlyDeleteFromBin(leadIds: string[], scope?: string) {
    const ids = [...new Set((leadIds || []).map((id) => String(id).trim()).filter(Boolean))];
    if (!ids.length) throw new Error('Select at least one lead to delete permanently');
    let deleted = 0;
    const results: { leadId: string; ok: boolean; error?: string }[] = [];
    for (const id of ids) {
      try {
        await this.permanentlyDeleteFromBin(id, scope);
        deleted++;
        results.push({ leadId: id, ok: true });
      } catch (e: any) {
        results.push({ leadId: id, ok: false, error: e?.message || 'Delete failed' });
      }
    }
    return { total: ids.length, deleted, failed: ids.length - deleted, results };
  },

  async getBinLeads(
    module = 'PRE_SALES',
    scope: string = 'NB_DEVELOPER',
    maskOpts?: { role?: string; permissions?: Record<string, string[]> },
  ) {
    // Return leads marked as isDeleted: true OR marked as NOT_INTERESTED
    const retentionKey = scope === 'NB_FINSERVE' ? 'finserve_not_interested_retention_days' : 'not_interested_retention_days';
    const retentionSetting = await prisma.crmSetting.findUnique({
      where: { key: retentionKey },
    });
    const retentionDays = parseInt(retentionSetting?.value || '30', 10);
    const thresholdDate = new Date();
    thresholdDate.setDate(thresholdDate.getDate() - retentionDays);

    let items = await prisma.crmLead.findMany({
      where: {
        scope,
        OR: [
          { isDeleted: true },
          {
            status: CrmLeadStatus.NOT_INTERESTED,
            notInterestedAt: { lte: thresholdDate },
          },
        ],
      },
      orderBy: { updatedAt: 'desc' },
      include: {
        assignedTo: {
          include: { generalInfo: { select: { fullName: true } } },
        },
        telecaller: {
          include: { generalInfo: { select: { fullName: true } } },
        },
      },
    });
    if (scope === 'NB_FINSERVE') {
      items = await hydrateLeadsWithLoanApplications(items);
    }

    const maskPhones = await this.shouldMaskPhones({
      role: maskOpts?.role,
      permissions: maskOpts?.permissions,
      scope,
    });
    if (!maskPhones) return items;
    return items.map((item) => maskLeadPhones(item as any));
  },

  // ---------------------------------------------------------------------------
  // Follow-ups & Scheduled Calls (Only for Active Leads)
  // ---------------------------------------------------------------------------
  async getFollowUps(query: {
    leadId?: string;
    filter?: 'today' | 'upcoming' | 'all' | 'overdue';
    date?: string;
    scope?: string;
    userContext?: {
      userId?: string;
      employeeId?: number;
      role?: string;
      permissions?: Record<string, string[]>;
    };
  }) {
    const scope = query.scope || 'NB_DEVELOPER';
    let today: Date;
    if (query.date) {
      const [year, month, day] = query.date.split('-').map(Number);
      today = new Date(Date.UTC(year, month - 1, day, 0, 0, 0, 0));
    } else {
      const now = new Date();
      today = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate(), 0, 0, 0, 0));
    }

    const tomorrow = new Date(today.getTime() + 24 * 60 * 60 * 1000);

    // Strictly ensure follow-ups are only returned for ACTIVE (non-deleted / non-binned) leads
    const where: any = {
      lead: {
        isDeleted: false,
        scope,
      },
    };

    if (query.leadId) {
      where.leadId = query.leadId;
    }

    if (query.filter === 'today') {
      where.scheduledDate = {
        gte: today,
        lt: tomorrow,
      };
      where.status = 'PENDING';
    } else if (query.filter === 'upcoming') {
      where.scheduledDate = {
        gte: tomorrow,
      };
      where.status = { not: 'CANCELLED' };
    } else if (query.filter === 'overdue') {
      where.scheduledDate = {
        lt: today,
      };
      where.status = 'PENDING';
    }

    const userRole = query.userContext?.role?.toUpperCase() || '';
    const isAdmin = ['ADMIN', 'SUPER_ADMIN', 'SYSTEM_ADMIN'].includes(userRole);
    const userEmployeeId = query.userContext?.employeeId;
    const userId = query.userContext?.userId;

    if (!isAdmin) {
      if (userEmployeeId) {
        where.OR = [
          { assignedToId: userEmployeeId },
          ...(userId ? [{ createdById: userId }] : []),
          { lead: { isDeleted: false, scope, OR: [{ telecallerId: userEmployeeId }, { assignedToId: userEmployeeId }] } },
        ];
      } else if (userId) {
        where.createdById = userId;
      }
    }

    const followUps = await prisma.crmFollowUp.findMany({
      where,
      orderBy: [{ scheduledDate: 'asc' }, { scheduledTime: 'asc' }],
      include: {
        lead: {
          select: {
            id: true,
            name: true,
            phone: true,
            status: true,
            customFields: true,
          },
        },
        assignedTo: {
          include: { generalInfo: { select: { fullName: true } } },
        },
      },
    });

    const maskPhones = await this.shouldMaskPhones({
      role: query.userContext?.role,
      permissions: query.userContext?.permissions,
      scope,
    });
    if (!maskPhones) return followUps;
    return followUps.map((fu) => maskLeadPhones(fu as any));
  },

  async createFollowUp(dto: ScheduleFollowUpDto, createdById?: string) {
    const date = new Date(dto.scheduledDate);
    const remindBeforeMinutes =
      dto.remindBeforeMinutes === null
        ? null
        : dto.remindBeforeMinutes !== undefined && Number.isFinite(Number(dto.remindBeforeMinutes))
          ? Math.max(0, Math.min(1440, Math.round(Number(dto.remindBeforeMinutes))))
          : 10;

    // Look for existing PENDING follow-up for this lead to update (preventing duplicate active follow-ups)
    const existingFollowUp = await prisma.crmFollowUp.findFirst({
      where: {
        leadId: dto.leadId,
        status: 'PENDING',
      },
      orderBy: { createdAt: 'desc' },
    });

    let followUp;
    if (existingFollowUp) {
      followUp = await prisma.crmFollowUp.update({
        where: { id: existingFollowUp.id },
        data: {
          scheduledDate: date,
          scheduledTime: dto.scheduledTime,
          remindBeforeMinutes,
          remindedAt: null,
          remarks: dto.remarks !== undefined ? dto.remarks : existingFollowUp.remarks,
          assignedToId: dto.assignedToId !== undefined ? dto.assignedToId : existingFollowUp.assignedToId,
          ...(createdById && { createdById }),
        },
        include: {
          lead: true,
          assignedTo: {
            include: { generalInfo: { select: { fullName: true } } },
          },
        },
      });
    } else {
      followUp = await prisma.crmFollowUp.create({
        data: {
          leadId: dto.leadId,
          scheduledDate: date,
          scheduledTime: dto.scheduledTime,
          remindBeforeMinutes,
          remindedAt: null,
          remarks: dto.remarks,
          assignedToId: dto.assignedToId,
          createdById,
        },
        include: {
          lead: true,
          assignedTo: {
            include: { generalInfo: { select: { fullName: true } } },
          },
        },
      });
    }

    // Update lead status to FOLLOW_UP
    await prisma.crmLead.update({
      where: { id: dto.leadId },
      data: { status: CrmLeadStatus.FOLLOW_UP },
    });

    return followUp;
  },

  async completeFollowUp(id: string, remarks?: string) {
    return prisma.crmFollowUp.update({
      where: { id },
      data: {
        status: 'COMPLETED',
        ...(remarks && { remarks }),
      },
    });
  },

  async snoozeFollowUp(id: string, minutes = 10) {
    const mins = Math.max(1, Math.min(1440, Math.round(Number(minutes) || 10)));
    const IST_OFFSET_MS = 330 * 60 * 1000;
    const targetUtc = new Date(Date.now() + mins * 60 * 1000);
    const ist = new Date(targetUtc.getTime() + IST_OFFSET_MS);
    const dateOnly = new Date(Date.UTC(ist.getUTCFullYear(), ist.getUTCMonth(), ist.getUTCDate()));
    const hh = String(ist.getUTCHours()).padStart(2, '0');
    const mm = String(ist.getUTCMinutes()).padStart(2, '0');

    return prisma.crmFollowUp.update({
      where: { id },
      data: {
        scheduledDate: dateOnly,
        scheduledTime: `${hh}:${mm}`,
        remindBeforeMinutes: 0,
        remindedAt: null,
      },
      include: {
        lead: true,
        assignedTo: {
          include: { generalInfo: { select: { fullName: true } } },
        },
      },
    });
  },

  async getDueFollowUpReminders(params: {
    employeeId?: number | null;
    scope?: string;
    isAdmin?: boolean;
    role?: string | null;
    permissions?: Record<string, string[]> | null;
  }) {
    const IST_OFFSET_MS = 330 * 60 * 1000;
    const nowMs = Date.now();
    const lookback = new Date(nowMs - 36 * 60 * 60 * 1000);
    const lookahead = new Date(nowMs + 36 * 60 * 60 * 1000);

    const rows = await prisma.crmFollowUp.findMany({
      where: {
        status: 'PENDING',
        remindBeforeMinutes: { not: null },
        scheduledDate: { gte: lookback, lte: lookahead },
        lead: {
          isDeleted: false,
          ...(params.scope ? { scope: params.scope } : {}),
        },
        ...(params.employeeId && !params.isAdmin
          ? {
              OR: [
                { assignedToId: params.employeeId },
                { lead: { assignedToId: params.employeeId } },
                { lead: { telecallerId: params.employeeId } },
              ],
            }
          : {}),
      },
      include: {
        lead: {
          select: {
            id: true,
            name: true,
            phone: true,
            status: true,
            scope: true,
            channelPartnerName: true,
            leadSource: true,
            assignedToId: true,
            telecallerId: true,
          },
        },
      },
      orderBy: [{ scheduledDate: 'asc' }, { scheduledTime: 'asc' }],
      take: 30,
    });

    const due = rows
      .map((fu) => {
        const d = new Date(fu.scheduledDate);
        const rawTime = String(fu.scheduledTime || '10:00').trim().toUpperCase();
        const m12 = rawTime.match(/^(\d{1,2}):(\d{2})\s*(AM|PM)$/);
        let hh = 10;
        let mm = 0;
        if (m12) {
          hh = Number(m12[1]) % 12;
          if (m12[3] === 'PM') hh += 12;
          mm = Math.max(0, Math.min(59, Number(m12[2]) || 0));
        } else {
          const [hhStr, mmStr] = rawTime.split(':');
          hh = Math.max(0, Math.min(23, Number(hhStr) || 10));
          mm = Math.max(0, Math.min(59, Number(mmStr) || 0));
        }
        // scheduledDate is stored as UTC midnight for the IST calendar date
        const scheduledUtcMs =
          Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate(), hh, mm, 0) - IST_OFFSET_MS;
        const remindMin = fu.remindBeforeMinutes ?? 10;
        const triggerAtMs = scheduledUtcMs - remindMin * 60 * 1000;
        const minutesUntil = Math.round((scheduledUtcMs - nowMs) / 60000);
        return {
          ...fu,
          scheduledAtIso: new Date(scheduledUtcMs).toISOString(),
          triggerAtIso: new Date(triggerAtMs).toISOString(),
          minutesUntil,
          isDue: nowMs >= triggerAtMs && nowMs <= scheduledUtcMs + 12 * 60 * 60 * 1000,
        };
      })
      .filter((fu) => fu.isDue);

    const maskPhones = await this.shouldMaskPhones({
      role: params.role,
      permissions: params.permissions,
      scope: params.scope || 'NB_DEVELOPER',
    });
    if (!maskPhones) return due;
    return due.map((fu) => maskLeadPhones(fu as any));
  },

  // ---------------------------------------------------------------------------
  // Visitor Lookup & Check-In (Front Desk / Site Visit Desk)
  // ---------------------------------------------------------------------------
  async assertVisitorDeskAccess(userContext?: { employeeId?: number; role?: string }) {
    const isSuperAdmin = ['ADMIN', 'SUPER_ADMIN', 'SYSTEM_ADMIN'].includes(
      userContext?.role?.toUpperCase() || '',
    );
    if (isSuperAdmin) return;
    const settings = await this.getSettings('NB_DEVELOPER');
    const designatedId = settings.site_visit_desk_employee_id
      ? parseInt(String(settings.site_visit_desk_employee_id), 10)
      : null;
    if (!designatedId || userContext?.employeeId !== designatedId) {
      throw new Error(
        'Unauthorized: Only System Admins or the Designated Site Visit Desk In-Charge can use the Front Desk.',
      );
    }
  },

  async visitorLookup(phone: string, userContext?: { employeeId?: number; role?: string }) {
    await this.assertVisitorDeskAccess(userContext);
    if (!phone || !phone.trim()) {
      return { exists: false, message: 'Phone number is required' };
    }
    const cleanDigits = phone.replace(/\D/g, '');
    const last10 = cleanDigits.length >= 10 ? cleanDigits.slice(-10) : cleanDigits;

    const leads = await prisma.crmLead.findMany({
      where: {
        isDeleted: false,
        phone: {
          contains: last10,
        },
      },
      include: {
        assignedTo: {
          include: {
            generalInfo: {
              select: { fullName: true, designation: true },
            },
          },
        },
        telecaller: {
          include: {
            generalInfo: {
              select: { fullName: true, designation: true },
            },
          },
        },
        followUps: {
          where: { status: 'PENDING' },
          orderBy: { scheduledDate: 'desc' },
          take: 1,
        },
        cpTransfers: {
          orderBy: { transferredAt: 'desc' },
        },
      },
      orderBy: { updatedAt: 'desc' },
    });

    if (!leads || leads.length === 0) {
      return { exists: false, phone: last10 };
    }

    const lead = leads[0];

    // Check if scheduled for today
    let isScheduledToday = false;
    const now = new Date();
    const todayStr = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;

    if (lead.scheduledVisitAt) {
      const visitDate = new Date(lead.scheduledVisitAt);
      const visitStr = `${visitDate.getFullYear()}-${String(visitDate.getMonth() + 1).padStart(2, '0')}-${String(visitDate.getDate()).padStart(2, '0')}`;
      if (visitStr === todayStr) {
        isScheduledToday = true;
      }
    }

    if (!isScheduledToday && lead.followUps && lead.followUps.length > 0) {
      const fu = lead.followUps[0];
      const fuDate = new Date(fu.scheduledDate);
      const fuStr = `${fuDate.getFullYear()}-${String(fuDate.getMonth() + 1).padStart(2, '0')}-${String(fuDate.getDate()).padStart(2, '0')}`;
      if (fuStr === todayStr && lead.status === 'SCHEDULED_VISIT') {
        isScheduledToday = true;
      }
    }

    // Helper for visit wording: once, twice, thrice, N times
    const formatVisitCount = (count: number) => {
      if (count <= 1) return { wording: 'once', ordinal: '1st' };
      if (count === 2) return { wording: 'twice', ordinal: '2nd' };
      if (count === 3) return { wording: 'thrice', ordinal: '3rd' };
      return { wording: `${count} times`, ordinal: `${count}th` };
    };

    const custom = (lead.customFields as Record<string, any>) || {};
    const siteVisitsList: any[] = Array.isArray(custom.siteVisits) ? custom.siteVisits : [];
    let pastVisitCount = typeof custom.siteVisitCount === 'number' ? custom.siteVisitCount : siteVisitsList.length;
    if (pastVisitCount === 0 && (lead.status === 'SITE_VISIT_DONE' || lead.visitedAt)) {
      pastVisitCount = 1;
    }
    const nextVisitNumber = pastVisitCount + 1;
    const pastInfo = pastVisitCount > 0 ? formatVisitCount(pastVisitCount) : null;
    const nextInfo = formatVisitCount(nextVisitNumber);

    const previousSalesManager = lead.assignedTo ? {
      id: lead.assignedTo.id,
      fullName: lead.assignedTo.generalInfo?.fullName || `Employee #${lead.assignedTo.id}`,
      designation: lead.assignedTo.generalInfo?.designation || 'Sales Manager',
    } : null;

    const handledByTelecaller = lead.telecaller ? {
      id: lead.telecaller.id,
      fullName: lead.telecaller.generalInfo?.fullName || `Employee #${lead.telecaller.id}`,
      designation: lead.telecaller.generalInfo?.designation || 'Telecaller',
    } : null;

    return {
      exists: true,
      isScheduledToday,
      pastVisitCount,
      pastVisitWording: pastInfo?.wording || null,
      pastVisitOrdinal: pastInfo?.ordinal || null,
      nextVisitNumber,
      nextVisitWording: nextInfo.wording,
      nextVisitOrdinal: nextInfo.ordinal,
      previousSalesManager,
      handledByTelecaller,
      siteVisitsHistory: siteVisitsList,
      lead,
    };
  },

  async visitorCheckin(
    dto: {
      leadId?: string;
      phone: string;
      name?: string;
      assignedToId: number;
      leadSource?: string;
      channelPartnerName?: string;
      hubPartnerId?: string;
      transferToCpId?: string;
      transferToCpName?: string;
      referenceType?: string;
      referenceName?: string;
      remarks?: string;
    },
    userContext?: { userId?: string; employeeId?: number; role?: string },
  ) {
    const settings = await this.getSettings('NB_DEVELOPER');
    const designatedId = settings.site_visit_desk_employee_id
      ? parseInt(String(settings.site_visit_desk_employee_id), 10)
      : null;
    const isSuperAdmin = ['ADMIN', 'SUPER_ADMIN', 'SYSTEM_ADMIN'].includes(
      userContext?.role?.toUpperCase() || '',
    );
    if (!isSuperAdmin) {
      if (!designatedId || userContext?.employeeId !== designatedId) {
        throw new Error(
          'Unauthorized: Only System Admins or the Designated Site Visit Desk In-Charge can register visitors and assign sales representatives.',
        );
      }
    }

    if (!dto.assignedToId) {
      throw new Error('Assigned Sales Representative is required for visitor check-in');
    }

    const emp = await prisma.employee.findUnique({
      where: { id: dto.assignedToId },
      include: { generalInfo: { select: { fullName: true, designation: true } } },
    });
    if (!emp) {
      throw new Error('Assigned sales representative not found');
    }

    const now = new Date();

    const formatVisitCount = (count: number) => {
      if (count <= 1) return { wording: 'once', ordinal: '1st' };
      if (count === 2) return { wording: 'twice', ordinal: '2nd' };
      if (count === 3) return { wording: 'thrice', ordinal: '3rd' };
      return { wording: `${count} times`, ordinal: `${count}th` };
    };

    if (dto.leadId) {
      const existing = await prisma.crmLead.findUnique({
        where: { id: dto.leadId },
        include: {
          assignedTo: {
            include: { generalInfo: { select: { fullName: true, designation: true } } },
          },
        },
      });
      if (!existing) throw new Error('Lead not found');

      const custom = (existing.customFields as Record<string, any>) || {};
      const previousVisits: any[] = Array.isArray(custom.siteVisits) ? [...custom.siteVisits] : [];
      let pastVisitCount = typeof custom.siteVisitCount === 'number' ? custom.siteVisitCount : previousVisits.length;
      if (pastVisitCount === 0 && (existing.status === 'SITE_VISIT_DONE' || existing.visitedAt)) {
        pastVisitCount = 1;
      }
      const currentVisitNumber = pastVisitCount + 1;
      const { wording, ordinal } = formatVisitCount(currentVisitNumber);

      const salesRepName = emp.generalInfo?.fullName || `Employee #${emp.id}`;
      const previousManagerName = existing.assignedTo?.generalInfo?.fullName;
      const isReassigned = existing.assignedToId && existing.assignedToId !== emp.id;

      let logNote = `Site visit done ${wording} (${ordinal} visit). Assigned to ${salesRepName}.`;
      if (isReassigned && previousManagerName) {
        logNote += ` (Previously attended by ${previousManagerName}).`;
      }
      if (dto.remarks && dto.remarks.trim()) {
        logNote += ` Reception Notes: ${dto.remarks.trim()}`;
      }

      previousVisits.push({
        visitNumber: currentVisitNumber,
        wording,
        ordinal,
        visitedAt: now.toISOString(),
        salesRepId: emp.id,
        salesRepName,
        previousRepName: previousManagerName,
        remarks: dto.remarks?.trim() || null,
      });

      const shouldReassignOwner = Boolean((dto as any).reassignAssignedTo === true && isSuperAdmin);
      const updated = await prisma.crmLead.update({
        where: { id: dto.leadId },
        data: {
          status: 'SITE_VISIT_DONE',
          visitedAt: now,
          scheduledVisitAt: existing.scheduledVisitAt || now,
          assignedToId: shouldReassignOwner ? emp.id : (existing.assignedToId ?? emp.id),
          telecallerId: telecallerIdForDirectSalesAssign(
            existing.telecallerId,
            shouldReassignOwner ? emp.id : (existing.assignedToId ?? emp.id),
          ),
          customFields: {
            ...custom,
            siteVisitCount: currentVisitNumber,
            lastVisitWording: wording,
            lastVisitOrdinal: ordinal,
            currentlyHandledById: emp.id,
            currentlyHandledByName: salesRepName,
            siteVisits: previousVisits,
          },
          ...(dto.leadSource && { leadSource: dto.leadSource }),
          ...(dto.channelPartnerName && { channelPartnerName: dto.channelPartnerName }),
          ...(dto.hubPartnerId && { hubPartnerId: dto.hubPartnerId }),
          ...(dto.referenceType && { referenceType: dto.referenceType }),
          ...(dto.referenceName && { referenceName: dto.referenceName }),
        },
        include: {
          assignedTo: {
            include: { generalInfo: { select: { fullName: true, designation: true } } },
          },
          campaign: { select: { project: { select: { name: true } } } },
        },
      });

      await prisma.crmFollowUp.create({
        data: {
          leadId: existing.id,
          scheduledDate: now,
          scheduledTime: `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`,
          status: 'COMPLETED',
          remarks: logNote,
          assignedToId: emp.id,
          createdById: userContext?.userId,
        },
      });

      // If customer arrived with a different registered Channel Partner, transfer lead & record full history
      if (dto.transferToCpId && dto.transferToCpId.trim().length > 0) {
        await this.transferLeadToCp(
          existing.id,
          {
            toCpId: dto.transferToCpId.trim(),
            toCpName: dto.transferToCpName?.trim(),
            remarks: dto.remarks?.trim() || 'Customer visited Site Visit Desk with another registered Channel Partner.',
            source: 'CRM_VISITOR_DESK',
          },
          userContext,
        );
      }

      // WhatsApp Automation: Post Site Visit Follow-up & Feedback
      whatsappService
        .triggerEvent('SITE_VISIT_DONE', updated, {
          projectName: (updated as any).campaign?.project?.name || 'Legacy Tower',
          agentName: emp.generalInfo?.fullName,
        })
        .catch((err) => console.error('[CRM WhatsApp Hook Error - Visitor Checkin]:', err));

      return updated;
    }

    // New visitor registration
    if (!dto.phone || !dto.name) {
      throw new Error('Name and Phone are required for new visitor check-in');
    }

    const cleanDigits = dto.phone.replace(/\D/g, '');
    const defaultCamp = await this.ensureDefaultCampaign('PRE_SALES');

    const { wording, ordinal } = formatVisitCount(1);
    const salesRepName = emp.generalInfo?.fullName || `Employee #${emp.id}`;
    let logNote = `Site visit done ${wording} (${ordinal} visit). Assigned to ${salesRepName}.`;
    if (dto.remarks && dto.remarks.trim()) {
      logNote += ` Reception Notes: ${dto.remarks.trim()}`;
    }

    const newLead = await prisma.crmLead.create({
      data: {
        campaignId: defaultCamp.id,
        phone: cleanDigits || dto.phone,
        name: dto.name.trim(),
        status: 'SITE_VISIT_DONE',
        scheduledVisitAt: now,
        visitedAt: now,
        assignedToId: emp.id,
        telecallerId: emp.id,
        leadSource: dto.leadSource || 'Walk IN',
        channelPartnerName: dto.channelPartnerName,
        hubPartnerId: dto.hubPartnerId || null,
        referenceType: dto.referenceType,
        referenceName: dto.referenceName,
        createdById: userContext?.userId,
        customFields: {
          source: dto.leadSource || 'Walk IN',
          siteVisitCount: 1,
          lastVisitWording: 'once',
          lastVisitOrdinal: '1st',
          siteVisits: [
            {
              visitNumber: 1,
              wording: 'once',
              ordinal: '1st',
              visitedAt: now.toISOString(),
              salesRepId: emp.id,
              salesRepName,
              remarks: dto.remarks?.trim() || null,
            },
          ],
          ...(dto.channelPartnerName && { channel_partner: dto.channelPartnerName }),
          ...(dto.hubPartnerId && { hub_partner_id: dto.hubPartnerId }),
          ...(dto.referenceType && { reference_type: dto.referenceType }),
          ...(dto.referenceName && { reference_name: dto.referenceName }),
        },
      },
      include: {
        assignedTo: {
          include: { generalInfo: { select: { fullName: true, designation: true } } },
        },
      },
    });

    await prisma.crmFollowUp.create({
      data: {
        leadId: newLead.id,
        scheduledDate: now,
        scheduledTime: `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`,
        status: 'COMPLETED',
        remarks: logNote,
        assignedToId: emp.id,
        createdById: userContext?.userId,
      },
    });

    // WhatsApp Automation: Post Site Visit Follow-up & Feedback on new walk-in registration
    whatsappService
      .triggerEvent('SITE_VISIT_DONE', newLead, {
        projectName: 'Legacy Tower',
        agentName: emp.generalInfo?.fullName,
      })
      .catch((err) => console.error('[CRM WhatsApp Hook Error - Walkin Visitor]:', err));

    return newLead;
  },

  /**
   * Transfer a customer lead from one Channel Partner to another registered NB Hub Channel Partner.
   * Validates that the target CP is registered in NB Hub and records full transfer history.
   */
  async transferLeadToCp(
    leadId: string,
    dto: {
      toCpId: string;
      toCpName?: string;
      remarks?: string;
      source?: string;
    },
    userContext?: { userId?: string; employeeId?: number; role?: string },
  ) {
    if (!dto.toCpId || !dto.toCpId.trim()) {
      throw new Error('Target registered Channel Partner ID is required');
    }

    const lead = await prisma.crmLead.findUnique({
      where: { id: leadId },
      include: {
        assignedTo: {
          include: { generalInfo: { select: { fullName: true } } },
        },
      },
    });
    if (!lead) {
      throw new Error('Customer lead not found');
    }

    // Validate target CP is registered in NB Hub
    const registeredPartners = await hubApiService.listChannelPartners();
    const partnerContactName = (p: any) =>
      String(p.contact_person_name || p.fullName || '').trim();
    const partnerFirmName = (p: any) =>
      String(p.company_or_firm_name || p.firmName || '').trim();

    const targetCp = registeredPartners.find(
      (p) =>
        p.id === dto.toCpId.trim() ||
        (p.phone && p.phone === dto.toCpId.trim()) ||
        (dto.toCpName &&
          (partnerContactName(p).toLowerCase() === dto.toCpName.trim().toLowerCase() ||
            partnerFirmName(p).toLowerCase() === dto.toCpName.trim().toLowerCase())),
    );
    if (!targetCp) {
      throw new Error('Target Channel Partner must be registered in NB Hub before transferring a customer lead.');
    }

    const targetCpName = partnerContactName(targetCp) || partnerFirmName(targetCp) || dto.toCpName || 'Registered CP';
    const targetCpFirm = partnerFirmName(targetCp) || null;

    // Resolve previous CP details (if any)
    let fromCpId = lead.hubPartnerId || null;
    const fromCpName = lead.channelPartnerName || null;
    let fromCpFirm: string | null = null;
    if (fromCpId || fromCpName) {
      const prevCp = registeredPartners.find(
        (p) =>
          (fromCpId && p.id === fromCpId) ||
          (fromCpName &&
            (partnerContactName(p).toLowerCase() === fromCpName.trim().toLowerCase() ||
              partnerFirmName(p).toLowerCase() === fromCpName.trim().toLowerCase())),
      );
      if (prevCp) {
        fromCpId = prevCp.id;
        fromCpFirm = partnerFirmName(prevCp) || null;
      }
    }

    if (fromCpId && fromCpId === targetCp.id) {
      throw new Error(`This customer lead is already assigned to ${targetCpName}.`);
    }

    // Resolve actor name
    let transferredByName: string | null = null;
    if (userContext?.employeeId) {
      const actor = await prisma.employee.findUnique({
        where: { id: userContext.employeeId },
        include: { generalInfo: { select: { fullName: true } } },
      });
      transferredByName = actor?.generalInfo?.fullName || null;
    }

    const now = new Date();
    const historyEntry = await prisma.crmCpTransferHistory.create({
      data: {
        leadId: lead.id,
        fromCpId,
        fromCpName,
        toCpId: targetCp.id,
        toCpName: targetCpName,
        remarks: dto.remarks?.trim() || null,
        source: dto.source || 'VISITOR_DESK',
        transferredById: userContext?.userId || null,
        transferredByName,
        transferredAt: now,
      },
    });

    const existingCustom = (lead.customFields as Record<string, any>) || {};
    const existingEvents: any[] = Array.isArray(existingCustom.events) ? [...existingCustom.events] : [];
    const existingCpHistory: any[] = Array.isArray(existingCustom.cpHistory) ? [...existingCustom.cpHistory] : [];

    existingCpHistory.push({
      id: historyEntry.id,
      fromCpId,
      fromCpName: fromCpName || 'Direct / Unassigned',
      toCpId: targetCp.id,
      toCpName: targetCpName,
      toCpFirm: targetCpFirm,
      remarks: dto.remarks?.trim() || null,
      source: dto.source || 'VISITOR_DESK',
      transferredByName,
      transferredAt: now.toISOString(),
    });

    existingEvents.push({
      type: 'CP_TRANSFERRED',
      fromCpName: fromCpName || 'Direct / Unassigned',
      toCpName: targetCpName,
      remarks: dto.remarks?.trim() || null,
      by: transferredByName || 'Desk / Admin',
      timestamp: now.toISOString(),
    });

    const updatedLead = await prisma.crmLead.update({
      where: { id: lead.id },
      data: {
        hubPartnerId: targetCp.id,
        channelPartnerName: targetCpName,
        leadSource: lead.leadSource && lead.leadSource !== 'Walk IN' ? lead.leadSource : 'Channel Partner',
        customFields: {
          ...existingCustom,
          channel_partner: targetCpName,
          CP_Firm_Name: targetCpFirm || targetCpName,
          hub_partner_id: targetCp.id,
          isCpTransferred: true,
          cpTransferCount: existingCpHistory.length,
          cpHistory: existingCpHistory,
          events: existingEvents,
        },
      },
      include: {
        assignedTo: {
          include: { generalInfo: { select: { fullName: true, designation: true } } },
        },
        cpTransfers: {
          orderBy: { transferredAt: 'desc' },
        },
      },
    });

    const remarkText = `CP Lead Transfer: ${fromCpName || 'Direct'} -> ${targetCpName}${targetCpFirm ? ` (${targetCpFirm})` : ''}.${dto.remarks?.trim() ? ` Reason: ${dto.remarks.trim()}` : ''}`;
    if (lead.assignedToId) {
      await prisma.crmFollowUp.create({
        data: {
          leadId: lead.id,
          scheduledDate: now,
          scheduledTime: `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`,
          status: 'COMPLETED',
          remarks: remarkText,
          assignedToId: lead.assignedToId,
          createdById: userContext?.userId,
        },
      });
    }

    try {
      const { notifyUsers } = await import('../push/notifyUsers');
      const [empUsers, hubAdmins] = await Promise.all([
        lead.assignedToId
          ? prisma.user.findMany({
              where: { employeeId: lead.assignedToId, isActive: true, deletedAt: null },
              select: { id: true },
            })
          : Promise.resolve([]),
        prisma.app2HubAdmin.findMany({
          where: { isActive: true, userId: { not: null } },
          select: { userId: true },
        }),
      ]);
      const recipientIds = [
        ...empUsers.map((u) => u.id),
        ...hubAdmins.map((a) => a.userId).filter((u): u is string => Boolean(u)),
      ];
      if (recipientIds.length) {
        void notifyUsers({
          userIds: recipientIds,
          title: 'Partner lead transferred',
          body: `${lead.name || 'Lead'} transferred to ${targetCpName}`,
          kind: 'crm_transfer',
          path: `/crm/leads/${encodeURIComponent(lead.id)}`,
          id: `cp-transfer:${historyEntry.id}`,
          catalogKey: 'crm_lead',
          skipPermissionFilter: true,
        });
      }
    } catch (_) {}

    return {
      lead: updatedLead,
      transfer: historyEntry,
    };
  },

  async addLeadComment(
    leadId: string,
    textInput: string,
    actor?: { userId?: string; employeeId?: number; authorName?: string },
  ) {
    const cleanText = String(textInput || '').trim();
    if (!cleanText) throw new Error('Comment text is required');
    const existing = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!existing) throw new Error('Lead not found');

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
    if (!authorName) authorName = 'User';

    const nowIso = new Date().toISOString();
    const eventEntry = {
      type: 'COMMENT',
      summary: cleanText,
      by: authorName,
      at: nowIso,
    };
    const cf = (existing.customFields as Record<string, any>) || {};
    const events = Array.isArray(cf.leadEventHistory) ? [...cf.leadEventHistory] : [];
    events.push(eventEntry);

    const updatedLead = await prisma.crmLead.update({
      where: { id: leadId },
      data: { customFields: { ...cf, leadEventHistory: events } },
    });

    // Mirror to any linked VisitorLog entries so Visitor Desk shows the comment too
    try {
      const linkedLogs = await (prisma as any).visitorLog.findMany({
        where: { crmLeadId: leadId },
        select: { id: true, comments: true },
      });
      for (const log of linkedLogs) {
        const prev = Array.isArray(log.comments) ? [...log.comments] : [];
        await (prisma as any).visitorLog.update({
          where: { id: log.id },
          data: {
            comments: [{ id: `${Date.now()}`, text: cleanText, by: authorName, at: nowIso }, ...prev],
          },
        });
      }
      if (linkedLogs.length > 0) {
        const { emitErpUpdate } = await import('../collaboration/socket');
        emitErpUpdate('visitors', 'desk', 'comment');
      }
    } catch (_) {}

    try {
      const { emitCrmUpdate } = await import('../collaboration/socket');
      emitCrmUpdate({ leadId, reason: 'comment', scope: existing.scope });
    } catch (_) {}

    return { comment: eventEntry, lead: updatedLead };
  },

  /**
   * Clear duplicate flag on a lead ("Mark as Unique / Not Duplicate") when
   * an operator confirms a Visitor CP / duplicate-flagged lead is actually unique.
   */
  async markLeadUnique(
    leadId: string,
    userContext?: { userId?: string; employeeId?: number; role?: string },
  ) {
    const lead = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!lead) throw new Error('Lead not found');

    let actorName = 'Admin / Staff';
    if (userContext?.employeeId) {
      const actor = await prisma.employee.findUnique({
        where: { id: userContext.employeeId },
        include: { generalInfo: { select: { fullName: true } } },
      });
      if (actor?.generalInfo?.fullName) actorName = actor.generalInfo.fullName;
    }

    const now = new Date();
    const custom = (lead.customFields as Record<string, any>) || {};
    const events: any[] = Array.isArray(custom.events) ? [...custom.events] : [];
    events.push({
      type: 'MARKED_UNIQUE',
      by: actorName,
      timestamp: now.toISOString(),
    });

    const updated = await prisma.crmLead.update({
      where: { id: leadId },
      data: {
        customFields: {
          ...custom,
          isDuplicate: false,
          markedUniqueAt: now.toISOString(),
          markedUniqueBy: actorName,
          events,
        },
      },
      include: {
        assignedTo: {
          include: { generalInfo: { select: { fullName: true, designation: true } } },
        },
      },
    });

    try {
      emitErpUpdate('crm', 'leads', 'mark-unique');
    } catch (_) {}

    return updated;
  },

  // ---------------------------------------------------------------------------
  // Settings & 9ance Cloud Telephony
  // ---------------------------------------------------------------------------
  async getSettings(scope: string = 'NB_DEVELOPER') {
    const isFinserve = scope === 'NB_FINSERVE';
    const settings = await prisma.crmSetting.findMany();
    const map: Record<string, string> = {
      nineance_base_url: 'https://crmapi.9ance.com',
      nineance_email: '',
      nineance_password: '',
      nineance_api_key: '',
      nineance_api_secret: '',
      nineance_provider_key: 'indiavoice',
      nineance_display_name: isFinserve ? 'NB Capital Dialer' : 'NB Infra Projects LTD. Dialer',
      nineance_webhook_token: '',
      nineance_webhook_url: '',
      nineance_default_did_id: '',
      nineance_connected: 'false',
      elision_api_url: '',
      elision_user_id: '',
      elision_did: '',
      elision_route_number: '',
      elision_default_agent_number: '',
      elision_api_key: '',
      elision_campaign_id: '',
      elision_agent_id: '',
      not_interested_retention_days: '30',
      bin_retention_days: '30',
      bin_auto_delete_enabled: 'false',
      not_interested_reasons: JSON.stringify([
        'Budget mismatch',
        'Found somewhere else',
        'Locality mismatch',
        'Others',
      ]),
      /** CNR (Call Not Received) remark dropdown options for Pre-Sales */
      cnr_remarks: JSON.stringify([
        'Call Rejected',
        'Other Call Busy',
        'Call Disconnected / Call Cut',
        'Forwarded to Voicemail',
        'Switched Off',
        'Not Reachable',
        'Network Error',
        'Other (please specify)',
      ]),
      lead_sources: JSON.stringify([
        'Walk IN',
        'Channel Partner',
        'Reference',
      ]),
      budget_ranges: JSON.stringify([
        'Below 50 Lakh',
        '50 Lakh - 1 Cr',
        '1 Cr - 2 Cr',
        '2 Cr - 3 Cr',
        '3 Cr - 5 Cr',
        '5 Cr+',
      ]),
      reference_types: JSON.stringify([
        'B2B',
        'Employee',
        'Other Client',
      ]),
      site_visit_desk_employee_id: '',
      /** When set: Channel Partner leads are visible to this employee + admins only */
      cp_leads_viewer_employee_id: '',
      /** Destination PRE_SALES campaign for leads imported from NB Hub */
      hub_import_campaign_name: 'Visitor Desk',
      /** When true, Hub imports reject an existing 10-digit mobile */
      hub_import_reject_duplicates: 'true',
      /** Lead source written on Hub-imported CP leads. {channelPartnerName} and {name} are replaced. */
      hub_import_lead_source_pattern: 'CP-{channelPartnerName}',
      kpi_show_active_leads: 'true',
      kpi_show_today_followups: 'true',
      kpi_show_interested_deals: 'true',
      kpi_show_bin_count: 'true',
      kpi_show_total_calls: 'true',
      kpi_show_answered_calls: 'true',
      kpi_show_missed_calls: 'true',
      kpi_show_talk_time: 'true',
      kpi_show_fresh_leads: 'true',
      kpi_show_conversion_rate: 'true',
      /** Editable dashboard KPI analysis copy (definition / calculation / action) */
      kpi_analysis_catalog: JSON.stringify(DEFAULT_KPI_ANALYSIS_CATALOG),
      excel_assigned_telecaller_ids: JSON.stringify([]),
      webhook_assigned_telecaller_ids: JSON.stringify([]),
      google_assigned_telecaller_ids: JSON.stringify([]),
      /** Employee codes granted NB Hub admin access (synced to app2_hub_admins) */
      hub_admin_employee_codes: JSON.stringify([]),
      crm_number_masking_enabled: 'false',
      max_telecaller_active_workload: '20',
      telecaller_max_workload_map: JSON.stringify({}),
      untouched_lead_timeout_minutes: '30',
      idle_timeout_minutes: '5',
      quotation_general_remarks: `1. Prices and availability are subject to change without prior notice.
2. Applicable Government GST and Stamp Duty charges are subject to statutory revisions.
3. Booking is subject to clearance of booking token and standard terms of agreement.
4. All payments to be made via Cheque / Demand Draft / RTGS in favor of NB Infra Projects LTD.`,
      /** CRM deal payment term templates: [{ id, name, lines: [{ name, percentage, months }] }] — each template lines must total 100% */
      payment_term_templates: JSON.stringify([
        {
          id: 'pt_default_2080',
          name: '20:80 Plan',
          lines: [
            { name: 'Booking Amount', percentage: 10, months: 0 },
            { name: 'Within 30 Days / Agreement', percentage: 10, months: 1 },
            { name: 'On Possession', percentage: 80, months: 12 },
          ],
        },
      ]),
      /** Booking form PDF legal copy — use {{TOKEN_AMOUNT}} where the paid/promised token should appear */
      booking_form_tnc_page1: JSON.stringify([
        'The Purchaser(s) shall pay Token Amount of {{TOKEN_AMOUNT}} at the time of booking.',
        'The Purchaser(s) shall pay 30% of the Banakhat Amount within 60 days of booking.',
        'Thereafter installments shall be paid as per Construction Stage.',
        'The Developer / Company reserves the right to charge interest if payments are not made as per the construction stage / payment schedule.',
        'The Purchaser is responsible for getting the loan sanctioned within 30 days of booking and must provide a copy of the sanction letter to the Developer.',
        'Legal charges, stamp duty, registration fees, GST, development Charges, PLC charges, floor charges, society maintenance expense & deposit and any other charges will be extra.',
        'The Developer has the liberty to cancel / rescind the booking without notice if the terms & conditions or payment schedule are not followed.',
      ]),
      booking_form_tnc_page2: JSON.stringify([
        'If the booking is cancelled, the Developer reserves the right to forfeit 10% of the original sale price. Any refund (if applicable) shall be issued only after a new customer books the same flat and pays.',
        'After serving a cancellation notice, the Developer may enter into a fresh booking with a new buyer. The Developer also reserves the right to make changes and charge separately for any additional work.',
        'The customer shall accept any future increase in government charges. Paid government duties are non-refundable.',
        'Prices are subject to changes without prior notice.',
        'Transfer of booking / allotment shall be at the sole discretion of the Developer.',
        'I / We hereby declare that I / We have read and understood all the terms and conditions stated herein and agree to abide by the same.',
      ]),
      booking_form_other_info: JSON.stringify([
        'No deduction for any removal of partition wall, window, grill and bathroom & any other.',
        "I/We have read and understood the contents stated hereto and hereunto and spontaneously in free consent and spontaneously applied for booking of the flat described in the booking application form enclosed herewith duly signed by me/us. The said application shall not be as a final 'Agreement for Sale'.",
      ]),
      booking_form_declaration: JSON.stringify([
        'I declare that I have fully read, heard and understood the project layout, plot plan and methodology and terms and conditions of the company. I agree with all the terms and conditions of the company.',
      ]),
      loan_types: JSON.stringify([
        'Home Loan',
        'Personal Loan',
        'Business Loan',
        'Mortgage / LAP',
        'Auto Loan',
        'Education Loan',
      ]),
      loan_doc_types: JSON.stringify([
        { id: 'pan_card', name: 'PAN Card', maxFileSizeMb: 5, allowedFormats: ['pdf', 'jpg', 'jpeg', 'png'] },
        { id: 'aadhaar_card', name: 'Aadhaar Card', maxFileSizeMb: 5, allowedFormats: ['pdf', 'jpg', 'jpeg', 'png'] },
        { id: 'salary_slips', name: 'Salary Slips (Last 3 Months)', maxFileSizeMb: 10, allowedFormats: ['pdf', 'jpg', 'png'] },
        { id: 'bank_statement', name: 'Bank Statement (Last 6 Months)', maxFileSizeMb: 15, allowedFormats: ['pdf'] },
        { id: 'itr_docs', name: 'ITR / Form 16 (Last 2 Years)', maxFileSizeMb: 10, allowedFormats: ['pdf'] },
        { id: 'property_docs', name: 'Property Chain Deeds / Title / Registry', maxFileSizeMb: 25, allowedFormats: ['pdf'] },
        { id: 'business_proof', name: 'Business Registration / GST Certificate', maxFileSizeMb: 10, allowedFormats: ['pdf', 'jpg', 'png'] },
        { id: 'utility_bill', name: 'Utility Bill / Residence Proof', maxFileSizeMb: 5, allowedFormats: ['pdf', 'jpg', 'jpeg', 'png'] },
      ]),
      loan_type_docs_map: JSON.stringify({
        'Home Loan': ['pan_card', 'aadhaar_card', 'salary_slips', 'bank_statement', 'property_docs'],
        'Personal Loan': ['pan_card', 'aadhaar_card', 'salary_slips', 'bank_statement'],
        'Business Loan': ['pan_card', 'aadhaar_card', 'bank_statement', 'itr_docs', 'business_proof'],
        'Mortgage / LAP': ['pan_card', 'aadhaar_card', 'bank_statement', 'property_docs', 'itr_docs'],
        'Auto Loan': ['pan_card', 'aadhaar_card', 'salary_slips', 'bank_statement'],
        'Education Loan': ['pan_card', 'aadhaar_card', 'bank_statement', 'salary_slips'],
      }),
      finserve_application_fields: JSON.stringify([
        { key: 'mobileNo', label: 'Mobile No', section: 'PERSONAL', type: 'phone', required: true, enabled: true },
        { key: 'alternateNo', label: 'Alternate No', section: 'PERSONAL', type: 'phone', required: false, enabled: true },
        { key: 'personalEmail', label: 'Personal Mail ID', section: 'PERSONAL', type: 'email', required: true, enabled: true },
        { key: 'maritalStatus', label: 'Marital Status', section: 'PERSONAL', type: 'select', options: ['Single', 'Married', 'Divorced', 'Widowed'], required: true, enabled: true },
        { key: 'motherName', label: 'Mother Name', section: 'PERSONAL', type: 'text', required: true, enabled: true },
        { key: 'spouseName', label: 'Spouse Name', section: 'PERSONAL', type: 'text', required: false, enabled: true },
        { key: 'education', label: 'Education', section: 'PERSONAL', type: 'select', options: ['High School', 'Graduate', 'Post Graduate', 'Doctorate', 'Professional', 'Other'], required: true, enabled: true },
        { key: 'currentAddress', label: 'Current Address', section: 'PERSONAL', type: 'textarea', required: true, enabled: true },
        { key: 'currentAddressType', label: 'Current Address (Rent/Owned)', section: 'PERSONAL', type: 'select', options: ['Owned', 'Rented', 'Parental', 'Company Provided'], required: true, enabled: true },
        { key: 'permanentAddress', label: 'Permanent Address', section: 'PERSONAL', type: 'textarea', required: true, enabled: true },
        { key: 'permanentAddressType', label: 'Permanent Address (Rent/Owned)', section: 'PERSONAL', type: 'select', options: ['Owned', 'Rented', 'Parental'], required: true, enabled: true },
        { key: 'requiredLoanAmount', label: 'Require Loan Amount', section: 'PERSONAL', type: 'number', required: true, enabled: true },
        { key: 'loanPurpose', label: 'Loan Purpose', section: 'PERSONAL', type: 'text', required: true, enabled: true },

        { key: 'companyName', label: 'Company Name', section: 'COMPANY', type: 'text', required: true, enabled: true },
        { key: 'companyAddress', label: 'Company Address', section: 'COMPANY', type: 'textarea', required: true, enabled: true },
        { key: 'currentWorkExp', label: 'Current Work Exp', section: 'COMPANY', type: 'text', required: true, enabled: true },
        { key: 'totalWorkExp', label: 'Total Work Exp', section: 'COMPANY', type: 'text', required: true, enabled: true },
        { key: 'officialEmail', label: 'Official Mail ID', section: 'COMPANY', type: 'email', required: false, enabled: true },
        { key: 'officeLandlineNo', label: 'Office Landline No', section: 'COMPANY', type: 'phone', required: false, enabled: true },

        { key: 'ref1Name', label: '1. Name', section: 'REFERENCE', type: 'text', required: true, enabled: true },
        { key: 'ref1Mobile', label: '1. Mobile No', section: 'REFERENCE', type: 'phone', required: true, enabled: true },
        { key: 'ref1Relation', label: '1. Relation', section: 'REFERENCE', type: 'text', required: true, enabled: true },
        { key: 'ref1Address', label: '1. Address', section: 'REFERENCE', type: 'textarea', required: true, enabled: true },

        { key: 'ref2Name', label: '2. Name', section: 'REFERENCE', type: 'text', required: true, enabled: true },
        { key: 'ref2Mobile', label: '2. Mobile No', section: 'REFERENCE', type: 'phone', required: true, enabled: true },
        { key: 'ref2Relation', label: '2. Relation', section: 'REFERENCE', type: 'text', required: true, enabled: true },
        { key: 'ref2Address', label: '2. Address', section: 'REFERENCE', type: 'textarea', required: true, enabled: true },
      ]),
    };

    if (isFinserve) {
      for (const s of settings) {
        if (s.key.startsWith('finserve_')) {
          const rawKey = s.key.substring('finserve_'.length);
          if (s.value !== undefined && s.value !== null) {
            map[rawKey] = s.value;
          }
        }
      }
    } else {
      for (const s of settings) {
        if (!s.key.startsWith('finserve_')) {
          if (s.value !== undefined && s.value !== null) {
            map[s.key] = s.value;
          }
        }
      }
    }

    // Overlay masked 9ance public fields (never expose raw secrets)
    try {
      const nine = await telephonyService.getPublicNineanceFields(scope);
      Object.assign(map, nine);
    } catch (_) {}

    // Merge KPI analysis catalog with defaults so new keys always appear
    map.kpi_analysis_catalog = JSON.stringify(
      mergeKpiAnalysisCatalog(map.kpi_analysis_catalog),
    );

    if (!map.hub_import_campaign_name && map.hubImportCampaignName) {
      map.hub_import_campaign_name = map.hubImportCampaignName;
    }
    if (!map.hub_import_reject_duplicates && map.hubImportRejectDuplicates) {
      map.hub_import_reject_duplicates = map.hubImportRejectDuplicates;
    }
    if (!map.hub_import_lead_source_pattern && map.hubImportLeadSourcePattern) {
      map.hub_import_lead_source_pattern = map.hubImportLeadSourcePattern;
    }

    return map;
  },

  async updateSettings(dto: UpdateCrmSettingsDto, updatedBy?: string, scope: string = 'NB_DEVELOPER') {
    const isFinserve = scope === 'NB_FINSERVE';

    // Route 9ance credential fields through telephony service (handles masking)
    const nineKeys = [
      'nineance_base_url',
      'nineance_email',
      'nineance_password',
      'nineance_api_key',
      'nineance_api_secret',
      'nineance_provider_key',
      'nineance_display_name',
      'nineance_default_did_id',
    ];
    const nineDto: Record<string, any> = {};
    let hasNine = false;
    for (const k of nineKeys) {
      if (dto[k] !== undefined) {
        nineDto[k] = dto[k];
        hasNine = true;
        delete (dto as any)[k];
      }
    }
    if (hasNine) {
      await telephonyService.saveNineanceCredentials(nineDto, updatedBy, scope);
    }

    const hubImportAliases: Record<string, string> = {
      hubImportCampaignName: 'hub_import_campaign_name',
      hubImportRejectDuplicates: 'hub_import_reject_duplicates',
      hubImportLeadSourcePattern: 'hub_import_lead_source_pattern',
    };
    for (const [alias, canonical] of Object.entries(hubImportAliases)) {
      if ((dto as any)[alias] !== undefined && (dto as any)[canonical] === undefined) {
        (dto as any)[canonical] = (dto as any)[alias];
      }
      delete (dto as any)[alias];
    }

    const maskingKey = isFinserve ? 'finserve_crm_number_masking_enabled' : 'crm_number_masking_enabled';
    const incomingMasking = (dto as any).crm_number_masking_enabled;
    let maskingTurnedOn = false;
    if (incomingMasking !== undefined) {
      const previous = await prisma.crmSetting.findUnique({ where: { key: maskingKey } });
      maskingTurnedOn = String(incomingMasking) === 'true' && String(previous?.value ?? 'false') !== 'true';
    }

    const entries = Object.entries(dto);
    for (const [key, value] of entries) {
      if (value !== undefined) {
        // Stop writing legacy Elision keys
        if (key.startsWith('elision_')) continue;
        const dbKey = isFinserve ? `finserve_${key}` : key;
        const serializedValue = Array.isArray(value) || (typeof value === 'object' && value !== null)
          ? JSON.stringify(value)
          : String(value);
        await prisma.crmSetting.upsert({
          where: { key: dbKey },
          update: { value: serializedValue, updatedBy },
          create: { key: dbKey, value: serializedValue, updatedBy },
        });
      }
    }

    // If Finserve loan_types were updated, synchronize options in crm_column_configs safely
    if (isFinserve && dto.loan_types !== undefined) {
      let optionsList: string[] = [];
      try {
        optionsList = Array.isArray(dto.loan_types)
          ? dto.loan_types
          : JSON.parse(dto.loan_types);
      } catch (_) {}
      if (Array.isArray(optionsList) && optionsList.length > 0) {
        await prisma.crmColumnConfig.updateMany({
          where: {
            scope: 'NB_FINSERVE',
            columnKey: 'Loan_Type',
          },
          data: {
            label: 'Type of Loan',
            dataType: 'SELECT',
            options: optionsList,
          },
        });
      }
    }

    if (maskingTurnedOn) {
      await this.revokeFullPhoneNumberAccess();
    }

    return this.getSettings(scope);
  },

  /**
   * Employees considered for Pre-Sales presence / auto-dispatch / workload:
   * - Anyone who currently has a lead assigned (telecaller OR sales assignee), OR
   * - Anyone who entered/created a lead in this CRM scope, OR
   * - Anyone in Excel/Meta/Google assignment pools, OR
   * - Classic telecaller role/designation holders with CRM permission
   * Excludes ITADMIN (and other admin roles). Punch-in + screen idle + workload
   * are applied by callers via options / capacity checks.
   */
  async getEligibleTelecallers(
    scope: string = 'NB_DEVELOPER',
    subOrganization?: string | null,
    options?: {
      requirePunchIn?: boolean;
      requireActive?: boolean;
    },
  ): Promise<number[]> {
    const isFinserve = scope === 'NB_FINSERVE';
    const targetModuleKeys = isFinserve
      ? ['FIN_CRM_PRE_SALES', 'FIN_CRM_SALES', 'FIN_CRM']
      : ['CRM_PRE_SALES', 'CRM_SALES', 'CRM'];

    const users = await prisma.user.findMany({
      where: {
        isActive: true,
        employeeId: { not: null },
        employee: {
          status: 'ACTIVE',
        },
      },
      include: {
        employee: {
          include: {
            generalInfo: {
              select: {
                fullName: true,
                subOrganization: true,
                organization: true,
                department: true,
                designation: true,
              },
            },
          },
        },
        role: {
          include: {
            permissions: {
              where: {
                moduleKey: { in: targetModuleKeys },
                OR: [{ canRead: true }, { canWrite: true }],
              },
            },
          },
        },
      },
    });

    // Exclude ITADMIN + company/system admins from presence & auto-dispatch
    const isExcludedAdmin = (roleName?: string | null) => {
      const r = String(roleName || '')
        .toLowerCase()
        .replace(/[\s_-]+/g, '');
      if (isAdminRole(roleName)) return true;
      if (r.includes('itadmin') || r === 'it' || r.includes('idadmin')) return true;
      if (r.includes('superadmin') || r.includes('systemadmin')) return true;
      return false;
    };

    const empIdByUserId = new Map<string, number>();
    const roleByEmpId = new Map<number, string>();
    for (const u of users) {
      if (u.employeeId) {
        empIdByUserId.set(u.id, u.employeeId);
        roleByEmpId.set(u.employeeId, u.role?.name || '');
      }
    }

    const idSet = new Set<number>();

    // A) Leads currently assigned (telecaller or sales assignee)
    const assignedWide = await prisma.crmLead.findMany({
      where: {
        scope,
        isDeleted: false,
        OR: [{ telecallerId: { not: null } }, { assignedToId: { not: null } }],
      },
      select: { telecallerId: true, assignedToId: true },
      take: 8000,
    });
    for (const row of assignedWide) {
      if (row.telecallerId) idSet.add(row.telecallerId);
      if (row.assignedToId) idSet.add(row.assignedToId);
    }

    // B) Whoever entered / created leads in this scope
    const createdRows = await prisma.crmLead.findMany({
      where: {
        scope,
        isDeleted: false,
        createdById: { not: null },
      },
      select: { createdById: true, customFields: true },
      take: 5000,
    });
    for (const row of createdRows) {
      if (row.createdById && empIdByUserId.has(row.createdById)) {
        idSet.add(empIdByUserId.get(row.createdById)!);
      }
      const custom =
        row.customFields && typeof row.customFields === 'object'
          ? (row.customFields as Record<string, any>)
          : {};
      const creatorEmp = Number(custom.creatorEmployeeId);
      if (Number.isFinite(creatorEmp) && creatorEmp > 0) idSet.add(creatorEmp);
    }

    // C) Explicit Excel / Meta / Google desk pools from CRM Settings
    const pools = await this.getAssignedTelecallerPools(scope);
    for (const id of [...pools.excelIds, ...pools.webhookIds, ...pools.googleIds]) {
      if (id > 0) idSet.add(id);
    }

    // D) Classic telecaller role/designation with CRM permission (seed pool even before first lead)
    for (const u of users) {
      if (!u.employeeId || isExcludedAdmin(u.role?.name)) continue;
      const roleName = String(u.role?.name || '').toLowerCase();
      const desig = String(u.employee?.generalInfo?.designation || '').toLowerCase();
      const isTele =
        roleName.includes('telecall') || desig.includes('telecall');
      const hasCrmPerm = (u.role?.permissions?.length || 0) > 0;
      if (isTele && hasCrmPerm) idSet.add(u.employeeId);
    }

    // Drop excluded admins / ITADMIN and inactive users not in `users`
    let candidateIds = Array.from(idSet)
      .filter((id) => {
        if (!Number.isFinite(id) || id <= 0) return false;
        const role = roleByEmpId.get(id);
        // Unknown role (no user link): keep only if employee is active — resolve below
        if (role !== undefined && isExcludedAdmin(role)) return false;
        return true;
      })
      .sort((a, b) => a - b);

    // Ensure candidates are ACTIVE employees; drop ITADMIN even if role map missed them
    if (candidateIds.length > 0) {
      const emps = await prisma.employee.findMany({
        where: { id: { in: candidateIds }, status: 'ACTIVE' },
        select: {
          id: true,
          user: { select: { role: { select: { name: true } } } },
        },
      });
      candidateIds = emps
        .filter((e) => !isExcludedAdmin(e.user?.role?.name))
        .map((e) => e.id)
        .sort((a, b) => a - b);
    }

    // Optional sub-organization filter (graceful: ignore if no matches)
    if (subOrganization && subOrganization.trim().length > 0 && candidateIds.length > 0) {
      const subOrgClean = subOrganization.trim().toLowerCase();
      const matched = await prisma.employee.findMany({
        where: {
          id: { in: candidateIds },
          generalInfo: { subOrganization: { equals: subOrganization.trim(), mode: 'insensitive' } },
        },
        select: { id: true },
      });
      if (matched.length > 0) {
        candidateIds = matched.map((m) => m.id).sort((a, b) => a - b);
      } else {
        // soft fallback — also try users.subOrganization via map
        const soft = candidateIds.filter((id) => {
          const u = users.find((x) => x.employeeId === id);
          const empSub = (
            u?.subOrganization ||
            u?.employee?.generalInfo?.subOrganization ||
            ''
          )
            .toLowerCase()
            .trim();
          return empSub === subOrgClean;
        });
        if (soft.length > 0) candidateIds = soft;
      }
    }

    // Filter by Daily Attendance punch-in if required
    if (options?.requirePunchIn) {
      const punchChecks = await Promise.all(
        candidateIds.map(async (id) => ({ id, punched: await this.isPunchedInToday(id) })),
      );
      candidateIds = punchChecks.filter((p) => p.punched).map((p) => p.id);
    }

    // Filter by Screen Activity (not on break, heartbeat within idle timeout) if required
    if (options?.requireActive) {
      const settings = await this.getSettings(scope);
      const idleMin = parseInt(String(settings.idle_timeout_minutes || '5'), 10) || 5;
      candidateIds = candidateIds.filter((id) => this.isTelecallerActiveOnScreen(id, idleMin));
    }

    return candidateIds;
  },

  // ---------------------------------------------------------------------------
  // Telecaller Presence & Screen Activity Tracking
  // ---------------------------------------------------------------------------
  recordTelecallerActivity(
    employeeId: number,
    status: 'ACTIVE' | 'ON_BREAK' = 'ACTIVE',
    subOrganization?: string | null,
  ): TelecallerPresence {
    const existing = telecallerPresenceMap.get(employeeId);
    const updated: TelecallerPresence = {
      employeeId,
      lastActiveAt: status === 'ACTIVE' ? Date.now() : (existing?.lastActiveAt || Date.now()),
      status,
      subOrganization: subOrganization !== undefined ? subOrganization : existing?.subOrganization,
    };
    telecallerPresenceMap.set(employeeId, updated);
    return updated;
  },

  getTelecallerActivity(employeeId: number): TelecallerPresence | undefined {
    return telecallerPresenceMap.get(employeeId);
  },

  isTelecallerActiveOnScreen(employeeId: number, idleTimeoutMinutes: number = 5): boolean {
    const presence = telecallerPresenceMap.get(employeeId);
    if (!presence) return false;
    if (presence.status === 'ON_BREAK') return false;
    const elapsedMs = Date.now() - presence.lastActiveAt;
    if (elapsedMs > idleTimeoutMinutes * 60 * 1000) {
      presence.status = 'ON_BREAK';
      return false;
    }
    return true;
  },

  async isPunchedInToday(employeeId: number): Promise<boolean> {
    const ymd = new Intl.DateTimeFormat('en-CA', {
      timeZone: 'Asia/Kolkata',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
    }).format(new Date());

    const fromUtc = new Date(`${ymd}T00:00:00+05:30`);
    const toExclusive = new Date(fromUtc.getTime() + 24 * 60 * 60 * 1000);

    const punches = await prisma.attendancePunch.findMany({
      where: {
        employeeId,
        punchAt: { gte: fromUtc, lt: toExclusive },
      },
      orderBy: { punchAt: 'asc' },
      select: { punchAt: true, source: true },
    });

    if (punches.length === 0) return false;

    const mobilePunches = punches.filter((p) => String(p.source) === 'MOBILE_APP');
    if (mobilePunches.length > 0) {
      return mobilePunches.length % 2 === 1;
    }

    // Biometric machine (ESSL/ETIMEOFFICE) or manual punches:
    // If odd number of punches, currently on duty.
    if (punches.length % 2 === 1) return true;

    const { firstIn, lastOut } = deriveDayInOut(punches);
    if (firstIn && !lastOut) return true;

    // Has at least 1 punch today
    return punches.length > 0;
  },

  // ---------------------------------------------------------------------------
  // Telecaller Active Workload & Capacity Management
  // ---------------------------------------------------------------------------
  /**
   * Workload = count of active untouched or in-progress leads:
   * status IN ['NOT_STARTED', 'CNR', 'ASSIGNED']
   */
  async getTelecallerWorkload(employeeId: number, scope: string = 'NB_DEVELOPER'): Promise<number> {
    return await prisma.crmLead.count({
      where: {
        isDeleted: false,
        scope,
        telecallerId: employeeId,
        status: { in: [CrmLeadStatus.NOT_STARTED, CrmLeadStatus.CNR, CrmLeadStatus.ASSIGNED] },
      },
    });
  },

  async getTelecallerCapacity(
    employeeId: number,
    scope: string = 'NB_DEVELOPER',
    settings?: any,
  ): Promise<{ maxCapacity: number; currentWorkload: number; availableCapacity: number }> {
    if (!settings) {
      settings = await this.getSettings(scope);
    }
    let maxCapacity = 20;
    if (settings.max_telecaller_active_workload) {
      const val = parseInt(String(settings.max_telecaller_active_workload), 10);
      if (!isNaN(val) && val > 0) maxCapacity = val;
    }

    if (settings.telecaller_max_workload_map) {
      try {
        const map = typeof settings.telecaller_max_workload_map === 'string'
          ? JSON.parse(settings.telecaller_max_workload_map)
          : settings.telecaller_max_workload_map;
        if (map && map[String(employeeId)] !== undefined) {
          const custom = parseInt(String(map[String(employeeId)]), 10);
          if (!isNaN(custom) && custom > 0) maxCapacity = custom;
        }
      } catch {}
    }

    const currentWorkload = await this.getTelecallerWorkload(employeeId, scope);
    const availableCapacity = Math.max(0, maxCapacity - currentWorkload);

    return { maxCapacity, currentWorkload, availableCapacity };
  },

  /** Active employees from an explicit ID list (any designation — not telecaller-only). */
  async resolveActiveAssigneeIds(employeeIds: number[]): Promise<number[]> {
    const ids = [...new Set((employeeIds || []).map(Number).filter((n) => !isNaN(n) && n > 0))];
    if (!ids.length) return [];
    const emps = await prisma.employee.findMany({
      where: { id: { in: ids }, status: 'ACTIVE' },
      select: { id: true },
    });
    return emps.map((e) => e.id);
  },

  /**
   * Campaign-wise who has how many Pre-Sales leads (assigned people + unallocated).
   */
  async getCampaignAllocation(campaignId: string) {
    const campaign = await prisma.crmCampaign.findUnique({
      where: { id: campaignId },
      select: {
        id: true,
        name: true,
        scope: true,
        assignedTelecallerIds: true,
        assignmentMode: true,
      },
    });
    if (!campaign) throw new Error('Campaign not found');

    const assignedIds = Array.isArray((campaign as any).assignedTelecallerIds)
      ? (campaign as any).assignedTelecallerIds.map(Number).filter((n: number) => !isNaN(n) && n > 0)
      : [];

    const scope = campaign.scope || 'NB_DEVELOPER';
    const [groups, binCount] = await Promise.all([
      prisma.crmLead.groupBy({
        by: ['telecallerId'],
        where: {
          campaignId,
          isDeleted: false,
          scope,
        },
        _count: { id: true },
      }),
      prisma.crmLead.count({
        where: { campaignId, isDeleted: true, scope },
      }),
    ]);

    const countByEmp = new Map<number, number>();
    let unallocatedCount = 0;
    for (const g of groups) {
      if (g.telecallerId == null) {
        unallocatedCount += g._count.id;
      } else {
        countByEmp.set(g.telecallerId, g._count.id);
      }
    }

    const allEmpIds = [...new Set([...assignedIds, ...countByEmp.keys()])];
    const employees =
      allEmpIds.length > 0
        ? await prisma.employee.findMany({
            where: { id: { in: allEmpIds } },
            include: {
              generalInfo: { select: { fullName: true, designation: true } },
              user: { select: { role: { select: { name: true } } } },
            },
          })
        : [];
    const empMap = new Map(employees.map((e) => [e.id, e]));

    const assignees = allEmpIds
      .map((id) => {
        const emp = empMap.get(id);
        return {
          employeeId: id,
          fullName: emp?.generalInfo?.fullName || `Employee #${id}`,
          designation: emp?.generalInfo?.designation || emp?.user?.role?.name || null,
          leadCount: countByEmp.get(id) || 0,
          isCampaignAssignee: assignedIds.includes(id),
        };
      })
      .sort((a, b) => b.leadCount - a.leadCount || a.fullName.localeCompare(b.fullName));

    // Ensure configured assignees with 0 leads still appear
    for (const id of assignedIds) {
      if (!assignees.some((a) => a.employeeId === id)) {
        const emp = empMap.get(id);
        assignees.push({
          employeeId: id,
          fullName: emp?.generalInfo?.fullName || `Employee #${id}`,
          designation: emp?.generalInfo?.designation || emp?.user?.role?.name || null,
          leadCount: 0,
          isCampaignAssignee: true,
        });
      }
    }

    const activeLeads = assignees.reduce((s, a) => s + a.leadCount, 0) + unallocatedCount;
    // Total stays stable when leads move to Bin (active + bin).
    const totalLeads = activeLeads + binCount;

    return {
      campaignId: campaign.id,
      campaignName: campaign.name,
      assignmentMode: (campaign as any).assignmentMode || 'ROUND_ROBIN',
      assignedTelecallerIds: assignedIds,
      activeLeads,
      binCount,
      totalLeads,
      unallocatedCount,
      assignees,
    };
  },

  // ---------------------------------------------------------------------------
  // Waiting Queue Dispatcher
  // ---------------------------------------------------------------------------
  async dispatchWaitingQueue(
    scope: string = 'NB_DEVELOPER',
    subOrganization?: string | null,
  ): Promise<{
    dispatchedCount: number;
    remainingQueuedCount: number;
    activeTelecallersCount: number;
    candidateDetails: any[];
  }> {
    const queuedLeads = await prisma.crmLead.findMany({
      where: {
        scope,
        isDeleted: false,
        telecallerId: null,
        assignedToId: null,
      },
      orderBy: { createdAt: 'asc' },
      select: { id: true, name: true, phone: true, customFields: true, campaignId: true },
    });

    if (queuedLeads.length === 0) {
      return {
        dispatchedCount: 0,
        remainingQueuedCount: 0,
        activeTelecallersCount: 0,
        candidateDetails: [],
      };
    }

    const campaignIds = [
      ...new Set(queuedLeads.map((l) => l.campaignId).filter((id): id is string => Boolean(id))),
    ];
    const campaigns =
      campaignIds.length > 0
        ? await prisma.crmCampaign.findMany({
            where: { id: { in: campaignIds } },
            select: { id: true, name: true, assignedTelecallerIds: true, nriTelecallerIds: true, assignmentMode: true },
          })
        : [];
    const campaignById = new Map(campaigns.map((c) => [c.id, c]));

    const settings = await this.getSettings(scope);

    // Global fallback pool (no campaign assignees configured)
    let globalEligibleIds = await this.getEligibleTelecallers(scope, subOrganization, {
      requirePunchIn: true,
      requireActive: true,
    });
    if (globalEligibleIds.length === 0) {
      globalEligibleIds = await this.getEligibleTelecallers(scope, subOrganization, {
        requirePunchIn: true,
        requireActive: false,
      });
    }

    type Cand = {
      employeeId: number;
      maxCapacity: number;
      currentWorkload: number;
      availableCapacity: number;
      campaignScoped: boolean;
    };
    const candidateCache = new Map<string, Cand[]>();
    const rrIndex = new Map<string, number>();

    const buildCandidates = async (
      key: string,
      employeeIds: number[],
      opts: { campaignScoped: boolean; ignoreCapacity: boolean },
    ): Promise<Cand[]> => {
      if (candidateCache.has(key)) return candidateCache.get(key)!;
      const list: Cand[] = [];
      for (const empId of employeeIds) {
        const cap = await this.getTelecallerCapacity(empId, scope, settings);
        const available = opts.ignoreCapacity
          ? Math.max(1, cap.availableCapacity || 1)
          : cap.availableCapacity;
        if (available > 0 || opts.ignoreCapacity) {
          list.push({
            employeeId: empId,
            maxCapacity: cap.maxCapacity,
            currentWorkload: cap.currentWorkload,
            availableCapacity: opts.ignoreCapacity ? Math.max(available, 9999) : available,
            campaignScoped: opts.campaignScoped,
          });
        }
      }
      list.sort((a, b) => a.currentWorkload - b.currentWorkload);
      candidateCache.set(key, list);
      return list;
    };

    let dispatchedCount = 0;
    const allTouchedCandidates: Cand[] = [];
    const dispatchedLeadsForNotify: Array<{
      leadId: string;
      leadName?: string | null;
      phone?: string | null;
      telecallerEmployeeId?: number | null;
      campaignName?: string | null;
    }> = [];

    for (const lead of queuedLeads) {
      const camp = lead.campaignId ? campaignById.get(lead.campaignId) : null;
      const baseAssignedIds = Array.isArray((camp as any)?.assignedTelecallerIds)
        ? (camp as any).assignedTelecallerIds.map(Number).filter((n: number) => !isNaN(n) && n > 0)
        : [];
      const nriAssignedIds = Array.isArray((camp as any)?.nriTelecallerIds)
        ? (camp as any).nriTelecallerIds.map(Number).filter((n: number) => !isNaN(n) && n > 0)
        : [];
      const leadCf = (lead.customFields as any) || {};
      const isNriLead = isNriPhone(lead.phone, leadCf.countryCode || leadCf.isd);
      const useNriPool = isNriLead && nriAssignedIds.length > 0;
      const assignedIds = useNriPool ? nriAssignedIds : baseAssignedIds;
      const poolSuffix = useNriPool ? ':nri' : '';

      let poolIds: number[] = [];
      let campaignScoped = false;
      let cacheKey = `global:${subOrganization || ''}`;

      let singleCampaignOwner = false;
      if (assignedIds.length === 1) {
        // Exactly one person → always them, no Waiting List / capacity gate
        campaignScoped = true;
        singleCampaignOwner = true;
        poolIds = await this.resolveActiveAssigneeIds(assignedIds);
        if (poolIds.length === 0) poolIds = assignedIds;
        cacheKey = `camp-single${poolSuffix}:${lead.campaignId}:${poolIds[0] || assignedIds[0]}`;
      } else if (assignedIds.length > 1) {
        // 2+ people → round-robin among them only (punch + capacity); else stay on WL
        campaignScoped = true;
        const activeAssignees = await this.resolveActiveAssigneeIds(assignedIds);
        const punched: number[] = [];
        for (const id of activeAssignees) {
          if (await this.isPunchedInToday(id)) punched.push(id);
        }
        poolIds = punched; // if nobody punched in among assignees → leave on WL
        cacheKey = `camp-rr${poolSuffix}:${lead.campaignId}:${poolIds.join(',')}`;
      } else {
        // No campaign assignees → classic telecaller waiting-list pool
        poolIds = globalEligibleIds;
      }

      if (poolIds.length === 0) {
        continue; // leave this lead queued (Waiting List)
      }

      const candidates = await buildCandidates(cacheKey, poolIds, {
        campaignScoped,
        // Never leave leads stuck in Waiting List when at least 1 eligible telecaller is punched in;
        // prefer under-capacity telecallers first, otherwise assign to least-loaded punched-in telecaller.
        ignoreCapacity: true,
      });
      if (candidates.length === 0) continue;

      let startIdx = rrIndex.get(cacheKey) || 0;
      let candidateWithCapacity: Cand | null = null;
      let attempts = 0;
      const prevTelecallerId = (lead.customFields as any)?.previousTelecallerId;

      while (attempts < candidates.length) {
        const cand = candidates[startIdx % candidates.length];
        startIdx++;
        attempts++;
        if (cand.availableCapacity > 0) {
          if (
            candidates.length > 1 &&
            prevTelecallerId &&
            cand.employeeId === Number(prevTelecallerId) &&
            attempts < candidates.length
          ) {
            continue;
          }
          candidateWithCapacity = cand;
          break;
        }
      }
      if (!candidateWithCapacity) {
        candidateWithCapacity = candidates.find((c) => c.availableCapacity > 0) || candidates[0] || null;
      }
      if (!candidateWithCapacity) continue;

      rrIndex.set(cacheKey, startIdx);

      const assignedAt = new Date().toISOString();
      const existingCustom = (lead.customFields as any) || {};
      let customFields: Record<string, any> = {
        ...existingCustom,
        assignedAt,
        allocatedAt: assignedAt,
      };
      customFields = appendLeadEvent(customFields, {
        type: 'ALLOCATED',
        summary: campaignScoped
          ? `Campaign assignee dispatch to #${candidateWithCapacity.employeeId}`
          : `Dispatched from waiting list to telecaller #${candidateWithCapacity.employeeId}`,
        by: 'SYSTEM',
        at: assignedAt,
      });
      if (singleCampaignOwner) {
        // One assignee owns the campaign — never reclaim to WL
        customFields.skipUntouchedRecovery = true;
        customFields.manualAllocation = true;
        customFields.adminAllocated = true;
        customFields.campaignDedicatedAllocation = true;
        customFields.dedicatedTelecallerId = candidateWithCapacity.employeeId;
      } else if (campaignScoped) {
        // Multi-assignee campaign: auto-allocated, eligible for smart rebalance if unworked
        customFields.campaignPoolAllocation = true;
        customFields.autoAllocated = true;
      } else {
        customFields.autoAllocated = true;
      }

      await prisma.crmLead.update({
        where: { id: lead.id },
        data: {
          telecallerId: candidateWithCapacity.employeeId,
          status: CrmLeadStatus.NOT_STARTED,
          customFields,
        },
      });

      dispatchedLeadsForNotify.push({
        leadId: lead.id,
        leadName: lead.name,
        phone: lead.phone,
        telecallerEmployeeId: candidateWithCapacity.employeeId,
        campaignName: camp?.name || null,
      });

      candidateWithCapacity.availableCapacity--;
      candidateWithCapacity.currentWorkload++;
      dispatchedCount++;
      if (!allTouchedCandidates.some((c) => c.employeeId === candidateWithCapacity!.employeeId)) {
        allTouchedCandidates.push(candidateWithCapacity);
      }
    }

    if (dispatchedLeadsForNotify.length > 0) {
      void notifyLeadsBatch(dispatchedLeadsForNotify, {
        scope,
        reason: 'dispatch',
      });
    }

    const remainingQueuedCount = queuedLeads.length - dispatchedCount;

    return {
      dispatchedCount,
      remainingQueuedCount,
      activeTelecallersCount: allTouchedCandidates.length || globalEligibleIds.length,
      candidateDetails: allTouchedCandidates,
    };
  },

  /**
   * Smart Rebalance: When a telecaller punches in / becomes available, redistribute
   * ONLY auto-allocated & unworked (NOT_STARTED, no calls/follow-ups, not manually
   * assigned/transferred) leads from higher-loaded telecallers to lower-loaded
   * punched-in telecallers, strictly respecting `scope` and campaign assignees.
   * Single-telecaller campaigns are never rebalanced.
   */
  async rebalanceUnworkedLeads(
    scope: string = 'NB_DEVELOPER',
    subOrganization?: string | null,
  ): Promise<{ rebalancedCount: number }> {
    const globalEligibleIds = await this.getEligibleTelecallers(scope, subOrganization, {
      requirePunchIn: true,
      requireActive: true,
    });

    const campaigns = await prisma.crmCampaign.findMany({
      where: { scope },
      select: { id: true, name: true, assignedTelecallerIds: true },
    });

    // Build pools: global pool (0-assignee campaigns) + each multi-assignee campaign pool
    type PoolDef = {
      key: string;
      campaignIds: string[];
      telecallerIds: number[];
      campaignName: string | null;
    };
    const pools: PoolDef[] = [];
    const globalCampaignIds: string[] = [];

    for (const camp of campaigns) {
      const assignedIds = Array.isArray((camp as any).assignedTelecallerIds)
        ? (camp as any).assignedTelecallerIds.map(Number).filter((n: number) => !isNaN(n) && n > 0)
        : [];
      if (assignedIds.length === 1) {
        // Single-telecaller campaign: all leads belong to that telecaller, never rebalance
        continue;
      }
      if (assignedIds.length > 1) {
        const active = await this.resolveActiveAssigneeIds(assignedIds);
        const punched: number[] = [];
        for (const id of active) {
          if (await this.isPunchedInToday(id)) punched.push(id);
        }
        if (punched.length >= 2) {
          pools.push({
            key: `camp:${camp.id}`,
            campaignIds: [camp.id],
            telecallerIds: punched,
            campaignName: camp.name,
          });
        }
      } else {
        globalCampaignIds.push(camp.id);
      }
    }

    if (globalEligibleIds.length >= 2 && globalCampaignIds.length > 0) {
      pools.push({
        key: `global:${scope}`,
        campaignIds: globalCampaignIds,
        telecallerIds: globalEligibleIds,
        campaignName: null,
      });
    }

    let rebalancedCount = 0;

    for (const pool of pools) {
      const workloads = new Map<number, number>();
      for (const empId of pool.telecallerIds) {
        const wl = await this.getTelecallerWorkload(empId, scope);
        workloads.set(empId, wl);
      }

      // Fetch unworked NOT_STARTED leads in this pool that are NOT assigned to sales and have NO follow-ups/calls
      const candidateLeads = await prisma.crmLead.findMany({
        where: {
          scope,
          isDeleted: false,
          campaignId: { in: pool.campaignIds },
          telecallerId: { in: pool.telecallerIds },
          assignedToId: null,
          status: CrmLeadStatus.NOT_STARTED,
          lastCallAt: null,
          followUps: { none: {} },
        },
        orderBy: { createdAt: 'desc' },
        select: { id: true, name: true, phone: true, telecallerId: true, customFields: true, campaignId: true },
        take: 200,
      });

      // Strict filter: ONLY auto-allocated & unworked (never manual / self-allocated / transferred / dedicated)
      const eligibleByOwner = new Map<number, typeof candidateLeads>();
      for (const l of candidateLeads) {
        if (!l.telecallerId) continue;
        const cf = (l.customFields as Record<string, any>) || {};
        const isManualOrTransferred =
          cf.selfAllocated === true ||
          cf.manualAllocation === true ||
          cf.adminAllocated === true ||
          cf.manualReassigned === true ||
          cf.skipUntouchedRecovery === true ||
          cf.campaignDedicatedAllocation === true;
        if (isManualOrTransferred) continue;
        const arr = eligibleByOwner.get(l.telecallerId) || [];
        arr.push(l);
        eligibleByOwner.set(l.telecallerId, arr);
      }

      const receivedCounts = new Map<number, number>();
      const sampleLeadByReceiver = new Map<number, { id: string; name: string | null; phone: string }>();

      while (true) {
        let minId: number | null = null;
        let minWl = Infinity;
        let maxId: number | null = null;
        let maxWl = -1;

        for (const empId of pool.telecallerIds) {
          const wl = workloads.get(empId) ?? 0;
          if (wl < minWl) {
            minWl = wl;
            minId = empId;
          }
          const ownerEligible = eligibleByOwner.get(empId);
          if (ownerEligible && ownerEligible.length > 0 && wl > maxWl) {
            maxWl = wl;
            maxId = empId;
          }
        }

        if (minId == null || maxId == null || minId === maxId || maxWl - minWl <= 1) {
          break;
        }

        const donorQueue = eligibleByOwner.get(maxId);
        const leadToMove = donorQueue?.shift();
        if (!leadToMove) break;

        const nowIso = new Date().toISOString();
        const oldCf = (leadToMove.customFields as Record<string, any>) || {};
        let nextCf: Record<string, any> = {
          ...oldCf,
          autoAllocated: true,
          rebalancedFromTelecallerId: maxId,
          rebalancedAt: nowIso,
          allocatedAt: nowIso,
        };
        nextCf = appendLeadEvent(nextCf, {
          type: 'REBALANCED',
          summary: `Smart workload rebalance from telecaller #${maxId} to #${minId}`,
          by: 'SYSTEM',
          at: nowIso,
        });

        await prisma.crmLead.update({
          where: { id: leadToMove.id },
          data: {
            telecallerId: minId,
            customFields: nextCf,
          },
        });

        workloads.set(maxId, maxWl - 1);
        workloads.set(minId, minWl + 1);
        rebalancedCount++;
        receivedCounts.set(minId, (receivedCounts.get(minId) ?? 0) + 1);
        if (!sampleLeadByReceiver.has(minId)) {
          sampleLeadByReceiver.set(minId, {
            id: leadToMove.id,
            name: leadToMove.name,
            phone: leadToMove.phone,
          });
        }
      }

      for (const [receiverId, count] of receivedCounts.entries()) {
        const sample = sampleLeadByReceiver.get(receiverId);
        if (count === 1 && sample) {
          void notifyNewOrAllocatedLead({
            leadId: sample.id,
            leadName: sample.name,
            phone: sample.phone,
            telecallerEmployeeId: receiverId,
            scope,
            campaignName: pool.campaignName,
            reason: 'rebalance',
          });
        } else if (count > 1) {
          void prisma.user
            .findFirst({
              where: { employeeId: receiverId, isActive: true, deletedAt: null },
              select: { id: true },
            })
            .then(async (u) => {
              if (!u) return;
              const { notifyUsers } = await import('../push/notifyUsers');
              const campaignSuffix = pool.campaignName ? ` · Campaign: ${pool.campaignName}` : '';
              const summaryBody = `${count} unworked leads assigned to you${campaignSuffix} · Smart workload rebalance`;
              void notifyUsers({
                userIds: [u.id],
                title: `${count} new leads assigned to you`,
                body: summaryBody,
                pushBody: summaryBody,
                kind: 'crm_lead',
                path: '/crm/pre-sales',
                id: `crm-rebalance:${receiverId}:${Date.now()}`,
                catalogKey: 'crm_lead',
                skipPermissionFilter: true,
                ownerEmployeeIds: [receiverId],
              });
            })
            .catch(() => {});
        }
      }
    }

    if (rebalancedCount > 0) {
      try {
        emitErpUpdate('crm', 'leads', 'rebalanced');
      } catch (_) {}
    }

    return { rebalancedCount };
  },

  // ---------------------------------------------------------------------------
  // 30-Minute Untouched Lead Recovery
  // ---------------------------------------------------------------------------
  async recoverUntouchedLeads(scope: string = 'NB_DEVELOPER'): Promise<{ recoveredCount: number }> {
    const settings = await this.getSettings(scope);
    let timeoutMinutes = 30;
    if (settings.untouched_lead_timeout_minutes) {
      const parsed = parseInt(String(settings.untouched_lead_timeout_minutes), 10);
      if (!isNaN(parsed) && parsed > 0) timeoutMinutes = parsed;
    }

    const cutoff = new Date(Date.now() - timeoutMinutes * 60 * 1000);

    // Find leads assigned to a telecaller that have NOT been touched:
    // status in [NOT_STARTED, ASSIGNED], lastCallAt is null, and assignedAt or updatedAt <= cutoff
    const potentialLeads = await prisma.crmLead.findMany({
      where: {
        scope,
        isDeleted: false,
        telecallerId: { not: null },
        status: { in: [CrmLeadStatus.NOT_STARTED, CrmLeadStatus.ASSIGNED] },
        lastCallAt: null,
        updatedAt: { lte: cutoff },
      },
      include: {
        callLogs: { select: { id: true }, take: 1 },
      },
      take: 200,
    });

    // Preload campaign assignment so dedicated (single-person / SPECIFIC) campaigns stay put.
    const campaignIds = Array.from(
      new Set(potentialLeads.map((l) => l.campaignId).filter((id): id is string => Boolean(id))),
    );
    const campaigns =
      campaignIds.length > 0
        ? await prisma.crmCampaign.findMany({
            where: { id: { in: campaignIds } },
            select: { id: true, assignedTelecallerIds: true, nriTelecallerIds: true, assignmentMode: true },
          })
        : [];
    // Only single-assignee campaigns are sticky (never reclaim to WL).
    // Multi-assignee campaigns still use untouched → WL → re-dispatch among that pool.
    const dedicatedCampaignAssignee = new Map<string, number>();
    const dedicatedNriAssignee = new Map<string, number>();
    for (const c of campaigns) {
      const ids = Array.isArray((c as any).assignedTelecallerIds)
        ? (c as any).assignedTelecallerIds.map(Number).filter((n: number) => !isNaN(n) && n > 0)
        : [];
      if (ids.length === 1) {
        dedicatedCampaignAssignee.set(c.id, ids[0]);
      }
      const nriIds = Array.isArray((c as any).nriTelecallerIds)
        ? (c as any).nriTelecallerIds.map(Number).filter((n: number) => !isNaN(n) && n > 0)
        : [];
      if (nriIds.length === 1) {
        dedicatedNriAssignee.set(c.id, nriIds[0]);
      }
    }

    let recoveredCount = 0;
    for (const lead of potentialLeads) {
      if (lead.callLogs && lead.callLogs.length > 0) {
        continue;
      }

      const custom = (lead.customFields as any) || {};

      // EXCLUSION: If a lead was manually added by a telecaller for themselves,
      // DO NOT bring it back to waiting queue or recover it. Telecaller owns this lead personally.
      if (custom.selfAllocated === true) {
        continue;
      }
      // Admin / Excel / explicit manual / dedicated campaign allocations must stay put.
      if (
        custom.skipUntouchedRecovery === true ||
        custom.manualAllocation === true ||
        custom.adminAllocated === true ||
        custom.campaignDedicatedAllocation === true ||
        custom.excelDedicatedAllocation === true ||
        custom.capacityOverride === true ||
        custom.isExcelImport === true ||
        lead.leadSource === 'EXCEL'
      ) {
        continue;
      }
      // Full campaign assigned to one person (or SPECIFIC) — keep leads with that telecaller.
      if (lead.campaignId && lead.telecallerId != null) {
        const isNriLead = isNriPhone(lead.phone, custom.countryCode || custom.isd);
        const dedicatedNriId = isNriLead ? dedicatedNriAssignee.get(lead.campaignId) : undefined;
        if (dedicatedNriId != null && Number(lead.telecallerId) === Number(dedicatedNriId)) {
          continue;
        }
        const dedicatedId = dedicatedCampaignAssignee.get(lead.campaignId);
        if (dedicatedId != null && Number(lead.telecallerId) === Number(dedicatedId)) {
          continue;
        }
        if (
          custom.dedicatedTelecallerId != null &&
          Number(lead.telecallerId) === Number(custom.dedicatedTelecallerId)
        ) {
          continue;
        }
      }
      if (
        (lead.leadSource === 'MANUAL' || custom.isManual === true) &&
        custom.creatorEmployeeId &&
        lead.telecallerId === custom.creatorEmployeeId
      ) {
        continue;
      }
      if ((lead.leadSource === 'MANUAL' || custom.isManual === true) && lead.createdById && lead.telecallerId) {
        const creator = await prisma.user.findUnique({
          where: { id: lead.createdById },
          select: { employeeId: true },
        });
        if (creator && creator.employeeId === lead.telecallerId) {
          continue;
        }
      }

      let assignedTime = lead.updatedAt.getTime();
      if (custom.assignedAt) {
        const parsedAssigned = new Date(custom.assignedAt).getTime();
        if (!isNaN(parsedAssigned)) assignedTime = parsedAssigned;
      } else if (custom.allocatedAt) {
        const parsedAlloc = new Date(custom.allocatedAt).getTime();
        if (!isNaN(parsedAlloc)) assignedTime = parsedAlloc;
      }

      if (Date.now() - assignedTime >= timeoutMinutes * 60 * 1000) {
        const returnedAt = new Date().toISOString();
        const customFields = appendLeadEvent(
          {
            ...custom,
            returnedToQueueAt: returnedAt,
            unassignedReason: `UNTOUCHED_${timeoutMinutes}_MIN`,
            previousTelecallerId: lead.telecallerId,
          },
          {
            type: 'RETURNED_TO_QUEUE',
            summary: `Returned to waiting list (untouched ${timeoutMinutes} min)`,
            by: 'SYSTEM',
            at: returnedAt,
            meta: { previousTelecallerId: lead.telecallerId },
          },
        );
        await prisma.crmLead.update({
          where: { id: lead.id },
          data: {
            telecallerId: null,
            assignedToId: null,
            status: CrmLeadStatus.NOT_STARTED,
            customFields,
          },
        });
        recoveredCount++;
      }
    }

    return { recoveredCount };
  },

  async recoverUntouchedLeadsAndDispatch(scope: string = 'NB_DEVELOPER') {
    const { recoveredCount } = await this.recoverUntouchedLeads(scope);
    const dispatchRes = await this.dispatchWaitingQueue(scope);
    return { recoveredCount, ...dispatchRes };
  },

  // ---------------------------------------------------------------------------
  // Waiting Queue & Telecaller Status Queries
  // ---------------------------------------------------------------------------
  async getWaitingQueueStatus(scope: string = 'NB_DEVELOPER', subOrganization?: string | null) {
    const queuedLeadsCount = await prisma.crmLead.count({
      where: {
        scope,
        isDeleted: false,
        telecallerId: null,
        assignedToId: null,
      },
    });

    const presenceList = await this.getTelecallerPresenceList(scope, subOrganization);
    const activeTelecallers = presenceList.filter((p) => p.isEligibleForDispatch);
    const totalAvailableCapacity = activeTelecallers.reduce((acc, p) => acc + p.availableCapacity, 0);

    return {
      queuedLeadsCount,
      activeTelecallersCount: activeTelecallers.length,
      totalTelecallersCount: presenceList.length,
      totalAvailableCapacity,
      telecallers: presenceList,
    };
  },

  async getTelecallerPresenceList(scope: string = 'NB_DEVELOPER', subOrganization?: string | null) {
    const allEligibleIds = await this.getEligibleTelecallers(scope, subOrganization, {
      requirePunchIn: false,
      requireActive: false,
    });

    const settings = await this.getSettings(scope);
    const idleMin = parseInt(String(settings.idle_timeout_minutes || '5'), 10) || 5;

    const employees = await prisma.employee.findMany({
      where: { id: { in: allEligibleIds } },
      select: {
        id: true,
        generalInfo: {
          select: {
            fullName: true,
            subOrganization: true,
            department: true,
            designation: true,
          },
        },
      },
      orderBy: { generalInfo: { fullName: 'asc' } },
    });

    const results = [];
    for (const emp of employees) {
      const isPunchedIn = await this.isPunchedInToday(emp.id);
      const presence = telecallerPresenceMap.get(emp.id);
      const isActiveOnScreen = this.isTelecallerActiveOnScreen(emp.id, idleMin);
      const capacity = await this.getTelecallerCapacity(emp.id, scope, settings);

      const isEligibleForDispatch = isPunchedIn && isActiveOnScreen && capacity.availableCapacity > 0;

      let inactiveSeconds = 0;
      if (presence?.lastActiveAt) {
        const elapsed = Math.floor((Date.now() - presence.lastActiveAt) / 1000);
        if (!isActiveOnScreen || presence.status === 'ON_BREAK') {
          inactiveSeconds = Math.max(0, elapsed);
        }
      } else if (!isActiveOnScreen) {
        inactiveSeconds = idleMin * 60;
      }

      let ineligibleReason: string | null = null;
      if (!isPunchedIn) {
        ineligibleReason = 'Not punched in today';
      } else if (!isActiveOnScreen || presence?.status === 'ON_BREAK') {
        const mins = Math.floor(inactiveSeconds / 60);
        ineligibleReason = mins > 0 ? `On break / Inactive (${mins}m)` : 'Inactive on screen';
      } else if (capacity.availableCapacity <= 0) {
        ineligibleReason = `Workload full (${capacity.currentWorkload}/${capacity.maxCapacity})`;
      }

      results.push({
        employeeId: emp.id,
        fullName: emp.generalInfo?.fullName || `Employee #${emp.id}`,
        subOrganization: emp.generalInfo?.subOrganization || null,
        department: emp.generalInfo?.department || null,
        designation: emp.generalInfo?.designation || null,
        isPunchedIn,
        presenceStatus: presence?.status || (isActiveOnScreen ? 'ACTIVE' : 'ON_BREAK'),
        lastActiveAt: presence?.lastActiveAt ? new Date(presence.lastActiveAt).toISOString() : null,
        isActiveOnScreen,
        inactiveSeconds,
        ineligibleReason,
        maxCapacity: capacity.maxCapacity,
        currentWorkload: capacity.currentWorkload,
        availableCapacity: capacity.availableCapacity,
        isEligibleForDispatch,
      });
    }

    return results;
  },

  /**
   * Deterministic round-robin lead distribution across eligible telecallers.
   * Uses total lead count + batchOffset modulo candidate count.
   */
  async getNextRoundRobinTelecaller(
    scope: string = 'NB_DEVELOPER',
    subOrganization?: string | null,
    source: string = 'EXCEL',
    batchOffset: number = 0,
  ): Promise<number | undefined> {
    const eligibleIds = await this.getEligibleTelecallers(scope, subOrganization);
    if (eligibleIds.length === 0) return undefined;
    if (eligibleIds.length === 1) return eligibleIds[0];

    const totalLeadsCount = await prisma.crmLead.count({
      where: { scope },
    });

    const index = (totalLeadsCount + batchOffset) % eligibleIds.length;
    return eligibleIds[index];
  },

  _parseIdListSetting(raw: unknown): number[] {
    try {
      const parsed = typeof raw === 'string' ? JSON.parse(raw) : raw;
      if (!Array.isArray(parsed)) return [];
      return parsed.map(Number).filter((n) => !isNaN(n) && n > 0);
    } catch {
      return [];
    }
  },

  async getAssignedTelecallerPools(scope: string = 'NB_DEVELOPER') {
    const settings = await this.getSettings(scope);
    return {
      excelIds: this._parseIdListSetting(settings.excel_assigned_telecaller_ids),
      /** Meta Ads + generic website webhooks */
      webhookIds: this._parseIdListSetting(settings.webhook_assigned_telecaller_ids),
      /** Google Ads campaigns only */
      googleIds: this._parseIdListSetting(settings.google_assigned_telecaller_ids),
    };
  },

  async listTelecallerTelephony(scope: string = 'NB_DEVELOPER') {
    return telephonyService.listTelecallerTelephony(scope);
  },

  async upsertTelecallerTelephony(
    employeeId: number,
    body: Record<string, unknown>,
    updatedBy?: string,
    scope: string = 'NB_DEVELOPER',
  ) {
    return telephonyService.upsertTelecallerTelephony(employeeId, body, updatedBy, scope);
  },

  async clickToCall(
    leadId: string,
    agentPhoneOrId?: string,
    userContext?: any,
    customerNumber?: string,
  ) {
    return telephonyService.clickToCall(leadId, agentPhoneOrId, userContext, customerNumber);
  },

  async handleTelephonyWebhook(payload: any) {
    return telephonyService.handleTelephonyWebhook(payload);
  },

  async streamCallAudio(logId: string, req: Request, res: Response) {
    const authUser = (req as any).user;
    if (authUser) {
      const role =
        authUser?.roleName ||
        authUser?.role?.name ||
        (typeof authUser?.role === 'string' ? authUser?.role : '') ||
        '';
      const roleUpper = String(role).toUpperCase();
      const isAdmin =
        isAdminRole(role) ||
        ['ADMIN', 'SUPER_ADMIN', 'SUPERADMIN', 'SYSTEM_ADMIN', 'ITADMIN'].some((r) =>
          roleUpper.includes(r),
        );
      if (!isAdmin) {
        const empId =
          authUser?.employeeId != null && Number.isFinite(Number(authUser.employeeId))
            ? Number(authUser.employeeId)
            : null;
        if (!empId) {
          return res.status(403).json({ status: 'error', message: 'Forbidden' });
        }
        const scope =
          (req as any).crmScope ||
          String(req.headers['x-crm-scope'] || 'NB_DEVELOPER').toUpperCase() ||
          'NB_DEVELOPER';
        const { agentNumbers, agentIds } = await telephonyService.getEmployeeAgentIdentifiers(
          empId,
          scope === 'NB_FINSERVE' ? 'NB_FINSERVE' : 'NB_DEVELOPER',
        );
        const log = await prisma.crmCallLog.findUnique({
          where: { id: logId },
          select: {
            agentNumber: true,
            lead: { select: { telecallerId: true, assignedToId: true } },
          },
        });
        if (!log) return res.status(404).send('Recording not found');
        const agent = String(log.agentNumber || '');
        const owns =
          log.lead?.telecallerId === empId ||
          log.lead?.assignedToId === empId ||
          agentNumbers.some((n) => agent.includes(n)) ||
          agentIds.some((id) => agent === id || agent.includes(id));
        if (!owns) {
          return res.status(403).json({
            status: 'error',
            message: 'You can only play your own call recordings',
          });
        }
      }
    }
    return telephonyService.streamCallAudio(logId, req, res);
  },

  async getCallLogs(query: {
    leadId?: string;
    hasRecording?: boolean | string;
    search?: string;
    dateFilter?: string;
    startDate?: string;
    endDate?: string;
    callStatus?: string;
    did?: string;
    /** Filter by agent number / name (partial match). Use ALL or omit for all agents. */
    agent?: string;
    limit?: number | string;
    userRole?: string;
    userEmployeeId?: number;
    userPermissions?: Record<string, string[]>;
    scope?: string;
  }) {
    // Pull latest 9ance history so sticky CONNECTION_ERROR rows (talked but logged as error) get healed
    try {
      await telephonyService.maybeHealStaleCallErrors(query.scope || 'NB_DEVELOPER');
    } catch (_) {}

    const where: any = {
      customerNumber: { not: '' },
    };
    if (query.leadId) {
      where.leadId = query.leadId;
    }

    // Admins see all recordings; everyone else only their own agent / assigned leads
    const roleUpper = String(query.userRole || '').toUpperCase();
    const isAdmin =
      isAdminRole(query.userRole) ||
      ['ADMIN', 'SUPER_ADMIN', 'SUPERADMIN', 'SYSTEM_ADMIN', 'ITADMIN'].some((r) =>
        roleUpper.includes(r),
      );
    const empId =
      query.userEmployeeId != null && Number.isFinite(Number(query.userEmployeeId))
        ? Number(query.userEmployeeId)
        : null;

    if (!isAdmin) {
      if (!empId) {
        // Non-admin without employee link cannot browse others' recordings
        return [];
      }
      const { agentNumbers, agentIds } = await telephonyService.getEmployeeAgentIdentifiers(
        empId,
        query.scope || 'NB_DEVELOPER',
      );
      const ownershipOr: any[] = [
        { lead: { telecallerId: empId } },
        { lead: { assignedToId: empId } },
      ];
      for (const n of agentNumbers) {
        ownershipOr.push({ agentNumber: { contains: n } });
      }
      for (const id of agentIds) {
        ownershipOr.push({ agentNumber: id });
        ownershipOr.push({ agentNumber: { contains: id } });
      }
      where.AND = [...(where.AND || []), { OR: ownershipOr }];
    }

    if (query.hasRecording === true || query.hasRecording === 'true') {
      // recordingUrl from webhook/sync, or callId so we can proxy audio from 9ance
      where.AND = [
        ...(where.AND || []),
        {
          OR: [{ recordingUrl: { not: null } }, { callId: { not: null } }],
        },
      ];
    }

    if (query.callStatus && query.callStatus !== 'ALL') {
      where.callStatus = query.callStatus.toUpperCase();
    }

    if (query.did && query.did !== 'ALL') {
      where.did = query.did;
    }

    const agentFilter = String(query.agent || '').trim();
    if (agentFilter && agentFilter.toUpperCase() !== 'ALL') {
      where.AND = [
        ...(where.AND || []),
        { agentNumber: { contains: agentFilter, mode: 'insensitive' } },
      ];
    }

    if (query.search) {
      const s = String(query.search).trim();
      where.AND = [
        ...(where.AND || []),
        {
          OR: [
            { customerNumber: { contains: s, mode: 'insensitive' } },
            { agentNumber: { contains: s, mode: 'insensitive' } },
            { lead: { name: { contains: s, mode: 'insensitive' } } },
          ],
        },
      ];
    }

    // Date filters (today, yesterday, this_week, this_month, custom)
    const now = new Date();
    if (query.dateFilter === 'today') {
      const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate());
      where.callTime = { gte: todayStart };
    } else if (query.dateFilter === 'yesterday') {
      const yesterdayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1);
      const yesterdayEnd = new Date(now.getFullYear(), now.getMonth(), now.getDate());
      where.callTime = { gte: yesterdayStart, lt: yesterdayEnd };
    } else if (query.dateFilter === 'this_week') {
      const weekStart = new Date(now);
      weekStart.setDate(now.getDate() - now.getDay());
      weekStart.setHours(0, 0, 0, 0);
      where.callTime = { gte: weekStart };
    } else if (query.dateFilter === 'this_month') {
      const monthStart = new Date(now.getFullYear(), now.getMonth(), 1);
      where.callTime = { gte: monthStart };
    } else if (query.startDate || query.endDate) {
      where.callTime = {};
      if (query.startDate) where.callTime.gte = new Date(query.startDate);
      if (query.endDate) {
        const end = new Date(query.endDate);
        end.setHours(23, 59, 59, 999);
        where.callTime.lte = end;
      }
    }

    const logs = await prisma.crmCallLog.findMany({
      where,
      orderBy: { callTime: 'desc' },
      take: Number(query.limit) || 100,
      include: {
        lead: {
          select: { id: true, name: true, phone: true, status: true },
        },
      },
    });

    const maskPhones = await this.shouldMaskPhones({
      role: query.userRole,
      permissions: query.userPermissions,
      scope: query.scope || 'NB_DEVELOPER',
    });
    if (!maskPhones) return logs;
    return logs.map((log) => {
      const masked: any = maskLeadPhones(log as any);
      if (typeof masked.customerNumber === 'string') {
        masked.customerNumber = maskPhoneNumber(masked.customerNumber);
      }
      return masked;
    });
  },

  async updateCallLog(
    id: string,
    data: {
      recordingUrl?: string;
      duration?: number;
      callStatus?: string;
    }
  ) {
    const updateData: any = {};
    if (data.recordingUrl !== undefined) updateData.recordingUrl = data.recordingUrl;
    if (data.duration !== undefined) updateData.duration = Number(data.duration);
    if (data.callStatus !== undefined) updateData.callStatus = data.callStatus.toUpperCase();

    const updated = await prisma.crmCallLog.update({
      where: { id },
      data: updateData,
      include: {
        lead: {
          select: { id: true, name: true, phone: true, status: true },
        },
      },
    });

    return updated;
  },

  // ---------------------------------------------------------------------------
  // KPI Metrics for Dashboard
  // ---------------------------------------------------------------------------
  async getKpiMetrics(
    projectId?: string,
    campaignId?: string,
    scope: string = 'NB_DEVELOPER',
    userRole?: string,
    userEmployeeId?: number,
    userId?: string,
    dateStr?: string,
  ) {
    let today: Date;
    if (dateStr) {
      const [year, month, day] = dateStr.split('-').map(Number);
      today = new Date(Date.UTC(year, month - 1, day, 0, 0, 0, 0));
    } else {
      const now = new Date();
      today = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate(), 0, 0, 0, 0));
    }
    const tomorrow = new Date(today.getTime() + 24 * 60 * 60 * 1000);

    const isAdmin = ['ADMIN', 'SUPER_ADMIN', 'SYSTEM_ADMIN'].includes(
      userRole?.toUpperCase() || ''
    );

    const leadWhere: Record<string, unknown> = { isDeleted: false, scope };
    if (campaignId && campaignId !== 'ALL') {
      leadWhere.campaignId = campaignId;
    } else if (projectId && projectId !== 'ALL') {
      leadWhere.campaign = { projectId, scope };
    }

    // Only admin can see ALL TOTAL KPIs across the whole organization.
    // Non-admin individuals only see their own assigned KPIs.
    if (!isAdmin && userEmployeeId) {
      leadWhere.OR = [
        { telecallerId: userEmployeeId },
        { assignedToId: userEmployeeId },
      ];
    }

    const followUpWhere: Record<string, unknown> = {
      scheduledDate: { gte: today, lt: tomorrow },
      status: 'PENDING',
      lead: { ...leadWhere },
    };
    if (!isAdmin) {
      if (userEmployeeId) {
        followUpWhere.OR = [
          { assignedToId: userEmployeeId },
          ...(userId ? [{ createdById: userId }] : []),
          { lead: { isDeleted: false, scope, OR: [{ telecallerId: userEmployeeId }, { assignedToId: userEmployeeId }] } },
        ];
      } else if (userId) {
        followUpWhere.createdById = userId;
      }
    }

    const callLogWhere: Record<string, unknown> = {};
    if (!isAdmin && userEmployeeId) {
      callLogWhere.lead = {
        isDeleted: false,
        scope,
        OR: [
          { telecallerId: userEmployeeId },
          { assignedToId: userEmployeeId },
        ],
      };
    }

    const [
      totalActiveLeads,
      todayFollowUps,
      interestedDeals,
      binCount,
      freshLeads,
      followUpLeads,
      totalCalls,
      answeredCalls,
      missedCalls,
      callDurationSum,
      hotLeads,
      warmLeads,
      coldLeads,
      unsetProspectLeads,
    ] = await Promise.all([
      prisma.crmLead.count({ where: leadWhere }),
      prisma.crmFollowUp.count({ where: followUpWhere }),
      prisma.crmLead.count({
        where: { ...leadWhere, status: CrmLeadStatus.INTERESTED },
      }),
      prisma.crmLead.count({
        where: {
          isDeleted: true,
          scope,
          ...(!isAdmin && userEmployeeId
            ? { OR: [{ telecallerId: userEmployeeId }, { assignedToId: userEmployeeId }] }
            : {}),
          ...(campaignId && campaignId !== 'ALL'
            ? { campaignId }
            : projectId && projectId !== 'ALL'
              ? { campaign: { projectId, scope } }
              : {}),
        },
      }),
      prisma.crmLead.count({
        where: { ...leadWhere, status: CrmLeadStatus.NOT_STARTED },
      }),
      prisma.crmLead.count({
        where: { ...leadWhere, status: CrmLeadStatus.FOLLOW_UP },
      }),
      prisma.crmCallLog.count({ where: callLogWhere }),
      prisma.crmCallLog.count({
        where: {
          ...callLogWhere,
          callStatus: { in: ['ANSWERED', 'ANSWER', 'COMPLETED', 'SUCCESS'] },
        },
      }),
      prisma.crmCallLog.count({
        where: {
          ...callLogWhere,
          callStatus: { in: ['MISSED', 'NOANSWER', 'BUSY', 'FAILED', 'CANCELLED'] },
        },
      }),
      prisma.crmCallLog.aggregate({
        where: callLogWhere,
        _sum: { duration: true },
      }),
      prisma.crmLead.count({ where: { ...leadWhere, prospect: 'HOT' } }),
      prisma.crmLead.count({ where: { ...leadWhere, prospect: 'WARM' } }),
      prisma.crmLead.count({ where: { ...leadWhere, prospect: 'COLD' } }),
      prisma.crmLead.count({
        where: {
          AND: [
            leadWhere,
            {
              OR: [
                { prospect: null },
                { prospect: '' },
                { prospect: { notIn: ['HOT', 'WARM', 'COLD'] } },
              ],
            },
          ],
        },
      }),
    ]);

    const totalSeconds = callDurationSum._sum.duration || 0;
    const totalTalkTimeMinutes = Math.round(totalSeconds / 60);
    // Total never shrinks when leads move to Bin — Active + Bin.
    const totalLeads = totalActiveLeads + binCount;
    const conversionRate = totalActiveLeads > 0
      ? parseFloat(((interestedDeals / totalActiveLeads) * 100).toFixed(1))
      : 0;

    return {
      totalActiveLeads,
      totalLeads,
      todayFollowUps,
      interestedDeals,
      binCount,
      freshLeads,
      followUpLeads,
      totalCalls,
      answeredCalls,
      missedCalls,
      totalTalkTimeMinutes,
      conversionRate,
      hotLeads,
      warmLeads,
      coldLeads,
      unsetProspectLeads,
      isPersonal: !isAdmin,
      employeeId: !isAdmin ? userEmployeeId : undefined,
    };
  },

  // ---------------------------------------------------------------------------
  // Sales Users & Employees from HRMS
  // ---------------------------------------------------------------------------
  async getSalesUsers(query?: { telecallersOnly?: boolean | string }) {
    const isTelecallersOnly =
      query?.telecallersOnly === true || query?.telecallersOnly === 'true';

    const employees = await prisma.employee.findMany({
      where: {
        status: 'ACTIVE',
        user: { isActive: true, deletedAt: null },
        ...(isTelecallersOnly
          ? {
              OR: [
                { user: { role: { name: { contains: 'telecall', mode: 'insensitive' } } } },
                { generalInfo: { designation: { contains: 'telecall', mode: 'insensitive' } } },
              ],
            }
          : {}),
      },
      include: {
        generalInfo: {
          select: {
            fullName: true,
            employeeCode: true,
            designation: true,
            department: true,
            organization: true,
            subOrganization: true,
          },
        },
        user: {
          select: {
            id: true,
            username: true,
            subOrganization: true,
            role: { select: { name: true } },
          },
        },
      },
      orderBy: { id: 'asc' },
    });

    const mapped = employees.map((emp) => ({
      employeeId: emp.id,
      employeeCode: emp.generalInfo?.employeeCode || null,
      userId: emp.userId,
      fullName: emp.generalInfo?.fullName || emp.user?.username || `Employee #${emp.id}`,
      designation: emp.generalInfo?.designation || 'Sales Executive',
      department: emp.generalInfo?.department || 'Sales & Marketing',
      role: emp.user?.role?.name || 'SALES',
      organization: emp.generalInfo?.organization || null,
      subOrganization: emp.generalInfo?.subOrganization || emp.user?.subOrganization || null,
    }));

    if (isTelecallersOnly) {
      return mapped.filter((e) => {
        const r = (e.role || '').toLowerCase();
        return !/admin|superadmin|itadmin/i.test(r);
      });
    }

    return mapped;
  },

  // ---------------------------------------------------------------------------
  // WhatsApp Automation Configuration & Execution (BotBiz WhatsApp API)
  // ---------------------------------------------------------------------------
  async getWhatsappConfig(scope: string = 'NB_DEVELOPER') {
    return whatsappService.getConfig(scope);
  },

  async updateWhatsappConfig(dto: any, updatedBy?: string, scope: string = 'NB_DEVELOPER') {
    return whatsappService.updateConfig(dto, updatedBy, scope);
  },

  async testWhatsappConnection(scope: string = 'NB_DEVELOPER') {
    return whatsappService.testConnection(scope);
  },

  async syncWhatsappTemplates(scope: string = 'NB_DEVELOPER') {
    return whatsappService.syncTemplates(scope);
  },

  async getWhatsappTemplates(scope: string = 'NB_DEVELOPER') {
    return whatsappService.getCachedTemplates(scope);
  },

  async checkWhatsappTemplateStatus(templateId: string, scope: string = 'NB_DEVELOPER') {
    return whatsappService.checkTemplateStatus(templateId, scope);
  },

  async retryWhatsappLog(logId: string, scope: string = 'NB_DEVELOPER') {
    return whatsappService.retryLog(logId, scope);
  },

  async sendTestWhatsappMessage(phone: string, message?: string, templateId?: string, scope: string = 'NB_DEVELOPER') {
    const isFinserve = scope === 'NB_FINSERVE';
    const cached = await whatsappService.getCachedTemplates(scope);

    // Default to first approved template if templateId is not provided
    const targetTemplateId =
      templateId ||
      cached.templates.find((t) => t.status === 'APPROVED' && t.name === 'newlead')?.id ||
      cached.templates.find((t) => t.status === 'APPROVED')?.id;

    if (targetTemplateId) {
      const tmpl = cached.templates.find(
        (t) =>
          t.id === targetTemplateId ||
          String(t.raw?.id) === targetTemplateId ||
          t.name === targetTemplateId,
      );
      return whatsappService.sendDirect({
        phone,
        message:
          message ||
          (tmpl ? `Test of template: ${tmpl.name}` : `Test template dispatch (${isFinserve ? 'NB Capital' : 'NB Infra Projects LTD.'})`),
        event: 'TEST',
        messageType: 'TEMPLATE',
        templateId: tmpl?.id || targetTemplateId,
        templateName: tmpl?.name,
        variables: {
          name: 'Jash',
          customerName: 'Jash',
          client_name: 'Jash',
          pname: isFinserve ? 'NB Capital' : 'Legacy Tower',
        },
        scope,
      });
    }

    const text =
      message ||
      (isFinserve
        ? 'Hello from NB Capital WhatsApp Automation! 💼 Test notification for NB Capital.'
        : 'Hello from NB CRM WhatsApp Automation! 🏢 Test notification for Legacy Tower.');
    return whatsappService.sendDirect({
      phone,
      message: text,
      event: 'TEST',
      messageType: 'TEXT',
      scope,
    });
  },

  async getWhatsappLogs(limit = 50, scope: string = 'NB_DEVELOPER') {
    return whatsappService.getLogs(limit, scope);
  },

  async sendLeadWhatsapp(
    leadId: string,
    payload: {
      phone?: string;
      event?: string;
      message?: string;
      mediaUrl?: string;
      headerMediaUrl?: string;
      headerText?: string;
      messageType?: any;
      templateId?: string;
      templateName?: string;
      templateEndpoint?: string;
      variables?: Record<string, string>;
    },
  ) {
    const lead: any = await prisma.crmLead.findUnique({
      where: { id: leadId },
      include: {
        campaign: { select: { project: { select: { name: true } } } },
        assignedTo: { include: { generalInfo: { select: { fullName: true } } } },
      },
    });
    if (!lead) throw new Error('Lead not found');

    const leadScope = lead.scope || 'NB_DEVELOPER';

    if (payload.event) {
      const triggerRes = await whatsappService.triggerEvent(payload.event, lead, {
        projectName: lead.campaign?.project?.name || (leadScope === 'NB_FINSERVE' ? 'NB Capital' : 'Legacy Tower'),
        agentName: lead.assignedTo?.generalInfo?.fullName,
        scope: leadScope,
      });
      if (triggerRes?.skipped) {
        return {
          success: true,
          skipped: true,
          message: triggerRes.message || triggerRes.error || `Trigger ${payload.event} skipped`,
          error: undefined,
        };
      }
      if (!triggerRes?.success) {
        return {
          success: false,
          error: triggerRes?.error || `Failed to trigger ${payload.event}`,
          message: triggerRes?.message || triggerRes?.error,
        };
      }
      return {
        success: true,
        message: triggerRes.message || `Triggered ${payload.event} for lead`,
        data: triggerRes.data,
      };
    }

    if (!payload.message && !payload.templateId) throw new Error('Message content or Template ID is required');

    // Resolve target recipient phone (from payload, variables, or lead record).
    // Masked UI values contain '*' and must not be sent to BotBiz.
    const looksMasked = (value?: string | null) => String(value || '').includes('*');
    const rawRecipient =
      (payload.phone && String(payload.phone).trim()) ||
      (payload.variables?.phone && String(payload.variables.phone).trim()) ||
      (payload.variables?.number && String(payload.variables.number).trim()) ||
      lead.phone;
    const recipientPhone = looksMasked(rawRecipient) ? lead.phone : rawRecipient;

    // Resolve dynamic lead variables for BotBiz template (name, phone, date, time, calendar_link, etc.)
    const config = await whatsappService.getRawConfig(leadScope);
    const now = new Date();
    const formattedDate = `${String(now.getDate()).padStart(2, '0')}/${String(now.getMonth() + 1).padStart(2, '0')}/${now.getFullYear()}`;
    const formattedTime = now.toLocaleTimeString('en-IN', { hour: '2-digit', minute: '2-digit', hour12: true });
    const custom = (lead.customFields && typeof lead.customFields === 'object')
      ? (lead.customFields as Record<string, any>)
      : {};
    // Pre-Sales Client Name (CRM) — this is what fills WhatsApp {{name}} / Dear …
    const leadName = String(
      lead.name ||
        custom.Client_Name ||
        custom.client_name ||
        custom.customerName ||
        custom.customer_name ||
        custom.name ||
        '',
    ).trim() || 'Valued Client';
    const calendarLink = config.defaultCalendarLink || '';
    const projectName =
      lead.campaign?.project?.name ||
      custom.project_name ||
      custom.Project_Name ||
      custom.project ||
      (leadScope === 'NB_FINSERVE' ? 'NB Capital' : 'Legacy Tower');
    const agentName = lead.assignedTo?.generalInfo?.fullName || 'Property Advisor';

    // Flatten CRM custom field headers into template variables (string values only).
    const customVarMap: Record<string, string> = {};
    for (const [k, v] of Object.entries(custom)) {
      if (v == null) continue;
      const str = String(v).trim();
      if (!str) continue;
      customVarMap[k] = str;
      customVarMap[k.toLowerCase()] = str;
      const snake = k
        .replace(/([a-z0-9])([A-Z])/g, '$1_$2')
        .replace(/\s+/g, '_')
        .toLowerCase();
      if (snake !== k.toLowerCase()) customVarMap[snake] = str;
    }

    const mergedVariables: Record<string, string> = {
      ...customVarMap,
      name: leadName,
      customerName: leadName,
      client_name: leadName,
      phone: recipientPhone,
      number: recipientPhone,
      date: formattedDate,
      time: formattedTime,
      calendar_link: calendarLink,
      calendarLink: calendarLink,
      link: calendarLink,
      project: projectName,
      projectName,
      pname: projectName,
      advisor: agentName,
      salespersonName: agentName,
      // Explicit payload overrides win over CRM defaults.
      ...(payload.variables || {}),
    };

    // Only forward an explicit header text from the client. Auto-filling header with
    // project/lead name was colliding with BotBiz body {{name}} on some templates.
    const headerText =
      (payload.headerText && String(payload.headerText).trim()) || undefined;

    // Greeting must be Pre-Sales CRM Client Name. Reject only exact project labels
    // (not substring matches — a client can be named e.g. "Amit Legacy Tower Buyer").
    const projectCmp = String(projectName || '').trim().toLowerCase();
    const knownProjects = new Set([
      'legacy tower',
      'nb legacy tower',
      'nb capital', 'nb finserve',
      'nb infra',
      'nb infra projects',
      'nb infra projects ltd',
    ]);
    const isProjectLabel = (s: string) => {
      const n = s.trim().toLowerCase().replace(/\s+/g, ' ');
      if (!n) return true;
      return n === projectCmp || knownProjects.has(n);
    };
    // Prefer CRM leadName first, then dialog override if user edited Client Name in the send form.
    const safeName =
      [leadName, mergedVariables.name, mergedVariables.customerName, mergedVariables.client_name, mergedVariables.Client_Name]
        .map((v) => (v == null ? '' : String(v).trim()))
        .find((v) => v && !isProjectLabel(v)) || 'Valued Client';
    const outboundVariables: Record<string, string> = {
      ...mergedVariables,
      name: safeName,
      customerName: safeName,
      client_name: safeName,
      Client_Name: safeName,
    };

    return whatsappService.sendDirect({
      phone: recipientPhone,
      message: payload.message || '',
      mediaUrl: payload.mediaUrl,
      headerMediaUrl: payload.headerMediaUrl || payload.mediaUrl,
      headerText,
      event: 'MANUAL_DISPATCH',
      leadId: lead.id,
      messageType: payload.templateId ? 'TEMPLATE' : (payload.messageType || 'TEXT'),
      templateId: payload.templateId,
      templateName: payload.templateName,
      templateEndpoint: payload.templateEndpoint,
      variables: outboundVariables,
      scope: leadScope,
    });
  },

  async uploadBrochure(
    file: { buffer: Buffer; originalname?: string; mimetype?: string },
    updatedBy?: string,
  ) {
    try {
      const dir = path.join(process.cwd(), 'uploads', 'crm', 'brochures');
      fs.mkdirSync(dir, { recursive: true });
      fs.writeFileSync(path.join(dir, 'legacy-tower.pdf'), file.buffer);
    } catch (_) {}

    let url = 'https://crm.nbsince1946.com/api/crm-public/brochures/legacy-tower.pdf';
    try {
      const cloudUrl = await uploadService.uploadToCloudinary(file, 'crm/brochures');
      if (cloudUrl) url = cloudUrl;
    } catch (_) {}

    await prisma.crmSetting.upsert({
      where: { key: 'whatsapp_default_brochure_url' },
      update: { value: url, updatedBy },
      create: {
        key: 'whatsapp_default_brochure_url',
        value: url,
        description: 'Uploaded Legacy Tower Brochure PDF URL',
        updatedBy,
      },
    });
    const filename = file.originalname || 'Legacy_Tower_Brochure.pdf';
    await prisma.crmSetting.upsert({
      where: { key: 'whatsapp_default_brochure_name' },
      update: { value: filename, updatedBy },
      create: {
        key: 'whatsapp_default_brochure_name',
        value: filename,
        description: 'Uploaded Legacy Tower Brochure Filename',
        updatedBy,
      },
    });
    return {
      url,
      filename,
      message: 'Brochure PDF uploaded and stored permanently',
    };
  },

  async getVirtualBuilding(
    projectId: string,
    towerId: string,
    scope = 'NB_DEVELOPER',
    viewer?: { role?: string | null; permissions?: Record<string, string[]> | null },
  ) {
    const project = await prisma.erpProject.findUnique({
      where: { id: projectId },
      select: { id: true, name: true, projectNo: true, address: true },
    });
    if (!project) throw new Error('Project not found');

    const tower = await prisma.erpProjectTower.findFirst({
      where: { id: towerId, projectId },
      include: {
        units: {
          orderBy: [
            { floorNo: 'desc' },
            { sortOrder: 'asc' },
            { unitNo: 'asc' },
          ],
        },
      },
    });
    if (!tower) throw new Error('Tower not found');

    // Fetch active CRM leads in current scope
    const leads = await prisma.crmLead.findMany({
      where: {
        isDeleted: false,
        scope,
      },
      select: {
        id: true,
        name: true,
        phone: true,
        status: true,
        scheduledVisitAt: true,
        visitedAt: true,
        customFields: true,
        createdAt: true,
        assignedTo: {
          select: {
            id: true,
            generalInfo: {
              select: { fullName: true },
            },
          },
        },
      },
    });

    interface VisitorItem {
      leadId: string;
      leadName: string;
      leadPhone: string;
      status: string;
      visitDate: string;
      salesAgent: string;
      remarks?: string;
    }

    const enrichedUnits = tower.units.map((unit) => {
      const visitors: VisitorItem[] = [];
      let heldBy: {
        leadId?: string;
        name: string;
        phone: string;
        heldAt?: string;
        expiryAt?: string;
        salesAgent?: string;
        notes?: string;
      } | null = null;

      let bookedBy: {
        leadId?: string;
        name: string;
        phone: string;
        bookedAt?: string;
        agreementValue?: number | null;
        notes?: string;
      } | null = null;

      const unitNoUpper = unit.unitNo.toUpperCase().trim();

      for (const lead of leads) {
        const cf = (lead.customFields || {}) as Record<string, any>;
        const unitShown = cf.unitShown as Record<string, any> | undefined;
        let isMatch = false;
        let visitRemark = '';

        if (unitShown) {
          const shownUnitNo = (unitShown.unitNo || '').toString().toUpperCase().trim();
          const shownUnitId = (unitShown.unitId || '').toString();
          if (shownUnitId === unit.id || shownUnitNo === unitNoUpper) {
            isMatch = true;
            visitRemark = unitShown.remarks || '';
          }
        }

        // Also check activityLogs
        if (!isMatch && Array.isArray(cf.activityLogs)) {
          for (const log of cf.activityLogs) {
            if (log && typeof log === 'object') {
              const desc = (log.description || log.title || '').toString().toUpperCase();
              if (desc.includes(unitNoUpper) || (log.unitNo && log.unitNo.toString().toUpperCase() === unitNoUpper)) {
                isMatch = true;
                visitRemark = log.description || '';
                break;
              }
            }
          }
        }

        // Also check proposals
        if (!isMatch && Array.isArray(cf.proposals)) {
          for (const prop of cf.proposals) {
            if (prop && (prop.unitNo || '').toString().toUpperCase().trim() === unitNoUpper) {
              isMatch = true;
              break;
            }
          }
        }

        if (isMatch) {
          const vDate = lead.visitedAt
            ? lead.visitedAt.toISOString()
            : (unitShown?.shownAt ? new Date(unitShown.shownAt).toISOString() : lead.createdAt.toISOString());

          const agentName = lead.assignedTo?.generalInfo?.fullName || unitShown?.shownByName || 'Sales Rep';

          visitors.push({
            leadId: lead.id,
            leadName: lead.name || 'Prospect',
            leadPhone: lead.phone,
            status: lead.status,
            visitDate: vDate,
            salesAgent: agentName,
            remarks: visitRemark,
          });

          // Check if booked
          if (lead.status === 'BOOKING_CONFIRMED' || cf.bookingConfirmedUnit === unit.unitNo) {
            bookedBy = {
              leadId: lead.id,
              name: lead.name || 'Confirmed Buyer',
              phone: lead.phone,
              bookedAt: lead.visitedAt?.toISOString() || lead.createdAt.toISOString(),
              agreementValue: unit.totalValue ? Number(unit.totalValue) : null,
              notes: `Booking confirmed for ${lead.name || lead.phone}`,
            };
          }

          // Check if held
          if (cf.unitHold && cf.unitHold.unitNo === unit.unitNo) {
            heldBy = {
              leadId: lead.id,
              name: lead.name || 'Prospect',
              phone: lead.phone,
              heldAt: cf.unitHold.heldAt || lead.createdAt.toISOString(),
              expiryAt: cf.unitHold.expiryAt,
              salesAgent: agentName,
              notes: cf.unitHold.notes,
            };
          }
        }
      }

      // Check ERP unit status fallback if not bound to a lead
      if (unit.statusCode === 'HOLD' && !heldBy) {
        heldBy = {
          name: unit.remarks ? unit.remarks.replace(/^HOLD:?\s*/i, '') : 'On Hold',
          phone: '',
          notes: unit.remarks || 'Reserved unit',
        };
      }

      if ((unit.statusCode === 'BOOKED' || unit.statusCode === 'SOLD') && !bookedBy) {
        bookedBy = {
          name: unit.remarks ? unit.remarks.replace(/^(BOOKED|SOLD):?\s*/i, '') : 'Booked',
          phone: '',
          agreementValue: unit.totalValue ? Number(unit.totalValue) : null,
          notes: unit.remarks || 'Booked unit',
        };
      }

      // Effective status
      let effectiveStatus = unit.statusCode;
      if (bookedBy) effectiveStatus = 'BOOKED';
      else if (heldBy && unit.statusCode !== 'BOOKED' && unit.statusCode !== 'SOLD') effectiveStatus = 'HOLD';

      return {
        id: unit.id,
        unitNo: unit.unitNo,
        floorNo: unit.floorNo,
        unitTypeCode: unit.unitTypeCode || 'Flat',
        statusCode: effectiveStatus,
        carpetArea: unit.carpetArea ? Number(unit.carpetArea) : null,
        superBuiltUp: unit.superBuiltUp ? Number(unit.superBuiltUp) : null,
        baseRate: unit.baseRate ? Number(unit.baseRate) : null,
        totalValue: unit.totalValue ? Number(unit.totalValue) : (unit.totalUnitValue ? Number(unit.totalUnitValue) : null),
        grandTotal: unit.grandTotal ? Number(unit.grandTotal) : null,
        isDuplex: unit.isDuplex,
        facingCode: unit.facingCode,
        remarks: unit.remarks,
        sortOrder: unit.sortOrder,
        visitorCount: visitors.length,
        visitors,
        heldBy,
        bookedBy,
      };
    });

    // Group units by floor
    const floorMap = new Map<number, typeof enrichedUnits>();
    for (const u of enrichedUnits) {
      if (!floorMap.has(u.floorNo)) {
        floorMap.set(u.floorNo, []);
      }
      floorMap.get(u.floorNo)!.push(u);
    }

    const sortedFloorNumbers = Array.from(floorMap.keys()).sort((a, b) => b - a);

    const floors = sortedFloorNumbers.map((floorNo) => {
      let floorLabel = `Floor ${floorNo}`;
      if (floorNo === 0) floorLabel = 'Ground Floor (GF)';
      else if (floorNo < 0) floorLabel = `Basement ${floorNo}`;

      const units = floorMap.get(floorNo) || [];
      units.sort((a, b) => a.sortOrder - b.sortOrder || a.unitNo.localeCompare(b.unitNo));

      return {
        floorNo,
        floorLabel,
        units,
      };
    });

    const maskPhones = await this.shouldMaskPhones({
      role: viewer?.role,
      permissions: viewer?.permissions,
      scope,
    });
    if (maskPhones) {
      for (const unit of enrichedUnits) {
        for (const visitor of unit.visitors) {
          visitor.leadPhone = maskPhoneNumber(visitor.leadPhone);
        }
        if (unit.heldBy && typeof unit.heldBy.phone === 'string') {
          unit.heldBy.phone = maskPhoneNumber(unit.heldBy.phone);
        }
        if (unit.bookedBy && typeof unit.bookedBy.phone === 'string') {
          unit.bookedBy.phone = maskPhoneNumber(unit.bookedBy.phone);
        }
      }
    }

    const totalUnits = enrichedUnits.length;
    const availableCount = enrichedUnits.filter((u) => u.statusCode === 'AVAILABLE').length;
    const holdCount = enrichedUnits.filter((u) => u.statusCode === 'HOLD').length;
    const bookedCount = enrichedUnits.filter((u) => u.statusCode === 'BOOKED' || u.statusCode === 'SOLD').length;
    const duplexCount = enrichedUnits.filter((u) => u.isDuplex).length;
    const totalVisits = enrichedUnits.reduce((sum, u) => sum + u.visitorCount, 0);

    return {
      project,
      tower: {
        id: tower.id,
        name: tower.name,
        phase: tower.phase,
        floorCount: tower.floorCount,
        flatsPerFloor: tower.flatsPerFloor,
        hasGround: tower.hasGround,
        basementCount: tower.basementCount,
      },
      summary: {
        totalUnits,
        availableCount,
        holdCount,
        bookedCount,
        duplexCount,
        totalVisits,
      },
      floors,
    };
  },

  async updateVirtualBuildingUnit(payload: {
    unitId: string;
    statusCode: string;
    leadId?: string;
    heldByName?: string;
    heldByPhone?: string;
    holdExpiryDate?: string;
    ownerName?: string;
    ownerPhone?: string;
    remarks?: string;
    updatedBy?: string;
  }) {
    const unit = await prisma.erpProjectUnit.findUnique({
      where: { id: payload.unitId },
      include: { tower: { include: { project: true } } },
    });
    if (!unit) throw new Error('Unit not found');

    let newRemarks = payload.remarks || unit.remarks || '';
    if (payload.statusCode === 'HOLD') {
      newRemarks = `HOLD: ${payload.heldByName || 'Reserved'} (${payload.heldByPhone || ''}) ${payload.holdExpiryDate ? `until ${payload.holdExpiryDate}` : ''}. ${payload.remarks || ''}`.trim();
    } else if (payload.statusCode === 'BOOKED' || payload.statusCode === 'SOLD') {
      newRemarks = `BOOKED: ${payload.ownerName || 'Owner'} (${payload.ownerPhone || ''}). ${payload.remarks || ''}`.trim();
    } else if (payload.statusCode === 'AVAILABLE') {
      newRemarks = payload.remarks || '';
    }

    const updatedUnit = await prisma.erpProjectUnit.update({
      where: { id: payload.unitId },
      data: {
        statusCode: payload.statusCode,
        remarks: newRemarks,
      },
    });

    // If unit is part of a duplex, also sync the counterpart unit (upper or lower level)
    if (unit.isDuplex) {
      const counterpartUnitNo = unit.unitNo.endsWith('-2')
        ? unit.unitNo.slice(0, -2)
        : `${unit.unitNo}-2`;

      await prisma.erpProjectUnit.updateMany({
        where: {
          towerId: unit.towerId,
          unitNo: counterpartUnitNo,
        },
        data: {
          statusCode: payload.statusCode,
          remarks: newRemarks,
        },
      });
    }

    if (payload.leadId) {
      const lead = await prisma.crmLead.findUnique({ where: { id: payload.leadId } });
      if (lead) {
        const cf = (lead.customFields || {}) as Record<string, any>;
        const activityLogs = Array.isArray(cf.activityLogs) ? [...cf.activityLogs] : [];

        let newLeadStatus = lead.status;
        if (payload.statusCode === 'BOOKED' || payload.statusCode === 'SOLD') {
          newLeadStatus = 'BOOKING_CONFIRMED' as any;
          cf.bookingConfirmedUnit = unit.unitNo;
          activityLogs.unshift({
            id: `LOG-${Date.now()}`,
            title: `Unit ${unit.unitNo} Booking Confirmed`,
            description: `Unit ${unit.unitNo} in ${unit.tower.name} booked. ${payload.remarks || ''}`,
            type: 'UNIT_BOOKED',
            timestamp: new Date().toISOString(),
            performedByName: payload.updatedBy || 'Sales Manager',
          });
        } else if (payload.statusCode === 'HOLD') {
          cf.unitHold = {
            unitNo: unit.unitNo,
            unitId: unit.id,
            towerName: unit.tower.name,
            heldAt: new Date().toISOString(),
            expiryAt: payload.holdExpiryDate,
            notes: payload.remarks,
          };
          activityLogs.unshift({
            id: `LOG-${Date.now()}`,
            title: `Unit ${unit.unitNo} Placed On Hold`,
            description: `Unit ${unit.unitNo} in ${unit.tower.name} placed on hold. Expiry: ${payload.holdExpiryDate || 'N/A'}. ${payload.remarks || ''}`,
            type: 'UNIT_HOLD',
            timestamp: new Date().toISOString(),
            performedByName: payload.updatedBy || 'Sales Manager',
          });
        }

        cf.activityLogs = activityLogs;
        const finalCf =
          newLeadStatus === 'BOOKING_CONFIRMED'
            ? await this._attachCpClosureDetails(lead, cf)
            : cf;

        await prisma.crmLead.update({
          where: { id: payload.leadId },
          data: {
            status: newLeadStatus,
            customFields: finalCf,
          },
        });
      }
    }

    return updatedUnit;
  },

  // ---------------------------------------------------------------------------
  // Finserve Application Form, Details & Client Portal (CrmLoan* tables)
  // ---------------------------------------------------------------------------
  async migrateFinserveLoanTables() {
    return migrateLoanDataFromCustomFields();
  },

  async updateLeadApplicationDetails(
    leadId: string,
    dto: UpdateLeadApplicationDetailsDto,
    _updatedById?: string,
  ) {
    const lead = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!lead) throw new Error('Lead not found');

    const loan = await ensureLoanApplication(leadId);
    const currentDetails =
      loan.applicationDetails && typeof loan.applicationDetails === 'object' && !Array.isArray(loan.applicationDetails)
        ? { ...(loan.applicationDetails as Record<string, any>) }
        : {};
    const mergedDetails = {
      ...currentDetails,
      ...(dto.applicationDetails || {}),
      ...(dto.loanType ? { loanType: dto.loanType } : {}),
    };

    await prisma.crmLoanApplication.update({
      where: { id: loan.id },
      data: {
        loanType: dto.loanType || loan.loanType,
        applicationDetails: mergedDetails,
      },
    });

    const leadUpdate: any = {};
    if (dto.status) leadUpdate.status = dto.status;
    // Keep a denormalized email on lead customFields for search/display (non-loan key).
    if (dto.applicationDetails?.personalEmail) {
      const custom =
        lead.customFields && typeof lead.customFields === 'object'
          ? { ...(lead.customFields as Record<string, any>) }
          : {};
      custom.email = dto.applicationDetails.personalEmail;
      leadUpdate.customFields = custom;
    }
    if (Object.keys(leadUpdate).length) {
      await prisma.crmLead.update({ where: { id: leadId }, data: leadUpdate });
    }

    const hydrated = await getHydratedLeadById(leadId);
    if (!hydrated) throw new Error('Lead not found');
    return hydrated;
  },

  async updateFinservePipeline(
    leadId: string,
    dto: UpdateFinservePipelineDto,
    updatedByName?: string,
  ) {
    const lead = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!lead) throw new Error('Lead not found');

    const loan = await ensureLoanApplication(leadId);
    const data: Record<string, any> = {};

    if (dto.forwardedForProcessing) {
      data.forwardedToId =
        dto.forwardedForProcessing.forwardedToId != null
          ? Number(dto.forwardedForProcessing.forwardedToId)
          : loan.forwardedToId;
      data.forwardedToName = dto.forwardedForProcessing.forwardedToName || loan.forwardedToName;
      data.forwardedAt = dto.forwardedForProcessing.forwardedAt
        ? new Date(dto.forwardedForProcessing.forwardedAt)
        : new Date();
      data.forwardedBy =
        updatedByName || dto.forwardedForProcessing.forwardedBy || loan.forwardedBy || 'System';
      data.forwardedRemarks = dto.forwardedForProcessing.remarks ?? loan.forwardedRemarks;
    }

    if (dto.finalBank) {
      data.finalBankName = dto.finalBank.bankName || loan.finalBankName;
      data.finalBankRoi = dto.finalBank.roi ?? loan.finalBankRoi;
      data.finalBankApplicationId = dto.finalBank.applicationId ?? loan.finalBankApplicationId;
      data.finalBankId = dto.finalBank.bankId ?? loan.finalBankId;
      data.loanAgreementNumber = dto.finalBank.loanAgreementNumber ?? loan.loanAgreementNumber;
      data.finalizedAt = dto.finalBank.finalizedAt
        ? new Date(dto.finalBank.finalizedAt)
        : new Date();
      data.finalizedBy = updatedByName || dto.finalBank.finalizedBy || loan.finalizedBy || 'System';
    }

    if (dto.disbursementDetails) {
      const disb = dto.disbursementDetails;
      if (disb.currentTentativeDate != null) {
        data.currentTentativeDate = disb.currentTentativeDate
          ? new Date(disb.currentTentativeDate)
          : null;
      }
      if (disb.isDisbursed != null) data.isDisbursed = !!disb.isDisbursed;
      if (disb.disbursedAt != null) {
        data.disbursedAt = disb.disbursedAt ? new Date(disb.disbursedAt) : null;
      }
      if (disb.disbursedAmount != null) data.disbursedAmount = disb.disbursedAmount;
      if (disb.remarks != null) data.disbursementRemarks = disb.remarks;
      if (disb.flowClosed != null) data.flowClosed = !!disb.flowClosed;
      if (Array.isArray(disb.tentativeDates)) {
        await syncTentativeDates(loan.id, disb.tentativeDates);
      }
    }

    if (dto.loanStage) data.loanStage = dto.loanStage;

    if (Object.keys(data).length) {
      await prisma.crmLoanApplication.update({ where: { id: loan.id }, data });
    }

    if (dto.bankApplications) {
      await syncBankApplications(loan.id, dto.bankApplications);
    }

    const leadUpdate: any = {};
    if (dto.forwardedForProcessing?.forwardedToId) {
      leadUpdate.assignedToId = Number(dto.forwardedForProcessing.forwardedToId);
    }
    if (dto.status) leadUpdate.status = dto.status;
    if (Object.keys(leadUpdate).length) {
      await prisma.crmLead.update({ where: { id: leadId }, data: leadUpdate });
    }

    const hydrated = await getHydratedLeadById(leadId);
    if (!hydrated) throw new Error('Lead not found');
    return hydrated;
  },

  async addBankQuery(
    leadId: string,
    dto: { query: string; required: string; stage?: string },
    raisedByName?: string,
  ) {
    const lead = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!lead) throw new Error('Lead not found');
    if (!dto.query || !dto.required) {
      throw new Error('Query and Required details are mandatory');
    }

    const loan = await ensureLoanApplication(leadId);
    const created = await prisma.crmLoanBankQuery.create({
      data: {
        loanApplicationId: loan.id,
        query: dto.query.trim(),
        required: dto.required.trim(),
        stage: dto.stage || 'General',
        status: 'OPEN',
        raisedBy: raisedByName || 'Staff',
      },
    });

    const newQuery: BankQueryItem = {
      id: created.id,
      query: created.query,
      required: created.required,
      stage: created.stage || 'General',
      status: 'OPEN',
      raisedAt: created.raisedAt.toISOString(),
      raisedBy: created.raisedBy || 'Staff',
    };

    const hydrated = await getHydratedLeadById(leadId);
    return { updatedLead: hydrated, query: newQuery };
  },

  async resolveBankQuery(
    leadId: string,
    queryId: string,
    dto: { resolutionNotes?: string },
    resolvedByName?: string,
  ) {
    const lead = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!lead) throw new Error('Lead not found');

    const loan = await ensureLoanApplication(leadId);
    const existing = await prisma.crmLoanBankQuery.findFirst({
      where: { id: queryId, loanApplicationId: loan.id },
    });
    if (!existing) throw new Error('Query not found');

    const updatedQuery = await prisma.crmLoanBankQuery.update({
      where: { id: queryId },
      data: {
        status: 'RESOLVED',
        resolvedAt: new Date(),
        resolvedBy: resolvedByName || 'Staff',
        resolutionNotes: dto.resolutionNotes?.trim() || '',
      },
    });

    const query: BankQueryItem = {
      id: updatedQuery.id,
      query: updatedQuery.query,
      required: updatedQuery.required,
      stage: updatedQuery.stage || undefined,
      status: 'RESOLVED',
      raisedAt: updatedQuery.raisedAt.toISOString(),
      raisedBy: updatedQuery.raisedBy || undefined,
      resolvedAt: updatedQuery.resolvedAt?.toISOString(),
      resolvedBy: updatedQuery.resolvedBy || undefined,
      resolutionNotes: updatedQuery.resolutionNotes || undefined,
    };

    const hydrated = await getHydratedLeadById(leadId);
    return { updatedLead: hydrated, query };
  },

  async generateClientPortalLink(leadId: string, baseUrl?: string) {
    const lead = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!lead) throw new Error('Lead not found');

    const loan = await ensureLoanApplication(leadId);
    let token = loan.portalToken;
    if (!token) {
      token = crypto.randomBytes(16).toString('hex');
    }

    const port = process.env.PORT || '4000';
    const base = (baseUrl || `http://localhost:${port}`).replace(/\/+$/, '');
    const link = `${base}/client-portal?token=${token}`;

    await prisma.crmLoanApplication.update({
      where: { id: loan.id },
      data: { portalToken: token, portalLink: link },
    });

    const hydrated = await getHydratedLeadById(leadId);
    return {
      token,
      link,
      portalUrl: link,
      leadId: lead.id,
      leadName: lead.name,
      phone: lead.phone,
      lead: hydrated,
    };
  },

  async getClientPortalInfo(token: string) {
    if (!token) throw new Error('Portal token is required');
    const loan = await findLoanByPortalToken(token);
    if (!loan?.lead || loan.lead.isDeleted) throw new Error('Invalid or expired application link');

    const lead = loan.lead;
    const custom = (lead.customFields as any) || {};
    const appDetails =
      loan.applicationDetails && typeof loan.applicationDetails === 'object'
        ? (loan.applicationDetails as Record<string, any>)
        : {};
    const candidatePhones = [
      appDetails.mobileNo,
      lead.phone,
      custom.Phone,
      custom.phone,
      custom.mobile,
      appDetails.alternateNo,
      custom.alternateNo,
    ]
      .filter(Boolean)
      .map((p) => String(p).replace(/\D/g, '').slice(-10))
      .filter((p) => p.length >= 4);

    const primaryPhone = candidatePhones[0] || '';
    const maskedPhone = primaryPhone.length >= 10
      ? `+91 ******${primaryPhone.slice(-4)}`
      : (primaryPhone ? `******${primaryPhone.slice(-4)}` : 'Registered Mobile Number');

    return {
      valid: true,
      leadName: lead.name || custom.Client_Name || 'Valued Client',
      maskedPhone,
      phoneHint: primaryPhone.length >= 4 ? primaryPhone.slice(-4) : '',
      loanType: loan.loanType || custom.Loan_Type || appDetails.loanType || 'Personal Loan',
    };
  },

  async sendClientPortalOtp(token: string, mobile: string) {
    if (!token || !mobile) throw new Error('Token and registered mobile number are required');
    const loan = await findLoanByPortalToken(token);
    if (!loan?.lead || loan.lead.isDeleted) throw new Error('Invalid or expired application link');

    const lead = loan.lead;
    const cleanInput = mobile.replace(/\D/g, '').slice(-10);
    const custom = (lead.customFields as any) || {};
    const appDetails =
      loan.applicationDetails && typeof loan.applicationDetails === 'object'
        ? (loan.applicationDetails as Record<string, any>)
        : {};

    const validPhones = [
      appDetails.mobileNo,
      lead.phone,
      custom.Phone,
      custom.phone,
      custom.mobile,
      appDetails.alternateNo,
      custom.alternateNo,
    ]
      .filter(Boolean)
      .map((p) => String(p).replace(/\D/g, '').slice(-10))
      .filter((p) => p.length === 10);

    const isMatch = validPhones.length === 0 || validPhones.includes(cleanInput);
    if (!isMatch) {
      const hint = validPhones[0] ? `ending in ****${validPhones[0].slice(-4)}` : 'registered with application';
      throw new Error(`Entered mobile does not match registered number (${hint})`);
    }

    const email =
      appDetails.personalEmail ||
      appDetails.officialEmail ||
      custom.email ||
      custom.Email ||
      '';

    const now = Date.now();
    const rateLimit = await getPortalOtpRateLimit(token);

    if (rateLimit.lockoutUntil && now < rateLimit.lockoutUntil) {
      const remainingMins = Math.ceil((rateLimit.lockoutUntil - now) / 60000);
      throw new Error(`Maximum verification attempts reached (3/3). For security, please try again after ${remainingMins} minute(s).`);
    }

    if (rateLimit.lockoutUntil && now >= rateLimit.lockoutUntil) {
      rateLimit.attempts = 0;
      rateLimit.firstAttemptAt = 0;
      rateLimit.lastSentAt = 0;
      rateLimit.lockoutUntil = 0;
    } else if (rateLimit.firstAttemptAt && (now - rateLimit.firstAttemptAt > 60 * 60 * 1000)) {
      rateLimit.attempts = 0;
      rateLimit.firstAttemptAt = 0;
      rateLimit.lastSentAt = 0;
      rateLimit.lockoutUntil = 0;
    }

    if (rateLimit.lastSentAt && (now - rateLimit.lastSentAt < 30 * 1000)) {
      const waitSecs = Math.ceil((30 * 1000 - (now - rateLimit.lastSentAt)) / 1000);
      throw new Error(`Please wait ${waitSecs}s before requesting a new verification code.`);
    }

    if (rateLimit.attempts >= 3) {
      rateLimit.lockoutUntil = now + 60 * 60 * 1000;
      await setPortalOtpRateLimit(token, rateLimit);
      throw new Error('Maximum verification attempts reached (3/3). Please try again after 1 hour.');
    }

    rateLimit.attempts += 1;
    if (!rateLimit.firstAttemptAt) rateLimit.firstAttemptAt = now;
    rateLimit.lastSentAt = now;
    await setPortalOtpRateLimit(token, rateLimit);

    const otp = Math.floor(100000 + Math.random() * 900000).toString();
    await setPortalOtp(token, {
      code: otp,
      expiresAt: Date.now() + 10 * 60 * 1000,
      mobile: cleanInput,
    });

    let emailSent = false;
    if (email) {
      try {
        await sendFinserveClientOtpEmail(email, lead.name || 'Valued Client', otp);
        emailSent = true;
      } catch (err: any) {
        console.error('[sendFinserveClientOtpEmail error]', err?.message || err);
      }
    }

    const parts = (email || 'client@registered.phone').split('@');
    const maskedEmail = email
      ? (parts[0].length > 2 ? `${parts[0].slice(0, 2)}***@${parts[1]}` : `*@${parts[1]}`)
      : `SMS / Registered Mobile (+91 ******${cleanInput.slice(-4)})`;

    const remainingAttempts = Math.max(0, 3 - rateLimit.attempts);
    return {
      success: true,
      maskedEmail,
      message: emailSent
        ? `Verification code sent to registered email (${maskedEmail})`
        : `Verification code sent to registered email (${maskedEmail})`,
      cooldownSeconds: 30,
      attemptsRemaining: remainingAttempts,
      lockoutUntil: rateLimit.attempts >= 3 ? rateLimit.lockoutUntil : null,
    };
  },

  async verifyClientPortalOtp(token: string, mobile: string, otp: string) {
    if (!token || !mobile || !otp) throw new Error('Token, mobile number, and OTP are required');
    const loan = await findLoanByPortalToken(token);
    if (!loan?.lead || loan.lead.isDeleted) throw new Error('Invalid or expired application link');

    const lead = loan.lead;
    const portalOtp = await getPortalOtp(token);

    if (!portalOtp || portalOtp.code !== otp.trim()) {
      throw new Error('Invalid verification code entered');
    }
    if (Date.now() > portalOtp.expiresAt) {
      throw new Error('Verification code has expired. Please request a new code.');
    }
    await clearPortalOtp(token);

    const settings = await this.getSettings('NB_FINSERVE');
    const loanTypeDocsMap: Record<string, string[]> = JSON.parse(settings.loan_type_docs_map || '{}');
    const loanDocTypes: any[] = JSON.parse(settings.loan_doc_types || '[]');

    const custom = (lead.customFields as any) || {};
    const rawAppDetails =
      loan.applicationDetails && typeof loan.applicationDetails === 'object'
        ? (loan.applicationDetails as Record<string, any>)
        : {};
    const loanAmountVal =
      rawAppDetails.requiredLoanAmount ||
      custom.Amount ||
      custom.amount ||
      custom.loanAmount ||
      custom.Budget ||
      '';

    const appDetails = {
      requiredLoanAmount: loanAmountVal ? String(loanAmountVal) : '',
      loanPurpose:
        rawAppDetails.loanPurpose ||
        loan.loanType ||
        custom.Loan_Type ||
        custom.purpose ||
        'Personal / Home Loan',
      personalEmail: rawAppDetails.personalEmail || custom.Email || custom.email || '',
      mobileNo:
        rawAppDetails.mobileNo ||
        lead.phone ||
        custom.Phone ||
        custom.phone ||
        custom.mobile ||
        '',
      alternateNo: rawAppDetails.alternateNo || custom.alternateNo || custom.Alternate_Phone || '',
      currentAddress:
        rawAppDetails.currentAddress ||
        custom.Address ||
        custom.address ||
        custom.Location ||
        '',
      permanentAddress:
        rawAppDetails.permanentAddress ||
        custom.Address ||
        custom.address ||
        custom.Location ||
        '',
      companyName: rawAppDetails.companyName || custom.Company || custom.company || '',
      companyAddress: rawAppDetails.companyAddress || custom.Company_Address || custom.companyAddress || '',
      ...rawAppDetails,
    };
    if (!appDetails.requiredLoanAmount && loanAmountVal) {
      appDetails.requiredLoanAmount = String(loanAmountVal);
    }

    const loanType =
      loan.loanType || custom.Loan_Type || (appDetails as any).loanType || 'Personal Loan';
    const requiredDocIds =
      loanTypeDocsMap[loanType] ||
      loanTypeDocsMap['Personal Loan'] ||
      loanTypeDocsMap['Home Loan'] ||
      [];

    const uploadedDocs = (loan.documents || []).map((d) => ({
      id: d.id,
      docTypeId: d.docTypeId,
      docName: d.docName,
      fileUrl: d.fileUrl,
      fileName: d.fileName,
      fileSize: d.fileSize ?? undefined,
      uploadedAt: d.uploadedAt.toISOString(),
      uploadedBy: d.uploadedBy || undefined,
      status: d.status,
    }));

    const requiredDocsList = requiredDocIds.map((docId) => {
      const docDef = loanDocTypes.find((d) => d.id === docId) || {
        id: docId,
        name: docId.replace(/_/g, ' ').toUpperCase(),
        maxFileSizeMb: 10,
        allowedFormats: ['pdf', 'jpg', 'png'],
      };
      const uploaded = uploadedDocs.find((u) => u.docTypeId === docId);
      return {
        id: docDef.id,
        name: docDef.name,
        maxFileSizeMb: docDef.maxFileSizeMb || 10,
        allowedFormats: docDef.allowedFormats || ['pdf', 'jpg', 'jpeg', 'png'],
        isUploaded: !!uploaded,
        uploadedItem: uploaded || null,
      };
    });

    return {
      success: true,
      lead: {
        id: lead.id,
        name: lead.name,
        phone: lead.phone,
        loanType,
        applicationDetails: appDetails,
        requiredDocs: requiredDocsList,
        uploadedDocs,
        isSubmitted: loan.clientPortalStatus === 'SUBMITTED' || !!loan.clientPortalConfirmed,
        submittedAt: loan.clientPortalSubmittedAt?.toISOString() || null,
        clientPortalStatus: loan.clientPortalStatus || 'DRAFT',
      },
    };
  },

  async submitClientPortal(token: string) {
    if (!token) throw new Error('Application token is required');
    const loan = await findLoanByPortalToken(token);
    if (!loan?.lead || loan.lead.isDeleted) throw new Error('Invalid or expired application link');

    if (loan.clientPortalStatus === 'SUBMITTED' || loan.clientPortalConfirmed) {
      return {
        success: true,
        alreadySubmitted: true,
        message: 'Application has already been confirmed and submitted.',
        submittedAt: loan.clientPortalSubmittedAt?.toISOString(),
      };
    }

    const docCount = await prisma.crmLoanDocument.count({
      where: { loanApplicationId: loan.id },
    });
    if (!docCount) {
      throw new Error('Please upload at least one required loan document before submitting.');
    }

    const submittedAt = new Date();
    await prisma.crmLoanApplication.update({
      where: { id: loan.id },
      data: {
        clientPortalStatus: 'SUBMITTED',
        clientPortalSubmittedAt: submittedAt,
        clientPortalConfirmed: true,
      },
    });

    return {
      success: true,
      message: 'Application confirmed and locked successfully. Your loan advisor can now review your file.',
      submittedAt: submittedAt.toISOString(),
    };
  },

  async uploadClientPortalDoc(token: string, docTypeId: string, docName: string, file: { originalname: string; buffer: Buffer; size: number; mimetype: string }) {
    if (!token || !docTypeId || !file) throw new Error('Token, document type, and file are required');
    const loan = await findLoanByPortalToken(token);
    if (!loan?.lead || loan.lead.isDeleted) throw new Error('Invalid or expired application link');

    const lead = loan.lead;
    const settings = await this.getSettings('NB_FINSERVE');
    const loanDocTypes: any[] = JSON.parse(settings.loan_doc_types || '[]');
    const docDef = loanDocTypes.find((d) => d.id === docTypeId);

    const maxMb = Number(docDef?.maxFileSizeMb) || 10;
    const maxBytes = maxMb * 1024 * 1024;
    if (file.size > maxBytes) {
      throw new Error(`File size (${(file.size / (1024 * 1024)).toFixed(1)}MB) exceeds the maximum allowed limit of ${maxMb}MB for this document.`);
    }

    const ext = path.extname(file.originalname) || '.pdf';
    const cleanExt = ext.replace('.', '').toLowerCase();
    const allowed = (docDef?.allowedFormats || ['pdf', 'jpg', 'jpeg', 'png']).map((f: string) => f.toLowerCase().replace('.', ''));
    if (!allowed.includes(cleanExt)) {
      throw new Error(`File format .${cleanExt} is not permitted. Allowed formats: ${allowed.join(', ').toUpperCase()}`);
    }

    let fileUrl = '';
    const safeName = `${lead.id}_${docTypeId}_${Date.now()}${ext}`;
    try {
      const uploadsDir = path.join(process.cwd(), 'uploads', 'crm', 'client-docs');
      fs.mkdirSync(uploadsDir, { recursive: true });
      fs.writeFileSync(path.join(uploadsDir, safeName), file.buffer);
      fileUrl = `/uploads/crm/client-docs/${safeName}`;
    } catch (_) {}

    try {
      const cloudUrl = await uploadService.uploadToCloudinary(file, 'crm/client-docs');
      if (cloudUrl) fileUrl = cloudUrl;
    } catch (e) {
      console.warn('[uploadClientPortalDoc] Cloudinary upload fallback to local storage:', e);
      if (!fileUrl) {
        const uploadsDir = path.join(process.cwd(), 'uploads', 'crm', 'client-docs');
        fs.mkdirSync(uploadsDir, { recursive: true });
        fs.writeFileSync(path.join(uploadsDir, safeName), file.buffer);
        fileUrl = `/uploads/crm/client-docs/${safeName}`;
      }
    }

    const existing = await prisma.crmLoanDocument.findFirst({
      where: { loanApplicationId: loan.id, docTypeId },
    });

    const docData = {
      docTypeId,
      docName: docName || docTypeId.replace(/_/g, ' ').toUpperCase(),
      fileName: file.originalname,
      fileUrl,
      fileSize: file.size,
      uploadedAt: new Date(),
      uploadedBy: 'CLIENT',
      status: 'VERIFIED',
      source: 'portal',
    };

    const saved = existing
      ? await prisma.crmLoanDocument.update({ where: { id: existing.id }, data: docData })
      : await prisma.crmLoanDocument.create({
          data: { loanApplicationId: loan.id, ...docData },
        });

    const documents = await prisma.crmLoanDocument.findMany({
      where: { loanApplicationId: loan.id },
      orderBy: { uploadedAt: 'desc' },
    });

    const newDocItem = {
      id: saved.id,
      docTypeId: saved.docTypeId,
      docName: saved.docName,
      fileName: saved.fileName,
      fileUrl: saved.fileUrl,
      fileSize: saved.fileSize ?? undefined,
      uploadedAt: saved.uploadedAt.toISOString(),
      uploadedBy: saved.uploadedBy || 'CLIENT',
      status: saved.status,
    };

    return {
      success: true,
      document: newDocItem,
      uploadedDocs: documents.map((d) => ({
        id: d.id,
        docTypeId: d.docTypeId,
        docName: d.docName,
        fileName: d.fileName,
        fileUrl: d.fileUrl,
        fileSize: d.fileSize ?? undefined,
        uploadedAt: d.uploadedAt.toISOString(),
        uploadedBy: d.uploadedBy || undefined,
        status: d.status,
      })),
    };
  },

  /**
   * Record a post-sales payment against a unit installment or a charge line
   * (TAX / MAINTENANCE / OTHER). Updates schedule or chargeBreakdown and appends ledger.
   */
  async recordPaymentEntry(
    leadId: string,
    dto: {
      installmentSeq?: number;
      amount: number;
      mode: string;
      reference?: string;
      note?: string;
      proofUrl?: string;
      proofFileName?: string;
      paidAt?: string;
      category?: string;
      chargeKey?: string;
    },
    userContext?: { userId?: string; employeeId?: number; name?: string },
  ) {
    const lead = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!lead) throw new Error('Lead not found');
    if (lead.status !== 'BOOKING_CONFIRMED') {
      throw new Error('Payments can only be recorded for finalized (BOOKING_CONFIRMED) bookings');
    }

    const amount = Number(dto.amount);
    if (!Number.isFinite(amount) || amount <= 0) throw new Error('Payment amount must be greater than 0');
    const mode = String(dto.mode || '').trim().toUpperCase();
    if (!mode) throw new Error('Payment mode is required (CASH / CHEQUE / DD / UPI / NEFT / RTGS / OTHER)');

    const category = String(dto.category || 'UNIT').trim().toUpperCase();
    if (!['UNIT', 'TAX', 'MAINTENANCE', 'OTHER'].includes(category)) {
      throw new Error('category must be UNIT, TAX, MAINTENANCE, or OTHER');
    }

    const custom = (lead.customFields && typeof lead.customFields === 'object'
      ? { ...(lead.customFields as Record<string, any>) }
      : {}) as Record<string, any>;

    let schedule: any[] = Array.isArray(custom.paymentSchedule) ? [...custom.paymentSchedule] : [];
    if (!schedule.length && Array.isArray(custom.bookedProposalSnapshot?.paymentSchedule)) {
      schedule = [...custom.bookedProposalSnapshot.paymentSchedule];
    }

    const breakdownRaw =
      custom.chargeBreakdown && typeof custom.chargeBreakdown === 'object'
        ? { ...custom.chargeBreakdown }
        : custom.bookedProposalSnapshot?.chargeBreakdown &&
            typeof custom.bookedProposalSnapshot.chargeBreakdown === 'object'
          ? { ...custom.bookedProposalSnapshot.chargeBreakdown }
          : { taxes: [], maintenance: [], otherCharges: [] };

    const cloneLines = (key: string) =>
      Array.isArray(breakdownRaw[key])
        ? breakdownRaw[key].map((r: any) => ({ ...r }))
        : [];

    let taxes = cloneLines('taxes');
    let maintenance = cloneLines('maintenance');
    let otherCharges = cloneLines('otherCharges');

    const sumLines = (rows: any[]) =>
      rows.reduce((s, r) => s + (Number(r.amount) || 0), 0);

    let installmentName = '';
    let installmentSeq: number | null = null;
    let chargeKey: string | null = null;

    if (category === 'UNIT') {
      const seq = Number(dto.installmentSeq);
      if (!Number.isFinite(seq) || seq < 1) throw new Error('installmentSeq is required for UNIT payments');
      if (!schedule.length) throw new Error('No payment schedule found on this booking');

      const idx = schedule.findIndex((r) => Number(r.seq) === seq);
      if (idx < 0) throw new Error(`Installment #${seq} not found on payment schedule`);

      const row = { ...schedule[idx] };
      const dueAmount = Number(row.amount) || 0;
      const alreadyPaid = Number(row.paidAmount) || 0;
      const newPaid = Math.round((alreadyPaid + amount) * 100) / 100;
      const balance = Math.max(0, Math.round((dueAmount - newPaid) * 100) / 100);
      let status = 'PENDING';
      if (newPaid <= 0) status = 'PENDING';
      else if (balance <= 0.009) status = 'PAID';
      else status = 'PARTIAL';

      row.paidAmount = newPaid;
      row.balance = balance;
      row.status = status;
      schedule[idx] = row;
      installmentSeq = seq;
      installmentName = String(row.name || `Installment ${seq}`);

      // Convert promised booking token when first installment is paid
      if (custom.bookingToken && typeof custom.bookingToken === 'object') {
        const tok = { ...custom.bookingToken };
        if (String(tok.status || '').toUpperCase() === 'PROMISED' && seq === 1) {
          tok.status = 'PAID';
          tok.mode = mode;
          tok.reference = String(dto.reference || '').trim();
          tok.paidAt = dto.paidAt || new Date().toISOString();
          custom.bookingToken = tok;
        }
      }
    } else {
      const key = String(dto.chargeKey || '').trim();
      if (!key) throw new Error('chargeKey is required for charge-category payments');

      const bucket =
        category === 'TAX' ? taxes : category === 'MAINTENANCE' ? maintenance : otherCharges;
      const idx = bucket.findIndex((r: any) => String(r.key || '') === key);
      if (idx < 0) throw new Error(`Charge line "${key}" not found on booking charge breakdown`);

      const row = { ...bucket[idx] };
      const dueAmount = Number(row.amount) || 0;
      const alreadyPaid = Number(row.paidAmount) || 0;
      const newPaid = Math.round((alreadyPaid + amount) * 100) / 100;
      const balance = Math.max(0, Math.round((dueAmount - newPaid) * 100) / 100);
      row.paidAmount = newPaid;
      row.balance = balance;
      row.status = newPaid <= 0 ? 'PENDING' : balance <= 0.009 ? 'PAID' : 'PARTIAL';
      bucket[idx] = row;
      chargeKey = key;
      installmentName = String(row.name || key);

      if (category === 'TAX') taxes = bucket;
      else if (category === 'MAINTENANCE') maintenance = bucket;
      else otherCharges = bucket;
    }

    const ledger: any[] = Array.isArray(custom.paymentLedger) ? [...custom.paymentLedger] : [];

    const unitAgreementValue =
      Number(custom.unitAgreementValue) ||
      Number(custom.bookedProposalSnapshot?.unitAgreementValue) ||
      schedule.reduce((s, r) => s + (Number(r.amount) || 0), 0);

    const chargeBreakdown = {
      taxes,
      maintenance,
      otherCharges,
      taxesSubtotal: sumLines(taxes),
      maintenanceSubtotal: sumLines(maintenance),
      otherChargesSubtotal: sumLines(otherCharges),
    };

    const unitCollected = schedule.reduce((s, r) => s + (Number(r.paidAmount) || 0), 0);
    const taxPaidNow = taxes.reduce((s: number, r: any) => s + (Number(r.paidAmount) || 0), 0);
    const maintPaidNow = maintenance.reduce((s: number, r: any) => s + (Number(r.paidAmount) || 0), 0);
    const otherPaidNow = otherCharges.reduce((s: number, r: any) => s + (Number(r.paidAmount) || 0), 0);

    const overallDue =
      unitAgreementValue +
      chargeBreakdown.taxesSubtotal +
      chargeBreakdown.maintenanceSubtotal +
      chargeBreakdown.otherChargesSubtotal;
    const overallCollected = unitCollected + taxPaidNow + maintPaidNow + otherPaidNow;
    const runningBalanceAfter = Math.max(0, Math.round((overallDue - overallCollected) * 100) / 100);

    const entry = {
      id: `pay_${Date.now()}_${Math.floor(Math.random() * 1000)}`,
      category,
      installmentSeq,
      installmentName,
      chargeKey,
      amount,
      mode,
      reference: String(dto.reference || '').trim(),
      note: String(dto.note || '').trim(),
      proofUrl: dto.proofUrl || null,
      proofFileName: dto.proofFileName || null,
      paidAt: dto.paidAt || new Date().toISOString(),
      recordedAt: new Date().toISOString(),
      recordedById: userContext?.employeeId || null,
      recordedByName: userContext?.name || 'Post Sales',
      runningBalanceAfter,
    };
    ledger.push(entry);

    if (category === 'UNIT') {
      custom.paymentSchedule = schedule;
    }
    custom.chargeBreakdown = chargeBreakdown;
    custom.paymentLedger = ledger;
    custom.postSalesHandoff = true;
    if (custom.bookedProposalSnapshot && typeof custom.bookedProposalSnapshot === 'object') {
      custom.bookedProposalSnapshot = {
        ...custom.bookedProposalSnapshot,
        paymentSchedule: schedule,
        chargeBreakdown,
        unitAgreementValue,
      };
    }
    if (Array.isArray(custom.proposals)) {
      custom.proposals = custom.proposals.map((p: any) => {
        if (p?.id && custom.bookedProposalId && p.id === custom.bookedProposalId) {
          return { ...p, paymentSchedule: schedule };
        }
        if (String(p?.status || '').toUpperCase().includes('BOOK')) {
          return { ...p, paymentSchedule: schedule };
        }
        return p;
      });
    }

    const updated = await prisma.crmLead.update({
      where: { id: leadId },
      data: { customFields: custom },
      include: {
        assignedTo: { include: { generalInfo: { select: { fullName: true } } } },
        telecaller: { include: { generalInfo: { select: { fullName: true } } } },
      },
    });

    try {
      await whatsappService.triggerEvent('PAYMENT_RECEIVED', updated, {
        scope: lead.scope || 'NB_DEVELOPER',
        paymentAmount: amount,
        agentName: userContext?.name,
      });
    } catch (e) {
      console.warn('[recordPaymentEntry] WhatsApp PAYMENT_RECEIVED skipped:', e);
    }

    return {
      success: true,
      entry,
      paymentSchedule: schedule,
      paymentLedger: ledger,
      chargeBreakdown,
      runningBalance: runningBalanceAfter,
      lead: updated,
    };
  },

  async uploadLeadDoc(leadId: string, docTypeId: string, docName: string, file: { originalname: string; buffer: Buffer; size: number; mimetype: string }, uploadedBy?: string) {
    const lead = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!lead) throw new Error('Lead not found');

    const loan = await ensureLoanApplication(leadId);
    const ext = path.extname(file.originalname) || '.pdf';
    const safeName = `${lead.id}_${docTypeId}_${Date.now()}${ext}`;
    let fileUrl = '';
    try {
      const uploadsDir = path.join(process.cwd(), 'uploads', 'crm', 'client-docs');
      fs.mkdirSync(uploadsDir, { recursive: true });
      fs.writeFileSync(path.join(uploadsDir, safeName), file.buffer);
      fileUrl = `/uploads/crm/client-docs/${safeName}`;
    } catch (_) {}

    try {
      const cloudUrl = await uploadService.uploadToCloudinary(file, 'crm/client-docs');
      if (cloudUrl) fileUrl = cloudUrl;
    } catch (e) {
      console.warn('[uploadLeadDoc] Cloudinary upload fallback to local storage:', e);
      if (!fileUrl) {
        const uploadsDir = path.join(process.cwd(), 'uploads', 'crm', 'client-docs');
        fs.mkdirSync(uploadsDir, { recursive: true });
        fs.writeFileSync(path.join(uploadsDir, safeName), file.buffer);
        fileUrl = `/uploads/crm/client-docs/${safeName}`;
      }
    }

    const existing = await prisma.crmLoanDocument.findFirst({
      where: { loanApplicationId: loan.id, docTypeId },
    });

    const docData = {
      docTypeId,
      docName: docName || docTypeId.replace(/_/g, ' ').toUpperCase(),
      fileName: file.originalname,
      fileUrl,
      fileSize: file.size,
      uploadedAt: new Date(),
      uploadedBy: uploadedBy || 'SALES_REP',
      status: 'VERIFIED',
      source: 'agent',
    };

    const saved = existing
      ? await prisma.crmLoanDocument.update({ where: { id: existing.id }, data: docData })
      : await prisma.crmLoanDocument.create({
          data: { loanApplicationId: loan.id, ...docData },
        });

    const documents = await prisma.crmLoanDocument.findMany({
      where: { loanApplicationId: loan.id },
      orderBy: { uploadedAt: 'desc' },
    });

    const newDocItem = {
      id: saved.id,
      docTypeId: saved.docTypeId,
      docName: saved.docName,
      fileName: saved.fileName,
      fileUrl: saved.fileUrl,
      fileSize: saved.fileSize ?? undefined,
      uploadedAt: saved.uploadedAt.toISOString(),
      uploadedBy: saved.uploadedBy || 'SALES_REP',
      status: saved.status,
    };

    return {
      success: true,
      document: newDocItem,
      uploadedDocs: documents.map((d) => ({
        id: d.id,
        docTypeId: d.docTypeId,
        docName: d.docName,
        fileName: d.fileName,
        fileUrl: d.fileUrl,
        fileSize: d.fileSize ?? undefined,
        uploadedAt: d.uploadedAt.toISOString(),
        uploadedBy: d.uploadedBy || undefined,
        status: d.status,
      })),
    };
  },

  async downloadLeadDocsZip(leadIdOrToken: string, res: Response, isToken: boolean = false) {
    let lead: any = null;
    let documents: any[] = [];

    if (isToken) {
      const loan = await findLoanByPortalToken(leadIdOrToken);
      if (loan?.lead && !loan.lead.isDeleted) {
        lead = loan.lead;
        documents = loan.documents || [];
      }
    } else {
      lead = await prisma.crmLead.findUnique({ where: { id: leadIdOrToken } });
      if (lead) {
        const loan = await prisma.crmLoanApplication.findUnique({
          where: { leadId: lead.id },
          include: { documents: true },
        });
        documents = loan?.documents || [];
      } else {
        const loan = await findLoanByPortalToken(leadIdOrToken);
        if (loan?.lead && !loan.lead.isDeleted) {
          lead = loan.lead;
          documents = loan.documents || [];
        }
      }
    }

    if (!lead) {
      res.status(404).send('Lead or client application not found');
      return;
    }

    // Legacy fallback: documents still only in customFields
    if (!documents.length) {
      const custom = (lead.customFields as any) || {};
      documents = Array.isArray(custom.documents) ? custom.documents : [];
    }

    if (!documents || documents.length === 0) {
      res.status(400).send('No documents have been uploaded for this client application.');
      return;
    }

    // Normalize Prisma rows to { fileUrl, fileName, docName, docTypeId }
    documents = documents.map((d: any) => ({
      fileUrl: d.fileUrl,
      fileName: d.fileName,
      docName: d.docName,
      docTypeId: d.docTypeId,
    }));

    const archive = initZipArchive({ zlib: { level: 9 } });

    const safeClientName = (lead.name || 'Client')
      .replace(/[^a-zA-Z0-9_\- ]/g, '')
      .trim()
      .replace(/\s+/g, '_');
    const zipFilename = `${safeClientName}_Application_Documents.zip`;

    res.setHeader('Content-Type', 'application/zip');
    res.setHeader('Content-Disposition', `attachment; filename="${zipFilename}"; filename*=UTF-8''${encodeURIComponent(zipFilename)}`);

    archive.on('error', (err: any) => {
      console.error('[DownloadDocsZip Error]:', err);
      if (!res.headersSent) {
        res.status(500).send('Error generating zip archive');
      }
    });

    archive.pipe(res);

    let addedCount = 0;
    for (const doc of documents) {
      if (!doc.fileUrl) continue;

      const ext = path.extname(doc.fileName || doc.fileUrl) || '.pdf';
      const docLabel = (doc.docName || doc.docTypeId || 'Document')
        .replace(/[^a-zA-Z0-9_\- ]/g, '')
        .trim()
        .replace(/\s+/g, '_');
      const originalBase = path.basename(doc.fileName || doc.fileUrl, ext).replace(/[^a-zA-Z0-9_\- ]/g, '_');
      const entryName = `${docLabel}_${originalBase}${ext}`;

      let fileBuffer: Buffer | null = null;

      // 1. Fetch remote HTTP/HTTPS URL (e.g. Cloudinary, MinIO, CDN)
      if (doc.fileUrl.startsWith('http://') || doc.fileUrl.startsWith('https://')) {
        try {
          const fetched = await uploadService.fetchDocumentBytes(doc.fileUrl);
          if (fetched?.buffer && fetched.buffer.length > 0) {
            fileBuffer = fetched.buffer;
          }
        } catch {
          try {
            const resp = await fetch(doc.fileUrl);
            if (resp.ok) {
              const ab = await resp.arrayBuffer();
              if (ab.byteLength > 0) fileBuffer = Buffer.from(ab);
            }
          } catch (_) {}
        }
      } else {
        // 2. Fetch from local filesystem
        const relativePath = doc.fileUrl.startsWith('/') ? doc.fileUrl.slice(1) : doc.fileUrl;
        const candidates = [
          path.join(process.cwd(), relativePath),
          path.join(process.cwd(), 'backend', relativePath),
          path.join(__dirname, '../../../../', relativePath),
          path.join(__dirname, '../../../', relativePath),
          path.join('/app', relativePath),
          path.join('/app/uploads', path.basename(relativePath)),
          path.join(process.cwd(), 'uploads', 'crm', 'client-docs', path.basename(relativePath)),
          path.join(process.cwd(), 'backend', 'uploads', 'crm', 'client-docs', path.basename(relativePath)),
        ];

        for (const cand of candidates) {
          if (fs.existsSync(cand)) {
            try {
              fileBuffer = fs.readFileSync(cand);
              break;
            } catch (_) {}
          }
        }

        // 3. Fallback: fetch from live domain if local container disk missed it
        if (!fileBuffer) {
          const remoteCandidates = [
            `https://crm.nbsince1946.com${doc.fileUrl}`,
            `https://crm.nbsince1946.com/api${doc.fileUrl}`,
          ];
          for (const remoteUrl of remoteCandidates) {
            try {
              const resp = await fetch(remoteUrl);
              if (resp.ok) {
                const ab = await resp.arrayBuffer();
                if (ab.byteLength > 0) {
                  fileBuffer = Buffer.from(ab);
                  break;
                }
              }
            } catch (_) {}
          }
        }
      }

      if (fileBuffer && fileBuffer.length > 0) {
        archive.append(fileBuffer, { name: entryName });
        addedCount++;
      }
    }

    if (addedCount === 0) {
      archive.append(
        'The requested application files could not be located on storage. Please contact the administrator or re-upload the documents.',
        { name: 'README.txt' }
      );
    }

    await archive.finalize();
  },

  async wipeRealEstatePreSalesData() {
    const reLeads = await prisma.crmLead.findMany({
      where: {
        scope: { not: 'NB_FINSERVE' },
      },
      select: { id: true },
    });

    const leadIds = reLeads.map((l) => l.id);
    if (leadIds.length === 0) {
      return { count: 0, message: 'No Real Estate leads found to delete.' };
    }

    await prisma.crmFollowUp.deleteMany({ where: { leadId: { in: leadIds } } }).catch(() => {});
    await prisma.crmCallLog.updateMany({
      where: { leadId: { in: leadIds } },
      data: { leadId: null },
    }).catch(() => {});

    const deleteRes = await prisma.crmLead.deleteMany({
      where: { id: { in: leadIds } },
    });

    return {
      count: deleteRes.count,
      message: `Successfully wiped ${deleteRes.count} Real Estate Pre-Sales leads and associated records.`,
    };
  },

  async getLeadMineData(query: {
    scope?: string;
    search?: string;
    status?: string;
    binStatus?: string;
    campaignId?: string;
    leadSource?: string;
    prospect?: string;
    telecallerId?: number;
    fromDate?: string;
    toDate?: string;
    page?: number;
    limit?: number;
    userRole?: string;
    userPermissions?: Record<string, string[]>;
  }) {
    const scope = query.scope && query.scope !== 'ALL' ? query.scope : undefined;
    const page = Math.max(1, Number(query.page) || 1);
    const limit = Math.min(5000, Math.max(1, Number(query.limit) || 100));
    const skip = (page - 1) * limit;

    const baseWhere: any = {};
    if (scope) {
      baseWhere.scope = scope;
    }

    if (query.binStatus === 'BIN') {
      baseWhere.OR = [
        { isDeleted: true },
        { status: CrmLeadStatus.NOT_INTERESTED },
      ];
    } else if (query.binStatus === 'ACTIVE') {
      baseWhere.isDeleted = false;
      baseWhere.status = { not: CrmLeadStatus.NOT_INTERESTED };
    }

    if (query.campaignId && query.campaignId !== 'ALL') {
      baseWhere.campaignId = query.campaignId;
    }

    if (query.status && query.status !== 'ALL') {
      baseWhere.status = query.status as CrmLeadStatus;
    }

    if (query.leadSource && query.leadSource !== 'ALL') {
      baseWhere.leadSource = query.leadSource;
    }

    if (query.prospect && query.prospect !== 'ALL') {
      const prospect = query.prospect.toUpperCase();
      if (prospect === 'UNSET') {
        baseWhere.AND = [
          ...(Array.isArray(baseWhere.AND) ? baseWhere.AND : []),
          {
            OR: [
              { prospect: null },
              { prospect: '' },
              { prospect: { notIn: ['HOT', 'WARM', 'COLD'] } },
            ],
          },
        ];
      } else {
        baseWhere.prospect = prospect;
      }
    }

    if (query.telecallerId) {
      baseWhere.telecallerId = Number(query.telecallerId);
    }

    if (query.fromDate || query.toDate) {
      baseWhere.createdAt = {};
      if (query.fromDate) baseWhere.createdAt.gte = new Date(query.fromDate);
      if (query.toDate) {
        const toD = new Date(query.toDate);
        toD.setHours(23, 59, 59, 999);
        baseWhere.createdAt.lte = toD;
      }
    }

    if (query.search && query.search.trim().length > 0) {
      const term = query.search.trim();
      const searchConditions: any[] = [
        { name: { contains: term, mode: 'insensitive' } },
        { phone: { contains: term, mode: 'insensitive' } },
        { campaign: { name: { contains: term, mode: 'insensitive' } } },
      ];
      if (baseWhere.OR) {
        baseWhere.AND = [
          ...(Array.isArray(baseWhere.AND) ? baseWhere.AND : []),
          { OR: baseWhere.OR },
          { OR: searchConditions },
        ];
        delete baseWhere.OR;
      } else if (Array.isArray(baseWhere.AND) && baseWhere.AND.length > 0) {
        baseWhere.AND = [
          ...baseWhere.AND,
          { OR: searchConditions },
        ];
      } else {
        baseWhere.OR = searchConditions;
      }
    }

    const statsWhere: any = scope ? { scope } : {};

    const [
      items,
      totalFiltered,
      totalAll,
      totalActive,
      totalBin,
      totalBooked,
      statusGroups,
      sourceGroups,
      campaignGroups,
      telecallerGroups,
    ] = await Promise.all([
      prisma.crmLead.findMany({
        where: baseWhere,
        include: {
          campaign: {
            select: {
              id: true,
              name: true,
              project: { select: { id: true, name: true } },
            },
          },
          assignedTo: {
            select: {
              id: true,
              generalInfo: { select: { fullName: true } },
            },
          },
          telecaller: {
            select: {
              id: true,
              generalInfo: { select: { fullName: true } },
            },
          },
          followUps: {
            where: { status: 'PENDING' },
            orderBy: { scheduledDate: 'asc' },
            take: 1,
          },
        },
        orderBy: { createdAt: 'desc' },
        skip,
        take: limit,
      }),
      prisma.crmLead.count({ where: baseWhere }),
      prisma.crmLead.count({ where: statsWhere }),
      prisma.crmLead.count({
        where: {
          ...statsWhere,
          isDeleted: false,
          status: { not: CrmLeadStatus.NOT_INTERESTED },
        },
      }),
      prisma.crmLead.count({
        where: {
          ...statsWhere,
          OR: [
            { isDeleted: true },
            { status: CrmLeadStatus.NOT_INTERESTED },
          ],
        },
      }),
      prisma.crmLead.count({
        where: {
          ...statsWhere,
          status: CrmLeadStatus.BOOKING_CONFIRMED,
        },
      }),
      prisma.crmLead.groupBy({
        by: ['status'],
        where: statsWhere,
        _count: { _all: true },
      }),
      prisma.crmLead.groupBy({
        by: ['leadSource'],
        where: statsWhere,
        _count: { _all: true },
      }),
      prisma.crmLead.groupBy({
        by: ['campaignId'],
        where: statsWhere,
        _count: { _all: true },
      }),
      prisma.crmLead.groupBy({
        by: ['telecallerId'],
        where: statsWhere,
        _count: { _all: true },
      }),
    ]);

    const byStatus: Record<string, number> = {};
    for (const g of statusGroups) {
      if (g.status) byStatus[g.status] = g._count._all;
    }

    const bySource: Record<string, number> = {};
    for (const g of sourceGroups) {
      const src = g.leadSource || 'UNKNOWN';
      bySource[src] = g._count._all;
    }

    const topCampaignIds = campaignGroups
      .filter((c) => c.campaignId)
      .sort((a, b) => b._count._all - a._count._all)
      .slice(0, 10)
      .map((c) => c.campaignId as string);

    const campaigns = topCampaignIds.length > 0
      ? await prisma.crmCampaign.findMany({
          where: { id: { in: topCampaignIds } },
          select: { id: true, name: true },
        })
      : [];
    const campaignMap = new Map(campaigns.map((c) => [c.id, c.name]));

    const byCampaign = campaignGroups
      .filter((c) => c.campaignId)
      .map((c) => ({
        id: c.campaignId as string,
        name: campaignMap.get(c.campaignId as string) || 'Unknown Campaign',
        count: c._count._all,
      }))
      .sort((a, b) => b.count - a.count);

    const topTelecallerIds = telecallerGroups
      .filter((t) => t.telecallerId)
      .sort((a, b) => b._count._all - a._count._all)
      .slice(0, 10)
      .map((t) => t.telecallerId as number);

    const telecallers = topTelecallerIds.length > 0
      ? await prisma.employee.findMany({
          where: { id: { in: topTelecallerIds } },
          select: {
            id: true,
            generalInfo: { select: { fullName: true } },
          },
        })
      : [];
    const telecallerMap = new Map(
      telecallers.map((t) => [t.id, t.generalInfo?.fullName || `Telecaller #${t.id}`])
    );

    const byTelecaller = telecallerGroups
      .filter((t) => t.telecallerId)
      .map((t) => ({
        id: t.telecallerId as number,
        name: telecallerMap.get(t.telecallerId as number) || `Telecaller #${t.telecallerId}`,
        count: t._count._all,
      }))
      .sort((a, b) => b.count - a.count);

    const maskPhones = await this.shouldMaskPhones({
      role: query.userRole,
      permissions: query.userPermissions,
      scope: scope || 'NB_DEVELOPER',
    });
    const visibleItems = maskPhones ? items.map((item) => maskLeadPhones(item as any)) : items;

    return {
      summary: {
        totalLeads: totalAll,
        activeLeads: totalActive,
        binLeads: totalBin,
        bookedLeads: totalBooked,
        byStatus,
        bySource,
        byCampaign,
        byTelecaller,
      },
      items: visibleItems,
      total: totalFiltered,
      page,
      limit,
    };
  },

  async getLeadById(
    leadId: string,
    viewer?: {
      role?: string | null;
      companyAdminGranted?: boolean;
      permissions?: Record<string, string[]> | null;
      employeeId?: number | null;
      userId?: string | null;
      email?: string | null;
      employeeCode?: string | null;
    },
  ) {
    const lead = await prisma.crmLead.findUnique({
      where: { id: leadId },
      include: {
        campaign: {
          select: {
            id: true,
            name: true,
            project: { select: { id: true, name: true } },
          },
        },
        assignedTo: {
          select: {
            id: true,
            generalInfo: { select: { fullName: true, employeeCode: true } },
          },
        },
        telecaller: {
          select: {
            id: true,
            generalInfo: { select: { fullName: true, employeeCode: true } },
          },
        },
        followUps: {
          orderBy: { scheduledDate: 'desc' },
          take: 100,
        },
        callLogs: {
          orderBy: { createdAt: 'desc' },
          take: 100,
        },
      },
    });
    if (!lead) throw new Error('Lead not found');
    if (viewer) {
      const rbacSeeAll = canSeeAllCrmLeads({
        role: viewer.role,
        companyAdminGranted: viewer.companyAdminGranted === true,
        permissions: viewer.permissions,
        employeeId: viewer.employeeId ?? null,
      });
      const isHubPartnerAdmin = rbacSeeAll
        ? false
        : await userIsHubPartnerAdmin({
            userId: viewer.userId,
            employeeId: viewer.employeeId ?? null,
            email: viewer.email,
            employeeCode: viewer.employeeCode,
            role: viewer.role,
            companyAdminGranted: viewer.companyAdminGranted === true,
          });
      if (!rbacSeeAll && !isHubPartnerAdmin && !leadAllocatedToViewer(lead, viewer.employeeId ?? null, viewer.userId)) {
        let allowCpViewer = false;
        if (isCpLeadRecord(lead) && viewer.employeeId) {
          try {
            const settings = await this.getSettings(lead.scope || 'NB_DEVELOPER');
            const cpViewerId = parseInt(String(settings.cp_leads_viewer_employee_id || ''), 10);
            allowCpViewer = Number.isFinite(cpViewerId) && cpViewerId === viewer.employeeId;
          } catch (_) {}
        }
        if (!allowCpViewer) throw new Error('Lead not found');
      }
    }
    if (viewer) {
      const maskPhones = await this.shouldMaskPhones({
        role: viewer.role,
        permissions: viewer.permissions,
        scope: lead.scope || 'NB_DEVELOPER',
      });
      if (maskPhones) return maskLeadPhones(lead as any);
    }
    return lead;
  },

  isCrmAdminUser(userContext?: { role?: string; companyAdminGranted?: boolean }) {
    if (userContext?.companyAdminGranted === true) return true;
    const role = String(userContext?.role ?? '').toUpperCase();
    return (
      isAdminRole(role) ||
      isItAdminRole(role) ||
      ['ADMIN', 'SUPER_ADMIN', 'SUPERADMIN', 'SYSTEM_ADMIN', 'ITADMIN'].includes(role)
    );
  },

  normalizeProspect(value: unknown): 'COLD' | 'WARM' | 'HOT' | null {
    const raw = String(value ?? '').trim().toUpperCase();
    if (raw === 'COLD' || raw === 'WARM' || raw === 'HOT') return raw;
    return null;
  },

  async recordProspectHistory(
    leadId: string,
    prospect: string,
    previousProspect: string | null | undefined,
    leadStatus: string | null | undefined,
    source: string,
    userContext?: { userId?: string; employeeId?: number; role?: string },
  ) {
    let changedByName: string | null = userContext?.role || null;
    if (userContext?.userId) {
      const user = await prisma.user.findUnique({
        where: { id: userContext.userId },
        include: { employee: { include: { generalInfo: true } } },
      });
      changedByName = user?.employee?.generalInfo?.fullName || user?.username || changedByName;
    }
    await prisma.crmLeadProspectHistory.create({
      data: {
        leadId,
        prospect,
        previousProspect: previousProspect || null,
        leadStatus: leadStatus || null,
        source,
        changedById: userContext?.userId || null,
        changedByName,
      },
    });
  },

  async updateLeadProspect(
    leadId: string,
    prospectRaw: unknown,
    userContext?: { userId?: string; employeeId?: number; role?: string },
    source = 'CALL',
  ) {
    const prospect = this.normalizeProspect(prospectRaw);
    if (!prospect) throw new Error('Prospect must be Cold, Warm, or Hot.');
    const existing = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!existing) throw new Error('Lead not found');
    const updated = await prisma.crmLead.update({
      where: { id: leadId },
      data: { prospect },
    });
    await this.recordProspectHistory(leadId, prospect, existing.prospect, existing.status, source, userContext);
    return updated;
  },

  async getLeadProspectHistory(leadId: string) {
    return prisma.crmLeadProspectHistory.findMany({
      where: { leadId },
      orderBy: { createdAt: 'desc' },
      take: 50,
    });
  },
};

