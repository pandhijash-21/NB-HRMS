import { Router } from 'express';
import multer from 'multer';
import { crmController } from './crm.controller';
import { hubRouter } from '../hub';
import { requireAuth } from '../../middleware/auth';

import { requirePermission, requireAnyPermission, requireFeatureOrParent, type PermissionAction } from '../../middleware/rbac';

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 25 * 1024 * 1024 }, // 25 MB limit for Excel
});

export const crmRouter = Router();
export const crmPublicRouter = Router();
export const clientPortalPageRouter = Router();

// Public Client Portal Webpage with inline script & handler support
clientPortalPageRouter.use((_req, res, next) => {
  res.setHeader(
    'Content-Security-Policy',
    "default-src 'self'; script-src 'self' 'unsafe-inline'; script-src-attr 'unsafe-inline'; style-src 'self' https: 'unsafe-inline'; font-src 'self' https: data:; img-src 'self' data: https: blob:; connect-src 'self' https: http:; frame-ancestors 'self';"
  );
  next();
});
clientPortalPageRouter.get('/', crmController.renderClientPortalPage);
clientPortalPageRouter.get('/:token', crmController.renderClientPortalPage);

// Public Webhook for 9ance / provider call events (No auth required)
crmPublicRouter.post('/telephony/webhook', crmController.handleTelephonyWebhook);
crmRouter.post('/telephony/webhook', crmController.handleTelephonyWebhook);

// Audio stream proxy for in-app call recording playback
crmPublicRouter.get('/telephony/recordings/:id/audio', crmController.streamCallAudio);
crmRouter.get('/telephony/recordings/:id/audio', crmController.streamCallAudio);

// Public Webhooks for Campaign Lead Ingestion
crmPublicRouter.get('/campaigns/:token/webhook', crmController.handleCampaignWebhookVerification);
crmPublicRouter.post('/campaigns/:token/webhook', crmController.handleCampaignWebhook);
crmPublicRouter.get('/webhook/:token', crmController.handleCampaignWebhookVerification);
crmPublicRouter.post('/webhook/:token', crmController.handleCampaignWebhook);
// Same handlers on /api/crm/* BEFORE requireAuth — matches Headers / Test Ping / n8n URLs
crmRouter.get('/campaigns/:token/webhook', crmController.handleCampaignWebhookVerification);
crmRouter.post('/campaigns/:token/webhook', crmController.handleCampaignWebhook);
crmRouter.get('/webhook/:token', crmController.handleCampaignWebhookVerification);
crmRouter.post('/webhook/:token', crmController.handleCampaignWebhook);

// Public Client Verification & Document Upload Portal Endpoints
crmPublicRouter.get('/client-portal/:token/info', crmController.getClientPortalInfo);
crmPublicRouter.post('/client-portal/:token/send-otp', crmController.sendClientPortalOtp);
crmPublicRouter.post('/client-portal/:token/verify-otp', crmController.verifyClientPortalOtp);
crmPublicRouter.post('/client-portal/:token/submit', crmController.submitClientPortal);
crmPublicRouter.post(
  '/client-portal/:token/upload-doc',
  upload.single('document'),
  crmController.uploadClientPortalDoc,
);
crmPublicRouter.get('/client-portal/:token/download-docs-zip', crmController.downloadLeadDocsZipPublic);
crmPublicRouter.get('/leads/:id/download-docs-zip', crmController.downloadLeadDocsZipPublic);

// Public Brochure Delivery for WhatsApp Media Headers & Client Downloads
crmPublicRouter.get('/brochures/:filename', crmController.servePublicBrochure);
crmPublicRouter.get('/brochure/:filename', crmController.servePublicBrochure);
crmPublicRouter.get('/brochures', crmController.servePublicBrochure);

// Apply auth to all protected CRM routes
crmRouter.use(requireAuth);

function getCrmScope(req: any): string {
  const scopeHeader = (req.headers['x-crm-scope'] || req.query?.scope || req.body?.scope || '').toString().toUpperCase().trim();
  return scopeHeader === 'NB_FINSERVE' ? 'NB_FINSERVE' : 'NB_DEVELOPER';
}

