import { prisma } from '../../config/prisma';
import { emitErpUpdate } from '../collaboration/socket';

export interface CommissionActor {
  userId?: string;
  employeeId?: number;
  role?: string;
  email?: string;
  name?: string;
  companyAdminGranted?: boolean;
  permissions?: Record<string, { canRead?: boolean; canWrite?: boolean; canApprove?: boolean }>;
}

const SYSTEM_ADMIN_ROLES = new Set(['ADMIN', 'SUPER_ADMIN', 'SYSTEM_ADMIN']);
const HR_ROLES = new Set(['HR', 'HR_HEAD', 'HR_ADMIN', 'HR_MANAGER']);

export function isSystemAdminActor(actor: CommissionActor): boolean {
  const r = String(actor.role || '').trim().toUpperCase();
  return SYSTEM_ADMIN_ROLES.has(r) || actor.companyAdminGranted === true;
}

export function isHrOrSystemAdminActor(actor: CommissionActor): boolean {
  if (isSystemAdminActor(actor)) return true;
  const r = String(actor.role || '').trim().toUpperCase();
  return HR_ROLES.has(r);
}

export async function isHubAdminOrSystemAdminActor(actor: CommissionActor): Promise<boolean> {
  if (isSystemAdminActor(actor)) return true;
  const orConds: any[] = [];
  if (actor.email) orConds.push({ email: { equals: actor.email.trim(), mode: 'insensitive' } });
  if (actor.employeeId != null) {
    const emp = await prisma.employeeGeneralInfo
      .findUnique({ where: { employeeId: actor.employeeId }, select: { employeeCode: true } })
      .catch(() => null);
    if (emp?.employeeCode) orConds.push({ employeeCode: emp.employeeCode });
  }
  if (!orConds.length) return false;
  const row = await prisma.app2HubAdmin.findFirst({
    where: { isActive: true, OR: orConds },
    select: { id: true },
  });
  return Boolean(row);
}

export function hasSalesCommissionApprovePermission(actor: CommissionActor): boolean {
  if (isHrOrSystemAdminActor(actor)) return true;
  const p = actor.permissions?.CRM_COMMISSION_APPROVE;
  return Boolean(p && (p.canApprove === true || p.canWrite === true));
}

