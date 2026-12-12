import { Router, Request, Response, NextFunction } from 'express';
import { requireAuth } from '../../middleware/auth';
import { requireAnyPermission, requireFeatureOrParent, type PermissionAction } from '../../middleware/rbac';
import { ok, fail } from '../../utils/response';
import { hasCompanyAdminPrivileges, isAdminRole } from '../auth/permissions-map';
import { visitorService, VisitorScanError } from './visitor.service';
import { hubApiService } from '../hub/hub.service';

const DESK_FEATURE_KEYS = [
  'DESK_CHECKIN',
  'DESK_CHECKOUT',
  'DESK_PREREGISTER',
  'DESK_SCANNER',
  'DESK_SCANNER_LINK',
  'DESK_BUILDINGS',
  'DESK_CP_TRANSFER',
  'DESK_COURIER',
  'DESK_EVACUATION',
  'DESK_MEMBERS',
  'DESK_MANAGE',
] as const;

function deskAction(req: Request): PermissionAction {
  return req.method === 'GET' || req.method === 'HEAD' ? 'READ' : 'WRITE';
}

/** Parent VISITOR_DESK or any DESK_* feature unlocks the desk router. */
function requireDeskAccess(req: Request, res: Response, next: NextFunction) {
  return requireAnyPermission(['VISITOR_DESK', ...DESK_FEATURE_KEYS], deskAction(req))(req, res, next);
}

function paramId(req: Request, key = 'id'): string {
  const raw = req.params[key];
  return Array.isArray(raw) ? raw[0] : raw;
}

function isScanError(e: unknown): e is VisitorScanError {
  if (e instanceof VisitorScanError) return true;
  // Duck-type: protects against rare CJS interop cases where instanceof fails.
  return (
    !!e &&
    typeof e === 'object' &&
    (e as any).name === 'VisitorScanError' &&
    typeof (e as any).message === 'string' &&
    typeof (e as any).status === 'number'
  );
}

function scanErrorStatus(e: unknown): number {
  if (isScanError(e)) {
    const status = Number((e as VisitorScanError).status);
    return Number.isFinite(status) && status >= 400 && status < 600 ? status : 400;
  }
  return 400;
}

/** Never attach raw Prisma/enriched graphs — they can break res.json and become opaque 500s. */
function scanErrorPayload(e: unknown) {
  if (isScanError(e)) {
    return { success: false as const, error: String((e as VisitorScanError).message || 'Request failed') };
  }
  return fail(e instanceof Error ? e.message : 'Request failed');
}

function sendScanError(res: Response, e: unknown) {
  const status = scanErrorStatus(e);
  const payload = scanErrorPayload(e);
  try {
    return res.status(status).json(payload);
  } catch (serErr) {
    console.error('visitor route failed to serialize error', serErr);
    try {
      return res.status(status).type('json').send(JSON.stringify({ success: false, error: payload.error }));
    } catch {
      return res.status(500).json(fail('Internal server error'));
    }
  }
}

// ── Public (no auth): visitor pass page + open scanner device ──────────────

export const visitorPublicRouter = Router();

visitorPublicRouter.get('/pass/:qrToken', async (req: Request, res: Response) => {
  try {
    const qrToken = paramId(req, 'qrToken');
    const pass = await visitorService.publicPass(qrToken);
    if (!pass) return res.status(404).json(fail('Visitor pass not found'));
    return res.json(ok(pass));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to load visitor pass'));
  }
});

visitorPublicRouter.get('/scanner/:token', async (req: Request, res: Response) => {
  try {
    const meta = await visitorService.getScannerLinkPublic(paramId(req, 'token'));
    if (!meta) return res.status(404).json(fail('Scanner link not found or revoked'));
    return res.json(ok(meta));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to load scanner link'));
  }
});

visitorPublicRouter.post('/scanner/:token/unlock', async (req: Request, res: Response) => {
  try {
    const session = await visitorService.unlockScannerSession(paramId(req, 'token'), req.body?.pin);
    return res.json(ok(session));
  } catch (e: any) {
    return sendScanError(res, e);
  }
});

