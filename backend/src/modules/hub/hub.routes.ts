import { Router, Request, Response, NextFunction } from 'express';
import fs from 'node:fs';
import path from 'node:path';
import multer from 'multer';
import { requirePermission, type PermissionAction } from '../../middleware/rbac';
import { hubController } from './hub.controller';
import { hubApiService } from './hub.service';

export const hubRouter = Router();

function actionFor(method: string): PermissionAction {
  return ['POST', 'PUT', 'PATCH', 'DELETE'].includes(method) ? 'WRITE' : 'READ';
}

function requirePartners(req: Request, res: Response, next: NextFunction) {
  const user = (req as any).user;
  const roleUpper = String(user?.roleName || user?.role || '').toUpperCase();
  const isCpRole = roleUpper === 'CP' || roleUpper === 'PARTNER' || roleUpper.includes('CHANNEL_PARTNER');
  if (isCpRole && req.method === 'GET') {
    return next();
  }
  return requirePermission('CRM_PARTNERS', actionFor(req.method))(req, res, next);
}

hubRouter.use(requirePartners);

// Connectivity probe (must precede /:identifier)
hubRouter.get('/health', hubController.health);

// CP Hierarchy & Self Dashboard (must precede /:identifier)
hubRouter.get('/hierarchy', hubController.getHierarchy);
hubRouter.get('/my-dashboard', hubController.getMyDashboard);

// Trash / archived records (must precede /:identifier)
hubRouter.get('/trash', hubController.getTrash);
hubRouter.get('/trash/records', hubController.getTrash);

// CRM-managed Hub admins (must precede /:identifier)
hubRouter.get('/admins', hubController.getHubAdmins);
hubRouter.put('/admins', hubController.setHubAdmins);

// Configurable New CP display count for NB Hub (must precede /:identifier)
hubRouter.get('/new-cp-limit', hubController.getNewCpLimit);
hubRouter.put('/new-cp-limit', hubController.setNewCpLimit);

// Explicit profile endpoint
hubRouter.get('/profile', hubController.getPartnerByIdentifier);
hubRouter.get('/profile/:identifier', hubController.getPartnerByIdentifier);

// Collection operations
hubRouter.get('/', hubController.getPartners);
hubRouter.post('/', hubController.createPartner);

// Item operations (fetch by email or username, update by ID, delete by ID)
hubRouter.get('/:identifier', hubController.getPartnerByIdentifier);
hubRouter.put('/:id', hubController.updatePartner);
hubRouter.patch('/:id/commission', hubController.updatePartnerCommission);
hubRouter.delete('/:id', hubController.deletePartner);

// =============================================================================
// Direct Bridge Router for standalone NB Hub app (authenticated via x-hub-bridge-key)
// =============================================================================
export const hubBridgeRouter = Router();

function requireHubBridgeKey(req: Request, res: Response, next: NextFunction) {
  const expected = (process.env.NB_HUB_BRIDGE_KEY || 'nb_hub_sync_2026_secure_key').trim();
  const provided = String(req.headers['x-hub-bridge-key'] || '').trim();
  if (!provided || provided !== expected) {
    return res.status(401).json({ success: false, message: 'Invalid NB Hub bridge key' });
  }
  return next();
}

hubBridgeRouter.use(requireHubBridgeKey);

hubBridgeRouter.get('/hierarchy', async (req: Request, res: Response) => {
  try {
    const search = req.query.search ? String(req.query.search) : undefined;
    const scope = req.query.scope ? String(req.query.scope) : undefined;
    const data = await hubApiService.getPartnersHierarchy({ search, scope });
    res.json({ success: true, data });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to fetch CP hierarchy' });
  }
});

hubBridgeRouter.get('/my-clients', async (req: Request, res: Response) => {
  try {
    const partnerId = req.query.partnerId ? String(req.query.partnerId) : undefined;
    const identifier = req.query.identifier ? String(req.query.identifier) : undefined;
    const search = req.query.search ? String(req.query.search) : undefined;
    if (!partnerId && !identifier) {
      return res.status(400).json({ success: false, message: 'partnerId or identifier is required' });
    }
    const list = await hubApiService.getPartnersHierarchy({ partnerId, identifier, search });
    res.json({ success: true, data: list[0] ?? null });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to fetch CP client data' });
  }
});

