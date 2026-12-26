import type { Request, Response } from 'express';
import { ok, fail } from '../../utils/response';
import { authService } from './auth.service';
import {
  LoginSchema,
  ChangePasswordSchema,
  ForgotPasswordRequestSchema,
  ForgotPasswordVerifySchema,
  ForgotPasswordResetSchema,
} from './auth.types';

export function detectClientPlatform(req: Request, bodyPlatform?: string): 'browser' | 'app' {
  const explicit = (bodyPlatform || (req.headers['x-client-platform'] as string) || '').toLowerCase().trim();

  const hasSecChUa = Boolean(req.headers['sec-ch-ua']);
  const hasSecFetch = Boolean(req.headers['sec-fetch-mode'] || req.headers['sec-fetch-dest'] || req.headers['sec-fetch-site']);
  const userAgent = String(req.headers['user-agent'] || '');
  const isDartIo = /dart/i.test(userAgent);
  const isStandardBrowser = /mozilla.*(chrome|safari|firefox|edge|opera|trident)/i.test(userAgent);

  // If request contains browser headers (sec-ch-ua, sec-fetch, etc.), it is definitely a browser, even if someone claims platform=app
  if (hasSecChUa || hasSecFetch || (isStandardBrowser && !isDartIo)) {
    return 'browser';
  }

  if (explicit === 'browser' || explicit === 'web') {
    return 'browser';
  }

  if (explicit === 'app' || explicit === 'mobile' || isDartIo) {
    return 'app';
  }

  if (req.headers['origin'] || req.headers['referer']) {
    return 'browser';
  }

  return 'app';
}

export const authController = {
  async login(req: Request, res: Response) {
    const body = LoginSchema.safeParse(req.body);
    if (!body.success) {
      return res.status(400).json(fail(body.error.issues[0]?.message ?? 'Validation error'));
    }

    try {
      const portal = body.data.portal ?? (req.headers['x-auth-portal'] === 'superadmin' ? 'superadmin' : undefined);
      const platform = detectClientPlatform(req, body.data.platform);
      const result = await authService.login(
        { ...body.data, portal, platform },
        {
          ip: req.ip ?? null,
          userAgent: req.headers['user-agent'] ? String(req.headers['user-agent']) : null,
        },
      );

      if ('error' in result) {
        return res.status(result.status ?? 400).json(fail(result.error ?? 'Error'));
      }

      return res.json(ok(result));
    } catch (err: any) {
      console.error('LOGIN FAILED', err);
      return res.status(500).json(fail(err?.message ? `Login error: ${err.message}` : 'Internal server error'));
    }
  },

  async logout(req: Request, res: Response) {
    const user = req.user!;
    const result = await authService.logout(user.id, user.roleId);
    if (result && 'error' in result) {
      return res.status(result.status ?? 403).json(fail(result.error ?? 'You cannot sign out while you are on a trip. Finish the trip first.'));
    }
    return res.json(ok({ message: result?.message ?? 'Logged out' }));
  },

  async releaseSession(req: Request, res: Response) {
    const header = req.headers.authorization;
    const bearer = header?.startsWith('Bearer ') ? header.slice(7) : undefined;
    const bodyToken = typeof req.body?.token === 'string' ? req.body.token : undefined;
    const result = await authService.releaseSession(bearer || bodyToken);
    return res.json(ok(result));
  },

  async refresh(req: Request, res: Response) {
    const header = req.headers.authorization;
    const bearer = header?.startsWith('Bearer ') ? header.slice(7) : undefined;
    const bodyToken = typeof req.body?.token === 'string' ? req.body.token : undefined;
    const result = await authService.refreshSession(bearer || bodyToken);
    if ('error' in result) {
      return res.status(result.status ?? 401).json(fail(result.error ?? 'Session expired'));
    }
    return res.json(ok(result));
  },

  async changePassword(req: Request, res: Response) {
    const body = ChangePasswordSchema.safeParse(req.body);
    if (!body.success) {
      return res.status(400).json(fail(body.error.issues[0]?.message ?? 'Validation error'));
    }

    const result = await authService.changePassword(req.user!.id, body.data);

    if ('error' in result) {
      return res.status(result.status ?? 400).json(fail(result.error ?? 'Error'));
    }

    return res.json(ok(result));
  },

  async verifyPassword(req: Request, res: Response) {
    const password = typeof req.body?.password === 'string' ? req.body.password : '';
    if (!password) {
      return res.status(400).json(fail('Password is required'));
    }

    const result = await authService.verifyUserPassword(req.user!.id, password);
    if ('error' in result) {
      return res.status(result.status ?? 400).json(fail(result.error ?? 'Invalid password'));
    }

    return res.json(ok(result));
  },

  async resetPassword(req: Request, res: Response) {
    const userId = String(req.params.userId);
    const customPassword = typeof req.body?.password === 'string' ? req.body.password : undefined;

    const result = customPassword
      ? await authService.adminSetPassword(userId, req.user!, customPassword)
      : await authService.resetPassword(userId, req.user!);

    if ('error' in result) {
      return res.status(result.status ?? 400).json(fail(result.error ?? 'Error'));
    }

    return res.json(ok(result));
  },

  async getMe(req: Request, res: Response) {
    const data = await authService.getMe(req.user!);
    return res.json(ok(data));
  },

  async getBranding(_req: Request, res: Response) {
    try {
      const { brandingService } = await import('../platform/branding.service');
      const data = await brandingService.getPublicBranding();
      return res.json(ok(data));
    } catch (err: unknown) {
      return res.status(500).json(fail(err instanceof Error ? err.message : 'Failed to load branding'));
    }
  },

  async markSoftwareTourSeen(req: Request, res: Response) {
    try {
      const data = await authService.markSoftwareTourSeen(req.user!.id);
      return res.json(ok(data));
    } catch (err: unknown) {
      return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to save tour progress'));
    }
  },

  async requestForgotPassword(req: Request, res: Response) {
    const body = ForgotPasswordRequestSchema.safeParse(req.body);
    if (!body.success) {
      return res.status(400).json(fail(body.error.issues[0]?.message ?? 'Validation error'));
    }
    const result = await authService.requestForgotPassword(body.data);
    if ('error' in result) {
      return res.status(result.status ?? 400).json(fail(result.error ?? 'Error'));
    }
    return res.json(ok(result));
  },

  async verifyForgotPasswordOtp(req: Request, res: Response) {
    const body = ForgotPasswordVerifySchema.safeParse(req.body);
    if (!body.success) {
      return res.status(400).json(fail(body.error.issues[0]?.message ?? 'Validation error'));
    }
    const result = await authService.verifyForgotPasswordOtp(body.data);
    if ('error' in result) {
      return res.status(result.status ?? 400).json(fail(result.error ?? 'Error'));
    }
    return res.json(ok(result));
  },

  async resetForgotPassword(req: Request, res: Response) {
    const body = ForgotPasswordResetSchema.safeParse(req.body);
    if (!body.success) {
      return res.status(400).json(fail(body.error.issues[0]?.message ?? 'Validation error'));
    }
    const result = await authService.resetForgotPassword(body.data);
    if ('error' in result) {
      return res.status(result.status ?? 400).json(fail(result.error ?? 'Error'));
    }
    return res.json(ok(result));
  },
};
