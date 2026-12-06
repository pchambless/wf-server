import { Router } from 'express';
import rateLimit from 'express-rate-limit';
import { handleLogin } from '../controllers/loginHandler.js';
import { handleGoogleLogin } from '../controllers/googleLoginHandler.js';
import { handleRegister } from '../controllers/registerHandler.js';
import { handleChangePassword } from '../controllers/changePasswordHandler.js';
import { handleAdminResetPassword } from '../controllers/adminResetPasswordHandler.js';
import hydrateRoutes from './hydrateRoutes.js';
import actionRoutes from './actionRoutes.js';
import dmlRoutes from './dmlRoutes.js';
import batchMapRoutes from './batchMapRoutes.js';
import shipmentsImportRoutes from './shipmentsImportRoutes.js';
import whatsNewRoutes from './whatsNewRoutes.js';

const router = Router();

// Task 1025: password guessing and sign-up spam get 20 tries per IP per 15 min, apart from the general limit in app.js.
const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 20,
  standardHeaders: true,
  legacyHeaders: false,
  message: { success: false, message: 'Too many sign-in attempts. Please wait 15 minutes and try again.' }
});

router.post('/auth/login', authLimiter, handleLogin);
router.post('/auth/google', authLimiter, handleGoogleLogin);
router.post('/auth/register', authLimiter, handleRegister);
router.post('/auth/change-password', authLimiter, handleChangePassword);
router.post('/admin/reset-password', handleAdminResetPassword);
router.use(hydrateRoutes);
router.use(actionRoutes);
router.use(dmlRoutes);
router.use(batchMapRoutes);
router.use(shipmentsImportRoutes);
router.use(whatsNewRoutes);

export default router;
