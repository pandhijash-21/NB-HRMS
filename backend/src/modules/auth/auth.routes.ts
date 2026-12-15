import { Router } from 'express';
import { requireAuth } from '../../middleware/auth';
import { requirePermission } from '../../middleware/rbac';
import { authController } from './auth.controller';

export const authRouter = Router();

// Public
authRouter.post('/login',  authController.login);
authRouter.get('/branding', authController.getBranding);
authRouter.post('/forgot-password', authController.requestForgotPassword);
authRouter.post('/forgot-password/verify-otp', authController.verifyForgotPasswordOtp);
authRouter.post('/forgot-password/reset', authController.resetForgotPassword);
// Clear Redis session after local kick (works even when trip blocks /logout).
authRouter.post('/release-session', authController.releaseSession);
// Seamless token renewal (accepts expired JWT if Redis session:<userId> is still active).
authRouter.post('/refresh', authController.refresh);

// Authenticated
authRouter.post('/logout',          requireAuth, authController.logout);
authRouter.post('/change-password', requireAuth, authController.changePassword);
authRouter.post('/verify-password', requireAuth, authController.verifyPassword);
authRouter.get('/me',               requireAuth, authController.getMe);
authRouter.post('/software-tour/seen', requireAuth, authController.markSoftwareTourSeen);

// HR/Admin only — reset any user's password to default (DOB)
authRouter.post(
  '/reset-password/:userId',
  requireAuth,
  requirePermission('USER_MGMT', 'WRITE'),
  authController.resetPassword
);