visitorPublicRouter.post('/scanner/session/scan', async (req: Request, res: Response) => {
  try {
    const sessionToken =
      req.body?.sessionToken ||
      req.body?.session ||
      (typeof req.headers['x-scanner-session'] === 'string' ? req.headers['x-scanner-session'] : '');
    const code = req.body?.code || req.body?.token || req.body?.entryCode || '';
    if (!sessionToken) return res.status(400).json(fail('sessionToken is required'));
    if (!code) return res.status(400).json(fail('Scan code is required'));
    const result = await visitorService.scanWithSession(sessionToken, code);
    return res.json(ok(result));
  } catch (e: any) {
    return sendScanError(res, e);
  }
});

/** Lifetime public self check-in form — building-specific only (`/visitor-entry/:buildingId`). */
visitorPublicRouter.get('/entry/meta', async (_req: Request, res: Response) => {
  return res.status(400).json(
    fail('A building-specific entry link is required. Use /api/visitors/public/entry/meta/:buildingId'),
  );
});

visitorPublicRouter.get('/entry/meta/:buildingId', async (req: Request, res: Response) => {
  try {
    const meta = await visitorService.getPublicEntryMeta(paramId(req, 'buildingId'));
    return res.json(ok(meta));
  } catch (e: any) {
    return sendScanError(res, e);
  }
});

visitorPublicRouter.get('/entry/hosts', async (req: Request, res: Response) => {
  try {
    const buildingId = String(req.query.buildingId || '').trim();
    if (!buildingId) return res.status(400).json(fail('buildingId is required'));
    const rateKey =
      (typeof req.headers['x-forwarded-for'] === 'string'
        ? req.headers['x-forwarded-for'].split(',')[0]
        : req.ip) || 'unknown';
    const hosts = await visitorService.searchPublicHosts({
      query: req.query.q as string | undefined,
      limit: Number(req.query.limit) || 20,
      buildingId,
      rateKey,
    });
    return res.json(ok(hosts));
  } catch (e: any) {
    return sendScanError(res, e);
  }
});

visitorPublicRouter.post('/entry/check-in', async (req: Request, res: Response) => {
  try {
    const rateKey =
      (typeof req.headers['x-forwarded-for'] === 'string'
        ? req.headers['x-forwarded-for'].split(',')[0]
        : req.ip) || 'unknown';
    const visitor = await visitorService.publicSelfCheckIn(
      {
        visitorName: req.body?.visitorName || req.body?.name,
        phoneNumber: req.body?.phoneNumber || req.body?.phone || req.body?.mobile,
        hostEmployeeId: Number(req.body?.hostEmployeeId || req.body?.toMeetEmployeeId),
        purpose: req.body?.purpose,
        visitorType: req.body?.visitorType,
        companyName: req.body?.companyName || req.body?.company,
        clientName: req.body?.clientName || req.body?.client,
        buildingId: req.body?.buildingId,
      },
      rateKey,
    );
    return res.status(201).json(ok(visitor));
  } catch (e: any) {
    return sendScanError(res, e);
  }
});

visitorPublicRouter.post('/entry/redeem-code', async (req: Request, res: Response) => {
  try {
    const buildingId = String(req.body?.buildingId || '').trim();
    if (!buildingId) return res.status(400).json(fail('buildingId is required'));
    const rateKey =
      (typeof req.headers['x-forwarded-for'] === 'string'
        ? req.headers['x-forwarded-for'].split(',')[0]
        : req.ip) || 'unknown';
    const result = await visitorService.redeemEntryCode(req.body?.code || req.body?.entryCode, {
      buildingId,
      rateKey,
    });
    return res.json(ok(result));
  } catch (e: any) {
    return sendScanError(res, e);
  }
});

// ── Authenticated visitor desk ─────────────────────────────────────────────

export const visitorRouter = Router();
visitorRouter.use(requireAuth);
visitorRouter.use(requireDeskAccess);

async function resolveBuildingScope(req: Request) {
  const user = (req as any).user;
  const isAdmin = hasCompanyAdminPrivileges(user?.roleName, user?.companyAdminGranted) || isAdminRole(user?.roleName);
  const assignment = await visitorService.getOperatorAssignment(user?.id, user?.employeeId);
  const isOperator = Boolean(assignment);

  let effectiveBuildingId: string | undefined;
  if (isOperator && !isAdmin) {
    effectiveBuildingId = assignment?.id;
  } else {
    effectiveBuildingId = (req.query.buildingId as string | undefined) || undefined;
  }

  return { isAdmin, isOperator, assignment, effectiveBuildingId };
}

