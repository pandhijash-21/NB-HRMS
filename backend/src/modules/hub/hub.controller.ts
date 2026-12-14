import { Request, Response } from 'express';
import { hubApiService } from './hub.service';
import { hubAdminsService } from './hub-admins.service';
import { ok, fail } from '../../utils/response';
import { prisma } from '../../config/prisma';

async function resolveStaffActor(req: Request): Promise<{ employeeId: number | null; name: string | null }> {
  const user = (req as any).user;
  const employeeId = user?.employeeId != null ? Number(user.employeeId) : null;
  if (employeeId && Number.isFinite(employeeId)) {
    const emp = await prisma.employee.findUnique({
      where: { id: employeeId },
      select: { generalInfo: { select: { fullName: true } } },
    });
    return {
      employeeId,
      name: emp?.generalInfo?.fullName ?? user?.username ?? null,
    };
  }
  return { employeeId: null, name: user?.username ?? null };
}

async function resolveEmployeeName(employeeId: number | null): Promise<string | null> {
  if (!employeeId || !Number.isFinite(employeeId)) return null;
  const emp = await prisma.employee.findUnique({
    where: { id: employeeId },
    select: { generalInfo: { select: { fullName: true } } },
  });
  return emp?.generalInfo?.fullName ?? null;
}

