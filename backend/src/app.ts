import express from 'express';
import cors from 'cors';
import helmet from 'helmet';
import path from 'path';

import actionsRouter from './actions';
import eventsRouter from './events';
import { personalEducationRouter } from './modules/personal-education';
import { authRouter, otpRouter } from './modules/auth';
import { userMgmtRouter } from './modules/user-management';
import { approvalsRouter } from './modules/approvals';
import { eventsRouter as sseEventsRouter } from './modules/events';
import { leaveRouter } from './modules/leave';
import { attendanceRouter } from './modules/attendance';
import { designationRouter } from './modules/designation';
import { instituteRouter } from './modules/institute';
import { salaryRouter } from './modules/salary';
import { lookupRouter } from './modules/lookups/lookup.routes';
import { projectRouter } from './modules/erp-projects';
import { workOrderRouter } from './modules/erp-work-orders';
import { activityRouter } from './modules/erp-activities';
import { contractorRouter } from './modules/erp-contractors';
import { boqRouter } from './modules/erp-boq';
import { resourceRouter } from './modules/erp-resources';
import { purchaseRouter } from './modules/erp-purchase';
import { vendorPortalPublicRouter } from './modules/erp-purchase/vendor-portal.routes';
import { tenderRouter, tenderApplicationRouter } from './modules/erp-tenders';
import { dprRouter } from './modules/erp-dpr';
import { env } from './config/env';
import { configureCloudinary, getCloudinaryCredentials } from './config/cloudinary';
import { connectRedis } from './config/redis';
import { fail, ok } from './utils/response';
import { transportEncryptionMiddleware } from './middleware/transportEncryption';
import { vpnBlockMiddleware } from './middleware/vpnBlock';
import { collabUploadAuth } from './middleware/collabUploadAuth';
import { isAllowedCorsOrigin } from './utils/corsOrigins';
import { maintenanceMiddleware } from './middleware/maintenance';
import { lettersRouter } from './modules/letters';
import { reimbursementsRouter } from './modules/reimbursements';
import { recruitmentRouter } from './modules/recruitment';
import { repositoryRouter } from './modules/repository';
import { organizationRouter } from './modules/organization';
import { orgTreeRouter } from './modules/org-tree';
import { crmRouter, crmPublicRouter, clientPortalPageRouter } from './modules/crm/crm.routes';
import { publicPagesRouter } from './modules/public-pages/public-pages.routes';
import { hubRouter, hubBridgeRouter } from './modules/hub';
import { platformRouter } from './modules/platform/platform.routes';
import { adminAuditRouter, superadminAuditRouter } from './modules/audit/audit.routes';
import { adminLoginLogRouter } from './modules/auth/adminLoginLog.routes';
import { maintenanceBypassRouter } from './modules/platform/maintenance-bypass.routes';
import { earthRouter } from './modules/earth';
import { opsRouter } from './modules/ops/ops.routes';
import { opsRequestLogMiddleware } from './modules/ops/ops-request-log.middleware';
import { userActivityTrackerMiddleware } from './modules/audit/activity.middleware';
import { visitorRouter, visitorPublicRouter } from './modules/visitors/visitor.routes';
import { businessDiaryRouter } from './modules/business-diary/businessDiary.routes';

configureCloudinary();

export const app = express();

app.set('trust proxy', 1);

app.use(cors({
  origin: (origin, callback) => {
    if (isAllowedCorsOrigin(origin)) {
      callback(null, true);
      return;
    }
    callback(null, false);
  },
  credentials: true,
  methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
  allowedHeaders: [
    'Content-Type',
    'Authorization',
    'Accept',
    'X-NB-Enc',
    'x-nb-enc',
    'X-Client-Platform',
    'x-client-platform',
    'X-Maintenance-Bypass',
    'x-maintenance-bypass',
    'X-Requested-With',
    'X-CRM-Scope',
    'x-crm-scope',
    'X-Hub-Bridge-Key',
    'x-hub-bridge-key',
  ],
  exposedHeaders: ['X-NB-Enc', 'x-nb-enc', 'Content-Disposition', 'X-CRM-Scope', 'x-crm-scope'],
}));