// ── Building & Desk Operator Management ────────────────────────────────────

visitorRouter.get('/my-desk', async (req: Request, res: Response) => {
  try {
    const scope = await resolveBuildingScope(req);
    return res.json(ok({
      isAdmin: scope.isAdmin,
      isOperator: scope.isOperator,
      assignedBuilding: scope.assignment,
      effectiveBuildingId: scope.effectiveBuildingId,
    }));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to resolve desk scope'));
  }
});

visitorRouter.get(
  '/buildings',
  requireFeatureOrParent('DESK_BUILDINGS', 'VISITOR_DESK', 'READ'),
  async (req: Request, res: Response) => {
  try {
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const includeInactive = String(req.query.includeInactive || '') === 'true';
    const buildings = await visitorService.listBuildings({
      subOrganization: subOrg,
      includeInactive,
    });
    return res.json(ok(buildings));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to list buildings'));
  }
});

visitorRouter.post(
  '/buildings',
  requireFeatureOrParent('DESK_BUILDINGS', 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const user = (req as any).user;
    const subOrg = req.body.subOrganization || user?.subOrganization;
    const building = await visitorService.createBuilding({ ...req.body, subOrganization: subOrg });
    return res.json(ok(building));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to create building'));
  }
});

visitorRouter.patch(
  '/buildings/:id',
  requireFeatureOrParent('DESK_BUILDINGS', 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const building = await visitorService.updateBuilding(paramId(req), req.body);
    return res.json(ok(building));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to update building'));
  }
});

visitorRouter.delete(
  '/buildings/:id',
  requireFeatureOrParent('DESK_BUILDINGS', 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const building = await visitorService.deleteBuilding(paramId(req));
    return res.json(ok(building));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to delete building'));
  }
});

// ── Scanner links (admin / desk) ───────────────────────────────────────────

visitorRouter.get(
  '/scanner-links',
  requireFeatureOrParent('DESK_SCANNER_LINK', 'VISITOR_DESK', 'READ'),
  async (req: Request, res: Response) => {
  try {
    const buildingId = req.query.buildingId as string | undefined;
    const includeRevoked = String(req.query.includeRevoked || '') === 'true';
    const links = await visitorService.listScannerLinks({ buildingId, includeRevoked });
    return res.json(ok(links));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to list scanner links'));
  }
});

visitorRouter.post(
  '/scanner-links',
  requireFeatureOrParent('DESK_SCANNER_LINK', 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const user = (req as any).user;
    const link = await visitorService.createScannerLink({
      pin: req.body?.pin,
      label: req.body?.label,
      buildingId: req.body?.buildingId,
      createdBy: user?.id || user?.username,
    });
    return res.status(201).json(ok(link));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to create scanner link'));
  }
});

visitorRouter.delete(
  '/scanner-links/:id',
  requireFeatureOrParent('DESK_SCANNER_LINK', 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const link = await visitorService.revokeScannerLink(paramId(req));
    return res.json(ok(link));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to revoke scanner link'));
  }
});

// ── Visitor Logs ───────────────────────────────────────────────────────────

visitorRouter.get('/', async (req: Request, res: Response) => {
  try {
    const status = req.query.status as string | undefined;
    const search = req.query.search as string | undefined;
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const scope = await resolveBuildingScope(req);
    const list = await visitorService.list({
      status,
      search,
      subOrganization: subOrg,
      buildingId: scope.effectiveBuildingId,
    });
    return res.json(ok(list));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to list visitors'));
  }
});

visitorRouter.get('/stats', async (req: Request, res: Response) => {
  try {
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const scope = await resolveBuildingScope(req);
    const stats = await visitorService.getStats(subOrg, scope.effectiveBuildingId);
    return res.json(ok(stats));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to fetch visitor stats'));
  }
});

visitorRouter.get('/channel-partners', async (_req: Request, res: Response) => {
  try {
    const partners = await hubApiService.listChannelPartners();
    return res.json(ok(partners));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to fetch channel partners'));
  }
});

visitorRouter.get('/visitor-cps', async (req: Request, res: Response) => {
  try {
    const search = req.query.search as string | undefined;
    const list = await visitorService.listVisitorCps(search);
    return res.json(ok(list));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to list visitor CPs'));
  }
});

