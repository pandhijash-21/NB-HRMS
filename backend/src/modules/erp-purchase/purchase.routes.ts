import { Router, Request, Response } from 'express';
import multer from 'multer';
import { requireAuth } from '../../middleware/auth';
import {
  requireAnyModuleAnyAction,
  requireAnyPermission,
  type PermissionAction,
} from '../../middleware/rbac';

/** PURCHASE_* feature with parent PURCHASE (and optional STORE for PR create/list). */
function purchaseFeature(
  featureKey: string | string[],
  action: PermissionAction,
  extraParents: string[] = [],
) {
  const features = Array.isArray(featureKey) ? featureKey : [featureKey];
  return requireAnyPermission([...features, 'PURCHASE', ...extraParents], action);
}
import { ok, fail } from '../../utils/response';
import { prisma } from '../../config/prisma';
import { purchaseService } from './purchase.service';
import { quotationService } from './quotation.service';
import { previewNextPrNumber } from './purchase-sequence';
import { vendorPortalAdminRouter } from './vendor-portal.routes';

export const purchaseRouter = Router();
purchaseRouter.use(vendorPortalAdminRouter);
const p = (v: string | string[]) => (Array.isArray(v) ? v[0] : v);
const poUpload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 15 * 1024 * 1024 },
});

async function resolveEmployeeId(userId?: string): Promise<number | undefined> {
  if (!userId) return undefined;
  const emp = await prisma.employee.findFirst({
    where: { userId, status: 'ACTIVE' },
    select: { id: true },
  });
  return emp?.id;
}

