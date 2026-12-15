import { env } from '../../config/env';
import { prisma } from '../../config/prisma';
import {
  HubPartner,
  HubTrashRecord,
  HubApiResponse,
  CreateHubPartnerDto,
  UpdateHubPartnerDto,
} from './hub.types';

function last10Digits(raw?: string | null): string {
  const digits = String(raw || '').replace(/\D/g, '');
  return digits.length > 10 ? digits.slice(-10) : digits;
}

function asStringList(raw: unknown): string[] {
  if (raw == null) return [];
  if (Array.isArray(raw)) {
    return raw.map((e) => String(e).trim()).filter(Boolean);
  }
  if (typeof raw === 'string') {
    return raw
      .split(/[,;|]/)
      .map((e) => e.trim())
      .filter(Boolean);
  }
  return [];
}

export class HubApiService {
  private readonly baseUrl: string;
  private readonly timeoutMs: number;

  constructor(baseUrl?: string, timeoutMs = 10000) {
    const raw =
      baseUrl ||
      env.NB_HUB_API_URL ||
      process.env.NB_HUB_API_URL ||
      'https://crm.nbsince1946.com/hub-api/api';
    this.baseUrl = raw.trim().replace(/\/+$/, '');
    this.timeoutMs = timeoutMs;
  }

  getBaseUrl(): string {
    return this.baseUrl;
  }