visitorRouter.post('/cp-match', async (req: Request, res: Response) => {
  try {
    const result = await visitorService.matchCpCustomer({
      phoneNumber: req.body?.phoneNumber || req.body?.phone,
      visitorName: req.body?.visitorName || req.body?.name,
      email: req.body?.email,
      companyName: req.body?.companyName || req.body?.company,
      cpId: req.body?.cpId || req.body?.referredByCpId || req.body?.hubPartnerId,
    });
    return res.json(ok(result));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to match CP customer'));
  }
});

visitorRouter.post(
  '/cp-transfer',
  requireFeatureOrParent('DESK_CP_TRANSFER', 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const leadId = String(req.body?.leadId || req.body?.crmLeadId || '').trim();
    const toCpId = String(req.body?.toCpId || req.body?.hubPartnerId || '').trim();
    if (!leadId) return res.status(400).json(fail('leadId is required'));
    if (!toCpId) return res.status(400).json(fail('toCpId is required'));
    const user = (req as any).user;
    const result = await visitorService.transferCustomerToCp(
      leadId,
      {
        toCpId,
        toCpName: req.body?.toCpName,
        remarks: req.body?.remarks,
      },
      {
        userId: user?.id,
        employeeId: user?.employeeId != null ? Number(user.employeeId) : undefined,
        role: user?.roleName || user?.role,
      },
    );
    return res.json(ok(result));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to transfer customer to CP'));
  }
});

visitorRouter.get('/lookup/:phone', async (req: Request, res: Response) => {
  try {
    const phone = paramId(req, 'phone');
    const profile = await visitorService.lookupByPhone(phone);
    return res.json(ok(profile));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to lookup visitor'));
  }
});

/** Desk / authenticated QR scan: EXPECTED → check-in only (entry-only). */
visitorRouter.post(
  '/scan',
  requireFeatureOrParent(['DESK_SCANNER', 'DESK_CHECKIN'], 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const code = req.body?.code || req.body?.token || req.body?.entryCode || req.body?.qrToken || '';
    if (!code) return res.status(400).json(fail('Scan code is required'));
    const scope = await resolveBuildingScope(req);
    const buildingId = req.body?.buildingId || scope.effectiveBuildingId;
    const result = await visitorService.scan(code, { via: 'QR_DESK', buildingId });
    return res.json(ok(result));
  } catch (e: any) {
    return sendScanError(res, e);
  }
});

/** Lifetime building-specific poster QR URL (never expires; one poster per building). */
visitorRouter.get(
  '/entry-poster',
  requireFeatureOrParent(['DESK_SCANNER_LINK', 'DESK_CHECKIN', 'DESK_MANAGE'], 'VISITOR_DESK', 'READ'),
  async (req: Request, res: Response) => {
  try {
    const scope = await resolveBuildingScope(req);
    const buildingId = (req.query.buildingId as string | undefined) || scope.effectiveBuildingId;
    if (!buildingId) {
      return res.status(400).json(fail('Select a building to download that building’s entry poster QR'));
    }
    const meta = await visitorService.getPublicEntryMeta(buildingId);
    const {
      POSTER_SIZE_LIST,
      POSTER_TITLE,
      POSTER_BRAND,
      POSTER_DIM_MIN_MM,
      POSTER_DIM_MAX_MM,
      POSTER_PRINT_DPI,
    } = await import('./visitorPoster');
    return res.json(ok({
      ...meta,
      neverExpires: true,
      buildingScoped: true,
      posterTitle: POSTER_TITLE,
      posterArt: {
        title: POSTER_TITLE,
        elements: ['title', 'qrWhitePanel', 'nbLogo'],
        omitFromArt: ['url', 'buildingName'],
        brand: POSTER_BRAND,
      },
      sizes: POSTER_SIZE_LIST.map((s) => ({
        id: s.id,
        label: s.label,
        widthMm: s.widthMm,
        heightMm: s.heightMm,
      })),
      customSize: {
        enabled: true,
        units: ['mm', 'cm', 'inch'],
        minMm: POSTER_DIM_MIN_MM,
        maxMm: POSTER_DIM_MAX_MM,
        dpi: POSTER_PRINT_DPI,
      },
      formats: [
        { id: 'png', label: `High-resolution PNG (${POSTER_PRINT_DPI} DPI)` },
        { id: 'pdf', label: 'Vector PDF (exact physical size)' },
      ],
      downloadHint:
        'Printable art is title + QR + NB logo only on a charcoal/gold frame. Use presets or custom width/height (mm|cm|inch).',
    }));
  } catch (e: any) {
    return sendScanError(res, e);
  }
});

