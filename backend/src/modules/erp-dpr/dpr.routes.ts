import { Router, Request, Response } from 'express';
import { requireAuth } from '../../middleware/auth';
import { requirePermission } from '../../middleware/rbac';
import { ok, fail } from '../../utils/response';
import { dprService } from './dpr.service';

export const dprRouter = Router();

const p = (v: string | string[]) => (Array.isArray(v) ? v[0] : v);

dprRouter.get('/', requireAuth, requirePermission('DPR', 'READ'), async (req, res) => {
  try {
    const projectId = String(req.query.projectId ?? '') || undefined;
    return res.json(ok(await dprService.list({ projectId })));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

dprRouter.get('/contractor-resources', requireAuth, requirePermission('DPR', 'READ'), async (req, res) => {
  try {
    const contractorId = String(req.query.contractorId ?? '');
    const date = String(req.query.date ?? '') || undefined;
    return res.json(ok(await dprService.getContractorResourcesForDpr(contractorId, date)));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

dprRouter.get('/settings', requireAuth, requirePermission('DPR', 'READ'), async (_req, res) => {
  try {
    return res.json(ok(await dprService.getSettings()));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

dprRouter.patch('/settings', requireAuth, requirePermission('DPR', 'WRITE'), async (req: Request, res: Response) => {
  try {
    return res.json(ok(await dprService.updateSettings(req.body ?? {})));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

dprRouter.get('/:id/export.xlsx', requireAuth, requirePermission('DPR', 'READ'), async (req, res) => {
  try {
    const { buffer, fileName } = await dprService.exportDailyReportXlsx(p(req.params.id));
    res.setHeader(
      'Content-Type',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
    res.setHeader('Content-Disposition', `attachment; filename="${fileName}"`);
    return res.send(buffer);
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to export DPR'));
  }
});

dprRouter.get('/:id/export.pdf', requireAuth, requirePermission('DPR', 'READ'), async (req, res) => {
  try {
    const { buffer, fileName } = await dprService.exportDailyReportPdf(p(req.params.id));
    res.setHeader('Content-Type', 'application/pdf');
    res.setHeader('Content-Disposition', `attachment; filename="${fileName}"`);
    return res.send(buffer);
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to export DPR PDF'));
  }
});

dprRouter.get('/:id', requireAuth, requirePermission('DPR', 'READ'), async (req, res) => {
  try {
    return res.json(ok(await dprService.getById(p(req.params.id))));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

dprRouter.post('/', requireAuth, requirePermission('DPR', 'WRITE'), async (req: Request, res: Response) => {
  try {
    return res.status(201).json(ok(await dprService.create(req.body ?? {}, req.user?.id)));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

dprRouter.put('/:id', requireAuth, requirePermission('DPR', 'WRITE'), async (req: Request, res: Response) => {
  try {
    return res.json(ok(await dprService.update(p(req.params.id), req.body ?? {}, req.user?.id)));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

dprRouter.delete('/:id', requireAuth, requirePermission('DPR', 'DELETE'), async (req: Request, res: Response) => {
  try {
    return res.json(ok(await dprService.remove(p(req.params.id))));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});
