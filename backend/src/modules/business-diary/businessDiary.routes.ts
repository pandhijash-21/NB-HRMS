import { Router, Request, Response, NextFunction } from 'express';
import multer from 'multer';
import { requireAuth } from '../../middleware/auth';
import { requireAnyPermission, type PermissionAction } from '../../middleware/rbac';
import { ok, fail } from '../../utils/response';
import { hasCompanyAdminPrivileges, isAdminRole } from '../auth/permissions-map';
import { uploadService } from '../personal-education/upload.service';
import { businessDiaryService } from './businessDiary.service';
import { buildTemplateBuffer, commitImport, previewImport } from './businessDiary.import';
import {
  buildExcelTableBuffer,
  buildPdfTableBuffer,
  DIARY_DEFAULT_EXCEL_KEYS,
  DIARY_DEFAULT_PDF_KEYS,
  DIARY_EXPORT_COLUMNS,
  resolveExportColumns,
  VISITOR_DEFAULT_EXPORT_KEYS,
  VISITOR_EXPORT_COLUMNS,
} from './businessDiary.export';
import type { DiaryActor } from './businessDiary.types';

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 15 * 1024 * 1024 },
});

export const businessDiaryRouter = Router();
businessDiaryRouter.use(requireAuth);

function action(req: Request): PermissionAction {
  return req.method === 'GET' || req.method === 'HEAD' ? 'READ' : 'WRITE';
}

/**
 * Access gate:
 * - Admin / BUSINESS_DIARY* / DESK_MANAGE / VISITOR_DESK → full module entry
 * - Any authenticated employee (employeeId) → own-scope only (hard-enforced in service)
 * Inbox / share / import / delete require manage|viewAll (Admin/Reception).
 */
const HR_DIARY_ROLES = new Set(['HR', 'HR_HEAD', 'HR_ADMIN', 'HR_MANAGER']);

function hasDiaryAdmin(user: any): boolean {
  const role = String(user?.roleName || user?.role || '').trim().toUpperCase();
  return (
    isAdminRole(role) ||
    HR_DIARY_ROLES.has(role) ||
    hasCompanyAdminPrivileges(user?.roleName || user?.role, user?.companyAdminGranted)
  );
}

function requireDiaryAccess(req: Request, res: Response, next: NextFunction) {
  const user = (req as any).user || {};
  if (hasDiaryAdmin(user)) return next();
  if (
    hasModule(req, 'BUSINESS_DIARY') ||
    hasModule(req, 'BUSINESS_DIARY_VIEW_ALL') ||
    hasModule(req, 'BUSINESS_DIARY_MANAGE') ||
    hasModule(req, 'VISITOR_DESK') ||
    hasModule(req, 'DESK_MANAGE') ||
    user.employeeId != null
  ) {
    return next();
  }
  return requireAnyPermission(['BUSINESS_DIARY', 'BUSINESS_DIARY_VIEW_ALL', 'BUSINESS_DIARY_MANAGE'], action(req))(
    req,
    res,
    next,
  );
}

businessDiaryRouter.use(requireDiaryAccess);

function hasModule(req: Request, key: string, needWrite = false): boolean {
  const user = (req as any).user || {};
  if (hasDiaryAdmin(user)) return true;
  const perms = (user.permissions || {}) as Record<string, any>;
  const p = perms[key] || perms[key.toLowerCase()];
  if (!p) return false;
  // PermissionMap style: ['READ','WRITE'] or object style: { read, write }
  if (Array.isArray(p)) {
    const upper = p.map((x) => String(x).toUpperCase());
    if (needWrite) return upper.includes('WRITE') || upper.includes('MANAGE') || upper.includes('DELETE');
    return upper.includes('READ') || upper.includes('WRITE') || upper.includes('MANAGE');
  }
  if (needWrite) return !!(p.write || p.canWrite || p.can_write);
  return !!(p.read || p.write || p.canRead || p.canWrite || p.can_read || p.can_write);
}

/** Admin + Reception (DESK_MANAGE / BUSINESS_DIARY_MANAGE|VIEW_ALL). Not bare DESK_CHECKIN. */
export function actorFromReq(req: Request): DiaryActor {
  const user = (req as any).user || {};
  const role = String(user.roleName || user.role || '');
  const admin = hasDiaryAdmin(user);
  const manage =
    admin ||
    hasModule(req, 'BUSINESS_DIARY_MANAGE', true) ||
    hasModule(req, 'DESK_MANAGE', true);
  const viewAll =
    manage ||
    admin ||
    hasModule(req, 'BUSINESS_DIARY_VIEW_ALL', false) ||
    hasModule(req, 'DESK_MANAGE', false);
  return {
    userId: user.id || user.userId || null,
    employeeId: user.employeeId != null ? Number(user.employeeId) : null,
    name: user.name || user.fullName || user.email || user.username || null,
    role,
    viewAll,
    manage,
  };
}

function statusOf(e: any): number {
  return typeof e?.status === 'number' ? e.status : 400;
}

businessDiaryRouter.get('/inbox', async (req, res) => {
  try {
    const rows = await businessDiaryService.listInbox(actorFromReq(req));
    return res.json(ok(rows));
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'Failed to load inbox'));
  }
});