/** Download printable poster art (PNG @ 300 DPI or vector PDF) for one building + size. */
visitorRouter.get(
  '/entry-poster/download',
  requireFeatureOrParent(['DESK_SCANNER_LINK', 'DESK_CHECKIN', 'DESK_MANAGE'], 'VISITOR_DESK', 'READ'),
  async (req: Request, res: Response) => {
    try {
      const scope = await resolveBuildingScope(req);
      const buildingId = (req.query.buildingId as string | undefined) || scope.effectiveBuildingId;
      if (!buildingId) {
        return res.status(400).json(fail('Select a building to download that building’s entry poster'));
      }
      const formatRaw = String(req.query.format || 'pdf').trim().toLowerCase();
      if (formatRaw !== 'pdf' && formatRaw !== 'png') {
        return res.status(400).json(fail('format must be png or pdf'));
      }
      const {
        resolvePosterSize,
        posterFilename,
        renderVisitorPosterPdf,
        renderVisitorPosterPng,
      } = await import('./visitorPoster');
      const size = resolvePosterSize({
        size: req.query.size as string | undefined,
        width: req.query.width as string | undefined,
        height: req.query.height as string | undefined,
        unit: req.query.unit as string | undefined,
      });
      const meta = await visitorService.getPublicEntryMeta(buildingId);
      const entryUrl = String(meta.entryUrl || '');
      if (!entryUrl.includes(`/visitor-entry/${buildingId}`)) {
        return res.status(500).json(fail('Invalid building-specific entry URL'));
      }
      const filename = posterFilename({ buildingId, size, format: formatRaw });
      if (formatRaw === 'png') {
        const buf = await renderVisitorPosterPng({ entryUrl, size });
        res.setHeader('Content-Type', 'image/png');
        res.setHeader('Content-Disposition', `attachment; filename="${filename}"`);
        return res.send(buf);
      }
      const buf = await renderVisitorPosterPdf({ entryUrl, size });
      res.setHeader('Content-Type', 'application/pdf');
      res.setHeader('Content-Disposition', `attachment; filename="${filename}"`);
      return res.send(buf);
    } catch (e: any) {
      return sendScanError(res, e);
    }
  },
);

visitorRouter.get('/pass/:qrToken', async (req: Request, res: Response) => {
  try {
    const pass = await visitorService.publicPass(paramId(req, 'qrToken'));
    if (!pass) return res.status(404).json(fail('Visitor pass not found'));
    return res.json(ok(pass));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to load visitor pass'));
  }
});

visitorRouter.post(
  '/check-in',
  requireFeatureOrParent('DESK_CHECKIN', 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const userId = (req as any).user?.id;
    const subOrg = req.body.subOrganization || (req as any).user?.subOrganization;
    const scope = await resolveBuildingScope(req);
    const buildingId = req.body.buildingId || scope.effectiveBuildingId;
    const buildingName = req.body.buildingName || scope.assignment?.name;

    const visitor = await visitorService.checkIn(
      {
        ...req.body,
        subOrganization: subOrg,
        buildingId,
        buildingName,
      },
      userId
    );
    return res.json(ok(visitor));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to check in visitor'));
  }
});

visitorRouter.patch(
  '/:id/check-out',
  requireFeatureOrParent('DESK_CHECKOUT', 'VISITOR_DESK', 'WRITE'),
  async (_req: Request, res: Response) => {
    return res.status(410).json(
      fail('Visitor checkout recording has been removed. Entry-only mode is active; historical check-out data remains readable.'),
    );
  },
);

/** Desk check-in of a pre-registered EXPECTED visitor (no QR scan). */
visitorRouter.patch(
  '/:id/check-in',
  requireFeatureOrParent('DESK_CHECKIN', 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const visitor = await visitorService.checkInExpected(paramId(req), req.body?.via || 'DESK');
    return res.json(ok(visitor));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to check in visitor'));
  }
});