crmRouter.use((req: any, _res: any, next: any) => {
  req.crmScope = getCrmScope(req);
  next();
});

function actionFor(method: string): PermissionAction {
  return ['POST', 'PUT', 'PATCH', 'DELETE'].includes(method) ? 'WRITE' : 'READ';
}

function requireCrmSubmodule(submodule: string) {
  return (req: any, res: any, next: any) => {
    const isFinserve = req.crmScope === 'NB_FINSERVE';
    const effectiveModule = isFinserve ? `FIN_${submodule}` : submodule;
    return requirePermission(effectiveModule, actionFor(req.method))(req, res, next);
  };
}

// Columns & Headers Management
crmRouter.get('/columns', requireCrmSubmodule('CRM_HEADERS'), crmController.getColumns);
crmRouter.post('/columns', requireCrmSubmodule('CRM_HEADERS'), crmController.createColumn);
crmRouter.patch('/columns/:id/visibility', requireCrmSubmodule('CRM_HEADERS'), crmController.toggleColumnVisibility);
crmRouter.post('/columns/merge', requireCrmSubmodule('CRM_HEADERS'), crmController.mergeColumns);
crmRouter.put('/columns/:id', requireCrmSubmodule('CRM_HEADERS'), crmController.updateColumn);
crmRouter.delete('/columns/:id', requireCrmSubmodule('CRM_HEADERS'), crmController.deleteColumn);

// Admin-only operations within CRM (Excel import & export, deletes)
const crmAdminGuard = (req: any, res: any, next: any) => {
  if (req.user?.companyAdminGranted) return next();
  const role = String(req.user?.roleName ?? req.user?.role?.name ?? req.user?.role ?? '').toUpperCase();
  const isAdmin = ['ADMIN', 'SUPER_ADMIN', 'SUPERADMIN', 'SYSTEM_ADMIN', 'ITADMIN', 'DIRECTOR', 'CEO', 'COMPANY_ADMIN'].some((r) => role.includes(r));
  if (!isAdmin) {
    return res.status(403).json({
      success: false,
      message: 'Forbidden: Administrator privileges required for this action',
    });
  }
  return next();
};

// Bin (Recycle Bin / Archive)
crmRouter.get('/bin', requireCrmSubmodule('CRM_BIN'), crmController.getBin);
crmRouter.post('/bin/restore/:id', requireCrmSubmodule('CRM_BIN'), crmController.restoreFromBin);
crmRouter.post('/bin/bulk-restore', requireCrmSubmodule('CRM_BIN'), crmController.bulkRestoreFromBin);
crmRouter.delete('/bin/:id', requireCrmSubmodule('CRM_BIN'), crmAdminGuard, crmController.permanentlyDeleteFromBin);
crmRouter.post('/bin/bulk-delete', requireCrmSubmodule('CRM_BIN'), crmAdminGuard, crmController.bulkPermanentlyDeleteFromBin);

