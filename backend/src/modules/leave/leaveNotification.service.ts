import { prisma } from '../../config/prisma';
import { env } from '../../config/env';
import nodemailer from 'nodemailer';
import { sseService } from '../events/sse.service';
import { notifyUsers } from '../push/notifyUsers';

function createTransport() {
  if (!env.SMTP_HOST || !env.SMTP_USER || !env.SMTP_PASS) return null;
  return nodemailer.createTransport({
    host: env.SMTP_HOST,
    port: env.SMTP_PORT,
    secure: env.SMTP_SECURE ?? false,
    auth: { user: env.SMTP_USER, pass: env.SMTP_PASS },
  });
}
let _t: ReturnType<typeof nodemailer.createTransport> | null = null;
function getTransport() {
  if (!_t) _t = createTransport();
  return _t;
}

async function getEmployeeEmail(employeeId: number): Promise<string | null> {
  const row = await prisma.employeeAddress.findFirst({
    where: { employeeId },
    select: { instituteEmail: true, personalEmail: true },
  });
  return row?.instituteEmail ?? row?.personalEmail ?? null;
}

async function getUserEmployeeId(userId: string): Promise<number | null> {
  const row = await prisma.user.findUnique({
    where: { id: userId },
    select: { employeeId: true },
  });
  return row?.employeeId ?? null;
}

async function getEmployeeName(employeeId: number): Promise<string> {
  const row = await prisma.employeeGeneralInfo.findUnique({
    where: { employeeId },
    select: { fullName: true },
  });
  return row?.fullName ?? `Employee #${employeeId}`;
}

async function getUserIdByEmployeeId(employeeId: number): Promise<string | null> {
  const row = await prisma.user.findFirst({
    where: { employeeId },
    select: { id: true },
  });
  return row?.id ?? null;
}

function pushLive(userId: string | null | undefined, payload: {
  kind: string;
  title: string;
  body: string;
  path?: string;
}) {
  if (!userId) return;
  void notifyUsers({
    userIds: [userId],
    title: payload.title,
    body: payload.body,
    kind: payload.kind,
    path: payload.path,
    persist: true,
    socket: true,
    push: true,
    skipPermissionFilter: true,
  });
}

async function send(to: string, subject: string, html: string) {
  const t = getTransport();
  if (!t || !to) return;
  try {
    await t.sendMail({
      from: `"NB INFRA PROJECTS LTD." <${env.SMTP_FROM ?? env.SMTP_USER}>`,
      to,
      subject,
      html,
    });
  } catch (err) {
    console.warn('[Leave Notification] Email failed:', err);
  }
}

const BASE = env.FRONTEND_URL ?? 'http://localhost:3000';

