import { prisma } from '../../config/prisma';
import { notifyUsers } from './notifyUsers';
import { enqueueScheduledPush } from '../../jobs/push/pushSchedulers';

async function userIdForEmployee(employeeId: number | null | undefined): Promise<string | null> {
  if (employeeId == null || !Number.isFinite(Number(employeeId))) return null;
  const row = await prisma.user.findFirst({
    where: { employeeId: Number(employeeId), isActive: true, deletedAt: null },
    select: { id: true },
  });
  return row?.id ?? null;
}

/** Visitor alerts go to the host employee (product default). */
export async function notifyVisitorHost(opts: {
  hostEmployeeId: number;
  visitorName: string;
  event: 'EXPECTED' | 'CHECKED_IN';
  visitorId: string;
  expectedAt?: Date | null;
}) {
  const hostUserId = await userIdForEmployee(opts.hostEmployeeId);
  if (!hostUserId) return;

  const name = String(opts.visitorName || 'Visitor').trim() || 'Visitor';
  const isExpected = opts.event === 'EXPECTED';
  const title = isExpected ? 'Visitor expected' : 'Visitor checked in';
  const body = isExpected
    ? `${name} is expected at the front desk`
    : `${name} has checked in — please meet them`;
  const kind = isExpected ? 'visitor_expected' : 'visitor_checkin';
  const path = `/frontdesk/visitors?id=${encodeURIComponent(opts.visitorId)}`;

  await notifyUsers({
    userIds: [hostUserId],
    title,
    body,
    kind,
    path,
    persist: true,
    socket: true,
    push: true,
    id: `visitor:${opts.visitorId}:${opts.event}`,
    catalogKey: 'visitor_host',
    skipPermissionFilter: true,
  });

  // Schedule a reminder ~30 min before expected arrival (idempotent).
  if (isExpected && opts.expectedAt && opts.expectedAt.getTime() > Date.now() + 5 * 60 * 1000) {
    const delayMs = Math.max(0, opts.expectedAt.getTime() - 30 * 60 * 1000 - Date.now());
    try {
      await enqueueScheduledPush(
        {
          idempotencyKey: `visitor-expected:${opts.visitorId}`,
          type: 'visitor_expected',
          userIds: [hostUserId],
          title: 'Visitor arriving soon',
          body: `${name} is expected in about 30 minutes`,
          kind: 'visitor_expected',
          path,
        },
        { delayMs },
      );
    } catch (err) {
      console.warn('[visitorNotify] schedule failed:', err);
    }
  }
}

/** Notify Hub Admins and assigned salesperson when a duplicate lead is created (different CP/CA/DSA). */
export async function notifyHubAdminsDuplicateLead(opts: {
  leadId: string;
  customerName: string;
  partnerName?: string | null;
  partnerRole?: string | null;
  assignedToEmployeeId?: number | null;
}) {
  try {
    const [hubAdmins, empUserId] = await Promise.all([
      prisma.app2HubAdmin.findMany({
        where: { isActive: true, userId: { not: null } },
        select: { userId: true },
      }),
      userIdForEmployee(opts.assignedToEmployeeId),
    ]);
    const userIds = [
      ...hubAdmins.map((a) => a.userId).filter((u): u is string => Boolean(u)),
      ...(empUserId ? [empUserId] : []),
    ];
    if (!userIds.length) return;

    const role = opts.partnerRole || 'CP';
    const partner = opts.partnerName?.trim() || 'another partner';
    await notifyUsers({
      userIds,
      title: `Duplicate lead detected (${role})`,
      body: `${opts.customerName} visited with ${partner} — review duplicate in Hub/CRM`,
      kind: 'crm_duplicate',
      path: `/crm/leads/${encodeURIComponent(opts.leadId)}`,
      persist: true,
      socket: true,
      push: true,
      id: `crm-dup:${opts.leadId}`,
      catalogKey: 'crm_lead',
      skipPermissionFilter: true,
    });
  } catch (err) {
    console.warn('[visitorNotify] duplicate lead notify failed:', err);
  }
}
