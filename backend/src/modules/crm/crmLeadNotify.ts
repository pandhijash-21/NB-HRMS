import { prisma } from '../../config/prisma';
import { emitCrmUpdate } from '../collaboration/socket';
import { notifyUsers } from '../push/notifyUsers';

export type CrmLeadNotifyReason =
  | 'webhook'
  | 'excel'
  | 'dispatch'
  | 'transfer'
  | 'manual'
  | 're_inquiry'
  | 'rebalance';

async function resolveAdminUserIds(_scope?: string): Promise<string[]> {
  const admins = await prisma.user.findMany({
    where: {
      isActive: true,
      deletedAt: null,
      OR: [
        {
          role: {
            name: {
              in: [
                'ADMIN',
                'SUPERADMIN',
                'SUPER_ADMIN',
                'SYSTEMADMIN',
                'SYSTEM_ADMIN',
                'SYSTEM_ADMINISTRATOR',
                'ITADMIN',
                'IT_ADMIN',
              ],
            },
          },
        },
        { companyAdminGranted: true },
      ],
    },
    select: { id: true },
    take: 250,
  });
  return [...new Set(admins.map((a) => a.id).filter(Boolean))];
}

async function resolveUserIdForEmployee(employeeId: number | null | undefined): Promise<string | null> {
  if (employeeId == null || !Number.isFinite(Number(employeeId))) return null;
  const emp = await prisma.employee.findUnique({
    where: { id: Number(employeeId) },
    select: { user: { select: { id: true } } },
  });
  return emp?.user?.id || null;
}

function reasonLabel(reason: CrmLeadNotifyReason): string {
  switch (reason) {
    case 'webhook':
      return 'Webhook / Ads';
    case 'excel':
      return 'Excel import';
    case 'dispatch':
      return 'Waiting list dispatch';
    case 'transfer':
      return 'Transfer';
    case 'manual':
      return 'Manual entry';
    case 're_inquiry':
      return 'Re-inquiry';
    case 'rebalance':
      return 'Smart workload rebalance';
    default:
      return 'CRM';
  }
}

/**
 * Notify the allocated telecaller (if any) and all admins when a lead arrives or is allocated.
 */
export async function notifyNewOrAllocatedLead(opts: {
  leadId: string;
  leadName?: string | null;
  phone?: string | null;
  telecallerEmployeeId?: number | null;
  scope?: string;
  campaignName?: string | null;
  reason: CrmLeadNotifyReason;
}): Promise<void> {
  try {
    const name = String(opts.leadName || '').trim() || 'Unnamed lead';
    const phone = String(opts.phone || '').trim() || 'N/A';
    const campaign = String(opts.campaignName || '').trim();
    const allocated = opts.telecallerEmployeeId != null && Number(opts.telecallerEmployeeId) > 0;
    const title = allocated ? 'New lead allocated' : 'New lead received';
    const bodyParts = [
      name,
      phone !== 'N/A' ? `(${phone})` : null,
      campaign ? `· ${campaign}` : null,
      `· ${reasonLabel(opts.reason)}`,
      allocated ? '' : '· Waiting List',
    ].filter(Boolean);
    const body = bodyParts.join(' ');
    const scopeQ = opts.scope ? `&scope=${encodeURIComponent(String(opts.scope))}` : '';
    const path = `/crm/pre-sales?leadId=${encodeURIComponent(opts.leadId)}${scopeQ}`;
    const kind = 'crm_lead';

    const recipientIds = new Set<string>();
    const telecallerUserId = await resolveUserIdForEmployee(opts.telecallerEmployeeId);
    if (telecallerUserId) recipientIds.add(telecallerUserId);

    for (const adminId of await resolveAdminUserIds(opts.scope)) {
      recipientIds.add(adminId);
    }

    const recipients = [...recipientIds];
    if (!recipients.length) return;

    // Inbox keeps name/campaign context; OS lock screen stays generic (no phone/PII).
    await notifyUsers({
      userIds: recipients,
      title,
      body,
      kind,
      path,
      persist: true,
      socket: true,
      push: true,
      pushBody: allocated
        ? `1 lead assigned to you${campaign ? ` · Campaign: ${campaign}` : ''} · ${reasonLabel(opts.reason)}`
        : `New lead received${campaign ? ` · Campaign: ${campaign}` : ''} · Waiting List`,
      id: opts.leadId,
    });
    emitCrmUpdate({ leadId: opts.leadId, reason: opts.reason, scope: opts.scope });
  } catch (err) {
    console.error('[CRM Lead Notify Error]:', err);
  }
}

