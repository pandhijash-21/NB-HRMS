import { prisma } from '../../config/prisma';
import { diffAndAudit } from './audit.helpers';
import type { Request } from 'express';
import { syncEmployeeRoleFromDesignation } from '../designation/designationRole.util';
import { emitErpUpdate } from '../collaboration/socket';

function isAdminActor(req: Request): boolean {
  const r = String(req.user?.roleName ?? '')
    .toUpperCase()
    .replace(/[\s_-]+/g, '');
  return (
    r === 'SUPERADMIN' ||
    r === 'SYSTEMADMIN' ||
    r === 'SYSTEMADMINISTRATOR' ||
    r === 'ADMIN'
  );
}

type GeneralInfoInput = {
  fullName?: string;
  originalJoiningDate?: Date;
  joiningDate?: Date;
  incrementMonth?: string | null;
  organization?: string;
  subOrganization?: string | null;
  department?: string;
  functionalDepartment?: string | null;
  firstReportingId?: number | null;
  secondReportingId?: number | null;
  thirdReportingId?: number | null;
  firstApproverUserId?: string | null;
  secondApproverUserId?: string | null;
  thirdApproverUserId?: string | null;
  employeeCategory?: string;
  designation?: string;
  shift?: string | null;
  appointmentType?: string | null;
  employeeCode?: string | null;
  punchId?: string | null;
  weeklyOffDays?: string[] | null;
  instituteId?: string | null;
};

function normalizeWeeklyOffDays(input: string[] | null | undefined): string[] | undefined {
  if (input === undefined) return undefined;
  if (input === null) return ['SUN'];
  const normalized = [...new Set(input.map((d) => String(d).trim().toUpperCase()).filter(Boolean))];
  return normalized.length ? normalized : ['SUN'];
}