businessDiaryRouter.post('/share-visitor', async (req, res) => {
  try {
    const rawAssign = req.body?.assignedToEmployeeId;
    const assignedToEmployeeId =
      rawAssign == null || rawAssign === '' ? null : Number(rawAssign);
    const entry = await businessDiaryService.shareVisitor(
      String(req.body?.visitorId || ''),
      {
        assignedToEmployeeId: Number.isFinite(assignedToEmployeeId as number)
          ? (assignedToEmployeeId as number)
          : null,
        officeBranch: req.body?.officeBranch,
        note: req.body?.note,
      },
      actorFromReq(req),
    );
    return res.status(201).json(ok(entry));
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'Share failed'));
  }
});

businessDiaryRouter.get('/', async (req, res) => {
  try {
    const result = await businessDiaryService.list(
      {
        search: req.query.search as string | undefined,
        department: req.query.department as string | undefined,
        city: req.query.city as string | undefined,
        year: req.query.year ? Number(req.query.year) : undefined,
        rating: req.query.rating as string | undefined,
        assignedToEmployeeId: req.query.assignedToEmployeeId
          ? Number(req.query.assignedToEmployeeId)
          : undefined,
        officeBranch: req.query.officeBranch as string | undefined,
        page: req.query.page ? Number(req.query.page) : undefined,
        pageSize: req.query.pageSize ? Number(req.query.pageSize) : undefined,
        sort: req.query.sort as string | undefined,
        order: req.query.order === 'asc' ? 'asc' : 'desc',
      },
      actorFromReq(req),
    );
    return res.json(ok(result));
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'Failed to list entries'));
  }
});

businessDiaryRouter.get('/template.xlsx', async (_req, res) => {
  try {
    const buf = await buildTemplateBuffer();
    res.setHeader('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    res.setHeader('Content-Disposition', 'attachment; filename="business-diary-template.xlsx"');
    return res.send(buf);
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Template failed'));
  }
});

function diaryListArgs(req: Request, opts?: { page?: number; pageSize?: number; maxPageSize?: number }) {
  return {
    search: req.query.search as string | undefined,
    department: req.query.department as string | undefined,
    city: req.query.city as string | undefined,
    year: req.query.year ? Number(req.query.year) : undefined,
    rating: req.query.rating as string | undefined,
    assignedToEmployeeId: req.query.assignedToEmployeeId ? Number(req.query.assignedToEmployeeId) : undefined,
    officeBranch: req.query.officeBranch as string | undefined,
    page: opts?.page ?? (req.query.page ? Number(req.query.page) : undefined),
    pageSize: opts?.pageSize ?? (req.query.pageSize ? Number(req.query.pageSize) : undefined),
    maxPageSize: opts?.maxPageSize,
    sort: req.query.sort as string | undefined,
    order: (req.query.order === 'asc' ? 'asc' : 'desc') as 'asc' | 'desc',
  };
}

function visitorListArgs(req: Request, opts?: { page?: number; pageSize?: number; maxPageSize?: number }) {
  return {
    search: req.query.search as string | undefined,
    status: req.query.status as string | undefined,
    visitorType: req.query.visitorType as string | undefined,
    buildingId: req.query.buildingId as string | undefined,
    from: req.query.from as string | undefined,
    to: req.query.to as string | undefined,
    page: opts?.page ?? (req.query.page ? Number(req.query.page) : undefined),
    pageSize: opts?.pageSize ?? (req.query.pageSize ? Number(req.query.pageSize) : undefined),
    maxPageSize: opts?.maxPageSize,
  };
}

function summarizeFilters(pairs: Array<[string, string | number | undefined]>): string | undefined {
  const parts = pairs
    .filter(([, v]) => v !== undefined && String(v).trim() !== '')
    .map(([k, v]) => `${k}: ${String(v).trim()}`);
  return parts.length ? parts.join(' • ') : undefined;
}

businessDiaryRouter.get('/export.xlsx', async (req, res) => {
  try {
    const actor = actorFromReq(req);
    const args = diaryListArgs(req, { page: 1, pageSize: 5000, maxPageSize: 5000 });
    const result = await businessDiaryService.list(args, actor);
    const cols = resolveExportColumns(
      DIARY_EXPORT_COLUMNS,
      DIARY_DEFAULT_EXCEL_KEYS,
      req.query.columns as string | string[] | undefined,
    );
    const buf = await buildExcelTableBuffer('Business Diary', cols, result.rows);
    res.setHeader('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    res.setHeader('Content-Disposition', 'attachment; filename="business-diary-export.xlsx"');
    return res.send(buf);
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'Export failed'));
  }
});