function formatCampaignSummary(names: Iterable<string | null | undefined>): string {
  const unique = [...new Set([...names].map((n) => String(n || '').trim()).filter(Boolean))];
  if (unique.length === 0) return '';
  if (unique.length <= 2) return unique.join(', ');
  return `${unique.slice(0, 2).join(', ')} +${unique.length - 2} more`;
}

function formatScopeLabel(scope?: string): string {
  const s = String(scope || '').trim().toUpperCase();
  if (!s) return '';
  if (s === 'NB_FINSERVE') return ' · NB Finserve';
  if (s === 'NB_REALTY' || s === 'REAL_ESTATE') return ' · NB Realty';
  return ` · ${s}`;
}

/**
 * Batch-friendly notify: sends ONE summary push per assigned telecaller (with count,
 * campaign name & source) and ONE summary push to admins instead of one per lead.
 */
export async function notifyLeadsBatch(
  leads: Array<{
    leadId: string;
    leadName?: string | null;
    phone?: string | null;
    telecallerEmployeeId?: number | null;
    campaignName?: string | null;
  }>,
  opts: { scope?: string; reason: CrmLeadNotifyReason },
): Promise<void> {
  if (!leads.length) return;
  if (leads.length === 1) {
    await notifyNewOrAllocatedLead({
      ...leads[0],
      scope: opts.scope,
      reason: opts.reason,
    });
    return;
  }

  try {
    const scopeQ = opts.scope ? `?scope=${encodeURIComponent(String(opts.scope))}` : '';
    const path = `/crm/pre-sales${scopeQ}`;
    const scopeLabel = formatScopeLabel(opts.scope);
    const reasonText = reasonLabel(opts.reason);
    const ts = Date.now();

    const byTelecaller = new Map<number, typeof leads>();
    let waitingCount = 0;

    for (const lead of leads) {
      const empId = lead.telecallerEmployeeId != null ? Number(lead.telecallerEmployeeId) : 0;
      if (empId > 0) {
        const list = byTelecaller.get(empId) ?? [];
        list.push(lead);
        byTelecaller.set(empId, list);
      } else {
        waitingCount++;
      }
    }

    const notifiedUserIds = new Set<string>();

    for (const [empId, assignedLeads] of byTelecaller.entries()) {
      const userId = await resolveUserIdForEmployee(empId);
      if (!userId) continue;
      notifiedUserIds.add(userId);
      const count = assignedLeads.length;
      const campaignText = formatCampaignSummary(assignedLeads.map((l) => l.campaignName));
      const title = `${count} new ${count === 1 ? 'lead' : 'leads'} assigned to you`;
      const summaryBody = `${count} ${count === 1 ? 'lead' : 'leads'} assigned to you${
        campaignText ? ` · Campaign: ${campaignText}` : ''
      } · ${reasonText}${scopeLabel}`;

      await notifyUsers({
        userIds: [userId],
        title,
        body: summaryBody,
        pushBody: summaryBody,
        kind: 'crm_lead',
        path,
        persist: true,
        socket: true,
        push: true,
        id: `crm-batch-${opts.reason}:${empId}:${ts}`,
      });
    }

    const adminIds = (await resolveAdminUserIds(opts.scope)).filter(
      (id) => !notifiedUserIds.has(id),
    );
    if (adminIds.length > 0) {
      const total = leads.length;
      const allocatedCount = total - waitingCount;
      const campaignText = formatCampaignSummary(leads.map((l) => l.campaignName));
      const title = `${total} new leads (${reasonText})`;
      const summaryBody = `${total} leads${
        campaignText ? ` · Campaign: ${campaignText}` : ''
      } · ${allocatedCount} assigned${waitingCount > 0 ? `, ${waitingCount} waiting` : ''}${scopeLabel}`;

      await notifyUsers({
        userIds: adminIds,
        title,
        body: summaryBody,
        pushBody: summaryBody,
        kind: 'crm_lead',
        path,
        persist: true,
        socket: true,
        push: true,
        id: `crm-batch-admin-${opts.reason}:${ts}`,
      });
    }

    emitCrmUpdate({ reason: opts.reason, scope: opts.scope });
  } catch (err) {
    console.error('[CRM Batch Lead Notify Error]:', err);
  }
}
