import { prisma } from '../../config/prisma';
import { leaveBalanceService } from './leaveBalance.service';

/**
 * WFH parallel final authorities are checkbox-selected employees from leave settings
 * (`wfh_parallel_approver_employee_ids`). Notified with the 1st reporting tier; may fully approve anytime.
 * Steps use approverRole REGISTRAR so existing parallel-role checks continue to work.
 */
export const WFH_PARALLEL_ROLES = new Set(['REGISTRAR', 'VC']);

export function isWfhParallelRole(role: string | null | undefined): boolean {
  return WFH_PARALLEL_ROLES.has(String(role ?? '').toUpperCase());
}

async function getLeaveSettingInt(key: string): Promise<number | null> {
  const row = await prisma.leaveSetting.findUnique({ where: { key } });
  if (!row) return null;
  const raw = String(row.value ?? '').trim();
  if (!raw || raw.toLowerCase() === 'null') return null;
  const n = Number(raw);
  return Number.isFinite(n) ? n : null;
}

async function getLeaveSettingJsonNumberArray(key: string): Promise<number[]> {
  const row = await prisma.leaveSetting.findUnique({ where: { key } });
  if (!row?.value) return [];
  try {
    const parsed = JSON.parse(row.value);
    if (!Array.isArray(parsed)) return [];
    return parsed.map(Number).filter((n) => Number.isFinite(n));
  } catch {
    return [];
  }
}

/** Resolve parallel WFH final approvers from checkbox-selected employee IDs only. */
async function resolveWfhParallelApprovers(excludeUserIds: Set<string>): Promise<
  Array<{ userId: string; approverRole: 'REGISTRAR' | 'VC' }>
> {
  const out: Array<{ userId: string; approverRole: 'REGISTRAR' | 'VC' }> = [];
  const seen = new Set(excludeUserIds);

  const employeeIds = await getLeaveSettingJsonNumberArray('wfh_parallel_approver_employee_ids');
  if (!employeeIds.length) return out;

  const users = await prisma.user.findMany({
    where: {
      employeeId: { in: employeeIds },
      isActive: true,
      deletedAt: null,
    },
    select: { id: true },
  });

  for (const u of users) {
    if (!u.id || seen.has(u.id)) continue;
    seen.add(u.id);
    out.push({ userId: u.id, approverRole: 'REGISTRAR' });
  }

  return out;
}

function addHours(d: Date, hours: number): Date {
  const out = new Date(d);
  out.setHours(out.getHours() + hours);
  return out;
}

/** Map step role → leave setting key for that layer's approval window. */
function windowSettingKeyForRole(approverRole: string): string {
  switch (approverRole) {
    case 'FIRST_REPORTING':
    case 'HOD':
      return 'hod_window_hours';
    case 'SECOND_REPORTING':
    case 'HOI':
      return 'hoi_window_hours';
    case 'THIRD_REPORTING':
    case 'VC':
    case 'REGISTRAR':
      return 'global_window_hours';
    default:
      return 'approver_window_hours';
  }
}

/** True when user role or employee designation is Admin (final authority in this project). */
async function isAdminAuthority(userId: string): Promise<boolean> {
  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: {
      role: { select: { name: true } },
      employee: { select: { generalInfo: { select: { designation: true } } } },
    },
  });
  if (!user) return false;
  const role = String(user.role?.name ?? '').toUpperCase();
  if (['ADMIN', 'HR', 'HR_MANAGER', 'SUPER_ADMIN'].includes(role)) return true;
  const designation = String(user.employee?.generalInfo?.designation ?? '')
    .trim()
    .toUpperCase();
  return ['ADMIN', 'HR', 'HR_MANAGER', 'HR MANAGER', 'DIRECTOR'].includes(designation);
}

