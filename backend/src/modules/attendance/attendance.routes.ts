import { Router, Request, Response, NextFunction } from 'express';
import { requireAuth } from '../../middleware/auth';
import { requirePermission, requireSelfEmployeeOrPermission, requireAnyPermission } from '../../middleware/rbac';
import { hasCompanyAdminPrivileges, isAdminRole, isSuperAdminRole } from '../auth/permissions-map';
import { canonicalRoleKey } from '../../utils/displayName';
import { ok, fail } from '../../utils/response';
import { attendanceService } from './attendance.service';

/** Admin, System Administrator, HR, and HR Manager, including title-cased role names. */
function canUseAttendanceAdmin(req: Request): boolean {
  const role = String(req.user?.roleName ?? req.user?.role ?? '');
  if (isAdminRole(role) || hasCompanyAdminPrivileges(role, req.user?.companyAdminGranted)) {
    return true;
  }
  const key = canonicalRoleKey(role);
  return key === 'HR' || key === 'HRMANAGER';
}

function hasAttendanceReportPermission(req: Request): boolean {
  const perms = req.user?.permissions ?? {};
  const readable = (key: string) => {
    const actions = perms[key] ?? [];
    return actions.includes('READ') || actions.includes('EXPORT');
  };
  return readable('ATTENDANCE') || readable('ATTENDANCE_REPORTS') || readable('ATTENDANCE_ADMIN');
}

/** Report access: attendance permission, or an admin designated by Superadmin. */
async function requireAttendanceReportAccess(req: Request, res: Response, next: NextFunction) {
  if (!req.user) return res.status(401).json(fail('Unauthenticated'));
  const role = String(req.user.roleName ?? req.user.role ?? '');
  if (
    isSuperAdminRole(role) ||
    hasCompanyAdminPrivileges(role, req.user.companyAdminGranted) ||
    hasAttendanceReportPermission(req)
  ) {
    return next();
  }

  await requirePermission('ATTENDANCE', 'READ')(req, res, () => {
    if (hasAttendanceReportPermission(req)) return next();
    return res.status(403).json(fail('You do not have permission to view attendance reports'));
  });
}

export const attendanceRouter = Router();