/**
 * Hub app: resolve an admin's granted profiles (CP / CA / MEMBER).
 * Admins must only show Hub sections matching these profiles.
 */
hubBridgeRouter.get('/admin-access', async (req: Request, res: Response) => {
  try {
    const code = String(
      req.query.employeeCode ||
        req.query.employee_code ||
        req.query.identifier ||
        req.query.username ||
        req.query.email ||
        req.query.employeeId ||
        '',
    ).trim();
    if (!code) {
      return res.status(400).json({ success: false, message: 'employeeCode is required' });
    }
    const { hubAdminsService } = await import('./hub-admins.service');
    const resolved = await hubAdminsService.resolveHubAdminByIdentifier(code);
    if (!resolved) {
      return res.json({
        success: true,
        data: {
          isAdmin: false,
          employeeCode: code,
          profiles: [] as string[],
        },
      });
    }
    const effectiveProfiles = resolved.profiles;
    res.json({
      success: true,
      data: {
        isAdmin: true,
        employeeCode: resolved.employeeCode,
        fullName: resolved.fullName,
        email: resolved.email,
        profiles: effectiveProfiles,
        uiSections: {
          showCpSection: effectiveProfiles.includes('CP'),
          showCaSection: effectiveProfiles.includes('CA'),
          showDsaSection: effectiveProfiles.includes('DSA'),
          showMemberSection: effectiveProfiles.includes('MEMBER'),
          allowedSections: effectiveProfiles,
        },
      },
    });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to resolve Hub admin access' });
  }
});

/** Hub app: list all active CRM-managed admins with profiles. */
hubBridgeRouter.get('/admins', async (_req: Request, res: Response) => {
  try {
    const { hubAdminsService } = await import('./hub-admins.service');
    res.json({ success: true, data: await hubAdminsService.list() });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to list Hub admins' });
  }
});

/** Hub app: fetch configurable New CP tab limit (x). */
hubBridgeRouter.get('/new-cp-limit', hubController.getNewCpLimit);

/** Hub app: fetch configurable Bronze / Silver / Gold CP tier thresholds & colors. */
hubBridgeRouter.get('/cp-tier-config', async (_req: Request, res: Response) => {
  try {
    res.json({ success: true, data: await hubApiService.getCpTierConfig() });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to load CP tier config' });
  }
});

/** Hub app: update configurable Bronze / Silver / Gold CP tier thresholds & colors. */
hubBridgeRouter.put('/cp-tier-config', async (req: Request, res: Response) => {
  try {
    const employeeCode = String(
      req.body?.employeeCode ||
        req.body?.employee_code ||
        req.body?.username ||
        req.body?.email ||
        req.body?.employeeId ||
        req.headers['x-hub-admin-code'] ||
        '',
    ).trim();
    if (employeeCode) {
      const { hubAdminsService } = await import('./hub-admins.service');
      const adminRow = await hubAdminsService.resolveHubAdminByIdentifier(employeeCode);
      if (!adminRow) {
        return res.status(403).json({ success: false, message: 'Only active Hub Admins can update CP tier settings' });
      }
    }
    const bronzeMinDeals = Number(req.body?.bronzeMinDeals ?? 1);
    const silverMinDeals = Number(req.body?.silverMinDeals ?? 3);
    const goldMinDeals = Number(req.body?.goldMinDeals ?? 6);
    if (!Number.isFinite(bronzeMinDeals) || !Number.isFinite(silverMinDeals) || !Number.isFinite(goldMinDeals)) {
      return res.status(400).json({ success: false, message: 'Tier deal thresholds must be valid numbers' });
    }
    const saved = await hubApiService.setCpTierConfig({
      bronzeMinDeals,
      silverMinDeals,
      goldMinDeals,
      bronzeLabel: req.body?.bronzeLabel,
      silverLabel: req.body?.silverLabel,
      goldLabel: req.body?.goldLabel,
      bronzeColor: req.body?.bronzeColor,
      silverColor: req.body?.silverColor,
      goldColor: req.body?.goldColor,
      updatedBy: employeeCode || 'NB Hub Admin',
    });
    res.json({ success: true, data: saved });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to update CP tier config' });
  }
});