async function resolveApprovers(employeeId: number) {
  const gi = await prisma.employeeGeneralInfo.findUnique({
    where: { employeeId },
    select: {
      firstApproverUserId: true,
      secondApproverUserId: true,
      thirdApproverUserId: true,
      firstReportingId: true,
      secondReportingId: true,
      thirdReportingId: true,
    },
  });
  if (!gi) throw new Error('Employee general info not found');

  const employee = await prisma.employee.findUnique({
    where: { id: employeeId },
    select: { userId: true },
  });
  const selfUserId =
    employee?.userId && !employee.userId.startsWith('pending-') ? employee.userId : null;

  const legacyIds = [gi.firstReportingId, gi.secondReportingId, gi.thirdReportingId].filter(
    (x): x is number => typeof x === 'number' && Number.isFinite(x),
  );

  const legacyEmployees = legacyIds.length
    ? await prisma.employee.findMany({
        where: { id: { in: legacyIds } },
        select: { id: true, userId: true },
      })
    : [];

  const legacyUserId = (empId: number | null) => {
    if (empId == null) return null;
    const userId = legacyEmployees.find((e) => e.id === empId)?.userId ?? null;
    if (!userId || userId.startsWith('pending-')) return null;
    return userId;
  };

  const normalize = (userId: string | null | undefined): string | null => {
    if (!userId) return null;
    // Self cannot approve own leave — treat as NULL (bypass)
    if (selfUserId && userId === selfUserId) return null;
    return userId;
  };

  // Only 1st → 2nd → 3rd. Last non-null is final.
  // If a layer is Admin (role/designation), that layer is final — do not add later layers.
  const raw = [
    normalize(gi.firstApproverUserId ?? legacyUserId(gi.firstReportingId)),
    normalize(gi.secondApproverUserId ?? legacyUserId(gi.secondReportingId)),
    normalize(gi.thirdApproverUserId ?? legacyUserId(gi.thirdReportingId)),
  ];

  const firstApproverUserId = raw[0];
  let secondApproverUserId = raw[1];
  let thirdApproverUserId = raw[2];

  if (firstApproverUserId && (await isAdminAuthority(firstApproverUserId))) {
    secondApproverUserId = null;
    thirdApproverUserId = null;
  } else if (secondApproverUserId && (await isAdminAuthority(secondApproverUserId))) {
    thirdApproverUserId = null;
  }

  return { firstApproverUserId, secondApproverUserId, thirdApproverUserId };
}

function isPendingStep(s: { action: unknown; isSuperseded: boolean }) {
  return !s.isSuperseded && (s.action === null || typeof s.action === 'undefined');
}

