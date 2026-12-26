import { Router, type NextFunction, type Request, type Response } from 'express';
import { prisma } from '../../config/prisma';
import { requireAuth } from '../../middleware/auth';
import { requireAuditPermission } from '../audit/audit.routes';
import { fail, ok } from '../../utils/response';
import { isItAdminRole } from './permissions-map';
import { listAdminLoginLogs } from './adminLoginLog.service';

export const adminLoginLogRouter = Router();

async function requireAdminLoginLogPermission(req: Request, res: Response, next: NextFunction) {
  const role = req.user?.roleName ?? req.user?.role;
  if (isItAdminRole(role)) return next();
  if (req.user?.id) {
    try {
      const user = await prisma.user.findUnique({
        where: { id: req.user.id },
        select: { username: true },
      });
      if (isItAdminRole(user?.username)) return next();
    } catch {
      // Fall through to the normal audit permission check.
    }
  }
  return requireAuditPermission(req, res, next);
}

adminLoginLogRouter.get('/', requireAuth, requireAdminLoginLogPermission, async (req: Request, res: Response) => {
  try {
    const data = await listAdminLoginLogs({
      search: typeof req.query.search === 'string' ? req.query.search : undefined,
      page: req.query.page != null ? Number(req.query.page) : 1,
      limit: req.query.limit != null ? Number(req.query.limit) : 40,
    });
    return res.json(ok(data));
  } catch (err: any) {
    return res.status(500).json(fail(err?.message ?? 'Unable to load admin login logs'));
  }
});
