import { prisma } from '../../config/prisma';
import type { WorkTaskStatus } from '@prisma/client';

const CLOSED: WorkTaskStatus[] = ['APPROVED', 'REJECTED'];

function personName(row: {
  employee?: { generalInfo?: { fullName?: string | null } | null } | null;
  username?: string | null;
} | null | undefined) {
  return row?.employee?.generalInfo?.fullName || row?.username || 'Unknown';
}

function mapUser(row: {
  id: string;
  employeeId: number | null;
  username: string | null;
  employee?: { generalInfo?: { fullName?: string | null } | null } | null;
} | null | undefined) {
  if (!row) return null;
  return {
    id: row.id,
    employeeId: row.employeeId,
    name: personName(row),
  };
}

function mapTask(row: Awaited<ReturnType<typeof loadTask>>) {
  if (!row) return null;
  return {
    id: row.id,
    title: row.title,
    description: row.description,
    status: row.status,
    deadline: row.deadline.toISOString(),
    proposedDeadline: row.proposedDeadline?.toISOString() ?? null,
    proposedDeadlineRemarks: row.proposedDeadlineRemarks,
    startedAt: row.startedAt?.toISOString() ?? null,
    completedAt: row.completedAt?.toISOString() ?? null,
    reviewedAt: row.reviewedAt?.toISOString() ?? null,
    attachmentUrl: row.attachmentUrl,
    attachmentName: row.attachmentName,
    attachmentMime: row.attachmentMime,
    extraApproverUserId: row.extraApproverUserId,
    extraApprovalStatus: row.extraApprovalStatus,
    extraApprovalRemarks: row.extraApprovalRemarks,
    extraApprovalDecidedAt: row.extraApprovalDecidedAt?.toISOString() ?? null,
    reviewRemarks: row.reviewRemarks,
    createdAt: row.createdAt.toISOString(),
    updatedAt: row.updatedAt.toISOString(),
    assigner: mapUser(row.assigner),
    assignee: mapUser(row.assignee),
    extraApprover: mapUser(row.extraApprover),
    events: row.events.map((e) => ({
      id: e.id,
      type: e.type,
      fromStatus: e.fromStatus,
      toStatus: e.toStatus,
      remarks: e.remarks,
      newDeadline: e.newDeadline?.toISOString() ?? null,
      createdAt: e.createdAt.toISOString(),
      actor: mapUser(e.actor),
    })),
    subtasks: row.subtasks.map((s) => ({
      id: s.id,
      title: s.title,
      sortOrder: s.sortOrder,
      isDone: s.isDone,
      completedAt: s.completedAt?.toISOString() ?? null,
      attachmentUrl: s.attachmentUrl,
      attachmentName: s.attachmentName,
      attachmentMime: s.attachmentMime,
    })),
  };
}

const taskInclude = {
  assigner: {
    select: {
      id: true,
      employeeId: true,
      username: true,
      employee: { select: { generalInfo: { select: { fullName: true } } } },
    },
  },
  assignee: {
    select: {
      id: true,
      employeeId: true,
      username: true,
      employee: { select: { generalInfo: { select: { fullName: true } } } },
    },
  },
  extraApprover: {
    select: {
      id: true,
      employeeId: true,
      username: true,
      employee: { select: { generalInfo: { select: { fullName: true } } } },
    },
  },
  events: {
    orderBy: { createdAt: 'asc' as const },
    include: {
      actor: {
        select: {
          id: true,
          employeeId: true,
          username: true,
          employee: { select: { generalInfo: { select: { fullName: true } } } },
        },
      },
    },
  },
  subtasks: {
    orderBy: [{ sortOrder: 'asc' as const }, { createdAt: 'asc' as const }],
  },
};

async function loadTask(id: string) {
  return prisma.workTask.findUnique({
    where: { id },
    include: taskInclude,
  });
}

async function assertReportee(managerUserId: string, assigneeUserId: string) {
  const gi = await prisma.employeeGeneralInfo.findFirst({
    where: {
      employee: { userId: assigneeUserId },
      firstApproverUserId: managerUserId,
    },
    select: { employeeId: true, employee: { select: { userId: true } } },
  });
  if (!gi) {
    throw new Error('Only the 1st reporting manager can assign a task to this person');
  }
  return gi.employeeId;
}