// Settings & Telephony
crmRouter.get('/settings', requireCrmSubmodule('CRM_SETTINGS'), crmController.getSettings);
crmRouter.put('/settings', requireCrmSubmodule('CRM_SETTINGS'), crmController.updateSettings);
crmRouter.get(
  '/telephony/telecallers',
  requireCrmSubmodule('CRM_SETTINGS'),
  crmController.listTelecallerTelephony,
);
crmRouter.put(
  '/telephony/telecallers/:employeeId',
  requireCrmSubmodule('CRM_SETTINGS'),
  crmController.upsertTelecallerTelephony,
);
crmRouter.post(
  '/telephony/click-to-call',
  requireAnyPermission(
    ['CRM_SETTINGS', 'CRM_PRE_SALES', 'FIN_CRM_SETTINGS', 'FIN_CRM_PRE_SALES'],
    'WRITE',
  ),
  crmController.clickToCall,
);
// 9ance Cloud Telephony
crmRouter.post('/telephony/test-connection', requireCrmSubmodule('CRM_SETTINGS'), crmController.testNineanceConnection);
crmRouter.post('/telephony/activate', requireCrmSubmodule('CRM_SETTINGS'), crmController.activateNineance);
crmRouter.get('/telephony/agents', requireCrmSubmodule('CRM_SETTINGS'), crmController.listNineanceAgents);
crmRouter.post('/telephony/agents', requireCrmSubmodule('CRM_SETTINGS'), crmController.createNineanceAgent);
crmRouter.post('/telephony/agents/sync', requireCrmSubmodule('CRM_SETTINGS'), crmController.syncNineanceAgents);
crmRouter.post('/telephony/agents/bulk-assign', requireCrmSubmodule('CRM_SETTINGS'), crmController.bulkAssignNineanceAgents);
crmRouter.get('/telephony/agents/me', requireCrmSubmodule('CRM_SETTINGS'), crmController.getNineanceMyAgent);
crmRouter.get('/telephony/agents/me/status', requireCrmSubmodule('CRM_SETTINGS'), crmController.getNineanceMyAgentStatus);
crmRouter.post('/telephony/agents/me/status', requireCrmSubmodule('CRM_SETTINGS'), crmController.setNineanceMyAgentStatus);
crmRouter.get('/telephony/agents/me/softphone-config', requireCrmSubmodule('CRM_SETTINGS'), crmController.getNineanceSoftphoneConfig);
crmRouter.post('/telephony/agents/:id/assign', requireCrmSubmodule('CRM_SETTINGS'), crmController.assignNineanceAgent);
crmRouter.delete('/telephony/agents/:id', requireCrmSubmodule('CRM_SETTINGS'), crmController.deleteNineanceAgent);
crmRouter.get('/telephony/dids', requireCrmSubmodule('CRM_SETTINGS'), crmController.listNineanceDids);
crmRouter.post('/telephony/dids/sync', requireCrmSubmodule('CRM_SETTINGS'), crmController.syncNineanceDids);
crmRouter.post('/telephony/dids/:id/set-default', requireCrmSubmodule('CRM_SETTINGS'), crmController.setNineanceDefaultDid);
crmRouter.post('/telephony/calls/sync', requireCrmSubmodule('CRM_SETTINGS'), crmController.syncNineanceCalls);
crmRouter.get('/telephony/webhook-urls', requireCrmSubmodule('CRM_SETTINGS'), crmController.getNineanceWebhookUrls);
crmRouter.get('/telephony/provider-configs', requireCrmSubmodule('CRM_SETTINGS'), crmController.listNineanceProviderConfigs);
crmRouter.post('/telephony/provider-configs', requireCrmSubmodule('CRM_SETTINGS'), crmController.createNineanceProviderConfig);
crmRouter.patch('/telephony/provider-configs/:id', requireCrmSubmodule('CRM_SETTINGS'), crmController.updateNineanceProviderConfig);
crmRouter.delete('/telephony/provider-configs/:id', requireCrmSubmodule('CRM_SETTINGS'), crmController.deleteNineanceProviderConfig);
crmRouter.post('/telephony/provider-configs/:id/enable', requireCrmSubmodule('CRM_SETTINGS'), crmController.enableNineanceProviderConfig);
crmRouter.get('/telephony/call-groups', requireCrmSubmodule('CRM_SETTINGS'), crmController.listNineanceCallGroups);
crmRouter.post('/telephony/call-groups', requireCrmSubmodule('CRM_SETTINGS'), crmController.createNineanceCallGroup);
crmRouter.get('/telephony/transcription/capability', requireCrmSubmodule('CRM_SETTINGS'), crmController.nineanceTranscriptionCapability);
crmRouter.get('/telephony/transcription/settings', requireCrmSubmodule('CRM_SETTINGS'), crmController.getNineanceTranscriptionSettings);
crmRouter.post('/telephony/transcription/settings', requireCrmSubmodule('CRM_SETTINGS'), crmController.updateNineanceTranscriptionSettings);
crmRouter.get('/telephony/config', requireCrmSubmodule('CRM_SETTINGS'), crmController.getNineanceRemoteConfig);
crmRouter.put('/telephony/config', requireCrmSubmodule('CRM_SETTINGS'), crmController.updateNineanceRemoteConfig);
crmRouter.delete('/telephony/config', requireCrmSubmodule('CRM_SETTINGS'), crmController.deleteNineanceRemoteConfig);
crmRouter.get('/telephony/auth/products', requireCrmSubmodule('CRM_SETTINGS'), crmController.listNineanceAuthProducts);
crmRouter.get(
  '/telephony/dialer-config',
  requireAnyPermission(['CRM_SETTINGS', 'CRM_PRE_SALES', 'FIN_CRM_SETTINGS', 'FIN_CRM_PRE_SALES'], 'READ'),
  crmController.getNineanceDialerConfig,
);
crmRouter.get(
  '/telephony/ws-token',
  requireAnyPermission(['CRM_SETTINGS', 'CRM_PRE_SALES', 'FIN_CRM_SETTINGS', 'FIN_CRM_PRE_SALES'], 'READ'),
  crmController.getNineanceWsToken,
);
crmRouter.get(
  '/telephony/live-calls',
  requireAnyPermission(['CRM_SETTINGS', 'CRM_PRE_SALES', 'FIN_CRM_SETTINGS', 'FIN_CRM_PRE_SALES'], 'READ'),
  crmController.listNineanceLiveCalls,
);
crmRouter.get(
  '/telephony/match-phone',
  requireAnyPermission(['CRM_SETTINGS', 'CRM_PRE_SALES', 'FIN_CRM_SETTINGS', 'FIN_CRM_PRE_SALES'], 'READ'),
  crmController.matchNineancePhone,
);
crmRouter.post(
  '/telephony/calls/:callId/disposition',
  requireAnyPermission(['CRM_SETTINGS', 'CRM_PRE_SALES', 'FIN_CRM_SETTINGS', 'FIN_CRM_PRE_SALES'], 'WRITE'),
  crmController.dispositionNineanceCall,
);
crmRouter.post(
  '/telephony/agents/:id/status',
  requireAnyPermission(['CRM_SETTINGS', 'CRM_PRE_SALES', 'FIN_CRM_SETTINGS', 'FIN_CRM_PRE_SALES'], 'WRITE'),
  crmController.setNineanceAgentStatus,
);
crmRouter.get('/telephony/campaigns', requireCrmSubmodule('CRM_SETTINGS'), crmController.listNineanceCampaigns);
crmRouter.post('/telephony/campaigns', requireCrmSubmodule('CRM_SETTINGS'), crmController.createNineanceCampaign);
crmRouter.post('/telephony/campaigns/preview', requireCrmSubmodule('CRM_SETTINGS'), crmController.previewNineanceDialList);
crmRouter.post('/telephony/campaigns/:id/start', requireCrmSubmodule('CRM_SETTINGS'), crmController.startNineanceCampaign);
crmRouter.post('/telephony/campaigns/:id/stop', requireCrmSubmodule('CRM_SETTINGS'), crmController.stopNineanceCampaign);
crmRouter.get('/telephony/campaigns/:id/report', requireCrmSubmodule('CRM_SETTINGS'), crmController.nineanceCampaignReport);
crmRouter.get('/telephony/dispositions', requireCrmSubmodule('CRM_SETTINGS'), crmController.listNineanceDispositions);
crmRouter.post('/telephony/dispositions', requireCrmSubmodule('CRM_SETTINGS'), crmController.createNineanceDisposition);
crmRouter.put('/telephony/dispositions/:id', requireCrmSubmodule('CRM_SETTINGS'), crmController.updateNineanceDisposition);
crmRouter.delete('/telephony/dispositions/:id', requireCrmSubmodule('CRM_SETTINGS'), crmController.deleteNineanceDisposition);
crmRouter.get('/telephony/analytics', requireCrmSubmodule('CRM_SETTINGS'), crmController.nineanceAnalytics);
crmRouter.get('/telephony/analytics/me', requireCrmSubmodule('CRM_SETTINGS'), crmController.nineanceMyAnalytics);
crmRouter.get('/telephony/dashboard', requireCrmSubmodule('CRM_SETTINGS'), crmController.nineanceProviderDashboard);