export const generalService = {
  get(employeeId: number) {
    return prisma.employeeGeneralInfo.findUnique({ where: { employeeId } });
  },

  async create(employeeId: number, input: GeneralInfoInput, createdBy: string) {
    const created = await prisma.employeeGeneralInfo.create({
      data: {
        employeeId,
        fullName:             input.fullName!,
        originalJoiningDate:  input.originalJoiningDate!,
        joiningDate:          input.joiningDate!,
        incrementMonth:       input.incrementMonth ?? null,
        organization:         input.organization!,
        subOrganization:      input.subOrganization ?? null,
        department:           input.department!,
        functionalDepartment: input.functionalDepartment ?? null,
        firstReportingId:      input.firstReportingId      ?? null,
        secondReportingId:     input.secondReportingId     ?? null,
        thirdReportingId:      input.thirdReportingId      ?? null,
        firstApproverUserId:   input.firstApproverUserId   ?? null,
        secondApproverUserId:  input.secondApproverUserId  ?? null,
        thirdApproverUserId:   input.thirdApproverUserId   ?? null,
        employeeCategory:     input.employeeCategory!,
        designation:          input.designation!,
        shift:                input.shift ?? null,
        appointmentType:      input.appointmentType ?? null,
        employeeCode:         input.employeeCode ?? null,
        punchId:              input.punchId ?? null,
        weeklyOffDays:        normalizeWeeklyOffDays(input.weeklyOffDays) ?? ['SUN'],
        instituteId:          input.instituteId ?? null,
        updatedBy:            createdBy,
      },
    });

    if (input.designation?.trim()) {
      await syncEmployeeRoleFromDesignation(employeeId, input.designation.trim(), createdBy);
    }

    return created;
  },

  async update(employeeId: number, input: GeneralInfoInput, updatedBy: string, req: Request) {
    const existing = await prisma.employeeGeneralInfo.findUnique({ where: { employeeId } });
    if (!existing) throw { status: 404, message: 'General info not found' };

    const existingCode = existing.employeeCode?.trim() || '';
    let nextEmployeeCode: string | undefined;
    if (input.employeeCode !== undefined) {
      const incomingCode = input.employeeCode == null ? '' : String(input.employeeCode).trim();
      if (existingCode && incomingCode !== existingCode) {
        if (!isAdminActor(req)) {
          throw { status: 403, message: 'Only Admin can change employee code' };
        }
        if (!incomingCode) {
          throw { status: 400, message: 'Employee code cannot be empty' };
        }
      }
      if (incomingCode && incomingCode.toLowerCase() !== existingCode.toLowerCase()) {
        const [dupGi, dupUser] = await Promise.all([
          prisma.employeeGeneralInfo.findFirst({
            where: {
              employeeId: { not: employeeId },
              employeeCode: { equals: incomingCode, mode: 'insensitive' },
            },
            select: { employeeId: true },
          }),
          prisma.user.findFirst({
            where: {
              OR: [{ employeeId: { not: employeeId } }, { employeeId: null }],
              username: { equals: incomingCode, mode: 'insensitive' },
            },
            select: { id: true },
          }),
        ]);
        if (dupGi) {
          throw { status: 409, message: 'Employee code is already assigned to another employee' };
        }
        if (dupUser) {
          throw { status: 409, message: 'Employee code conflicts with an existing username' };
        }
      }
      if (incomingCode) {
        nextEmployeeCode = incomingCode;
      }
    }

    const { employeeCode: _ignoredCode, ...restInput } = input;

    // Normalize empty punchId to null for unique constraint
    const data = {
      ...restInput,
      ...(nextEmployeeCode !== undefined ? { employeeCode: nextEmployeeCode } : {}),
      weeklyOffDays: normalizeWeeklyOffDays(input.weeklyOffDays),
      punchId:
        input.punchId !== undefined
          ? input.punchId && String(input.punchId).trim()
            ? String(input.punchId).trim()
            : null
          : undefined,
      updatedBy,
    };

    const updated = await prisma.employeeGeneralInfo.update({
      where: { employeeId },
      data,
    });

    // Only rematch role when designation actually changed — email/manager edits
    // should not recreate roles (avoids unique-constraint noise on role.name).
    const nextDesig = input.designation?.trim() || '';
    const prevDesig = existing.designation?.trim() || '';
    if (nextDesig && nextDesig.toLowerCase() !== prevDesig.toLowerCase()) {
      await syncEmployeeRoleFromDesignation(employeeId, nextDesig, updatedBy);
    } else if (nextDesig && !existing.designationId) {
      // First-time link of designationId without changing the text
      await syncEmployeeRoleFromDesignation(employeeId, nextDesig, updatedBy);
    }

    diffAndAudit(req, {
      tableName:  'employee_general_info',
      recordId:   existing.id,
      employeeId,
      before:     existing as Record<string, unknown>,
      after:      updated  as Record<string, unknown>,
    });

    if (nextEmployeeCode && nextEmployeeCode !== existingCode) {
      try {
        const emp = await prisma.employee.findUnique({
          where: { id: employeeId },
          select: { userId: true },
        });
        const hubOr: any[] = [];
        if (existingCode) hubOr.push({ employeeCode: existingCode });
        if (emp?.userId) hubOr.push({ userId: emp.userId });
        if (hubOr.length) {
          await prisma.app2HubAdmin.updateMany({
            where: { OR: hubOr },
            data: { employeeCode: nextEmployeeCode },
          });
        }
        const hubCodesSetting = await prisma.crmSetting.findUnique({
          where: { key: 'hub_admin_employee_codes' },
        });
        if (hubCodesSetting?.value && existingCode) {
          try {
            const parsed = JSON.parse(hubCodesSetting.value);
            if (Array.isArray(parsed)) {
              let changed = false;
              const updatedCodes = parsed.map((c) => {
                if (String(c).trim() === existingCode) {
                  changed = true;
                  return nextEmployeeCode;
                }
                return c;
              });
              if (changed) {
                await prisma.crmSetting.update({
                  where: { key: 'hub_admin_employee_codes' },
                  data: { value: JSON.stringify([...new Set(updatedCodes)]) },
                });
              }
            }
          } catch (_) {}
        }
      } catch (e) {
        console.warn('[generalService] Failed to sync Hub admin employeeCode:', e);
      }

      try {
        emitErpUpdate('employees', String(employeeId), 'update');
      } catch (_) {}
    }

    // Punch ID changed → auto-import that machine CardNO into this employee (for testing rematch)
    const prevPunch = existing.punchId?.trim() || null;
    const nextPunch = updated.punchId?.trim() || null;
    let rematch: unknown = null;
    if (nextPunch && nextPunch !== prevPunch) {
      try {
        const { attendanceSyncService } = await import('../attendance/attendanceSync.service');
        rematch = await attendanceSyncService.rematchEmployeePunchId({
          employeeId,
          punchId: nextPunch,
        });
      } catch (e) {
        rematch = {
          error: e instanceof Error ? e.message : 'Rematch failed',
        };
      }
    }

    return { ...updated, rematch };
  },
};