/** Hub app: blacklist or unblacklist a Channel Partner. */
hubBridgeRouter.patch('/partners/:id/blacklist', async (req: Request, res: Response) => {
  try {
    const partnerId = String(req.params.id || '').trim();
    if (!partnerId) {
      return res.status(400).json({ success: false, message: 'Partner ID is required' });
    }
    const isBlacklisted = Boolean(req.body?.isBlacklisted ?? req.body?.blacklisted ?? true);
    const reason = req.body?.reason ? String(req.body.reason) : null;
    const actorName = req.body?.actorName ? String(req.body.actorName) : 'NB Hub Admin';
    const saved = await hubApiService.setPartnerBlacklist(partnerId, {
      isBlacklisted,
      reason,
      actorName,
      email: req.body?.email ?? undefined,
      phone: req.body?.phone ?? undefined,
    });
    res.json({ success: true, data: saved });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to update CP blacklist status' });
  }
});

/** Hub app: list active Visitor Desk buildings/sites for CP visit scheduling. */
hubBridgeRouter.get('/buildings', async (_req: Request, res: Response) => {
  try {
    const { prisma } = await import('../../config/prisma');
    const buildings = await (prisma as any).visitorBuilding.findMany({
      where: { isActive: true },
      select: { id: true, name: true, code: true, subOrganization: true },
      orderBy: { name: 'asc' },
    });
    res.json({ success: true, data: buildings });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to list buildings' });
  }
});