// WhatsApp Automation Configuration, Testing & Logs (BotBiz WhatsApp Integration)
crmRouter.get('/whatsapp/config', requireCrmSubmodule('CRM_SETTINGS'), crmController.getWhatsappConfig);
crmRouter.put('/whatsapp/config', requireCrmSubmodule('CRM_SETTINGS'), crmController.updateWhatsappConfig);
crmRouter.post('/whatsapp/test-connection', requireCrmSubmodule('CRM_SETTINGS'), crmController.testWhatsappConnection);
crmRouter.post('/whatsapp/test', requireCrmSubmodule('CRM_SETTINGS'), crmController.sendTestWhatsappMessage);
crmRouter.post('/whatsapp/sync-templates', requireCrmSubmodule('CRM_SETTINGS'), crmController.syncWhatsappTemplates);
crmRouter.get('/whatsapp/templates', requireCrmSubmodule('CRM_SETTINGS'), crmController.getWhatsappTemplates);
crmRouter.post('/whatsapp/template-status/:templateId', requireCrmSubmodule('CRM_SETTINGS'), crmController.checkWhatsappTemplateStatus);
crmRouter.get('/whatsapp/logs', requireCrmSubmodule('CRM_SETTINGS'), crmController.getWhatsappLogs);
crmRouter.post('/whatsapp/retry/:logId', requireCrmSubmodule('CRM_SETTINGS'), crmController.retryWhatsappLog);
crmRouter.post(
  '/whatsapp/upload-brochure',
  requireCrmSubmodule('CRM_SETTINGS'),
  upload.single('brochure'),
  crmController.uploadBrochure,
);