app.use(vpnBlockMiddleware);
app.use(opsRequestLogMiddleware);
app.use(userActivityTrackerMiddleware);
// Allow cross-origin reads for Flutter web / CRM frontend (default helmet CORP is same-origin).
app.use(helmet({
  crossOriginResourcePolicy: { policy: 'cross-origin' },
  crossOriginOpenerPolicy: { policy: 'same-origin-allow-popups' },
  contentSecurityPolicy: {
    directives: {
      defaultSrc: ["'self'"],
      scriptSrc: ["'self'", "'unsafe-inline'"],
      scriptSrcAttr: ["'unsafe-inline'"],
      styleSrc: ["'self'", "https:", "'unsafe-inline'"],
      fontSrc: ["'self'", "https:", "data:"],
      imgSrc: ["'self'", "data:", "https:", "blob:"],
      connectSrc: ["'self'", "https:", "http:"],
    },
  },
}));
app.use(express.json({ limit: '6mb' }));
app.use(transportEncryptionMiddleware);

app.get('/', (_req, res) => {
  res.json(ok({ 
    message: 'HRMS Backend API is running', 
    version: '1.0.0',
    documentation: '/docs',
    health: '/health' 
  }));
});

app.get('/health', async (_req, res) => {
  let redisOk = false;
  try {
    await connectRedis();
    redisOk = true;
  } catch {
    // health should still return ok even if redis is temporarily unavailable
  }
  let whisper: 'online' | 'offline' | 'off' = 'off';
  try {
    const stt = await getSttHealth();
    whisper = stt.whisperEnabled ? (stt.online ? 'online' : 'offline') : 'off';
  } catch {
    whisper = process.env.WHISPER_ENABLED === 'false' ? 'off' : 'offline';
  }
  res.json(ok({
    status: 'ok',
    service: 'hrms-backend',
    port: env.PORT,
    redis: redisOk ? 'up' : 'down',
    env: env.NODE_ENV ?? 'development',
    cloudinary: getCloudinaryCredentials() ? 'configured' : 'missing',
    whisper,
  }));
});

const docsRoot = path.resolve(__dirname, '../../docs');
const sendLocalHtml = (file: string) => (_req: express.Request, res: express.Response) => {
  res.sendFile(path.join(docsRoot, file), (err) => {
    if (err) res.status(404).type('text/plain').send(`${file} not found`);
  });
};
app.get('/system-health', sendLocalHtml('system-health.html'));
app.get('/system-health.html', sendLocalHtml('system-health.html'));
app.use('/docs', express.static(docsRoot));
app.get('/docs', sendLocalHtml('index.html'));
app.get('/docs/index.html', sendLocalHtml('index.html'));
app.get('/project-documentation.html', sendLocalHtml('project-documentation.html'));

app.use(maintenanceMiddleware);

app.use('/actions', actionsRouter);
app.use('/events', eventsRouter);

import { trackingRouter } from './modules/tracking/tracking.routes';
import { notificationsRouter } from './modules/notifications';
import { pushRouter } from './modules/push';
import { notificationAdminRouter } from './modules/notification-admin';
import { tasksRouter } from './modules/tasks';
import { supportRouter } from './modules/support';
import { chatRouter, meetingsRouter } from './modules/collaboration';
import { getSttHealth } from './modules/collaboration/stt.service';

// Generic /api prefix - personal-education module
app.use('/api', personalEducationRouter);

import { requireAuth } from './middleware/auth';
import { requireModuleLicense } from './middleware/tenantLicense';

const hrmsLicenseGuard = [requireAuth, requireModuleLicense('HRMS')];
const erpLicenseGuard = [requireAuth, requireModuleLicense('ERP')];
const crmLicenseGuard = [requireAuth, requireModuleLicense('CRM')];

