import { Router, Request, Response } from 'express';
import { requireAuth } from '../../middleware/auth';

const p = (v: string | string[]) => (Array.isArray(v) ? v[0] : v);
import { requirePermission, requireFeatureOrParent } from '../../middleware/rbac';
import { ok, fail } from '../../utils/response';
import { leaveApplicationService } from './leaveApplication.service';
import { leaveAdminService } from './leaveAdmin.service';
import { absenceLwpService } from './absenceLwp.service';

export const leaveRouter = Router();

// Any authenticated user may be a reporting manager; authorization is enforced
// per LeaveApprovalStep.approverUserId inside the workflow service.
// LEAVE_APPROVE / LEAVE APPROVE|WRITE enable admin override on approve/reject.

// ─── Employee: apply / cancel / view own leaves ─────────────────────────────

leaveRouter.post('/apply', requireAuth, requireFeatureOrParent('LEAVE_APPLY', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const employeeId = Number(req.user!.employeeId);
    if (!employeeId) return res.status(400).json(fail('Employee ID not found in token'));
    const app = await leaveApplicationService.apply({
      ...req.body,
      employeeId,
      appliedBy: req.user!.id,
      isAppliedByAdmin: false,
    });
    return res.status(201).json(ok(app));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

leaveRouter.post('/applications/:id/cancel', requireAuth, requireFeatureOrParent('LEAVE_APPLY', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    await leaveApplicationService.cancel(p(req.params.id), req.user!.id, Number(req.user!.employeeId));
    return res.json(ok({ cancelled: true }));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

leaveRouter.get('/my/applications', requireAuth, requirePermission('LEAVE', 'READ'), async (req: Request, res: Response) => {
  const employeeId = Number(req.user!.employeeId);
  const q = req.query as Record<string, string>;
  const result = await leaveApplicationService.list({
    employeeId,
    status: q.status || undefined,
    year: q.year ? Number(q.year) : undefined,
    page: q.page ? Number(q.page) : 0,
    limit: q.limit ? Number(q.limit) : 20,
  });
  return res.json(ok(result));
});

leaveRouter.get('/my/balances', requireAuth, requirePermission('LEAVE', 'READ'), async (req: Request, res: Response) => {
  const employeeId = Number(req.user!.employeeId);
  const year = req.query.year ? Number(String(req.query.year)) : undefined;
  const balances = await leaveApplicationService.getBalances(employeeId, year);
  return res.json(ok(balances));
});

leaveRouter.get('/my/pending-approvals', requireAuth, async (req: Request, res: Response) => {
  const approverUserId = String(req.user!.id);
  const role = String(req.user!.roleName ?? req.user!.role ?? '').toUpperCase();
  const privilegedAdmin = ['ADMIN', 'HR', 'HR_MANAGER'].includes(role);
  const apps = await leaveApplicationService.getPendingForApprover(approverUserId, { privilegedAdmin });
  return res.json(ok(apps));
});

leaveRouter.get('/applications/:id', requireAuth, async (req: Request, res: Response) => {
  const app = await leaveApplicationService.getById(p(req.params.id));
  if (!app) return res.status(404).json(fail('Not found'));
  return res.json(ok(app));
});

// ─── Approver: approve / reject ─────────────────────────────────────────────

function hasLeaveApprovePermission(req: Request): boolean {
  const perms = req.user?.permissions ?? {};
  const feature = perms['LEAVE_APPROVE'] ?? [];
  const parent = perms['LEAVE'] ?? [];
  return (
    feature.includes('APPROVE') ||
    feature.includes('WRITE') ||
    parent.includes('APPROVE') ||
    parent.includes('WRITE')
  );
}

leaveRouter.post('/applications/:id/approve', requireAuth, async (req: Request, res: Response) => {
  try {
    const approverUserId = String(req.user!.id);
    const role = String(req.user!.roleName ?? req.user!.role ?? '').toUpperCase();
    // Matrix LEAVE_APPROVE (or LEAVE APPROVE/WRITE) enables admin override; step approvers still pass via service.
    const allowAdminOverride =
      hasLeaveApprovePermission(req) || ['ADMIN', 'HR', 'HR_MANAGER'].includes(role);
    const result = await leaveAdminService.approveStep(
      p(req.params.id),
      approverUserId,
      req.user!.id,
      String(req.body.remarks ?? ''),
      { allowAdminOverride },
    );
    return res.json(ok(result));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

leaveRouter.post('/applications/:id/reject', requireAuth, async (req: Request, res: Response) => {
  try {
    const approverUserId = String(req.user!.id);
    const role = String(req.user!.roleName ?? req.user!.role ?? '').toUpperCase();
    const allowAdminOverride =
      hasLeaveApprovePermission(req) || ['ADMIN', 'HR', 'HR_MANAGER'].includes(role);
    const result = await leaveAdminService.rejectStep(
      p(req.params.id),
      approverUserId,
      req.user!.id,
      String(req.body.remarks ?? ''),
      { allowAdminOverride },
    );
    return res.json(ok(result));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// ─── Admin: applications list ────────────────────────────────────────────────

leaveRouter.get('/admin/applications', requireAuth, requirePermission('LEAVE', 'READ'), async (req: Request, res: Response) => {
  const q = req.query as Record<string, string>;
  const result = await leaveApplicationService.list({
    employeeId: q.employeeId ? Number(q.employeeId) : undefined,
    status: q.status || undefined,
    year: q.year ? Number(q.year) : undefined,
    page: q.page ? Number(q.page) : 0,
    limit: q.limit ? Number(q.limit) : 20,
  });
  return res.json(ok(result));
});

leaveRouter.post('/admin/apply', requireAuth, requireFeatureOrParent('LEAVE_APPLY', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const app = await leaveApplicationService.apply({
      ...req.body,
      appliedBy: req.user!.id,
      isAppliedByAdmin: true,
    });
    return res.status(201).json(ok(app));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// ─── Admin: leave types ──────────────────────────────────────────────────────

leaveRouter.get('/admin/types', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'READ'), async (_req, res) => {
  const types = await leaveAdminService.listTypes();
  return res.json(ok(types));
});

leaveRouter.post('/admin/types', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const lt = await leaveAdminService.upsertType(req.body);
    return res.json(ok(lt));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

leaveRouter.delete('/admin/types/:code', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const lt = await leaveAdminService.deleteType(p(req.params.code));
    return res.json(ok(lt));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// ─── Admin: settings ─────────────────────────────────────────────────────────

leaveRouter.get('/admin/settings', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'READ'), async (_req, res) => {
  const settings = await leaveAdminService.listSettings();
  return res.json(ok(settings));
});

leaveRouter.patch('/admin/settings/:key', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  const updated = await leaveAdminService.updateSetting(p(req.params.key), req.body.value, req.user!.id);
  return res.json(ok(updated));
});

// ─── Admin: public holidays ──────────────────────────────────────────────────

leaveRouter.get('/admin/holidays', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'READ'), async (req: Request, res: Response) => {
  const year = req.query.year ? Number(String(req.query.year)) : undefined;
  const holidays = await leaveAdminService.listHolidays(year);
  return res.json(ok(holidays));
});

leaveRouter.post('/admin/holidays', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const h = await leaveAdminService.addHoliday(req.body);
    return res.status(201).json(ok(h));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

leaveRouter.delete('/admin/holidays/:id', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  await leaveAdminService.deleteHoliday(p(req.params.id));
  return res.json(ok({ deleted: true }));
});

// ─── Admin: balance management ───────────────────────────────────────────────

leaveRouter.get('/admin/balances/:employeeId', requireAuth, requireFeatureOrParent(['LEAVE_BALANCE_ADJUST', 'LEAVE_SETTINGS'], 'LEAVE', 'READ'), async (req: Request, res: Response) => {
  const year = req.query.year ? Number(String(req.query.year)) : undefined;
  const balances = await leaveAdminService.getEmployeeBalances(Number(p(req.params.employeeId)), year);
  return res.json(ok(balances));
});

leaveRouter.post('/admin/balances/adjust', requireAuth, requireFeatureOrParent('LEAVE_BALANCE_ADJUST', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const result = await leaveAdminService.adjustBalance({ ...req.body, actorId: req.user!.id });
    return res.json(ok(result));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// ─── Admin: year-end ─────────────────────────────────────────────────────────

leaveRouter.post('/admin/year-end', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const year = req.body.year ?? new Date().getUTCFullYear();
    const result = await leaveAdminService.runYearEnd(year, req.user!.id);
    return res.json(ok(result));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// ─── Admin: workflow config ──────────────────────────────────────────────────

leaveRouter.get('/admin/workflow-config', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'READ'), async (_req, res) => {
  const config = await leaveAdminService.getWorkflowConfig();
  return res.json(ok(config));
});

leaveRouter.post('/admin/workflow-config/dept', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  const cfg = await leaveAdminService.setDeptApprover(req.body.department, req.body.hodEmployeeId, req.user!.id);
  return res.json(ok(cfg));
});

leaveRouter.post('/admin/workflow-config/institute', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  const cfg = await leaveAdminService.setInstituteApprover(req.body.institute, req.body.hoiEmployeeId, req.user!.id);
  return res.json(ok(cfg));
});

leaveRouter.post('/admin/workflow-config/global', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  const cfg = await leaveAdminService.setGlobalApprover(
    req.body.vcEmployeeId ?? null,
    req.body.registrarEmployeeId ?? null,
    req.user!.id,
  );
  return res.json(ok(cfg));
});

// ─── Admin: absences ─────────────────────────────────────────────────────────

leaveRouter.get('/admin/absences', requireAuth, requirePermission('LEAVE', 'READ'), async (req: Request, res: Response) => {
  const q = req.query as Record<string, string>;
  const absences = await absenceLwpService.listAbsences({
    employeeId: q.employeeId ? Number(q.employeeId) : undefined,
    year: q.year ? Number(q.year) : undefined,
    month: q.month ? Number(q.month) : undefined,
  });
  return res.json(ok(absences));
});

leaveRouter.post('/admin/absences/mark', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const record = await absenceLwpService.markAbsent({
      employeeId: Number(req.body.employeeId),
      date: new Date(req.body.date),
      actorId: req.user!.id,
    });
    return res.status(201).json(ok(record));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// ─── Work From Home (WFH) ───────────────────────────────────────────────────

leaveRouter.get('/wfh/eligibility', requireAuth, async (req: Request, res: Response) => {
  try {
    const role = String(req.user?.roleName ?? req.user?.role ?? '').toUpperCase();
    const isAdmin = ['ADMIN', 'HR', 'HR_MANAGER'].includes(role);
    const employeeId = Number(req.user?.employeeId);
    let isEligible = false;
    if (employeeId) {
      isEligible = await leaveAdminService.isEmployeeWfhAllowed(employeeId);
    }
    return res.json(ok({ eligible: isEligible || isAdmin, isSelectedEmployee: isEligible, isAdmin }));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

leaveRouter.get('/wfh/admin/config', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'READ'), async (req: Request, res: Response) => {
  try {
    const allowedEmployeeIds = await leaveAdminService.getWfhAllowedEmployeeIds();
    const employees = await prisma.employee.findMany({
      where: {
        status: 'ACTIVE',
        OR: [{ user: null }, { user: { isActive: true, deletedAt: null } }],
      },
      include: {
        generalInfo: {
          select: {
            fullName: true,
            employeeCode: true,
            designation: true,
            department: true,
          },
        },
      },
      orderBy: { id: 'asc' },
    });

    return res.json(
      ok({
        allowedEmployeeIds,
        employees: employees.map((e) => ({
          id: e.id,
          fullName: e.generalInfo?.fullName ?? `Employee #${e.id}`,
          employeeCode: e.generalInfo?.employeeCode ?? '',
          designation: e.generalInfo?.designation ?? '',
          department: e.generalInfo?.department ?? '',
        })),
      }),
    );
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

leaveRouter.post('/wfh/admin/config', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const rawIds = req.body.employeeIds;
    const employeeIds = Array.isArray(rawIds) ? rawIds.map(Number).filter((n: number) => Number.isFinite(n)) : [];
    await leaveAdminService.setWfhAllowedEmployeeIds(employeeIds, req.user!.id);
    return res.json(ok({ success: true, count: employeeIds.length }));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

leaveRouter.get('/wfh/admin/parallel-approvers', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'READ'), async (req: Request, res: Response) => {
  try {
    const selectedEmployeeIds = await leaveAdminService.getWfhParallelApproverEmployeeIds();
    const employees = await prisma.employee.findMany({
      where: { status: 'ACTIVE' },
      include: {
        generalInfo: {
          select: {
            fullName: true,
            employeeCode: true,
            designation: true,
            department: true,
          },
        },
      },
      orderBy: { id: 'asc' },
    });

    return res.json(
      ok({
        selectedEmployeeIds,
        employees: employees.map((e) => ({
          id: e.id,
          fullName: e.generalInfo?.fullName ?? `Employee #${e.id}`,
          employeeCode: e.generalInfo?.employeeCode ?? '',
          designation: e.generalInfo?.designation ?? '',
          department: e.generalInfo?.department ?? '',
        })),
      }),
    );
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

leaveRouter.post('/wfh/admin/parallel-approvers', requireAuth, requireFeatureOrParent('LEAVE_SETTINGS', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const rawIds = req.body.employeeIds;
    const employeeIds = Array.isArray(rawIds) ? rawIds.map(Number).filter((n: number) => Number.isFinite(n)) : [];
    await leaveAdminService.setWfhParallelApproverEmployeeIds(employeeIds, req.user!.id);
    return res.json(ok({ success: true, count: employeeIds.length }));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

leaveRouter.post('/wfh/apply', requireAuth, requireFeatureOrParent('LEAVE_APPLY', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const employeeId = Number(req.user!.employeeId);
    if (!employeeId) return res.status(400).json(fail('Employee ID not found in token'));
    const role = String(req.user?.roleName ?? req.user?.role ?? '').toUpperCase();
    const isAdmin = ['ADMIN', 'HR', 'HR_MANAGER'].includes(role);
    const isAllowed = await leaveAdminService.isEmployeeWfhAllowed(employeeId);
    if (!isAllowed && !isAdmin) {
      return res.status(403).json(fail('You are not authorized to apply for Work From Home (WFH). Please contact HR/Admin.'));
    }

    const isHalfDay = Boolean(req.body.isHalfDay);
    const halfDaySession = isHalfDay ? (String(req.body.halfDaySession || 'MORNING').toUpperCase() as 'MORNING' | 'AFTERNOON') : null;
    const fromDate = req.body.fromDate;
    const toDate = isHalfDay ? fromDate : (req.body.toDate || fromDate);

    if (!fromDate) {
      return res.status(400).json(fail('From Date is required'));
    }
    if (!toDate) {
      return res.status(400).json(fail('To Date is required'));
    }
    if (!req.body.reason || !String(req.body.reason).trim()) {
      return res.status(400).json(fail('Reason for Work From Home is required'));
    }

    const wfhType = await leaveAdminService.ensureWfhLeaveType();
    const app = await leaveApplicationService.apply({
      employeeId,
      leaveTypeId: wfhType.id,
      fromDate,
      toDate,
      reason: String(req.body.reason).trim(),
      appliedBy: req.user!.id,
      isAppliedByAdmin: false,
      isHalfDay,
      halfDaySession,
    });
    return res.status(201).json(ok(app));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

leaveRouter.put('/wfh/:id', requireAuth, requireFeatureOrParent('LEAVE_APPLY', 'LEAVE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const employeeId = Number(req.user!.employeeId);
    if (!employeeId) return res.status(400).json(fail('Employee ID not found in token'));
    const role = String(req.user?.roleName ?? req.user?.role ?? '').toUpperCase();
    const isAdmin = ['ADMIN', 'HR', 'HR_MANAGER'].includes(role);

    const isHalfDay = Boolean(req.body.isHalfDay);
    const halfDaySession = isHalfDay ? (String(req.body.halfDaySession || 'MORNING').toUpperCase() as 'MORNING' | 'AFTERNOON') : null;
    const fromDate = req.body.fromDate;
    const toDate = isHalfDay ? fromDate : (req.body.toDate || fromDate);

    if (!fromDate) {
      return res.status(400).json(fail('From Date is required'));
    }
    if (!toDate) {
      return res.status(400).json(fail('To Date is required'));
    }
    if (!req.body.reason || !String(req.body.reason).trim()) {
      return res.status(400).json(fail('Reason for Work From Home is required'));
    }

    const updated = await leaveApplicationService.updateWfh(String(req.params.id), {
      employeeId,
      fromDate,
      toDate,
      reason: String(req.body.reason).trim(),
      isHalfDay,
      halfDaySession,
      isAppliedByAdmin: isAdmin,
    });
    return res.json(ok(updated));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

leaveRouter.get('/wfh/my-applications', requireAuth, async (req: Request, res: Response) => {
  try {
    const employeeId = Number(req.user!.employeeId);
    if (!employeeId) return res.status(400).json(fail('Employee ID not found in token'));
    const wfhType = await leaveAdminService.ensureWfhLeaveType();
    const apps = await prisma.leaveApplication.findMany({
      where: { employeeId, leaveTypeId: wfhType.id },
      orderBy: { appliedAt: 'desc' },
      include: {
        leaveType: { select: { name: true, code: true } },
        approvalSteps: {
          where: { isSuperseded: false },
          orderBy: { stepNumber: 'asc' },
        },
      },
    });
    return res.json(ok(apps));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// ─── Leave types (public) ────────────────────────────────────────────────────

leaveRouter.get('/types', requireAuth, async (req: Request, res: Response) => {
  const employeeId = Number(req.user?.employeeId);
  const role = String(req.user?.roleName ?? req.user?.role ?? '').toUpperCase();
  const isAdmin = ['ADMIN', 'HR', 'HR_MANAGER'].includes(role);

  let isWfhAllowed = false;
  if (employeeId) {
    isWfhAllowed = await leaveAdminService.isEmployeeWfhAllowed(employeeId);
  }

  const types = await prisma.leaveType.findMany({ where: { isActive: true }, orderBy: { code: 'asc' } });
  const filtered = types.filter((t) => {
    if (t.code === 'WFH' && !isWfhAllowed && !isAdmin) return false;
    return true;
  });
  return res.json(ok(filtered));
});

import { prisma } from '../../config/prisma';