export const taskService = {
  async listReportees(managerUserId: string) {
    const rows = await prisma.employeeGeneralInfo.findMany({
      where: { firstApproverUserId: managerUserId },
      select: {
        employeeId: true,
        fullName: true,
        designation: true,
        employeeCode: true,
        employee: { select: { userId: true, photoUrl: true } },
      },
      orderBy: { fullName: 'asc' },
    });

    return rows
      .filter((r) => r.employee.userId)
      .map((r) => ({
        userId: r.employee.userId,
        employeeId: r.employeeId,
        fullName: r.fullName,
        designation: r.designation,
        employeeCode: r.employeeCode,
        photoUrl: r.employee.photoUrl,
        reportingLayer: 1,
      }));
  },

  async create(params: {
    assignerUserId: string;
    assigneeUserId: string;
    title: string;
    description?: string | null;
    deadline: Date | string;
    extraApproverUserId?: string | null;
    attachmentUrl?: string | null;
    attachmentName?: string | null;
    attachmentMime?: string | null;
  }) {
    const title = params.title.trim();
    if (!title) throw new Error('Title is required');
    const deadline = new Date(params.deadline);
    if (Number.isNaN(deadline.getTime())) throw new Error('Deadline is required');

    const employeeId = await assertReportee(params.assignerUserId, params.assigneeUserId);
    if (params.assigneeUserId === params.assignerUserId) {
      throw new Error('You cannot assign a task to yourself');
    }

    let extraApproverUserId = params.extraApproverUserId?.trim() || null;
    if (extraApproverUserId === params.assignerUserId || extraApproverUserId === params.assigneeUserId) {
      extraApproverUserId = null;
    }

    const created = await prisma.workTask.create({
      data: {
        title,
        description: params.description?.trim() || null,
        assignerUserId: params.assignerUserId,
        assigneeUserId: params.assigneeUserId,
        assigneeEmployeeId: employeeId,
        deadline,
        extraApproverUserId,
        extraApprovalStatus: extraApproverUserId ? 'PENDING' : null,
        attachmentUrl: params.attachmentUrl ?? null,
        attachmentName: params.attachmentName ?? null,
        attachmentMime: params.attachmentMime ?? null,
        events: {
          create: {
            actorUserId: params.assignerUserId,
            type: 'CREATED',
            toStatus: 'ASSIGNED',
          },
        },
      },
    });

    try {
      const { notifyUsers } = require('../push/notifyUsers') as typeof import('../push/notifyUsers');
      const recipients = [params.assigneeUserId, extraApproverUserId].filter(Boolean) as string[];
      await notifyUsers({
        userIds: recipients,
        title: 'New task assigned',
        body: title,
        kind: 'task',
        path: `/tasks?id=${encodeURIComponent(created.id)}`,
        senderId: params.assignerUserId,
        persist: true,
        socket: true,
        push: true,
        skipPermissionFilter: true,
        id: created.id,
      });
    } catch (_) {}

    return mapTask(await loadTask(created.id));
  },

  async listMine(
    userId: string,
    filter?: 'inbox' | 'assigned' | 'review' | 'extra' | 'timeline' | 'all',
  ) {
    const where =
      filter === 'inbox'
        ? {
            assigneeUserId: userId,
            status: {
              in: ['ASSIGNED', 'ONGOING', 'CHANGES_REQUESTED', 'TIMELINE_REVISION_REQUESTED'] as WorkTaskStatus[],
            },
          }
        : filter === 'assigned'
          ? { assignerUserId: userId }
          : filter === 'review'
            ? { assignerUserId: userId, status: 'COMPLETED' as const }
            : filter === 'extra'
              ? { extraApproverUserId: userId, extraApprovalStatus: 'PENDING' as const }
              : filter === 'timeline'
                ? { assignerUserId: userId, status: 'TIMELINE_REVISION_REQUESTED' as const }
              : {
                  OR: [
                    { assigneeUserId: userId },
                    { assignerUserId: userId },
                    { extraApproverUserId: userId },
                  ],
                };

    const rows = await prisma.workTask.findMany({
      where,
      include: taskInclude,
      orderBy: [{ deadline: 'asc' }, { createdAt: 'desc' }],
    });
    return rows.map((r) => mapTask(r));
  },

  async summary(userId: string) {
    const [inbox, review, extra, changes, timeline] = await Promise.all([
      prisma.workTask.count({
        where: {
          assigneeUserId: userId,
          status: { in: ['ASSIGNED', 'ONGOING', 'CHANGES_REQUESTED', 'TIMELINE_REVISION_REQUESTED'] },
        },
      }),
      prisma.workTask.count({
        where: { assignerUserId: userId, status: 'COMPLETED' },
      }),
      prisma.workTask.count({
        where: { extraApproverUserId: userId, extraApprovalStatus: 'PENDING' },
      }),
      prisma.workTask.count({
        where: { assigneeUserId: userId, status: 'CHANGES_REQUESTED' },
      }),
      prisma.workTask.count({
        where: { assignerUserId: userId, status: 'TIMELINE_REVISION_REQUESTED' },
      }),
    ]);
    return { inbox, review, extra, changes, timeline };
  },

  async getById(id: string, userId: string) {
    const row = await loadTask(id);
    if (!row) throw new Error('Task not found');
    const allowed =
      row.assignerUserId === userId ||
      row.assigneeUserId === userId ||
      row.extraApproverUserId === userId;
    if (!allowed) throw new Error('You cannot view this task');
    return mapTask(row);
  },

  async setStatus(params: { taskId: string; actorUserId: string; status: WorkTaskStatus }) {
    const row = await prisma.workTask.findUnique({ where: { id: params.taskId } });
    if (!row) throw new Error('Task not found');
    if (row.assigneeUserId !== params.actorUserId) {
      throw new Error('Only the assignee can update task progress');
    }
    if (CLOSED.includes(row.status)) throw new Error('This task is already closed');

    // ASSIGNED → ONGOING is handled by acceptAssignment (explicit acceptance).
    const allowed: Record<WorkTaskStatus, WorkTaskStatus[]> = {
      ASSIGNED: [],
      ONGOING: ['COMPLETED'],
      CHANGES_REQUESTED: ['ONGOING', 'COMPLETED'],
      TIMELINE_REVISION_REQUESTED: [],
      COMPLETED: [],
      APPROVED: [],
      REJECTED: [],
    };
    if (!allowed[row.status].includes(params.status)) {
      if (row.status === 'ASSIGNED' && params.status === 'ONGOING') {
        throw new Error('Accept the assignment (or request a revised timeline) before starting work');
      }
      throw new Error(`Cannot move from ${row.status} to ${params.status}`);
    }

    const now = new Date();
    const updated = await prisma.workTask.update({
      where: { id: row.id },
      data: {
        status: params.status,
        startedAt:
          params.status === 'ONGOING' || params.status === 'COMPLETED'
            ? row.startedAt ?? now
            : row.startedAt,
        completedAt: params.status === 'COMPLETED' ? now : row.completedAt,
        events: {
          create: {
            actorUserId: params.actorUserId,
            type: 'STATUS_CHANGED',
            fromStatus: row.status,
            toStatus: params.status,
          },
        },
      },
    });
    return mapTask(await loadTask(updated.id));
  },

  /** Assignee accepts the assignment with the original deadline and starts work. */
  async acceptAssignment(params: { taskId: string; actorUserId: string }) {
    const row = await prisma.workTask.findUnique({ where: { id: params.taskId } });
    if (!row) throw new Error('Task not found');
    if (row.assigneeUserId !== params.actorUserId) {
      throw new Error('Only the assignee can accept this task');
    }
    if (row.status !== 'ASSIGNED') {
      throw new Error('Only newly assigned tasks can be accepted');
    }

    const now = new Date();
    const updated = await prisma.workTask.update({
      where: { id: row.id },
      data: {
        status: 'ONGOING',
        startedAt: row.startedAt ?? now,
        proposedDeadline: null,
        proposedDeadlineRemarks: null,
        events: {
          create: {
            actorUserId: params.actorUserId,
            type: 'ASSIGNMENT_ACCEPTED',
            fromStatus: row.status,
            toStatus: 'ONGOING',
            remarks: 'Assignment accepted with original timeline',
          },
        },
      },
    });
    return mapTask(await loadTask(updated.id));
  },

  /** Assignee requests a later (or different) deadline before accepting. */
  async proposeTimeline(params: {
    taskId: string;
    actorUserId: string;
    proposedDeadline: Date | string;
    remarks?: string | null;
  }) {
    const row = await prisma.workTask.findUnique({ where: { id: params.taskId } });
    if (!row) throw new Error('Task not found');
    if (row.assigneeUserId !== params.actorUserId) {
      throw new Error('Only the assignee can request a revised timeline');
    }
    if (row.status !== 'ASSIGNED') {
      throw new Error('A revised timeline can only be requested before accepting the assignment');
    }

    const proposedDeadline = new Date(params.proposedDeadline);
    if (Number.isNaN(proposedDeadline.getTime())) {
      throw new Error('A valid proposed deadline is required');
    }
    if (proposedDeadline.getTime() <= Date.now()) {
      throw new Error('Proposed deadline must be in the future');
    }
    if (proposedDeadline.getTime() === row.deadline.getTime()) {
      throw new Error('Proposed deadline must differ from the current deadline');
    }

    const remarks = params.remarks?.trim() || null;
    const updated = await prisma.workTask.update({
      where: { id: row.id },
      data: {
        status: 'TIMELINE_REVISION_REQUESTED',
        proposedDeadline,
        proposedDeadlineRemarks: remarks,
        events: {
          create: {
            actorUserId: params.actorUserId,
            type: 'TIMELINE_REVISION_REQUESTED',
            fromStatus: row.status,
            toStatus: 'TIMELINE_REVISION_REQUESTED',
            remarks: remarks || 'Requested a revised timeline',
            newDeadline: proposedDeadline,
          },
        },
      },
    });
    return mapTask(await loadTask(updated.id));
  },

  /**
   * Assigner decides on a timeline revision request.
   * - accept: task starts with the proposed deadline
   * - keep_original: task starts with the original deadline
   */
  async decideTimeline(params: {
    taskId: string;
    actorUserId: string;
    action: 'accept' | 'keep_original';
    remarks?: string | null;
  }) {
    const row = await prisma.workTask.findUnique({ where: { id: params.taskId } });
    if (!row) throw new Error('Task not found');
    if (row.assignerUserId !== params.actorUserId) {
      throw new Error('Only the person who assigned this task can decide the timeline');
    }
    if (row.status !== 'TIMELINE_REVISION_REQUESTED') {
      throw new Error('There is no pending timeline revision for this task');
    }
    if (!row.proposedDeadline) {
      throw new Error('Proposed deadline is missing');
    }

    const now = new Date();
    const acceptRevision = params.action === 'accept';
    const nextDeadline = acceptRevision ? row.proposedDeadline : row.deadline;
    const remarks =
      params.remarks?.trim() ||
      (acceptRevision
        ? 'Revised timeline accepted'
        : 'Kept original timeline');

    const updated = await prisma.workTask.update({
      where: { id: row.id },
      data: {
        status: 'ONGOING',
        deadline: nextDeadline,
        proposedDeadline: null,
        proposedDeadlineRemarks: null,
        startedAt: row.startedAt ?? now,
        events: {
          create: {
            actorUserId: params.actorUserId,
            type: 'TIMELINE_REVISION_DECIDED',
            fromStatus: row.status,
            toStatus: 'ONGOING',
            remarks,
            newDeadline: nextDeadline,
          },
        },
      },
    });
    return mapTask(await loadTask(updated.id));
  },

  async requestExtraApproval(params: {
    taskId: string;
    actorUserId: string;
    extraApproverUserId: string;
  }) {
    const row = await prisma.workTask.findUnique({ where: { id: params.taskId } });
    if (!row) throw new Error('Task not found');
    if (row.assigneeUserId !== params.actorUserId && row.assignerUserId !== params.actorUserId) {
      throw new Error('Only the assignee or assigner can request extra approval');
    }
    if (CLOSED.includes(row.status)) throw new Error('This task is already closed');
    if (params.extraApproverUserId === row.assigneeUserId || params.extraApproverUserId === row.assignerUserId) {
      throw new Error('Pick someone other than the assignee or assigner');
    }

    const updated = await prisma.workTask.update({
      where: { id: row.id },
      data: {
        extraApproverUserId: params.extraApproverUserId,
        extraApprovalStatus: 'PENDING',
        extraApprovalRemarks: null,
        extraApprovalDecidedAt: null,
        events: {
          create: {
            actorUserId: params.actorUserId,
            type: 'EXTRA_APPROVAL_REQUESTED',
            remarks: 'Extra approval requested',
          },
        },
      },
    });
    return mapTask(await loadTask(updated.id));
  },

  async decideExtraApproval(params: {
    taskId: string;
    actorUserId: string;
    approve: boolean;
    remarks?: string | null;
  }) {
    const row = await prisma.workTask.findUnique({ where: { id: params.taskId } });
    if (!row) throw new Error('Task not found');
    if (row.extraApproverUserId !== params.actorUserId) {
      throw new Error('Only the requested approver can decide this');
    }
    if (row.extraApprovalStatus !== 'PENDING') throw new Error('No pending extra approval');

    const updated = await prisma.workTask.update({
      where: { id: row.id },
      data: {
        extraApprovalStatus: params.approve ? 'APPROVED' : 'REJECTED',
        extraApprovalRemarks: params.remarks?.trim() || null,
        extraApprovalDecidedAt: new Date(),
        events: {
          create: {
            actorUserId: params.actorUserId,
            type: 'EXTRA_APPROVAL_DECIDED',
            remarks: params.remarks?.trim() || (params.approve ? 'Approved' : 'Rejected'),
          },
        },
      },
    });
    return mapTask(await loadTask(updated.id));
  },

  async review(params: {
    taskId: string;
    actorUserId: string;
    action: 'approve' | 'reject' | 'changes';
    remarks?: string | null;
    newDeadline?: Date | string | null;
  }) {
    const row = await prisma.workTask.findUnique({ where: { id: params.taskId } });
    if (!row) throw new Error('Task not found');
    if (row.assignerUserId !== params.actorUserId) {
      throw new Error('Only the person who assigned this task can review it');
    }
    if (row.status !== 'COMPLETED') {
      throw new Error('Review is only available after the assignee marks the task completed');
    }

    if (params.action === 'approve') {
      const updated = await prisma.workTask.update({
        where: { id: row.id },
        data: {
          status: 'APPROVED',
          reviewedAt: new Date(),
          reviewRemarks: params.remarks?.trim() || null,
          events: {
            create: {
              actorUserId: params.actorUserId,
              type: 'REVIEWED',
              fromStatus: row.status,
              toStatus: 'APPROVED',
              remarks: params.remarks?.trim() || 'Approved',
            },
          },
        },
      });
      return mapTask(await loadTask(updated.id));
    }

    if (params.action === 'reject') {
      const remarks = params.remarks?.trim();
      if (!remarks) throw new Error('Remarks are required when rejecting a task');
      const updated = await prisma.workTask.update({
        where: { id: row.id },
        data: {
          status: 'REJECTED',
          reviewedAt: new Date(),
          reviewRemarks: remarks,
          events: {
            create: {
              actorUserId: params.actorUserId,
              type: 'REVIEWED',
              fromStatus: row.status,
              toStatus: 'REJECTED',
              remarks,
            },
          },
        },
      });
      return mapTask(await loadTask(updated.id));
    }

    const remarks = params.remarks?.trim();
    if (!remarks) throw new Error('Remarks are required when asking for changes');
    if (!params.newDeadline) throw new Error('A new deadline date and time is required');
    const newDeadline = new Date(params.newDeadline);
    if (Number.isNaN(newDeadline.getTime())) throw new Error('Invalid new deadline');

    const updated = await prisma.workTask.update({
      where: { id: row.id },
      data: {
        status: 'CHANGES_REQUESTED',
        deadline: newDeadline,
        completedAt: null,
        reviewedAt: new Date(),
        reviewRemarks: remarks,
        events: {
          create: {
            actorUserId: params.actorUserId,
            type: 'REVIEWED',
            fromStatus: row.status,
            toStatus: 'CHANGES_REQUESTED',
            remarks,
            newDeadline,
          },
        },
      },
    });
    return mapTask(await loadTask(updated.id));
  },

  async addSubtask(params: {
    taskId: string;
    actorUserId: string;
    title: string;
    attachmentUrl?: string | null;
    attachmentName?: string | null;
    attachmentMime?: string | null;
  }) {
    const title = params.title.trim();
    if (!title) throw new Error('Subtask title is required');
    const row = await prisma.workTask.findUnique({
      where: { id: params.taskId },
      include: { subtasks: { select: { sortOrder: true }, orderBy: { sortOrder: 'desc' }, take: 1 } },
    });
    if (!row) throw new Error('Task not found');
    if (row.assignerUserId !== params.actorUserId) {
      throw new Error('Only the person who assigned this task can add subtasks');
    }
    if (CLOSED.includes(row.status)) throw new Error('This task is already closed');

    const nextOrder = (row.subtasks[0]?.sortOrder ?? -1) + 1;
    await prisma.workTaskSubtask.create({
      data: {
        taskId: row.id,
        title,
        sortOrder: nextOrder,
        attachmentUrl: params.attachmentUrl ?? null,
        attachmentName: params.attachmentName ?? null,
        attachmentMime: params.attachmentMime ?? null,
      },
    });
    await prisma.workTaskEvent.create({
      data: {
        taskId: row.id,
        actorUserId: params.actorUserId,
        type: 'SUBTASK_UPDATED',
        remarks: `Subtask added: ${title}`,
      },
    });
    return mapTask(await loadTask(row.id));
  },

  async setSubtaskDone(params: { taskId: string; subtaskId: string; actorUserId: string; isDone: boolean }) {
    const row = await prisma.workTask.findUnique({
      where: { id: params.taskId },
      include: { subtasks: { orderBy: { sortOrder: 'asc' } } },
    });
    if (!row) throw new Error('Task not found');
    if (row.assigneeUserId !== params.actorUserId) {
      throw new Error('Only the assignee can check subtasks');
    }
    if (CLOSED.includes(row.status)) throw new Error('This task is already closed');
    if (row.status === 'ASSIGNED' || row.status === 'TIMELINE_REVISION_REQUESTED') {
      throw new Error('Accept the assignment (or wait for the timeline decision) before working on subtasks');
    }

    const sub = row.subtasks.find((s) => s.id === params.subtaskId);
    if (!sub) throw new Error('Subtask not found');

    const now = new Date();
    await prisma.workTaskSubtask.update({
      where: { id: sub.id },
      data: {
        isDone: params.isDone,
        completedAt: params.isDone ? now : null,
      },
    });

    const doneCount = row.subtasks.reduce((n, s) => {
      const done = s.id === sub.id ? params.isDone : s.isDone;
      return n + (done ? 1 : 0);
    }, 0);
    const total = row.subtasks.length;
    const allDone = total > 0 && doneCount === total;

    let nextStatus: WorkTaskStatus = row.status;
    if (allDone && (row.status === 'ONGOING' || row.status === 'CHANGES_REQUESTED')) {
      nextStatus = 'COMPLETED';
    } else if (!allDone && row.status === 'COMPLETED') {
      nextStatus = 'ONGOING';
    }

    await prisma.workTask.update({
      where: { id: row.id },
      data: {
        status: nextStatus,
        startedAt: nextStatus === 'ONGOING' || nextStatus === 'COMPLETED' ? row.startedAt ?? now : row.startedAt,
        completedAt: nextStatus === 'COMPLETED' ? now : nextStatus === 'ONGOING' ? null : row.completedAt,
        events: {
          create: [
            {
              actorUserId: params.actorUserId,
              type: 'SUBTASK_UPDATED',
              remarks: params.isDone
                ? `Subtask checked: ${sub.title} (${doneCount}/${total})`
                : `Subtask unchecked: ${sub.title} (${doneCount}/${total})`,
            },
            ...(nextStatus !== row.status
              ? [
                  {
                    actorUserId: params.actorUserId,
                    type: 'STATUS_CHANGED' as const,
                    fromStatus: row.status,
                    toStatus: nextStatus,
                    remarks: allDone
                      ? 'All subtasks completed'
                      : doneCount === 0
                        ? 'Subtask unchecked'
                        : `${doneCount}/${total} subtasks done`,
                  },
                ]
              : []),
          ],
        },
      },
    });

    return mapTask(await loadTask(row.id));
  },
};