/** Hub app: allow CP/CA/DSA to schedule a customer site visit (shows in Visitor Desk Expected tab). */
hubBridgeRouter.post('/schedule-visit', async (req: Request, res: Response) => {
  try {
    const partnerId = String(req.body?.partnerId || '').trim();
    const identifier = String(req.body?.identifier || '').trim();
    const customerName = String(req.body?.customerName || '').trim();
    const rawPhone = String(req.body?.customerPhone || '').trim();
    const expectedAtRaw = req.body?.expectedAt;
    const leadId = req.body?.leadId ? String(req.body.leadId).trim() : undefined;
    const buildingId = req.body?.buildingId ? String(req.body.buildingId).trim() : undefined;
    const buildingName = req.body?.buildingName ? String(req.body.buildingName).trim() : undefined;
    const purpose = String(req.body?.purpose || 'Site Visit').trim() || 'Site Visit';
    const remarks = req.body?.remarks ? String(req.body.remarks).trim() : undefined;

    if (!customerName) {
      return res.status(400).json({ success: false, message: 'Customer name is required' });
    }
    const { normalizeIndianMobile, parseExpectedAt } = await import('../visitors/visitorSchedule');
    const phone = normalizeIndianMobile(rawPhone);
    if (!phone) {
      return res.status(400).json({ success: false, message: 'Valid 10-digit Indian mobile number is required' });
    }
    const expectedAt = parseExpectedAt(expectedAtRaw);
    if (!expectedAt) {
      return res.status(400).json({ success: false, message: 'Valid expectedAt date & time is required' });
    }

    const allPartners = await hubApiService.listAllPartnersEnriched();
    const partner = allPartners.find((p) => {
      if (partnerId && p.id === partnerId) return true;
      if (identifier) {
        const ident = identifier.toLowerCase();
        return (
          (p.email || '').toLowerCase() === ident ||
          (p.username || '').toLowerCase() === ident ||
          p.id.toLowerCase() === ident
        );
      }
      return false;
    });

    if (!partner) {
      return res.status(404).json({ success: false, message: 'Partner account not found' });
    }
    if ((partner as any).isBlacklisted || String(partner.status || '').toUpperCase() === 'BLACKLISTED') {
      return res.status(403).json({ success: false, message: 'Blacklisted partners cannot schedule site visits' });
    }

    const { prisma } = await import('../../config/prisma');
    let hostEmployeeId = partner.assigned_to_employee_id ? Number(partner.assigned_to_employee_id) : null;
    if (leadId) {
      const lead = await prisma.crmLead.findUnique({
        where: { id: leadId },
        select: { id: true, assignedToId: true, scope: true, status: true, customFields: true },
      });
      if (lead?.assignedToId) hostEmployeeId = lead.assignedToId;
      if (lead) {
        const cf = ((lead.customFields as Record<string, any>) || {});
        const events = Array.isArray(cf.leadEventHistory) ? [...cf.leadEventHistory] : [];
        events.push({
          type: 'SITE_VISIT_SCHEDULED',
          summary: `Site visit scheduled by CP for ${expectedAt.toISOString()}${remarks ? ` — ${remarks}` : ''}`,
          by: partner.contact_person_name || partner.company_or_firm_name || 'Partner',
          at: new Date().toISOString(),
        });
        await prisma.crmLead.update({
          where: { id: lead.id },
          data: {
            status: 'SCHEDULED_VISIT' as any,
            scheduledVisitAt: expectedAt,
            customFields: { ...cf, leadEventHistory: events },
          },
        }).catch(() => {});
        try {
          const { emitCrmUpdate } = await import('../collaboration/socket');
          emitCrmUpdate({ leadId: lead.id, reason: 'cp_schedule_visit', scope: lead.scope });
        } catch (_) {}
      }
    }

    if (!hostEmployeeId) {
      const fallbackEmp = await prisma.employeeGeneralInfo.findFirst({
        where: { employee: { status: 'ACTIVE' } },
        select: { employeeId: true },
        orderBy: { employeeId: 'asc' },
      });
      hostEmployeeId = fallbackEmp?.employeeId ?? 1;
    }

    let resolvedBuildingName = buildingName;
    let resolvedBuildingId = buildingId;
    if (resolvedBuildingId && !resolvedBuildingName) {
      const b = await (prisma as any).visitorBuilding.findUnique({
        where: { id: resolvedBuildingId },
        select: { name: true },
      });
      resolvedBuildingName = b?.name || undefined;
    }

    const roleUpper = String(partner.role || 'CP').toUpperCase();
    const partnerRole = (roleUpper === 'CA' || roleUpper === 'DSA') ? roleUpper : 'CP';
    const visitorType = `${partnerRole}_CUSTOMER`;
    const cpDisplayName = partner.company_or_firm_name || partner.contact_person_name || 'Channel Partner';

    const { visitorService } = await import('../visitors/visitor.service');
    const visitor = await visitorService.preRegister(
      {
        visitorName: customerName,
        phoneNumber: phone,
        visitorType,
        partnerRole,
        referredByCpId: partner.id,
        referredByCpName: cpDisplayName,
        referredByPartnerPhone: partner.phone || undefined,
        crmLeadId: leadId,
        hostEmployeeId,
        assignedToEmployeeId: hostEmployeeId,
        currentlyHandledById: hostEmployeeId,
        expectedAt: expectedAt.toISOString(),
        buildingId: resolvedBuildingId,
        buildingName: resolvedBuildingName,
        purpose,
        remarks: remarks ? `[Scheduled by ${partnerRole}: ${cpDisplayName}] ${remarks}` : `Scheduled by ${partnerRole}: ${cpDisplayName}`,
        checkInNow: false,
      },
      undefined,
    );

    res.status(201).json({
      success: true,
      data: {
        visitor,
        entryCode: visitor?.entryCode || null,
        passNumber: visitor?.passNumber || null,
      },
    });
  } catch (err: any) {
    res.status(400).json({ success: false, message: err.message || 'Failed to schedule customer site visit' });
  }
});