export const hubController = {
  /**
   * GET /api/crm/partners/health — connectivity probe to NB Hub REST API.
   */
  async health(req: Request, res: Response) {
    try {
      const result = await hubApiService.healthCheck();
      if (!result.ok) {
        return res.status(502).json(fail(result.message || 'NB Hub API unreachable'));
      }
      res.json(ok(result));
    } catch (err: any) {
      console.error('[HubController.health]', err);
      res.status(502).json(fail(err.message || 'NB Hub API unreachable'));
    }
  },

  /**
   * GET /api/crm/partners or /crm/api/hub/partners
   * List all partners from NB Hub with optional search, role, or status filter.
   */
  async getPartners(req: Request, res: Response) {
    try {
      let partners = await hubApiService.getAllPartners();
      partners = await hubApiService.enrichPartnersWithAssignments(partners);

      const roleFilter = typeof req.query.role === 'string' ? req.query.role.trim().toUpperCase() : null;
      const statusFilter = typeof req.query.status === 'string' ? req.query.status.trim().toUpperCase() : null;
      const searchQuery = typeof req.query.search === 'string' ? req.query.search.trim().toLowerCase() : null;

      if (roleFilter && roleFilter !== 'ALL') {
        partners = partners.filter((p) => (p.role || '').toUpperCase() === roleFilter);
      }

      if (statusFilter && statusFilter !== 'ALL') {
        partners = partners.filter((p) => (p.status || '').toUpperCase() === statusFilter);
      }

      if (searchQuery) {
        partners = partners.filter((p) => {
          const name = (p.company_or_firm_name || '').toLowerCase();
          const contact = (p.contact_person_name || '').toLowerCase();
          const email = (p.email || '').toLowerCase();
          const phone = (p.phone || '').toLowerCase();
          const city = (p.city || '').toLowerCase();
          const username = (p.username || '').toLowerCase();
          const pan = (p.pan || '').toLowerCase();
          const rera = (p.rera_no || '').toLowerCase();
          const gst = (p.gstin || '').toLowerCase();
          return (
            name.includes(searchQuery) ||
            contact.includes(searchQuery) ||
            email.includes(searchQuery) ||
            phone.includes(searchQuery) ||
            city.includes(searchQuery) ||
            username.includes(searchQuery) ||
            pan.includes(searchQuery) ||
            rera.includes(searchQuery) ||
            gst.includes(searchQuery)
          );
        });
      }

      res.json(ok(partners));
    } catch (err: any) {
      console.error('[HubController.getPartners]', err);
      res.status(500).json(fail(err.message || 'Failed to fetch partners from NB Hub'));
    }
  },

  /**
   * GET /api/crm/partners/:identifier
   * Get specific partner profile by email or username.
   */
  async getPartnerByIdentifier(req: Request, res: Response) {
    try {
      const rawId = req.params.identifier || req.query.identifier || '';
      const identifier = (Array.isArray(rawId) ? rawId[0] : rawId).toString().trim();
      if (!identifier) {
        return res.status(400).json(fail('Missing identifier (email or username)'));
      }

      const partner = await hubApiService.getPartnerByEmailOrUsername(identifier);
      if (!partner) {
        return res.status(404).json(fail('Partner profile not found'));
      }

      const [enriched] = await hubApiService.enrichPartnersWithAssignments([partner]);
      res.json(ok(enriched));
    } catch (err: any) {
      console.error('[HubController.getPartnerByIdentifier]', err);
      res.status(500).json(fail(err.message || 'Failed to fetch partner profile from NB Hub'));
    }
  },

  /**
   * POST /api/crm/partners
   * Onboard / create a new partner in NB Hub.
   */
  async createPartner(req: Request, res: Response) {
    try {
      const { email, username, password } = req.body || {};
      if (!email || !username) {
        return res.status(400).json(fail('Email and username are required'));
      }
      if (!password || String(password).trim().length < 4) {
        return res.status(400).json(fail('Password is required (min 4 characters) when creating a partner'));
      }

      const actor = await resolveStaffActor(req);
      const rawAssignedId = req.body?.assigned_to_employee_id ?? req.body?.assignedToEmployeeId;
      const assignedToEmployeeId =
        rawAssignedId != null && Number.isFinite(Number(rawAssignedId))
          ? Number(rawAssignedId)
          : actor.employeeId;
      const assignedToName =
        (req.body?.assigned_to_name ?? req.body?.assignedToName) ||
        (assignedToEmployeeId === actor.employeeId
          ? actor.name
          : await resolveEmployeeName(assignedToEmployeeId));

      const created = await hubApiService.createPartner(req.body);

      const rawCommRate = req.body?.commissionRate ?? req.body?.commission_rate;
      const commissionRate =
        rawCommRate != null && String(rawCommRate).trim() !== '' && Number.isFinite(Number(rawCommRate))
          ? Number(rawCommRate)
          : undefined;
      const commissionNotes =
        req.body?.commissionNotes !== undefined
          ? String(req.body.commissionNotes || '')
          : req.body?.commission_notes !== undefined
            ? String(req.body.commission_notes || '')
            : undefined;

      await hubApiService.upsertPartnerAssignment({
        hubPartnerId: created.id,
        email: created.email,
        phone: created.phone,
        companyOrFirmName: created.company_or_firm_name,
        contactPersonName: created.contact_person_name,
        assignedToEmployeeId,
        assignedToName,
        onboardedByEmployeeId: actor.employeeId,
        onboardedByName: actor.name,
        // Self-onboarded without internal staff => New CP; onboarded by staff => assigned to them
        isNewCp: assignedToEmployeeId == null && actor.employeeId == null,
        ...(commissionRate !== undefined ? { commissionRate } : {}),
        ...(commissionNotes !== undefined ? { commissionNotes } : {}),
      });

      const [enriched] = await hubApiService.enrichPartnersWithAssignments([created]);
      res.status(201).json(ok(enriched));
    } catch (err: any) {
      console.error('[HubController.createPartner]', err);
      res.status(500).json(fail(err.message || 'Failed to create partner in NB Hub'));
    }
  },

  /**
   * PUT /api/crm/partners/:id
   * Update partner details in NB Hub.
   */
  async updatePartner(req: Request, res: Response) {
    try {
      const rawId = req.params.id;
      const id = (Array.isArray(rawId) ? rawId[0] : rawId || '').toString().trim();
      if (!id) {
        return res.status(400).json(fail('Partner ID is required'));
      }

      const updated = await hubApiService.updatePartner(id, req.body);

      const rawAssignedId = req.body?.assigned_to_employee_id ?? req.body?.assignedToId ?? req.body?.assignedToEmployeeId;
      const rawCommRate = req.body?.commissionRate ?? req.body?.commission_rate;
      const hasCommRate = req.body?.commissionRate !== undefined || req.body?.commission_rate !== undefined;
      const hasCommNotes = req.body?.commissionNotes !== undefined || req.body?.commission_notes !== undefined;
      if (
        rawAssignedId !== undefined ||
        req.body?.is_new_cp !== undefined ||
        req.body?.isNewCp !== undefined ||
        hasCommRate ||
        hasCommNotes
      ) {
        const assignedToEmployeeId =
          rawAssignedId != null && Number.isFinite(Number(rawAssignedId)) ? Number(rawAssignedId) : undefined;
        const assignedToName =
          assignedToEmployeeId !== undefined
            ? (req.body?.assigned_to_name ?? req.body?.assignedToName ?? (await resolveEmployeeName(assignedToEmployeeId)))
            : undefined;
        const explicitNewCp = req.body?.is_new_cp ?? req.body?.isNewCp;
        const commissionRate = hasCommRate
          ? (rawCommRate != null && String(rawCommRate).trim() !== '' && Number.isFinite(Number(rawCommRate))
              ? Number(rawCommRate)
              : null)
          : undefined;
        const commissionNotes = hasCommNotes
          ? String(req.body?.commissionNotes ?? req.body?.commission_notes ?? '')
          : undefined;
        await hubApiService.upsertPartnerAssignment({
          hubPartnerId: updated.id || id,
          email: updated.email,
          phone: updated.phone,
          companyOrFirmName: updated.company_or_firm_name,
          contactPersonName: updated.contact_person_name,
          ...(assignedToEmployeeId !== undefined ? { assignedToEmployeeId, assignedToName } : {}),
          ...(typeof explicitNewCp === 'boolean'
            ? { isNewCp: explicitNewCp }
            : assignedToEmployeeId !== undefined
              ? { isNewCp: assignedToEmployeeId == null }
              : {}),
          ...(commissionRate !== undefined ? { commissionRate } : {}),
          ...(commissionNotes !== undefined ? { commissionNotes } : {}),
        });
      }

      const [enriched] = await hubApiService.enrichPartnersWithAssignments([updated]);
      res.json(ok(enriched));
    } catch (err: any) {
      console.error('[HubController.updatePartner]', err);
      res.status(500).json(fail(err.message || 'Failed to update partner in NB Hub'));
    }
  },

  async updatePartnerCommission(req: Request, res: Response) {
    try {
      const rawId = req.params.id;
      const id = (Array.isArray(rawId) ? rawId[0] : rawId || '').toString().trim();
      if (!id) {
        return res.status(400).json(fail('Partner ID is required'));
      }
      const rawRate = req.body?.commissionRate ?? req.body?.commission_rate;
      const commissionRate =
        rawRate != null && String(rawRate).trim() !== '' && Number.isFinite(Number(rawRate))
          ? Number(rawRate)
          : null;
      if (commissionRate != null && (commissionRate < 0 || commissionRate > 100)) {
        return res.status(400).json(fail('Commission rate must be between 0 and 100'));
      }
      const commissionNotes =
        req.body?.commissionNotes !== undefined
          ? String(req.body.commissionNotes || '')
          : req.body?.commission_notes !== undefined
            ? String(req.body.commission_notes || '')
            : undefined;

      const saved = await hubApiService.upsertPartnerAssignment({
        hubPartnerId: id,
        email: req.body?.email ?? undefined,
        phone: req.body?.phone ?? undefined,
        companyOrFirmName: req.body?.companyOrFirmName ?? req.body?.company_or_firm_name ?? undefined,
        contactPersonName: req.body?.contactPersonName ?? req.body?.contact_person_name ?? undefined,
        commissionRate,
        ...(commissionNotes !== undefined ? { commissionNotes } : {}),
      });
      res.json(
        ok({
          hubPartnerId: saved.hubPartnerId || id,
          commissionRate: saved.commissionRate != null ? Number(saved.commissionRate) : null,
          commissionNotes: saved.commissionNotes ?? null,
        }),
      );
    } catch (err: any) {
      console.error('[HubController.updatePartnerCommission]', err);
      res.status(500).json(fail(err.message || 'Failed to update partner commission'));
    }
  },

  /**
   * DELETE /api/crm/partners/:id
   * Move partner record to trash in NB Hub.
   */
  async deletePartner(req: Request, res: Response) {
    try {
      const rawId = req.params.id;
      const id = (Array.isArray(rawId) ? rawId[0] : rawId || '').toString().trim();
      if (!id) {
        return res.status(400).json(fail('Partner ID is required'));
      }

      const success = await hubApiService.deletePartner(id);
      res.json(ok({ success, message: 'Partner record moved to trash' }));
    } catch (err: any) {
      console.error('[HubController.deletePartner]', err);
      res.status(500).json(fail(err.message || 'Failed to move partner to trash in NB Hub'));
    }
  },

  /**
   * GET /api/crm/partners/trash/records
   * Get all archived / trash records.
   */
  async getTrash(req: Request, res: Response) {
    try {
      const trash = await hubApiService.getTrashRecords();
      res.json(ok(trash));
    } catch (err: any) {
      console.error('[HubController.getTrash]', err);
      res.status(500).json(fail(err.message || 'Failed to fetch trash records from NB Hub'));
    }
  },

  /**
   * GET /api/crm/partners/admins — employees granted NB Hub admin access (by employee_code).
   */
  async getHubAdmins(_req: Request, res: Response) {
    try {
      res.json(ok(await hubAdminsService.list()));
    } catch (err: any) {
      console.error('[HubController.getHubAdmins]', err);
      res.status(500).json(fail(err.message || 'Failed to load Hub admins'));
    }
  },

  /**
   * PUT /api/crm/partners/admins — replace Hub admin set from CRM multi-select.
   * Body options:
   *   { employeeCodes: string[], profiles?: ('CP'|'CA'|'MEMBER')[] }  // global profiles
   *   { admins: [{ employeeCode, profiles? }, ...] }                 // per-admin profiles
   * employee_general_info.employee_code (preserve leading zeros; not employees.id / row UUIDs).
   */
  async setHubAdmins(req: Request, res: Response) {
    try {
      const employeeCodes =
        req.body?.employeeCodes ??
        req.body?.employee_codes ??
        req.body?.codes ??
        req.body?.ids ??
        [];
      const grantedBy =
        (req as any).user?.username ||
        (req as any).user?.id ||
        (req as any).auth?.userId ||
        null;
      const result = await hubAdminsService.setAdmins(employeeCodes, grantedBy, {
        profiles: req.body?.profiles ?? req.body?.profile,
        admins: req.body?.admins,
      });
      res.json(ok(result));
    } catch (err: any) {
      console.error('[HubController.setHubAdmins]', err);
      res.status(400).json(fail(err.message || 'Failed to update Hub admins'));
    }
  },

  /**
   * GET /api/crm/partners/hierarchy
   * Admin overall CP -> Clients -> Status, Follow-ups, Updates & Transfer History.
   * If called by a CP role user, automatically scopes to their own CP data.
   */
  async getHierarchy(req: Request, res: Response) {
    try {
      const user = (req as any).user;
      const roleUpper = String(user?.roleName || user?.role || '').toUpperCase();
      const isCpRole = roleUpper === 'CP' || roleUpper === 'PARTNER' || roleUpper.includes('CHANNEL_PARTNER');

      if (isCpRole) {
        const dbUser = user?.id
          ? await prisma.user.findUnique({ where: { id: user.id }, select: { username: true } })
          : null;
        const identifier = dbUser?.username || user?.username || user?.id;
        const data = await hubApiService.getPartnersHierarchy({
          identifier,
          scope: typeof req.query.scope === 'string' ? req.query.scope : undefined,
        });
        return res.json(ok(data));
      }

      const data = await hubApiService.getPartnersHierarchy({
        partnerId: typeof req.query.partnerId === 'string' ? req.query.partnerId : undefined,
        search: typeof req.query.search === 'string' ? req.query.search : undefined,
        scope: typeof req.query.scope === 'string' ? req.query.scope : undefined,
      });
      res.json(ok(data));
    } catch (err: any) {
      console.error('[HubController.getHierarchy]', err);
      res.status(500).json(fail(err.message || 'Failed to fetch CP hierarchy'));
    }
  },

  /**
   * GET /api/crm/partners/my-dashboard
   * CP account self-view: returns only the logged-in CP's own hierarchy & clients.
   */
  async getMyDashboard(req: Request, res: Response) {
    try {
      const user = (req as any).user;
      const dbUser = user?.id
        ? await prisma.user.findUnique({ where: { id: user.id }, select: { username: true } })
        : null;
      const identifier =
        (typeof req.query.identifier === 'string' && req.query.identifier.trim()) ||
        dbUser?.username ||
        user?.username ||
        '';
      if (!identifier) {
        return res.status(400).json(fail('Unable to resolve Channel Partner identity'));
      }
      const data = await hubApiService.getPartnersHierarchy({ identifier });
      res.json(ok(data));
    } catch (err: any) {
      console.error('[HubController.getMyDashboard]', err);
      res.status(500).json(fail(err.message || 'Failed to fetch CP dashboard'));
    }
  },

  /**
   * GET /api/crm/partners/new-cp-limit (and /api/hub-bridge/new-cp-limit)
   * Returns how many newest onboarded CPs should be shown in the NB Hub "New CP" tab.
   */
  async getNewCpLimit(_req: Request, res: Response) {
    try {
      const row = await prisma.crmSetting.findUnique({ where: { key: 'nb_hub_new_cp_limit' } });
      const parsed = row ? parseInt(row.value, 10) : NaN;
      const limit = Number.isFinite(parsed) && parsed >= 1 && parsed <= 500 ? parsed : 10;
      res.json(ok({ limit }));
    } catch (err: any) {
      console.error('[HubController.getNewCpLimit]', err);
      res.status(500).json(fail(err.message || 'Failed to load New CP limit'));
    }
  },

  /**
   * PUT /api/crm/partners/new-cp-limit
   * Updates the count (x) of newest onboarded CPs shown in the NB Hub "New CP" tab.
   */
  async setNewCpLimit(req: Request, res: Response) {
    try {
      const raw = req.body?.limit ?? req.body?.count;
      const parsed = Number(raw);
      if (!Number.isFinite(parsed) || parsed < 1 || parsed > 500) {
        return res.status(400).json(fail('limit must be a number between 1 and 500'));
      }
      const limit = Math.round(parsed);
      const user = (req as any).user;
      await prisma.crmSetting.upsert({
        where: { key: 'nb_hub_new_cp_limit' },
        update: {
          value: String(limit),
          updatedBy: user?.id ? String(user.id) : null,
        },
        create: {
          key: 'nb_hub_new_cp_limit',
          value: String(limit),
          description: 'Number of newest onboarded CPs shown in NB Hub New CP tab',
          updatedBy: user?.id ? String(user.id) : null,
        },
      });
      res.json(ok({ limit }));
    } catch (err: any) {
      console.error('[HubController.setNewCpLimit]', err);
      res.status(500).json(fail(err.message || 'Failed to update New CP limit'));
    }
  },
};