businessDiaryRouter.get('/export.pdf', async (req, res) => {
  try {
    const actor = actorFromReq(req);
    const args = diaryListArgs(req, { page: 1, pageSize: 5000, maxPageSize: 5000 });
    const result = await businessDiaryService.list(args, actor);
    const cols = resolveExportColumns(
      DIARY_EXPORT_COLUMNS,
      DIARY_DEFAULT_PDF_KEYS,
      req.query.columns as string | string[] | undefined,
    );
    const filterSummary = summarizeFilters([
      ['Search', args.search],
      ['Department', args.department],
      ['City', args.city],
      ['Year', args.year],
      ['Rating', args.rating],
      ['Branch', args.officeBranch],
    ]);
    const buf = await buildPdfTableBuffer('NB Business Diary Records', cols, result.rows, { filterSummary });
    res.setHeader('Content-Type', 'application/pdf');
    res.setHeader('Content-Disposition', 'attachment; filename="business-diary-export.pdf"');
    return res.send(buf);
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'PDF export failed'));
  }
});

businessDiaryRouter.get('/visitors', async (req, res) => {
  try {
    const result = await businessDiaryService.listVisitors(visitorListArgs(req), actorFromReq(req));
    return res.json(ok(result));
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'Failed to load visitor data'));
  }
});

businessDiaryRouter.get('/visitors/export.xlsx', async (req, res) => {
  try {
    const args = {
      ...visitorListArgs(req, { page: 1, pageSize: 5000, maxPageSize: 5000 }),
      excludeTest: true,
    };
    const result = await businessDiaryService.listVisitors(args, actorFromReq(req));
    const cols = resolveExportColumns(
      VISITOR_EXPORT_COLUMNS,
      VISITOR_DEFAULT_EXPORT_KEYS,
      req.query.columns as string | string[] | undefined,
    );
    const buf = await buildExcelTableBuffer('Visitor Data', cols, result.rows);
    res.setHeader('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    res.setHeader('Content-Disposition', 'attachment; filename="business-diary-visitors.xlsx"');
    return res.send(buf);
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'Visitor Excel export failed'));
  }
});

businessDiaryRouter.get('/visitors/export.pdf', async (req, res) => {
  try {
    const args = {
      ...visitorListArgs(req, { page: 1, pageSize: 5000, maxPageSize: 5000 }),
      excludeTest: true,
    };
    const result = await businessDiaryService.listVisitors(args, actorFromReq(req));
    const cols = resolveExportColumns(
      VISITOR_EXPORT_COLUMNS,
      VISITOR_DEFAULT_EXPORT_KEYS,
      req.query.columns as string | string[] | undefined,
    );
    const filterSummary = summarizeFilters([
      ['Search', args.search],
      ['Status', args.status],
      ['Type', args.visitorType],
      ['From', args.from],
      ['To', args.to],
    ]);
    const buf = await buildPdfTableBuffer('NB Visitor Data Report', cols, result.rows, { filterSummary });
    res.setHeader('Content-Type', 'application/pdf');
    res.setHeader('Content-Disposition', 'attachment; filename="business-diary-visitors.pdf"');
    return res.send(buf);
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'Visitor PDF export failed'));
  }
});

businessDiaryRouter.post('/import/preview', upload.single('file'), async (req, res) => {
  try {
    if (!req.file?.buffer) return res.status(400).json(fail('Upload an .xlsx or .csv file'));
    const preview = await previewImport({
      buffer: req.file.buffer,
      filename: req.file.originalname,
      actor: actorFromReq(req),
      defaultOfficeBranch: (req.body?.officeBranch as string) || null,
    });
    return res.json(ok(preview));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Import preview failed'));
  }
});

businessDiaryRouter.post('/import/commit', async (req, res) => {
  try {
    const result = await commitImport({
      rows: Array.isArray(req.body?.rows) ? req.body.rows : [],
      actor: actorFromReq(req),
      onDuplicate: req.body?.onDuplicate === 'update' ? 'update' : 'skip',
    });
    return res.json(ok(result));
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'Import commit failed'));
  }
});

/** Own-scope employees may upload card images for records they can edit; no extra WRITE grant required. */
businessDiaryRouter.post('/upload-card', upload.single('file'), async (req, res) => {
  try {
    if (!req.file?.buffer) return res.status(400).json(fail('Image file required'));
    const url = await uploadService.uploadToCloudinary(req.file, 'business-diary');
    return res.status(201).json(ok({ url }));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Upload failed'));
  }
});

businessDiaryRouter.get('/:id', async (req, res) => {
  try {
    const entry = await businessDiaryService.get(String(req.params.id), actorFromReq(req));
    return res.json(ok(entry));
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'Not found'));
  }
});

businessDiaryRouter.post('/', async (req, res) => {
  try {
    const entry = await businessDiaryService.create(req.body || {}, actorFromReq(req));
    return res.status(201).json(ok(entry));
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'Create failed'));
  }
});

businessDiaryRouter.patch('/:id', async (req, res) => {
  try {
    const entry = await businessDiaryService.update(String(req.params.id), req.body || {}, actorFromReq(req));
    return res.json(ok(entry));
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'Update failed'));
  }
});

businessDiaryRouter.delete('/:id', async (req, res) => {
  try {
    const result = await businessDiaryService.remove(String(req.params.id), actorFromReq(req));
    return res.json(ok(result));
  } catch (e: any) {
    return res.status(statusOf(e)).json(fail(e.message || 'Delete failed'));
  }
});