/** Hub app: allow active Hub Admins to decide/update CP/CA/DSA commission rate. */
hubBridgeRouter.patch('/partners/:id/commission', async (req: Request, res: Response) => {
  try {
    const partnerId = String(req.params.id || '').trim();
    if (!partnerId) {
      return res.status(400).json({ success: false, message: 'Partner ID is required' });
    }
    const employeeCode = String(
      req.body?.employeeCode ||
        req.body?.employee_code ||
        req.body?.username ||
        req.body?.email ||
        req.body?.employeeId ||
        req.headers['x-hub-admin-code'] ||
        '',
    ).trim();
    if (employeeCode) {
      const { hubAdminsService } = await import('./hub-admins.service');
      const adminRow = await hubAdminsService.resolveHubAdminByIdentifier(employeeCode);
      if (!adminRow) {
        return res.status(403).json({ success: false, message: 'Only active Hub Admins can update partner commission' });
      }
    }
    const rawRate = req.body?.commissionRate ?? req.body?.commission_rate;
    const commissionRate = rawRate === null || rawRate === '' ? null : Number(rawRate);
    if (commissionRate !== null && (!Number.isFinite(commissionRate) || commissionRate < 0 || commissionRate > 100)) {
      return res.status(400).json({ success: false, message: 'commissionRate must be between 0 and 100' });
    }
    const commissionNotes =
      req.body?.commissionNotes ?? req.body?.commission_notes ?? undefined;
    const saved = await hubApiService.upsertPartnerAssignment({
      hubPartnerId: partnerId,
      commissionRate,
      commissionNotes,
    });
    res.json({ success: true, data: saved });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to update partner commission' });
  }
});

/** Hub app: list active internal staff for CP/Lead assignment. */
hubBridgeRouter.get('/staff', async (_req: Request, res: Response) => {
  try {
    const { prisma } = await import('../../config/prisma');
    const employees = await prisma.employee.findMany({
      where: { status: 'ACTIVE', user: { isActive: true, deletedAt: null } },
      select: {
        id: true,
        generalInfo: { select: { fullName: true, employeeCode: true } },
        user: { select: { username: true } },
      },
      orderBy: { id: 'asc' },
      take: 400,
    });
    const list = employees.map((e) => ({
      id: e.id,
      employeeCode: e.generalInfo?.employeeCode || e.user?.username || String(e.id),
      fullName: e.generalInfo?.fullName || e.user?.username || `Employee #${e.id}`,
      department: '',
      designation: '',
    }));
    res.json({ success: true, data: list });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to load staff' });
  }
});

/** Hub app: assign/unassign a partner to internal staff & optionally toggle status. */
hubBridgeRouter.patch('/partners/:id/assign', async (req: Request, res: Response) => {
  try {
    const partnerId = String(req.params.id || '').trim();
    if (!partnerId) {
      return res.status(400).json({ success: false, message: 'Partner ID is required' });
    }
    const rawEmpId = req.body?.assignedToEmployeeId ?? req.body?.assigned_to_employee_id;
    const assignedToEmployeeId = rawEmpId === null || rawEmpId === '' ? null : Number(rawEmpId);
    const assignedToName =
      req.body?.assignedToName ?? req.body?.assigned_to_name ?? null;
    const status = req.body?.status ? String(req.body.status).toUpperCase() : undefined;

    if (status === 'ACTIVE' || status === 'INACTIVE') {
      await hubApiService.updatePartner(partnerId, { status }).catch(() => {});
    }

    const saved = await hubApiService.upsertPartnerAssignment({
      hubPartnerId: partnerId,
      email: req.body?.email ?? undefined,
      phone: req.body?.phone ?? undefined,
      assignedToEmployeeId: Number.isFinite(assignedToEmployeeId as number)
        ? (assignedToEmployeeId as number)
        : null,
      assignedToName: assignedToName ? String(assignedToName) : null,
    });
    res.json({ success: true, data: saved });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to update partner assignment' });
  }
});