// MSG91 SMS (Text Message) Configuration, Testing & Logs
crmRouter.get('/sms/config', requireCrmSubmodule('CRM_SETTINGS'), crmController.getSmsConfig);
crmRouter.put('/sms/config', requireCrmSubmodule('CRM_SETTINGS'), crmController.updateSmsConfig);
crmRouter.post('/sms/test', requireCrmSubmodule('CRM_SETTINGS'), crmController.sendTestSmsMessage);
crmRouter.get('/sms/logs', requireCrmSubmodule('CRM_SETTINGS'), crmController.getSmsLogs);

// KPI Metrics & Dashboard
crmRouter.get('/kpi', requireCrmSubmodule('CRM_DASHBOARD'), crmController.getKpiMetrics);

// General CRM (Leads, Campaigns, Follow-ups, Projects, Sales) - gated on CRM / PRE_SALES / SALES
const generalCrmGuard = async (req: any, res: any, next: any) => {
  if (req.method === 'GET' || req.method === 'HEAD') {
    try {
      const { hubAdminsService } = await import('../hub/hub-admins.service');
      const profiles = await hubAdminsService.getHubAdminProfilesForUser(req.user);
      if (profiles.length > 0) {
        return next();
      }
    } catch (_) {}
  }
  const isFinserve = req.crmScope === 'NB_FINSERVE';
  const modules = isFinserve
    ? ['FIN_CRM_PRE_SALES', 'FIN_CRM_SALES', 'FIN_CRM_DASHBOARD']
    : ['CRM', 'CRM_PRE_SALES', 'CRM_SALES'];
  return requireAnyPermission(modules, actionFor(req.method))(req, res, next);
};

// Call recordings: admins see all; non-admins filtered to own agent/leads in service
crmRouter.get('/telephony/call-logs', generalCrmGuard, crmController.getCallLogs);
crmRouter.patch('/telephony/call-logs/:id', generalCrmGuard, crmController.updateCallLog);

const visitorDeskGuard = (req: any, res: any, next: any) => {
  if (req.crmScope === 'NB_FINSERVE') {
    return res.status(403).json({
      success: false,
      message: 'Visitor desk is not available for NB Capital CRM',
    });
  }
  const modules = ['CRM_VISITOR_DESK', 'CRM', 'CRM_PRE_SALES', 'CRM_DASHBOARD'];
  return requireAnyPermission(modules, actionFor(req.method))(req, res, next);
};