// Specific routes
app.use('/api/auth',  authRouter);
app.use('/api/otp', otpRouter);
app.use('/api/admin', userMgmtRouter);
app.use('/api/admin/audit-logs', adminAuditRouter);
app.use('/api/admin/login-logs', adminLoginLogRouter);
app.use('/api/approvals', approvalsRouter);
app.use('/api/leave', ...hrmsLicenseGuard, leaveRouter);
app.use('/api/attendance', ...hrmsLicenseGuard, attendanceRouter);
app.use('/api/letters', lettersRouter);
app.use('/api/reimbursements', reimbursementsRouter);
app.use('/api/recruitment', recruitmentRouter);
app.use('/api/repository', repositoryRouter);
app.use('/api/platform/maintenance-bypass', maintenanceBypassRouter);
app.use('/api/platform/audit-logs', superadminAuditRouter);
app.use('/api/platform', platformRouter);
app.use('/api/ops', opsRouter);
app.use('/api', organizationRouter);
app.use('/api/org-tree', orgTreeRouter);
app.use('/api/admin', designationRouter);
app.use('/api', instituteRouter);
app.use('/api/salary', ...hrmsLicenseGuard, salaryRouter);
app.use('/api', lookupRouter);
app.use('/api/projects', ...erpLicenseGuard, projectRouter);
app.use('/api/work-orders', ...erpLicenseGuard, workOrderRouter);
app.use('/api/erp/activities', ...erpLicenseGuard, activityRouter);
app.use('/api/erp/contractors', ...erpLicenseGuard, contractorRouter);
app.use('/api/erp/vendors', ...erpLicenseGuard, contractorRouter);
app.use('/api/erp/resources', ...erpLicenseGuard, resourceRouter);
app.use('/api/erp/purchase', ...erpLicenseGuard, purchaseRouter);
app.use('/api/purchase-portal', vendorPortalPublicRouter);
app.use('/api/boq', ...erpLicenseGuard, boqRouter);
app.use('/api/tenders', ...erpLicenseGuard, tenderRouter);
app.use('/api/tender-applications', ...erpLicenseGuard, tenderApplicationRouter);
app.use('/api/dpr', ...erpLicenseGuard, dprRouter);
app.use('/api/tracking', trackingRouter);
app.use('/api/notifications', notificationsRouter);
app.use('/api/push', pushRouter);
app.use('/api/admin/notification-settings', notificationAdminRouter);
// Public CRM routes (client portal, dialer webhooks) - mounted before license guard
app.use(publicPagesRouter);
app.use('/api/crm-public', crmPublicRouter);
app.use('/api/crm/public', crmPublicRouter);
app.use('/client-portal', clientPortalPageRouter);
app.use('/api/client-portal', clientPortalPageRouter);
app.use('/api/crm-public/portal', clientPortalPageRouter);
app.use('/api/crm', ...crmLicenseGuard, crmRouter);
app.use('/crm/api/hub/partners', ...crmLicenseGuard, hubRouter);
app.use('/api/hub/partners', ...crmLicenseGuard, hubRouter);
app.use('/api/hub-bridge', hubBridgeRouter);
app.use('/api/earth', earthRouter);
app.use('/api/tasks', tasksRouter);
app.use('/api/support', supportRouter);
app.use('/api/v1/support', supportRouter);
app.use('/api/events', sseEventsRouter);
app.use('/api/chat', chatRouter);
app.use('/api/meetings', meetingsRouter);
app.use('/api/visitors/public', visitorPublicRouter);
app.use('/api/visitors', visitorRouter);
app.use('/api/business-diary', businessDiaryRouter);
app.use(
  '/uploads/collab',
  collabUploadAuth,
  express.static(path.join(process.cwd(), 'uploads', 'collab')),
);
app.use(
  '/uploads/crm',
  express.static(path.join(process.cwd(), 'uploads', 'crm')),
);

app.use((err: unknown, _req: express.Request, res: express.Response, _next: express.NextFunction) => {
  console.error(err);
  res.status(500).json(fail('Internal server error'));
});