export const leaveApprovalWorkflowService = {
  /**
   * Creates sequential approval steps from profile reporting managers:
   * 1st → 2nd → 3rd (final). NULL layers are omitted (bypassed).
   * Only the first active tier gets a timeout window; later tiers start when they become current.
   */
  async createStepsForApplication(applicationId: string) {
    const app = await prisma.leaveApplication.findUnique({
      where: { id: applicationId },
      select: {
        id: true,
        employeeId: true,
        leaveType: { select: { code: true } },
      },
    });
    if (!app) throw new Error('Application not found');

    const isWfh = String(app.leaveType?.code ?? '').toUpperCase() === 'WFH';

    const [firstHours, secondHours, thirdHours, fallbackHours] = await Promise.all([
      getLeaveSettingInt('hod_window_hours'),
      getLeaveSettingInt('hoi_window_hours'),
      getLeaveSettingInt('global_window_hours'),
      getLeaveSettingInt('approver_window_hours'),
    ]);

    const now = new Date();
    const windowFor = (hours: number | null): Date | undefined => {
      const h = hours ?? fallbackHours;
      return h ? addHours(now, h) : undefined;
    };

    const { firstApproverUserId, secondApproverUserId, thirdApproverUserId } =
      await resolveApprovers(app.employeeId);

    type StepRow = {
      stepNumber: number;
      approverRole: any;
      approverUserId: string | null;
      windowExpiresAt?: Date;
    };
    const steps: StepRow[] = [];

    let stepNumber = 1;
    if (firstApproverUserId) {
      steps.push({
        stepNumber,
        approverRole: 'FIRST_REPORTING',
        approverUserId: firstApproverUserId,
        windowExpiresAt: windowFor(firstHours),
      });
      stepNumber += 1;
    }
    if (secondApproverUserId) {
      // Window starts only when this tier becomes current (after prior approve / escalate)
      steps.push({
        stepNumber,
        approverRole: 'SECOND_REPORTING',
        approverUserId: secondApproverUserId,
      });
      stepNumber += 1;
    }
    if (thirdApproverUserId) {
      steps.push({
        stepNumber,
        approverRole: 'THIRD_REPORTING',
        approverUserId: thirdApproverUserId,
      });
      stepNumber += 1;
    }

    // If only 2nd/3rd exist, first created step needs its window now
    if (steps.length > 0 && !steps[0].windowExpiresAt) {
      const role = steps[0].approverRole as string;
      const hours =
        role === 'SECOND_REPORTING'
          ? secondHours
          : role === 'THIRD_REPORTING'
            ? thirdHours
            : firstHours;
      steps[0].windowExpiresAt = windowFor(hours);
    }

    if (steps.length === 0) {
      // Fallback to active Admin/HR user so applications can always be reviewed
      const fallbackRoles = await prisma.role.findMany({ select: { id: true, name: true } });
      const fallbackRoleIds = fallbackRoles
        .filter((r) => {
          const key = String(r.name ?? '').toUpperCase().replace(/[\s_-]+/g, '');
          return key === 'ADMIN' || key === 'HR' || key === 'HRMANAGER';
        })
        .map((r) => r.id);
      const fallbackAdmin = await prisma.user.findFirst({
        where: {
          roleId: { in: fallbackRoleIds },
          isActive: true,
        },
        select: { id: true },
      });
      steps.push({
        stepNumber: 1,
        approverRole: 'THIRD_REPORTING',
        approverUserId: fallbackAdmin ? fallbackAdmin.id : null,
        windowExpiresAt: windowFor(firstHours),
      });
    }

    // WFH: also route to checkbox-selected parallel final approvers
    if (isWfh) {
      const exclude = new Set(
        steps.map((s) => s.approverUserId).filter((id): id is string => Boolean(id)),
      );
      const parallel = await resolveWfhParallelApprovers(exclude);
      const firstWindow = steps[0]?.windowExpiresAt ?? windowFor(firstHours);
      for (const p of parallel) {
        steps.push({
          stepNumber: 1,
          approverRole: p.approverRole,
          approverUserId: p.userId,
          windowExpiresAt: firstWindow,
        });
      }
    }

    await prisma.leaveApprovalStep.createMany({
      data: steps.map((s) => ({
        applicationId: app.id,
        stepNumber: s.stepNumber,
        approverRole: s.approverRole,
        approverUserId: s.approverUserId,
        windowExpiresAt: s.windowExpiresAt,
      })),
    });

    return { created: steps.length };
  },

  /**
   * Starts the approval timeout window for the current pending tier
   * (used when a prior tier is approved / auto-escalated).
   */
  async startWindowForCurrentTier(applicationId: string) {
    const steps = await prisma.leaveApprovalStep.findMany({
      where: { applicationId, isSuperseded: false, action: null },
      orderBy: { stepNumber: 'asc' },
    });
    if (steps.length === 0) return;

    // Advance reporting-chain windows only (ignore WFH parallel finalizer steps)
    const reporting = steps.filter((s) => !isWfhParallelRole(String(s.approverRole)));
    if (reporting.length === 0) return;

    const minTier = Math.min(...reporting.map((s) => s.stepNumber));
    const current = reporting.filter((s) => s.stepNumber === minTier);
    if (current.every((s) => s.windowExpiresAt != null)) return;

    const role = String(current[0]?.approverRole ?? '');
    const [roleHours, fallbackHours] = await Promise.all([
      getLeaveSettingInt(windowSettingKeyForRole(role)),
      getLeaveSettingInt('approver_window_hours'),
    ]);
    const hours = roleHours ?? fallbackHours;
    if (!hours) return;

    const expiresAt = addHours(new Date(), hours);
    await prisma.leaveApprovalStep.updateMany({
      where: {
        applicationId,
        stepNumber: minTier,
        action: null,
        isSuperseded: false,
        windowExpiresAt: null,
        approverRole: { in: ['FIRST_REPORTING', 'SECOND_REPORTING', 'THIRD_REPORTING', 'HOD', 'HOI'] },
      },
      data: { windowExpiresAt: expiresAt },
    });
  },

  async approveOrReject(params: {
    applicationId: string;
    approverUserId: string;
    action: 'APPROVE' | 'REJECT';
    remarks?: string;
    actorId: string;
    /** ADMIN/HR may act on any current-tier step even if not the assigned approver. */
    allowAdminOverride?: boolean;
  }) {
    const { applicationId, approverUserId, action, remarks, actorId, allowAdminOverride } = params;
    const actorIsAdminFinal = (await isAdminAuthority(approverUserId)) || Boolean(allowAdminOverride);

    return prisma.$transaction(async (tx) => {
      const app = await tx.leaveApplication.findUnique({
        where: { id: applicationId },
        include: { approvalSteps: true, leaveType: { select: { code: true } } },
      });
      if (!app) throw new Error('Application not found');
      if (app.status !== 'PENDING') throw new Error('Application is not pending');

      const skipBalance = ['LWP', 'DL', 'AL', 'OT', 'WFH'].includes(app.leaveType?.code ?? '');

      const steps = app.approvalSteps;
      const reportingSteps = steps.filter((s) => !isWfhParallelRole(String(s.approverRole)));
      const finalReportingTier = reportingSteps.length
        ? Math.max(...reportingSteps.map((s) => s.stepNumber))
        : 0;
      const pendingSteps = steps.filter((s) => isPendingStep(s));
      const reportingPending = pendingSteps.filter(
        (s) => !isWfhParallelRole(String(s.approverRole)),
      );
      const parallelPending = pendingSteps.filter((s) =>
        isWfhParallelRole(String(s.approverRole)),
      );

      if (pendingSteps.length === 0) {
        if (!actorIsAdminFinal) {
          throw new Error('No pending approval steps');
        }

        // Admin override directly approves or rejects even if steps are empty or already finalized
        const finalStatus = action === 'REJECT' ? 'REJECTED' : 'APPROVED';
        await tx.leaveApprovalStep.create({
          data: {
            applicationId: app.id,
            stepNumber: (finalReportingTier || 0) + 1,
            approverRole: 'THIRD_REPORTING',
            approverUserId,
            action: action === 'REJECT' ? 'REJECTED' : 'APPROVED',
            remarks: remarks || (action === 'REJECT' ? 'Rejected by Admin' : 'Directly approved by Admin'),
            actionAt: new Date(),
          },
        });

        await tx.leaveApplication.update({
          where: { id: applicationId },
          data: { status: finalStatus },
        });

        if (action === 'REJECT') {
          if (!skipBalance) {
            const year = app.fromDate.getUTCFullYear();
            await leaveBalanceService.revertPending({
              employeeId: app.employeeId,
              leaveTypeId: app.leaveTypeId,
              year,
              days: app.totalDays,
              actorId,
              revertAction: 'REJECT_REVERT',
              context: `LeaveApplication:${applicationId}`,
            });
          }
        } else {
          if (!skipBalance) {
            const year = app.fromDate.getUTCFullYear();
            await leaveBalanceService.approve({
              employeeId: app.employeeId,
              leaveTypeId: app.leaveTypeId,
              year,
              days: app.totalDays,
              actorId,
              context: `LeaveApplication:${applicationId}`,
            });
          }
        }

        return { status: finalStatus };
      }

      const minReportingTier = reportingPending.length
        ? Math.min(...reportingPending.map((s) => s.stepNumber))
        : Number.POSITIVE_INFINITY;
      const tierPending = reportingPending.filter((s) => s.stepNumber === minReportingTier);

      const myParallelStep = parallelPending.find((s) => s.approverUserId === approverUserId);
      const myStep =
        myParallelStep ??
        tierPending.find((s) => s.approverUserId === approverUserId) ??
        (actorIsAdminFinal ? tierPending[0] ?? parallelPending[0] : undefined);
      if (!myStep) {
        throw new Error('Not authorized for current approval tier');
      }

      const isParallelFinalizer = isWfhParallelRole(String(myStep.approverRole));
      // Last reporting layer is final. WFH parallel finalizers or Admin override also final.
      const treatAsFinal =
        isParallelFinalizer ||
        minReportingTier >= finalReportingTier ||
        actorIsAdminFinal;
      const prismaAction =
        action === 'REJECT' ? 'REJECTED' : treatAsFinal ? 'APPROVED' : 'RECOMMENDED';

      await tx.leaveApprovalStep.update({
        where: { id: myStep.id },
        data: { action: prismaAction, remarks, actionAt: new Date() },
      });

      if (action === 'REJECT') {
        // Rejection is final — do not escalate to further reporting layers
        await tx.leaveApprovalStep.updateMany({
          where: { applicationId, id: { not: myStep.id }, action: null, isSuperseded: false },
          data: { isSuperseded: true },
        });

        await tx.leaveApplication.update({
          where: { id: applicationId },
          data: { status: 'REJECTED' },
        });

        if (!skipBalance) {
          const year = app.fromDate.getUTCFullYear();
          await leaveBalanceService.revertPending({
            employeeId: app.employeeId,
            leaveTypeId: app.leaveTypeId,
            year,
            days: app.totalDays,
            actorId,
            revertAction: 'REJECT_REVERT',
            context: `LeaveApplication:${applicationId}`,
          });
        }

        return { status: 'REJECTED' as const };
      }

      // Intermediate approve → stay PENDING; next reporting layer becomes current
      if (!treatAsFinal) {
        return { status: 'PENDING' as const };
      }

      // Final tier / Admin approve → leave APPROVED
      await tx.leaveApprovalStep.updateMany({
        where: {
          applicationId,
          id: { not: myStep.id },
          action: null,
          isSuperseded: false,
        },
        data: { isSuperseded: true },
      });

      await tx.leaveApplication.update({
        where: { id: applicationId },
        data: { status: 'APPROVED' },
      });

      if (!skipBalance) {
        const year = app.fromDate.getUTCFullYear();
        await leaveBalanceService.approve({
          employeeId: app.employeeId,
          leaveTypeId: app.leaveTypeId,
          year,
          days: app.totalDays,
          actorId,
          context: `LeaveApplication:${applicationId}`,
        });
      }

      return { status: 'APPROVED' as const };
    });
  },
};