// Global default "All CP Deals Closed By" & Admin override on closed CP leads
crmRouter.get('/cp-deals-closed-by', generalCrmGuard, crmController.getCpDealsClosedBy);
crmRouter.put('/cp-deals-closed-by', generalCrmGuard, crmAdminGuard, crmController.setCpDealsClosedBy);
crmRouter.patch('/leads/:id/closed-by', generalCrmGuard, crmAdminGuard, crmController.updateLeadClosedBy);

// NB Hub Partners Integration (Read & Manage NB Hub partners, onboarding & profiles via HTTP API)
crmRouter.use('/partners', generalCrmGuard, hubRouter);
crmRouter.use('/hub/partners', generalCrmGuard, hubRouter);

// Projects
crmRouter.get('/projects', generalCrmGuard, crmController.getProjects);

crmRouter.post('/projects', generalCrmGuard, crmController.createProject);
crmRouter.put('/projects/:id', generalCrmGuard, crmController.updateProject);
crmRouter.delete('/projects/:id', generalCrmGuard, crmController.deleteProject);

// Campaigns
crmRouter.get('/campaigns', generalCrmGuard, crmController.getCampaigns);
crmRouter.get('/campaigns/:id/allocation', generalCrmGuard, crmController.getCampaignAllocation);
crmRouter.post('/campaigns', generalCrmGuard, crmController.createCampaign);
crmRouter.put('/campaigns/:id', generalCrmGuard, crmController.updateCampaign);
crmRouter.delete('/campaigns/:id', generalCrmGuard, crmController.deleteCampaign);
crmRouter.post('/campaigns/:id/test-webhook', generalCrmGuard, crmController.testCampaignWebhook);

