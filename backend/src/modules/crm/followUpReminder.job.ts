import { prisma } from '../../config/prisma';
import { notifyUsers } from '../push/notifyUsers';
import { emitCrmUpdate } from '../collaboration/socket';

const IST_OFFSET_MS = 330 * 60 * 1000;
let running = false;

/**
 * Checks PENDING CRM follow-ups whose `(scheduledDate + scheduledTime) - remindBeforeMinutes`
 * is due, marks `remindedAt`, sends in-app + OS push notifications, and emits a CRM socket event
 * so the slide-in reminder card appears immediately in NB CRM.
 */
export async function runFollowUpReminders() {
  if (running) return;
  running = true;
  try {
    const nowMs = Date.now();
    const lookback = new Date(nowMs - 36 * 60 * 60 * 1000);
    const lookahead = new Date(nowMs + 36 * 60 * 60 * 1000);

    const pending = await prisma.crmFollowUp.findMany({
      where: {
        status: 'PENDING',
        remindedAt: null,
        remindBeforeMinutes: { not: null },
        scheduledDate: { gte: lookback, lte: lookahead },
        lead: { isDeleted: false },
      },
      include: {
        lead: {
          select: {
            id: true,
            name: true,
            phone: true,
            scope: true,
            assignedToId: true,
            telecallerId: true,
            channelPartnerName: true,
          },
        },
      },
      take: 100,
    });

    for (const fu of pending) {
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
      const scheduledUtcMs =
        Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate(), hh, mm, 0) - IST_OFFSET_MS;
      const remindMin = fu.remindBeforeMinutes ?? 10;
      const triggerAtMs = scheduledUtcMs - remindMin * 60 * 1000;

      if (nowMs < triggerAtMs || nowMs > scheduledUtcMs + 12 * 60 * 60 * 1000) {
        continue;
      }

      // Atomic claim so two workers/ticks never double-notify
      const claimed = await prisma.crmFollowUp.updateMany({
        where: { id: fu.id, remindedAt: null, status: 'PENDING' },
        data: { remindedAt: new Date(nowMs) },
      });
      if (claimed.count === 0) continue;

      const empIds = Array.from(
        new Set(
          [fu.assignedToId, fu.lead?.assignedToId, fu.lead?.telecallerId].filter(
            (id): id is number => typeof id === 'number' && id > 0,
          ),
        ),
      );

      let userIds: string[] = [];
      if (empIds.length > 0) {
        const users = await prisma.user.findMany({
          where: { employeeId: { in: empIds }, isActive: true, deletedAt: null },
          select: { id: true },
        });
        userIds = users.map((u) => u.id);
      } else if (fu.createdById) {
        userIds = [fu.createdById];
      }

      const minutesUntil = Math.max(0, Math.round((scheduledUtcMs - nowMs) / 60000));
      const timingLabel =
        minutesUntil <= 0 ? 'due now' : `in ${minutesUntil} min (${fu.scheduledTime})`;
      const leadLabel = fu.lead?.name?.trim() || fu.lead?.phone || 'Lead';

      if (userIds.length > 0) {
        await notifyUsers({
          userIds,
          title: `Follow-Up Reminder: ${leadLabel}`,
          body: `Call ${leadLabel} ${timingLabel}${fu.remarks ? ` · ${fu.remarks}` : ''}`,
          kind: 'crm_followup_reminder',
          path: '/crm/pre-sales',
          id: `fu-rem:${fu.id}`,
          catalogKey: 'crm_lead',
          skipPermissionFilter: true,
        }).catch(() => {});
      }

      try {
        emitCrmUpdate({
          event: 'follow-up-reminder',
          followUpId: fu.id,
          leadId: fu.leadId,
          leadName: leadLabel,
          phone: fu.lead?.phone || '',
          scheduledTime: fu.scheduledTime,
          minutesUntil,
          assignedToId: fu.assignedToId ?? fu.lead?.assignedToId ?? null,
          scope: fu.lead?.scope || 'NB_DEVELOPER',
        });
      } catch (_) {}
    }
  } catch (err) {
    console.warn('[FollowUpReminderJob] error:', err);
  } finally {
    running = false;
  }
}
