import { Request, Response } from 'express';
import * as path from 'path';
import * as fs from 'fs';
import { crmService } from './crm.service';
import { ok, fail } from '../../utils/response';
import { CLIENT_PORTAL_HTML } from './client-portal.template';
import { isAdminRole } from '../auth/permissions-map';
import { buildBookingFormPdf } from './booking-form.export';
import {
  DEFAULT_BROCHURE_PDF_BASE64,
  BOTBIZ_LEGACY_TOWER_PDF,
  CLOUDINARY_NB_FINSERVE_PDF,
  CLOUDINARY_DEFAULT_IMAGE,
} from './default-brochure';

function getScope(req: Request): string {
  const fromParam = (req.query?.scope || req.body?.scope || req.headers['x-crm-scope'] || '').toString().toUpperCase().trim();
  if (fromParam === 'NB_FINSERVE') return 'NB_FINSERVE';
  return (req as any).crmScope || 'NB_DEVELOPER';
}

export const crmController = {
  // Projects
  async getProjects(req: Request, res: Response) {
    try {
      const projects = await crmService.getProjects(getScope(req));
      res.json(ok(projects));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch projects'));
    }
  },

  async createProject(req: Request, res: Response) {
    try {
      const project = await crmService.createProject(req.body, getScope(req));
      res.json(ok(project));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to create project'));
    }
  },

  async updateProject(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const project = await crmService.updateProject(id, req.body);
      res.json(ok(project));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update project'));
    }
  },

  async deleteProject(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const result = await crmService.deleteProject(id);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to delete project'));
    }
  },

  // Campaigns
  async getCampaigns(req: Request, res: Response) {
    try {
      const module = (req.query.module as string) || 'PRE_SALES';
      const projectId = req.query.projectId as string | undefined;
      const campaigns = await crmService.getCampaigns(module, projectId, getScope(req));
      res.json(ok(campaigns));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch campaigns'));
    }
  },

  async getCampaignAllocation(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const stats = await crmService.getCampaignAllocation(id);
      res.json(ok(stats));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to fetch campaign allocation'));
    }
  },

  async createCampaign(req: Request, res: Response) {
    try {
      const campaign = await crmService.createCampaign(req.body, getScope(req));
      res.json(ok(campaign));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to create campaign'));
    }
  },

  async updateCampaign(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const campaign = await crmService.updateCampaign(id, req.body);
      res.json(ok(campaign));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update campaign'));
    }
  },

  async deleteCampaign(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const result = await crmService.deleteCampaign(id);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to delete campaign'));
    }
  },

  async testCampaignWebhook(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const result = await crmService.testCampaignWebhook(id);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to test campaign webhook'));
    }
  },

  async handleCampaignWebhookVerification(req: Request, res: Response) {
    const mode = req.query['hub.mode'];
    const challenge = req.query['hub.challenge'];

    if (mode === 'subscribe' && challenge) {
      return res.status(200).send(challenge);
    }
    res.status(200).json({ status: 'ok', message: 'NB CRM Webhook endpoint is active' });
  },

  async handleCampaignWebhook(req: Request, res: Response) {
    try {
      const token = String(req.params.token);
      const payload = { ...req.body, ...req.query };
      const { runWithTenantPrisma } = await import('../../config/prisma');
      const { findIsolatedTenantByProbe } = await import('../../config/tenantDb');
      const { prisma } = await import('../../config/prisma');
      const existsHere = await prisma.crmCampaign.findFirst({
        where: { OR: [{ webhookToken: token }, { id: token }] },
        select: { id: true },
      }).catch(() => null);
      const run = () => crmService.handleCampaignWebhook(token, payload);
      let result;
      if (existsHere) {
        result = await run();
      } else {
        const match = await findIsolatedTenantByProbe(async (client) => {
          const row = await client.crmCampaign.findFirst({
            where: { OR: [{ webhookToken: token }, { id: token }] },
            select: { id: true },
          });
          return Boolean(row);
        });
        result = match ? await runWithTenantPrisma(match.client, run) : await run();
      }
      res.json(result);
    } catch (err: any) {
      res.status(400).json({ status: 'error', message: err.message || 'Failed to process campaign webhook' });
    }
  },

  async toggleColumnVisibility(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const isVisible = req.body.isVisibleInTable !== false;
      const updated = await crmService.toggleColumnVisibility(id, isVisible);
      res.json(ok(updated));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to toggle column visibility'));
    }
  },

  async mergeColumns(req: Request, res: Response) {
    try {
      const result = await crmService.mergeColumns(req.body);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to merge columns'));
    }
  },

  // Columns
  async getColumns(req: Request, res: Response) {
    try {
      const module = (req.query.module as string) || 'PRE_SALES';
      const campaignId = req.query.campaignId as string | undefined;
      const cols = await crmService.getColumns(module, campaignId, getScope(req));
      res.json(ok(cols));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch columns'));
    }
  },

  async createColumn(req: Request, res: Response) {
    try {
      const col = await crmService.createColumn(req.body, getScope(req));
      res.json(ok(col));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to create column'));
    }
  },

  async updateColumn(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const col = await crmService.updateColumn(id, req.body);
      res.json(ok(col));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update column'));
    }
  },

  async deleteColumn(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const result = await crmService.deleteColumn(id);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to delete column'));
    }
  },

  // Leads
  async getHubAdminStatus(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const { hubAdminsService } = await import('../hub/hub-admins.service');
      const profiles = await hubAdminsService.getHubAdminProfilesForUser(authUser);
      const role = String(authUser?.roleName || authUser?.role || '').toUpperCase().replace(/[\s_-]+/g, '');
      const isSystemAdmin =
        authUser?.companyAdminGranted === true ||
        ['SUPERADMIN', 'ADMIN', 'SYSTEMADMIN', 'SYSTEMADMINISTRATOR', 'ITADMIN', 'COMPANYADMIN'].includes(role);
      res.json(ok({
        isHubPartnerAdmin: !isSystemAdmin && profiles.length > 0,
        profiles: isSystemAdmin ? [] : profiles,
      }));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to resolve Hub admin status'));
    }
  },

  async getLeads(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const roleName =
        authUser?.roleName ||
        authUser?.role?.name ||
        (typeof authUser?.role === 'string' ? authUser.role : undefined);
      const leads = await crmService.getLeads({
        projectId: req.query.projectId as string,
        campaignId: req.query.campaignId as string,
        status: req.query.status as string,
        search: req.query.search as string,
        assignedToId: req.query.assignedToId ? parseInt(req.query.assignedToId as string, 10) : undefined,
        telecallerId: req.query.telecallerId ? parseInt(req.query.telecallerId as string, 10) : undefined,
        leadFlow: req.query.leadFlow as string,
        userRole: roleName,
        companyAdminGranted: authUser?.companyAdminGranted === true,
        userEmployeeId: authUser?.employeeId,
        userId: authUser?.id,
        userEmail: authUser?.email,
        userEmployeeCode: authUser?.employeeCode,
        userPermissions: authUser?.permissions,
        page: req.query.page ? parseInt(req.query.page as string, 10) : 1,
        limit: req.query.limit ? parseInt(req.query.limit as string, 10) : 2000,
        scope: getScope(req),
        inWaitingQueue: req.query.inWaitingQueue === 'true' || req.query.status === 'WL' || req.query.status === 'WAITING_LIST',
        fromDate: (req.query.fromDate || req.query.startDate) as string,
        toDate: (req.query.toDate || req.query.endDate) as string,
      });
      res.json(ok(leads));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch leads'));
    }
  },

  async getLeadMine(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const roleName =
        authUser?.roleName ||
        authUser?.role?.name ||
        (typeof authUser?.role === 'string' ? authUser.role : undefined);
      const data = await crmService.getLeadMineData({
        scope: getScope(req),
        search: req.query.search as string,
        status: req.query.status as string,
        binStatus: req.query.binStatus as string,
        campaignId: req.query.campaignId as string,
        leadSource: req.query.leadSource as string,
        prospect: req.query.prospect as string,
        telecallerId: req.query.telecallerId ? parseInt(req.query.telecallerId as string, 10) : undefined,
        fromDate: (req.query.fromDate || req.query.startDate) as string,
        toDate: (req.query.toDate || req.query.endDate) as string,
        page: req.query.page ? parseInt(req.query.page as string, 10) : 1,
        limit: req.query.limit ? parseInt(req.query.limit as string, 10) : 100,
        userRole: roleName,
        userPermissions: authUser?.permissions,
      });
      res.json(ok(data));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch Lead Mine data'));
    }
  },

  async getLeadById(req: Request, res: Response) {
    try {
      const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
      const authUser = (req as any).user;
      const roleName =
        authUser?.roleName ||
        authUser?.role?.name ||
        (typeof authUser?.role === 'string' ? authUser.role : undefined);
      const lead = await crmService.getLeadById(String(id), {
        role: roleName,
        companyAdminGranted: authUser?.companyAdminGranted === true,
        permissions: authUser?.permissions,
        employeeId: authUser?.employeeId != null ? Number(authUser.employeeId) : null,
        userId: authUser?.id,
        email: authUser?.email,
        employeeCode: authUser?.employeeCode,
      });
      res.json(ok(lead));
    } catch (err: any) {
      res.status(err.message?.includes('not found') ? 404 : 500).json(fail(err.message || 'Failed to fetch lead'));
    }
  },

  async exportLeadsExcel(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const roleName =
        authUser?.roleName ||
        authUser?.role?.name ||
        (typeof authUser?.role === 'string' ? authUser.role : undefined);
      const buffer = await crmService.exportLeadsExcel({
        projectId: req.query.projectId as string,
        campaignId: req.query.campaignId as string,
        status: req.query.status as string,
        search: req.query.search as string,
        assignedToId: req.query.assignedToId ? parseInt(req.query.assignedToId as string, 10) : undefined,
        telecallerId: req.query.telecallerId ? parseInt(req.query.telecallerId as string, 10) : undefined,
        leadFlow: req.query.leadFlow as string,
        userRole: roleName,
        companyAdminGranted: authUser?.companyAdminGranted === true,
        userEmployeeId: authUser?.employeeId,
        userId: authUser?.id,
        userEmail: authUser?.email,
        userEmployeeCode: authUser?.employeeCode,
        userPermissions: authUser?.permissions,
        scope: getScope(req),
        fromDate: (req.query.fromDate || req.query.startDate) as string,
        toDate: (req.query.toDate || req.query.endDate) as string,
        includeFollowUps: req.query.includeFollowUps === 'true' || (req.query.includeFollowUps as any) === true,
      });

      const dateTag = new Date().toISOString().split('T')[0];
      res.setHeader('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      res.setHeader('Content-Disposition', `attachment; filename="leads_export_${dateTag}.xlsx"`);
      res.send(buffer);
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to export leads to Excel'));
    }
  },

  async createLead(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const explicitTelecallerId = req.body.telecallerId
        ? Number(req.body.telecallerId)
        : undefined;

      const lead = await crmService.createLead(
        req.body,
        authUser?.id,
        explicitTelecallerId,
        getScope(req),
        authUser?.subOrganization,
        authUser?.employeeId != null ? Number(authUser.employeeId) : undefined,
      );
      res.json(ok(lead));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to create lead'));
    }
  },

  async previewExcelImport(req: Request, res: Response) {
    try {
      if (!req.file || !req.file.buffer) {
        return res.status(400).json(fail('No Excel file uploaded'));
      }
      const campaignId = (req.body.campaignId || req.query.campaignId) as string | undefined;
      const sheetName = (req.body.sheetName || req.query.sheetName) as string | undefined;
      const allocatedHeader = req.body.allocatedHeader ? String(req.body.allocatedHeader).trim() : undefined;
      const assignedHeader = req.body.assignedHeader ? String(req.body.assignedHeader).trim() : undefined;

      const preview = await crmService.previewExcelLeads(
        req.file.buffer,
        campaignId,
        getScope(req),
        { sheetName, allocatedHeader, assignedHeader },
      );
      res.json(ok(preview));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to preview Excel file'));
    }
  },

  async importExcel(req: Request, res: Response) {
    try {
      if (!req.file || !req.file.buffer) {
        return res.status(400).json(fail('No Excel file uploaded'));
      }
      const authUser = (req as any).user;
      const isAdmin = isAdminRole(authUser?.roleName || authUser?.role);
      const campaignId = (req.body.campaignId || req.query.campaignId) as string | undefined;
      const sheetName = (req.body.sheetName || req.query.sheetName) as string | undefined;
      const allocatedHeader = req.body.allocatedHeader ? String(req.body.allocatedHeader).trim() : undefined;
      const assignedHeader = req.body.assignedHeader ? String(req.body.assignedHeader).trim() : undefined;
      const assignmentMode = (req.body.assignmentMode || 'ROUND_ROBIN') as 'SPECIFIC' | 'ROUND_ROBIN' | 'UNASSIGNED';

      let assignedTelecallerIds: number[] | undefined = undefined;
      if (req.body.assignedTelecallerIds) {
        try {
          const parsed = typeof req.body.assignedTelecallerIds === 'string'
            ? JSON.parse(req.body.assignedTelecallerIds)
            : req.body.assignedTelecallerIds;
          if (Array.isArray(parsed)) {
            assignedTelecallerIds = parsed.map(Number).filter((n) => !isNaN(n) && n > 0);
          }
        } catch (_) {}
      }

      let selectedHeaders: string[] | undefined = undefined;
      if (req.body.selectedHeaders) {
        try {
          const parsed = typeof req.body.selectedHeaders === 'string'
            ? JSON.parse(req.body.selectedHeaders)
            : req.body.selectedHeaders;
          if (Array.isArray(parsed)) {
            selectedHeaders = parsed.map(String).map((s) => s.trim()).filter(Boolean);
          }
        } catch (_) {}
      }

      let excludedRowNumbers: number[] | undefined = undefined;
      if (req.body.excludedRowNumbers) {
        try {
          const parsed = typeof req.body.excludedRowNumbers === 'string'
            ? JSON.parse(req.body.excludedRowNumbers)
            : req.body.excludedRowNumbers;
          if (Array.isArray(parsed)) {
            excludedRowNumbers = parsed.map(Number).filter((n) => !isNaN(n) && n > 0);
          }
        } catch (_) {}
      }

      let keepRowNumbers: number[] | undefined = undefined;
      if (req.body.keepRowNumbers) {
        try {
          const parsed = typeof req.body.keepRowNumbers === 'string'
            ? JSON.parse(req.body.keepRowNumbers)
            : req.body.keepRowNumbers;
          if (Array.isArray(parsed)) {
            keepRowNumbers = parsed.map(Number).filter((n) => !isNaN(n) && n > 0);
          }
        } catch (_) {}
      }

      let updateRowNumbers: number[] | undefined = undefined;
      if (req.body.updateRowNumbers) {
        try {
          const parsed = typeof req.body.updateRowNumbers === 'string'
            ? JSON.parse(req.body.updateRowNumbers)
            : req.body.updateRowNumbers;
          if (Array.isArray(parsed)) {
            updateRowNumbers = parsed.map(Number).filter((n) => !isNaN(n) && n > 0);
          }
        } catch (_) {}
      }

      const explicitTelecallerId = req.body.telecallerId
        ? Number(req.body.telecallerId)
        : (isAdmin ? undefined : authUser?.employeeId);

      const skipDuplicates = req.body.skipDuplicates !== false &&
        req.body.skipDuplicates !== 'false' &&
        req.body.skipDuplicates !== 0;

      const scheduleFollowUps = req.body.scheduleFollowUps !== false &&
        req.body.scheduleFollowUps !== 'false' &&
        req.body.scheduleFollowUps !== 0 &&
        req.body.scheduleFollowUps !== '0';

      let customFollowUps: any[] | undefined = undefined;
      if (req.body.customFollowUps) {
        try {
          const parsed = typeof req.body.customFollowUps === 'string'
            ? JSON.parse(req.body.customFollowUps)
            : req.body.customFollowUps;
          if (Array.isArray(parsed)) {
            customFollowUps = parsed;
          }
        } catch (_) {}
      }

      const result = await crmService.importExcelLeads(
        req.file.buffer,
        authUser?.id,
        explicitTelecallerId,
        campaignId,
        getScope(req),
        authUser?.subOrganization,
        {
          assignmentMode,
          assignedTelecallerIds,
          skipDuplicates,
          fileName: req.file.originalname || req.file.filename,
          sheetName,
          allocatedHeader,
          assignedHeader,
          selectedHeaders,
          excludedRowNumbers,
          keepRowNumbers,
          updateRowNumbers,
          scheduleFollowUps,
          customFollowUps,
        },
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to import Excel leads'));
    }
  },

  async bulkMoveLeadsToBin(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const ids = Array.isArray(req.body?.ids)
        ? req.body.ids
        : Array.isArray(req.body?.leadIds)
          ? req.body.leadIds
          : [];
      const result = await crmService.bulkMoveLeadsToBin(ids, {
        userId: authUser?.id,
        employeeId: authUser?.employeeId,
        role: authUser?.roleName || authUser?.role?.name || authUser?.role,
      });
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to bulk delete leads'));
    }
  },

  async bulkMoveLeadsToCampaign(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const ids = Array.isArray(req.body?.leadIds)
        ? req.body.leadIds
        : Array.isArray(req.body?.ids)
          ? req.body.ids
          : [];
      const targetCampaignId = String(req.body?.targetCampaignId || '').trim();
      const preserveAllocation = req.body?.preserveAllocation !== false;
      const syncColumns = req.body?.syncColumns !== false;
      const remarks = req.body?.remarks ? String(req.body.remarks).trim() : undefined;
      const reason = req.body?.reason ? String(req.body.reason).trim() : undefined;
      const result = await crmService.bulkMoveLeadsToCampaign(
        {
          leadIds: ids,
          targetCampaignId,
          preserveAllocation,
          syncColumns,
          remarks,
          reason,
        },
        {
          userId: authUser?.id,
          employeeId: authUser?.employeeId,
          role: authUser?.roleName || authUser?.role?.name || authUser?.role,
          name: authUser?.name || authUser?.username,
        },
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to move leads to campaign'));
    }
  },

  async getCpDealsClosedBy(req: Request, res: Response) {
    try {
      const data = await crmService.getCpDealsClosedBy(getScope(req));
      res.json(ok(data));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to load CP deals closed by setting'));
    }
  },

  async setCpDealsClosedBy(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const rawId = req.body?.employeeId;
      const employeeId =
        rawId != null && String(rawId).trim() !== '' && Number.isFinite(Number(rawId))
          ? Number(rawId)
          : null;
      const employeeName = req.body?.employeeName ? String(req.body.employeeName).trim() : null;
      const data = await crmService.setCpDealsClosedBy(
        { employeeId, employeeName },
        authUser?.id,
        getScope(req),
      );
      res.json(ok(data));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to save CP deals closed by setting'));
    }
  },

  async updateLeadClosedBy(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const leadId = String(req.params.id || '').trim();
      const rawId = req.body?.employeeId;
      const employeeId =
        rawId != null && String(rawId).trim() !== '' && Number.isFinite(Number(rawId))
          ? Number(rawId)
          : null;
      const closedByName = req.body?.closedByName ? String(req.body.closedByName).trim() : null;
      const reason = req.body?.reason ? String(req.body.reason).trim() : undefined;
      const updated = await crmService.updateLeadClosedBy(
        leadId,
        { employeeId, closedByName, reason },
        {
          userId: authUser?.id,
          employeeId: authUser?.employeeId,
          role: authUser?.roleName || authUser?.role?.name || authUser?.role,
          companyAdminGranted: authUser?.companyAdminGranted === true,
          name: authUser?.name || authUser?.username,
        },
      );
      res.json(ok(updated));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update lead Closed By'));
    }
  },

  async revertExcelImportBatch(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const importBatchId = String(req.body?.importBatchId || req.params?.batchId || '');
      const result = await crmService.revertExcelImportBatch(
        importBatchId,
        {
          userId: authUser?.id,
          employeeId: authUser?.employeeId,
          role: authUser?.roleName || authUser?.role?.name || authUser?.role,
        },
        getScope(req),
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to revert Excel import'));
    }
  },

  async listExcelImportBatches(req: Request, res: Response) {
    try {
      const limit = req.query.limit ? Number(req.query.limit) : 20;
      const result = await crmService.listExcelImportBatches(getScope(req), limit);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to list Excel import batches'));
    }
  },

  async checkPhone(req: Request, res: Response) {
    try {
      const phone = String(req.query.phone || req.body.phone || '');
      const countryCode = String(req.query.countryCode || req.body.countryCode || '');
      const scope = (req.query.scope as string) || getScope(req);
      const result = await crmService.checkPhone(phone, scope, countryCode);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to check phone duplicate'));
    }
  },

  async searchVisitorDeskMatches(req: Request, res: Response) {
    try {
      const q = String(req.query.q || '');
      const rows = await crmService.searchVisitorDeskMatches(q);
      res.json(ok(rows));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to search Visitor Desk entries'));
    }
  },

  async mergeLeads(req: Request, res: Response) {
    try {
      const { primaryLeadId, duplicateLeadId, remarks } = req.body;
      const authUser = (req as any).user;
      const result = await crmService.mergeLeads(
        primaryLeadId,
        duplicateLeadId,
        { userId: authUser?.id, employeeId: authUser?.employeeId },
        remarks,
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to merge leads'));
    }
  },

  async transferLead(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const { targetTelecallerId, remarks } = req.body;
      if (!targetTelecallerId || isNaN(Number(targetTelecallerId))) {
        return res.status(400).json(fail('Target telecaller ID is required'));
      }
      const authUser = (req as any).user;
      const role = String(authUser?.roleName || authUser?.role?.name || (typeof authUser?.role === 'string' ? authUser?.role : '')).toUpperCase();
      const perms = authUser?.permissions ?? {};
      const hasActions = (key: string) =>
        Array.isArray(perms[key]) &&
        (perms[key] as string[]).some((a) => a === 'READ' || a === 'WRITE' || a === 'APPROVE');
      const canTransfer =
        isAdminRole(role) ||
        hasActions('CRM_LEAD_TRANSFER') ||
        hasActions('CRM_TRANSFER_LEADS') ||
        hasActions('CRM');
      if (!canTransfer) {
        return res.status(403).json(fail('You do not have permission to transfer leads. Contact your administrator.'));
      }
      const userContext = {
        userId: authUser?.id,
        employeeId: authUser?.employeeId,
        role: authUser?.roleName || authUser?.role?.name || (typeof authUser?.role === 'string' ? authUser?.role : ''),
        username: authUser?.username,
      };
      const result = await crmService.transferLead(
        id,
        Number(targetTelecallerId),
        remarks,
        userContext,
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to transfer lead'));
    }
  },

  async bulkTransferLeads(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const role = String(
        authUser?.roleName ||
          authUser?.role?.name ||
          (typeof authUser?.role === 'string' ? authUser?.role : ''),
      );
      const roleUpper = String(role || '').toUpperCase();
      const roleCompact = roleUpper.replace(/[\s_-]+/g, '');
      const perms = authUser?.permissions ?? {};
      const hasActions = (key: string) =>
        Array.isArray(perms[key]) &&
        (perms[key] as string[]).some((a) => a === 'READ' || a === 'WRITE' || a === 'APPROVE');
      const bulkAdmin =
        isAdminRole(role) ||
        hasActions('CRM_LEAD_TRANSFER') ||
        hasActions('CRM') ||
        ['ADMIN', 'SUPER_ADMIN', 'SUPERADMIN', 'SYSTEM_ADMIN', 'SYSTEMADMIN', 'ITADMIN'].some(
          (r) => roleUpper === r || roleCompact === r.replace(/_/g, '') || roleUpper.includes(r),
        );
      if (!bulkAdmin) {
        return res.status(403).json(fail('Bulk lead transfer requires CRM_LEAD_TRANSFER (or CRM) permission.'));
      }
      const { leadIds, targetTelecallerId, remarks } = req.body || {};
      if (!Array.isArray(leadIds) || leadIds.length === 0) {
        return res.status(400).json(fail('leadIds array is required'));
      }
      if (!targetTelecallerId || isNaN(Number(targetTelecallerId))) {
        return res.status(400).json(fail('Target telecaller ID is required'));
      }
      const userContext = {
        userId: authUser?.id,
        employeeId: authUser?.employeeId,
        role: authUser?.roleName || authUser?.role?.name || (typeof authUser?.role === 'string' ? authUser?.role : ''),
        username: authUser?.username,
      };
      const result = await crmService.bulkTransferLeads(
        leadIds.map((id: any) => String(id)),
        Number(targetTelecallerId),
        remarks,
        userContext,
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to bulk transfer leads'));
    }
  },

  async updateLeadStatus(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const {
        status,
        scheduledDate,
        scheduledTime,
        remarks,
        assignedToId,
        notInterestedReason,
        notInterestedRemark,
        scheduledVisitAt,
        prospect,
      } = req.body;
      const authUser = (req as any).user;

      const updated = await crmService.updateLeadStatus(
        id,
        status,
        {
          scheduledDate,
          scheduledTime,
          remarks,
          assignedToId,
          notInterestedReason,
          notInterestedRemark,
          scheduledVisitAt,
          prospect,
        },
        {
          userId: authUser?.id,
          employeeId: authUser?.employeeId,
          role: authUser?.role,
          companyAdminGranted: authUser?.companyAdminGranted === true,
        },
      );
      res.json(ok(updated));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update lead status'));
    }
  },

  async visitorLookup(req: Request, res: Response) {
    try {
      const phone = String(req.query.phone || '');
      const authUser = (req as any).user;
      const result = await crmService.visitorLookup(phone, {
        employeeId: authUser?.employeeId,
        role: authUser?.role,
      });
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to lookup visitor'));
    }
  },

  async visitorCheckin(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const result = await crmService.visitorCheckin(req.body, {
        userId: authUser?.id,
        employeeId: authUser?.employeeId,
        role: authUser?.role,
      });
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to check-in visitor'));
    }
  },

  async transferLeadToCp(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const authUser = (req as any).user;
      const { prisma } = await import('../../config/prisma');
      const { hubAdminsService, normalizePartnerRole } = await import('../hub/hub-admins.service');
      const leadRow = await prisma.crmLead.findUnique({
        where: { id },
        select: { leadSource: true, hubPartnerId: true, customFields: true },
      });
      const cf = (leadRow?.customFields as Record<string, any>) || {};
      const partnerRole =
        normalizePartnerRole(cf.partnerRole || leadRow?.leadSource) ||
        (leadRow?.hubPartnerId ? 'CP' : null) ||
        'CP';
      const allowed = await hubAdminsService.isPartnerRoleAdmin(authUser, partnerRole);
      if (!allowed) {
        return res.status(403).json(fail(`Only ${partnerRole} Admin can transfer ${partnerRole} leads.`));
      }
      const result = await crmService.transferLeadToCp(id, req.body, {
        userId: authUser?.id,
        employeeId: authUser?.employeeId,
        role: authUser?.role,
      });
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to transfer lead to Channel Partner'));
    }
  },

  async addLeadComment(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const authUser = (req as any).user;
      const text = String(req.body?.comment ?? req.body?.text ?? req.body?.remarks ?? '').trim();
      if (!text) return res.status(400).json(fail('Comment text is required'));
      const result = await crmService.addLeadComment(id, text, {
        userId: authUser?.id,
        employeeId: authUser?.employeeId != null ? Number(authUser.employeeId) : undefined,
        authorName: authUser?.fullName || authUser?.name || authUser?.username,
      });
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to add comment'));
    }
  },

  async updateLead(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const authUser = (req as any).user;
      const updated = await crmService.updateLead(id, req.body, {
        userId: authUser?.id,
        employeeId: authUser?.employeeId,
        role: authUser?.role,
        companyAdminGranted: authUser?.companyAdminGranted === true,
      });
      res.json(ok(updated));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update lead'));
    }
  },

  async updateLeadProspect(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const authUser = (req as any).user;
      const updated = await crmService.updateLeadProspect(id, req.body?.prospect, {
        userId: authUser?.id,
        employeeId: authUser?.employeeId,
        role: authUser?.role,
      }, req.body?.source || 'CALL');
      res.json(ok(updated));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update prospect'));
    }
  },

  async getLeadProspectHistory(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const history = await crmService.getLeadProspectHistory(id);
      res.json(ok(history));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to load prospect history'));
    }
  },

  async moveToBin(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const authUser = (req as any).user;
      const result = await crmService.moveToBin(id, {
        userId: authUser?.id,
        employeeId: authUser?.employeeId,
        role: authUser?.role,
        companyAdminGranted: authUser?.companyAdminGranted === true,
      });
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to move lead to bin'));
    }
  },

  async restoreFromBin(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const result = await crmService.restoreFromBin(id);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to restore lead from bin'));
    }
  },

  async bulkRestoreFromBin(req: Request, res: Response) {
    try {
      const leadIds = Array.isArray(req.body?.leadIds)
        ? req.body.leadIds
        : Array.isArray(req.body?.ids)
          ? req.body.ids
          : [];
      const result = await crmService.bulkRestoreFromBin(leadIds.map((id: any) => String(id)));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to bulk restore leads'));
    }
  },

  async permanentlyDeleteFromBin(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const result = await crmService.permanentlyDeleteFromBin(id, getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to permanently delete lead'));
    }
  },

  async bulkPermanentlyDeleteFromBin(req: Request, res: Response) {
    try {
      const leadIds = Array.isArray(req.body?.leadIds)
        ? req.body.leadIds
        : Array.isArray(req.body?.ids)
          ? req.body.ids
          : [];
      const result = await crmService.bulkPermanentlyDeleteFromBin(
        leadIds.map((id: any) => String(id)),
        getScope(req),
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to permanently delete leads'));
    }
  },

  async getBin(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const module = (req.query.module as string) || 'PRE_SALES';
      const items = await crmService.getBinLeads(module, getScope(req), {
        role: authUser?.role,
        permissions: authUser?.permissions,
      });
      res.json(ok(items));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch bin leads'));
    }
  },

  // Follow-ups
  async getFollowUps(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const followUps = await crmService.getFollowUps({
        leadId: req.query.leadId as string,
        filter: req.query.filter as any,
        date: req.query.date as string,
        scope: getScope(req),
        userContext: authUser ? {
          userId: authUser.id,
          employeeId: authUser.employeeId,
          role: authUser.role,
          permissions: authUser.permissions,
        } : undefined,
      });
      res.json(ok(followUps));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch follow-ups'));
    }
  },

  async createFollowUp(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const followUp = await crmService.createFollowUp(req.body, authUser?.id);
      res.json(ok(followUp));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to schedule follow-up'));
    }
  },

  async completeFollowUp(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const { remarks } = req.body;
      const updated = await crmService.completeFollowUp(id, remarks);
      res.json(ok(updated));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to complete follow-up'));
    }
  },

  async snoozeFollowUp(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const minutes = Number(req.body?.minutes ?? 10);
      const updated = await crmService.snoozeFollowUp(id, minutes);
      res.json(ok(updated));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to snooze follow-up'));
    }
  },

  async getDueFollowUpReminders(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const role = String(authUser?.role || '').toUpperCase();
      const isAdmin = ['ADMIN', 'SUPER_ADMIN', 'SYSTEM_ADMIN', 'DIRECTOR'].includes(role);
      const due = await crmService.getDueFollowUpReminders({
        employeeId: authUser?.employeeId ?? null,
        scope: getScope(req),
        isAdmin,
        role: authUser?.roleName || authUser?.role,
        permissions: authUser?.permissions,
      });
      res.json(ok(due));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch due follow-up reminders'));
    }
  },

  // Settings & Telephony
  async getSettings(req: Request, res: Response) {
    try {
      const settings = await crmService.getSettings(getScope(req));
      res.json(ok(settings));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch CRM settings'));
    }
  },

  async updateSettings(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const settings = await crmService.updateSettings(req.body, authUser?.id, getScope(req));
      res.json(ok(settings));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update CRM settings'));
    }
  },

  async listTelecallerTelephony(req: Request, res: Response) {
    try {
      const data = await crmService.listTelecallerTelephony(getScope(req));
      res.json(ok(data));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to list telecaller telephony'));
    }
  },

  async upsertTelecallerTelephony(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const employeeId = parseInt(String(req.params.employeeId), 10);
      const data = await crmService.upsertTelecallerTelephony(
        employeeId,
        req.body ?? {},
        authUser?.id,
        getScope(req),
      );
      res.json(ok(data));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to save telecaller telephony'));
    }
  },

  async clickToCall(req: Request, res: Response) {
    try {
      const { leadId, agentId, customerNumber } = req.body;
      const authUser = (req as any).user;
      const result = await crmService.clickToCall(leadId, agentId, authUser, customerNumber);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to initiate click-to-call'));
    }
  },

  async getKpiMetrics(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const metrics = await crmService.getKpiMetrics(
        req.query.projectId as string | undefined,
        req.query.campaignId as string | undefined,
        getScope(req),
        authUser?.role,
        authUser?.employeeId,
        authUser?.id,
        req.query.date as string | undefined,
      );
      res.json(ok(metrics));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch KPI metrics'));
    }
  },

  async getSalesUsers(req: Request, res: Response) {
    try {
      const users = await crmService.getSalesUsers({
        telecallersOnly: req.query.telecallersOnly as string,
      });
      res.json(ok(users));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch sales users'));
    }
  },

  async handleTelephonyWebhook(req: Request, res: Response) {
    try {
      console.log('[9ANCE WEBHOOK RECEIVED]:', JSON.stringify({ body: req.body, query: req.query }, null, 2));
      const payload = { ...req.body, ...req.query };
      const { runWithTenantPrisma, isIsolatedTenantContext } = await import('../../config/prisma');
      const { findIsolatedTenantByProbe } = await import('../../config/tenantDb');
      const token = String(payload.webhook_token || payload.token || req.query.token || '').trim();
      const did = String(payload.did_number || payload.did || payload.DID || payload.virtual_number || '').trim();
      let result;
      if (!isIsolatedTenantContext() && (token || did)) {
        const match = await findIsolatedTenantByProbe(async (client) => {
          if (token) {
            const byToken = await client.crmSetting.findFirst({
              where: { value: token },
              select: { key: true },
            });
            if (byToken) return true;
          }
          if (did) {
            const byDid = await client.crmSetting.findFirst({
              where: { value: { contains: did } },
              select: { key: true },
            });
            if (byDid) return true;
          }
          return false;
        });
        result = match
          ? await runWithTenantPrisma(match.client, () => crmService.handleTelephonyWebhook(payload))
          : await crmService.handleTelephonyWebhook(payload);
      } else {
        result = await crmService.handleTelephonyWebhook(payload);
      }
      console.log('[9ANCE WEBHOOK RESULT]:', result);
      res.json(result);
    } catch (err: any) {
      console.error('[9ANCE WEBHOOK ERROR]:', err);
      res.status(400).json({ status: 'error', message: err.message || 'Webhook processing failed' });
    }
  },

  async testNineanceConnection(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.testConnection(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || '9ance connection test failed'));
    }
  },

  async activateNineance(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const authUser = (req as any).user;
      if (req.body && Object.keys(req.body).length) {
        await telephonyService.saveNineanceCredentials(req.body, authUser?.id, getScope(req));
      }
      const result = await telephonyService.activate(getScope(req), authUser?.id);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to activate 9ance telephony'));
    }
  },

  async listNineanceAgents(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.listAgents(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to list agents'));
    }
  },

  async syncNineanceAgents(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.syncAgents(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to sync agents'));
    }
  },

  async assignNineanceAgent(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const authUser = (req as any).user;
      const result = await telephonyService.assignAgent(
        String(req.params.id),
        req.body ?? {},
        getScope(req),
        authUser?.id,
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to assign agent'));
    }
  },

  async setNineanceAgentStatus(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.setAgentStatus(
        String(req.params.id),
        String(req.body?.status || 'ready'),
        req.body?.break_type,
        getScope(req),
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to set agent status'));
    }
  },

  async listNineanceDids(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.listDids(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to list DIDs'));
    }
  },

  async syncNineanceDids(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.syncDids(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to sync DIDs'));
    }
  },

  async setNineanceDefaultDid(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const authUser = (req as any).user;
      const result = await telephonyService.setDefaultDid(
        String(req.params.id),
        getScope(req),
        authUser?.id,
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to set default DID'));
    }
  },

  async syncNineanceCalls(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.syncCallsFromNineance(getScope(req), req.body || req.query || {});
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to sync calls'));
    }
  },

  async getNineanceDialerConfig(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.getDialerConfig(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to load dialer config'));
    }
  },

  async getNineanceWsToken(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.getWsToken(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to get WS token'));
    }
  },

  async listNineanceLiveCalls(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.listLiveCalls(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to list live calls'));
    }
  },

  async matchNineancePhone(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const phone = String(req.query.phone || req.body?.phone || '');
      const result = await telephonyService.matchPhone(phone, getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Phone match failed'));
    }
  },

  async dispositionNineanceCall(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.dispositionCall(
        String(req.params.callId),
        req.body || {},
        getScope(req),
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to disposition call'));
    }
  },

  async listNineanceCampaigns(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.listCampaigns(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to list campaigns'));
    }
  },

  async createNineanceCampaign(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.createCampaign(req.body || {}, getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to create campaign'));
    }
  },

  async previewNineanceDialList(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.previewDialList(req.body || {}, getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to preview dial list'));
    }
  },

  async startNineanceCampaign(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.startCampaign(String(req.params.id), getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to start campaign'));
    }
  },

  async stopNineanceCampaign(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.stopCampaign(String(req.params.id), getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to stop campaign'));
    }
  },

  async nineanceCampaignReport(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.campaignReport(String(req.params.id), getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to get campaign report'));
    }
  },

  async listNineanceDispositions(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.listDispositions(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to list dispositions'));
    }
  },

  async nineanceAnalytics(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.agentAnalytics(
        getScope(req),
        req.query.date as string | undefined,
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to load analytics'));
    }
  },

  async nineanceProviderDashboard(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.providerDashboard(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to load telephony dashboard'));
    }
  },

  async createNineanceAgent(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.createAgent(req.body || {}, getScope(req));
      res.status(201).json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to create agent'));
    }
  },

  async deleteNineanceAgent(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      await telephonyService.deleteAgent(String(req.params.id), getScope(req));
      res.json(ok({ deleted: true }));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to delete agent'));
    }
  },

  async bulkAssignNineanceAgents(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const assignments = Array.isArray(req.body?.assignments)
        ? req.body.assignments
        : Array.isArray(req.body)
          ? req.body
          : [];
      const result = await telephonyService.bulkAssignAgents(assignments, getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to bulk-assign agents'));
    }
  },

  async getNineanceMyAgent(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.getMyAgent(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to load my agent'));
    }
  },

  async getNineanceMyAgentStatus(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.getMyAgentStatus(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to load agent status'));
    }
  },

  async setNineanceMyAgentStatus(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const status = String(req.body?.status || 'ready');
      const result = await telephonyService.setMyAgentStatus(
        status,
        req.body?.break_type,
        getScope(req),
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update agent status'));
    }
  },

  async getNineanceSoftphoneConfig(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.getSoftphoneConfig(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to load softphone config'));
    }
  },

  async getNineanceWebhookUrls(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.getWebhookUrls(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to load webhook URLs'));
    }
  },

  async listNineanceProviderConfigs(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.listProviderConfigs(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to list provider configs'));
    }
  },

  async createNineanceProviderConfig(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.createProviderConfig(req.body || {}, getScope(req));
      res.status(201).json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to create provider config'));
    }
  },

  async updateNineanceProviderConfig(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.updateProviderConfig(
        String(req.params.id),
        req.body || {},
        getScope(req),
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update provider config'));
    }
  },

  async deleteNineanceProviderConfig(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      await telephonyService.deleteProviderConfig(String(req.params.id), getScope(req));
      res.json(ok({ deleted: true }));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to delete provider config'));
    }
  },

  async enableNineanceProviderConfig(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.enableProviderConfig(String(req.params.id), getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to enable provider config'));
    }
  },

  async listNineanceCallGroups(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.listCallGroups(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to list call groups'));
    }
  },

  async createNineanceCallGroup(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.createCallGroup(req.body || {}, getScope(req));
      res.status(201).json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to create call group'));
    }
  },

  async nineanceTranscriptionCapability(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.transcriptionCapability(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to load transcription capability'));
    }
  },

  async getNineanceTranscriptionSettings(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.getTranscriptionSettings(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to load transcription settings'));
    }
  },

  async updateNineanceTranscriptionSettings(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.updateTranscriptionSettings(req.body || {}, getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update transcription settings'));
    }
  },

  async getNineanceRemoteConfig(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.getNineanceConfig(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to load remote config'));
    }
  },

  async updateNineanceRemoteConfig(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.updateNineanceConfig(req.body || {}, getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update remote config'));
    }
  },

  async deleteNineanceRemoteConfig(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      await telephonyService.deleteNineanceConfig(getScope(req));
      res.json(ok({ deleted: true }));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to delete remote config'));
    }
  },

  async listNineanceAuthProducts(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.listAuthProducts();
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to list auth products'));
    }
  },

  async createNineanceDisposition(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.createDisposition(req.body || {}, getScope(req));
      res.status(201).json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to create disposition'));
    }
  },

  async updateNineanceDisposition(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const result = await telephonyService.updateDisposition(
        String(req.params.id),
        req.body || {},
        getScope(req),
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update disposition'));
    }
  },

  async deleteNineanceDisposition(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      await telephonyService.deleteDisposition(String(req.params.id), getScope(req));
      res.json(ok({ deleted: true }));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to delete disposition'));
    }
  },

  async nineanceMyAnalytics(req: Request, res: Response) {
    try {
      const { telephonyService } = await import('./telephony.service');
      const date = req.query.date ? String(req.query.date) : undefined;
      const result = await telephonyService.myAnalytics(getScope(req), date);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to load my analytics'));
    }
  },

  async streamCallAudio(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      await crmService.streamCallAudio(id, req, res);
    } catch (err: any) {
      if (!res.headersSent) {
        res.status(404).json({ status: 'error', message: err.message || 'Recording not found' });
      }
    }
  },

  async getCallLogs(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const role =
        authUser?.roleName ||
        authUser?.role?.name ||
        (typeof authUser?.role === 'string' ? authUser?.role : '') ||
        '';
      const logs = await crmService.getCallLogs({
        ...(req.query as any),
        userRole: role,
        userEmployeeId: authUser?.employeeId != null ? Number(authUser.employeeId) : undefined,
        userPermissions: authUser?.permissions,
        scope: getScope(req),
      });
      res.json(ok(logs));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch call logs'));
    }
  },

  async updateCallLog(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      const log = await crmService.updateCallLog(id, req.body);
      res.json(ok(log));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update call log'));
    }
  },

  // WhatsApp Automation
  async getSmsUsage(req: Request, res: Response) {
    try {
      const { smsService } = await import('./sms.service');
      const usage = await smsService.getUsageSummary(getScope(req));
      res.json(ok(usage));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch SMS usage'));
    }
  },

  async getSmsConfig(req: Request, res: Response) {
    try {
      const { smsService } = await import('./sms.service');
      const config = await smsService.getConfig(getScope(req));
      res.json(ok(config));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch SMS configuration'));
    }
  },

  async updateSmsConfig(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const { smsService } = await import('./sms.service');
      const config = await smsService.updateConfig(req.body || {}, getScope(req), authUser?.id);
      res.json(ok(config));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update SMS configuration'));
    }
  },

  async sendTestSmsMessage(req: Request, res: Response) {
    try {
      const phone = String(req.body?.phone || '').trim();
      const message = String(req.body?.message || 'Test greeting from NB CRM via MSG91 SMS').trim();
      const templateId = req.body?.templateId ? String(req.body.templateId).trim() : undefined;
      if (!phone) return res.status(400).json(fail('Phone number is required'));
      const { smsService } = await import('./sms.service');
      const result = await smsService.sendSms({
        phone,
        message,
        event: 'TEST',
        templateId,
        scope: getScope(req),
      });
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to send test SMS'));
    }
  },

  async getSmsLogs(req: Request, res: Response) {
    try {
      const { smsService } = await import('./sms.service');
      const logs = await smsService.getLogs(getScope(req));
      res.json(ok(logs));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch SMS logs'));
    }
  },

  async getWhatsappConfig(req: Request, res: Response) {
    try {
      const config = await crmService.getWhatsappConfig(getScope(req));
      res.json(ok(config));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch WhatsApp configuration'));
    }
  },

  async updateWhatsappConfig(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const config = await crmService.updateWhatsappConfig(req.body, authUser?.id, getScope(req));
      res.json(ok(config));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update WhatsApp configuration'));
    }
  },

  async testWhatsappConnection(req: Request, res: Response) {
    try {
      const result = await crmService.testWhatsappConnection(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to test BotBiz WhatsApp connection'));
    }
  },

  async syncWhatsappTemplates(req: Request, res: Response) {
    try {
      const result = await crmService.syncWhatsappTemplates(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to sync templates from BotBiz'));
    }
  },

  async getWhatsappTemplates(req: Request, res: Response) {
    try {
      const result = await crmService.getWhatsappTemplates(getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch cached WhatsApp templates'));
    }
  },

  async checkWhatsappTemplateStatus(req: Request, res: Response) {
    try {
      const templateId = String(req.params.templateId);
      if (!templateId) return res.status(400).json(fail('Template ID is required'));
      const result = await crmService.checkWhatsappTemplateStatus(templateId, getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to check template status'));
    }
  },

  async retryWhatsappLog(req: Request, res: Response) {
    try {
      const logId = String(req.params.logId);
      if (!logId) return res.status(400).json(fail('Log ID is required'));
      const result = await crmService.retryWhatsappLog(logId, getScope(req));
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to retry WhatsApp message'));
    }
  },

  async sendTestWhatsappMessage(req: Request, res: Response) {
    try {
      const { phone, message, templateId } = req.body;
      if (!phone) return res.status(400).json(fail('Phone number is required'));
      const result = await crmService.sendTestWhatsappMessage(phone, message, templateId, getScope(req));
      if (!result.success) {
        return res.status(400).json(fail((result as any).error || (result as any).message || 'Failed to send test WhatsApp message'));
      }
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to send test WhatsApp message'));
    }
  },

  async getWhatsappLogs(req: Request, res: Response) {
    try {
      const limit = req.query.limit ? parseInt(String(req.query.limit), 10) : 50;
      const logs = await crmService.getWhatsappLogs(limit, getScope(req));
      res.json(ok(logs));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch WhatsApp logs'));
    }
  },

  async sendLeadWhatsapp(req: Request, res: Response) {
    try {
      const leadId = String(req.params.id);
      const result = await crmService.sendLeadWhatsapp(leadId, req.body);
      if (!result.success) {
        return res.status(400).json(fail((result as any).error || (result as any).message || 'Failed to send lead WhatsApp message'));
      }
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to send lead WhatsApp message'));
    }
  },

  async wipeRealEstatePreSalesData(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const empId = Number(authUser?.employeeId);
      const role = String(authUser?.roleName || authUser?.role?.name || (typeof authUser?.role === 'string' ? authUser?.role : '')).toUpperCase();
      const username = String(authUser?.username || '').toUpperCase();
      const isAllowed = empId === 1 && (
        role.includes('ITADMIN') ||
        role.includes('ADMIN') ||
        username.includes('ITADMIN') ||
        username === '1'
      );
      if (!isAllowed) {
        return res.status(403).json(fail('Forbidden: Clean CRM Data is only permitted for ITADMIN with employee code 1'));
      }
      const result = await crmService.wipeRealEstatePreSalesData();
      res.json(ok(result));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to clean Real Estate pre-sales data'));
    }
  },

  /** One-time: copy Capital loan JSON from lead.customFields into CrmLoan* tables. */
  async migrateFinserveLoanTables(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const empId = Number(authUser?.employeeId);
      const role = String(authUser?.roleName || authUser?.role?.name || (typeof authUser?.role === 'string' ? authUser?.role : '')).toUpperCase();
      const username = String(authUser?.username || '').toUpperCase();
      const isAllowed =
        empId === 1 &&
        (role.includes('ITADMIN') ||
          role.includes('ADMIN') ||
          username.includes('ITADMIN') ||
          username === '1');
      if (!isAllowed) {
        return res.status(403).json(fail('Forbidden: loan table migration is ITADMIN-only'));
      }
      const result = await crmService.migrateFinserveLoanTables();
      res.json(ok(result));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to migrate Finserve loan tables'));
    }
  },

  async servePublicBrochure(req: Request, res: Response) {
    try {
      const rawName = String(req.params.filename || req.query.name || 'legacy-tower.pdf').toLowerCase();
      const isFinserve = rawName.includes('finserve') || rawName.includes('loan');
      const isImage = rawName.endsWith('.jpg') || rawName.endsWith('.jpeg') || rawName.endsWith('.png');

      const safeFilename = isImage
        ? (isFinserve ? 'nb-finserve.jpg' : 'legacy-tower.jpg')
        : (isFinserve ? 'nb-finserve.pdf' : 'legacy-tower.pdf');

      // Check on local disk first
      const diskPaths = [
        path.join(process.cwd(), 'uploads', 'crm', 'brochures', safeFilename),
        path.join(process.cwd(), 'uploads', 'crm', safeFilename),
        path.join(process.cwd(), 'backend', 'uploads', 'crm', 'brochures', safeFilename),
        path.join(process.cwd(), 'backend', 'uploads', 'crm', safeFilename),
      ];

      for (const p of diskPaths) {
        if (fs.existsSync(p)) {
          const stats = fs.statSync(p);
          // If the file is on disk and has reasonable size (< 15MB), serve it directly
          if (stats.size > 0 && stats.size < 15 * 1024 * 1024) {
            const absPath = path.resolve(p);
            res.setHeader('Content-Type', isImage ? 'image/jpeg' : 'application/pdf');
            res.setHeader('Content-Length', String(stats.size));
            res.setHeader('Content-Disposition', `inline; filename="${safeFilename}"`);
            res.setHeader('Access-Control-Allow-Origin', '*');
            res.setHeader('Cache-Control', 'public, max-age=86400');
            return res.sendFile(absPath);
          }
        }
      }

      if (isImage) {
        // Redirect to verified Cloudinary image asset
        return res.redirect(302, CLOUDINARY_DEFAULT_IMAGE);
      }

      // Fast, lightweight, standard 13KB PDF brochure buffer with proper Content-Length and application/pdf headers
      const pdfBuffer = Buffer.from(DEFAULT_BROCHURE_PDF_BASE64, 'base64');
      res.setHeader('Content-Type', 'application/pdf');
      res.setHeader('Content-Length', String(pdfBuffer.length));
      res.setHeader('Content-Disposition', `inline; filename="${safeFilename}"`);
      res.setHeader('Access-Control-Allow-Origin', '*');
      res.setHeader('Cache-Control', 'public, max-age=86400');
      return res.status(200).send(pdfBuffer);
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to serve brochure'));
    }
  },

  async uploadBrochure(req: Request, res: Response) {
    try {
      if (!req.file) {
        return res.status(400).json(fail('No brochure file uploaded'));
      }
      const authUser = (req as any).user;
      const result = await crmService.uploadBrochure(req.file, authUser?.id);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to upload brochure'));
    }
  },

  async getVirtualBuilding(req: Request, res: Response) {
    try {
      const { projectId, towerId } = req.query as { projectId?: string; towerId?: string };
      if (!projectId || !towerId) {
        return res.status(400).json(fail('projectId and towerId query parameters are required'));
      }
      const authUser = (req as any).user;
      const roleName =
        authUser?.roleName ||
        authUser?.role?.name ||
        (typeof authUser?.role === 'string' ? authUser.role : undefined);
      const result = await crmService.getVirtualBuilding(projectId, towerId, (req as any).crmScope, {
        role: roleName,
        permissions: authUser?.permissions,
      });
      res.json(ok(result));
    } catch (err: any) {
      res.status(500).json(fail(err.message || 'Failed to fetch virtual building elevation'));
    }
  },

  async updateVirtualBuildingUnit(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const result = await crmService.updateVirtualBuildingUnit({
        ...req.body,
        updatedBy: authUser?.name || 'CRM User',
      });
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update unit'));
    }
  },

  // ---------------------------------------------------------------------------
  // Finserve Application Details & Client Portal
  // ---------------------------------------------------------------------------
  async updateLeadApplicationDetails(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const leadId = String(req.params.id);
      const result = await crmService.updateLeadApplicationDetails(
        leadId,
        req.body,
        authUser?.id,
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update application details'));
    }
  },

  async updateFinservePipeline(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const leadId = String(req.params.id);
      const result = await crmService.updateFinservePipeline(
        leadId,
        req.body,
        authUser?.name || authUser?.username || 'Staff',
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to update Finserve pipeline'));
    }
  },

  async addBankQuery(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const leadId = String(req.params.id);
      const result = await crmService.addBankQuery(
        leadId,
        req.body,
        authUser?.name || authUser?.username || 'Staff',
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to add bank query'));
    }
  },

  async resolveBankQuery(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const leadId = String(req.params.id);
      const queryId = String(req.params.queryId);
      const result = await crmService.resolveBankQuery(
        leadId,
        queryId,
        req.body,
        authUser?.name || authUser?.username || 'Staff',
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to resolve bank query'));
    }
  },

  async generateClientPortalLink(req: Request, res: Response) {
    try {
      const leadId = String(req.params.id);
      const origin = String(req.headers.origin || `${req.protocol}://${req.get('host')}`);
      const result = await crmService.generateClientPortalLink(leadId, origin);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to generate client portal link'));
    }
  },

  async uploadLeadDoc(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const leadId = String(req.params.id);
      const file = req.file;
      if (!file) return res.status(400).json(fail('No document file uploaded'));
      const { docTypeId, docName } = req.body;
      const result = await crmService.uploadLeadDoc(
        leadId,
        docTypeId || 'document',
        docName || '',
        file,
        authUser?.name || 'SALES_REP',
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to upload lead document'));
    }
  },

  async recordPaymentEntry(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const leadId = String(req.params.id);
      const result = await crmService.recordPaymentEntry(
        leadId,
        {
          installmentSeq:
            req.body.installmentSeq != null && req.body.installmentSeq !== ''
              ? Number(req.body.installmentSeq)
              : undefined,
          amount: Number(req.body.amount),
          mode: String(req.body.mode || ''),
          reference: req.body.reference,
          note: req.body.note,
          proofUrl: req.body.proofUrl,
          proofFileName: req.body.proofFileName,
          paidAt: req.body.paidAt,
          category: req.body.category,
          chargeKey: req.body.chargeKey,
        },
        {
          userId: authUser?.id || authUser?.userId,
          employeeId: authUser?.employeeId,
          name: authUser?.name || authUser?.username || 'Post Sales',
        },
      );
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to record payment'));
    }
  },

  async downloadBookingFormPdf(req: Request, res: Response) {
    try {
      const leadId = String(req.params.id);
      const authUser = (req as any).user;
      const roleName =
        authUser?.roleName ||
        authUser?.role?.name ||
        (typeof authUser?.role === 'string' ? authUser.role : undefined);
      const lead = await crmService.getLeadById(leadId, {
        role: roleName,
        companyAdminGranted: authUser?.companyAdminGranted === true,
        permissions: authUser?.permissions,
        employeeId: authUser?.employeeId != null ? Number(authUser.employeeId) : null,
        userId: authUser?.id,
        email: authUser?.email,
        employeeCode: authUser?.employeeCode,
      });
      if (String(lead.status || '').toUpperCase() !== 'BOOKING_CONFIRMED') {
        res.status(400).json(fail('Booking form is available only after booking is confirmed'));
        return;
      }
      const scope = getScope(req);
      const settings = await crmService.getSettings(scope);
      const parseList = (raw: unknown): string[] | undefined => {
        if (Array.isArray(raw)) return raw.map((x) => String(x || '').trim()).filter(Boolean);
        if (typeof raw === 'string' && raw.trim()) {
          try {
            const decoded = JSON.parse(raw);
            if (Array.isArray(decoded)) {
              return decoded.map((x) => String(x || '').trim()).filter(Boolean);
            }
          } catch (_) {}
        }
        return undefined;
      };
      const { buffer, fileName } = await buildBookingFormPdf({
        lead,
        tnc: {
          page1: parseList(settings.booking_form_tnc_page1),
          page2: parseList(settings.booking_form_tnc_page2),
          otherInfo: parseList(settings.booking_form_other_info),
          declaration: parseList(settings.booking_form_declaration),
        },
      });
      res.setHeader('Content-Type', 'application/pdf');
      res.setHeader('Content-Disposition', `attachment; filename="${fileName}"`);
      res.send(buffer);
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to generate booking form PDF'));
    }
  },

  // Public Client Portal
  async getClientPortalInfo(req: Request, res: Response) {
    try {
      const token = String(req.params.token || req.query.token || '');
      const result = await crmService.getClientPortalInfo(token);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to fetch portal info'));
    }
  },

  async sendClientPortalOtp(req: Request, res: Response) {
    try {
      const token = String(req.params.token || req.body.token || '');
      const { mobile } = req.body;
      const result = await crmService.sendClientPortalOtp(token, mobile);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to send verification code'));
    }
  },

  async verifyClientPortalOtp(req: Request, res: Response) {
    try {
      const token = String(req.params.token || req.body.token || '');
      const { mobile, otp } = req.body;
      const result = await crmService.verifyClientPortalOtp(token, mobile, otp);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to verify code'));
    }
  },

  async uploadClientPortalDoc(req: Request, res: Response) {
    try {
      const token = String(req.params.token || req.body.token || '');
      const file = req.file;
      if (!file) return res.status(400).json(fail('No file provided for upload'));
      const { docTypeId, docName } = req.body;
      const result = await crmService.uploadClientPortalDoc(token, docTypeId || 'doc', docName || '', file);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to upload document'));
    }
  },

  async submitClientPortal(req: Request, res: Response) {
    try {
      const token = String(req.params.token || req.body.token || '');
      const result = await crmService.submitClientPortal(token);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to submit application'));
    }
  },

  renderClientPortalPage(_req: Request, res: Response) {
    const candidates = [
      path.join(__dirname, 'client-portal.html'),
      path.join(__dirname, '../../src/modules/crm/client-portal.html'),
      path.join(process.cwd(), 'src/modules/crm/client-portal.html'),
      path.join(process.cwd(), 'dist/modules/crm/client-portal.html'),
      path.join(process.cwd(), 'backend/src/modules/crm/client-portal.html'),
      path.join(process.cwd(), 'backend/dist/modules/crm/client-portal.html'),
    ];
    for (const cand of candidates) {
      if (fs.existsSync(cand)) {
        return res.sendFile(cand);
      }
    }
    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    return res.send(CLIENT_PORTAL_HTML);
  },

  async downloadLeadDocsZip(req: Request, res: Response) {
    try {
      const id = String(req.params.id);
      await crmService.downloadLeadDocsZip(id, res, false);
    } catch (err: any) {
      if (!res.headersSent) {
        res.status(500).json(fail(err.message || 'Failed to download documents zip'));
      }
    }
  },

  async downloadLeadDocsZipPublic(req: Request, res: Response) {
    try {
      const token = String(req.params.token || req.params.id || req.query.token);
      await crmService.downloadLeadDocsZip(token, res, true);
    } catch (err: any) {
      if (!res.headersSent) {
        res.status(500).send(err.message || 'Failed to download documents zip');
      }
    }
  },

  async reportTelecallerActivity(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const isAdmin = isAdminRole(authUser?.roleName || authUser?.role);
      if (isAdmin) {
        return res.json(ok({ ignored: true, reason: 'Admin activity is not tracked for telecalling presence' }));
      }
      if (!authUser?.employeeId) {
        return res.status(400).json(fail('Employee profile required for telecaller activity'));
      }
      const rawStatus = (req.body.status || 'ACTIVE').toUpperCase();
      const status: 'ACTIVE' | 'ON_BREAK' = rawStatus === 'ON_BREAK' ? 'ON_BREAK' : 'ACTIVE';
      const result = crmService.recordTelecallerActivity(
        authUser.employeeId,
        status,
        authUser.subOrganization,
      );
      if (status === 'ACTIVE') {
        crmService
          .dispatchWaitingQueue(getScope(req), authUser.subOrganization)
          .catch((e) => console.error('[Telecaller Activity Dispatch Error]:', e));
      }
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to record telecaller activity'));
    }
  },

  async getTelecallerActivity(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const scope = getScope(req);
      const subOrg = authUser?.subOrganization;
      const list = await crmService.getTelecallerPresenceList(scope, subOrg);
      res.json(ok(list));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to get telecaller activity'));
    }
  },

  async getWaitingQueueStatus(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const scope = getScope(req);
      const result = await crmService.getWaitingQueueStatus(scope, authUser?.subOrganization);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to get waiting queue status'));
    }
  },

  async dispatchWaitingQueue(req: Request, res: Response) {
    try {
      const authUser = (req as any).user;
      const scope = getScope(req);
      const result = await crmService.dispatchWaitingQueue(scope, authUser?.subOrganization);
      res.json(ok(result));
    } catch (err: any) {
      res.status(400).json(fail(err.message || 'Failed to dispatch waiting queue'));
    }
  },
};