// Leads & Excel
crmRouter.get('/admin/lead-mine', generalCrmGuard, crmAdminGuard, crmController.getLeadMine);
crmRouter.get('/leads/export-excel', generalCrmGuard, crmAdminGuard, crmController.exportLeadsExcel);
crmRouter.get('/hub-admin-status', generalCrmGuard, crmController.getHubAdminStatus);
crmRouter.get('/leads', generalCrmGuard, crmController.getLeads);
crmRouter.get('/leads/check-phone', generalCrmGuard, crmController.checkPhone);
crmRouter.get('/visitor-desk-matches', generalCrmGuard, crmController.searchVisitorDeskMatches);
crmRouter.post('/leads', generalCrmGuard, crmController.createLead);
crmRouter.post('/leads/merge', generalCrmGuard, crmController.mergeLeads);
crmRouter.post('/leads/import-excel/preview', generalCrmGuard, crmAdminGuard, upload.single('file'), crmController.previewExcelImport);
crmRouter.post('/leads/import-excel', generalCrmGuard, crmAdminGuard, upload.single('file'), crmController.importExcel);
crmRouter.post('/leads/bulk-bin', generalCrmGuard, crmAdminGuard, crmController.bulkMoveLeadsToBin);
crmRouter.post('/leads/bulk-move-campaign', generalCrmGuard, crmAdminGuard, crmController.bulkMoveLeadsToCampaign);
crmRouter.get('/leads/excel-import-batches', generalCrmGuard, crmAdminGuard, crmController.listExcelImportBatches);
crmRouter.post('/leads/excel-import-batches/revert', generalCrmGuard, crmAdminGuard, crmController.revertExcelImportBatch);
crmRouter.post(
  '/leads/bulk-transfer',
  generalCrmGuard,
  requireFeatureOrParent('CRM_LEAD_TRANSFER', 'CRM', 'WRITE'),
  crmController.bulkTransferLeads,
);
crmRouter.post(
  '/leads/:id/transfer',
  generalCrmGuard,
  requireFeatureOrParent('CRM_LEAD_TRANSFER', 'CRM', 'WRITE'),
  crmController.transferLead,
);
crmRouter.post(
  '/leads/:id/transfer-cp',
  generalCrmGuard,
  crmAdminGuard,
  crmController.transferLeadToCp,
);
crmRouter.post('/leads/:id/mark-unique', generalCrmGuard, async (req, res) => {
  try {
    const { crmService } = await import('./crm.service');
    const user = (req as any).user;
    const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
    const updated = await crmService.markLeadUnique(id, {
      userId: user?.id,
      employeeId: user?.employeeId != null ? Number(user.employeeId) : undefined,
      role: user?.roleName || user?.role,
    });
    return res.json({ success: true, data: updated });
  } catch (err: any) {
    return res.status(400).json({ success: false, message: err.message || 'Failed to mark lead as unique' });
  }
});
crmRouter.post('/leads/:id/comments', generalCrmGuard, crmController.addLeadComment);
crmRouter.patch('/leads/:id/status', generalCrmGuard, crmController.updateLeadStatus);
crmRouter.patch('/leads/:id', generalCrmGuard, crmController.updateLead);
crmRouter.get('/leads/:id', generalCrmGuard, crmController.getLeadById);
crmRouter.post('/admin/wipe-real-estate-presales', generalCrmGuard, crmController.wipeRealEstatePreSalesData);
crmRouter.post('/admin/migrate-finserve-loan-tables', generalCrmGuard, crmController.migrateFinserveLoanTables);
crmRouter.post('/leads/:id/whatsapp', generalCrmGuard, crmController.sendLeadWhatsapp);
crmRouter.get('/sms/usage', generalCrmGuard, crmController.getSmsUsage);
crmRouter.delete('/leads/:id', generalCrmGuard, crmAdminGuard, crmController.moveToBin);
crmRouter.patch('/leads/:id/prospect', generalCrmGuard, crmController.updateLeadProspect);
crmRouter.get('/leads/:id/prospect-history', generalCrmGuard, crmController.getLeadProspectHistory);
crmRouter.patch('/leads/:id/restore', generalCrmGuard, crmController.restoreFromBin);
crmRouter.put('/leads/:id/application-details', generalCrmGuard, crmController.updateLeadApplicationDetails);
crmRouter.put('/leads/:id/finserve-pipeline', generalCrmGuard, crmController.updateFinservePipeline);
crmRouter.post('/leads/:id/bank-queries', generalCrmGuard, crmController.addBankQuery);
crmRouter.patch('/leads/:id/bank-queries/:queryId/resolve', generalCrmGuard, crmController.resolveBankQuery);
crmRouter.post('/leads/:id/portal-link', generalCrmGuard, crmController.generateClientPortalLink);
crmRouter.post('/leads/:id/upload-doc', generalCrmGuard, upload.single('document'), crmController.uploadLeadDoc);
crmRouter.post('/leads/:id/payment-entries', generalCrmGuard, crmController.recordPaymentEntry);
crmRouter.get('/leads/:id/booking-form.pdf', generalCrmGuard, crmController.downloadBookingFormPdf);
crmRouter.get('/leads/:id/download-docs-zip', generalCrmGuard, crmController.downloadLeadDocsZip);

// Follow-ups
crmRouter.get('/follow-ups', generalCrmGuard, crmController.getFollowUps);
crmRouter.get('/follow-ups/due-reminders', generalCrmGuard, crmController.getDueFollowUpReminders);
crmRouter.post('/follow-ups', generalCrmGuard, crmController.createFollowUp);
crmRouter.patch('/follow-ups/:id/complete', generalCrmGuard, crmController.completeFollowUp);
crmRouter.patch('/follow-ups/:id/snooze', generalCrmGuard, crmController.snoozeFollowUp);

// Visitor Check-In Desk
crmRouter.get('/visitor-lookup', visitorDeskGuard, crmController.visitorLookup);
crmRouter.post('/visitor-checkin', visitorDeskGuard, crmController.visitorCheckin);

// ── Sales & Deal Commissions ─────────────────────────────────────────────────
function buildCommissionActor(req: any) {
  const user = req.user || {};
  return {
    userId: user.id,
    employeeId: user.employeeId != null ? Number(user.employeeId) : undefined,
    role: user.roleName || user.role,
    email: user.email,
    name: user.name || user.fullName,
    companyAdminGranted: user.companyAdminGranted === true,
    permissions: user.permissions || {},
  };
}