  private async request<T>(endpoint: string, options: RequestInit = {}): Promise<HubApiResponse<T>> {
    const url = `${this.baseUrl}${endpoint.startsWith('/') ? '' : '/'}${endpoint}`;
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), this.timeoutMs);

    try {
      const response = await fetch(url, {
        ...options,
        signal: controller.signal,
        headers: {
          'Content-Type': 'application/json',
          Accept: 'application/json',
          ...(options.headers || {}),
        },
      });

      const body = await response.json().catch(() => null);

      if (!response.ok) {
        const errorMsg =
          body?.message || body?.error || `Hub API responded with HTTP status ${response.status}`;
        throw new Error(errorMsg);
      }

      return body as HubApiResponse<T>;
    } catch (err: any) {
      if (err.name === 'AbortError') {
        throw new Error(`NB Hub API timed out after ${this.timeoutMs / 1000}s on ${endpoint}`);
      }
      console.error(`[HubApiService Error] Failed on ${endpoint}:`, err.message || err);
      throw err;
    } finally {
      clearTimeout(timeout);
    }
  }

  /**
   * Lightweight connectivity check against Hub onboarding list.
   */
  async healthCheck(): Promise<{ ok: boolean; baseUrl: string; count?: number; message?: string }> {
    try {
      const partners = await this.getAllPartners();
      return { ok: true, baseUrl: this.baseUrl, count: partners.length };
    } catch (err: any) {
      return {
        ok: false,
        baseUrl: this.baseUrl,
        message: err?.message || 'Hub API unreachable',
      };
    }
  }

  /**
   * Fetch all active NB Hub onboarding partners.
   */
  async getAllPartners(): Promise<HubPartner[]> {
    const res = await this.request<HubPartner[]>('/admin/onboarding', {
      method: 'GET',
    });
    return (res.data || []).map((p) => this.normalizePartnerResponse(p));
  }

  /**
   * Fetch a specific partner/user profile by username or email.
   */
  async getPartnerByEmailOrUsername(identifier: string): Promise<HubPartner | null> {
    if (!identifier) return null;
    const res = await this.request<HubPartner>(
      `/user/profile?identifier=${encodeURIComponent(identifier)}`,
      {
        method: 'GET',
      },
    );
    const raw = res.user || res.data || null;
    return raw ? this.normalizePartnerResponse(raw) : null;
  }

  /** Map Hub response into a consistent snake_case + dual-alias shape for CRM clients. */
  private normalizePartnerResponse(raw: any): HubPartner {
    const p = raw && typeof raw === 'object' ? raw : {};
    const nature = asStringList(p.nature_of_business ?? p.natureOfBusiness);
    const areas = asStringList(p.areas_of_practice ?? p.areasOfPractice);
    return {
      ...p,
      id: String(p.id ?? ''),
      role: String(p.role ?? 'CP').toUpperCase(),
      email: String(p.email ?? ''),
      username: String(p.username ?? ''),
      phone: p.phone != null ? String(p.phone) : undefined,
      company_or_firm_name:
        p.company_or_firm_name ?? p.companyOrFirmName ?? p.firmName ?? p.companyName ?? undefined,
      contact_person_name:
        p.contact_person_name ?? p.contactPersonName ?? p.name ?? p.fullName ?? undefined,
      company_logo: p.company_logo ?? p.companyLogo ?? undefined,
      professional_stream: p.professional_stream ?? p.professionalStream ?? undefined,
      constitution: p.constitution ?? undefined,
      icai_membership_no: p.icai_membership_no ?? p.icaiMembershipNo ?? undefined,
      cop_no: p.cop_no ?? p.copNo ?? undefined,
      pan: p.pan ?? undefined,
      gstin: p.gstin ?? undefined,
      rera_no: p.rera_no ?? p.reraNo ?? undefined,
      date_of_incorporation: p.date_of_incorporation ?? p.dateOfIncorporation ?? undefined,
      address: p.address ?? undefined,
      city: p.city ?? undefined,
      pincode: p.pincode ?? undefined,
      website: p.website ?? undefined,
      nature_of_business: nature,
      areas_of_practice: areas,
      declaration_accepted:
        p.declaration_accepted === true ||
        p.declarationAccepted === true ||
        p.declaration_accepted === 1,
      status: String(p.status ?? 'ACTIVE').toUpperCase(),
      permission_level: String(p.permission_level ?? p.permissionLevel ?? 'READ_ONLY'),
      assigned_to_employee_id:
        p.assigned_to_employee_id ?? p.assignedToEmployeeId ?? null,
      assigned_to_name:
        p.assigned_to_name ?? p.assignedToName ?? null,
      onboarded_by_employee_id:
        p.onboarded_by_employee_id ?? p.onboardedByEmployeeId ?? null,
      onboarded_by_name:
        p.onboarded_by_name ?? p.onboardedByName ?? null,
      is_new_cp: p.is_new_cp === true || p.isNewCp === true,
      created_at: String(p.created_at ?? p.createdAt ?? ''),
      updated_at: String(p.updated_at ?? p.updatedAt ?? ''),
    };
  }

  private normalizePartnerPayload(payload: any) {
    const p = { ...(payload || {}) };
    const firm = p.companyOrFirmName || p.company_or_firm_name || p.firmName || '';
    const contact = p.contactPersonName || p.contact_person_name || p.name || '';
    const email = (p.email || '').toString().trim().toLowerCase();
    const username = (p.username || '').toString().trim();
    const password = (p.password || '').toString();
    const logo = (p.company_logo || p.companyLogo || '').toString().trim();
    const nature = asStringList(p.nature_of_business ?? p.natureOfBusiness);
    const areas = asStringList(p.areas_of_practice ?? p.areasOfPractice);
    const doi = (p.date_of_incorporation || p.dateOfIncorporation || '').toString().trim();
    const permission = (p.permissionLevel || p.permission_level || 'READ_ONLY').toString();

    const out: Record<string, any> = {
      ...p,
      email,
      username,
      companyOrFirmName: firm,
      company_or_firm_name: firm,
      contactPersonName: contact,
      contact_person_name: contact,
      name: contact || firm,
      role: (p.role || 'CP').toString().toUpperCase(),
      status: (p.status || 'ACTIVE').toString().toUpperCase(),
      permissionLevel: permission,
      permission_level: permission,
      declarationAccepted: p.declarationAccepted !== false && p.declaration_accepted !== false,
      declaration_accepted: p.declarationAccepted !== false && p.declaration_accepted !== false,
      professional_stream: p.professional_stream || p.professionalStream || '',
      professionalStream: p.professional_stream || p.professionalStream || '',
      constitution: p.constitution || '',
      icai_membership_no: p.icai_membership_no || p.icaiMembershipNo || '',
      icaiMembershipNo: p.icai_membership_no || p.icaiMembershipNo || '',
      cop_no: p.cop_no || p.copNo || '',
      copNo: p.cop_no || p.copNo || '',
      pan: (p.pan || '').toString().toUpperCase(),
      gstin: (p.gstin || '').toString().toUpperCase(),
      rera_no: p.rera_no || p.reraNo || '',
      reraNo: p.rera_no || p.reraNo || '',
      date_of_incorporation: doi,
      dateOfIncorporation: doi,
      address: p.address || '',
      city: p.city || '',
      pincode: p.pincode || '',
      website: p.website || '',
      phone: p.phone || '',
      nature_of_business: nature,
      natureOfBusiness: nature,
      areas_of_practice: areas,
      areasOfPractice: areas,
    };

    if (logo) {
      out.company_logo = logo;
      out.companyLogo = logo;
    }

    // Password is write-only; omit when blank so edits do not clear Hub credentials.
    if (password.trim()) {
      out.password = password.trim();
    } else {
      delete out.password;
    }

    return out;
  }

  /**
   * Create a new partner / onboarding record in NB Hub.
   */
  async createPartner(payload: Partial<HubPartner> | CreateHubPartnerDto): Promise<HubPartner> {
    const normalized = this.normalizePartnerPayload(payload);
    const res = await this.request<HubPartner>('/admin/onboarding', {
      method: 'POST',
      body: JSON.stringify(normalized),
    });
    if (!res.data && res.user) return this.normalizePartnerResponse(res.user);
    if (!res.data) throw new Error(res.message || 'Failed to create partner in NB Hub');
    return this.normalizePartnerResponse(res.data);
  }

  /**
   * Update an existing partner in NB Hub.
   */
  async updatePartner(id: string, payload: Partial<HubPartner> | UpdateHubPartnerDto): Promise<HubPartner> {
    const normalized = this.normalizePartnerPayload(payload);
    const res = await this.request<HubPartner>(`/admin/onboarding/${encodeURIComponent(id)}`, {
      method: 'PUT',
      body: JSON.stringify(normalized),
    });
    if (!res.data && res.user) return this.normalizePartnerResponse(res.user);
    if (!res.data) throw new Error(res.message || 'Failed to update partner in NB Hub');
    return this.normalizePartnerResponse(res.data);
  }

  /**
   * Move a partner record to trash in NB Hub.
   */
  async deletePartner(id: string): Promise<boolean> {
    const res = await this.request<{ success: boolean; message?: string }>(
      `/admin/onboarding/${encodeURIComponent(id)}`,
      {
        method: 'DELETE',
      },
    );
    return res.success === true;
  }

  /**
   * Fetch all trash / archived records from NB Hub.
   */
  async getTrashRecords(): Promise<HubTrashRecord[]> {
    const res = await this.request<HubTrashRecord[]>('/admin/trash', {
      method: 'GET',
    });
    return res.data || [];
  }

  /**
   * Best-effort sync of CRM-selected Hub admins.
   * Returns null if Hub does not expose the endpoint yet (404).
   */
  async syncCrmAdmins(
    admins: Array<{
      id?: string;
      employeeCode: string;
      employee_code?: string;
      email: string;
      fullName?: string | null;
      username?: string | null;
      userId?: string | null;
      profiles?: string[] | null;
    }>,
  ): Promise<{ ok: boolean; skipped?: boolean; message?: string } | null> {
    const candidates = ['/admin/crm-admins', '/admin/admins', '/crm/admins'];
    const employeeCodes = admins.map((a) => a.employeeCode);
    let lastErr: Error | null = null;
    for (const endpoint of candidates) {
      try {
        await this.request(endpoint, {
          method: 'PUT',
          body: JSON.stringify({
            // Identity for Hub = employee_code (preserve leading zeros)
            admins: admins.map((a) => ({
              ...a,
              id: a.employeeCode,
              employeeCode: a.employeeCode,
              employee_code: a.employeeCode,
              profiles: Array.isArray(a.profiles) && a.profiles.length
                ? a.profiles
                : ['CP', 'CA', 'DSA', 'MEMBER'],
            })),
            employeeCodes,
            employee_codes: employeeCodes,
            emails: admins.map((a) => a.email),
            source: 'NB_CRM',
            idField: 'employeeCode',
          }),
        });
        return { ok: true };
      } catch (err: any) {
        const msg = String(err?.message || '');
        if (/404|not found|cannot\s+put/i.test(msg)) {
          lastErr = err;
          continue;
        }
        throw err;
      }
    }
    return {
      ok: false,
      skipped: true,
      message: lastErr?.message || 'Hub admin sync endpoint not available',
    };
  }

  /**
   * Enrich NB Hub partner list with HRMS assignment & New CP metadata.
   * Partners without an assigned/onboarded staff member (self-onboarded) are marked `is_new_cp: true`.
   */
  async enrichPartnersWithAssignments(partners: HubPartner[]): Promise<HubPartner[]> {
    let rows: any[] = [];
    try {
      rows = await (prisma as any).hubPartnerAssignment.findMany();
    } catch {
      rows = [];
    }

    const byHubId = new Map<string, any>();
    const byEmail = new Map<string, any>();
    const byPhone = new Map<string, any>();
    for (const r of rows) {
      if (r.hubPartnerId) byHubId.set(String(r.hubPartnerId), r);
      if (r.email) byEmail.set(String(r.email).trim().toLowerCase(), r);
      const p10 = last10Digits(r.phone);
      if (p10.length >= 10) byPhone.set(p10, r);
    }

    return partners.map((p) => {
      const emailKey = (p.email || '').trim().toLowerCase();
      const phoneKey = last10Digits(p.phone);
      const meta =
        (p.id ? byHubId.get(p.id) : null) ||
        (emailKey ? byEmail.get(emailKey) : null) ||
        (phoneKey.length >= 10 ? byPhone.get(phoneKey) : null);

      const assignedId =
        meta?.assignedToEmployeeId ?? p.assigned_to_employee_id ?? null;
      const assignedName =
        meta?.assignedToName ?? p.assigned_to_name ?? null;
      const onboardedId =
        meta?.onboardedByEmployeeId ?? p.onboarded_by_employee_id ?? null;
      const onboardedName =
        meta?.onboardedByName ?? p.onboarded_by_name ?? null;

      // Self-onboarded CP (no internal staff assigned or onboarded) => marked as New CP
      const isSelfOnboarded = assignedId == null && onboardedId == null;
      const isNewCp = meta ? Boolean(meta.isNewCp || isSelfOnboarded) : isSelfOnboarded;
      const rawRate = meta?.commissionRate ?? (p as any).commission_rate ?? (p as any).commissionRate ?? null;
      const commissionRate = rawRate != null && Number.isFinite(Number(rawRate)) ? Number(rawRate) : null;
      const commissionNotes = meta?.commissionNotes ?? (p as any).commission_notes ?? (p as any).commissionNotes ?? null;

      return {
        ...p,
        assigned_to_employee_id: assignedId,
        assigned_to_name: assignedName,
        assignedToEmployeeId: assignedId,
        assignedToName: assignedName,
        onboarded_by_employee_id: onboardedId,
        onboarded_by_name: onboardedName,
        onboardedByEmployeeId: onboardedId,
        onboardedByName: onboardedName,
        is_new_cp: isNewCp,
        isNewCp,
        commission_rate: commissionRate,
        commissionRate,
        commission_notes: commissionNotes,
        commissionNotes,
      };
    });
  }

  async upsertPartnerAssignment(input: {
    hubPartnerId?: string | null;
    email?: string | null;
    phone?: string | null;
    companyOrFirmName?: string | null;
    contactPersonName?: string | null;
    assignedToEmployeeId?: number | null;
    assignedToName?: string | null;
    onboardedByEmployeeId?: number | null;
    onboardedByName?: string | null;
    isNewCp?: boolean;
    commissionRate?: number | null;
    commissionNotes?: string | null;
  }) {
    const cleanPhone = last10Digits(input.phone);
    const cleanEmail = input.email?.trim().toLowerCase() || null;
    const hubId = input.hubPartnerId?.trim() || null;

    let existing: any = null;
    if (hubId) {
      existing = await (prisma as any).hubPartnerAssignment.findUnique({
        where: { hubPartnerId: hubId },
      });
    }
    if (!existing && (cleanEmail || cleanPhone.length >= 10)) {
      const orConds: any[] = [];
      if (cleanEmail) orConds.push({ email: { equals: cleanEmail, mode: 'insensitive' } });
      if (cleanPhone.length >= 10) orConds.push({ phone: { contains: cleanPhone } });
      if (orConds.length > 0) {
        existing = await (prisma as any).hubPartnerAssignment.findFirst({
          where: { OR: orConds },
        });
      }
    }

    const data: Record<string, any> = {};
    if (hubId) data.hubPartnerId = hubId;
    if (cleanEmail) data.email = cleanEmail;
    if (cleanPhone) data.phone = cleanPhone;
    if (input.companyOrFirmName !== undefined) data.companyOrFirmName = input.companyOrFirmName;
    if (input.contactPersonName !== undefined) data.contactPersonName = input.contactPersonName;
    if (input.assignedToEmployeeId !== undefined) data.assignedToEmployeeId = input.assignedToEmployeeId;
    if (input.assignedToName !== undefined) data.assignedToName = input.assignedToName;
    if (input.onboardedByEmployeeId !== undefined) data.onboardedByEmployeeId = input.onboardedByEmployeeId;
    if (input.onboardedByName !== undefined) data.onboardedByName = input.onboardedByName;
    if (input.isNewCp !== undefined) data.isNewCp = input.isNewCp;
    if (input.commissionRate !== undefined) {
      data.commissionRate =
        input.commissionRate != null && Number.isFinite(Number(input.commissionRate))
          ? Number(input.commissionRate)
          : null;
    }
    if (input.commissionNotes !== undefined) {
      data.commissionNotes = input.commissionNotes?.trim() || null;
    }

    if (existing) {
      return (prisma as any).hubPartnerAssignment.update({
        where: { id: existing.id },
        data,
      });
    }

    return (prisma as any).hubPartnerAssignment.create({ data });
  }

  /**
   * List enriched Channel Partners for Visitor Desk dropdown & lookup.
   * Falls back to local HubPartnerAssignment table if external Hub API is unreachable.
   */
  async listChannelPartners(): Promise<HubPartner[]> {
    try {
      const all = await this.getAllPartners();
      const enriched = await this.enrichPartnersWithAssignments(all);
      return enriched.filter((p) => (p.status || 'ACTIVE').toUpperCase() === 'ACTIVE');
    } catch {
      const rows = await (prisma as any).hubPartnerAssignment.findMany({
        orderBy: { updatedAt: 'desc' },
      });
      return rows.map((r: any) =>
        this.normalizePartnerResponse({
          id: r.hubPartnerId || r.id,
          role: 'CP',
          email: r.email || '',
          username: r.email || r.phone || r.id,
          phone: r.phone,
          company_or_firm_name: r.companyOrFirmName,
          contact_person_name: r.contactPersonName,
          assigned_to_employee_id: r.assignedToEmployeeId,
          assigned_to_name: r.assignedToName,
          onboarded_by_employee_id: r.onboardedByEmployeeId,
          onboarded_by_name: r.onboardedByName,
          is_new_cp: r.isNewCp,
          status: 'ACTIVE',
        }),
      );
    }
  }

  /**
   * Find an existing Channel Partner by 10-digit phone number.
   */
  async lookupChannelPartnerByPhone(phone: string): Promise<HubPartner | null> {
    const p10 = last10Digits(phone);
    if (p10.length < 10) return null;
    const partners = await this.listChannelPartners();
    return partners.find((p) => last10Digits(p.phone) === p10) ?? null;
  }

  /**
   * Build full NB Hub hierarchy: CP -> CP Clients (CrmLead) -> Status, Follow-ups, Visits, Updates & Transfer History.
   * When `identifier` or `partnerId` is provided, scopes strictly to that CP's own data.
   */
  async getPartnersHierarchy(options?: {
    partnerId?: string;
    identifier?: string;
    search?: string;
    scope?: string;
  }) {
    let partners = await this.listChannelPartners();

    if (options?.partnerId) {
      const pid = options.partnerId.trim();
      partners = partners.filter((p) => p.id === pid);
    } else if (options?.identifier) {
      const ident = options.identifier.trim().toLowerCase();
      const ident10 = last10Digits(ident);
      partners = partners.filter((p) => {
        const emailMatch = (p.email || '').trim().toLowerCase() === ident;
        const userMatch = (p.username || '').trim().toLowerCase() === ident;
        const phoneMatch = ident10.length >= 10 && last10Digits(p.phone) === ident10;
        const idMatch = p.id.toLowerCase() === ident;
        return emailMatch || userMatch || phoneMatch || idMatch;
      });
    }

    if (options?.search && options.search.trim()) {
      const q = options.search.trim().toLowerCase();
      partners = partners.filter((p) => {
        return (
          (p.company_or_firm_name || '').toLowerCase().includes(q) ||
          (p.contact_person_name || '').toLowerCase().includes(q) ||
          (p.email || '').toLowerCase().includes(q) ||
          (p.phone || '').toLowerCase().includes(q) ||
          (p.assigned_to_name || '').toLowerCase().includes(q)
        );
      });
    }

    const leadWhere: any = {
      isDeleted: false,
      OR: [
        { hubPartnerId: { not: null } },
        { channelPartnerName: { not: null } },
        { leadSource: { contains: 'channel', mode: 'insensitive' } },
        { cpTransfers: { some: {} } },
      ],
    };
    if (options?.scope) {
      leadWhere.scope = options.scope;
    }

    const [leads, cpVisits] = await Promise.all([
      prisma.crmLead.findMany({
        where: leadWhere,
        include: {
          assignedTo: { include: { generalInfo: { select: { fullName: true, designation: true } } } },
          telecaller: { include: { generalInfo: { select: { fullName: true, designation: true } } } },
          campaign: { select: { name: true, project: { select: { name: true } } } },
          followUps: {
            include: {
              assignedTo: { include: { generalInfo: { select: { fullName: true } } } },
            },
            orderBy: [{ scheduledDate: 'desc' }, { createdAt: 'desc' }],
          },
          cpTransfers: {
            orderBy: { transferredAt: 'desc' },
          },
          loanApplication: {
            select: {
              loanType: true,
              loanStage: true,
              isDisbursed: true,
              disbursedAmount: true,
            },
          },
        },
        orderBy: { updatedAt: 'desc' },
      }),
      (prisma as any).visitorLog.findMany({
        where: { visitorType: 'CHANNEL_PARTNER' },
        select: { id: true, hubPartnerId: true, phoneNumber: true, checkInTime: true, status: true },
        orderBy: { checkInTime: 'desc' },
      }).catch(() => []),
    ]);

    const normText = (v?: string | null) =>
      String(v || '').trim().toLowerCase().replace(/\s+/g, ' ');

    const matchesPartnerNameOrPhone = (p: HubPartner, name?: string | null, phone?: string | null) => {
      const p10 = last10Digits(p.phone);
      const l10 = last10Digits(phone);
      if (p10.length >= 10 && l10.length >= 10 && p10 === l10) return true;
      const n = normText(name);
      if (!n) return false;
      const firm = normText(p.company_or_firm_name);
      const contact = normText(p.contact_person_name);
      const uname = normText(p.username);
      return (
        (firm.length > 0 && n === firm) ||
        (contact.length > 0 && n === contact) ||
        (uname.length > 0 && n === uname)
      );
    };

    const serializeLead = (lead: any, relationType: 'CURRENT' | 'TRANSFERRED_OUT') => {
      const cf = (lead.customFields as Record<string, any>) || {};
      const events = Array.isArray(cf.events) ? cf.events.slice(-15).reverse() : [];
      const siteVisits = Array.isArray(cf.siteVisits) ? cf.siteVisits : [];
      const visitCount =
        typeof cf.siteVisitCount === 'number'
          ? cf.siteVisitCount
          : siteVisits.length > 0
            ? siteVisits.length
            : lead.visitedAt
              ? 1
              : 0;

      return {
        id: lead.id,
        name: lead.name || 'Unnamed Client',
        phone: lead.phone,
        scope: lead.scope,
        status: lead.status,
        leadSource: lead.leadSource,
        projectName: lead.campaign?.project?.name || null,
        campaignName: lead.campaign?.name || null,
        channelPartnerName: lead.channelPartnerName,
        hubPartnerId: lead.hubPartnerId,
        relationType,
        assignedToName: lead.assignedTo?.generalInfo?.fullName || null,
        currentlyHandledById: cf.currentlyHandledById ?? null,
        currentlyHandledByName: cf.currentlyHandledByName || null,
        partnerRole: cf.partnerRole || lead.referenceType || null,
        telecallerName: lead.telecaller?.generalInfo?.fullName || null,
        siteVisitCount: visitCount,
        visitedAt: lead.visitedAt ? new Date(lead.visitedAt).toISOString() : null,
        scheduledVisitAt: lead.scheduledVisitAt ? new Date(lead.scheduledVisitAt).toISOString() : null,
        lastCallAt: lead.lastCallAt ? new Date(lead.lastCallAt).toISOString() : null,
        createdAt: new Date(lead.createdAt).toISOString(),
        updatedAt: new Date(lead.updatedAt).toISOString(),
        loanType: lead.loanApplication?.loanType || null,
        loanStage: lead.loanApplication?.loanStage || null,
        isDisbursed: lead.loanApplication?.isDisbursed === true,
        disbursedAmount: lead.loanApplication?.disbursedAmount || null,
        followUps: (lead.followUps || []).map((f: any) => ({
          id: f.id,
          scheduledDate: new Date(f.scheduledDate).toISOString(),
          scheduledTime: f.scheduledTime,
          status: f.status,
          remarks: f.remarks,
          assignedToName: f.assignedTo?.generalInfo?.fullName || null,
          createdAt: new Date(f.createdAt).toISOString(),
        })),
        updates: events,
        cpTransferHistory: (lead.cpTransfers || []).map((t: any) => ({
          id: t.id,
          fromCpId: t.fromCpId,
          fromCpName: t.fromCpName,
          toCpId: t.toCpId,
          toCpName: t.toCpName,
          transferredByName: t.transferredByName,
          source: t.source,
          remarks: t.remarks,
          transferredAt: new Date(t.transferredAt).toISOString(),
        })),
        isTransferred:
          (lead.cpTransfers || []).length > 0 ||
          (Array.isArray(cf.cpHistory) && cf.cpHistory.length > 0),
        transferCount: (lead.cpTransfers || []).length,
        lastTransferredAt: lead.cpTransfers?.[0]?.transferredAt
          ? new Date(lead.cpTransfers[0].transferredAt).toISOString()
          : null,
        transferredFromCpName: lead.cpTransfers?.[0]?.fromCpName || null,
        isDuplicate: cf.isDuplicate === true,
        duplicateOfLeadId: cf.duplicateOfLeadId || null,
        duplicateOfLeadName: cf.duplicateOfLeadName || null,
        duplicateReason: cf.duplicateReason || null,
      };
    };

    return partners.map((partner) => {
      const currentClients: any[] = [];
      const transferredOutClients: any[] = [];

      for (const lead of leads) {
        const cf = (lead.customFields as Record<string, any>) || {};
        const isCurrentOwner =
          (lead.hubPartnerId && lead.hubPartnerId === partner.id) ||
          (!lead.hubPartnerId &&
            matchesPartnerNameOrPhone(
              partner,
              lead.channelPartnerName,
              cf.channelPartnerPhone,
            ));

        if (isCurrentOwner) {
          currentClients.push(serializeLead(lead, 'CURRENT'));
        } else {
          const hadPriorOwnership = (lead.cpTransfers || []).some(
            (t: any) =>
              t.fromCpId === partner.id ||
              matchesPartnerNameOrPhone(partner, t.fromCpName, null),
          );
          if (hadPriorOwnership) {
            transferredOutClients.push(serializeLead(lead, 'TRANSFERRED_OUT'));
          }
        }
      }

      const partnerDeskVisits = cpVisits.filter(
        (v: any) =>
          (v.hubPartnerId && v.hubPartnerId === partner.id) ||
          (last10Digits(partner.phone).length >= 10 &&
            last10Digits(v.phoneNumber) === last10Digits(partner.phone)),
      );

      const allClients = [...currentClients, ...transferredOutClients];
      const pendingFollowUps = currentClients.reduce(
        (sum, c) =>
          sum + (c.followUps as any[]).filter((f) => f.status === 'PENDING').length,
        0,
      );
      const siteVisitsDone = currentClients.filter(
        (c) => c.siteVisitCount > 0 || c.status === 'SITE_VISIT_DONE',
      ).length;
      const wonClients = currentClients.filter((c) => c.status === 'WON').length;

      const normalizedPartner = this.normalizePartnerResponse(partner);
      return {
        partner: {
          ...normalizedPartner,
          // CRM hierarchy UI aliases
          firmName: normalizedPartner.company_or_firm_name,
          fullName: normalizedPartner.contact_person_name,
          companyOrFirmName: normalizedPartner.company_or_firm_name,
          contactPersonName: normalizedPartner.contact_person_name,
          assignedToName: normalizedPartner.assigned_to_name,
          isNewCp: normalizedPartner.is_new_cp === true,
        },
        summary: {
          totalClients: allClients.length,
          currentClients: currentClients.length,
          transferredOutClients: transferredOutClients.length,
          transferredOut: transferredOutClients.length,
          siteVisitsDone,
          siteVisits: siteVisitsDone,
          wonClients,
          disbursed: wonClients,
          pendingFollowUps,
          deskVisitsCount: partnerDeskVisits.length,
        },
        clients: allClients,
      };
    });
  }
}

export const hubApiService = new HubApiService();