visitorRouter.post(
  '/pre-register',
  requireFeatureOrParent('DESK_PREREGISTER', 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const userId = (req as any).user?.id;
    const subOrg = req.body.subOrganization || (req as any).user?.subOrganization;
    const scope = await resolveBuildingScope(req);
    const buildingId = req.body.buildingId || scope.effectiveBuildingId;
    const buildingName = req.body.buildingName || scope.assignment?.name;

    if (!req.body?.expectedAt) {
      return res.status(400).json(fail('expectedAt (date and time) is required to schedule a visitor'));
    }

    const visitor = await visitorService.preRegister(
      {
        ...req.body,
        subOrganization: subOrg,
        buildingId,
        buildingName,
        sendWhatsApp: req.body?.sendWhatsApp !== false,
      },
      userId
    );
    return res.json(ok(visitor));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to schedule visitor'));
  }
});

visitorRouter.patch(
  '/:id',
  requireFeatureOrParent(['DESK_MANAGE', 'DESK_CHECKIN', 'DESK_PREREGISTER'], 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const visitor = await visitorService.updateVisitor(paramId(req), req.body || {});
    return res.json(ok(visitor));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to update visitor'));
  }
});

visitorRouter.post(
  '/:id/cancel',
  requireFeatureOrParent(['DESK_MANAGE', 'DESK_PREREGISTER'], 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const visitor = await visitorService.cancelScheduled(paramId(req), req.body?.remarks);
    return res.json(ok(visitor));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to cancel visit'));
  }
});

visitorRouter.post(
  '/:id/reschedule',
  requireFeatureOrParent(['DESK_MANAGE', 'DESK_PREREGISTER'], 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const expectedAt = req.body?.expectedAt;
    if (!expectedAt) return res.status(400).json(fail('expectedAt (date and time) is required'));
    const visitor = await visitorService.reschedule(paramId(req), expectedAt, {
      sendWhatsApp: req.body?.sendWhatsApp !== false,
    });
    return res.json(ok(visitor));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to reschedule visit'));
  }
});

visitorRouter.post(
  '/:id/resend-code',
  requireFeatureOrParent(['DESK_MANAGE', 'DESK_PREREGISTER'], 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const result = await visitorService.resendEntryCode(paramId(req));
    return res.json(ok(result));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to resend entry code'));
  }
});

// ── Couriers ─────────────────────────────────────────────────────────────────

visitorRouter.get(
  '/couriers',
  requireFeatureOrParent('DESK_COURIER', 'VISITOR_DESK', 'READ'),
  async (req: Request, res: Response) => {
  try {
    const status = req.query.status as string | undefined;
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const scope = await resolveBuildingScope(req);
    const list = await visitorService.listCouriers({
      status,
      subOrganization: subOrg,
      buildingId: scope.effectiveBuildingId,
    });
    return res.json(ok(list));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to list couriers'));
  }
});

visitorRouter.post(
  '/couriers',
  requireFeatureOrParent('DESK_COURIER', 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const userId = (req as any).user?.id;
    const subOrg = req.body.subOrganization || (req as any).user?.subOrganization;
    const scope = await resolveBuildingScope(req);
    const buildingId = req.body.buildingId || scope.effectiveBuildingId;

    const courier = await visitorService.createCourier({
      ...req.body,
      subOrganization: subOrg,
      receivedById: userId,
      buildingId,
    });
    return res.json(ok(courier));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to create courier log'));
  }
});

visitorRouter.patch(
  '/couriers/:id/collect',
  requireFeatureOrParent('DESK_COURIER', 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const courier = await visitorService.collectCourier(paramId(req), req.body.remarks);
    return res.json(ok(courier));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to collect courier'));
  }
});

// ── Config ───────────────────────────────────────────────────────────────────

visitorRouter.get('/config', async (req: Request, res: Response) => {
  try {
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const config = await visitorService.getConfig(subOrg);
    return res.json(ok(config));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to fetch config'));
  }
});

visitorRouter.patch(
  '/config',
  requireFeatureOrParent(['DESK_BUILDINGS', 'DESK_MEMBERS'], 'VISITOR_DESK', 'WRITE'),
  async (req: Request, res: Response) => {
  try {
    const user = (req as any).user;
    const subOrg = (req.query.subOrganization as string | undefined) || user?.subOrganization;
    const config = await visitorService.updateConfig(subOrg, req.body);
    return res.json(ok(config));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to update config'));
  }
});