crmRouter.get('/commissions/my', async (req: any, res) => {
  try {
    const empId = req.user?.employeeId != null ? Number(req.user.employeeId) : null;
    if (!empId) return res.status(400).json({ success: false, message: 'No employee profile linked to this account' });
    const { commissionService } = await import('./commission.service');
    const data = await commissionService.getMySalesCommissionSummary(empId);
    return res.json({ success: true, data });
  } catch (err: any) {
    return res.status(400).json({ success: false, message: err.message || 'Failed to load my commissions' });
  }
});

crmRouter.get('/commissions/employees', async (req: any, res) => {
  try {
    const { commissionService } = await import('./commission.service');
    const data = await commissionService.listEmployeeSalesCommissions(buildCommissionActor(req));
    return res.json({ success: true, data });
  } catch (err: any) {
    return res.status(403).json({ success: false, message: err.message || 'Forbidden' });
  }
});

crmRouter.put('/commissions/employees/:employeeId', async (req: any, res) => {
  try {
    const empId = Number(req.params.employeeId);
    if (!Number.isFinite(empId) || empId <= 0) {
      return res.status(400).json({ success: false, message: 'Valid employeeId is required' });
    }
    const { commissionService } = await import('./commission.service');
    const data = await commissionService.upsertEmployeeSalesCommission(
      empId,
      {
        commissionRate: Number(req.body?.commissionRate ?? req.body?.commission_rate),
        notes: req.body?.notes,
      },
      buildCommissionActor(req),
    );
    return res.json({ success: true, data });
  } catch (err: any) {
    return res.status(403).json({ success: false, message: err.message || 'Failed to update employee commission' });
  }
});

crmRouter.get('/commissions/deals', async (req: any, res) => {
  try {
    const { commissionService } = await import('./commission.service');
    const data = await commissionService.listDealCommissions(buildCommissionActor(req), {
      beneficiaryType: req.query.beneficiaryType as string | undefined,
      status: req.query.status as string | undefined,
    });
    return res.json({ success: true, data });
  } catch (err: any) {
    return res.status(400).json({ success: false, message: err.message || 'Failed to list deal commissions' });
  }
});

crmRouter.post('/commissions/deals/:id/decision', async (req: any, res) => {
  try {
    const { commissionService } = await import('./commission.service');
    const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
    const action = String(req.body?.action || '').toUpperCase();
    if (action !== 'APPROVE' && action !== 'REJECT') {
      return res.status(400).json({ success: false, message: 'action must be APPROVE or REJECT' });
    }
    const data = await commissionService.approveOrRejectDealCommission(
      id,
      {
        action,
        dealAmount: req.body?.dealAmount != null ? Number(req.body.dealAmount) : undefined,
        commissionRate: req.body?.commissionRate != null ? Number(req.body.commissionRate) : undefined,
        commissionAmount: req.body?.commissionAmount != null ? Number(req.body.commissionAmount) : undefined,
        rejectionReason: req.body?.rejectionReason,
        remarks: req.body?.remarks,
      },
      buildCommissionActor(req),
    );
    return res.json({ success: true, data });
  } catch (err: any) {
    return res.status(403).json({ success: false, message: err.message || 'Failed to process commission decision' });
  }
});

// HRMS Sales Users
crmRouter.get('/sales-users', generalCrmGuard, crmController.getSalesUsers);

// Virtual Building Elevation & Inventory Matrix
crmRouter.get('/virtual-building', generalCrmGuard, crmController.getVirtualBuilding);
crmRouter.post('/virtual-building/unit-action', generalCrmGuard, crmController.updateVirtualBuildingUnit);

// Telecaller Screen Activity & Heartbeat / Inactivity Break
crmRouter.post('/telecallers/activity', generalCrmGuard, crmController.reportTelecallerActivity);
crmRouter.get('/telecallers/activity', generalCrmGuard, crmController.getTelecallerActivity);

// Waiting Queue Management & Dispatch
crmRouter.get('/waiting-queue/status', generalCrmGuard, crmController.getWaitingQueueStatus);
crmRouter.post('/waiting-queue/dispatch', generalCrmGuard, crmController.dispatchWaitingQueue);