// Settings
purchaseRouter.get('/settings', requireAuth, purchaseFeature('PURCHASE_CONFIG', 'READ'), async (_req, res) => {
  try {
    return res.json(ok(await purchaseService.getSettings()));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

purchaseRouter.patch('/settings', requireAuth, purchaseFeature('PURCHASE_CONFIG', 'WRITE'), async (req: Request, res: Response) => {
  try {
    return res.json(ok(await purchaseService.updateSettings(req.body ?? {})));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

purchaseRouter.get(
  '/settings/project-sequence-starts',
  requireAuth,
  purchaseFeature('PURCHASE_CONFIG', 'READ'),
  async (_req, res) => {
    try {
      return res.json(ok(await purchaseService.listProjectSequenceStarts()));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.patch(
  '/settings/project-sequence-starts/:projectId',
  requireAuth,
  purchaseFeature('PURCHASE_CONFIG', 'WRITE'),
  async (req: Request, res: Response) => {
    try {
      return res.json(
        ok(await purchaseService.updateProjectSequenceStart(p(req.params.projectId), req.body ?? {})),
      );
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

// List / get
purchaseRouter.get(
  '/requests',
  requireAuth,
  purchaseFeature('PURCHASE_PR', 'READ', ['STORE']),
  async (req: Request, res: Response) => {
    try {
      const status = String(req.query.status ?? '') || undefined;
      const mine = String(req.query.mine ?? '') === 'true';
      const pendingForMe = String(req.query.pendingForMe ?? '') === 'true';
      const employeeId = await resolveEmployeeId(req.user?.id);

      return res.json(
        ok(
          await purchaseService.list({
            status,
            approverEmployeeId: pendingForMe ? employeeId : undefined,
            requestedByEmployeeId: mine ? employeeId : undefined,
          }),
        ),
      );
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

/** Peek next PR number for New PR form (does not consume sequence). */
purchaseRouter.get(
  '/requests/preview-number',
  requireAuth,
  purchaseFeature('PURCHASE_PR', 'READ', ['STORE']),
  async (req: Request, res: Response) => {
    try {
      const projectId = String(req.query.projectId ?? '').trim();
      if (!projectId) return res.status(400).json(fail('projectId is required'));
      const dateRaw = String(req.query.date ?? '').trim();
      let docDate = new Date();
      if (dateRaw) {
        const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(dateRaw);
        docDate = m
          ? new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]))
          : new Date(dateRaw);
      }
      if (Number.isNaN(docDate.getTime())) {
        return res.status(400).json(fail('Invalid date'));
      }
      const settings = await purchaseService.getSettings();
      const preview = await previewNextPrNumber(
        projectId,
        docDate,
        settings.fyStartMonth ?? 4,
        settings.fyStartDay ?? 1,
        settings.docSequenceStart ?? 1,
      );
      return res.json(ok(preview));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.get(
  '/requests/:id',
  requireAuth,
  purchaseFeature('PURCHASE_PR', 'READ', ['STORE']),
  async (req: Request, res: Response) => {
    try {
      return res.json(ok(await purchaseService.getById(p(req.params.id))));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.post(
  '/requests',
  requireAuth,
  purchaseFeature('PURCHASE_PR', 'WRITE', ['STORE']),
  async (req: Request, res: Response) => {
  try {
    const employeeId = await resolveEmployeeId(req.user?.id);
    return res.status(201).json(
      ok(
        await purchaseService.create(req.body ?? {}, {
          userId: req.user?.id,
          employeeId,
        }),
      ),
    );
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

purchaseRouter.patch(
  '/requests/:id',
  requireAuth,
  purchaseFeature('PURCHASE_PR', 'WRITE', ['STORE']),
  async (req: Request, res: Response) => {
  try {
    return res.json(ok(await purchaseService.update(p(req.params.id), req.body ?? {})));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

purchaseRouter.post(
  '/requests/:id/submit',
  requireAuth,
  purchaseFeature('PURCHASE_PR', 'WRITE', ['STORE']),
  async (req: Request, res: Response) => {
  try {
    return res.json(ok(await purchaseService.submit(p(req.params.id))));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

const prApproveGuard = requireAnyModuleAnyAction(['PURCHASE_PR', 'PURCHASE'], ['APPROVE', 'WRITE']);

purchaseRouter.post(
  '/requests/:id/approve',
  requireAuth,
  prApproveGuard,
  async (req: Request, res: Response) => {
    try {
      const employeeId = await resolveEmployeeId(req.user?.id);
      return res.json(ok(await purchaseService.approve(p(req.params.id), employeeId)));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.post(
  '/requests/:id/reject',
  requireAuth,
  prApproveGuard,
  async (req: Request, res: Response) => {
    try {
      const employeeId = await resolveEmployeeId(req.user?.id);
      return res.json(
        ok(await purchaseService.reject(p(req.params.id), (req.body as { reason?: string })?.reason, employeeId)),
      );
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.delete(
  '/requests/:id',
  requireAuth,
  purchaseFeature('PURCHASE_PR', 'WRITE', ['STORE']),
  async (req: Request, res: Response) => {
  try {
    return res.json(ok(await purchaseService.remove(p(req.params.id))));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

// Per-line vendor remarks on approved PR (before sending portal link)
purchaseRouter.patch(
  '/requests/:id/line-remarks',
  requireAuth,
  purchaseFeature(['PURCHASE_PR', 'PURCHASE_QUOTATION'], 'WRITE'),
  async (req: Request, res: Response) => {
    try {
      return res.json(ok(await purchaseService.updateLineRemarks(p(req.params.id), req.body ?? {})));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

// ── Quotations / Comparison Sheet (against approved PR) ─────────────────────

purchaseRouter.get(
  '/requests/:id/quotations',
  requireAuth,
  purchaseFeature('PURCHASE_QUOTATION', 'READ'),
  async (req: Request, res: Response) => {
    try {
      return res.json(ok(await quotationService.listByPurchaseRequest(p(req.params.id))));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.get(
  '/requests/:id/comparison',
  requireAuth,
  purchaseFeature('PURCHASE_QUOTATION', 'READ'),
  async (req: Request, res: Response) => {
    try {
      return res.json(ok(await quotationService.getComparisonSheet(p(req.params.id))));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.post(
  '/requests/:id/quotations',
  requireAuth,
  purchaseFeature('PURCHASE_QUOTATION', 'WRITE'),
  async (req: Request, res: Response) => {
    try {
      return res.status(201).json(
        ok(
          await quotationService.create(p(req.params.id), req.body ?? {}, {
            userId: req.user?.id,
          }),
        ),
      );
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.get(
  '/quotations/:id',
  requireAuth,
  purchaseFeature('PURCHASE_QUOTATION', 'READ'),
  async (req: Request, res: Response) => {
    try {
      return res.json(ok(await quotationService.getById(p(req.params.id))));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.patch(
  '/quotations/:id',
  requireAuth,
  purchaseFeature('PURCHASE_QUOTATION', 'WRITE'),
  async (req: Request, res: Response) => {
    try {
      return res.json(ok(await quotationService.update(p(req.params.id), req.body ?? {})));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.post(
  '/quotations/:id/submit',
  requireAuth,
  purchaseFeature('PURCHASE_QUOTATION', 'WRITE'),
  async (req: Request, res: Response) => {
    try {
      return res.json(ok(await quotationService.submit(p(req.params.id))));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.get(
  '/employees-for-store-contact',
  requireAuth,
  purchaseFeature(['PURCHASE_PR', 'PURCHASE_PO'], 'READ', ['STORE']),
  async (_req: Request, res: Response) => {
    try {
      return res.json(ok(await purchaseService.listEmployeesForStoreContact()));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

const quotationSelectGuard = requireAnyModuleAnyAction(
  ['PURCHASE_QUOTATION', 'PURCHASE_PO', 'PURCHASE'],
  ['APPROVE', 'WRITE'],
);

purchaseRouter.post(
  '/quotations/:id/select',
  requireAuth,
  quotationSelectGuard,
  async (req: Request, res: Response) => {
    try {
      const employeeId = await resolveEmployeeId(req.user?.id);
      return res.json(
        ok(await quotationService.selectAndCreatePo(p(req.params.id), employeeId, req.body ?? {})),
      );
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.delete(
  '/quotations/:id',
  requireAuth,
  purchaseFeature('PURCHASE_QUOTATION', 'WRITE'),
  async (req: Request, res: Response) => {
    try {
      return res.json(ok(await quotationService.remove(p(req.params.id))));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

// ── Comparison Sheet / PO print ─────────────────────────────────────────────

purchaseRouter.get(
  '/requests/:id/comparison/export.xlsx',
  requireAuth,
  purchaseFeature('PURCHASE_QUOTATION', 'READ'),
  async (req: Request, res: Response) => {
    try {
      const companyName =
        typeof req.query.companyName === 'string' ? req.query.companyName : undefined;
      const { buffer, fileName } = await purchaseService.exportComparisonSheet(
        p(req.params.id),
        companyName,
      );
      res.setHeader(
        'Content-Type',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      res.setHeader('Content-Disposition', `attachment; filename="${fileName}"`);
      return res.send(buffer);
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to export CS'));
    }
  },
);

purchaseRouter.get(
  '/requests/:id/comparison/export.pdf',
  requireAuth,
  purchaseFeature('PURCHASE_QUOTATION', 'READ'),
  async (req: Request, res: Response) => {
    try {
      const companyName =
        typeof req.query.companyName === 'string' ? req.query.companyName : undefined;
      const { buffer, fileName } = await purchaseService.exportComparisonSheetPdf(
        p(req.params.id),
        companyName,
      );
      res.setHeader('Content-Type', 'application/pdf');
      res.setHeader('Content-Disposition', `attachment; filename="${fileName}"`);
      return res.send(buffer);
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to export CS PDF'));
    }
  },
);

const poWriteGuard = requireAnyModuleAnyAction(['PURCHASE_PO', 'PURCHASE'], ['APPROVE', 'WRITE']);

purchaseRouter.get(
  '/orders',
  requireAuth,
  purchaseFeature(['PURCHASE_PO', 'PURCHASE_PR', 'PURCHASE_QUOTATION'], 'READ'),
  async (_req: Request, res: Response) => {
    try {
      return res.json(ok(await purchaseService.listPurchaseOrderRegister()));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to list purchase orders'));
    }
  },
);

purchaseRouter.post(
  '/orders/upload',
  requireAuth,
  poWriteGuard,
  poUpload.single('file'),
  async (req: Request, res: Response) => {
    try {
      if (!req.file) return res.status(400).json(fail('Excel or PDF file is required'));
      return res.status(201).json(
        ok(
          await purchaseService.uploadHistoricalPurchaseOrder(
            req.file,
            (req.body ?? {}) as Record<string, unknown>,
            req.user?.id,
          ),
        ),
      );
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to upload purchase order'));
    }
  },
);

purchaseRouter.get(
  '/orders/uploaded/:id/file',
  requireAuth,
  purchaseFeature(['PURCHASE_PO', 'PURCHASE_PR', 'PURCHASE_QUOTATION'], 'READ'),
  async (req: Request, res: Response) => {
    try {
      const { buffer, fileName, mimeType } = await purchaseService.downloadUploadedPurchaseOrder(
        p(req.params.id),
      );
      const safeName = fileName.replace(/["\r\n]/g, '_');
      res.setHeader('Content-Type', mimeType);
      res.setHeader(
        'Content-Disposition',
        `attachment; filename="${safeName}"; filename*=UTF-8''${encodeURIComponent(fileName)}`,
      );
      res.setHeader('Access-Control-Expose-Headers', 'Content-Disposition, x-filename');
      res.setHeader('x-filename', encodeURIComponent(fileName));
      res.setHeader('Content-Length', String(buffer.length));
      return res.send(buffer);
    } catch (e: unknown) {
      return res
        .status(400)
        .json(fail(e instanceof Error ? e.message : 'Failed to download uploaded purchase order'));
    }
  },
);

purchaseRouter.delete(
  '/orders/uploaded/:id',
  requireAuth,
  poWriteGuard,
  async (req: Request, res: Response) => {
    try {
      return res.json(ok(await purchaseService.deleteUploadedPurchaseOrder(p(req.params.id))));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to delete uploaded purchase order'));
    }
  },
);

/** Direct PO by approving manager — full vendor-link commercial fields; auto OPEN. */
purchaseRouter.post(
  '/orders/direct',
  requireAuth,
  poWriteGuard,
  async (req: Request, res: Response) => {
    try {
      const employeeId = await resolveEmployeeId(req.user?.id);
      return res.status(201).json(
        ok(
          await quotationService.createDirectPurchaseOrder(req.body ?? {}, {
            userId: req.user?.id,
            employeeId,
          }),
        ),
      );
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.get(
  '/orders/:id',
  requireAuth,
  purchaseFeature('PURCHASE_PO', 'READ'),
  async (req: Request, res: Response) => {
    try {
      return res.json(ok(await purchaseService.getPurchaseOrder(p(req.params.id))));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.patch(
  '/orders/:id',
  requireAuth,
  purchaseFeature('PURCHASE_PO', 'WRITE'),
  async (req: Request, res: Response) => {
    try {
      return res.json(ok(await purchaseService.updatePurchaseOrder(p(req.params.id), req.body ?? {})));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

purchaseRouter.get(
  '/orders/:id/export.xlsx',
  requireAuth,
  purchaseFeature('PURCHASE_PO', 'READ'),
  async (req: Request, res: Response) => {
    try {
      const { buffer, fileName } = await purchaseService.exportPurchaseOrderXlsx(p(req.params.id));
      res.setHeader(
        'Content-Type',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      res.setHeader('Content-Disposition', `attachment; filename="${fileName}"`);
      return res.send(buffer);
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to export PO'));
    }
  },
);

purchaseRouter.get(
  '/orders/:id/export.pdf',
  requireAuth,
  purchaseFeature('PURCHASE_PO', 'READ'),
  async (req: Request, res: Response) => {
    try {
      const { buffer, fileName } = await purchaseService.exportPurchaseOrderPdf(p(req.params.id));
      res.setHeader('Content-Type', 'application/pdf');
      res.setHeader('Content-Disposition', `attachment; filename="${fileName}"`);
      return res.send(buffer);
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to export PO PDF'));
    }
  },
);