/** Hub app: update a CRM lead's status from NB Hub Admin. */
hubBridgeRouter.patch('/leads/:leadId/status', async (req: Request, res: Response) => {
  try {
    const leadId = String(req.params.leadId || '').trim();
    const VALID_LEAD_STATUSES = new Set([
      'NOT_STARTED',
      'ASSIGNED',
      'CNR',
      'SCHEDULED_VISIT',
      'NOT_INTERESTED',
      'SITE_VISIT_DONE',
      'FOLLOW_UP',
      'INTERESTED',
      'PROPOSAL_SENT',
      'BOOKING_CONFIRMED',
      'REJECTED',
    ]);
    const STATUS_ALIASES: Record<string, string> = {
      IN_PROGRESS: 'INTERESTED',
      SITE_VISIT_SCHEDULED: 'SCHEDULED_VISIT',
      NEGOTIATION: 'PROPOSAL_SENT',
      LOST: 'REJECTED',
    };
    const rawStatus = String(req.body?.status || '').trim().toUpperCase();
    const status = STATUS_ALIASES[rawStatus] || rawStatus;
    const remarks = String(req.body?.remarks || '').trim();
    const actorName = String(req.body?.actorName || 'NB Hub Admin').trim();
    if (!leadId || !status) {
      return res.status(400).json({ success: false, message: 'leadId and status are required' });
    }
    if (!VALID_LEAD_STATUSES.has(status)) {
      return res.status(400).json({ success: false, message: `Invalid lead status: ${rawStatus}` });
    }
    const { prisma } = await import('../../config/prisma');
    const { emitCrmUpdate } = await import('../collaboration/socket');
    const existing = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!existing) {
      return res.status(404).json({ success: false, message: 'Lead not found' });
    }
    const cf = ((existing.customFields as Record<string, any>) || {});
    const events = Array.isArray(cf.leadEventHistory) ? [...cf.leadEventHistory] : [];
    const nowIso = new Date().toISOString();
    events.push({
      type: 'STATUS_CHANGE',
      summary: `Status changed from ${existing.status} to ${status}${remarks ? ` — ${remarks}` : ''} (via NB Hub)`,
      by: actorName,
      at: nowIso,
    });
    const updated = await prisma.crmLead.update({
      where: { id: leadId },
      data: {
        status: status as any,
        ...(status === 'SITE_VISIT_DONE' ? { visitedAt: existing.visitedAt || new Date() } : {}),
        customFields: { ...cf, leadEventHistory: events },
      },
    });
    try {
      emitCrmUpdate({ leadId, reason: 'hub_status_update', scope: existing.scope });
    } catch (_) {}
    res.json({ success: true, data: updated });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to update lead status' });
  }
});