export const commissionService = {
  async getMySalesCommissionSummary(employeeId: number) {
    const [config, deals] = await Promise.all([
      (prisma as any).employeeSalesCommission.findUnique({ where: { employeeId } }),
      (prisma as any).dealCommission.findMany({
        where: { beneficiaryType: 'SALESPERSON', employeeId },
        orderBy: { createdAt: 'desc' },
      }),
    ]);

    const approvedTotal = deals
      .filter((d: any) => d.status === 'APPROVED')
      .reduce((s: number, d: any) => s + Number(d.commissionAmount || 0), 0);
    const pendingTotal = deals
      .filter((d: any) => d.status === 'PENDING')
      .reduce((s: number, d: any) => s + Number(d.commissionAmount || 0), 0);

    return {
      employeeId,
      commissionRate: config ? Number(config.commissionRate) : null,
      notes: config?.notes ?? null,
      updatedByName: config?.updatedByName ?? null,
      updatedAt: config?.updatedAt ?? null,
      approvedTotal,
      pendingTotal,
      deals: deals.map((d: any) => ({
        ...d,
        dealAmount: Number(d.dealAmount || 0),
        commissionRate: Number(d.commissionRate || 0),
        commissionAmount: Number(d.commissionAmount || 0),
      })),
    };
  },

  async listEmployeeSalesCommissions(actor: CommissionActor) {
    if (!isHrOrSystemAdminActor(actor)) {
      throw new Error('Only HR or System Admin can view all employee sales commissions');
    }
    const [configs, employees] = await Promise.all([
      (prisma as any).employeeSalesCommission.findMany({ orderBy: { updatedAt: 'desc' } }),
      prisma.employeeGeneralInfo.findMany({
        where: { employee: { status: 'ACTIVE' } },
        select: { employeeId: true, fullName: true, employeeCode: true, designation: true, department: true },
        orderBy: { fullName: 'asc' },
      }),
    ]);
    const byEmp = new Map<number, any>(configs.map((c: any) => [c.employeeId, c]));
    return employees.map((e) => {
      const c = byEmp.get(e.employeeId);
      return {
        employeeId: e.employeeId,
        fullName: e.fullName,
        employeeCode: e.employeeCode,
        designation: e.designation,
        department: e.department,
        commissionRate: c ? Number(c.commissionRate) : null,
        notes: c?.notes ?? null,
        updatedByName: c?.updatedByName ?? null,
        updatedAt: c?.updatedAt ?? null,
      };
    });
  },

  async upsertEmployeeSalesCommission(
    employeeId: number,
    input: { commissionRate: number; notes?: string | null },
    actor: CommissionActor,
  ) {
    if (!isHrOrSystemAdminActor(actor)) {
      throw new Error('Only HR or System Admin can set salesperson commission rates');
    }
    const rate = Number(input.commissionRate);
    if (!Number.isFinite(rate) || rate < 0 || rate > 100) {
      throw new Error('Commission rate must be between 0 and 100');
    }
    const saved = await (prisma as any).employeeSalesCommission.upsert({
      where: { employeeId },
      create: {
        employeeId,
        commissionRate: rate,
        notes: input.notes?.trim() || null,
        updatedById: actor.userId || null,
        updatedByName: actor.name || null,
      },
      update: {
        commissionRate: rate,
        notes: input.notes?.trim() || null,
        updatedById: actor.userId || null,
        updatedByName: actor.name || null,
      },
    });
    try {
      emitErpUpdate('crm', 'commissions', 'sales-rate-updated');
    } catch (_) {}
    return {
      ...saved,
      commissionRate: Number(saved.commissionRate),
    };
  },

  /**
   * Automatically create PENDING deal commissions when a deal is confirmed (BOOKING_CONFIRMED):
   * 1) PARTNER commission (if CP / Hub Partner linked) -> for Hub Admin / System Admin approval
   * 2) SALESPERSON commission (if assigned salesperson has a rate or assignment) -> for HR / System Admin approval
   */
  async createDealCommissionsForBooking(leadId: string) {
    const lead = await prisma.crmLead.findUnique({
      where: { id: leadId },
      include: {
        assignedTo: { include: { generalInfo: { select: { fullName: true } } } },
        telecaller: { include: { generalInfo: { select: { fullName: true } } } },
        loanApplication: { select: { disbursedAmount: true } },
      },
    });
    if (!lead) return;

    const cf = (lead.customFields as Record<string, any>) || {};
    const rawDealAmount =
      cf.bookingAmount ??
      cf.dealValue ??
      cf.agreementValue ??
      cf.totalAmount ??
      cf.deal_amount ??
      lead.loanApplication?.disbursedAmount ??
      0;
    const dealAmount = Number.isFinite(Number(rawDealAmount)) ? Math.max(0, Number(rawDealAmount)) : 0;

    // 1. Partner (CP / CA / DSA) commission
    if (lead.hubPartnerId || lead.channelPartnerName) {
      let partnerMeta: any = null;
      if (lead.hubPartnerId) {
        partnerMeta = await (prisma as any).hubPartnerAssignment.findUnique({
          where: { hubPartnerId: lead.hubPartnerId },
        });
      }
      const partnerRate = partnerMeta?.commissionRate != null ? Number(partnerMeta.commissionRate) : 0;
      const partnerAmount = Number(((dealAmount * partnerRate) / 100).toFixed(2));
      const existingPartner = await (prisma as any).dealCommission.findUnique({
        where: { leadId_beneficiaryType: { leadId: lead.id, beneficiaryType: 'PARTNER' } },
      });
      if (!existingPartner) {
        await (prisma as any).dealCommission.create({
          data: {
            leadId: lead.id,
            leadName: lead.name,
            leadPhone: lead.phone,
            beneficiaryType: 'PARTNER',
            hubPartnerId: lead.hubPartnerId || null,
            partnerName: lead.channelPartnerName || partnerMeta?.companyOrFirmName || partnerMeta?.contactPersonName || 'Channel Partner',
            dealAmount,
            commissionRate: partnerRate,
            commissionAmount: partnerAmount,
            status: 'PENDING',
          },
        });
      }
    }

    // 2. Assigned Salesperson commission
    const salesEmpId = lead.assignedToId ?? lead.telecallerId ?? null;
    if (salesEmpId != null) {
      const salesEmpName =
        lead.assignedTo?.generalInfo?.fullName ||
        lead.telecaller?.generalInfo?.fullName ||
        `Employee #${salesEmpId}`;
      const empComm = await (prisma as any).employeeSalesCommission.findUnique({
        where: { employeeId: salesEmpId },
      });
      const salesRate = empComm ? Number(empComm.commissionRate) : 0;
      const salesAmount = Number(((dealAmount * salesRate) / 100).toFixed(2));
      const existingSales = await (prisma as any).dealCommission.findUnique({
        where: { leadId_beneficiaryType: { leadId: lead.id, beneficiaryType: 'SALESPERSON' } },
      });
      if (!existingSales) {
        await (prisma as any).dealCommission.create({
          data: {
            leadId: lead.id,
            leadName: lead.name,
            leadPhone: lead.phone,
            beneficiaryType: 'SALESPERSON',
            employeeId: salesEmpId,
            employeeName: salesEmpName,
            dealAmount,
            commissionRate: salesRate,
            commissionAmount: salesAmount,
            status: 'PENDING',
          },
        });
      }
    }

    try {
      emitErpUpdate('crm', 'commissions', 'deal-created');
    } catch (_) {}
    try {
      const { notifyUsers } = await import('../push/notifyUsers');
      const hubAdmins = await prisma.app2HubAdmin.findMany({
        where: { isActive: true, userId: { not: null } },
        select: { userId: true },
      });
      const adminIds = hubAdmins.map((a) => a.userId).filter((u): u is string => Boolean(u));
      if (adminIds.length) {
        void notifyUsers({
          userIds: adminIds,
          title: 'Booking confirmed — commission pending',
          body: `Commission approval pending for ${lead.name || 'deal'}`,
          kind: 'crm_commission',
          path: '/crm/partners',
          id: `comm-created:${lead.id}`,
          catalogKey: 'crm_lead',
          skipPermissionFilter: true,
        });
      }
    } catch (_) {}
  },

  async listDealCommissions(
    actor: CommissionActor,
    filters?: { beneficiaryType?: string; status?: string },
  ) {
    const isSysAdmin = isSystemAdminActor(actor);
    const isHrOrPerm = hasSalesCommissionApprovePermission(actor);
    const isHub = await isHubAdminOrSystemAdminActor(actor);

    const where: any = {};
    if (filters?.status && filters.status !== 'ALL') {
      where.status = filters.status.toUpperCase();
    }
    if (filters?.beneficiaryType && filters.beneficiaryType !== 'ALL') {
      where.beneficiaryType = filters.beneficiaryType.toUpperCase();
    }

    if (!isSysAdmin) {
      const allowedOr: any[] = [];
      if (isHub) allowedOr.push({ beneficiaryType: 'PARTNER' });
      if (isHrOrPerm) allowedOr.push({ beneficiaryType: 'SALESPERSON' });
      if (actor.employeeId != null) {
        allowedOr.push({ beneficiaryType: 'SALESPERSON', employeeId: actor.employeeId });
      }
      if (!allowedOr.length) return [];
      where.AND = [{ OR: allowedOr }];
    }

    const rows = await (prisma as any).dealCommission.findMany({
      where,
      orderBy: [{ status: 'asc' }, { createdAt: 'desc' }],
      take: 250,
    });

    return rows.map((r: any) => ({
      ...r,
      dealAmount: Number(r.dealAmount || 0),
      commissionRate: Number(r.commissionRate || 0),
      commissionAmount: Number(r.commissionAmount || 0),
      canApprove:
        r.beneficiaryType === 'PARTNER'
          ? isHub
          : isHrOrPerm,
    }));
  },

  async approveOrRejectDealCommission(
    id: string,
    input: {
      action: 'APPROVE' | 'REJECT';
      dealAmount?: number;
      commissionRate?: number;
      commissionAmount?: number;
      rejectionReason?: string;
      remarks?: string;
    },
    actor: CommissionActor,
  ) {
    const existing = await (prisma as any).dealCommission.findUnique({ where: { id } });
    if (!existing) throw new Error('Deal commission record not found');

    if (existing.beneficiaryType === 'PARTNER') {
      const ok = await isHubAdminOrSystemAdminActor(actor);
      if (!ok) {
        throw new Error('Only Hub Admin or System Admin can approve/reject Partner commissions');
      }
    } else {
      const ok = hasSalesCommissionApprovePermission(actor);
      if (!ok) {
        throw new Error('Only HR, System Admin, or users with Approve Sales Commissions permission can approve/reject Salesperson commissions');
      }
    }

    const dealAmount = input.dealAmount != null ? Number(input.dealAmount) : Number(existing.dealAmount || 0);
    const commissionRate = input.commissionRate != null ? Number(input.commissionRate) : Number(existing.commissionRate || 0);
    const commissionAmount =
      input.commissionAmount != null
        ? Number(input.commissionAmount)
        : Number(((dealAmount * commissionRate) / 100).toFixed(2));

    const isApprove = input.action === 'APPROVE';
    const updated = await (prisma as any).dealCommission.update({
      where: { id },
      data: {
        dealAmount,
        commissionRate,
        commissionAmount,
        status: isApprove ? 'APPROVED' : 'REJECTED',
        approvedById: actor.userId || null,
        approvedByName: actor.name || null,
        approvedAt: new Date(),
        rejectionReason: !isApprove ? (input.rejectionReason?.trim() || null) : null,
        remarks: input.remarks?.trim() || existing.remarks || null,
      },
    });

    try {
      emitErpUpdate('crm', 'commissions', isApprove ? 'approved' : 'rejected');
    } catch (_) {}
    if (updated.beneficiaryType === 'SALESPERSON' && updated.employeeId != null) {
      try {
        const { notifyUsers } = await import('../push/notifyUsers');
        const users = await prisma.user.findMany({
          where: { employeeId: Number(updated.employeeId), isActive: true, deletedAt: null },
          select: { id: true },
        });
        if (users.length) {
          void notifyUsers({
            userIds: users.map((u) => u.id),
            title: isApprove ? 'Sales commission approved' : 'Sales commission rejected',
            body: `Deal commission for ${updated.leadName || 'booking'} (${updated.status})`,
            kind: 'crm_commission',
            path: '/crm/partners',
            id: `comm-decision:${updated.id}:${updated.status}`,
            catalogKey: 'crm_lead',
            skipPermissionFilter: true,
          });
        }
      } catch (_) {}
    }

    return {
      ...updated,
      dealAmount: Number(updated.dealAmount || 0),
      commissionRate: Number(updated.commissionRate || 0),
      commissionAmount: Number(updated.commissionAmount || 0),
    };
  },
};