// Employee: calendar view
attendanceRouter.get('/my/calendar', requireAuth, async (req: Request, res: Response) => {
  try {
    const employeeId = Number(req.user!.employeeId);
    if (!employeeId) return res.status(400).json(fail('Employee ID not found in token'));
    const from = String(req.query.from ?? '');
    const to = String(req.query.to ?? '');
    const data = await attendanceService.getMyCalendarPunches({ employeeId, from, to });
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.get('/my/day', requireAuth, async (req: Request, res: Response) => {
  try {
    const employeeId = Number(req.user!.employeeId);
    if (!employeeId) return res.status(400).json(fail('Employee ID not found in token'));
    const date = String(req.query.date ?? '');
    const data = await attendanceService.getMyDayPunches({ employeeId, date });
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// Admin/HR: view all employees punches for a date
attendanceRouter.get('/admin/day', requireAuth, requirePermission('ATTENDANCE', 'READ'), async (req: Request, res: Response) => {
  try {
    if (!canUseAttendanceAdmin(req)) {
      return res.status(403).json(fail('Forbidden'));
    }
    const date = String(req.query.date ?? '');
    const data = await attendanceService.getAdminDayPunches({ date });
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.get('/admin/employee/:employeeId/history', requireAuth, requirePermission('ATTENDANCE', 'READ'), async (req: Request, res: Response) => {
  try {
    if (!canUseAttendanceAdmin(req)) {
      return res.status(403).json(fail('Forbidden'));
    }
    const employeeId = Number(req.params.employeeId);
    if (!Number.isFinite(employeeId) || employeeId <= 0) {
      return res.status(400).json(fail('Invalid employeeId'));
    }

    // Default range = current month in IST (UTC+05:30)
    const istNow = new Date(Date.now() + 330 * 60 * 1000);
    const y = istNow.getUTCFullYear();
    const m = istNow.getUTCMonth() + 1;
    const lastDay = new Date(Date.UTC(y, m, 0)).getUTCDate();
    const defaultFrom = `${y}-${String(m).padStart(2, '0')}-01`;
    const defaultTo = `${y}-${String(m).padStart(2, '0')}-${String(lastDay).padStart(2, '0')}`;

    const from = String(req.query.from ?? defaultFrom);
    const to = String(req.query.to ?? defaultTo);
    const data = await attendanceService.getAdminEmployeeHistory({ employeeId, from, to });
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// Admin/HR: attendance policy (default punch in/out + buffers)
attendanceRouter.get('/admin/policy', requireAuth, requirePermission('ATTENDANCE', 'READ'), async (req: Request, res: Response) => {
  try {
    if (!canUseAttendanceAdmin(req)) {
      return res.status(403).json(fail('Forbidden'));
    }
    const data = await attendanceService.getAdminPolicy();
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.patch('/admin/policy', requireAuth, requirePermission('ATTENDANCE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    if (!canUseAttendanceAdmin(req)) {
      return res.status(403).json(fail('Forbidden'));
    }

    const defaultPunchInTime = String(req.body?.defaultPunchInTime ?? '');
    const defaultPunchOutTime = String(req.body?.defaultPunchOutTime ?? '');
    const punchInBufferMinutes = Number(req.body?.punchInBufferMinutes);
    const punchOutBufferMinutes = Number(req.body?.punchOutBufferMinutes);
    const maxBufferDaysPerMonth = Number(
      req.body?.maxBufferDaysPerMonth ?? req.body?.maxBufferDays ?? 2,
    );
    const halfDayWindows = req.body?.halfDayWindows;
    const updatedBy = String((req.user as any)?.id ?? (req.user as any)?.userId ?? 'unknown');

    const data = await attendanceService.updateAdminPolicy({
      defaultPunchInTime,
      defaultPunchOutTime,
      punchInBufferMinutes,
      punchOutBufferMinutes,
      maxBufferDaysPerMonth,
      halfDayWindows,
      updatedBy,
    });
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.get('/admin/policy/day', requireAuth, requirePermission('ATTENDANCE', 'READ'), async (req: Request, res: Response) => {
  try {
    if (!canUseAttendanceAdmin(req)) {
      return res.status(403).json(fail('Forbidden'));
    }
    const date = String(req.query.date ?? '');
    const data = await attendanceService.getAdminPolicyDayOverride(date);
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.put('/admin/policy/day', requireAuth, requirePermission('ATTENDANCE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    if (!canUseAttendanceAdmin(req)) {
      return res.status(403).json(fail('Forbidden'));
    }
    const updatedBy = String((req.user as any)?.id ?? (req.user as any)?.userId ?? 'unknown');
    const data = await attendanceService.upsertAdminPolicyDayOverride({
      date: String(req.body?.date ?? ''),
      defaultPunchInTime: req.body?.defaultPunchInTime ?? null,
      defaultPunchOutTime: req.body?.defaultPunchOutTime ?? null,
      punchInBufferMinutes:
        req.body?.punchInBufferMinutes == null ? null : Number(req.body.punchInBufferMinutes),
      punchOutBufferMinutes:
        req.body?.punchOutBufferMinutes == null ? null : Number(req.body.punchOutBufferMinutes),
      note: req.body?.note ?? null,
      updatedBy,
    });
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.delete('/admin/policy/day', requireAuth, requirePermission('ATTENDANCE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    if (!canUseAttendanceAdmin(req)) {
      return res.status(403).json(fail('Forbidden'));
    }
    const date = String(req.query.date ?? req.body?.date ?? '');
    const data = await attendanceService.deleteAdminPolicyDayOverride(date);
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// Employee-specific punch windows (self read; admin/HR write)
attendanceRouter.get(
  '/employee/:employeeId/settings',
  requireAuth,
  requireSelfEmployeeOrPermission('employeeId', 'ATTENDANCE', 'READ'),
  async (req: Request, res: Response) => {
    try {
      const employeeId = Number(req.params.employeeId);
      const data = await attendanceService.getEmployeeAttendanceSettings(employeeId);
      return res.json(ok(data));
    } catch (e: any) {
      return res.status(400).json(fail(e.message));
    }
  },
);

attendanceRouter.patch(
  '/employee/:employeeId/settings',
  requireAuth,
  requireSelfEmployeeOrPermission('employeeId', 'ATTENDANCE', 'WRITE'),
  async (req: Request, res: Response) => {
    try {
      const employeeId = Number(req.params.employeeId);
      const updatedBy = String((req.user as any)?.id ?? 'unknown');
      const data = await attendanceService.updateEmployeeAttendanceSettings(employeeId, {
        useGlobalPolicy: req.body?.useGlobalPolicy,
        punchInTime: req.body?.punchInTime,
        punchOutTime: req.body?.punchOutTime,
        punchInBufferMinutes: req.body?.punchInBufferMinutes,
        punchOutBufferMinutes: req.body?.punchOutBufferMinutes,
        updatedBy,
      });
      return res.json(ok(data));
    } catch (e: any) {
      return res.status(400).json(fail(e.message));
    }
  },
);

// Admin: attendance report field catalog + employee list
attendanceRouter.get(
  '/admin/report/meta',
  requireAuth,
  requireAttendanceReportAccess,
  async (req: Request, res: Response) => {
    try {
      const data = await attendanceService.getAttendanceReportMeta();
      return res.json(ok(data));
    } catch (e: any) {
      return res.status(400).json(fail(e.message));
    }
  },
);

// Admin: generate attendance report (day-wise monthly or employee-wise in Excel or PDF)
attendanceRouter.post(
  '/admin/report/export',
  requireAuth,
  requireAttendanceReportAccess,
  async (req: Request, res: Response) => {
    try {
      const mode = String(req.body?.mode || '').toUpperCase();
      const year = Number(req.body?.year);
      const month = Number(req.body?.month);
      const format = String(req.body?.format || 'excel').toLowerCase();
      const separate = Boolean(req.body?.separate ?? req.query.separate);
      const fields = Array.isArray(req.body?.fields) ? req.body.fields.map(String) : undefined;
      const employeeIds = Array.isArray(req.body?.employeeIds)
        ? req.body.employeeIds.map((n: any) => Number(n)).filter((n: number) => n > 0)
        : undefined;
      if (mode !== 'DAY_WISE_MONTHLY' && mode !== 'EMPLOYEE_WISE') {
        return res.status(400).json(fail('mode must be DAY_WISE_MONTHLY or EMPLOYEE_WISE'));
      }
      const { buffer, fileName, mimeType } = await attendanceService.exportAttendanceReport({
        mode: mode as 'DAY_WISE_MONTHLY' | 'EMPLOYEE_WISE',
        year,
        month,
        employeeIds,
        fields,
        format: format === 'pdf' ? 'pdf' : 'excel',
        separate,
      });
      res.setHeader('Content-Type', mimeType);
      res.setHeader('Content-Disposition', `attachment; filename="${fileName}"`);
      res.setHeader('x-filename', fileName);
      res.setHeader('Access-Control-Expose-Headers', 'Content-Disposition, x-filename');
      return res.send(buffer);
    } catch (e: any) {
      return res.status(400).json(fail(e.message));
    }
  },
);

// Admin or Self: 1-click single employee monthly attendance report (Excel or PDF)
attendanceRouter.get(
  '/employee/:employeeId/report/export',
  requireAuth,
  requireSelfEmployeeOrPermission('employeeId', 'ATTENDANCE', 'READ'),
  async (req: Request, res: Response) => {
    try {
      const employeeId = Number(req.params.employeeId);
      const istNow = new Date(Date.now() + 330 * 60 * 1000);
      const year = Number(req.query.year ?? istNow.getUTCFullYear());
      const month = Number(req.query.month ?? istNow.getUTCMonth() + 1);
      const format = String(req.query.format || 'pdf').toLowerCase();

      const { buffer, fileName, mimeType } = await attendanceService.exportAttendanceReport({
        mode: 'EMPLOYEE_WISE',
        year,
        month,
        employeeIds: [employeeId],
        format: format === 'excel' ? 'excel' : 'pdf',
      });
      res.setHeader('Content-Type', mimeType);
      res.setHeader('Content-Disposition', `attachment; filename="${fileName}"`);
      res.setHeader('x-filename', fileName);
      res.setHeader('Access-Control-Expose-Headers', 'Content-Disposition, x-filename');
      return res.send(buffer);
    } catch (e: any) {
      return res.status(400).json(fail(e.message));
    }
  },
);

// Monthly attendance + leave summary (self or admin)
attendanceRouter.get(
  '/employee/:employeeId/monthly-summary',
  requireAuth,
  requireSelfEmployeeOrPermission('employeeId', 'ATTENDANCE', 'READ'),
  async (req: Request, res: Response) => {
    try {
      const employeeId = Number(req.params.employeeId);
      const year = Number(req.query.year ?? new Date().getFullYear());
      const month = Number(req.query.month ?? new Date().getMonth() + 1);
      const data = await attendanceService.getEmployeeMonthlySummary({ employeeId, year, month });
      return res.json(ok(data));
    } catch (e: any) {
      return res.status(400).json(fail(e.message));
    }
  },
);

// Employee history with evaluation (self or admin)
attendanceRouter.get(
  '/employee/:employeeId/history',
  requireAuth,
  requireSelfEmployeeOrPermission('employeeId', 'ATTENDANCE', 'READ'),
  async (req: Request, res: Response) => {
    try {
      const employeeId = Number(req.params.employeeId);
      const istNow = new Date(Date.now() + 330 * 60 * 1000);
      const y = istNow.getUTCFullYear();
      const m = istNow.getUTCMonth() + 1;
      const lastDay = new Date(Date.UTC(y, m, 0)).getUTCDate();
      const defaultFrom = `${y}-${String(m).padStart(2, '0')}-01`;
      const defaultTo = `${y}-${String(m).padStart(2, '0')}-${String(lastDay).padStart(2, '0')}`;
      const from = String(req.query.from ?? defaultFrom);
      const to = String(req.query.to ?? defaultTo);
      const data = await attendanceService.getAdminEmployeeHistory({ employeeId, from, to });
      return res.json(ok(data));
    } catch (e: any) {
      return res.status(400).json(fail(e.message));
    }
  },
);

function requireAttendanceAdmin(req: Request, res: Response): boolean {
  if (!canUseAttendanceAdmin(req)) {
    res.status(403).json(fail('Forbidden'));
    return false;
  }
  return true;
}

// Admin: add manual punch
attendanceRouter.post('/admin/punch', requireAuth, requirePermission('ATTENDANCE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    if (!requireAttendanceAdmin(req, res)) return;
    const { employeeId, punchAt, punchType, terminalId } = req.body;
    if (!employeeId || !punchAt) {
      return res.status(400).json(fail('employeeId and punchAt are required'));
    }
    const data = await attendanceService.createAdminPunch({
      employeeId: Number(employeeId),
      punchAt: String(punchAt),
      punchType: punchType ? String(punchType) : null,
      terminalId: terminalId ? String(terminalId) : null,
    });
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// Admin: edit existing punch
attendanceRouter.patch('/admin/punch/:punchId', requireAuth, requirePermission('ATTENDANCE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    if (!requireAttendanceAdmin(req, res)) return;
    const { punchAt, punchType, terminalId, reason } = req.body;
    if (!punchAt) {
      return res.status(400).json(fail('punchAt is required'));
    }
    const data = await attendanceService.updateAdminPunch({
      punchId: req.params.punchId as string,
      punchAt: String(punchAt),
      punchType: punchType ? String(punchType) : null,
      terminalId: terminalId ? String(terminalId) : null,
      reason: reason !== undefined ? (reason ? String(reason) : null) : undefined,
    });
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// Admin: delete existing punch
attendanceRouter.delete('/admin/punch/:punchId', requireAuth, requirePermission('ATTENDANCE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    if (!requireAttendanceAdmin(req, res)) return;
    const data = await attendanceService.deleteAdminPunch(req.params.punchId as string);
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

/** Device / biometric sync status (PayTime MSSQL + optional eTimeOffice). */
attendanceRouter.get('/admin/device/status', requireAuth, requirePermission('ATTENDANCE', 'READ'), async (req, res) => {
  try {
    if (!requireAttendanceAdmin(req, res)) return;
    const { attendanceSyncService } = await import('./attendanceSync.service');
    return res.json(ok(await attendanceSyncService.getDeviceStatus()));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

attendanceRouter.get('/admin/device/meta', requireAuth, requirePermission('ATTENDANCE', 'READ'), async (req, res) => {
  try {
    if (!requireAttendanceAdmin(req, res)) return;
    const { fetchPaytimeMeta } = await import('./esslMssql.client');
    return res.json(ok(await fetchPaytimeMeta()));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

attendanceRouter.post('/admin/device/sync', requireAuth, requirePermission('ATTENDANCE', 'WRITE'), async (req, res) => {
  try {
    if (!requireAttendanceAdmin(req, res)) return;
    const { attendanceSyncService } = await import('./attendanceSync.service');
    const data = await attendanceSyncService.syncDeviceNow();
    return res.json(ok(data));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

attendanceRouter.get('/admin/device/preview', requireAuth, requirePermission('ATTENDANCE', 'READ'), async (req, res) => {
  try {
    if (!requireAttendanceAdmin(req, res)) return;
    const from = String(req.query.from ?? '');
    const to = String(req.query.to ?? '');
    if (!/^\d{4}-\d{2}-\d{2}$/.test(from) || !/^\d{4}-\d{2}-\d{2}$/.test(to)) {
      return res.status(400).json(fail('from and to must be YYYY-MM-DD'));
    }
    const empcode = req.query.empcode ? String(req.query.empcode) : undefined;
    const source = String(req.query.source ?? 'paytime'); // paytime | etimeoffice
    const { loadPunchIdEmployeeMap, lookupPunchIdEmployee } = await import('./punchId.mapper');

    if (source === 'etimeoffice') {
      const mode = String(req.query.mode ?? 'raw');
      const { fetchPunchDataMcid, fetchInOutPunchData } = await import('./etimeoffice.client');
      const punchMap = await loadPunchIdEmployeeMap();
      if (mode === 'inout') {
        const rows = await fetchInOutPunchData({ empcode, fromYmd: from, toYmd: to });
        return res.json(
          ok(
            rows.map((r) => {
              const m = lookupPunchIdEmployee(punchMap, r.Empcode);
              return {
                ...r,
                name: m?.fullName ?? null,
                matchedEmployeeId: m?.employeeId ?? null,
              };
            }),
          ),
        );
      }
      const rows = await fetchPunchDataMcid({ empcode, fromYmd: from, toYmd: to });
      return res.json(
        ok(
          rows.map((r) => {
            const m = lookupPunchIdEmployee(punchMap, r.Empcode);
            return {
              name: m?.fullName ?? null,
              empcode: r.Empcode,
              punchDate: r.PunchDate,
              mcid: r.mcid ?? null,
              mFlag: r.M_Flag ?? null,
              matchedEmployeeId: m?.employeeId ?? null,
            };
          }),
        ),
      );
    }

    const { fetchPaytimePunchesInRange, isPaytimeMssqlConfigured } = await import('./esslMssql.client');
    if (!isPaytimeMssqlConfigured()) {
      return res.status(400).json(fail('PayTime MSSQL is not configured'));
    }
    const punchMap = await loadPunchIdEmployeeMap();
    const rows = await fetchPaytimePunchesInRange({
      fromYmd: from,
      toYmd: to,
      punchId: empcode,
    });
    return res.json(
      ok(
        rows.map((r) => {
          const m = lookupPunchIdEmployee(punchMap, r.punchId);
          return {
            name: m?.fullName ?? null,
            empcode: r.punchId,
            punchDate: r.punchAt.toISOString(),
            mcid: r.terminalId ?? null,
            mFlag: r.punchType ?? null,
            matchedEmployeeId: m?.employeeId ?? null,
          };
        }),
      ),
    );
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

attendanceRouter.post('/admin/device/backfill', requireAuth, requirePermission('ATTENDANCE', 'WRITE'), async (req, res) => {
  try {
    if (!requireAttendanceAdmin(req, res)) return;
    const from = String(req.body?.from ?? '');
    const to = String(req.body?.to ?? '');
    const empcode = req.body?.empcode ? String(req.body.empcode) : undefined;
    if (!/^\d{4}-\d{2}-\d{2}$/.test(from) || !/^\d{4}-\d{2}-\d{2}$/.test(to)) {
      return res.status(400).json(fail('from and to must be YYYY-MM-DD'));
    }
    const { attendanceSyncService } = await import('./attendanceSync.service');
    // Prefer PayTime when configured
    const { isPaytimeMssqlConfigured } = await import('./esslMssql.client');
    const data = isPaytimeMssqlConfigured()
      ? await attendanceSyncService.backfillPaytime({ fromYmd: from, toYmd: to, punchId: empcode })
      : await attendanceSyncService.backfillEtimeoffice({ fromYmd: from, toYmd: to, empcode });
    return res.json(ok(data));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

// --- Attendance Location Management ---

const locationReadGuard = requireAnyPermission(
  ['ATTENDANCE_LOCATIONS', 'ATTENDANCE_ADMIN', 'ATTENDANCE'],
  'READ',
);
const locationWriteGuard = requireAnyPermission(
  ['ATTENDANCE_LOCATIONS', 'ATTENDANCE_ADMIN', 'ATTENDANCE'],
  'WRITE',
);

attendanceRouter.get('/admin/locations', requireAuth, locationReadGuard, async (req, res) => {
  try {
    const includeDeleted =
      String(req.query.includeDeleted || '') === 'true' ||
      String(req.query.include_deleted || '') === 'true';
    const data = await attendanceService.getLocations({ includeDeleted });
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.post('/admin/locations', requireAuth, locationWriteGuard, async (req, res) => {
  try {
    const { name, latitude, longitude, radiusKm, isUnique, isActive } = req.body;
    const data = await attendanceService.createLocation({
      name: String(name),
      latitude: Number(latitude),
      longitude: Number(longitude),
      radiusKm: Number(radiusKm),
      isUnique: isUnique !== undefined ? Boolean(isUnique) : false,
      isActive: Boolean(isActive ?? true),
    });
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.patch('/admin/locations/:id', requireAuth, locationWriteGuard, async (req, res) => {
  try {
    const { name, latitude, longitude, radiusKm, isUnique, isActive } = req.body;
    const data = await attendanceService.updateLocation(req.params.id as string, {
      name: name !== undefined ? String(name) : undefined,
      latitude: latitude !== undefined ? Number(latitude) : undefined,
      longitude: longitude !== undefined ? Number(longitude) : undefined,
      radiusKm: radiusKm !== undefined ? Number(radiusKm) : undefined,
      isUnique: isUnique !== undefined ? Boolean(isUnique) : undefined,
      isActive: isActive !== undefined ? Boolean(isActive) : undefined,
    });
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.delete('/admin/locations/:id', requireAuth, locationWriteGuard, async (req, res) => {
  try {
    const confirmRaw = req.query.confirmCount ?? req.body?.confirmCount ?? req.query.confirm_count ?? req.body?.confirm_count;
    const confirmCount = confirmRaw != null && confirmRaw !== '' ? Number(confirmRaw) : 0;
    const deletedBy =
      (req as any).user?.username ||
      (req as any).user?.id ||
      null;
    const result = await attendanceService.deleteLocation(req.params.id as string, {
      confirmCount,
      deletedBy,
    });
    if (!result.deleted) {
      return res.status(409).json({
        success: false,
        error: result.message,
        code: result.code,
        confirmCount: result.confirmCount,
        requiredConfirmCount: result.requiredConfirmCount,
        linkedBuildings: result.linkedBuildings,
      });
    }
    return res.json(ok({ deleted: true, location: result.location }));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.post('/admin/locations/:id/restore', requireAuth, locationWriteGuard, async (req, res) => {
  try {
    const data = await attendanceService.restoreLocation(req.params.id as string);
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

// --- Geofenced App Punch ---

attendanceRouter.post('/my/verify-location', requireAuth, async (req, res) => {
  try {
    const { latitude, longitude } = req.body;
    if (latitude == null || longitude == null) {
      return res.status(400).json(fail('Latitude and longitude are required.'));
    }
    const data = await attendanceService.verifyLocation(Number(latitude), Number(longitude));
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.post('/my/punch', requireAuth, async (req: Request, res: Response) => {
  try {
    const employeeId = Number(req.user!.employeeId);
    if (!employeeId) return res.status(400).json(fail('Employee ID not found in token'));
    
    const { latitude, longitude, deviceInfo, biometricVerified, biometricToken, reason } = req.body;
    
    if (latitude == null || longitude == null) {
      return res.status(400).json(fail('Latitude and longitude are required.'));
    }

    const data = await attendanceService.createGeofencedPunch({
      employeeId,
      latitude: Number(latitude),
      longitude: Number(longitude),
      deviceInfo: deviceInfo ?? null,
      biometricVerified: Boolean(biometricVerified),
      biometricToken: biometricToken ? String(biometricToken) : null,
      reason: reason ? String(reason) : undefined,
      userAgent: typeof req.headers['user-agent'] === 'string' ? req.headers['user-agent'] : null,
    });
    try {
      const { rememberLoginDevice } = await import('../auth/adminLoginLog.service');
      const info = deviceInfo && typeof deviceInfo === 'object' ? deviceInfo as Record<string, unknown> : {};
      await rememberLoginDevice({
        deviceId: info.deviceId != null ? String(info.deviceId) : null,
        hardwareDeviceId: info.hardwareDeviceId != null ? String(info.hardwareDeviceId) : null,
        userId: String(req.user!.id),
        employeeId,
        platform: info.platform != null ? String(info.platform) : null,
        userAgent: typeof req.headers['user-agent'] === 'string' ? req.headers['user-agent'] : null,
        ip: req.ip ?? null,
      });
    } catch (err) {
      console.error('[admin-login-log] punch device remember failed', err);
    }
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.post('/my/register-biometrics', requireAuth, async (req: Request, res: Response) => {
  try {
    const employeeId = Number(req.user!.employeeId);
    if (!employeeId) return res.status(400).json(fail('Employee ID not found in token'));
    const { biometricToken, deviceInfo } = req.body;
    if (!biometricToken) return res.status(400).json(fail('biometricToken is required'));
    const updatedBy = String(req.user!.id ?? (req.user as any)?.userId ?? 'unknown');
    const data = await attendanceService.registerBiometricToken(
      employeeId,
      String(biometricToken),
      updatedBy,
      {
        userAgent: typeof req.headers['user-agent'] === 'string' ? req.headers['user-agent'] : null,
        deviceInfo: deviceInfo && typeof deviceInfo === 'object' ? deviceInfo : null,
      },
    );
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

attendanceRouter.post('/admin/reset-biometrics/:employeeId', requireAuth, requireSelfEmployeeOrPermission('employeeId', 'ATTENDANCE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const employeeId = Number(req.params.employeeId);
    if (!employeeId) return res.status(400).json(fail('Invalid employeeId'));
    const updatedBy = String(req.user!.id ?? (req.user as any)?.userId ?? 'unknown');
    const data = await attendanceService.resetBiometricToken(employeeId, updatedBy);
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});

/** Clear fingerprint / Safari registration for every employee in one action. */
attendanceRouter.post('/admin/reset-biometrics-all', requireAuth, requirePermission('ATTENDANCE', 'WRITE'), async (req: Request, res: Response) => {
  try {
    const updatedBy = String(req.user!.id ?? (req.user as any)?.userId ?? 'unknown');
    const data = await attendanceService.resetAllBiometricTokens(updatedBy);
    return res.json(ok(data));
  } catch (e: any) {
    return res.status(400).json(fail(e.message));
  }
});