/** Hub app: transfer/reassign a CRM lead to another staff member from NB Hub Admin. */
hubBridgeRouter.post('/leads/:leadId/transfer', async (req: Request, res: Response) => {
  try {
    const leadId = String(req.params.leadId || '').trim();
    const targetEmployeeId = Number(req.body?.targetEmployeeId ?? req.body?.employeeId);
    const remarks = String(req.body?.remarks || '').trim();
    const actorName = String(req.body?.actorName || 'NB Hub Admin').trim();
    if (!leadId || !Number.isFinite(targetEmployeeId) || targetEmployeeId <= 0) {
      return res.status(400).json({ success: false, message: 'leadId and valid targetEmployeeId are required' });
    }
    const { prisma } = await import('../../config/prisma');
    const { emitCrmUpdate } = await import('../collaboration/socket');
    const { notifyNewOrAllocatedLead } = await import('../crm/crmLeadNotify');
    const [existing, targetEmp] = await Promise.all([
      prisma.crmLead.findUnique({ where: { id: leadId } }),
      prisma.employee.findUnique({
        where: { id: targetEmployeeId },
        select: { id: true, generalInfo: { select: { fullName: true } } },
      }),
    ]);
    if (!existing) return res.status(404).json({ success: false, message: 'Lead not found' });
    if (!targetEmp) return res.status(404).json({ success: false, message: 'Target employee not found' });
    const targetName = targetEmp.generalInfo?.fullName || `Employee #${targetEmployeeId}`;
    const cf = ((existing.customFields as Record<string, any>) || {});
    const events = Array.isArray(cf.leadEventHistory) ? [...cf.leadEventHistory] : [];
    events.push({
      type: 'TRANSFERRED',
      summary: `Reassigned to ${targetName}${remarks ? ` — ${remarks}` : ''} (via NB Hub)`,
      by: actorName,
      at: new Date().toISOString(),
    });
    const updated = await prisma.crmLead.update({
      where: { id: leadId },
      data: {
        assignedToId: targetEmployeeId,
        telecallerId: targetEmployeeId,
        customFields: {
          ...cf,
          leadEventHistory: events,
          manualAllocation: true,
          adminAllocated: true,
        },
      },
    });
    try {
      emitCrmUpdate({ leadId, reason: 'hub_transfer', scope: existing.scope });
      void notifyNewOrAllocatedLead({
        leadId,
        leadName: existing.name,
        phone: existing.phone,
        telecallerEmployeeId: targetEmployeeId,
        scope: existing.scope,
        reason: 'transfer',
      });
    } catch (_) {}
    res.json({ success: true, data: { ...updated, assignedToName: targetName } });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to transfer lead' });
  }
});

/** Hub app: add a comment on a CRM lead (allowed for Admins, CP, CA, DSA, and Member). */
hubBridgeRouter.post('/leads/:leadId/comments', async (req: Request, res: Response) => {
  try {
    const leadId = String(req.params.leadId || '').trim();
    const text = String(req.body?.comment ?? req.body?.text ?? req.body?.remarks ?? '').trim();
    const actorName = String(req.body?.actorName || req.body?.authorName || '').trim() || 'User';
    if (!leadId || !text) {
      return res.status(400).json({ success: false, message: 'leadId and comment text are required' });
    }
    const { crmService } = await import('../crm/crm.service');
    const result = await crmService.addLeadComment(leadId, text, { authorName: actorName });
    res.json({ success: true, data: result.comment });
  } catch (err: any) {
    res.status(400).json({ success: false, message: err.message || 'Failed to add comment' });
  }
});

/** Hub app: add a follow-up / remark on a CRM lead from NB Hub Admin. */
hubBridgeRouter.post('/leads/:leadId/follow-ups', async (req: Request, res: Response) => {
  try {
    const leadId = String(req.params.leadId || '').trim();
    const remarks = String(req.body?.remarks || '').trim();
    const actorName = String(req.body?.actorName || 'NB Hub Admin').trim();
    const scheduledRaw = req.body?.scheduledDate ? String(req.body.scheduledDate) : '';
    const scheduledDate = scheduledRaw ? new Date(scheduledRaw) : new Date();
    const scheduledTime = String(req.body?.scheduledTime || '10:00');
    const rawRemind = req.body?.remindBeforeMinutes;
    const remindBeforeMinutes =
      rawRemind === null || rawRemind === ''
        ? null
        : Number.isFinite(Number(rawRemind))
          ? Math.max(0, Math.min(1440, Math.round(Number(rawRemind))))
          : 10;
    const status = String(req.body?.status || 'PENDING').toUpperCase();
    if (!leadId || !remarks) {
      return res.status(400).json({ success: false, message: 'leadId and remarks are required' });
    }
    const { prisma } = await import('../../config/prisma');
    const { emitCrmUpdate } = await import('../collaboration/socket');
    const existing = await prisma.crmLead.findUnique({ where: { id: leadId } });
    if (!existing) return res.status(404).json({ success: false, message: 'Lead not found' });

    const followUp = await prisma.crmFollowUp.create({
      data: {
        leadId,
        scheduledDate: Number.isNaN(scheduledDate.getTime()) ? new Date() : scheduledDate,
        scheduledTime,
        remindBeforeMinutes,
        remindedAt: null,
        remarks: `${remarks} (via NB Hub by ${actorName})`,
        status: status as any,
        assignedToId: existing.assignedToId || existing.telecallerId || null,
      },
    });
    const cf = ((existing.customFields as Record<string, any>) || {});
    const events = Array.isArray(cf.leadEventHistory) ? [...cf.leadEventHistory] : [];
    events.push({
      type: 'FOLLOW_UP',
      summary: `Follow-up logged: ${remarks} (via NB Hub)`,
      by: actorName,
      at: new Date().toISOString(),
    });
    await prisma.crmLead.update({
      where: { id: leadId },
      data: { customFields: { ...cf, leadEventHistory: events } },
    });
    try {
      emitCrmUpdate({ leadId, reason: 'hub_followup', scope: existing.scope });
    } catch (_) {}
    res.json({ success: true, data: followUp });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to add follow-up' });
  }
});