function escapeHtml(value: string) {
  return value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

/** WFH uses distinct copy so mails never say "leave". */
function requestCopy(leaveType: { code?: string | null; name?: string | null }) {
  const isWfh = String(leaveType.code ?? '').toUpperCase() === 'WFH';
  const typeName = leaveType.name || (isWfh ? 'Work From Home (WFH)' : 'Leave');
  return {
    isWfh,
    typeName,
    noun: isWfh ? 'WFH' : 'Leave',
    nounLower: isWfh ? 'WFH' : 'leave',
    applicationLabel: isWfh ? 'WFH Application' : 'Leave Application',
    kind: isWfh ? 'wfh' : 'leave',
  };
}

export const leaveNotificationService = {
  async notifyApplied(applicationId: string) {
    const app = await prisma.leaveApplication.findUnique({
      where: { id: applicationId },
      include: {
        leaveType: { select: { name: true, code: true } },
        employee: { select: { id: true } },
      },
    });
    if (!app) return;
    const email = await getEmployeeEmail(app.employeeId);
    const name = await getEmployeeName(app.employeeId);
    if (!email) return;
    const copy = requestCopy(app.leaveType);
    const reason = String(app.reason ?? '').trim();
    await send(
      email,
      `${copy.applicationLabel} Submitted — ${copy.typeName}`,
      `
      <h2>${copy.applicationLabel} Submitted</h2>
      <p>Dear ${escapeHtml(name)},</p>
      <p>Your ${copy.nounLower} application (<strong>${escapeHtml(app.applicationNo)}</strong>) has been submitted successfully.</p>
      <p><strong>Type:</strong> ${escapeHtml(copy.typeName)}<br/>
      <strong>From:</strong> ${app.fromDate.toDateString()}<br/>
      <strong>To:</strong> ${app.toDate.toDateString()}<br/>
      <strong>Days:</strong> ${app.totalDays}<br/>
      ${reason ? `<strong>Remarks:</strong> ${escapeHtml(reason)}` : ''}</p>
      <p>It is currently pending approval.</p>
      <a href="${BASE}/leave/history">View Application</a>
      `,
    );
  },

  async notifyApproverPendingStep(stepId: string) {
    const step = await prisma.leaveApprovalStep.findUnique({
      where: { id: stepId },
      include: {
        application: {
          include: {
            leaveType: { select: { name: true, code: true } },
            employee: { select: { id: true } },
          },
        },
      },
    });
    if (!step || !step.approverUserId) return;
    const empName = await getEmployeeName(step.application.employeeId);
    const copy = requestCopy(step.application.leaveType);
    const reason = String(step.application.reason ?? '').trim();
    pushLive(step.approverUserId, {
      kind: copy.kind,
      title: `${copy.noun} approval required`,
      body: `${empName} applied for ${copy.typeName}`,
      path: '/leave/approvals',
    });
    const approverEmployeeId = await getUserEmployeeId(step.approverUserId);
    // Position accounts may not have an employeeId/email — skip email notifications for them.
    if (!approverEmployeeId) return;
    const approverEmail = await getEmployeeEmail(approverEmployeeId);
    const approverName = await getEmployeeName(approverEmployeeId);
    if (!approverEmail) return;
    await send(
      approverEmail,
      `${copy.noun} Approval Required — ${empName}`,
      `
      <h2>${copy.noun} Approval Action Required</h2>
      <p>Dear ${escapeHtml(approverName)},</p>
      <p><strong>${escapeHtml(empName)}</strong> has applied for <strong>${escapeHtml(copy.typeName)}</strong>.</p>
      <p><strong>From:</strong> ${step.application.fromDate.toDateString()}<br/>
      <strong>To:</strong> ${step.application.toDate.toDateString()}<br/>
      <strong>Days:</strong> ${step.application.totalDays}<br/>
      <strong>Remarks:</strong> ${reason ? escapeHtml(reason) : '—'}</p>
      <a href="${BASE}/approvals">Review &amp; Approve</a>
      `,
    );
  },

  async notifyApplicantDecision(applicationId: string, approved: boolean) {
    const app = await prisma.leaveApplication.findUnique({
      where: { id: applicationId },
      include: {
        leaveType: { select: { name: true, code: true } },
        approvalSteps: {
          where: { isSuperseded: false, action: { not: null } },
          orderBy: { actionAt: 'desc' },
          take: 1,
          select: { remarks: true },
        },
      },
    });
    if (!app) return;
    const userId = await getUserIdByEmployeeId(app.employeeId);
    const copy = requestCopy(app.leaveType);
    const reason = String(app.reason ?? '').trim();
    const lastRemarks = String(app.approvalSteps[0]?.remarks ?? '').trim();
    const decisionPayload = {
      kind: copy.kind,
      title: approved ? `${copy.noun} approved` : `${copy.noun} rejected`,
      body: `Your ${copy.typeName} was ${approved ? 'approved' : 'rejected'}`,
      path: '/leave/history',
    };
    pushLive(userId, decisionPayload);
    sseService.toEmployee(app.employeeId, 'push_notify', decisionPayload);
    const email = await getEmployeeEmail(app.employeeId);
    const name = await getEmployeeName(app.employeeId);
    if (!email) return;
    const status = approved ? 'Approved ✅' : 'Rejected ❌';
    await send(
      email,
      `${copy.applicationLabel} ${approved ? 'Approved' : 'Rejected'} — ${copy.typeName}`,
      `
      <h2>${copy.applicationLabel} ${status}</h2>
      <p>Dear ${escapeHtml(name)},</p>
      <p>Your ${copy.nounLower} application (<strong>${escapeHtml(app.applicationNo)}</strong>) has been <strong>${approved ? 'approved' : 'rejected'}</strong>.</p>
      <p><strong>Type:</strong> ${escapeHtml(copy.typeName)}<br/>
      <strong>From:</strong> ${app.fromDate.toDateString()}<br/>
      <strong>To:</strong> ${app.toDate.toDateString()}<br/>
      ${reason ? `<strong>Remarks:</strong> ${escapeHtml(reason)}<br/>` : ''}
      ${lastRemarks ? `<strong>Approver remarks:</strong> ${escapeHtml(lastRemarks)}` : ''}</p>
      <a href="${BASE}/leave/history">View Details</a>
      `,
    );
  },

  async notifyLwpConverted(employeeId: number, date: Date) {
    const userId = await getUserIdByEmployeeId(employeeId);
    pushLive(userId, {
      kind: 'leave',
      title: 'Leave without pay applied',
      body: `LWP was recorded for ${date.toDateString()}`,
      path: '/leave/history',
    });
    sseService.toEmployee(employeeId, 'push_notify', {
      kind: 'leave',
      title: 'Leave without pay applied',
      body: `LWP was recorded for ${date.toDateString()}`,
      path: '/leave/history',
    });
    const email = await getEmployeeEmail(employeeId);
    const name = await getEmployeeName(employeeId);
    if (!email) return;
    await send(
      email,
      'Leave Without Pay Applied for Absence',
      `
      <h2>LWP Applied for Absence</h2>
      <p>Dear ${name},</p>
      <p>You were marked absent on <strong>${date.toDateString()}</strong> and the window to apply leave has expired.</p>
      <p>One day of <strong>Leave Without Pay (LWP)</strong> has been recorded for that date.</p>
      <a href="${BASE}/leave/history">View Details</a>
      `,
    );
  },

  async notifyAbsenceWindowExpiring(employeeId: number, date: Date, hoursLeft: number) {
    const userId = await getUserIdByEmployeeId(employeeId);
    pushLive(userId, {
      kind: 'leave',
      title: 'Apply leave for your absence',
      body: `You have ${hoursLeft} hours left to apply leave for ${date.toDateString()}`,
      path: '/leave/apply',
    });
    sseService.toEmployee(employeeId, 'push_notify', {
      kind: 'leave',
      title: 'Apply leave for your absence',
      body: `You have ${hoursLeft} hours left to apply leave for ${date.toDateString()}`,
      path: '/leave/apply',
    });
    const email = await getEmployeeEmail(employeeId);
    const name = await getEmployeeName(employeeId);
    if (!email) return;
    await send(
      email,
      'Action Required: Apply Leave for Your Absence',
      `
      <h2>Absence Window Expiring Soon</h2>
      <p>Dear ${name},</p>
      <p>You were marked absent on <strong>${date.toDateString()}</strong>.</p>
      <p>You have <strong>${hoursLeft} hours</strong> remaining to apply leave for that date.</p>
      <p>If no leave application is submitted, LWP will be automatically applied.</p>
      <a href="${BASE}/leave/apply">Apply Leave Now</a>
      `,
    );
  },
};