// =============================================================================
// NB Hub Welcome Popup Configuration & Media Upload (Images + Videos)
// =============================================================================
const welcomeMediaUpload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 60 * 1024 * 1024 }, // 60 MB max for video/image uploads
});

hubBridgeRouter.get('/welcome-popup', async (_req: Request, res: Response) => {
  try {
    const config = await hubApiService.getWelcomePopupConfig();
    res.json({ success: true, data: config });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to load welcome popup config' });
  }
});

hubBridgeRouter.put('/welcome-popup', async (req: Request, res: Response) => {
  try {
    const employeeCode = String(
      req.body?.employeeCode ||
        req.body?.employee_code ||
        req.body?.username ||
        req.body?.email ||
        req.headers['x-hub-admin-code'] ||
        '',
    ).trim();
    if (employeeCode) {
      const { hubAdminsService } = await import('./hub-admins.service');
      const adminRow = await hubAdminsService.resolveHubAdminByIdentifier(employeeCode);
      if (!adminRow) {
        return res.status(403).json({ success: false, message: 'Only active Hub Admins can update welcome popup settings' });
      }
    }
    const saved = await hubApiService.setWelcomePopupConfig(
      req.body,
      req.body?.updatedBy || employeeCode || 'NB Hub Admin',
    );
    res.json({ success: true, data: saved });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to save welcome popup config' });
  }
});

hubBridgeRouter.post(
  '/welcome-popup/media',
  welcomeMediaUpload.single('file'),
  async (req: Request, res: Response) => {
    try {
      const file = (req as any).file as Express.Multer.File | undefined;
      if (!file || !file.buffer) {
        return res.status(400).json({ success: false, message: 'No media file uploaded' });
      }
      const mime = String(file.mimetype || '').toLowerCase();
      const origName = String(file.originalname || 'media').replace(/[^a-zA-Z0-9._-]/g, '_');
      const ext = path.extname(origName).toLowerCase();
      const isVideo =
        mime.startsWith('video/') ||
        ['.mp4', '.webm', '.mov', '.m4v', '.ogg'].includes(ext);
      const isImage =
        mime.startsWith('image/') ||
        ['.png', '.jpg', '.jpeg', '.webp', '.gif'].includes(ext);

      if (!isVideo && !isImage) {
        return res.status(400).json({ success: false, message: 'Only image or video files are supported' });
      }

      const dir = path.join(process.cwd(), 'uploads', 'crm', 'hub-welcome');
      fs.mkdirSync(dir, { recursive: true });
      const filename = `${Date.now()}_${origName}`;
      const fullPath = path.join(dir, filename);
      fs.writeFileSync(fullPath, file.buffer);

      const url = `/uploads/crm/hub-welcome/${filename}`;
      res.status(201).json({
        success: true,
        data: {
          url,
          mediaType: isVideo ? 'video' : 'image',
          fileName: origName,
          sizeBytes: file.size,
        },
      });
    } catch (err: any) {
      res.status(500).json({ success: false, message: err.message || 'Failed to upload welcome popup media' });
    }
  },
);
